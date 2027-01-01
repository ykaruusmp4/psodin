package psodin

import "core:fmt"
import "core:os"

RAM_SIZE :: 2 * 1024 * 1024 // 2 MB physical RAM
RAM_WINDOW_SIZE :: 8 * 1024 * 1024 // 8 MB mirrored RAM address window
SCRATCHPAD_SIZE :: 1024 // 1 KB
BIOS_SIZE :: 512 * 1024 // 512 KB

CYCLES_PER_FRAME :: 564_480 // ~33.8688 MHz / 60 Hz (NTSC)
IRQ_VBLANK :: 1 << 0

Bus :: struct {
	ram:          [RAM_SIZE]u8,
	scratchpad:   [SCRATCHPAD_SIZE]u8,
	bios:         [BIOS_SIZE]u8,
	i_stat:       u32,
	i_mask:       u32,
	frame_cycles: u32,
	odd_line:     bool,
	dma:          Dma,
	gpu:          Gpu,
	timers:       Timers,
	cdrom:        Cdrom,
}

bus_load_bios :: proc(bus: ^Bus, path: string) -> bool {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fmt.eprintfln("Failed to open BIOS file '%s': %v", path, err)
		return false
	}
	defer delete(data)

	if len(data) != BIOS_SIZE {
		fmt.eprintfln("Invalid BIOS size: expected %d bytes, got %d bytes", BIOS_SIZE, len(data))
		return false
	}

	copy(bus.bios[:], data)
	dma_init(&bus.dma)
	gpu_init(&bus.gpu)
	timers_init(&bus.timers)
	return true
}

bus_tick :: proc(bus: ^Bus, cycles: u32) {
	timers_tick(bus, cycles)
	cdrom_tick(bus, cycles)
	bus.frame_cycles += cycles
	if bus.frame_cycles >= CYCLES_PER_FRAME {
		bus.frame_cycles -= CYCLES_PER_FRAME
		bus.odd_line = !bus.odd_line
		bus.i_stat |= IRQ_VBLANK
	}
}

bus_irq_pending :: proc(bus: ^Bus) -> bool {
	return (bus.i_stat & bus.i_mask) != 0
}

mask_region :: proc(addr: u32) -> u32 {
	// KUSEG, KSEG0, KSEG1 (< 0xC0000000) map to physical 29-bit space
	if addr < 0xC0000000 {
		return addr & 0x1FFFFFFF
	}
	// KSEG2 (0xC0000000+) is unmasked
	return addr
}

ram_index :: proc(paddr: u32) -> u32 {
	return paddr & (RAM_SIZE - 1)
}

// 8-bit Read / Write
bus_read8 :: proc(bus: ^Bus, vaddr: u32) -> u8 {
	paddr := mask_region(vaddr)

	switch {
	case paddr < RAM_WINDOW_SIZE:
		return bus.ram[ram_index(paddr)]

	case paddr < 0x1F000000:
		return 0

	case paddr >= 0x1F000000 && paddr < 0x1F800000:
		// Expansion Region 1 (8 MB)
		return 0xFF

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		return bus.scratchpad[paddr - 0x1F800000]

	case paddr >= 0x1F801800 && paddr <= 0x1F801803:
		return cdrom_read(&bus.cdrom, paddr)

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		return 0

	case paddr >= 0x1FC00000 && paddr < 0x1FC00000 + BIOS_SIZE:
		return bus.bios[paddr - 0x1FC00000]

	case:
		fmt.eprintfln("Unmapped 8-bit read at: 0x%08X (physical: 0x%08X)", vaddr, paddr)
		return 0
	}
}

bus_write8 :: proc(bus: ^Bus, vaddr: u32, val: u8) {
	paddr := mask_region(vaddr)

	switch {
	case paddr < RAM_WINDOW_SIZE:
		bus.ram[ram_index(paddr)] = val

	case paddr < 0x1F000000:
		return

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		bus.scratchpad[paddr - 0x1F800000] = val

	case paddr >= 0x1F801800 && paddr <= 0x1F801803:
		cdrom_write(bus, paddr, val)
		return

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		return

	case paddr >= 0x1F802000 && paddr < 0x1F803000:
		return

	case:
		fmt.eprintfln("Unmapped 8-bit write at: 0x%08X (val: 0x%02X)", vaddr, val)
	}
}

// 16-bit Read / Write
bus_read16 :: proc(bus: ^Bus, vaddr: u32) -> u16 {
	paddr := mask_region(vaddr)

	switch {
	case paddr < RAM_WINDOW_SIZE:
		return u16(bus.ram[ram_index(paddr)]) | (u16(bus.ram[ram_index(paddr + 1)]) << 8)

	case paddr < 0x1F000000:
		return 0

	case paddr >= 0x1F000000 && paddr < 0x1F800000:
		return 0xFFFF

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		return(
			u16(bus.scratchpad[offset]) |
			(u16(bus.scratchpad[(offset + 1) & (SCRATCHPAD_SIZE - 1)]) << 8) \
		)

	case paddr == 0x1F801070:
		return u16(bus.i_stat)

	case paddr == 0x1F801074:
		return u16(bus.i_mask)

	case paddr >= 0x1F801100 && paddr <= 0x1F80112F:
		return u16(timers_read(&bus.timers, paddr))

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		return 0

	case paddr >= 0x1FC00000 && paddr < 0x1FC00000 + BIOS_SIZE:
		offset := paddr - 0x1FC00000
		return u16(bus.bios[offset]) | (u16(bus.bios[(offset + 1) & (BIOS_SIZE - 1)]) << 8)

	case:
		fmt.eprintfln("Unmapped 16-bit read at: 0x%08X (physical: 0x%08X)", vaddr, paddr)
		return 0
	}
}

bus_write16 :: proc(bus: ^Bus, vaddr: u32, val: u16) {
	paddr := mask_region(vaddr)

	switch {
	case paddr < RAM_WINDOW_SIZE:
		bus.ram[ram_index(paddr)] = u8(val)
		bus.ram[ram_index(paddr + 1)] = u8(val >> 8)

	case paddr < 0x1F000000:
		return

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		bus.scratchpad[offset] = u8(val)
		bus.scratchpad[(offset + 1) & (SCRATCHPAD_SIZE - 1)] = u8(val >> 8)

	case paddr == 0x1F801070:
		bus.i_stat &= u32(val)

	case paddr == 0x1F801074:
		bus.i_mask = u32(val)

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		return

	case paddr >= 0x1F801100 && paddr <= 0x1F80112F:
		timers_write(&bus.timers, paddr, u32(val))
		return

	case:
		fmt.eprintfln("Unmapped 16-bit write at: 0x%08X (val: 0x%04X)", vaddr, val)
	}
}

// 32-bit Read / Write
bus_read32 :: proc(bus: ^Bus, vaddr: u32) -> u32 {
	paddr := mask_region(vaddr)

	switch {
	case paddr < RAM_WINDOW_SIZE:
		return(
			u32(bus.ram[ram_index(paddr)]) |
			(u32(bus.ram[ram_index(paddr + 1)]) << 8) |
			(u32(bus.ram[ram_index(paddr + 2)]) << 16) |
			(u32(bus.ram[ram_index(paddr + 3)]) << 24) \
		)

	case paddr < 0x1F000000:
		return 0

	case paddr >= 0x1F000000 && paddr < 0x1F800000:
		return 0xFFFFFFFF

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		return(
			u32(bus.scratchpad[offset]) |
			(u32(bus.scratchpad[(offset + 1) & (SCRATCHPAD_SIZE - 1)]) << 8) |
			(u32(bus.scratchpad[(offset + 2) & (SCRATCHPAD_SIZE - 1)]) << 16) |
			(u32(bus.scratchpad[(offset + 3) & (SCRATCHPAD_SIZE - 1)]) << 24) \
		)

	case paddr == 0x1F801070:
		return bus.i_stat

	case paddr == 0x1F801074:
		return bus.i_mask

	case paddr >= 0x1F801080 && paddr <= 0x1F8010F4:
		return dma_read(&bus.dma, paddr)

	case paddr == 0x1F801810:
		return gpu_read_data(&bus.gpu)

	case paddr == 0x1F801814:
		return gpu_read_stat(&bus.gpu, bus.odd_line)

	case paddr >= 0x1F801100 && paddr <= 0x1F80112F:
		return timers_read(&bus.timers, paddr)

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		return 0

	case paddr >= 0x1FC00000 && paddr < 0x1FC00000 + BIOS_SIZE:
		offset := paddr - 0x1FC00000
		return(
			u32(bus.bios[offset]) |
			(u32(bus.bios[(offset + 1) & (BIOS_SIZE - 1)]) << 8) |
			(u32(bus.bios[(offset + 2) & (BIOS_SIZE - 1)]) << 16) |
			(u32(bus.bios[(offset + 3) & (BIOS_SIZE - 1)]) << 24) \
		)

	case paddr == 0xFFFE0130:
		return 0

	case:
		fmt.eprintfln("Unmapped 32-bit read at: 0x%08X (physical: 0x%08X)", vaddr, paddr)
		return 0
	}
}


bus_write32 :: proc(bus: ^Bus, vaddr: u32, val: u32) {
	paddr := mask_region(vaddr)

	switch {
	case paddr < RAM_WINDOW_SIZE:
		bus.ram[ram_index(paddr)] = u8(val)
		bus.ram[ram_index(paddr + 1)] = u8(val >> 8)
		bus.ram[ram_index(paddr + 2)] = u8(val >> 16)
		bus.ram[ram_index(paddr + 3)] = u8(val >> 24)

	case paddr < 0x1F000000:
		return

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		bus.scratchpad[offset] = u8(val)
		bus.scratchpad[(offset + 1) & (SCRATCHPAD_SIZE - 1)] = u8(val >> 8)
		bus.scratchpad[(offset + 2) & (SCRATCHPAD_SIZE - 1)] = u8(val >> 16)
		bus.scratchpad[(offset + 3) & (SCRATCHPAD_SIZE - 1)] = u8(val >> 24)

	case paddr == 0x1F801070:
		bus.i_stat &= val

	case paddr == 0x1F801074:
		bus.i_mask = val

	case paddr >= 0x1F801080 && paddr <= 0x1F8010F4:
		dma_write(bus, paddr, val)
		return

	case paddr == 0x1F801810:
		bus.dma.gp0_writes += 1
		gpu_write_gp0(&bus.gpu, val)
		return

	case paddr == 0x1F801814:
		bus.dma.gp1_writes += 1
		gpu_write_gp1(&bus.gpu, val)
		return

	case paddr >= 0x1F801100 && paddr <= 0x1F80112F:
		timers_write(&bus.timers, paddr, u32(val))
		return

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		return

	case paddr == 0xFFFE0130:
		return

	case:
		fmt.eprintfln("Unmapped 32-bit write at: 0x%08X (val: 0x%08X)", vaddr, val)
	}
}
