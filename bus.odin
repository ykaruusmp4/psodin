package psodin

import "core:fmt"
import "core:os"

RAM_SIZE :: 2 * 1024 * 1024 // 2 MB physical RAM
RAM_WINDOW_SIZE :: 8 * 1024 * 1024 // 8 MB mirrored RAM address window
SCRATCHPAD_SIZE :: 1024 // 1 KB
BIOS_SIZE :: 512 * 1024 // 512 KB

Bus :: struct {
	ram:        [RAM_SIZE]u8,
	scratchpad: [SCRATCHPAD_SIZE]u8,
	bios:       [BIOS_SIZE]u8,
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
	return true
}

mask_region :: proc(addr: u32) -> u32 {
	// KSEG2 (0xFFFE0000+) is not masked by 0x1FFFFFFF
	if addr >= 0xFFFE0000 {
		return addr
	}
	return addr & 0x1FFFFFFF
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
		// Open bus / unmapped RAM expansion region (8MB .. 496MB)
		return 0

	case paddr >= 0x1F000000 && paddr < 0x1F080000:
		// Expansion Region 1 (returns 0xFF when nothing is connected)
		return 0xFF

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		return bus.scratchpad[paddr - 0x1F800000]

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		// I/O Ports stub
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
		// Open bus / unmapped RAM expansion region (8MB .. 496MB)
		return

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		bus.scratchpad[paddr - 0x1F800000] = val

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		// I/O Ports stub
		return

	case paddr >= 0x1F802000 && paddr < 0x1F803000:
		// Expansion Region 2 (DUART / POST status)
		if paddr == 0x1F802041 {
			// BIOS POST boot stage indicator
		}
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
		idx := ram_index(paddr)
		return u16(bus.ram[idx]) | (u16(bus.ram[idx + 1]) << 8)

	case paddr < 0x1F000000:
		// Open bus / unmapped RAM expansion region (8MB .. 496MB)
		return 0

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		return u16(bus.scratchpad[offset]) | (u16(bus.scratchpad[offset + 1]) << 8)

	case paddr >= 0x1F801C00 && paddr < 0x1F801E80:
		// SPU registers stub
		return 0

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		// General I/O registers stub
		return 0

	case paddr >= 0x1FC00000 && paddr < 0x1FC00000 + BIOS_SIZE:
		offset := paddr - 0x1FC00000
		return u16(bus.bios[offset]) | (u16(bus.bios[offset + 1]) << 8)

	case:
		fmt.eprintfln("Unmapped 16-bit read at: 0x%08X (physical: 0x%08X)", vaddr, paddr)
		return 0
	}
}

bus_write16 :: proc(bus: ^Bus, vaddr: u32, val: u16) {
	paddr := mask_region(vaddr)

	switch {
	case paddr < RAM_WINDOW_SIZE:
		idx := ram_index(paddr)
		bus.ram[idx] = u8(val)
		bus.ram[idx + 1] = u8(val >> 8)

	case paddr < 0x1F000000:
		// Open bus / unmapped RAM expansion region (8MB .. 496MB)
		return

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		bus.scratchpad[offset] = u8(val)
		bus.scratchpad[offset + 1] = u8(val >> 8)

	case paddr >= 0x1F801C00 && paddr < 0x1F801E80:
		// SPU registers stub
		return

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		// General I/O registers stub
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
		idx := ram_index(paddr)
		return(
			u32(bus.ram[idx]) |
			(u32(bus.ram[idx + 1]) << 8) |
			(u32(bus.ram[idx + 2]) << 16) |
			(u32(bus.ram[idx + 3]) << 24) \
		)

	case paddr < 0x1F000000:
		// Open bus / unmapped RAM expansion region (8MB .. 496MB)
		return 0

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		return(
			u32(bus.scratchpad[offset]) |
			(u32(bus.scratchpad[offset + 1]) << 8) |
			(u32(bus.scratchpad[offset + 2]) << 16) |
			(u32(bus.scratchpad[offset + 3]) << 24) \
		)

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		// I/O registers stub (Memory Control, Interrupts, DMA, Timers, GPU)
		return 0

	case paddr >= 0x1FC00000 && paddr < 0x1FC00000 + BIOS_SIZE:
		offset := paddr - 0x1FC00000
		return(
			u32(bus.bios[offset]) |
			(u32(bus.bios[offset + 1]) << 8) |
			(u32(bus.bios[offset + 2]) << 16) |
			(u32(bus.bios[offset + 3]) << 24) \
		)

	case paddr == 0xFFFE0130:
		// Cache Control register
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
		idx := ram_index(paddr)
		bus.ram[idx] = u8(val)
		bus.ram[idx + 1] = u8(val >> 8)
		bus.ram[idx + 2] = u8(val >> 16)
		bus.ram[idx + 3] = u8(val >> 24)

	case paddr < 0x1F000000:
		// Open bus / unmapped RAM expansion region (8MB .. 496MB)
		return

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		bus.scratchpad[offset] = u8(val)
		bus.scratchpad[offset + 1] = u8(val >> 8)
		bus.scratchpad[offset + 2] = u8(val >> 16)
		bus.scratchpad[offset + 3] = u8(val >> 24)

	case paddr >= 0x1F801000 && paddr < 0x1F802000:
		// I/O registers stub (Memory Control, RAM Size, Interrupts, DMA, Timers, GPU)
		return

	case paddr == 0xFFFE0130:
		// Cache Control register
		return

	case:
		fmt.eprintfln("Unmapped 32-bit write at: 0x%08X (val: 0x%08X)", vaddr, val)
	}
}
