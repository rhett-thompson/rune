package r3d_bridge

import "core:math"
import gl "vendor:OpenGL"
import rlgl "vendor:raylib/rlgl"

MIN_RENDER_SCALE :: f32(0.5)
MAX_RENDER_SCALE :: f32(2)

render_scale_valid :: proc(scale: f32) -> bool {
	return scale >= MIN_RENDER_SCALE && scale <= MAX_RENDER_SCALE
}

// Changes the automatic internal resolution on the next scene draw, after
// renderer initialization. Values above one supersample the 3D scene.
set_render_scale :: proc(ctx: ^Context, scale: f32) -> bool {
	if ctx == nil || !render_scale_valid(scale) {return false}
	ctx.render_scale = scale
	return true
}

// Empty framebuffers retain the current targets. Limit both axes with the same
// factor so a GPU dimension limit preserves the requested aspect ratio.
scaled_framebuffer_dimensions :: proc(framebuffer: [2]i32, scale: f32, limits: [2]i32 = {}) -> [2]i32 {
	if framebuffer[0] <= 0 || framebuffer[1] <= 0 {return {}}
	effective_scale := f64(scale if render_scale_valid(scale) else 1)
	for limit, i in limits {
		limit := limit if limit > 0 else max(i32)
		effective_scale = min(effective_scale, f64(limit) / f64(framebuffer[i]))
	}
	result: [2]i32
	for i in 0..<2 {
		result[i] = i32(max(1, math.round(f64(framebuffer[i]) * effective_scale)))
	}
	return result
}

@(private)
render_target_limits :: proc() -> [2]i32 {
	get_integer := transmute(proc "c" (parameter: u32, value: ^i32))rlgl.GetProcAddress("glGetIntegerv")
	if get_integer == nil {return {}}
	texture_limit: i32
	viewport_limits: [2]i32
	get_integer(gl.MAX_TEXTURE_SIZE, &texture_limit)
	get_integer(gl.MAX_VIEWPORT_DIMS, &viewport_limits[0])
	return {min(texture_limit, viewport_limits[0]), min(texture_limit, viewport_limits[1])}
}
