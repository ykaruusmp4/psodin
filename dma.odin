package psodin

Dma_Channel :: struct {
	madr: u32, // Base Address
	bcr:  u32, // Block Control
	chcr: u32, // Channel Control
}

Dma :: struct {
	channels:   [7]Dma_Channel,
	dpcr:       u32,
	dicr:       u32,
	gp0_writes: u64,
	gp1_writes: u64,
}

dma_init :: proc(dma: ^Dma) {
	dma.dpcr = 0x07654321
}

dma_read :: proc(dma: ^Dma, paddr: u32) -> u32 {
	if paddr == 0x1F8010F0 {
		return dma.dpcr
	}
	if paddr == 0x1F8010F4 {
		return dma.dicr
	}

	offset := paddr - 0x1F801080
	ch := offset >> 4
	reg := offset & 0xF

	if ch < 7 {
		switch reg {
		case 0x0:
			return dma.channels[ch].madr
		case 0x4:
			return dma.channels[ch].bcr
		case 0x8:
			return dma.channels[ch].chcr
		}
	}
	return 0
}

dma_write :: proc(bus: ^Bus, paddr: u32, val: u32) {
	dma := &bus.dma

	if paddr == 0x1F8010F0 {
		dma.dpcr = val
		return
	}
	if paddr == 0x1F8010F4 {
		// Bits 24..30 are acknowledged by writing 1
		ack := val & 0x7F000000
		dma.dicr =
			(dma.dicr & ~u32(0x7F000000) & ~u32(0x00FFFFFF)) |
			(val & 0x00FFFFFF) |
			((dma.dicr & 0x7F000000) & ~ack)
		dma_update_irq(bus)
		return
	}

	offset := paddr - 0x1F801080
	ch := offset >> 4
	reg := offset & 0xF

	if ch >= 7 {
		return
	}

	switch reg {
	case 0x0:
		dma.channels[ch].madr = val & 0x00FFFFFF
	case 0x4:
		dma.channels[ch].bcr = val
	case 0x8:
		dma.channels[ch].chcr = val
		// Bit 24 = Start/Busy
		if (val & (1 << 24)) != 0 {
			dma_execute(bus, ch)
		}
	}
}

dma_update_irq :: proc(bus: ^Bus) {
	dma := &bus.dma
	force := (dma.dicr & (1 << 15)) != 0
	master_en := (dma.dicr & (1 << 23)) != 0
	irq_en := (dma.dicr >> 16) & 0x7F
	irq_flags := (dma.dicr >> 24) & 0x7F

	master_flag := force || (master_en && (irq_en & irq_flags) != 0)
	if master_flag {
		prev_master := (dma.dicr & (1 << 31)) != 0
		dma.dicr |= (1 << 31)
		if !prev_master {
			bus.i_stat |= (1 << 3) // IRQ3 = DMA
		}
	} else {
		dma.dicr &= ~u32(1 << 31)
	}
}

dma_finish_channel :: proc(bus: ^Bus, ch: u32) {
	dma := &bus.dma
	// Clear Start/Busy (bit 24) and Trigger (bit 28)
	dma.channels[ch].chcr &= ~u32((1 << 24) | (1 << 28))

	// Set channel IRQ flag if enabled in DICR bits 16..22
	if (dma.dicr & (1 << (16 + ch))) != 0 {
		dma.dicr |= (1 << (24 + ch))
		dma_update_irq(bus)
	}
}

dma_execute :: proc(bus: ^Bus, ch: u32) {
	dma := &bus.dma
	c := &dma.channels[ch]

	sync_mode := (c.chcr >> 9) & 0x3
	step: u32 = 4 if ((c.chcr >> 1) & 1) == 0 else ~u32(3)
	addr := c.madr & 0x1FFFFC

	switch ch {
	case 6:
		// OTC (Ordering Table Clear) - always writes backwards in RAM
		words := c.bcr & 0xFFFF
		if words == 0 {
			words = 0x10000
		}
		for i in 0 ..< words {
			next_entry := (addr - 4) & 0x1FFFFC
			if i == words - 1 {
				next_entry = 0x00FFFFFF
			}
			bus_write32(bus, addr, next_entry)
			addr = (addr - 4) & 0x1FFFFC
		}

	case 3:
		// CD-ROM DMA -> RAM
		words := c.bcr & 0xFFFF
		if words == 0 {
			words = 0x10000
		}
		for _ in 0 ..< words {
			word := cdrom_read_data_word(&bus.cdrom)
			bus_write32(bus, addr, word)
			addr = (addr + 4) & 0x1FFFFC
		}

	case 2:
		// GPU DMA
		switch sync_mode {
		case 1:
			// SyncMode 1: Block copy (RAM <-> GPU)
			block_size := c.bcr & 0xFFFF
			block_count := (c.bcr >> 16) & 0xFFFF
			total_words := block_size * block_count
			to_gpu := (c.chcr & 1) == 1

			for _ in 0 ..< total_words {
				if to_gpu {
					word := bus_read32(bus, addr)
					dma.gp0_writes += 1
					gpu_write_gp0(&bus.gpu, word)
				} else {
					bus_write32(bus, addr, gpu_read_data(&bus.gpu))
				}
				addr = (addr + step) & 0x1FFFFC
			}

		case 2:
			// SyncMode 2: Linked List (ordering table packets to GP0)
			for {
				header := bus_read32(bus, addr)
				packet_words := header >> 24
				for i in 0 ..< packet_words {
					word_addr := (addr + (i + 1) * 4) & 0x1FFFFC
					word := bus_read32(bus, word_addr)
					dma.gp0_writes += 1
					gpu_write_gp0(&bus.gpu, word)
				}
				next_addr := header & 0x00FFFFFF
				if next_addr == 0x00FFFFFF || (next_addr & 0x800000) != 0 {
					break
				}
				addr = next_addr & 0x1FFFFC
			}
		}
	}

	dma_finish_channel(bus, ch)
}
