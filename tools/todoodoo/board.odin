package main

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import "rune:ui"
import clay "../../third_party/clay/clay-odin"
import rl "vendor:raylib"

MARGIN :: 26
LANE_GAP :: 14
CARD_HEIGHT :: 44
CARD_STRIDE :: 52

LANE_NAMES := [Task_Status]string{.New = "New", .In_Progress = "In progress", .Completed = "Completed"}
LANE_IDS := [Task_Status]string{.New = "new", .In_Progress = "progress", .Completed = "completed"}

load_board_font :: proc() -> rl.Font {
	font_data :: #load("../../examples/assets/fonts/Inter.ttf", []u8)
	codepoints: [1024]rune
	count := 0
	intervals := [][2]rune{{32, 127}, {160, 592}, {880, 1280}, {0x2026, 0x2027}}
	for interval in intervals {
		for point in interval[0] ..< interval[1] {
			codepoints[count] = point
			count += 1
		}
	}
	font := rl.LoadFontFromMemory(".ttf", raw_data(font_data), i32(len(font_data)), 30, raw_data(codepoints[:]), i32(count))
	if font.texture.id == 0 {return rl.GetFontDefault()}
	rl.SetTextureFilter(font.texture, .BILINEAR)
	return font
}

fit_label :: proc(font: rl.Font, text: string, width: f32, size: f32) -> string {
	if width <= 0 {return ""}
	// Limit measurement work to the longest prefix that could fit onscreen.
	limit := min(len(text), int(width) * 4)
	for limit < len(text) && !utf8.rune_start(text[limit]) {limit -= 1}
	if limit == len(text) && rl.MeasureTextEx(font, fmt.ctprintf("%s", text), size, 0).x <= width {return text}
	low, high := 0, limit
	for low < high {
		middle := (low + high + 1) / 2
		end := middle
		for end > 0 && end < len(text) && !utf8.rune_start(text[end]) {end -= 1}
		if rl.MeasureTextEx(font, fmt.ctprintf("%s…", text[:end]), size, 0).x <= width {
			low = middle
		} else {
			high = middle - 1
		}
	}
	for low > 0 && low < len(text) && !utf8.rune_start(text[low]) {low -= 1}
	return fmt.tprintf("%s…", text[:low])
}

layout_board :: proc(app: ^App, dimensions: [2]f32, controls: ui.Inputs, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	ctx.style = palette.controls
	ctx.style.font_size, ctx.style.height, ctx.style.radius, ctx.style.scroll_step = 15, 42, 7, CARD_STRIDE * 2
	width := dimensions[0] - MARGIN * 2
	lane_width := (width - LANE_GAP * 2) / 3
	ui.panel(ctx, "board", {layout = {
		sizing = {width = ui.grow({}), height = ui.grow({})}, layoutDirection = .TopToBottom,
		padding = {left = MARGIN, right = MARGIN, top = 22, bottom = 16}, childGap = 14,
	}})

	ui.panel(ctx, "header", {layout = {
		sizing = {width = ui.grow({}), height = ui.fit({})}, childAlignment = {y = .Center}, childGap = 12,
	}})
	ui.panel(ctx, "board_title", {layout = {
		sizing = {width = ui.grow({}), height = ui.fit({})}, layoutDirection = .TopToBottom, childGap = 4,
	}})
	ui.label(ctx, "todoodoo", palette.controls.text, 36)
	path := app.document.path if app.document.path != "" else app.startup_path
	ui.label(ctx, fit_label(ctx.font, path, width - 190, 14), palette.controls.muted, 14)
	ui.end_panel(ctx)
	ui.label(ctx, "Theme", palette.controls.muted, 14)
	ui.panel(ctx, "theme_slot", {layout = {sizing = {width = ui.fixed(118), height = ui.fit({})}}})
	selected_theme := int(document_theme(&app.document))
	if ui.dropdown(ctx, "theme", &app.theme_picker, &selected_theme, slice.enumerated_array(&THEME_NAMES),
		enabled = app.document.path != "") && action.kind == .None {
		action^ = {kind = .Set_Theme, theme = Theme_Mode(selected_theme)}
	}
	ui.end_panel(ctx)
	ui.end_panel(ctx)

	layout_editor(app, controls, action)

	ui.panel(ctx, "lanes", {layout = {sizing = {width = ui.grow({}), height = ui.grow({})}, childGap = LANE_GAP}})
	for status in Task_Status {layout_lane(app, status, lane_width, dimensions[1], action)}
	app.reset_scroll = false
	ui.end_panel(ctx)

	ui.panel(ctx, "footer", {layout = {
		sizing = {width = ui.grow({}), height = ui.fixed(32)}, childAlignment = {y = .Center}, childGap = 12,
	}})
	ui.panel(ctx, "feedback", {layout = {sizing = {width = ui.grow({}), height = ui.fit({})}}})
	feedback := "Drag cards to move or reorder. Drop a text file here to open it."
	color := palette.controls.muted
	if app.notice != "" {
		feedback = app.notice
		if app.error == DOCUMENT_CHANGED {
			feedback = "The file changed on disk. Reload it before saving."
		} else if app.error != nil {
			feedback = fmt.tprintf("%s (%s).", app.notice, os.error_string(app.error))
		}
		color = palette.danger
	}
	ui.label(ctx, fit_label(ctx.font, feedback, width - 106, 14), color, 14)
	ui.end_panel(ctx)
	ctx.style.height, ctx.style.font_size = 32, 14
	if fixed_button(ctx, "reload", "Reload", 82) && action.kind == .None {action.kind = .Reload}
	ui.end_panel(ctx)
	ui.end_panel(ctx)
}

layout_editor :: proc(app: ^App, controls: ui.Inputs, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	editing := app.editing >= 0
	ui.panel(ctx, "composer", {layout = {
		sizing = {width = ui.grow({}), height = ui.fit({})}, padding = ui.padding(10),
		childAlignment = {y = .Center}, childGap = 8,
	}, backgroundColor = palette.composer, cornerRadius = ui.corners(10)})
	ui.label(ctx, "Edit task" if editing else "New task", palette.controls.text, 15)
	was_active := app.field.active
	result := ui.text_input(ctx, "task_text", &app.field, app.document.path != "")
	if editing {
		ui.panel(ctx, "status_slot", {layout = {sizing = {width = ui.fixed(143), height = ui.fit({})}}})
		ui.dropdown(ctx, "task_status", &app.status_picker, &app.draft_status, slice.enumerated_array(&LANE_NAMES))
		ui.end_panel(ctx)
	}
	can_save := strings.trim_space(ui.text_field_text(&app.field)) != "" && app.document.path != ""
	style := ctx.style
	ctx.style.text = palette.primary_text if can_save else palette.controls.muted
	ctx.style.surface = palette.primary
	ctx.style.hover = palette.primary_hover
	ctx.style.pressed = palette.primary_pressed
	save := fixed_button(ctx, "save", "Save" if editing else "Add task", 66 if editing else 96, can_save)
	ctx.style = style
	if can_save && (save || (was_active && result.committed && controls.activate && ui.focused(ctx, "task_text"))) && action.kind == .None {
		action.kind = .Save
	}
	if editing {
		if fixed_button(ctx, "cancel", "Cancel", 70) && action.kind == .None {action.kind = .Cancel}
		ctx.style.text = palette.danger
		if fixed_button(ctx, "delete", "Delete", 70) && action.kind == .None {action.kind = .Delete}
		ctx.style = style
	}
	ui.end_panel(ctx)
}

fixed_button :: proc(ctx: ^ui.Context, id, label: string, width: f32, enabled := true) -> bool {
	ui.panel(ctx, fmt.tprintf("%s_slot", id), {layout = {sizing = {width = ui.fixed(width), height = ui.fixed(ctx.style.height)}}})
	clicked := ui.button(ctx, id, label, enabled)
	ui.end_panel(ctx)
	return clicked
}

lane_view_id :: proc(status: Task_Status) -> string {return fmt.tprintf("%s_view", LANE_IDS[status])}
card_id :: proc(line: int) -> string {return fmt.tprintf("card_%d", line)}
card_edit_id :: proc(line: int) -> string {return fmt.tprintf("edit_%d", line)}

layout_lane :: proc(app: ^App, status: Task_Status, width, screen_height: f32, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	lane := &app.lanes[status]
	id := LANE_IDS[status]
	ui.panel(ctx, id, {layout = {
		sizing = {width = ui.fixed(width), height = ui.grow({})}, layoutDirection = .TopToBottom,
		padding = {left = 10, right = 5, top = 10, bottom = 4}, childGap = 9,
	}, backgroundColor = palette.lane, cornerRadius = ui.corners(10)})
	ui.panel(ctx, fmt.tprintf("%s_header", id), {layout = {
		sizing = {width = ui.grow({}), height = ui.fixed(36)}, childAlignment = {y = .Center},
		padding = {right = 12}, childGap = 8,
	}})
	ui.panel(ctx, fmt.tprintf("%s_marker", id), {layout = {
		sizing = {width = ui.fixed(30), height = ui.fixed(30)}, childAlignment = {x = .Center, y = .Center},
	}, backgroundColor = palette.marker_surface[status], cornerRadius = ui.corners(7)})
	marker := [1]u8{TASK_MARKERS[status]}
	ui.label(ctx, string(marker[:]), palette.marker_ink[status], 19)
	ui.end_panel(ctx)
	ui.label(ctx, LANE_NAMES[status], palette.controls.text, 18)
	ui.panel(ctx, fmt.tprintf("%s_count_gap", id), {layout = {sizing = {width = ui.grow({}), height = ui.fixed(1)}}})
	ui.end_panel(ctx)
	ui.label(ctx, fmt.tprintf("%d", len(lane.lines)), palette.controls.muted, 14)
	ui.end_panel(ctx)

	view_id := lane_view_id(status)
	data := clay.GetScrollContainerData(clay.ID(view_id))
	scroll: f32
	if data.found && data.scrollPosition != nil {
		if app.reset_scroll {data.scrollPosition^ = {}}
		scroll = max(0, -data.scrollPosition^[1])
	}
	ui.scroll_panel(ctx, view_id, {layout = {
		sizing = {width = ui.grow({}), height = ui.grow({})}, layoutDirection = .TopToBottom,
	}})
	if len(lane.lines) == 0 {
		ui.panel(ctx, fmt.tprintf("%s_empty", id), {layout = {
			sizing = {width = ui.grow({}), height = ui.fixed(52)}, childAlignment = {y = .Center}, padding = ui.padding(9),
		}})
		ui.label(ctx, "No tasks", palette.controls.muted, 14)
		ui.end_panel(ctx)
	} else {
		// The invisible rows keep the native scrollbar range without spending Clay
		// elements on every task in a large document.
		first := min(int(scroll / CARD_STRIDE), len(lane.lines) - 1)
		last := min(first + int(screen_height / CARD_STRIDE) + 2, len(lane.lines))
		lane.visible = {first, last}
		spacer(ctx, fmt.tprintf("%s_above", id), f32(first) * CARD_STRIDE)
		for line in lane.lines[first:last] {layout_card(app, line, width - 101, action)}
		spacer(ctx, fmt.tprintf("%s_below", id), f32(len(lane.lines) - last) * CARD_STRIDE)
	}
	ui.end_panel(ctx)
	ui.end_panel(ctx)
}

spacer :: proc(ctx: ^ui.Context, id: string, height: f32) {
	if height <= 0 {return}
	ui.panel(ctx, id, {layout = {sizing = {width = ui.grow({}), height = ui.fixed(height)}}})
	ui.end_panel(ctx)
}

layout_card :: proc(app: ^App, line: int, text_width: f32, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	selected := app.editing == line || (app.drag.line == line && app.drag.moving)
	ui.panel(ctx, card_id(line), {layout = {
		sizing = {width = ui.grow({}), height = ui.fixed(CARD_HEIGHT)}, padding = {left = 8, right = 5},
		childAlignment = {y = .Center}, childGap = 6,
	}, backgroundColor = palette.selected if selected else palette.controls.surface, cornerRadius = ui.corners(7),
		border = {width = clay.BorderOutside(1), color = palette.controls.accent if selected else palette.border}})
	ui.label(ctx, "::", palette.controls.muted, 15)
	ui.panel(ctx, fmt.tprintf("card_%d_label", line), {layout = {sizing = {width = ui.grow({}), height = ui.fit({})}}})
	ui.label(ctx, fit_label(ctx.font, app.document.lines[line].text, text_width, 15), palette.controls.text, 15)
	ui.end_panel(ctx)
	style := ctx.style
	ctx.style.height, ctx.style.font_size = 27, 14
	ctx.style.text, ctx.style.surface = palette.controls.muted, {0, 0, 0, 0}
	if fixed_button(ctx, card_edit_id(line), "...", 29) && action.kind == .None {
		action^ = {kind = .Edit, line = line}
	}
	ctx.style = style
	ui.end_panel(ctx)
	spacer(ctx, fmt.tprintf("card_%d_gap", line), CARD_STRIDE - CARD_HEIGHT)
}

card_input :: proc(app: ^App, controls: ui.Inputs) -> Action {
	if controls.blocked || controls.cancel || app.theme_picker.open || app.status_picker.open || app.editing >= 0 {
		app.drag = {line = -1}
		return {}
	}
	point := controls.pointer
	if rl.IsMouseButtonPressed(.LEFT) {
		for status in Task_Status {
			view, found := ui.bounds(&app.interface, lane_view_id(status))
			if !found || !rl.CheckCollisionPointRec(point, view) {continue}
			lane := &app.lanes[status]
			for line in lane.lines[lane.visible[0]:lane.visible[1]] {
				card, found := ui.bounds(&app.interface, card_id(line))
				if !found || !rl.CheckCollisionPointRec(point, card) {continue}
				edit, edit_found := ui.bounds(&app.interface, card_edit_id(line))
				if !edit_found || !rl.CheckCollisionPointRec(point, edit) {app.drag = {line, point, false}}
				break
			}
		}
	}
	if app.drag.line < 0 {return {}}
	delta := point - app.drag.origin
	app.drag.moving ||= delta.x * delta.x + delta.y * delta.y >= 36
	if controls.pointer_down {return {}}
	drag := app.drag
	app.drag = {line = -1}
	if drag.moving {
		if drop := drop_target(app, point); drop.valid {
			return {kind = .Move, line = drag.line, before = drop.before, status = drop.status}
		}
	} else {
		return {kind = .Edit, line = drag.line}
	}
	return {}
}

Drop_Target :: struct {
	valid: bool,
	status: Task_Status,
	before: int,
	indicator: rl.Rectangle,
}

drop_target :: proc(app: ^App, point: rl.Vector2) -> Drop_Target {
	for status in Task_Status {
		column, found := ui.bounds(&app.interface, LANE_IDS[status])
		if !found || !rl.CheckCollisionPointRec(point, column) {continue}
		view, view_found := ui.bounds(&app.interface, lane_view_id(status))
		if !view_found {return {}}
		first := app.lanes[status].visible[0]
		lines := app.lanes[status].lines[:]
		target := Drop_Target{valid = true, status = status, before = -1, indicator = {view.x, view.y + 1, view.width, 3}}
		if first < len(lines) {
			card, card_found := ui.bounds(&app.interface, card_id(lines[first]))
			if card_found {
				start := card.y - f32(first) * CARD_STRIDE
				rank := clamp(int(math.floor((point.y - start + CARD_STRIDE / 2) / CARD_STRIDE)), 0, len(lines))
				if rank < len(lines) {target.before = lines[rank]}
				target.indicator.y = clamp(start + f32(rank) * CARD_STRIDE - 4, view.y + 1, view.y + view.height - 4)
			}
		}
		return target
	}
	return {}
}

draw_drag :: proc(app: ^App, point: rl.Vector2, dimensions: [2]f32) {
	if !app.drag.moving {return}
	palette := app.palette
	if target := drop_target(app, point); target.valid {
		rl.DrawRectangleRec(target.indicator, raylib_color(palette.controls.accent))
	}
	width := min(265, dimensions[0] / 3)
	x := clamp(point.x + 12, 0, dimensions[0] - width)
	y := clamp(point.y + 12, 0, dimensions[1] - CARD_HEIGHT)
	rl.DrawRectangleRounded({x + 2, y + 3, width, CARD_HEIGHT}, 0.3, 8, {0, 0, 0, 55})
	rl.DrawRectangleRounded({x, y, width, CARD_HEIGHT}, 0.3, 8, raylib_color(palette.primary))
	text := fit_label(app.interface.font, app.document.lines[app.drag.line].text, width - 24, 15)
	rl.DrawTextEx(app.interface.font, fmt.ctprintf("%s", text), {x + 12, y + 13}, 15, 0, raylib_color(palette.primary_text))
}
