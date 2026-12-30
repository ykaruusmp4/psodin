package psodin

import "core:fmt"
import "core:os"

RAM_SIZE :: 2 * 1024 * 1024 // 2 MB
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

// Convert virtual address (KUSEG, KSEG0, KSEG1) to physical address
mask_region :: proc(addr: u32) -> u32 {
	return addr & 0x1FFFFFFF
}

bus_read32 :: proc(bus: ^Bus, vaddr: u32) -> u32 {
	paddr := mask_region(vaddr)

	switch {
	case paddr < RAM_SIZE:
		return(
			u32(bus.ram[paddr]) |
			(u32(bus.ram[paddr + 1]) << 8) |
			(u32(bus.ram[paddr + 2]) << 16) |
			(u32(bus.ram[paddr + 3]) << 24) \
		)

	case paddr >= 0x1F800000 && paddr < 0x1F800000 + SCRATCHPAD_SIZE:
		offset := paddr - 0x1F800000
		return(
			u32(bus.scratchpad[offset]) |
			(u32(bus.scratchpad[offset + 1]) << 8) |
			(u32(bus.scratchpad[offset + 2]) << 16) |
			(u32(bus.scratchpad[offset + 3]) << 24) \
		)

	case paddr >= 0x1FC00000 && paddr < 0x1FC00000 + BIOS_SIZE:
		offset := paddr - 0x1FC00000
		return(
			u32(bus.bios[offset]) |
			(u32(bus.bios[offset + 1]) << 8) |
			(u32(bus.bios[offset + 2]) << 16) |
			(u32(bus.bios[offset + 3]) << 24) \
		)

	case:
		fmt.eprintfln("Unmapped 32-bit read at: 0x%08X (physical: 0x%08X)", vaddr, paddr)
		return 0
	}
}
