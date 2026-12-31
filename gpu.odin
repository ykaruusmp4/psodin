package psodin

import "core:fmt"

VRAM_WIDTH :: 1024
VRAM_HEIGHT :: 512

Gpu_Mode :: enum {
	Command,
	Vram_Write,
}

Gpu :: struct {
	vram:            [VRAM_WIDTH * VRAM_HEIGHT]u16,
	gpustat:         u32,
	gpu_read:        u32,

	// Command FIFO state
	mode:            Gpu_Mode,
	cmd_buf:         [16]u32,
	cmd_len:         int,
	cmd_expected:    int,

	// VRAM transfer state (GP0 0xA0 / 0xC0)
	vram_x:          u32,
	vram_y:          u32,
	vram_w:          u32,
	vram_h:          u32,
	vram_cur_x:      u32,
	vram_cur_y:      u32,
	vram_words_left: u32,

	// Drawing state (GP0 0xE1..0xE6)
	tex_page_x:      u32,
	tex_page_y:      u32,
	semi_trans:      u32,
	tex_depth:       u32,
	draw_area_x1:    i32,
	draw_area_y1:    i32,
	draw_area_x2:    i32,
	draw_area_y2:    i32,
	draw_offset_x:   i32,
	draw_offset_y:   i32,

	// Display state (GP1)
	disp_start_x:    u32,
	disp_start_y:    u32,
	disp_width:      u32,
	disp_height:     u32,
	disp_disabled:   bool,
}

gpu_init :: proc(gpu: ^Gpu) {
	gpu.gpustat = 0x1C000000
	gpu.mode = .Command
	gpu.disp_width = 640
	gpu.disp_height = 480
	gpu.draw_area_x2 = 1023
	gpu.draw_area_y2 = 511
}

gpu_read_stat :: proc(gpu: ^Gpu, odd_line: bool) -> u32 {
	stat := gpu.gpustat | 0x1C000000
	if odd_line {
		stat |= (1 << 31)
	}
	return stat
}

gpu_read_data :: proc(gpu: ^Gpu) -> u32 {
	if gpu.vram_words_left > 0 {
		lo := gpu_vram_read(gpu, gpu.vram_cur_x, gpu.vram_cur_y)
		gpu_advance_vram_cursor(gpu)
		hi := gpu_vram_read(gpu, gpu.vram_cur_x, gpu.vram_cur_y)
		gpu_advance_vram_cursor(gpu)
		gpu.vram_words_left -= 1
		gpu.gpu_read = u32(lo) | (u32(hi) << 16)
	}
	return gpu.gpu_read
}

gpu_write_gp1 :: proc(gpu: ^Gpu, val: u32) {
	cmd := (val >> 24) & 0x3F
	param := val & 0x00FFFFFF

	switch cmd {
	case 0x00:
		// Reset GPU
		gpu.mode = .Command
		gpu.cmd_len = 0
		gpu.cmd_expected = 0
		gpu.vram_words_left = 0
		gpu.disp_disabled = true
		gpu.gpustat = 0x14802000

	case 0x01:
		// Reset command buffer
		gpu.mode = .Command
		gpu.cmd_len = 0
		gpu.cmd_expected = 0

	case 0x02:
		// Acknowledge GPU IRQ
		gpu.gpustat &= ~u32(1 << 24)

	case 0x03:
		// Display Enable (0 = On, 1 = Off)
		gpu.disp_disabled = (param & 1) != 0
		if gpu.disp_disabled {
			gpu.gpustat |= (1 << 23)
		} else {
			gpu.gpustat &= ~u32(1 << 23)
		}

	case 0x04:
		// DMA Direction
		gpu.gpustat = (gpu.gpustat & ~u32(3 << 29)) | ((param & 3) << 29)

	case 0x05:
		// Start of Display Area in VRAM
		gpu.disp_start_x = param & 0x3FE
		gpu.disp_start_y = (param >> 10) & 0x1FF

	case 0x08:
		// Display Mode
		hres1 := param & 3
		vres := (param >> 2) & 1
		hres2 := (param >> 6) & 1

		if hres2 != 0 {
			gpu.disp_width = 368
		} else {
			switch hres1 {
			case 0:
				gpu.disp_width = 256
			case 1:
				gpu.disp_width = 320
			case 2:
				gpu.disp_width = 512
			case 3:
				gpu.disp_width = 640
			}
		}
		gpu.disp_height = 480 if vres != 0 else 240
		gpu.gpustat = (gpu.gpustat & ~u32(0x7F0000)) | ((param & 0x3F) << 17) | (hres2 << 16)
	}
}

gpu_write_gp0 :: proc(gpu: ^Gpu, val: u32) {
	if gpu.mode == .Vram_Write {
		gpu_vram_write(gpu, gpu.vram_cur_x, gpu.vram_cur_y, u16(val & 0xFFFF))
		gpu_advance_vram_cursor(gpu)
		gpu_vram_write(gpu, gpu.vram_cur_x, gpu.vram_cur_y, u16(val >> 16))
		gpu_advance_vram_cursor(gpu)

		gpu.vram_words_left -= 1
		if gpu.vram_words_left == 0 {
			gpu.mode = .Command
		}
		return
	}

	if gpu.cmd_len == 0 {
		op := val >> 24
		gpu.cmd_expected = gp0_command_length(op)
	}

	gpu.cmd_buf[gpu.cmd_len] = val
	gpu.cmd_len += 1

	// Variable-length polyline support (0x48..0x5F) terminated by 0x55555555
	op := gpu.cmd_buf[0] >> 24
	if (op >= 0x48 && op <= 0x5F) && (op & 0x08) != 0 {
		if gpu.cmd_len >= 3 && (val & 0xF000F000) == 0x50005000 {
			gpu.cmd_len = 0
			gpu.cmd_expected = 0
		}
		return
	}

	if gpu.cmd_len >= gpu.cmd_expected {
		gpu_execute_gp0(gpu)
		gpu.cmd_len = 0
		gpu.cmd_expected = 0
	}
}

gp0_command_length :: proc(op: u32) -> int {
	switch op {
	case 0x00, 0x01, 0xE1 ..= 0xE6:
		return 1
	case 0x02:
		return 3
	case 0x20 ..= 0x23:
		return 4 // Monochrome 3-pt
	case 0x24 ..= 0x27:
		return 7 // Textured 3-pt
	case 0x28 ..= 0x2B:
		return 5 // Monochrome 4-pt
	case 0x2C ..= 0x2F:
		return 9 // Textured 4-pt
	case 0x30 ..= 0x33:
		return 6 // Shaded 3-pt
	case 0x34 ..= 0x37:
		return 9 // Shaded Textured 3-pt
	case 0x38 ..= 0x3B:
		return 8 // Shaded 4-pt
	case 0x3C ..= 0x3F:
		return 12 // Shaded Textured 4-pt
	case 0x40 ..= 0x47:
		return 3 // Monochrome line
	case 0x50 ..= 0x57:
		return 4 // Shaded line
	case 0x60 ..= 0x63:
		return 3 // Monochrome variable rect
	case 0x64 ..= 0x67:
		return 4 // Textured variable rect
	case 0x68 ..= 0x6B, 0x70 ..= 0x73, 0x78 ..= 0x7B:
		return 2 // Monochrome fixed rect
	case 0x6C ..= 0x6F, 0x74 ..= 0x77, 0x7C ..= 0x7F:
		return 3 // Textured fixed rect
	case 0x80 ..= 0x9F:
		return 4 // VRAM -> VRAM copy
	case 0xA0 ..= 0xBF:
		return 3 // CPU -> VRAM copy
	case 0xC0 ..= 0xDF:
		return 3 // VRAM -> CPU copy
	case:
		return 1
	}
}

gpu_execute_gp0 :: proc(gpu: ^Gpu) {
	op := gpu.cmd_buf[0] >> 24

	switch op {
	case 0x02:
		// Quick Rectangle Fill in VRAM
		color := rgb24_to_555(gpu.cmd_buf[0])
		x0 := gpu.cmd_buf[1] & 0x3F0
		y0 := (gpu.cmd_buf[1] >> 16) & 0x1FF
		w := ((gpu.cmd_buf[2] & 0x3FF) + 0x0F) & ~u32(0x0F)
		h := (gpu.cmd_buf[2] >> 16) & 0x1FF

		for dy in 0 ..< h {
			for dx in 0 ..< w {
				gpu_vram_write(gpu, (x0 + dx) & 0x3FF, (y0 + dy) & 0x1FF, color)
			}
		}

	case 0x20 ..= 0x3F:
		// Polygons (Triangles & Quads)
		gpu_draw_polygon(gpu, op)

	case 0x60 ..= 0x7F:
		// Rectangles / Sprites
		gpu_draw_rect(gpu, op)

	case 0x80 ..= 0x9F:
		// VRAM -> VRAM Copy
		sx := gpu.cmd_buf[1] & 0x3FF
		sy := (gpu.cmd_buf[1] >> 16) & 0x1FF
		dx := gpu.cmd_buf[2] & 0x3FF
		dy := (gpu.cmd_buf[2] >> 16) & 0x1FF
		w := gpu.cmd_buf[3] & 0x3FF
		h := (gpu.cmd_buf[3] >> 16) & 0x1FF
		if w == 0 {w = 1024}
		if h == 0 {h = 512}

		for y in 0 ..< h {
			for x in 0 ..< w {
				px := gpu_vram_read(gpu, (sx + x) & 0x3FF, (sy + y) & 0x1FF)
				gpu_vram_write(gpu, (dx + x) & 0x3FF, (dy + y) & 0x1FF, px)
			}
		}

	case 0xA0 ..= 0xBF:
		// CPU -> VRAM Copy
		gpu_setup_vram_transfer(gpu)
		if gpu.vram_words_left > 0 {
			gpu.mode = .Vram_Write
		}

	case 0xC0 ..= 0xDF:
		// VRAM -> CPU Copy
		gpu_setup_vram_transfer(gpu)

	case 0xE1:
		// Draw Mode
		gpu.tex_page_x = (gpu.cmd_buf[0] & 0xF) * 64
		gpu.tex_page_y = ((gpu.cmd_buf[0] >> 4) & 1) * 256
		gpu.semi_trans = (gpu.cmd_buf[0] >> 5) & 3
		gpu.tex_depth = (gpu.cmd_buf[0] >> 7) & 3
		gpu.gpustat = (gpu.gpustat & ~u32(0x7FF)) | (gpu.cmd_buf[0] & 0x7FF)

	case 0xE3:
		// Drawing Area Top-Left
		gpu.draw_area_x1 = i32(gpu.cmd_buf[0] & 0x3FF)
		gpu.draw_area_y1 = i32((gpu.cmd_buf[0] >> 10) & 0x1FF)

	case 0xE4:
		// Drawing Area Bottom-Right
		gpu.draw_area_x2 = i32(gpu.cmd_buf[0] & 0x3FF)
		gpu.draw_area_y2 = i32((gpu.cmd_buf[0] >> 10) & 0x1FF)

	case 0xE5:
		// Drawing Offset (11-bit signed)
		ox := i32(gpu.cmd_buf[0] & 0x7FF)
		oy := i32((gpu.cmd_buf[0] >> 11) & 0x7FF)
		if (ox & 0x400) != 0 {ox |= ~i32(0x7FF)}
		if (oy & 0x400) != 0 {oy |= ~i32(0x7FF)}
		gpu.draw_offset_x = ox
		gpu.draw_offset_y = oy
	}
}

gpu_setup_vram_transfer :: proc(gpu: ^Gpu) {
	gpu.vram_x = gpu.cmd_buf[1] & 0x3FF
	gpu.vram_y = (gpu.cmd_buf[1] >> 16) & 0x1FF
	w := gpu.cmd_buf[2] & 0x3FF
	h := (gpu.cmd_buf[2] >> 16) & 0x1FF
	if w == 0 {w = 1024}
	if h == 0 {h = 512}

	gpu.vram_w = w
	gpu.vram_h = h
	gpu.vram_cur_x = gpu.vram_x
	gpu.vram_cur_y = gpu.vram_y
	gpu.vram_words_left = ((w * h) + 1) / 2
}

gpu_advance_vram_cursor :: proc(gpu: ^Gpu) {
	gpu.vram_cur_x += 1
	if gpu.vram_cur_x >= gpu.vram_x + gpu.vram_w {
		gpu.vram_cur_x = gpu.vram_x
		gpu.vram_cur_y += 1
	}
}

gpu_vram_read :: proc(gpu: ^Gpu, x, y: u32) -> u16 {
	return gpu.vram[(y & 0x1FF) * VRAM_WIDTH + (x & 0x3FF)]
}

gpu_vram_write :: proc(gpu: ^Gpu, x, y: u32, val: u16) {
	gpu.vram[(y & 0x1FF) * VRAM_WIDTH + (x & 0x3FF)] = val
}

rgb24_to_555 :: proc(rgb: u32) -> u16 {
	r := u16((rgb >> 3) & 0x1F)
	g := u16((rgb >> 11) & 0x1F)
	b := u16((rgb >> 19) & 0x1F)
	return r | (g << 5) | (b << 10)
}

sign_extend_11 :: proc(v: u32) -> i32 {
	res := i32(v & 0x7FF)
	if (res & 0x400) != 0 {
		res |= ~i32(0x7FF)
	}
	return res
}

Vertex :: struct {
	x, y:    i32,
	r, g, b: i32,
	u, v:    u32,
}

gpu_draw_polygon :: proc(gpu: ^Gpu, op: u32) {
	is_quad := (op & (1 << 3)) != 0
	is_textured := (op & (1 << 2)) != 0
	is_shaded := (op & (1 << 4)) != 0
	num_verts := 4 if is_quad else 3

	verts: [4]Vertex
	idx := 0
	clut_word: u32
	tpage_word: u32

	base_col := gpu.cmd_buf[0]
	for i in 0 ..< num_verts {
		col := base_col
		if is_shaded {
			col = gpu.cmd_buf[idx]
			idx += 1
		} else if i == 0 {
			idx += 1
		}

		pos := gpu.cmd_buf[idx]
		idx += 1

		verts[i].x = sign_extend_11(pos & 0xFFFF) + gpu.draw_offset_x
		verts[i].y = sign_extend_11(pos >> 16) + gpu.draw_offset_y
		verts[i].r = i32(col & 0xFF)
		verts[i].g = i32((col >> 8) & 0xFF)
		verts[i].b = i32((col >> 16) & 0xFF)

		if is_textured {
			uv := gpu.cmd_buf[idx]
			idx += 1
			verts[i].u = uv & 0xFF
			verts[i].v = (uv >> 8) & 0xFF
			if i == 0 {clut_word = uv >> 16}
			if i == 1 {tpage_word = uv >> 16}
		}
	}

	if is_textured {
		gpu.tex_page_x = (tpage_word & 0xF) * 64
		gpu.tex_page_y = ((tpage_word >> 4) & 1) * 256
		gpu.tex_depth = (tpage_word >> 7) & 3
	}

	rasterize_triangle(gpu, verts[0], verts[1], verts[2], is_textured, clut_word)
	if is_quad {
		rasterize_triangle(gpu, verts[1], verts[2], verts[3], is_textured, clut_word)
	}
}

edge_func :: proc(a, b, c: Vertex) -> i64 {
	return i64(b.x - a.x) * i64(c.y - a.y) - i64(b.y - a.y) * i64(c.x - a.x)
}

rasterize_triangle :: proc(gpu: ^Gpu, v0, v1, v2: Vertex, textured: bool, clut: u32) {
	a, b, c := v0, v1, v2
	area := edge_func(a, b, c)
	if area == 0 {
		return
	}
	if area < 0 {
		b, c = c, b
		area = -area
	}

	min_x := max(min(a.x, min(b.x, c.x)), gpu.draw_area_x1)
	max_x := min(max(a.x, max(b.x, c.x)), gpu.draw_area_x2)
	min_y := max(min(a.y, min(b.y, c.y)), gpu.draw_area_y1)
	max_y := min(max(a.y, max(b.y, c.y)), gpu.draw_area_y2)

	for y in min_y ..= max_y {
		for x in min_x ..= max_x {
			p := Vertex {
				x = x,
				y = y,
			}
			w0 := edge_func(b, c, p)
			w1 := edge_func(c, a, p)
			w2 := edge_func(a, b, p)

			if w0 >= 0 && w1 >= 0 && w2 >= 0 {
				if textured {
					u := u32((w0 * i64(a.u) + w1 * i64(b.u) + w2 * i64(c.u)) / area)
					v := u32((w0 * i64(a.v) + w1 * i64(b.v) + w2 * i64(c.v)) / area)
					texel := sample_texture(gpu, u, v, clut)
					if texel != 0 {
						gpu_vram_write(gpu, u32(x), u32(y), texel)
					}
				} else {
					r := u16(((w0 * i64(a.r) + w1 * i64(b.r) + w2 * i64(c.r)) / area) >> 3) & 0x1F
					g := u16(((w0 * i64(a.g) + w1 * i64(b.g) + w2 * i64(c.g)) / area) >> 3) & 0x1F
					b_col :=
						u16(((w0 * i64(a.b) + w1 * i64(b.b) + w2 * i64(c.b)) / area) >> 3) & 0x1F
					gpu_vram_write(gpu, u32(x), u32(y), r | (g << 5) | (b_col << 10))
				}
			}
		}
	}
}

gpu_draw_rect :: proc(gpu: ^Gpu, op: u32) {
	is_textured := (op & (1 << 2)) != 0
	size_mode := (op >> 3) & 3

	color := rgb24_to_555(gpu.cmd_buf[0])
	x0 := sign_extend_11(gpu.cmd_buf[1] & 0xFFFF) + gpu.draw_offset_x
	y0 := sign_extend_11(gpu.cmd_buf[1] >> 16) + gpu.draw_offset_y

	idx := 2
	u0, v0, clut: u32
	if is_textured {
		uv := gpu.cmd_buf[idx]
		idx += 1
		u0 = uv & 0xFF
		v0 = (uv >> 8) & 0xFF
		clut = uv >> 16
	}

	w, h: i32
	switch size_mode {
	case 0:
		sz := gpu.cmd_buf[idx]
		w = i32(sz & 0x3FF)
		h = i32((sz >> 16) & 0x1FF)
	case 1:
		w, h = 1, 1
	case 2:
		w, h = 8, 8
	case 3:
		w, h = 16, 16
	}

	for dy in 0 ..< h {
		py := y0 + dy
		if py < gpu.draw_area_y1 || py > gpu.draw_area_y2 {continue}
		for dx in 0 ..< w {
			px := x0 + dx
			if px < gpu.draw_area_x1 || px > gpu.draw_area_x2 {continue}

			if is_textured {
				texel := sample_texture(gpu, u0 + u32(dx), v0 + u32(dy), clut)
				if texel != 0 {
					gpu_vram_write(gpu, u32(px), u32(py), texel)
				}
			} else {
				gpu_vram_write(gpu, u32(px), u32(py), color)
			}
		}
	}
}

sample_texture :: proc(gpu: ^Gpu, u, v, clut: u32) -> u16 {
	clut_x := (clut & 0x3F) * 16
	clut_y := (clut >> 6) & 0x1FF
	ty := (gpu.tex_page_y + (v & 0xFF)) & 0x1FF

	switch gpu.tex_depth {
	case 0:
		// 4-bit CLUT
		word := gpu_vram_read(gpu, (gpu.tex_page_x + ((u & 0xFF) >> 2)) & 0x3FF, ty)
		idx := (word >> ((u & 3) * 4)) & 0xF
		return gpu_vram_read(gpu, (clut_x + u32(idx)) & 0x3FF, clut_y)
	case 1:
		// 8-bit CLUT
		word := gpu_vram_read(gpu, (gpu.tex_page_x + ((u & 0xFF) >> 1)) & 0x3FF, ty)
		idx := (word >> ((u & 1) * 8)) & 0xFF
		return gpu_vram_read(gpu, (clut_x + u32(idx)) & 0x3FF, clut_y)
	case:
		// 15-bit Direct
		return gpu_vram_read(gpu, (gpu.tex_page_x + (u & 0xFF)) & 0x3FF, ty)
	}
}
