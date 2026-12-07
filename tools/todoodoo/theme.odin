package main

import "rune:ui"
import rl "vendor:raylib"

Theme_Mode :: enum { System, Light, Dark }
THEME_NAMES := [Theme_Mode]string{.System = "System", .Light = "Light", .Dark = "Dark"}

Theme_Palette :: struct {
	controls: ui.Style,
	background, composer, lane, border, selected, danger: ui.Color,
	primary, primary_hover, primary_pressed, primary_text: ui.Color,
	marker_ink, marker_surface: [Task_Status]ui.Color,
}

LIGHT_PALETTE := Theme_Palette{
	controls = {
		text = {31, 43, 36, 255}, muted = {88, 99, 89, 255}, surface = {255, 254, 250, 255},
		hover = {234, 239, 229, 255}, pressed = {228, 240, 230, 255}, accent = {38, 106, 77, 255},
		disabled = {229, 228, 220, 255},
	},
	background = {245, 243, 237, 255}, composer = {233, 234, 225, 255}, lane = {236, 235, 227, 255},
	border = {220, 220, 209, 255}, selected = {227, 239, 226, 255}, danger = {153, 58, 44, 255},
	primary = {38, 106, 77, 255}, primary_hover = {31, 91, 65, 255},
	primary_pressed = {25, 73, 52, 255}, primary_text = {255, 254, 250, 255},
	marker_ink = {.New = {99, 70, 139, 255}, .In_Progress = {127, 87, 22, 255}, .Completed = {38, 106, 77, 255}},
	marker_surface = {.New = {232, 224, 245, 255}, .In_Progress = {250, 232, 192, 255}, .Completed = {217, 237, 223, 255}},
}

DARK_PALETTE := Theme_Palette{
	controls = {
		text = {231, 237, 232, 255}, muted = {167, 181, 172, 255}, surface = {39, 47, 42, 255},
		hover = {55, 66, 59, 255}, pressed = {42, 66, 54, 255}, accent = {142, 218, 177, 255},
		disabled = {42, 50, 45, 255},
	},
	background = {20, 25, 22, 255}, composer = {31, 39, 34, 255}, lane = {27, 34, 30, 255},
	border = {62, 73, 66, 255}, selected = {42, 66, 54, 255}, danger = {248, 157, 145, 255},
	primary = {40, 113, 81, 255}, primary_hover = {45, 124, 89, 255},
	primary_pressed = {33, 91, 66, 255}, primary_text = {250, 255, 251, 255},
	marker_ink = {.New = {216, 192, 252, 255}, .In_Progress = {244, 201, 122, 255}, .Completed = {157, 220, 181, 255}},
	marker_surface = {.New = {53, 42, 69, 255}, .In_Progress = {62, 49, 28, 255}, .Completed = {35, 66, 50, 255}},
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
		apply_native_window_theme(dark)
	}
}
