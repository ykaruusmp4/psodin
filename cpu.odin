package psodin

import "core:fmt"
import "vendor:darwin/AVFoundation"

Cpu :: struct {
	regs:    [32]u32, // General-purpose registers ($r0..$r31)
	pc:      u32, // Current Program Counter
	next_pc: u32, // Next PC (handles branch delay slot)
	hi:      u32, // Multiplication/Division high result
	lo:      u32, // Multiplication/Division low result
	cop0:    [32]u32, // System Control Coprocessor (COP0) registers
	bus:     ^Bus,
}

cpu_init :: proc(cpu: ^Cpu, bus: ^Bus) {
	cpu.regs = {}
	cpu.cop0 = {}
	cpu.hi = 0
	cpu.lo = 0
	cpu.bus = bus

	// PS1 CPU boots at 0xBFC00000
	cpu.pc = 0xBFC00000
	cpu.next_pc = cpu.pc + 4
}

cpu_set_reg :: proc(cpu: ^Cpu, index: u32, val: u32) {
	cpu.regs[index] = val
	cpu.regs[0] = 0 // $zero is always 0
}

cpu_step :: proc(cpu: ^Cpu) -> bool {
	current_pc := cpu.pc
	instruction := bus_read32(cpu.bus, current_pc)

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

		case 0x08:
			// JR
			cpu.next_pc = cpu.regs[rs]

		case 0x20:
			// ADD (TODO: trigger overflow exception when needed)
			cpu_set_reg(cpu, rd, cpu.regs[rs] + cpu.regs[rt])

		case 0x21:
			// ADDU
			cpu_set_reg(cpu, rd, cpu.regs[rs] + cpu.regs[rt])

		case 0x24:
			// AND
			cpu_set_reg(cpu, rd, cpu.regs[rs] & cpu.regs[rt])

		case 0x25:
			// OR
			cpu_set_reg(cpu, rd, cpu.regs[rs] | cpu.regs[rt])

		case 0x2B:
			// SLTU
			val: u32 = 1 if cpu.regs[rs] < cpu.regs[rt] else 0
			cpu_set_reg(cpu, rd, val)

		case:
			fmt.eprintfln(
				"Unhandled SPECIAL funct 0x%02X at PC=0x%08X (instr=0x%08X)",
				funct,
				current_pc,
				instruction,
			)
			return false
		}

	case 0x02:
		// J
		cpu.next_pc = (cpu.pc & 0xF0000000) | (target << 2)

	case 0x03:
		// JAL
		cpu_set_reg(cpu, 31, cpu.next_pc)
		cpu.next_pc = (cpu.pc & 0xF0000000) | (target << 2)

	case 0x04:
		// BEQ
		if cpu.regs[rs] == cpu.regs[rt] {
			cpu.next_pc = cpu.pc + (imm_se << 2)
		}

	case 0x05:
		// BNE
		if cpu.regs[rs] != cpu.regs[rt] {
			cpu.next_pc = cpu.pc + (imm_se << 2)
		}

	case 0x06:
		// BLEZ (Branch on Less Than or Equal to Zero)
		if i32(cpu.regs[rs]) <= 0 {
			cpu.next_pc = cpu.pc + (imm_se << 2)
		}

	case 0x07:
		// BGTZ (Branch on Greater Than Zero)
		if i32(cpu.regs[rs]) > 0 {
			cpu.next_pc = cpu.pc + (imm_se << 2)
		}

	case 0x08:
		// ADDI (TODO: trigger overflow exception when needed)
		cpu_set_reg(cpu, rt, cpu.regs[rs] + imm_se)

	case 0x09:
		// ADDIU
		cpu_set_reg(cpu, rt, cpu.regs[rs] + imm_se)

	case 0x0C:
		// ANDI
		cpu_set_reg(cpu, rt, cpu.regs[rs] & imm)

	case 0x0D:
		// ORI
		cpu_set_reg(cpu, rt, cpu.regs[rs] | imm)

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
		case:
			fmt.eprintfln("Unhandled COP0 rs=0x%02X at PC=0x%08X", rs, current_pc)
			return false
		}

	case 0x20:
		// LB (Load Byte - sign-extended)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			return true
		}
		addr := cpu.regs[rs] + imm_se
		val := bus_read8(cpu.bus, addr)
		cpu_set_reg(cpu, rt, u32(i32(i8(val))))

	case 0x23:
		// LW
		if (cpu.cop0[12] & 0x00010000) != 0 {
			// Cache is isolated, ignore load
			return true
		}
		addr := cpu.regs[rs] + imm_se
		cpu_set_reg(cpu, rt, bus_read32(cpu.bus, addr))

	case 0x24:
		// LBU (Load Byte Unsigned)
		if (cpu.cop0[12] & 0x00010000) != 0 {
			return true
		}
		addr := cpu.regs[rs] + imm_se
		val := bus_read8(cpu.bus, addr)
		cpu_set_reg(cpu, rt, u32(val))

	case 0x28:
		// SB
		if (cpu.cop0[12] & 0x00010000) != 0 {
			return true
		}
		addr := cpu.regs[rs] + imm_se
		bus_write8(cpu.bus, addr, u8(cpu.regs[rt]))

	case 0x29:
		// SH
		if (cpu.cop0[12] & 0x00010000) != 0 {
			return true
		}
		addr := cpu.regs[rs] + imm_se
		bus_write16(cpu.bus, addr, u16(cpu.regs[rt]))

	case 0x2B:
		// SW
		if (cpu.cop0[12] & 0x00010000) != 0 {
			// Cache is isolated, ignore write
			return true
		}
		addr := cpu.regs[rs] + imm_se
		bus_write32(cpu.bus, addr, cpu.regs[rt])

	case:
		fmt.eprintfln(
			"Unhandled opcode 0x%02X at PC=0x%08X (instr=0x%08X)",
			opcode,
			current_pc,
			instruction,
		)
		return false
	}

	return true
}
