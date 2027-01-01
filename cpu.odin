package psodin

import "core:fmt"

EXC_INTERRUPT :: 0x00
EXC_SYSCALL :: 0x08

Cpu :: struct {
	regs:          [32]u32, // General-purpose registers ($r0..$r31)
	pc:            u32, // Current Program Counter
	next_pc:       u32, // Next PC (handles branch delay slot)
	hi:            u32, // Multiplication/Division high result
	lo:            u32, // Multiplication/Division low result
	cop0:          [32]u32, // System Control Coprocessor (COP0) registers
	gte:           Gte, // Geometry Transformation Engine (COP2)
	in_delay_slot: bool, // True if current instruction is in a branch delay slot
	bus:           ^Bus,
}

cpu_init :: proc(cpu: ^Cpu, bus: ^Bus) {
	cpu.regs = {}
	cpu.cop0 = {}
	cpu.gte = {}
	cpu.regs = {}
	cpu.cop0 = {}
	cpu.hi = 0
	cpu.lo = 0
	cpu.in_delay_slot = false
	cpu.bus = bus

	// PS1 CPU boots at 0xBFC00000
	cpu.pc = 0xBFC00000
	cpu.next_pc = cpu.pc + 4
}

cpu_set_reg :: proc(cpu: ^Cpu, index: u32, val: u32) {
	cpu.regs[index] = val
	cpu.regs[0] = 0 // $zero is always 0
}

cpu_exception :: proc(cpu: ^Cpu, cause: u32, epc: u32, is_delay_slot: bool) {
	// Shift mode bits [5:0] left by 2 (disabling interrupts and entering kernel mode)
	mode := cpu.cop0[12] & 0x3F
	cpu.cop0[12] = (cpu.cop0[12] & ~u32(0x3F)) | ((mode << 2) & 0x3F)

	// Set Cause register (bits [6:2] = exception code, bit 31 = Branch Delay)
	cpu.cop0[13] = (cpu.cop0[13] & ~u32(0x8000007C)) | (cause << 2)
	if is_delay_slot {
		cpu.cop0[14] = epc - 4
		cpu.cop0[13] |= (1 << 31)
	} else {
		cpu.cop0[14] = epc
	}

	// Exception vector depends on BEV bit (bit 22 of COP0 SR)
	handler: u32 = 0xBFC00180 if (cpu.cop0[12] & (1 << 22)) != 0 else 0x80000080
	cpu.pc = handler
	cpu.next_pc = handler + 4
}

cpu_step :: proc(cpu: ^Cpu) -> bool {
	// Sync external IRQ line with COP0 Cause bit 10 (IP2)
	if bus_irq_pending(cpu.bus) {
		cpu.cop0[13] |= (1 << 10)
	} else {
		cpu.cop0[13] &= ~u32(1 << 10)
	}

	// Trigger hardware interrupt if IEc (bit 0) and IM2 (bit 10) are enabled in COP0 SR
	if (cpu.cop0[12] & 0x0401) == 0x0401 && bus_irq_pending(cpu.bus) {
		cpu_exception(cpu, EXC_INTERRUPT, cpu.pc, cpu.in_delay_slot)
		cpu.in_delay_slot = false
		bus_tick(cpu.bus, 2)
		return true
	}

	current_pc := cpu.pc
	// Intercept BIOS TTY output (putchar)
	masked_pc := mask_region(current_pc)
	if (masked_pc == 0x000000A0 && cpu.regs[9] == 0x3C) ||
	   (masked_pc == 0x000000B0 && cpu.regs[9] == 0x3D) {
		ch := u8(cpu.regs[4] & 0xFF)
		fmt.printf("%c", ch)
	}
	instruction := bus_read32(cpu.bus, current_pc)

	is_delay_slot := cpu.in_delay_slot
	cpu.in_delay_slot = false

	// Advance PC for normal sequential execution
	cpu.pc = cpu.next_pc
	cpu.next_pc += 4

	opcode := instruction >> 26
	rs := (instruction >> 21) & 0x1F
	rt := (instruction >> 16) & 0x1F
	rd := (instruction >> 11) & 0x1F
	shamt := (instruction >> 6) & 0x1F
	funct := instruction & 0x3F
	imm := instruction & 0xFFFF
	imm_se := u32(i32(i16(imm))) // Sign-extended 16-bit immediate
	target := instruction & 0x03FFFFFF

	switch opcode {
	case 0x00:
		// SPECIAL (R-Type instructions)
		switch funct {
		case 0x00:
			// SLL (also NOP when instruction == 0x00000000)
			cpu_set_reg(cpu, rd, cpu.regs[rt] << shamt)

		case 0x02:
			// SRL (Shift Right Logical)
			cpu_set_reg(cpu, rd, cpu.regs[rt] >> shamt)

		case 0x03:
			// SRA (Shift Right Arithmetic)
			cpu_set_reg(cpu, rd, u32(i32(cpu.regs[rt]) >> shamt))

		case 0x04:
			// SLLV (Shift Left Logical Variable)
			cpu_set_reg(cpu, rd, cpu.regs[rt] << (cpu.regs[rs] & 0x1F))

		case 0x06:
			// SRLV (Shift Right Logical Variable)
			cpu_set_reg(cpu, rd, cpu.regs[rt] >> (cpu.regs[rs] & 0x1F))

		case 0x07:
			// SRAV (Shift Right Arithmetic Variable)
			cpu_set_reg(cpu, rd, u32(i32(cpu.regs[rt]) >> (cpu.regs[rs] & 0x1F)))

		case 0x08:
			// JR
			cpu.next_pc = cpu.regs[rs]
			cpu.in_delay_slot = true

		case 0x09:
			// JALR (Jump And Link Register)
			target_addr := cpu.regs[rs]
			cpu_set_reg(cpu, rd, cpu.next_pc)
			cpu.next_pc = target_addr
			cpu.in_delay_slot = true

		case 0x0C:
			// SYSCALL
			cpu_exception(cpu, EXC_SYSCALL, current_pc, is_delay_slot)
			bus_tick(cpu.bus, 2)
			return true

		case 0x10:
			// MFHI (Move From HI)
			cpu_set_reg(cpu, rd, cpu.hi)

		case 0x11:
			// MTHI (Move To HI)
			cpu.hi = cpu.regs[rs]

		case 0x12:
			// MFLO (Move From LO)
			cpu_set_reg(cpu, rd, cpu.lo)

		case 0x13:
			// MTLO (Move To LO)
			cpu.lo = cpu.regs[rs]

		case 0x18:
			// MULT (Signed Multiply)
			res := u64(i64(i32(cpu.regs[rs])) * i64(i32(cpu.regs[rt])))
			cpu.lo = u32(res)
			cpu.hi = u32(res >> 32)

		case 0x19:
			// MULTU (Unsigned Multiply)
			res := u64(cpu.regs[rs]) * u64(cpu.regs[rt])
			cpu.lo = u32(res)
			cpu.hi = u32(res >> 32)

		case 0x1A:
			// DIV (Signed Divide)
			n := i32(cpu.regs[rs])
			d := i32(cpu.regs[rt])
			if d == 0 {
				cpu.lo = 0xFFFFFFFF if n >= 0 else 1
				cpu.hi = u32(n)
			} else if u32(n) == 0x80000000 && d == -1 {
				cpu.lo = 0x80000000
				cpu.hi = 0
			} else {
				cpu.lo = u32(n / d)
				cpu.hi = u32(n % d)
			}

		case 0x1B:
			// DIVU (Unsigned Divide)
			n := cpu.regs[rs]
			d := cpu.regs[rt]
			if d == 0 {
				cpu.lo = 0xFFFFFFFF
				cpu.hi = n
			} else {
				cpu.lo = n / d
				cpu.hi = n % d
			}

		case 0x20:
			// ADD (TODO: trigger overflow exception when needed)
			cpu_set_reg(cpu, rd, cpu.regs[rs] + cpu.regs[rt])

		case 0x21:
			// ADDU
			cpu_set_reg(cpu, rd, cpu.regs[rs] + cpu.regs[rt])

		case 0x22:
			// SUB (TODO: trigger overflow exception when needed)
			cpu_set_reg(cpu, rd, cpu.regs[rs] - cpu.regs[rt])

		case 0x23:
			// SUBU
			cpu_set_reg(cpu, rd, cpu.regs[rs] - cpu.regs[rt])

		case 0x24:
			// AND
			cpu_set_reg(cpu, rd, cpu.regs[rs] & cpu.regs[rt])

		case 0x25:
			// OR
			cpu_set_reg(cpu, rd, cpu.regs[rs] | cpu.regs[rt])

		case 0x26:
			// XOR
			cpu_set_reg(cpu, rd, cpu.regs[rs] ~ cpu.regs[rt])

		case 0x27:
			// NOR
			cpu_set_reg(cpu, rd, ~(cpu.regs[rs] | cpu.regs[rt]))

		case 0x2A:
			// SLT (Set on Less Than - signed)
			val: u32 = 1 if i32(cpu.regs[rs]) < i32(cpu.regs[rt]) else 0
			cpu_set_reg(cpu, rd, val)

		case 0x2B:
			// SLTU
			val: u32 = 1 if cpu.regs[rs] < cpu.regs[rt] else 0
			cpu_set_reg(cpu, rd, val)

		case:
			cpu_dump(cpu, current_pc, instruction)
			return false
		}

	case 0x01:
		// REGIMM (BCOND)
		cond := i32(cpu.regs[rs])
		switch rt {
		case 0x00:
			// BLTZ
			if cond < 0 {
				cpu.next_pc = cpu.pc + (imm_se << 2)
			}
			cpu.in_delay_slot = true

		case 0x01:
			// BGEZ
			if cond >= 0 {
				cpu.next_pc = cpu.pc + (imm_se << 2)
			}
			cpu.in_delay_slot = true

		case 0x10:
			// BLTZAL
			cpu_set_reg(cpu, 31, cpu.next_pc)
			if cond < 0 {
				cpu.next_pc = cpu.pc + (imm_se << 2)
			}
			cpu.in_delay_slot = true

		case 0x11:
			// BGEZAL
			cpu_set_reg(cpu, 31, cpu.next_pc)
			if cond >= 0 {
				cpu.next_pc = cpu.pc + (imm_se << 2)
			}
			cpu.in_delay_slot = true

		case 0x12:
			// COP2 (GTE)
			if (instruction & (1 << 25)) != 0 {
				gte_execute(&cpu.gte, instruction & 0x01FFFFFF)
			} else {
				switch rs {
				case 0x00:
					// MFC2
					cpu_set_reg(cpu, rt, gte_read_data(&cpu.gte, rd))
				case 0x02:
					// CFC2
					cpu_set_reg(cpu, rt, gte_read_ctrl(&cpu.gte, rd))
				case 0x04:
					// MTC2
					gte_write_data(&cpu.gte, rd, cpu.regs[rt])
				case 0x06:
					// CTC2
					gte_write_ctrl(&cpu.gte, rd, cpu.regs[rt])
				case:
					cpu_dump(cpu, current_pc, instruction)
					return false
				}
			}

		case 0x32:
			// LWC2 (Load Word to GTE data register)
			if (cpu.cop0[12] & 0x00010000) != 0 {
				bus_tick(cpu.bus, 2)
				return true
			}
			addr := cpu.regs[rs] + imm_se
			gte_write_data(&cpu.gte, rt, bus_read32(cpu.bus, addr))

		case 0x3A:
			// SWC2 (Store Word from GTE data register)
			if (cpu.cop0[12] & 0x00010000) != 0 {
				bus_tick(cpu.bus, 2)
				return true
			}
			addr := cpu.regs[rs] + imm_se
			bus_write32(cpu.bus, addr, gte_read_data(&cpu.gte, rt))

		case:
			cpu_dump(cpu, current_pc, instruction)
			return false
		}

	case 0x02:
		// J
		cpu.next_pc = (cpu.pc & 0xF0000000) | (target << 2)
		cpu.in_delay_slot = true

	case 0x03:
		// JAL
		cpu_set_reg(cpu, 31, cpu.next_pc)
		cpu.next_pc = (cpu.pc & 0xF0000000) | (target << 2)
		cpu.in_delay_slot = true

	case 0x04:
		// BEQ
		if cpu.regs[rs] == cpu.regs[rt] {
			cpu.next_pc = cpu.pc + (imm_se << 2)
		}
		cpu.in_delay_slot = true

	case 0x05:
		// BNE
		if cpu.regs[rs] != cpu.regs[rt] {
			cpu.next_pc = cpu.pc + (imm_se << 2)
		}
		cpu.in_delay_slot = true

	case 0x06:
		// BLEZ (Branch on Less Than or Equal to Zero)
		if i32(cpu.regs[rs]) <= 0 {
			cpu.next_pc = cpu.pc + (imm_se << 2)
		}
		cpu.in_delay_slot = true

	case 0x07:
		// BGTZ (Branch on Greater Than Zero)
		if i32(cpu.regs[rs]) > 0 {
			cpu.next_pc = cpu.pc + (imm_se << 2)
		}
		cpu.in_delay_slot = true

	case 0x08:
		// ADDI (TODO: trigger overflow exception when needed)
		cpu_set_reg(cpu, rt, cpu.regs[rs] + imm_se)

	case 0x09:
		// ADDIU
		cpu_set_reg(cpu, rt, cpu.regs[rs] + imm_se)

	case 0x0A:
		// SLTI (Set on Less Than Immediate - signed)
		val: u32 = 1 if i32(cpu.regs[rs]) < i32(imm_se) else 0
		cpu_set_reg(cpu, rt, val)

	case 0x0B:
		// SLTIU (Set on Less Than Immediate Unsigned)
		val: u32 = 1 if cpu.regs[rs] < imm_se else 0
		cpu_set_reg(cpu, rt, val)

	case 0x0C:
		// ANDI
		cpu_set_reg(cpu, rt, cpu.regs[rs] & imm)

	case 0x0D:
		// ORI
		cpu_set_reg(cpu, rt, cpu.regs[rs] | imm)

	case 0x0E:
		// XORI
		cpu_set_reg(cpu, rt, cpu.regs[rs] ~ imm)

	case 0x0F:
		// LUI
		cpu_set_reg(cpu, rt, imm << 16)

	case 0x10:
		// COP0
		switch rs {
		case 0x00:
			// MFC0
			cpu_set_reg(cpu, rt, cpu.cop0[rd])
		case 0x04:
			// MTC0
			cpu.cop0[rd] = cpu.regs[rt]
		case 0x10:
			// RFE (Return From Exception)
			mode := cpu.cop0[12] & 0x3F
			cpu.cop0[12] = (cpu.cop0[12] & ~u32(0x3F)) | (mode >> 2)
		case:
			cpu_dump(cpu, current_pc, instruction)
			return false
		}

	case 0x20:
		// LB (Load Byte - sign-extended)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		val := bus_read8(cpu.bus, addr)
		cpu_set_reg(cpu, rt, u32(i32(i8(val))))

	case 0x21:
		// LH (Load Halfword - signed)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		val := bus_read16(cpu.bus, addr)
		cpu_set_reg(cpu, rt, u32(i32(i16(val))))

	case 0x22:
		// LWL (Load Word Left - unaligned)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		aligned_addr := addr & ~u32(3)
		aligned_word := bus_read32(cpu.bus, aligned_addr)
		cur_val := cpu.regs[rt]

		val: u32
		switch addr & 3 {
		case 0:
			val = (cur_val & 0x00FFFFFF) | (aligned_word << 24)
		case 1:
			val = (cur_val & 0x0000FFFF) | (aligned_word << 16)
		case 2:
			val = (cur_val & 0x000000FF) | (aligned_word << 8)
		case 3:
			val = aligned_word
		}
		cpu_set_reg(cpu, rt, val)

	case 0x23:
		// LW
		if (cpu.cop0[12] & 0x00010000) != 0 {
			// Cache is isolated, ignore load
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		cpu_set_reg(cpu, rt, bus_read32(cpu.bus, addr))

	case 0x24:
		// LBU (Load Byte Unsigned)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		val := bus_read8(cpu.bus, addr)
		cpu_set_reg(cpu, rt, u32(val))

	case 0x25:
		// LHU (Load Halfword Unsigned)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		val := bus_read16(cpu.bus, addr)
		cpu_set_reg(cpu, rt, u32(val))

	case 0x26:
		// LWR (Load Word Right - unaligned)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		aligned_addr := addr & ~u32(3)
		aligned_word := bus_read32(cpu.bus, aligned_addr)
		cur_val := cpu.regs[rt]

		val: u32
		switch addr & 3 {
		case 0:
			val = aligned_word
		case 1:
			val = (cur_val & 0xFF000000) | (aligned_word >> 8)
		case 2:
			val = (cur_val & 0xFFFF0000) | (aligned_word >> 16)
		case 3:
			val = (cur_val & 0xFFFFFF00) | (aligned_word >> 24)
		}
		cpu_set_reg(cpu, rt, val)

	case 0x28:
		// SB
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		bus_write8(cpu.bus, addr, u8(cpu.regs[rt]))

	case 0x29:
		// SH
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		bus_write16(cpu.bus, addr, u16(cpu.regs[rt]))

	case 0x2A:
		// SWL (Store Word Left - unaligned)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		aligned_addr := addr & ~u32(3)
		cur_mem := bus_read32(cpu.bus, aligned_addr)
		reg_val := cpu.regs[rt]

		val: u32
		switch addr & 3 {
		case 0:
			val = (cur_mem & 0xFFFFFF00) | (reg_val >> 24)
		case 1:
			val = (cur_mem & 0xFFFF0000) | (reg_val >> 16)
		case 2:
			val = (cur_mem & 0xFF000000) | (reg_val >> 8)
		case 3:
			val = reg_val
		}
		bus_write32(cpu.bus, aligned_addr, val)

	case 0x2B:
		// SW
		if (cpu.cop0[12] & 0x00010000) != 0 {
			// Cache is isolated, ignore write
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		bus_write32(cpu.bus, addr, cpu.regs[rt])

	case 0x2E:
		// SWR (Store Word Right - unaligned)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			bus_tick(cpu.bus, 2)
			return true
		}
		addr := cpu.regs[rs] + imm_se
		aligned_addr := addr & ~u32(3)
		cur_mem := bus_read32(cpu.bus, aligned_addr)
		reg_val := cpu.regs[rt]

		val: u32
		switch addr & 3 {
		case 0:
			val = reg_val
		case 1:
			val = (cur_mem & 0x000000FF) | (reg_val << 8)
		case 2:
			val = (cur_mem & 0x0000FFFF) | (reg_val << 16)
		case 3:
			val = (cur_mem & 0x00FFFFFF) | (reg_val << 24)
		}
		bus_write32(cpu.bus, aligned_addr, val)

	case:
		cpu_dump(cpu, current_pc, instruction)
		return false
	}
	bus_tick(cpu.bus, 2)
	return true
}
cpu_dump :: proc(
	cpu: ^Cpu,
	failing_pc: u32,
	instruction: u32,
	reason := "Unimplemented instruction encountered",
) {
	opcode := instruction >> 26
	rs := (instruction >> 21) & 0x1F
	rt := (instruction >> 16) & 0x1F
	rd := (instruction >> 11) & 0x1F
	shamt := (instruction >> 6) & 0x1F
	funct := instruction & 0x3F
	imm := instruction & 0xFFFF
	fmt.eprintfln("\n\x1b[1;31m[CPU HALT]\x1b[0m %s", reason)
	fmt.eprintfln(
		"  \x1b[1mPC:\x1b[0m    0x%08X    \x1b[1mInstr:\x1b[0m 0x%08X",
		failing_pc,
		instruction,
	)
	fmt.eprintfln(
		"  \x1b[1mFields:\x1b[0m op=0x%02X  rs=%02d  rt=%02d  rd=%02d  shamt=%02d  funct=0x%02X  imm=0x%04X",
		opcode,
		rs,
		rt,
		rd,
		shamt,
		funct,
		imm,
	)
	fmt.eprintln("\n\x1b[1;36m[REGISTERS]\x1b[0m")
	reg_names := [32]string {
		"zero",
		"at",
		"v0",
		"v1",
		"a0",
		"a1",
		"a2",
		"a3",
		"t0",
		"t1",
		"t2",
		"t3",
		"t4",
		"t5",
		"t6",
		"t7",
		"s0",
		"s1",
		"s2",
		"s3",
		"s4",
		"s5",
		"s6",
		"s7",
		"t8",
		"t9",
		"k0",
		"k1",
		"gp",
		"sp",
		"fp",
		"ra",
	}
	for i in 0 ..< 8 {
		fmt.eprintfln(
			"  $%-4s (r%02d): 0x%08X  |  $%-4s (r%02d): 0x%08X  |  $%-4s (r%02d): 0x%08X  |  $%-4s (r%02d): 0x%08X",
			reg_names[i],
			i,
			cpu.regs[i],
			reg_names[i + 8],
			i + 8,
			cpu.regs[i + 8],
			reg_names[i + 16],
			i + 16,
			cpu.regs[i + 16],
			reg_names[i + 24],
			i + 24,
			cpu.regs[i + 24],
		)
	}
	fmt.eprintfln(
		"  $hi:          0x%08X  |  $lo:          0x%08X  |  $cop0_sr:     0x%08X",
		cpu.hi,
		cpu.lo,
		cpu.cop0[12],
	)
}
