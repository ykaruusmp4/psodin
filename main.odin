package psodin

import "core:fmt"
import "core:os"
import "core:time"

C_RESET :: "\x1b[0m"
C_BOLD :: "\x1b[1m"
C_DIM :: "\x1b[2m"
C_RED :: "\x1b[31m"
C_GREEN :: "\x1b[32m"
C_YELLOW :: "\x1b[33m"
C_MAGENTA :: "\x1b[35m"
C_CYAN :: "\x1b[36m"
C_WHITE :: "\x1b[37m"
C_GRAY :: "\x1b[90m"

MAX_STEPS :: 60_000_000

banner :: proc() {
	fmt.println()
	fmt.println(
		C_CYAN +
		C_BOLD +
		"  ╔══════════════════════════════════════════════════════════════╗" +
		C_RESET,
	)
	fmt.println(
		C_CYAN +
		C_BOLD +
		"  ║" +
		C_MAGENTA +
		"                PS1 EMULATOR — ODIN EDITION                  " +
		C_RESET +
		C_CYAN +
		C_BOLD +
		"║" +
		C_RESET,
	)
	fmt.println(
		C_CYAN +
		C_BOLD +
		"  ║" +
		C_GRAY +
		"                Sony PlayStation (R3000A CPU)                 " +
		C_RESET +
		C_CYAN +
		C_BOLD +
		"║" +
		C_RESET,
	)
	fmt.println(
		C_CYAN +
		C_BOLD +
		"  ╚══════════════════════════════════════════════════════════════╝" +
		C_RESET,
	)
	fmt.println()
}

section :: proc(title: string) {
	fmt.printfln("%s%s▸ %s%s", C_BOLD, C_CYAN, title, C_RESET)
}

ok :: proc(msg: string) {
	fmt.printfln("  %s✓ %s%s", C_GREEN, msg, C_RESET)
}

fail :: proc(msg: string) {
	fmt.printfln("  %s✗ %s%s", C_RED, msg, C_RESET)
}

info :: proc(label, value: string) {
	fmt.printfln("  %s%-14s%s %s%s%s", C_BOLD, label, C_RESET, C_WHITE, value, C_RESET)
}

progress :: proc(steps, max_steps: int) {
	pct := f64(steps) / f64(max_steps) * 100.0
	bar_w := 34
	filled := int(pct / 100.0 * f64(bar_w))

	fmt.printf("\r  %s[", C_GRAY)
	for i in 0 ..< bar_w {
		if i < filled {
			fmt.printf("%s█%s", C_GREEN, C_GRAY)
		} else {
			fmt.printf("%s░%s", C_DIM, C_GRAY)
		}
	}
	fmt.printf(
		"] %s%5.1f%%%s  %s%d%s / %s%d%s",
		C_WHITE,
		pct,
		C_RESET,
		C_YELLOW,
		steps,
		C_RESET,
		C_GRAY,
		max_steps,
		C_RESET,
	)
}

summary_box :: proc(timed_out: bool, steps: int, pc: u32, elapsed: f64, gp0: u64, gp1: u64) {
	fmt.println()
	fmt.println(
		C_CYAN +
		C_BOLD +
		"  ┌──────────────────────────────────────────────────────────────┐" +
		C_RESET,
	)
	fmt.println(
		C_CYAN +
		C_BOLD +
		"  │" +
		C_WHITE +
		"                        EXECUTION SUMMARY                       " +
		C_RESET +
		C_CYAN +
		C_BOLD +
		"│" +
		C_RESET,
	)
	fmt.println(
		C_CYAN +
		C_BOLD +
		"  └──────────────────────────────────────────────────────────────┘" +
		C_RESET,
	)

	status :=
		C_YELLOW + "⚠ STEP LIMIT REACHED" + C_RESET if timed_out else C_GREEN + "✓ STOPPED ON OPCODE" + C_RESET

	fmt.printfln("  %sStatus:%s        %s", C_BOLD, C_RESET, status)
	fmt.printfln("  %sInstructions:%s  %s%d%s", C_BOLD, C_RESET, C_WHITE, steps, C_RESET)
	fmt.printfln("  %sFinal PC:%s      %s0x%08X%s", C_BOLD, C_RESET, C_YELLOW, pc, C_RESET)

	if elapsed > 0 {
		mips := f64(steps) / elapsed / 1_000_000.0
		fmt.printfln("  %sElapsed:%s       %s%.3f s%s", C_BOLD, C_RESET, C_WHITE, elapsed, C_RESET)
		fmt.printfln("  %sSpeed:%s         %s%.2f MIPS%s", C_BOLD, C_RESET, C_WHITE, mips, C_RESET)
	}
	fmt.printfln("  %sGP0 Writes:%s    %s%d%s", C_BOLD, C_RESET, C_CYAN, gp0, C_RESET)
	fmt.printfln("  %sGP1 Writes:%s    %s%d%s", C_BOLD, C_RESET, C_CYAN, gp1, C_RESET)
	fmt.println()
}

dump_vram_ppm :: proc(gpu: ^Gpu, path: string) {
	f, err := os.open(path, os.O_WRONLY | os.O_CREATE | os.O_TRUNC, os.perm_number(0o644))
	if err != nil {
		fail(fmt.tprintf("Failed to write VRAM dump '%s'", path))
		return
	}
	defer os.close(f)

	fmt.fprintfln(f, "P6\n%d %d\n255", VRAM_WIDTH, VRAM_HEIGHT)
	row: [VRAM_WIDTH * 3]u8
	for y in 0 ..< VRAM_HEIGHT {
		for x in 0 ..< VRAM_WIDTH {
			px := gpu.vram[y * VRAM_WIDTH + x]
			row[x * 3 + 0] = u8((px & 0x1F) << 3)
			row[x * 3 + 1] = u8(((px >> 5) & 0x1F) << 3)
			row[x * 3 + 2] = u8(((px >> 10) & 0x1F) << 3)
		}
		os.write(f, row[:])
	}
	ok(
		fmt.tprintf(
			"VRAM dumped to %s%s%s (%dx%d)",
			C_CYAN,
			path,
			C_RESET,
			VRAM_WIDTH,
			VRAM_HEIGHT,
		),
	)
}

main :: proc() {
	banner()

	section("Loading BIOS")
	bus := new(Bus)
	defer free(bus)

	bios_path := "bios/SCPH1001.BIN"
	if !bus_load_bios(bus, bios_path) {
		fail(fmt.tprintf("Failed to load BIOS from '%s'", bios_path))
		os.exit(1)
	}
	ok(fmt.tprintf("BIOS loaded: %s%s%s (%d bytes)", C_CYAN, bios_path, C_RESET, BIOS_SIZE))
	fmt.println()

	section("Initializing CPU")
	cpu := new(Cpu)
	defer free(cpu)
	cpu_init(cpu, bus)

	info("Boot vector:", fmt.tprintf("0x%08X", cpu.pc))
	info("Next PC:", fmt.tprintf("0x%08X", cpu.next_pc))
	fmt.println()

	section("Executing")
	fmt.println()

	start := time.now()
	steps := 0
	halted := false

	for steps < MAX_STEPS {
		if !cpu_step(cpu) {
			halted = true
			break
		}
		steps += 1

		if steps % 250_000 == 0 {
			progress(steps, MAX_STEPS)
		}
	}

	elapsed := time.duration_seconds(time.since(start))
	fmt.printf("\r%s\r", "                                                                      ")

	timed_out := !halted && steps == MAX_STEPS
	if timed_out {
		cpu_dump(cpu, cpu.pc, bus_read32(bus, cpu.pc))
	}

	summary_box(timed_out, steps, cpu.pc, elapsed, bus.dma.gp0_writes, bus.dma.gp1_writes)
	dump_vram_ppm(&bus.gpu, "vram.ppm")
}
