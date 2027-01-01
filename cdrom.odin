package psodin

import "core:fmt"
import "core:os"

SECTOR_RAW_SIZE :: 2352
SECTOR_USER_SIZE :: 2048

Cdrom :: struct {
	disc_data:     []u8,
	has_disc:      bool,
	index:         u8,
	stat_code:     u8,
	mode:          u8,
	param_fifo:    [16]u8,
	param_len:     int,
	resp_fifo:     [16]u8,
	resp_pos:      int,
	resp_len:      int,
	data_buf:      [SECTOR_RAW_SIZE]u8,
	data_pos:      int,
	data_len:      int,
	irq_enable:    u8,
	irq_flag:      u8,

	// Second response queue (INT2 / INT1)
	pending_irq:   u8,
	pending_delay: u32,
	pending_resp:  [16]u8,
	pending_len:   int,

	// Seek & Read state
	seek_lba:      u32,
	cur_lba:       u32,
	reading:       bool,
	read_cycles:   u32,
}

cdrom_init :: proc(cd: ^Cdrom, bin_path: string = "") {
	cd.stat_code = 0x02 // Motor on
	if bin_path != "" {
		if data, err := os.read_entire_file(bin_path, context.allocator); err == nil {
			cd.disc_data = data
			cd.has_disc = len(data) >= SECTOR_RAW_SIZE
			if cd.has_disc {
				fmt.printfln(
					"  ✓ Disc loaded: %s (%d sectors)",
					bin_path,
					len(data) / SECTOR_RAW_SIZE,
				)
			}
		}
	}
}

cdrom_status_reg :: proc(cd: ^Cdrom) -> u8 {
	stat := cd.index & 0x03
	if cd.param_len == 0 {
		stat |= (1 << 3) // PRMEMPT
	}
	if cd.param_len < 16 {
		stat |= (1 << 4) // PRMWRDY
	}
	if cd.resp_pos < cd.resp_len {
		stat |= (1 << 5) // RSLRRDY
	}
	if cd.data_pos < cd.data_len {
		stat |= (1 << 6) // DRQSTS
	}
	return stat
}

cdrom_push_resp :: proc(cd: ^Cdrom, bytes: ..u8) {
	cd.resp_pos = 0
	cd.resp_len = 0
	for b in bytes {
		if cd.resp_len < 16 {
			cd.resp_fifo[cd.resp_len] = b
			cd.resp_len += 1
		}
	}
}

cdrom_queue_second_resp :: proc(cd: ^Cdrom, irq: u8, delay: u32, bytes: ..u8) {
	cd.pending_irq = irq
	cd.pending_delay = delay
	cd.pending_len = 0
	for b in bytes {
		if cd.pending_len < 16 {
			cd.pending_resp[cd.pending_len] = b
			cd.pending_len += 1
		}
	}
}

bcd_to_bin :: proc(v: u8) -> u32 {
	return u32((v >> 4) * 10 + (v & 0x0F))
}

bin_to_bcd :: proc(v: u32) -> u8 {
	return u8(((v / 10) << 4) | (v % 10))
}

cdrom_load_sector :: proc(cd: ^Cdrom, lba: u32) -> bool {
	if !cd.has_disc {
		return false
	}
	offset := int(lba) * SECTOR_RAW_SIZE
	if offset + SECTOR_RAW_SIZE > len(cd.disc_data) {
		return false
	}

	whole_sector := (cd.mode & (1 << 5)) != 0
	if whole_sector {
		// 2340 bytes starting after 12-byte sync header
		copy(cd.data_buf[:2340], cd.disc_data[offset + 12:offset + 2352])
		cd.data_len = 2340
	} else {
		// 2048 bytes user data starting at byte 24 (Mode 2 Form 1)
		copy(
			cd.data_buf[:SECTOR_USER_SIZE],
			cd.disc_data[offset + 24:offset + 24 + SECTOR_USER_SIZE],
		)
		cd.data_len = SECTOR_USER_SIZE
	}
	cd.data_pos = 0
	return true
}

cdrom_read_data_byte :: proc(cd: ^Cdrom) -> u8 {
	if cd.data_pos < cd.data_len {
		b := cd.data_buf[cd.data_pos]
		cd.data_pos += 1
		return b
	}
	return 0
}

cdrom_read_data_word :: proc(cd: ^Cdrom) -> u32 {
	b0 := u32(cdrom_read_data_byte(cd))
	b1 := u32(cdrom_read_data_byte(cd))
	b2 := u32(cdrom_read_data_byte(cd))
	b3 := u32(cdrom_read_data_byte(cd))
	return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

cdrom_read :: proc(cd: ^Cdrom, paddr: u32) -> u8 {
	reg := paddr & 0x3
	switch reg {
	case 0:
		return cdrom_status_reg(cd)
	case 1:
		if cd.resp_pos < cd.resp_len {
			b := cd.resp_fifo[cd.resp_pos]
			cd.resp_pos += 1
			return b
		}
		return 0
	case 2:
		return cdrom_read_data_byte(cd)
	case 3:
		if (cd.index & 1) == 0 {
			return cd.irq_enable
		}
		return cd.irq_flag | 0xE0
	}
	return 0
}

cdrom_write :: proc(bus: ^Bus, paddr: u32, val: u8) {
	cd := &bus.cdrom
	reg := paddr & 0x3

	switch reg {
	case 0:
		cd.index = val & 0x03

	case 1:
		switch cd.index {
		case 0:
			cdrom_execute_command(bus, val)
		case 1:
		// Sound map data out (stub)
		case 2:
		// Sound map coding info (stub)
		case 3:
		// Audio volume right-to-right (stub)
		}

	case 2:
		switch cd.index {
		case 0:
			if cd.param_len < 16 {
				cd.param_fifo[cd.param_len] = val
				cd.param_len += 1
			}
		case 1:
			cd.irq_enable = val & 0x1F
			if (cd.irq_flag & cd.irq_enable) != 0 {
				bus.i_stat |= (1 << 2) // IRQ2
			}
		}

	case 3:
		switch cd.index {
		case 0:
			// Request register: bit 7 = BFRD (want data)
			if (val & (1 << 7)) == 0 {
				cd.data_pos = 0
				cd.data_len = 0
			}
		case 1:
			// Acknowledge interrupt flags
			cd.irq_flag &= ~(val & 0x1F)
			if (val & (1 << 6)) != 0 {
				cd.param_len = 0
			}
		}
	}
}

cdrom_trigger_irq :: proc(bus: ^Bus, irq: u8) {
	cd := &bus.cdrom
	cd.irq_flag = (cd.irq_flag & 0xE0) | (irq & 0x1F)
	if (cd.irq_flag & cd.irq_enable) != 0 {
		bus.i_stat |= (1 << 2) // IRQ2 = CD-ROM
	}
}

cdrom_execute_command :: proc(bus: ^Bus, cmd: u8) {
	cd := &bus.cdrom
	defer cd.param_len = 0

	switch cmd {
	case 0x01:
		// Getstat
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)

	case 0x02:
		// Setloc (MM, SS, FF in BCD)
		if cd.param_len >= 3 {
			mm := bcd_to_bin(cd.param_fifo[0])
			ss := bcd_to_bin(cd.param_fifo[1])
			ff := bcd_to_bin(cd.param_fifo[2])
			total_frames := (mm * 60 + ss) * 75 + ff
			cd.seek_lba = total_frames - 150 if total_frames >= 150 else 0
		}
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)

	case 0x06, 0x1B:
		// ReadN / ReadS
		cd.cur_lba = cd.seek_lba
		cd.reading = true
		cd.read_cycles = 0
		cd.stat_code = 0x22 // Motor on + Reading
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)

	case 0x08:
		// Stop
		cd.reading = false
		cd.stat_code = 0x00
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)
		cdrom_queue_second_resp(cd, 2, 10_000, cd.stat_code)

	case 0x09:
		// Pause
		cd.reading = false
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)
		cd.stat_code = 0x02
		cdrom_queue_second_resp(cd, 2, 10_000, cd.stat_code)

	case 0x0A:
		// Init
		cd.reading = false
		cd.mode = 0x20
		cd.stat_code = 0x02
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)
		cdrom_queue_second_resp(cd, 2, 10_000, cd.stat_code)

	case 0x0B:
		// Mute
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)

	case 0x0C:
		// Demute
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)

	case 0x0E:
		// Setmode
		if cd.param_len >= 1 {
			cd.mode = cd.param_fifo[0]
		}
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)

	case 0x15, 0x16:
		// SeekL / SeekP
		cd.cur_lba = cd.seek_lba
		cd.stat_code = 0x42 // Motor on + Seeking
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)
		cd.stat_code = 0x02
		cdrom_queue_second_resp(cd, 2, 15_000, cd.stat_code)

	case 0x19:
		// Test
		sub := cd.param_fifo[0] if cd.param_len > 0 else 0
		if sub == 0x20 {
			// BIOS version date: 95/05/16 vC1
			cdrom_push_resp(cd, 0x95, 0x05, 0x16, 0xC1)
		} else {
			cdrom_push_resp(cd, cd.stat_code)
		}
		cdrom_trigger_irq(bus, 3)

	case 0x1A:
		// GetID
		if cd.has_disc {
			cdrom_push_resp(cd, cd.stat_code)
			cdrom_trigger_irq(bus, 3)
			// Licensed Mode 2 disc ("SCEA")
			cdrom_queue_second_resp(cd, 2, 15_000, 0x02, 0x00, 0x20, 0x00, 'S', 'C', 'E', 'A')
		} else {
			// No disc (Door open / error INT5)
			cdrom_push_resp(cd, 0x08)
			cdrom_trigger_irq(bus, 3)
			cdrom_queue_second_resp(cd, 5, 10_000, 0x08, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00)
		}

	case 0x1E:
		// ReadTOC
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)
		cdrom_queue_second_resp(cd, 2, 15_000, cd.stat_code)

	case:
		cdrom_push_resp(cd, cd.stat_code)
		cdrom_trigger_irq(bus, 3)
	}
}

cdrom_tick :: proc(bus: ^Bus, cycles: u32) {
	cd := &bus.cdrom

	// Handle delayed second response (INT2 / INT5)
	if cd.pending_irq != 0 && (cd.irq_flag & 0x1F) == 0 {
		if cd.pending_delay <= cycles {
			cd.pending_delay = 0
			cd.resp_pos = 0
			cd.resp_len = cd.pending_len
			for i in 0 ..< cd.pending_len {
				cd.resp_fifo[i] = cd.pending_resp[i]
			}
			irq := cd.pending_irq
			cd.pending_irq = 0
			cdrom_trigger_irq(bus, irq)
		} else {
			cd.pending_delay -= cycles
		}
	}

	// Stream sectors when reading (150 sectors/sec @ 2x speed = ~225,792 cycles/sector)
	if cd.reading {
		sector_cycles: u32 = 225_792 if (cd.mode & (1 << 7)) != 0 else 451_584
		cd.read_cycles += cycles
		if cd.read_cycles >= sector_cycles {
			cd.read_cycles -= sector_cycles
			if cdrom_load_sector(cd, cd.cur_lba) {
				cd.cur_lba += 1
				cdrom_push_resp(cd, cd.stat_code)
				cdrom_trigger_irq(bus, 1) // INT1 = Data Ready
			} else {
				cd.reading = false
			}
		}
	}
}
