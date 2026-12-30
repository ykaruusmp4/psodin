package psodin

import "core:fmt"
import "core:os"

main :: proc() {
	bus := new(Bus)
	defer free(bus)

	if !bus_load_bios(bus, "bios/SCPH1001.BIN") {
		os.exit(1)
	}

	// PS1 boots at 0xBFC00000 (KSEG1 -> 0x1FC00000)
	first_instruction := bus_read32(bus, 0xBFC00000)
	fmt.printfln(
		"BIOS loaded successfully! First instruction at 0xBFC00000: 0x%08X",
		first_instruction,
	)
}
