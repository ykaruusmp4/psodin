package psodin

import "core:fmt"
import "core:os"

main :: proc() {
	bus := new(Bus)
	defer free(bus)

	if !bus_load_bios(bus, "bios/SCPH1001.BIN") {
		os.exit(1)
	}

	cpu := new(Cpu)
	defer free(cpu)
	cpu_init(cpu, bus)

	steps := 0
	for cpu_step(cpu) {
		steps += 1
	}

	fmt.printfln("Stopped after %d instructions.", steps)
}
