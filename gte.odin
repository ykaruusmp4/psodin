package psodin

Gte :: struct {
	// 32 Data Registers
	v:    [3][3]i16, // 0..5: V0, V1, V2 (X, Y, Z)
	rgbc: [4]u8, // 6: R, G, B, CODE
	otz:  u16, // 7: Average Z value
	ir:   [4]i16, // 8..11: IR0, IR1, IR2, IR3
	sxy:  [4][2]i16, // 12..14: SXY0, SXY1, SXY2 (and 15: SXYP mirror)
	sz:   [4]u16, // 16..19: SZ0, SZ1, SZ2, SZ3
	rgb:  [4][4]u8, // 20..22: RGB0, RGB1, RGB2
	res1: u32, // 23: Reserved
	mac:  [4]i32, // 24..27: MAC0, MAC1, MAC2, MAC3
	irgb: u16, // 28..29: IRGB / ORGB
	lzcs: i32, // 30: Leading Zero Count Source
	lzcr: i32, // 31: Leading Zero Count Result

	// 32 Control Registers
	rt:   [3][3]i16, // 0..4: Rotation Matrix (3x3)
	tr:   [3]i32, // 5..7: Translation Vector (TRX, TRY, TRZ)
	llm:  [3][3]i16, // 8..12: Light Source Matrix (3x3)
	bk:   [3]i32, // 13..15: Background Color (RBK, GBK, BBK)
	lcm:  [3][3]i16, // 16..20: Light Color Matrix (3x3)
	fc:   [3]i32, // 21..23: Far Color (RFC, GFC, BFC)
	ofx:  i32, // 24: Screen Offset X (16.16)
	ofy:  i32, // 25: Screen Offset Y (16.16)
	h:    u16, // 26: Projection Plane Distance
	dqa:  i16, // 27: Depth Queuing Parameter A
	dqb:  i32, // 28: Depth Queuing Parameter B
	zsf3: i16, // 29: Z Scale Factor 3
	zsf4: i16, // 30: Z Scale Factor 4
	flag: u32, // 31: Calculation Error Flags
}

// Hardware UNR division lookup table (257 entries)
@(rodata)
UNR_TABLE := [257]u8 {
	0xFF,
	0xFD,
	0xFB,
	0xF9,
	0xF7,
	0xF5,
	0xF3,
	0xF1,
	0xEF,
	0xEE,
	0xEC,
	0xEA,
	0xE8,
	0xE6,
	0xE4,
	0xE3,
	0xE1,
	0xDF,
	0xDD,
	0xDC,
	0xDA,
	0xD8,
	0xD6,
	0xD5,
	0xD3,
	0xD1,
	0xD0,
	0xCE,
	0xCD,
	0xCB,
	0xC9,
	0xC8,
	0xC6,
	0xC5,
	0xC3,
	0xC1,
	0xC0,
	0xBE,
	0xBD,
	0xBB,
	0xBA,
	0xB8,
	0xB7,
	0xB5,
	0xB4,
	0xB2,
	0xB1,
	0xB0,
	0xAE,
	0xAD,
	0xAB,
	0xAA,
	0xA9,
	0xA7,
	0xA6,
	0xA4,
	0xA3,
	0xA2,
	0xA0,
	0x9F,
	0x9E,
	0x9C,
	0x9B,
	0x9A,
	0x99,
	0x97,
	0x96,
	0x95,
	0x94,
	0x92,
	0x91,
	0x90,
	0x8F,
	0x8D,
	0x8C,
	0x8B,
	0x8A,
	0x89,
	0x87,
	0x86,
	0x85,
	0x84,
	0x83,
	0x82,
	0x81,
	0x7F,
	0x7E,
	0x7D,
	0x7C,
	0x7B,
	0x7A,
	0x79,
	0x78,
	0x77,
	0x75,
	0x74,
	0x73,
	0x72,
	0x71,
	0x70,
	0x6F,
	0x6E,
	0x6D,
	0x6C,
	0x6B,
	0x6A,
	0x69,
	0x68,
	0x67,
	0x66,
	0x65,
	0x64,
	0x63,
	0x62,
	0x61,
	0x60,
	0x5F,
	0x5E,
	0x5D,
	0x5D,
	0x5C,
	0x5B,
	0x5A,
	0x59,
	0x58,
	0x57,
	0x56,
	0x55,
	0x54,
	0x53,
	0x53,
	0x52,
	0x51,
	0x50,
	0x4F,
	0x4E,
	0x4D,
	0x4D,
	0x4C,
	0x4B,
	0x4A,
	0x49,
	0x48,
	0x48,
	0x47,
	0x46,
	0x45,
	0x44,
	0x43,
	0x43,
	0x42,
	0x41,
	0x40,
	0x3F,
	0x3F,
	0x3E,
	0x3D,
	0x3C,
	0x3C,
	0x3B,
	0x3A,
	0x39,
	0x39,
	0x38,
	0x37,
	0x36,
	0x36,
	0x35,
	0x34,
	0x33,
	0x33,
	0x32,
	0x31,
	0x31,
	0x30,
	0x2F,
	0x2E,
	0x2E,
	0x2D,
	0x2C,
	0x2C,
	0x2B,
	0x2A,
	0x2A,
	0x29,
	0x28,
	0x28,
	0x27,
	0x26,
	0x26,
	0x25,
	0x24,
	0x24,
	0x23,
	0x22,
	0x22,
	0x21,
	0x20,
	0x20,
	0x1F,
	0x1E,
	0x1E,
	0x1D,
	0x1D,
	0x1C,
	0x1B,
	0x1B,
	0x1A,
	0x19,
	0x19,
	0x18,
	0x18,
	0x17,
	0x16,
	0x16,
	0x15,
	0x15,
	0x14,
	0x14,
	0x13,
	0x12,
	0x12,
	0x11,
	0x11,
	0x10,
	0x0F,
	0x0F,
	0x0E,
	0x0E,
	0x0D,
	0x0D,
	0x0C,
	0x0C,
	0x0B,
	0x0A,
	0x0A,
	0x09,
	0x09,
	0x08,
	0x08,
	0x07,
	0x07,
	0x06,
	0x06,
	0x05,
	0x05,
	0x04,
	0x04,
	0x03,
	0x03,
	0x02,
	0x02,
	0x01,
	0x01,
	0x00,
	0x00,
	0x00,
}

gte_read_data :: proc(gte: ^Gte, reg: u32) -> u32 {
	switch reg {
	case 0:
		return u32(u16(gte.v[0][0])) | (u32(u16(gte.v[0][1])) << 16)
	case 1:
		return u32(i32(gte.v[0][2]))
	case 2:
		return u32(u16(gte.v[1][0])) | (u32(u16(gte.v[1][1])) << 16)
	case 3:
		return u32(i32(gte.v[1][2]))
	case 4:
		return u32(u16(gte.v[2][0])) | (u32(u16(gte.v[2][1])) << 16)
	case 5:
		return u32(i32(gte.v[2][2]))
	case 6:
		return(
			u32(gte.rgbc[0]) |
			(u32(gte.rgbc[1]) << 8) |
			(u32(gte.rgbc[2]) << 16) |
			(u32(gte.rgbc[3]) << 24) \
		)
	case 7:
		return u32(gte.otz)
	case 8:
		return u32(i32(gte.ir[0]))
	case 9:
		return u32(i32(gte.ir[1]))
	case 10:
		return u32(i32(gte.ir[2]))
	case 11:
		return u32(i32(gte.ir[3]))
	case 12:
		return u32(u16(gte.sxy[0][0])) | (u32(u16(gte.sxy[0][1])) << 16)
	case 13:
		return u32(u16(gte.sxy[1][0])) | (u32(u16(gte.sxy[1][1])) << 16)
	case 14, 15:
		return u32(u16(gte.sxy[2][0])) | (u32(u16(gte.sxy[2][1])) << 16)
	case 16:
		return u32(gte.sz[0])
	case 17:
		return u32(gte.sz[1])
	case 18:
		return u32(gte.sz[2])
	case 19:
		return u32(gte.sz[3])
	case 20:
		return(
			u32(gte.rgb[0][0]) |
			(u32(gte.rgb[0][1]) << 8) |
			(u32(gte.rgb[0][2]) << 16) |
			(u32(gte.rgb[0][3]) << 24) \
		)
	case 21:
		return(
			u32(gte.rgb[1][0]) |
			(u32(gte.rgb[1][1]) << 8) |
			(u32(gte.rgb[1][2]) << 16) |
			(u32(gte.rgb[1][3]) << 24) \
		)
	case 22:
		return(
			u32(gte.rgb[2][0]) |
			(u32(gte.rgb[2][1]) << 8) |
			(u32(gte.rgb[2][2]) << 16) |
			(u32(gte.rgb[2][3]) << 24) \
		)
	case 23:
		return gte.res1
	case 24:
		return u32(gte.mac[0])
	case 25:
		return u32(gte.mac[1])
	case 26:
		return u32(gte.mac[2])
	case 27:
		return u32(gte.mac[3])
	case 28, 29:
		r := u32(clamp(i32(gte.ir[1]) >> 7, 0, 0x1F))
		g := u32(clamp(i32(gte.ir[2]) >> 7, 0, 0x1F))
		b := u32(clamp(i32(gte.ir[3]) >> 7, 0, 0x1F))
		return r | (g << 5) | (b << 10)
	case 30:
		return u32(gte.lzcs)
	case 31:
		return u32(gte.lzcr)
	}
	return 0
}

gte_write_data :: proc(gte: ^Gte, reg: u32, val: u32) {
	switch reg {
	case 0:
		gte.v[0][0] = i16(val)
		gte.v[0][1] = i16(val >> 16)
	case 1:
		gte.v[0][2] = i16(val)
	case 2:
		gte.v[1][0] = i16(val)
		gte.v[1][1] = i16(val >> 16)
	case 3:
		gte.v[1][2] = i16(val)
	case 4:
		gte.v[2][0] = i16(val)
		gte.v[2][1] = i16(val >> 16)
	case 5:
		gte.v[2][2] = i16(val)
	case 6:
		gte.rgbc[0] = u8(val)
		gte.rgbc[1] = u8(val >> 8)
		gte.rgbc[2] = u8(val >> 16)
		gte.rgbc[3] = u8(val >> 24)
	case 7:
		gte.otz = u16(val)
	case 8:
		gte.ir[0] = i16(val)
	case 9:
		gte.ir[1] = i16(val)
	case 10:
		gte.ir[2] = i16(val)
	case 11:
		gte.ir[3] = i16(val)
	case 12:
		gte.sxy[0][0] = i16(val)
		gte.sxy[0][1] = i16(val >> 16)
	case 13:
		gte.sxy[1][0] = i16(val)
		gte.sxy[1][1] = i16(val >> 16)
	case 14:
		gte.sxy[2][0] = i16(val)
		gte.sxy[2][1] = i16(val >> 16)
	case 15:
		// SXYP pushes onto SXY FIFO
		gte.sxy[0] = gte.sxy[1]
		gte.sxy[1] = gte.sxy[2]
		gte.sxy[2][0] = i16(val)
		gte.sxy[2][1] = i16(val >> 16)
	case 16:
		gte.sz[0] = u16(val)
	case 17:
		gte.sz[1] = u16(val)
	case 18:
		gte.sz[2] = u16(val)
	case 19:
		gte.sz[3] = u16(val)
	case 20:
		gte.rgb[0] = {u8(val), u8(val >> 8), u8(val >> 16), u8(val >> 24)}
	case 21:
		gte.rgb[1] = {u8(val), u8(val >> 8), u8(val >> 16), u8(val >> 24)}
	case 22:
		gte.rgb[2] = {u8(val), u8(val >> 8), u8(val >> 16), u8(val >> 24)}
	case 23:
		gte.res1 = val
	case 24:
		gte.mac[0] = i32(val)
	case 25:
		gte.mac[1] = i32(val)
	case 26:
		gte.mac[2] = i32(val)
	case 27:
		gte.mac[3] = i32(val)
	case 28:
		gte.irgb = u16(val & 0x7FFF)
		gte.ir[1] = i16((val & 0x1F) << 7)
		gte.ir[2] = i16(((val >> 5) & 0x1F) << 7)
		gte.ir[3] = i16(((val >> 10) & 0x1F) << 7)
	case 29:
	// Read-only ORGB
	case 30:
		gte.lzcs = i32(val)
		gte.lzcr = gte_count_leading(val)
	case 31:
	// Read-only LZCR
	}
}

gte_read_ctrl :: proc(gte: ^Gte, reg: u32) -> u32 {
	switch reg {
	case 0:
		return u32(u16(gte.rt[0][0])) | (u32(u16(gte.rt[0][1])) << 16)
	case 1:
		return u32(u16(gte.rt[0][2])) | (u32(u16(gte.rt[1][0])) << 16)
	case 2:
		return u32(u16(gte.rt[1][1])) | (u32(u16(gte.rt[1][2])) << 16)
	case 3:
		return u32(u16(gte.rt[2][0])) | (u32(u16(gte.rt[2][1])) << 16)
	case 4:
		return u32(i32(gte.rt[2][2]))
	case 5:
		return u32(gte.tr[0])
	case 6:
		return u32(gte.tr[1])
	case 7:
		return u32(gte.tr[2])
	case 8:
		return u32(u16(gte.llm[0][0])) | (u32(u16(gte.llm[0][1])) << 16)
	case 9:
		return u32(u16(gte.llm[0][2])) | (u32(u16(gte.llm[1][0])) << 16)
	case 10:
		return u32(u16(gte.llm[1][1])) | (u32(u16(gte.llm[1][2])) << 16)
	case 11:
		return u32(u16(gte.llm[2][0])) | (u32(u16(gte.llm[2][1])) << 16)
	case 12:
		return u32(i32(gte.llm[2][2]))
	case 13:
		return u32(gte.bk[0])
	case 14:
		return u32(gte.bk[1])
	case 15:
		return u32(gte.bk[2])
	case 16:
		return u32(u16(gte.lcm[0][0])) | (u32(u16(gte.lcm[0][1])) << 16)
	case 17:
		return u32(u16(gte.lcm[0][2])) | (u32(u16(gte.lcm[1][0])) << 16)
	case 18:
		return u32(u16(gte.lcm[1][1])) | (u32(u16(gte.lcm[1][2])) << 16)
	case 19:
		return u32(u16(gte.lcm[2][0])) | (u32(u16(gte.lcm[2][1])) << 16)
	case 20:
		return u32(i32(gte.lcm[2][2]))
	case 21:
		return u32(gte.fc[0])
	case 22:
		return u32(gte.fc[1])
	case 23:
		return u32(gte.fc[2])
	case 24:
		return u32(gte.ofx)
	case 25:
		return u32(gte.ofy)
	case 26:
		return u32(i32(i16(gte.h)))
	case 27:
		return u32(i32(gte.dqa))
	case 28:
		return u32(gte.dqb)
	case 29:
		return u32(i32(gte.zsf3))
	case 30:
		return u32(i32(gte.zsf4))
	case 31:
		return gte.flag
	}
	return 0
}

gte_write_ctrl :: proc(gte: ^Gte, reg: u32, val: u32) {
	switch reg {
	case 0:
		gte.rt[0][0] = i16(val)
		gte.rt[0][1] = i16(val >> 16)
	case 1:
		gte.rt[0][2] = i16(val)
		gte.rt[1][0] = i16(val >> 16)
	case 2:
		gte.rt[1][1] = i16(val)
		gte.rt[1][2] = i16(val >> 16)
	case 3:
		gte.rt[2][0] = i16(val)
		gte.rt[2][1] = i16(val >> 16)
	case 4:
		gte.rt[2][2] = i16(val)
	case 5:
		gte.tr[0] = i32(val)
	case 6:
		gte.tr[1] = i32(val)
	case 7:
		gte.tr[2] = i32(val)
	case 8:
		gte.llm[0][0] = i16(val)
		gte.llm[0][1] = i16(val >> 16)
	case 9:
		gte.llm[0][2] = i16(val)
		gte.llm[1][0] = i16(val >> 16)
	case 10:
		gte.llm[1][1] = i16(val)
		gte.llm[1][2] = i16(val >> 16)
	case 11:
		gte.llm[2][0] = i16(val)
		gte.llm[2][1] = i16(val >> 16)
	case 12:
		gte.llm[2][2] = i16(val)
	case 13:
		gte.bk[0] = i32(val)
	case 14:
		gte.bk[1] = i32(val)
	case 15:
		gte.bk[2] = i32(val)
	case 16:
		gte.lcm[0][0] = i16(val)
		gte.lcm[0][1] = i16(val >> 16)
	case 17:
		gte.lcm[0][2] = i16(val)
		gte.lcm[1][0] = i16(val >> 16)
	case 18:
		gte.lcm[1][1] = i16(val)
		gte.lcm[1][2] = i16(val >> 16)
	case 19:
		gte.lcm[2][0] = i16(val)
		gte.lcm[2][1] = i16(val >> 16)
	case 20:
		gte.lcm[2][2] = i16(val)
	case 21:
		gte.fc[0] = i32(val)
	case 22:
		gte.fc[1] = i32(val)
	case 23:
		gte.fc[2] = i32(val)
	case 24:
		gte.ofx = i32(val)
	case 25:
		gte.ofy = i32(val)
	case 26:
		gte.h = u16(val)
	case 27:
		gte.dqa = i16(val)
	case 28:
		gte.dqb = i32(val)
	case 29:
		gte.zsf3 = i16(val)
	case 30:
		gte.zsf4 = i16(val)
	case 31:
		gte.flag = val & 0x7FFFF000
		if (gte.flag & 0x7F87E000) != 0 {
			gte.flag |= (1 << 31)
		}
	}
}
gte_count_leading :: proc(val: u32) -> i32 {
	sign_bit := (val >> 31) & 1
	count: i32 = 0
	for i := 31; i >= 0; i -= 1 {
		if ((val >> u32(i)) & 1) == sign_bit {
			count += 1
		} else {
			break
		}
	}
	return count
}
gte_set_mac :: proc(gte: ^Gte, idx: int, val: i64, sf: u32) {
	// Check 44-bit signed overflow
	if val > 0x7FFFFFFFFFF {
		gte.flag |= 1 << u32(30 - idx)
	} else if val < -0x80000000000 {
		gte.flag |= 1 << u32(27 - idx)
	}
	gte.mac[idx + 1] = i32(val >> sf)
}
gte_set_mac0 :: proc(gte: ^Gte, val: i64) {
	if val > 0x7FFFFFFF {
		gte.flag |= (1 << 16)
	} else if val < -0x80000000 {
		gte.flag |= (1 << 15)
	}
	gte.mac[0] = i32(val)
}
gte_set_ir :: proc(gte: ^Gte, idx: int, val: i32, lm: bool) {
	min_val: i32 = 0 if lm else -0x8000
	max_val: i32 = 0x7FFF
	if val < min_val {
		gte.flag |= 1 << u32(24 - idx)
		gte.ir[idx + 1] = i16(min_val)
	} else if val > max_val {
		gte.flag |= 1 << u32(24 - idx)
		gte.ir[idx + 1] = i16(max_val)
	} else {
		gte.ir[idx + 1] = i16(val)
	}
}
gte_set_ir0 :: proc(gte: ^Gte, val: i32) {
	if val < 0 {
		gte.flag |= (1 << 12)
		gte.ir[0] = 0
	} else if val > 0x1000 {
		gte.flag |= (1 << 12)
		gte.ir[0] = 0x1000
	} else {
		gte.ir[0] = i16(val)
	}
}
gte_set_sz3 :: proc(gte: ^Gte, val: i64) -> u16 {
	gte.sz[0] = gte.sz[1]
	gte.sz[1] = gte.sz[2]
	gte.sz[2] = gte.sz[3]
	if val < 0 {
		gte.flag |= (1 << 18)
		gte.sz[3] = 0
	} else if val > 0xFFFF {
		gte.flag |= (1 << 18)
		gte.sz[3] = 0xFFFF
	} else {
		gte.sz[3] = u16(val)
	}
	return gte.sz[3]
}
gte_push_sxy :: proc(gte: ^Gte, sx: i32, sy: i32) {
	gte.sxy[0] = gte.sxy[1]
	gte.sxy[1] = gte.sxy[2]
	csx := sx
	if csx < -0x400 {
		gte.flag |= (1 << 14)
		csx = -0x400
	} else if csx > 0x3FF {
		gte.flag |= (1 << 14)
		csx = 0x3FF
	}
	csy := sy
	if csy < -0x400 {
		gte.flag |= (1 << 13)
		csy = -0x400
	} else if csy > 0x3FF {
		gte.flag |= (1 << 13)
		csy = 0x3FF
	}
	gte.sxy[2][0] = i16(csx)
	gte.sxy[2][1] = i16(csy)
}
gte_push_rgb :: proc(gte: ^Gte, r: i32, g: i32, b: i32) {
	gte.rgb[0] = gte.rgb[1]
	gte.rgb[1] = gte.rgb[2]
	cr := r
	if cr < 0 {gte.flag |= (1 << 21); cr = 0} else if cr > 0xFF {gte.flag |= (1 << 21); cr = 0xFF}
	cg := g
	if cg < 0 {gte.flag |= (1 << 20); cg = 0} else if cg > 0xFF {gte.flag |= (1 << 20); cg = 0xFF}
	cb := b
	if cb < 0 {gte.flag |= (1 << 19); cb = 0} else if cb > 0xFF {gte.flag |= (1 << 19); cb = 0xFF}
	gte.rgb[2] = {u8(cr), u8(cg), u8(cb), gte.rgbc[3]}
}
gte_divide :: proc(gte: ^Gte, h: u16, sz3: u16) -> u32 {
	if u32(sz3) * 2 <= u32(h) {
		gte.flag |= (1 << 17)
		return 0x1FFFF
	}
	z: u32 = 0
	for i := 15; i >= 0; i -= 1 {
		if ((sz3 >> u32(i)) & 1) == 0 {
			z += 1
		} else {
			break
		}
	}
	n := u64(h) << z
	d := u32(sz3) << z
	u := u32(UNR_TABLE[(d - 0x7FC0) >> 7]) + 0x101
	d = (0x2000080 - (d * u)) >> 8
	d = (0x0000080 + (d * u)) >> 8
	res := u32(min(u64(0x1FFFF), ((n * u64(d)) + 0x8000) >> 16))
	return res
}
gte_execute :: proc(gte: ^Gte, cmd: u32) {
	gte.flag = 0
	sf: u32 = 12 if ((cmd >> 19) & 1) != 0 else 0
	lm := ((cmd >> 10) & 1) != 0
	op := cmd & 0x3F
	switch op {
	case 0x01:
		// RTPS
		gte_rtps(gte, 0, sf, lm, true)
	case 0x06:
		// NCLIP
		ax := i64(gte.sxy[0][0])
		ay := i64(gte.sxy[0][1])
		bx := i64(gte.sxy[1][0])
		by := i64(gte.sxy[1][1])
		cx := i64(gte.sxy[2][0])
		cy := i64(gte.sxy[2][1])
		gte_set_mac0(gte, ax * by + bx * cy + cx * ay - ax * cy - bx * ay - cx * by)
	case 0x0C:
		// OP (Outer Product)
		d1 := i64(gte.rt[0][0])
		d2 := i64(gte.rt[1][1])
		d3 := i64(gte.rt[2][2])
		ir1 := i64(gte.ir[1])
		ir2 := i64(gte.ir[2])
		ir3 := i64(gte.ir[3])
		gte_set_mac(gte, 0, d2 * ir3 - d3 * ir2, sf)
		gte_set_mac(gte, 1, d3 * ir1 - d1 * ir3, sf)
		gte_set_mac(gte, 2, d1 * ir2 - d2 * ir1, sf)
		gte_set_ir(gte, 0, gte.mac[1], lm)
		gte_set_ir(gte, 1, gte.mac[2], lm)
		gte_set_ir(gte, 2, gte.mac[3], lm)
	case 0x10:
		// DPCS
		gte_dpcs(gte, gte.rgbc, sf, lm)
	case 0x11:
		// INTPL
		gte_intpl(gte, sf, lm)
	case 0x12:
		// MVMVA
		gte_mvmva(gte, cmd, sf, lm)
	case 0x13:
		// NCDS
		gte_ncds(gte, 0, sf, lm)
	case 0x14:
		// CDP
		gte_cdp(gte, sf, lm)
	case 0x16:
		// NCDT
		gte_ncds(gte, 0, sf, lm)
		gte_ncds(gte, 1, sf, lm)
		gte_ncds(gte, 2, sf, lm)
	case 0x1B:
		// NCCS
		gte_nccs(gte, 0, sf, lm)
	case 0x1C:
		// CC
		gte_cc(gte, sf, lm)
	case 0x1E:
		// NCS
		gte_ncs(gte, 0, sf, lm)
	case 0x20:
		// NCT
		gte_ncs(gte, 0, sf, lm)
		gte_ncs(gte, 1, sf, lm)
		gte_ncs(gte, 2, sf, lm)
	case 0x28:
		// SQR
		for i in 0 ..< 3 {
			v := i64(gte.ir[i + 1])
			gte_set_mac(gte, i, v * v, sf)
			gte_set_ir(gte, i, gte.mac[i + 1], lm)
		}
	case 0x29:
		// DCPL
		gte_dcpl(gte, sf, lm)
	case 0x2A:
		// DPCT
		gte_dpcs(gte, gte.rgb[0], sf, lm)
		gte_dpcs(gte, gte.rgb[0], sf, lm)
		gte_dpcs(gte, gte.rgb[0], sf, lm)
	case 0x2D:
		// AVSZ3
		sum := i64(gte.sz[1]) + i64(gte.sz[2]) + i64(gte.sz[3])
		mac0 := i64(gte.zsf3) * sum
		gte_set_mac0(gte, mac0)
		otz := mac0 >> 12
		if otz <
		   0 {gte.flag |= (1 << 18); gte.otz = 0} else if otz > 0xFFFF {gte.flag |= (1 << 18); gte.otz = 0xFFFF} else {gte.otz = u16(otz)}
	case 0x2E:
		// AVSZ4
		sum := i64(gte.sz[0]) + i64(gte.sz[1]) + i64(gte.sz[2]) + i64(gte.sz[3])
		mac0 := i64(gte.zsf4) * sum
		gte_set_mac0(gte, mac0)
		otz := mac0 >> 12
		if otz <
		   0 {gte.flag |= (1 << 18); gte.otz = 0} else if otz > 0xFFFF {gte.flag |= (1 << 18); gte.otz = 0xFFFF} else {gte.otz = u16(otz)}
	case 0x30:
		// RTPT
		gte_rtps(gte, 0, sf, lm, false)
		gte_rtps(gte, 1, sf, lm, false)
		gte_rtps(gte, 2, sf, lm, true)
	case 0x3D:
		// GPF
		for i in 0 ..< 3 {
			gte_set_mac(gte, i, i64(gte.ir[0]) * i64(gte.ir[i + 1]), sf)
			gte_set_ir(gte, i, gte.mac[i + 1], lm)
		}
		gte_push_rgb(gte, gte.mac[1] >> 4, gte.mac[2] >> 4, gte.mac[3] >> 4)
	case 0x3E:
		// GPL
		for i in 0 ..< 3 {
			base := i64(gte.mac[i + 1]) << sf
			gte_set_mac(gte, i, base + i64(gte.ir[0]) * i64(gte.ir[i + 1]), sf)
			gte_set_ir(gte, i, gte.mac[i + 1], lm)
		}
		gte_push_rgb(gte, gte.mac[1] >> 4, gte.mac[2] >> 4, gte.mac[3] >> 4)
	case 0x3F:
		// NCCT
		gte_nccs(gte, 0, sf, lm)
		gte_nccs(gte, 1, sf, lm)
		gte_nccs(gte, 2, sf, lm)
	}
	if (gte.flag & 0x7F87E000) != 0 {
		gte.flag |= (1 << 31)
	}
}
gte_rtps :: proc(gte: ^Gte, v_idx: int, sf: u32, lm: bool, last: bool) {
	v := gte.v[v_idx]
	for i in 0 ..< 3 {
		acc :=
			(i64(gte.tr[i]) << 12) +
			i64(gte.rt[i][0]) * i64(v[0]) +
			i64(gte.rt[i][1]) * i64(v[1]) +
			i64(gte.rt[i][2]) * i64(v[2])
		gte_set_mac(gte, i, acc, sf)
	}
	gte_set_ir(gte, 0, gte.mac[1], lm)
	gte_set_ir(gte, 1, gte.mac[2], lm)
	// IR3 saturation uses sf=12 shifted value even if sf=0
	z_val := i32(
		((i64(gte.tr[2]) << 12) +
			i64(gte.rt[2][0]) * i64(v[0]) +
			i64(gte.rt[2][1]) * i64(v[1]) +
			i64(gte.rt[2][2]) * i64(v[2])) >>
		12,
	)
	min_ir3: i32 = 0 if lm else -0x8000
	if z_val < min_ir3 || z_val > 0x7FFF {
		gte.flag |= (1 << 22)
	}
	gte.ir[3] = i16(clamp(gte.mac[3], min_ir3, 0x7FFF))
	sz3 := gte_set_sz3(gte, i64(z_val))
	div := i64(gte_divide(gte, gte.h, sz3))
	sx := i32((div * i64(gte.ir[1]) + i64(gte.ofx)) >> 16)
	sy := i32((div * i64(gte.ir[2]) + i64(gte.ofy)) >> 16)
	gte_push_sxy(gte, sx, sy)
	if last {
		mac0 := div * i64(gte.dqa) + i64(gte.dqb)
		gte_set_mac0(gte, mac0)
		gte_set_ir0(gte, i32(mac0 >> 12))
	}
}
gte_mvmva :: proc(gte: ^Gte, cmd: u32, sf: u32, lm: bool) {
	mx := (cmd >> 17) & 3
	vx := (cmd >> 15) & 3
	tx := (cmd >> 13) & 3
	mat: [3][3]i16
	switch mx {
	case 0:
		mat = gte.rt
	case 1:
		mat = gte.llm
	case 2:
		mat = gte.lcm
	case 3:
		mat = {
			{-i16(gte.rgbc[0]) << 4, i16(gte.rgbc[0]) << 4, gte.ir[0]},
			{gte.rt[0][2], gte.rt[0][2], gte.rt[0][2]},
			{gte.rt[1][1], gte.rt[1][1], gte.rt[1][1]},
		}
	}
	vec: [3]i16
	switch vx {
	case 0, 1, 2:
		vec = gte.v[vx]
	case 3:
		vec = {gte.ir[1], gte.ir[2], gte.ir[3]}
	}
	tr: [3]i32
	switch tx {
	case 0:
		tr = gte.tr
	case 1:
		tr = gte.bk
	case 2:
		tr = gte.fc
	case 3:
		tr = {0, 0, 0}
	}
	for i in 0 ..< 3 {
		acc :=
			(i64(tr[i]) << 12) +
			i64(mat[i][0]) * i64(vec[0]) +
			i64(mat[i][1]) * i64(vec[1]) +
			i64(mat[i][2]) * i64(vec[2])
		gte_set_mac(gte, i, acc, sf)
		gte_set_ir(gte, i, gte.mac[i + 1], lm)
	}
}
gte_mul_mat_vec :: proc(gte: ^Gte, mat: [3][3]i16, vec: [3]i16, tr: [3]i32, sf: u32, lm: bool) {
	for i in 0 ..< 3 {
		acc :=
			(i64(tr[i]) << 12) +
			i64(mat[i][0]) * i64(vec[0]) +
			i64(mat[i][1]) * i64(vec[1]) +
			i64(mat[i][2]) * i64(vec[2])
		gte_set_mac(gte, i, acc, sf)
		gte_set_ir(gte, i, gte.mac[i + 1], lm)
	}
}
gte_ncs :: proc(gte: ^Gte, v_idx: int, sf: u32, lm: bool) {
	gte_mul_mat_vec(gte, gte.llm, gte.v[v_idx], {0, 0, 0}, sf, lm)
	gte_mul_mat_vec(gte, gte.lcm, {gte.ir[1], gte.ir[2], gte.ir[3]}, gte.bk, sf, lm)
	gte_push_rgb(gte, gte.mac[1] >> 4, gte.mac[2] >> 4, gte.mac[3] >> 4)
}
gte_nccs :: proc(gte: ^Gte, v_idx: int, sf: u32, lm: bool) {
	gte_mul_mat_vec(gte, gte.llm, gte.v[v_idx], {0, 0, 0}, sf, lm)
	gte_mul_mat_vec(gte, gte.lcm, {gte.ir[1], gte.ir[2], gte.ir[3]}, gte.bk, sf, lm)
	for i in 0 ..< 3 {
		gte_set_mac(gte, i, (i64(gte.rgbc[i]) * i64(gte.ir[i + 1])) << 4, sf)
		gte_set_ir(gte, i, gte.mac[i + 1], lm)
	}
	gte_push_rgb(gte, gte.mac[1] >> 4, gte.mac[2] >> 4, gte.mac[3] >> 4)
}
gte_ncds :: proc(gte: ^Gte, v_idx: int, sf: u32, lm: bool) {
	gte_mul_mat_vec(gte, gte.llm, gte.v[v_idx], {0, 0, 0}, sf, lm)
	gte_mul_mat_vec(gte, gte.lcm, {gte.ir[1], gte.ir[2], gte.ir[3]}, gte.bk, sf, lm)
	gte_dcpl(gte, sf, lm)
}
gte_cc :: proc(gte: ^Gte, sf: u32, lm: bool) {
	gte_mul_mat_vec(gte, gte.lcm, {gte.ir[1], gte.ir[2], gte.ir[3]}, gte.bk, sf, lm)
	for i in 0 ..< 3 {
		gte_set_mac(gte, i, (i64(gte.rgbc[i]) * i64(gte.ir[i + 1])) << 4, sf)
		gte_set_ir(gte, i, gte.mac[i + 1], lm)
	}
	gte_push_rgb(gte, gte.mac[1] >> 4, gte.mac[2] >> 4, gte.mac[3] >> 4)
}
gte_cdp :: proc(gte: ^Gte, sf: u32, lm: bool) {
	gte_mul_mat_vec(gte, gte.lcm, {gte.ir[1], gte.ir[2], gte.ir[3]}, gte.bk, sf, lm)
	gte_dcpl(gte, sf, lm)
}
gte_dcpl :: proc(gte: ^Gte, sf: u32, lm: bool) {
	for i in 0 ..< 3 {
		col := (i64(gte.rgbc[i]) * i64(gte.ir[i + 1])) << 4
		fc_diff := (i64(gte.fc[i]) << 12) - col
		gte_set_mac(gte, i, fc_diff, sf)
		gte_set_ir(gte, i, gte.mac[i + 1], false)
		gte_set_mac(gte, i, col + i64(gte.ir[0]) * i64(gte.ir[i + 1]), sf)
		gte_set_ir(gte, i, gte.mac[i + 1], lm)
	}
	gte_push_rgb(gte, gte.mac[1] >> 4, gte.mac[2] >> 4, gte.mac[3] >> 4)
}
gte_dpcs :: proc(gte: ^Gte, col_in: [4]u8, sf: u32, lm: bool) {
	for i in 0 ..< 3 {
		col := i64(col_in[i]) << 16
		fc_diff := (i64(gte.fc[i]) << 12) - col
		gte_set_mac(gte, i, fc_diff, sf)
		gte_set_ir(gte, i, gte.mac[i + 1], false)
		gte_set_mac(gte, i, col + i64(gte.ir[0]) * i64(gte.ir[i + 1]), sf)
		gte_set_ir(gte, i, gte.mac[i + 1], lm)
	}
	gte_push_rgb(gte, gte.mac[1] >> 4, gte.mac[2] >> 4, gte.mac[3] >> 4)
}
gte_intpl :: proc(gte: ^Gte, sf: u32, lm: bool) {
	for i in 0 ..< 3 {
		col := i64(gte.ir[i + 1]) << 12
		fc_diff := (i64(gte.fc[i]) << 12) - col
		gte_set_mac(gte, i, fc_diff, sf)
		gte_set_ir(gte, i, gte.mac[i + 1], false)
		gte_set_mac(gte, i, col + i64(gte.ir[0]) * i64(gte.ir[i + 1]), sf)
		gte_set_ir(gte, i, gte.mac[i + 1], lm)
	}
	gte_push_rgb(gte, gte.mac[1] >> 4, gte.mac[2] >> 4, gte.mac[3] >> 4)
}
