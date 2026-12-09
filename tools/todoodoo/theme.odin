package main

import "rune:ui"
import rl "vendor:raylib"

Theme_Mode :: enum { System, Light, Dark }
THEME_NAMES := [Theme_Mode]string{.System = "System", .Light = "Light", .Dark = "Dark"}

Theme_Palette :: struct {
	controls: ui.Style,
	background, composer, list, border, selected, danger: ui.Color,
	card, card_hover, outline: ui.Color,
	primary, primary_hover, primary_pressed, primary_text: ui.Color,
}

LIGHT_PALETTE := Theme_Palette{
	controls = {
		text = {27, 27, 27, 255}, muted = {85, 88, 92, 255}, surface = {255, 255, 255, 255},
		hover = {242, 243, 245, 255}, pressed = {231, 233, 236, 255}, accent = {0, 95, 184, 255},
		disabled = {235, 236, 238, 255},
	},
	background = {243, 243, 243, 255}, composer = {250, 250, 250, 255}, list = {248, 248, 248, 255},
	border = {220, 221, 224, 255}, selected = {232, 243, 252, 255}, danger = {167, 46, 39, 255},
	card = {255, 255, 255, 255}, card_hover = {243, 248, 253, 255},
	outline = {135, 135, 135, 255},
	primary = {0, 95, 184, 255}, primary_hover = {0, 84, 163, 255},
	primary_pressed = {0, 69, 134, 255}, primary_text = {255, 255, 255, 255},
}

DARK_PALETTE := Theme_Palette{
	controls = {
		text = {245, 245, 245, 255}, muted = {186, 186, 186, 255}, surface = {50, 50, 50, 255},
		hover = {61, 61, 61, 255}, pressed = {42, 42, 42, 255}, accent = {117, 194, 255, 255},
		disabled = {43, 43, 43, 255},
	},
	background = {32, 32, 32, 255}, composer = {44, 44, 44, 255}, list = {39, 39, 39, 255},
	border = {67, 67, 67, 255}, selected = {43, 57, 70, 255}, danger = {255, 168, 161, 255},
	card = {48, 48, 48, 255}, card_hover = {56, 56, 56, 255},
	outline = {131, 131, 131, 255},
	primary = {117, 194, 255, 255}, primary_hover = {150, 208, 255, 255},
	primary_pressed = {91, 172, 233, 255}, primary_text = {24, 24, 24, 255},
}

raylib_color :: proc(color: ui.Color) -> rl.Color {
	return {u8(color[0]), u8(color[1]), u8(color[2]), u8(color[3])}
}

refresh_theme :: proc(app: ^App) {
	mode := document_theme(&app.document)
	dark := mode == .Dark || (mode == .System && system_prefers_dark())
	palette := &DARK_PALETTE if dark else &LIGHT_PALETTE
	if app.palette != palette {
		app.palette = palette
		apply_native_window_theme(dark, palette)
	}
}
