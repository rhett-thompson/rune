package main

import "base:intrinsics"
import "core:time"
import "rune:ui"
import rl "vendor:raylib"

foreign import advapi "system:Advapi32.lib"
foreign import dwmapi "system:Dwmapi.lib"

@(default_calling_convention = "system")
foreign advapi {
	RegGetValueW :: proc(key: rawptr, subkey, value: cstring16, flags: u32, kind: ^u32,
		data: rawptr, size: ^u32) -> i32 ---
}

@(default_calling_convention = "system")
foreign dwmapi {
	DwmSetWindowAttribute :: proc(window: rawptr, attribute: u32, data: rawptr, size: u32) -> i32 ---
}

// Use raylib's User32 linkage to avoid resolving CloseWindow to Win32's
// function before raylib's implementation links.
@(default_calling_convention = "system")
foreign {
	RedrawWindow :: proc(window, rect, region: rawptr, flags: u32) -> i32 ---
}

last_system_theme_read: time.Tick
system_dark: bool

system_prefers_dark :: proc() -> bool {
	if last_system_theme_read != {} && time.tick_since(last_system_theme_read) < 2 * time.Second {
		return system_dark
	}
	last_system_theme_read = time.tick_now()
	// The SDK defines this handle by sign-extending LONG(0x80000001).
	hkey_current_user :: rawptr(~uintptr(0x7FFF_FFFE))
	read_dword :: 0x10
	light: u32
	size := u32(size_of(light))
	status := RegGetValueW(hkey_current_user,
		intrinsics.constant_utf16_cstring(`Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`),
		intrinsics.constant_utf16_cstring("AppsUseLightTheme"), read_dword, nil, &light, &size,
	)
	system_dark = status == 0 && light == 0
	return system_dark
}

apply_native_window_theme :: proc(dark: bool, palette: ^Theme_Palette) {
	window := rl.GetWindowHandle()
	if window == nil {return}
	use_immersive_dark_mode :: 20
	enabled := i32(dark)
	DwmSetWindowAttribute(window, use_immersive_dark_mode, &enabled, u32(size_of(enabled)))

	// Explicit colors match the app even when its theme overrides the desktop setting.
	caption_color :: 35
	text_color :: 36
	caption := dwm_color(palette.background)
	title := dwm_color(palette.controls.text)
	DwmSetWindowAttribute(window, caption_color, &caption, u32(size_of(caption)))
	DwmSetWindowAttribute(window, text_color, &title, u32(size_of(title)))
	redraw_frame :: 0x0400
	redraw_invalidate :: 0x0001
	RedrawWindow(window, nil, nil, redraw_frame | redraw_invalidate)
}

dwm_color :: proc(color: ui.Color) -> u32 {
	return u32(color[0]) | (u32(color[1]) << 8) | (u32(color[2]) << 16)
}
