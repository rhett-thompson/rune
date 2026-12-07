package main

import "core:fmt"
import "core:os"
import "core:strings"
import "rune:ui"
import rl "vendor:raylib"

Lane :: struct {
	lines: [dynamic]int,
	visible: [2]int,
}

Card_Drag :: struct {
	line: int,
	origin: rl.Vector2,
	moving: bool,
}

Action_Kind :: enum { None, Save, Cancel, Edit, Delete, Reload, Move, Set_Theme }
Action :: struct {
	kind: Action_Kind,
	line, before: int,
	status: Task_Status,
	theme: Theme_Mode,
}

App :: struct {
	interface: ui.Context,
	document: Task_Document,
	lanes: [Task_Status]Lane,
	field: ui.Text_Field,
	status_picker: ui.Dropdown,
	theme_picker: ui.Dropdown,
	palette: ^Theme_Palette,
	draft_status: int,
	editing: int,
	drag: Card_Drag,
	reset_scroll: bool,
	startup_path: string,
	notice: string,
	error: os.Error,
}

main :: proc() {
	rl.SetTraceLogLevel(.WARNING)
	rl.SetConfigFlags({.WINDOW_RESIZABLE, .MSAA_4X_HINT})
	rl.InitWindow(960, 610, "todoodoo")
	if !rl.IsWindowReady() {return}
	defer rl.CloseWindow()
	rl.SetWindowMinSize(720, 400)
	rl.SetExitKey(rl.KeyboardKey(0))
	rl.SetTargetFPS(60)

	font := load_board_font()
	defer if font.texture.id != rl.GetFontDefault().texture.id {rl.UnloadFont(font)}
	app := App{editing = -1, drag = {line = -1}}
	if !ui.init(&app.interface, font) {return}
	defer ui.destroy(&app.interface)
	defer document_close(&app.document)
	defer for &lane in app.lanes {delete(lane.lines)}

	app.startup_path = startup_path()
	defer delete(app.startup_path)
	open_board(&app, app.startup_path)
	for !rl.WindowShouldClose() {
		update_board(&app)
		free_all(context.temp_allocator)
	}
}

startup_path :: proc() -> string {
	if len(os.args) > 1 && os.args[1] != "" {
		path, _ := strings.clone(os.args[1])
		return path
	}
	executable, err := os.get_executable_path(context.temp_allocator)
	if err != nil {
		path, _ := strings.clone("todo.txt")
		return path
	}
	path, _ := os.join_path({os.dir(executable), "todo.txt"}, context.allocator)
	return path
}

open_board :: proc(app: ^App, path: string) {
	err := document_open(&app.document, path)
	if err != nil {
		app.notice, app.error = "Could not open the task file", err
		return
	}
	app.notice, app.error = "", nil
	clear_editor(app)
	app.theme_picker = {}
	rebuild_lanes(app)
	app.reset_scroll = true
	rl.SetWindowTitle(fmt.ctprintf("todoodoo - %s", os.base(app.document.path)))
}

rebuild_lanes :: proc(app: ^App) {
	app.drag = {line = -1}
	for &lane in app.lanes {
		clear(&lane.lines)
		lane.visible = {}
	}
	for line, i in app.document.lines {
		if status, ok := line.status.?; ok {append(&app.lanes[status].lines, i)}
	}
}

clear_editor :: proc(app: ^App) {
	app.editing = -1
	app.field = {}
	app.status_picker = {}
}

apply_action :: proc(app: ^App, action: Action) {
	err: os.Error
	switch action.kind {
	case .None:
		return
	case .Cancel:
		clear_editor(app)
		app.notice, app.error = "", nil
		return
	case .Reload:
		open_board(app, app.document.path if app.document.path != "" else app.startup_path)
		return
	case .Set_Theme:
		line_count := len(app.document.lines)
		err = document_set_theme(&app.document, action.theme)
		if err != nil {
			app.notice, app.error = "Could not save the theme to the task file", err
			return
		}
		app.notice, app.error = "", nil
		line_shift := len(app.document.lines) - line_count
		if line_shift != 0 {
			if app.editing >= 0 {app.editing += line_shift}
			rebuild_lanes(app)
		}
		return
	case .Edit:
		line := app.document.lines[action.line]
		if !ui.text_field_set(&app.field, line.text) {
			app.notice, app.error = "This task is too long or contains characters the editor cannot enter.", nil
			return
		}
		app.editing = action.line
		app.draft_status = int(line.status.?)
		app.status_picker = {}
		app.field.active = true
		ui.reset_focus(&app.interface)
		app.notice, app.error = "", nil
		return
	case .Save:
		text := strings.trim_space(ui.text_field_text(&app.field))
		if text == "" {return}
		if app.editing >= 0 {
			err = document_edit(&app.document, app.editing, text, Task_Status(app.draft_status))
		} else {
			err = document_add(&app.document, text)
		}
	case .Delete:
		err = document_delete(&app.document, app.editing)
	case .Move:
		err = document_move(&app.document, action.line, action.status, action.before)
	}
	if err != nil {
		app.notice, app.error = "Could not save the task file", err
		return
	}
	app.notice, app.error = "", nil
	if action.kind != .Move {clear_editor(app)}
	rebuild_lanes(app)
}

update_board :: proc(app: ^App) {
	if rl.IsFileDropped() {
		files := rl.LoadDroppedFiles()
		if files.count == 1 {
			open_board(app, string(files.paths[0]))
		} else {
			app.notice, app.error = "Drop one task file at a time.", nil
		}
		rl.UnloadDroppedFiles(files)
	}
	refresh_theme(app)
	shift := rl.IsKeyDown(.LEFT_SHIFT) || rl.IsKeyDown(.RIGHT_SHIFT)
	tab := rl.IsKeyPressed(.TAB)
	enter := rl.IsKeyPressed(.ENTER) || rl.IsKeyPressed(.KP_ENTER)
	picker_open := app.status_picker.open || app.theme_picker.open
	controls := ui.Inputs{
		pointer = rl.GetMousePosition(), pointer_down = rl.IsMouseButtonDown(.LEFT),
		scroll = rl.GetMouseWheelMoveV(), blocked = !rl.IsWindowFocused(),
		next = (tab && !shift) || (picker_open && rl.IsKeyPressed(.DOWN)),
		previous = (tab && shift) || (picker_open && rl.IsKeyPressed(.UP)),
		activate = enter, cancel = rl.IsKeyPressed(.ESCAPE),
	}
	action := card_input(app, controls)
	if action.kind == .None && !controls.blocked && rl.IsKeyPressed(.F5) {action.kind = .Reload}
	if action.kind == .None && !controls.blocked && controls.cancel && !picker_open {action.kind = .Cancel}

	dimensions := [2]f32{f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())}
	if ui.begin(&app.interface, dimensions, controls, rl.GetFrameTime()) {
		layout_board(app, dimensions, controls, &action)
		if !ui.finish(&app.interface) {
			app.notice, app.error = "Could not lay out the board.", nil
			fmt.eprintln(ui.last_error(&app.interface))
		}
	}
	rl.BeginDrawing()
	rl.ClearBackground(raylib_color(app.palette.background))
	ui.draw(&app.interface)
	draw_drag(app, controls.pointer, dimensions)
	rl.EndDrawing()
	apply_action(app, action)
}
