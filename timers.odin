package psodin

Timer :: struct {
	counter:    u16,
	mode:       u16,
	target:     u16,
	sub_cycles: u32,
	irq_fired:  bool,
}

Timers :: struct {
	t: [3]Timer,
}

timers_init :: proc(timers: ^Timers) {
	for i in 0 ..< 3 {
		timers.t[i].mode = (1 << 10) // Bit 10 = 1 (IRQ not requested)
	}
}

timers_read :: proc(timers: ^Timers, paddr: u32) -> u32 {
	idx := (paddr >> 4) & 0x3
	reg := paddr & 0xF
	if idx >= 3 {
		return 0
	}

	tm := &timers.t[idx]
	switch reg {
	case 0x0:
		return u32(tm.counter)
	case 0x4:
		val := tm.mode
		// Bits 11 (Reached Target) and 12 (Reached Overflow) are cleared on read
		tm.mode &= ~u16((1 << 11) | (1 << 12))
		return u32(val)
	case 0x8:
		return u32(tm.target)
	}
	return 0
}

timers_write :: proc(timers: ^Timers, paddr: u32, val: u32) {
	idx := (paddr >> 4) & 0x3
	reg := paddr & 0xF
	if idx >= 3 {
		return
	}

	tm := &timers.t[idx]
	v := u16(val & 0xFFFF)

	switch reg {
	case 0x0:
		tm.counter = v
		tm.sub_cycles = 0
	case 0x4:
		// Writing to Mode resets counter to 0, sets bit 10 (no IRQ), preserves read-only bits 11-12
		ro := tm.mode & ((1 << 11) | (1 << 12))
		tm.mode = (v & ~u16((1 << 10) | (1 << 11) | (1 << 12))) | (1 << 10) | ro
		tm.counter = 0
		tm.sub_cycles = 0
		tm.irq_fired = false
	case 0x8:
		tm.target = v
	}
}

timers_tick :: proc(bus: ^Bus, cycles: u32) {
	for i in 0 ..< 3 {
		tm := &bus.timers.t[i]
		clk_src := (tm.mode >> 8) & 3

		// Determine clock divider based on timer index and clock source
		div: u32 = 1
		switch i {
		case 0:
			// Dotclock approx ~5 cycles per pixel on 640px mode
			div = 5 if (clk_src == 1 || clk_src == 3) else 1
		case 1:
			// HBlank (~2152 CPU cycles per scanline in NTSC)
			div = 2152 if (clk_src == 1 || clk_src == 3) else 1
		case 2:
			// System Clock / 8
			div = 8 if (clk_src == 2 || clk_src == 3) else 1
		}

		tm.sub_cycles += cycles
		ticks := tm.sub_cycles / div
		if ticks == 0 {
			continue
		}
		tm.sub_cycles %= div

		reset_on_target := (tm.mode & (1 << 3)) != 0
		irq_on_target := (tm.mode & (1 << 4)) != 0
		irq_on_ovf := (tm.mode & (1 << 5)) != 0
		repeat_irq := (tm.mode & (1 << 6)) != 0

		for _ in 0 ..< ticks {
			tm.counter += 1

			if tm.counter == tm.target && tm.target > 0 {
				tm.mode |= (1 << 11) // Reached Target flag
				if irq_on_target && (repeat_irq || !tm.irq_fired) {
					tm.irq_fired = true
					tm.mode &= ~u16(1 << 10)
					bus.i_stat |= (1 << u32(4 + i)) // IRQ4, IRQ5, IRQ6
				}
				if reset_on_target {
					tm.counter = 0
				}
			}

			if tm.counter == 0 {
				// Wrapped around 0xFFFF -> 0x0000
				tm.mode |= (1 << 12) // Reached Overflow flag
				if irq_on_ovf && (repeat_irq || !tm.irq_fired) {
					tm.irq_fired = true
					tm.mode &= ~u16(1 << 10)
					bus.i_stat |= (1 << u32(4 + i))
				}
			}
		}
	}
}
