package core

import "core:slice"
import rl "vendor:raylib"

Window_Monitor :: struct {
	desktop_size: [2]i32,
	work_position, work_size: [2]i32,
	scale: [2]f32,
}

// The pinned static desktop raylib archives include GLFW. Query the same
// monitor list through its public API, without linking a second GLFW instance.
// The raylib shared library exports only raylib's own monitor queries.
@(private)
has_monitor_modes :: !rl.RAYLIB_SHARED && (ODIN_OS == .Windows || ODIN_OS == .Linux) && ODIN_ARCH == .amd64

when has_monitor_modes {
	@(private)
	GLFW_Video_Mode :: struct {size: [2]i32, red, green, blue, refresh: i32}

	@(default_calling_convention = "c")
	foreign {
		glfwGetMonitors :: proc(count: ^i32) -> [^]rawptr ---
		glfwGetMonitorWorkarea :: proc(monitor: rawptr, x, y, width, height: ^i32) ---
		glfwGetMonitorContentScale :: proc(monitor: rawptr, x, y: ^f32) ---
		glfwGetVideoModes :: proc(monitor: rawptr, count: ^i32) -> [^]GLFW_Video_Mode ---
	}

	@(private)
	monitor_handle :: proc(index: i32) -> rawptr {
		count: i32
		monitors := glfwGetMonitors(&count)
		if monitors == nil || index < 0 || index >= count {return nil}
		return monitors[index]
	}
}

// Zero-based raylib monitor indices. Preserve the desktop bounds while an
// exclusive video mode temporarily changes the reported monitor dimensions.
window_monitor_info :: proc(engine: ^Engine, index: i32) -> (info: Window_Monitor, ok: bool) {
	if engine == nil || !rl.IsWindowReady() || index < 0 || index >= rl.GetMonitorCount() {return}
	if rl.IsWindowFullscreen() && index == rl.GetCurrentMonitor() && engine.window.fullscreen_desktop.desktop_size != {} {
		return engine.window.fullscreen_desktop, true
	}
	info.desktop_size = {rl.GetMonitorWidth(index), rl.GetMonitorHeight(index)}
	if info.desktop_size[0] <= 0 || info.desktop_size[1] <= 0 {return}
	origin := rl.GetMonitorPosition(index)
	info.work_position = {i32(origin.x), i32(origin.y)}
	info.work_size = info.desktop_size
	info.scale = {1, 1}
	when has_monitor_modes {
		if handle := monitor_handle(index); handle != nil {
			glfwGetMonitorWorkarea(handle, &info.work_position[0], &info.work_position[1], &info.work_size[0], &info.work_size[1])
			if rl.IsWindowState({.WINDOW_HIGHDPI}) {glfwGetMonitorContentScale(handle, &info.scale[0], &info.scale[1])}
		}
	}
	return info, true
}

// Unique exclusive-mode dimensions, without duplicate refresh rates or color
// formats. The caller owns the result. An empty list means desktop mode only.
window_monitor_resolutions :: proc(index: i32, allocator := context.allocator) -> [dynamic][2]i32 {
	result := make([dynamic][2]i32, allocator)
	when has_monitor_modes {
		if !rl.IsWindowReady() {return result}
		handle := monitor_handle(index)
		if handle == nil {return result}
		count: i32
		modes := glfwGetVideoModes(handle, &count)
		for i in 0..<count {
			size := modes[i].size
			if size[0] <= 0 || size[1] <= 0 {continue}
			if !slice.contains(result[:], size) {append(&result, size)}
		}
	}
	return result
}
