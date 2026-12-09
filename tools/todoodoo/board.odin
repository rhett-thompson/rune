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

MARGIN :: 24
TASK_LIST :: "task_list"
ROW_HEIGHT :: 60
ROW_GAP :: 8
ROW_STRIDE :: ROW_HEIGHT + ROW_GAP
ROW_RADIUS :: 6
TASK_TEXT_SIZE :: 22
CONTROL_TEXT_SIZE :: 18
CHECKBOX_WIDTH :: 26
EDIT_WIDTH :: 76
COMPLETED_WIDTH :: 168
THEME_WIDTH :: 130
RELOAD_WIDTH :: 88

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
	when ODIN_OS == .Windows {
		windows := os.get_env("WINDIR", context.temp_allocator)
		if windows != "" {
			path := fmt.ctprintf("%s/Fonts/segoeui.ttf", windows)
			font := rl.LoadFontEx(path, 40, raw_data(codepoints[:]), i32(count))
			if font.texture.id != 0 && font.texture.id != rl.GetFontDefault().texture.id {
				rl.SetTextureFilter(font.texture, .BILINEAR)
				return font
			}
		}
	}
	font := rl.LoadFontFromMemory(".ttf", raw_data(font_data), i32(len(font_data)), 40, raw_data(codepoints[:]), i32(count))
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

layout_board :: proc(app: ^App, dimensions: [2]f32, action: ^Action) {
	ctx := &app.interface
	ctx.style = app.palette.controls
	ctx.style.font_size = CONTROL_TEXT_SIZE
	ctx.style.height, ctx.style.radius, ctx.style.scroll_step = 40, 5, ROW_STRIDE * 2
	if app.editing >= 0 && app.edit_field.active && ctx.focus_id == 0 {
		ui.focus_widget(ctx, edit_field_id(app.editing))
	}
	width := dimensions[0] - MARGIN * 2
	ui.panel(ctx, "board", {layout = {
		sizing = {width = ui.grow({}), height = ui.grow({})}, layoutDirection = .TopToBottom,
		padding = {left = MARGIN, right = MARGIN, top = 18, bottom = 10}, childGap = 12,
	}})

	layout_header(app, width, action)
	layout_composer(app, action)
	layout_tasks(app, width, dimensions[1], action)
	app.reset_scroll = false
	layout_feedback(app, width)
	ui.end_panel(ctx)
}

layout_header :: proc(app: ^App, width: f32, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	ui.panel(ctx, "header", {layout = {
		sizing = {width = ui.grow({}), height = ui.fit({})}, childAlignment = {y = .Center}, childGap = 12,
	}})
	ui.panel(ctx, "board_title", {layout = {
		sizing = {width = ui.grow({}), height = ui.fit({})}, layoutDirection = .TopToBottom, childGap = 4,
	}})
	ui.label(ctx, "Tasks", palette.controls.text, 36)
	path := app.document.path if app.document.path != "" else app.startup_path
	theme_label_width := rl.MeasureTextEx(ctx.font, "Theme", CONTROL_TEXT_SIZE, 0).x
	path_width := width - (COMPLETED_WIDTH + theme_label_width + THEME_WIDTH + RELOAD_WIDTH + 48)
	ui.label(ctx, fit_label(ctx.font, path, path_width, 16), palette.controls.muted, 16)
	ui.end_panel(ctx)
	style := ctx.style
	ctx.style.height = 36
	if app.show_completed {ctx.style.surface = palette.selected}
	toggle_label := "Hide completed" if app.show_completed else "Show completed"
	if fixed_button(ctx, "show_completed", toggle_label, COMPLETED_WIDTH, outline = palette.border) && action.kind == .None {
		action.kind = .Toggle_Completed
	}
	ctx.style.surface = style.surface
	ui.label(ctx, "Theme", palette.controls.muted)
	control_frame(ctx, "theme_slot", ui.fixed(THEME_WIDTH), palette.border)
	selected_theme := int(document_theme(&app.document))
	if ui.dropdown(ctx, "theme", &app.theme_picker, &selected_theme, slice.enumerated_array(&THEME_NAMES),
		enabled = app.document.path != "", align_left = true) && action.kind == .None {
		action^ = {kind = .Set_Theme, theme = Theme_Mode(selected_theme)}
	}
	ui.end_panel(ctx)
	if fixed_button(ctx, "reload", "Reload", RELOAD_WIDTH, outline = palette.border) && action.kind == .None {
		action.kind = .Reload
	}
	ctx.style = style
	ui.end_panel(ctx)
}

layout_feedback :: proc(app: ^App, width: f32) {
	ctx := &app.interface
	palette := app.palette
	ui.panel(ctx, "footer", {layout = {
		sizing = {width = ui.grow({}), height = ui.fixed(28)}, childAlignment = {y = .Center}, padding = {top = 4},
	}, border = {width = {top = 1}, color = palette.border}})
	feedback := "Drag tasks to reorder. Drop a text file here to open it."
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
	ui.label(ctx, fit_label(ctx.font, feedback, width, 16), color, 16)
	ui.end_panel(ctx)
}

layout_composer :: proc(app: ^App, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	ui.panel(ctx, "composer", {layout = {
		sizing = {width = ui.grow({}), height = ui.fit({})}, padding = ui.padding(12),
		childAlignment = {y = .Center}, childGap = 10,
	}, backgroundColor = palette.composer, cornerRadius = ui.corners(8),
		border = {width = clay.BorderOutside(1), color = palette.border}})
	ui.label(ctx, "New task", palette.controls.text)
	has_file := app.document.path != ""
	enter := task_field(ctx, palette, "add_text", &app.add_field, has_file)
	can_add := has_file && strings.trim_space(ui.text_field_text(&app.add_field)) != ""
	if (primary_button(ctx, palette, "add", "+ Add task", 122, can_add) || enter) && can_add && action.kind == .None {
		action.kind = .Add
	}
	ui.end_panel(ctx)
}

task_field :: proc(ctx: ^ui.Context, palette: ^Theme_Palette, id: string, field: ^ui.Text_Field, enabled := true) -> bool {
	was_active := field.active
	style := ctx.style
	control_frame(ctx, fmt.tprintf("%s_frame", id), ui.grow({}), palette.outline)
	ctx.style.font_size = TASK_TEXT_SIZE
	ctx.style.pressed = palette.controls.surface
	result := ui.text_input(ctx, id, field, enabled)
	ctx.style = style
	ui.end_panel(ctx)
	return was_active && result.committed && ctx.inputs.activate && ui.focused(ctx, id)
}

primary_button :: proc(ctx: ^ui.Context, palette: ^Theme_Palette, id, label: string, width: f32, enabled: bool) -> bool {
	style := ctx.style
	ctx.style.text = palette.primary_text if enabled else palette.controls.muted
	ctx.style.surface = palette.primary
	ctx.style.hover = palette.primary_hover
	ctx.style.pressed = palette.primary_pressed
	clicked := fixed_button(ctx, id, label, width, enabled)
	ctx.style = style
	return clicked
}

control_frame :: proc(ctx: ^ui.Context, id: string, width: clay.SizingAxis, outline: ui.Color) {
	inset := u16(1 if outline[3] > 0 else 0)
	ui.panel(ctx, id, {layout = {
		sizing = {width = width, height = ui.fixed(ctx.style.height + 2 * f32(inset))}, padding = ui.padding(inset),
	}, cornerRadius = ui.corners(ctx.style.radius + 1), border = {width = clay.BorderOutside(inset), color = outline}})
}

fixed_button :: proc(ctx: ^ui.Context, id, label: string, width: f32, enabled := true, outline: ui.Color = {}) -> bool {
	control_frame(ctx, fmt.tprintf("%s_slot", id), ui.fixed(width), outline)
	clicked := ui.button(ctx, id, label, enabled)
	ui.end_panel(ctx)
	return clicked
}

row_id :: proc(line: int) -> string {return fmt.tprintf("task_%d", line)}
edit_id :: proc(line: int) -> string {return fmt.tprintf("edit_%d", line)}
edit_field_id :: proc(line: int) -> string {return fmt.tprintf("edit_text_%d", line)}
checkbox_id :: proc(line: int) -> string {return fmt.tprintf("complete_%d", line)}

layout_tasks :: proc(app: ^App, width, screen_height: f32, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	lines := app.task_lines[:]
	data := clay.GetScrollContainerData(clay.ID(TASK_LIST))
	scroll: f32
	if data.found && data.scrollPosition != nil {
		scroll = max(0, -data.scrollPosition^[1])
		if app.reset_scroll {scroll = 0}
		viewport_height := data.scrollContainerDimensions.height
		if line, reopened := app.reopened_line.?; reopened {
			if rank, found := slice.binary_search(lines[:app.active_count], line); found {
				top := f32(rank) * ROW_STRIDE
				scroll = clamp(scroll, max(0, top + ROW_HEIGHT - viewport_height), top)
				ui.focus_widget(ctx, checkbox_id(line))
			}
		}
		// Hiding completed tasks can shrink the content while the list is scrolled.
		scroll = min(scroll, max(0, f32(len(lines)) * ROW_STRIDE - viewport_height))
		data.scrollPosition^[1] = -scroll
	}
	app.reopened_line = nil

	ui.panel(ctx, "task_list_frame", {layout = {
		sizing = {width = ui.grow({}), height = ui.grow({})}, padding = ui.padding(12),
	}, backgroundColor = palette.list, cornerRadius = ui.corners(8),
		border = {width = clay.BorderOutside(1), color = palette.border}})
	ui.scroll_panel(ctx, TASK_LIST, {layout = {
		sizing = {width = ui.grow({}), height = ui.grow({})}, layoutDirection = .TopToBottom,
	}})
	if len(lines) == 0 {
		ui.panel(ctx, "empty_list", {layout = {
			sizing = {width = ui.grow({}), height = ui.fixed(ROW_HEIGHT)}, padding = {left = 12},
			childAlignment = {y = .Center},
		}})
		ui.label(ctx, "No tasks" if app.show_completed else "No active tasks", palette.controls.muted, TASK_TEXT_SIZE)
		ui.end_panel(ctx)
	} else {
		// Space for offscreen rows keeps the scroll range and drop positions stable.
		first := min(int(scroll / ROW_STRIDE), len(lines) - 1)
		last := min(first + int(screen_height / ROW_STRIDE) + 2, len(lines))
		app.visible = {first, last}
		spacer(ctx, "tasks_above", f32(first) * ROW_STRIDE)
		// Reserve both sets of padding, the scroll gutter, and the two buttons.
		text_width := width - (24 + 24 + 16 + 20 + CHECKBOX_WIDTH + EDIT_WIDTH)
		for line in lines[first:last] {layout_task_row(app, line, text_width, action)}
		spacer(ctx, "tasks_below", f32(len(lines) - last) * ROW_STRIDE)
	}
	ui.end_panel(ctx)
	ui.end_panel(ctx)
}

spacer :: proc(ctx: ^ui.Context, id: string, height: f32) {
	if height <= 0 {return}
	ui.panel(ctx, id, {layout = {sizing = {width = ui.grow({}), height = ui.fixed(height)}}})
	ui.end_panel(ctx)
}

layout_task_row :: proc(app: ^App, line: int, text_width: f32, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	completed := app.document.lines[line].status == Task_Status.Completed
	editing := app.editing == line
	selected := editing || (app.drag.line == line && app.drag.moving)
	id := row_id(line)
	hovered := !completed && !ctx.inputs.blocked && clay.PointerOver(clay.ID(id))
	background := palette.card_hover if hovered else palette.card
	ui.panel(ctx, id, {layout = {
		sizing = {width = ui.grow({}), height = ui.fixed(ROW_HEIGHT)}, padding = {left = 12, right = 12},
		childAlignment = {y = .Center}, childGap = 10,
	}, backgroundColor = palette.selected if selected else background, cornerRadius = ui.corners(ROW_RADIUS),
		border = {width = clay.BorderOutside(1), color = palette.controls.accent if selected else palette.border}})

	if task_checkbox(ctx, palette, checkbox_id(line), completed) && action.kind == .None {
		action^ = {kind = .Reopen if completed else .Complete, line = line}
	}

	if editing {
		layout_inline_editor(app, line, action)
	} else {
		ui.panel(ctx, fmt.tprintf("task_%d_label", line), {layout = {
			sizing = {width = ui.grow({}), height = ui.fit({})},
		}})
		title := app.document.lines[line].text
		color := palette.controls.muted if completed else palette.controls.text
		label_width := text_width + EDIT_WIDTH + 10 if completed else text_width
		ui.label(ctx, fit_label(ctx.font, title, label_width, TASK_TEXT_SIZE), color, TASK_TEXT_SIZE)
		ui.end_panel(ctx)
		if !completed {
			style := ctx.style
			ctx.style.height = 34
			ctx.style.text, ctx.style.surface = palette.controls.muted, {0, 0, 0, 0}
			if fixed_button(ctx, edit_id(line), "Edit", EDIT_WIDTH, app.editing < 0) && action.kind == .None {
				action^ = {kind = .Edit, line = line}
			}
			ctx.style = style
		}
	}

	ui.end_panel(ctx)
	spacer(ctx, fmt.tprintf("task_%d_gap", line), ROW_GAP)
}

task_checkbox :: proc(ctx: ^ui.Context, palette: ^Theme_Palette, id: string, checked: bool) -> bool {
	style := ctx.style
	ctx.style.height, ctx.style.radius = CHECKBOX_WIDTH - 2, 3
	ctx.style.pressed = palette.primary_pressed
	outline := palette.outline
	if checked {
		outline = palette.primary
		ctx.style.surface, ctx.style.hover = palette.primary, palette.primary_hover
		ctx.style.accent = palette.controls.text
	}
	control_frame(ctx, fmt.tprintf("%s_slot", id), ui.fixed(CHECKBOX_WIDTH), outline)
	clicked := ui.button(ctx, id, "")
	if checked {
		ui.panel(ctx, fmt.tprintf("%s_mark", id), {
			layout = {sizing = {width = ui.fixed(14), height = ui.fixed(14)}},
			floating = {attachTo = .Parent, clipTo = .AttachedParent, zIndex = 1, pointerCaptureMode = .Passthrough,
				attachment = {element = .CenterCenter, parent = .CenterCenter}},
			custom = {customData = &palette.primary_text},
		})
		ui.end_panel(ctx)
	}
	ui.end_panel(ctx)
	ctx.style = style
	return clicked || (!ctx.inputs.blocked && ui.focused(ctx, id) && rl.IsKeyPressed(.SPACE))
}

draw_checkmark :: proc(command: clay.RenderCommand) {
	box := command.boundingBox
	color := raylib_color((^ui.Color)(command.renderData.custom.customData)^)
	corner := rl.Vector2{box.x + 5, box.y + 11}
	rl.DrawLineEx({box.x + 1, box.y + 7}, corner, 2, color)
	rl.DrawLineEx(corner, {box.x + 13, box.y + 3}, 2, color)
}

layout_inline_editor :: proc(app: ^App, line: int, action: ^Action) {
	ctx := &app.interface
	palette := app.palette
	enter := task_field(ctx, palette, edit_field_id(line), &app.edit_field)
	can_save := strings.trim_space(ui.text_field_text(&app.edit_field)) != ""
	if (primary_button(ctx, palette, "save", "Save", 76, can_save) || enter) && can_save && action.kind == .None {
		action.kind = .Save
	}
	if fixed_button(ctx, "cancel", "Cancel", 80, outline = palette.border) && action.kind == .None {action.kind = .Cancel}
	text_color := ctx.style.text
	ctx.style.text = palette.danger
	if fixed_button(ctx, "delete", "Delete", 80, outline = palette.border) && action.kind == .None {action.kind = .Delete}
	ctx.style.text = text_color
}

task_input :: proc(app: ^App, controls: ui.Inputs) -> Action {
	if controls.blocked || controls.cancel || app.theme_picker.open || app.editing >= 0 {
		app.drag = {line = -1}
		return {}
	}
	point := controls.pointer
	if rl.IsMouseButtonPressed(.LEFT) {
		ctx := &app.interface
		view, found := ui.bounds(ctx, TASK_LIST)
		first, last := app.visible[0], min(app.visible[1], app.active_count)
		if found && first < last && rl.CheckCollisionPointRec(point, view) {
			for line in app.task_lines[first:last] {
				row, row_found := ui.bounds(ctx, row_id(line))
				if !row_found || !rl.CheckCollisionPointRec(point, row) {continue}
				edit, _ := ui.bounds(ctx, edit_id(line))
				checkbox, _ := ui.bounds(ctx, fmt.tprintf("%s_slot", checkbox_id(line)))
				if !rl.CheckCollisionPointRec(point, edit) && !rl.CheckCollisionPointRec(point, checkbox) {
					app.drag = {line, point, false}
				}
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
	if !drag.moving {return {kind = .Edit, line = drag.line}}
	if drop := drop_target(app, point); drop.valid {
		return {kind = .Move, line = drag.line, before = drop.before}
	}
	return {}
}

Drop_Target :: struct {
	valid: bool,
	before: int,
	indicator: rl.Rectangle,
}

drop_target :: proc(app: ^App, point: rl.Vector2) -> Drop_Target {
	view, found := ui.bounds(&app.interface, TASK_LIST)
	if !found || !rl.CheckCollisionPointRec(point, view) {return {}}
	first := app.visible[0]
	lines := app.task_lines[:app.active_count]
	if first >= len(lines) {return {}}
	row, row_found := ui.bounds(&app.interface, row_id(lines[first]))
	if !row_found {return {}}

	start := row.y - f32(first) * ROW_STRIDE
	if len(app.task_lines) > len(lines) && point.y >= start + f32(len(lines)) * ROW_STRIDE {return {}}
	rank := clamp(int(math.floor((point.y - start + ROW_STRIDE - ROW_HEIGHT / 2) / ROW_STRIDE)), 0, len(lines))
	y := clamp(start + f32(rank) * ROW_STRIDE - ROW_GAP / 2, view.y + 1, view.y + view.height - 4)
	before := lines[rank] if rank < len(lines) else -1
	return {valid = true, before = before, indicator = {view.x, y, view.width, 3}}
}

draw_drag :: proc(app: ^App, point: rl.Vector2, dimensions: [2]f32) {
	if !app.drag.moving {return}
	palette := app.palette
	if target := drop_target(app, point); target.valid {
		rl.DrawRectangleRec(target.indicator, raylib_color(palette.controls.accent))
	}
	width := min(380, dimensions[0] / 2)
	x := clamp(point.x + 12, 0, dimensions[0] - width)
	y := clamp(point.y + 12, 0, dimensions[1] - ROW_HEIGHT)
	row := rl.Rectangle{x, y, width, ROW_HEIGHT}
	roundness :: 2.0 * ROW_RADIUS / ROW_HEIGHT
	rl.DrawRectangleRounded({x + 2, y + 3, width, ROW_HEIGHT}, roundness, 8, {0, 0, 0, 55})
	rl.DrawRectangleRounded(row, roundness, 8, raylib_color(palette.card))
	rl.DrawRectangleRoundedLinesEx(row, roundness, 8, 1, raylib_color(palette.controls.accent))
	font := app.interface.font
	text := fit_label(font, app.document.lines[app.drag.line].text, width - 24, TASK_TEXT_SIZE)
	rl.DrawTextEx(font, fmt.ctprintf("%s", text), {x + 12, y + (ROW_HEIGHT - TASK_TEXT_SIZE) / 2},
		TASK_TEXT_SIZE, 0, raylib_color(palette.controls.text))
}
