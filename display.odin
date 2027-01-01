package psodin

import "core:fmt"
import sdl "vendor:sdl3"
import "vendor:wgpu"
import "vendor:wgpu/sdl3glue"

VRAM_SHADER_WGSL :: `
struct Uniforms {
	rect: vec4<u32>, // x, y, w, h
}

@group(0) @binding(0) var vram_tex: texture_2d<u32>;
@group(0) @binding(1) var<uniform> uni: Uniforms;

struct VertexOutput {
	@builtin(position) pos: vec4<f32>,
	@location(0) uv: vec2<f32>,
}

@vertex
fn vs_main(@builtin(vertex_index) vid: u32) -> VertexOutput {
	// Fullscreen triangle covering clip space [-1, 1]
	let x = f32(i32(vid & 1u) * 4 - 1);
	let y = f32(i32(vid >> 1u) * 4 - 1);

	var out: VertexOutput;
	out.pos = vec4<f32>(x, y, 0.0, 1.0);
	out.uv = vec2<f32>((x + 1.0) * 0.5, (1.0 - y) * 0.5);
	return out;
}

@fragment
fn fs_main(in: VertexOutput) -> @location(0) vec4<f32> {
	let px_x = uni.rect.x + u32(clamp(in.uv.x, 0.0, 0.999999) * f32(uni.rect.z));
	let px_y = uni.rect.y + u32(clamp(in.uv.y, 0.0, 0.999999) * f32(uni.rect.w));

	let raw = textureLoad(vram_tex, vec2<i32>(i32(px_x & 1023u), i32(px_y & 511u)), 0).r;

	let r = f32(raw & 0x1Fu) / 31.0;
	let g = f32((raw >> 5u) & 0x1Fu) / 31.0;
	let b = f32((raw >> 10u) & 0x1Fu) / 31.0;

	return vec4<f32>(r, g, b, 1.0);
}
`

Display :: struct {
	window:      ^sdl.Window,
	instance:    wgpu.Instance,
	surface:     wgpu.Surface,
	adapter:     wgpu.Adapter,
	device:      wgpu.Device,
	queue:       wgpu.Queue,
	config:      wgpu.SurfaceConfiguration,
	pipeline:    wgpu.RenderPipeline,
	vram_tex:    wgpu.Texture,
	vram_view:   wgpu.TextureView,
	uniform_buf: wgpu.Buffer,
	bind_group:  wgpu.BindGroup,
	full_vram:   bool,
	quit:        bool,
}

display_init :: proc(d: ^Display, width: i32 = 960, height: i32 = 720) -> bool {
	if !sdl.Init({.VIDEO}) {
		fmt.eprintfln("SDL3 Init failed: %s", sdl.GetError())
		return false
	}

	d.window = sdl.CreateWindow("psodin — PS1 Emulator", width, height, {.RESIZABLE})
	if d.window == nil {
		fmt.eprintfln("SDL3 CreateWindow failed: %s", sdl.GetError())
		return false
	}

	d.instance = wgpu.CreateInstance()
	if d.instance == nil {
		fmt.eprintln("Failed to create wgpu Instance")
		return false
	}

	d.surface = sdl3glue.GetSurface(d.instance, d.window)
	if d.surface == nil {
		fmt.eprintln("Failed to create wgpu Surface from SDL3 window")
		return false
	}

	// Synchronous adapter & device request
	Adapter_Res :: struct {
		adapter: wgpu.Adapter,
		done:    bool,
	}
	adapter_res: Adapter_Res
	wgpu.InstanceRequestAdapter(
		d.instance,
		&wgpu.RequestAdapterOptions {
			compatibleSurface = d.surface,
			powerPreference = .HighPerformance,
		},
		wgpu.RequestAdapterCallbackInfo {
			callback = proc "c" (
				status: wgpu.RequestAdapterStatus,
				adapter: wgpu.Adapter,
				message: wgpu.StringView,
				userdata1: rawptr,
				userdata2: rawptr,
			) {
				res := cast(^Adapter_Res)userdata1
				if status == .Success {
					res.adapter = adapter
				}
				res.done = true
			},
			userdata1 = &adapter_res,
		},
	)
	for !adapter_res.done {
		wgpu.InstanceProcessEvents(d.instance)
	}
	if adapter_res.adapter == nil {
		fmt.eprintln("Failed to acquire wgpu Adapter")
		return false
	}
	d.adapter = adapter_res.adapter

	Device_Res :: struct {
		device: wgpu.Device,
		done:   bool,
	}
	device_res: Device_Res
	wgpu.AdapterRequestDevice(d.adapter, nil, wgpu.RequestDeviceCallbackInfo {
		callback = proc "c" (
			status: wgpu.RequestDeviceStatus,
			device: wgpu.Device,
			message: wgpu.StringView,
			userdata1: rawptr,
			userdata2: rawptr,
		) {
			res := cast(^Device_Res)userdata1
			if status == .Success {
				res.device = device
			}
			res.done = true
		},
		userdata1 = &device_res,
	})
	for !device_res.done {
		wgpu.InstanceProcessEvents(d.instance)
	}
	if device_res.device == nil {
		fmt.eprintln("Failed to acquire wgpu Device")
		return false
	}
	d.device = device_res.device
	d.queue = wgpu.DeviceGetQueue(d.device)

	caps, caps_status := wgpu.SurfaceGetCapabilities(d.surface, d.adapter)
	if caps_status != .Success || caps.formatCount == 0 {
		fmt.eprintln("Failed to query wgpu SurfaceCapabilities")
		return false
	}
	defer wgpu.SurfaceCapabilitiesFreeMembers(caps)

	win_w, win_h: i32
	sdl.GetWindowSizeInPixels(d.window, &win_w, &win_h)

	d.config = wgpu.SurfaceConfiguration {
		device      = d.device,
		format      = caps.formats[0],
		usage       = {.RenderAttachment},
		width       = u32(max(win_w, 1)),
		height      = u32(max(win_h, 1)),
		presentMode = .Fifo,
		alphaMode   = caps.alphaModes[0],
	}
	wgpu.SurfaceConfigure(d.surface, &d.config)

	// VRAM Texture (1024x512 R16Uint)
	d.vram_tex = wgpu.DeviceCreateTexture(
		d.device,
		&wgpu.TextureDescriptor {
			usage = {.TextureBinding, .CopyDst},
			dimension = ._2D,
			size = {VRAM_WIDTH, VRAM_HEIGHT, 1},
			format = .R16Uint,
			mipLevelCount = 1,
			sampleCount = 1,
		},
	)
	d.vram_view = wgpu.TextureCreateView(d.vram_tex)

	// Uniform buffer (vec4<u32> = 16 bytes)
	d.uniform_buf = wgpu.DeviceCreateBuffer(
		d.device,
		&wgpu.BufferDescriptor{usage = {.Uniform, .CopyDst}, size = 16},
	)

	// Bind group layout & bind group
	bgl_entries := [2]wgpu.BindGroupLayoutEntry {
		{
			binding = 0,
			visibility = {.Fragment},
			texture = {sampleType = .Uint, viewDimension = ._2D},
		},
		{binding = 1, visibility = {.Fragment}, buffer = {type = .Uniform, minBindingSize = 16}},
	}
	bgl := wgpu.DeviceCreateBindGroupLayout(
		d.device,
		&wgpu.BindGroupLayoutDescriptor{entryCount = len(bgl_entries), entries = &bgl_entries[0]},
	)
	defer wgpu.BindGroupLayoutRelease(bgl)

	bg_entries := [2]wgpu.BindGroupEntry {
		{binding = 0, textureView = d.vram_view},
		{binding = 1, buffer = d.uniform_buf, offset = 0, size = 16},
	}
	d.bind_group = wgpu.DeviceCreateBindGroup(
		d.device,
		&wgpu.BindGroupDescriptor {
			layout = bgl,
			entryCount = len(bg_entries),
			entries = &bg_entries[0],
		},
	)

	pipeline_layout := wgpu.DeviceCreatePipelineLayout(
		d.device,
		&wgpu.PipelineLayoutDescriptor{bindGroupLayoutCount = 1, bindGroupLayouts = &bgl},
	)
	defer wgpu.PipelineLayoutRelease(pipeline_layout)

	wgsl_desc := wgpu.ShaderSourceWGSL {
		chain = {sType = .ShaderSourceWGSL},
		code = VRAM_SHADER_WGSL,
	}
	shader := wgpu.DeviceCreateShaderModule(
		d.device,
		&wgpu.ShaderModuleDescriptor{nextInChain = &wgsl_desc.chain},
	)
	defer wgpu.ShaderModuleRelease(shader)

	color_target := wgpu.ColorTargetState {
		format    = d.config.format,
		writeMask = wgpu.ColorWriteMaskFlags_All,
	}
	d.pipeline = wgpu.DeviceCreateRenderPipeline(
		d.device,
		&wgpu.RenderPipelineDescriptor {
			layout = pipeline_layout,
			vertex = {module = shader, entryPoint = "vs_main"},
			fragment = &wgpu.FragmentState {
				module = shader,
				entryPoint = "fs_main",
				targetCount = 1,
				targets = &color_target,
			},
			primitive = {topology = .TriangleList},
			multisample = {count = 1, mask = 0xFFFFFFFF},
		},
	)

	return true
}

display_poll_events :: proc(d: ^Display) {
	ev: sdl.Event
	for sdl.PollEvent(&ev) {
		#partial switch ev.type {
		case .QUIT:
			d.quit = true
		case .KEY_DOWN:
			if ev.key.key == sdl.K_ESCAPE {
				d.quit = true
			} else if ev.key.key == sdl.K_TAB {
				d.full_vram = !d.full_vram
			}
		case .WINDOW_RESIZED, .WINDOW_PIXEL_SIZE_CHANGED:
			win_w, win_h: i32
			sdl.GetWindowSizeInPixels(d.window, &win_w, &win_h)
			if win_w > 0 && win_h > 0 {
				d.config.width = u32(win_w)
				d.config.height = u32(win_h)
				wgpu.SurfaceConfigure(d.surface, &d.config)
			}
		}
	}
}

display_render :: proc(d: ^Display, gpu: ^Gpu) {
	// Upload full 1024x512 RGB555 VRAM (1 MB)
	wgpu.QueueWriteTexture(
		d.queue,
		&wgpu.TexelCopyTextureInfo{texture = d.vram_tex, aspect = .All},
		&gpu.vram[0],
		size_of(gpu.vram),
		&wgpu.TexelCopyBufferLayout{bytesPerRow = VRAM_WIDTH * 2, rowsPerImage = VRAM_HEIGHT},
		&wgpu.Extent3D{VRAM_WIDTH, VRAM_HEIGHT, 1},
	)

	rect: [4]u32
	if d.full_vram {
		rect = {0, 0, VRAM_WIDTH, VRAM_HEIGHT}
	} else {
		w := gpu.disp_width if gpu.disp_width > 0 else 640
		h := gpu.disp_height if gpu.disp_height > 0 else 480
		rect = {gpu.disp_start_x, gpu.disp_start_y, w, h}
	}
	wgpu.QueueWriteBuffer(d.queue, d.uniform_buf, 0, &rect[0], size_of(rect))

	surf_tex := wgpu.SurfaceGetCurrentTexture(d.surface)
	if surf_tex.status != .SuccessOptimal && surf_tex.status != .SuccessSuboptimal {
		if surf_tex.texture != nil {
			wgpu.TextureRelease(surf_tex.texture)
		}
		return
	}
	defer wgpu.TextureRelease(surf_tex.texture)

	view := wgpu.TextureCreateView(surf_tex.texture)
	defer wgpu.TextureViewRelease(view)

	encoder := wgpu.DeviceCreateCommandEncoder(d.device)
	defer wgpu.CommandEncoderRelease(encoder)

	pass_desc := wgpu.RenderPassDescriptor {
		colorAttachmentCount = 1,
		colorAttachments     = &wgpu.RenderPassColorAttachment {
			view = view,
			depthSlice = wgpu.DEPTH_SLICE_UNDEFINED,
			loadOp = .Clear,
			storeOp = .Store,
			clearValue = {0, 0, 0, 1},
		},
	}
	pass := wgpu.CommandEncoderBeginRenderPass(encoder, &pass_desc)
	wgpu.RenderPassEncoderSetPipeline(pass, d.pipeline)
	wgpu.RenderPassEncoderSetBindGroup(pass, 0, d.bind_group)
	wgpu.RenderPassEncoderDraw(pass, 3, 1, 0, 0)
	wgpu.RenderPassEncoderEnd(pass)
	wgpu.RenderPassEncoderRelease(pass)

	cmd := wgpu.CommandEncoderFinish(encoder)
	defer wgpu.CommandBufferRelease(cmd)
	wgpu.QueueSubmit(d.queue, {cmd})
	wgpu.SurfacePresent(d.surface)
}

display_destroy :: proc(d: ^Display) {
	wgpu.RenderPipelineRelease(d.pipeline)
	wgpu.BindGroupRelease(d.bind_group)
	wgpu.BufferRelease(d.uniform_buf)
	wgpu.TextureViewRelease(d.vram_view)
	wgpu.TextureRelease(d.vram_tex)
	wgpu.QueueRelease(d.queue)
	wgpu.DeviceRelease(d.device)
	wgpu.AdapterRelease(d.adapter)
	wgpu.SurfaceRelease(d.surface)
	wgpu.InstanceRelease(d.instance)
	sdl.DestroyWindow(d.window)
	sdl.Quit()
}
