package psodin

import "core:fmt"
import "core:os"

main :: proc() {
	bus := new(Bus)
	defer free(bus)

	bios_path := "bios/SCPH1001.BIN"
	if !bus_load_bios(bus, bios_path) {
		os.exit(1)
	}
	fmt.printfln("\x1b[1;32m[OK]\x1b[0m Loaded BIOS from \x1b[36m%s\x1b[0m", bios_path)

	cpu := new(Cpu)
	defer free(cpu)
	cpu_init(cpu, bus)

	steps := 0
	for cpu_step(cpu) {
		steps += 1
	}

	fmt.printfln(
		"\n\x1b[1;33m[SUMMARY]\x1b[0m Executed \x1b[1m%d\x1b[0m instructions before halting.",
		steps,
	)
}
