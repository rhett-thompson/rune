package main

import "core:io"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import "rune:pathutil"

Task_Status :: enum {New, In_Progress, Completed}
TASK_MARKERS := [Task_Status]byte{.New = '?', .In_Progress = '*', .Completed = '$'}
DOCUMENT_CHANGED :: os.General_Error.Exist
UTF8_BOM :: "\xEF\xBB\xBF"
DARK_MODE_HEADER :: "dark mode"
LIGHT_MODE_HEADER :: "light mode"

Document_Line :: struct {
	status:    Maybe(Task_Status),
	text:      string,
	separator: string,
	ending:    string,
}

// Line strings borrow from the snapshot and are valid until the next edit or open.
Task_Document :: struct {
	path:          string,
	lines:         [dynamic]Document_Line,
	data:          string,
	mode:          Maybe(os.Permissions),
	default_ending: string,
	final_newline:  bool,
	bom:            bool,
}

document_open :: proc(doc: ^Task_Document, path: string) -> os.Error {
	if path == "" {return .Invalid_Path}
	absolute, path_error := pathutil.absolute(path)
	if path_error != nil {return path_error}
	defer delete(absolute)
	data, mode, read_error := document_read(absolute)
	if read_error != nil {return read_error}
	defer delete(data)
	if !utf8.valid_string(data) || strings.index_byte(data, 0) >= 0 {return .Invalid_File}
	if mode == nil {
		parent, parent_error := os.stat(filepath.dir(absolute), context.temp_allocator)
		if parent_error != nil {return parent_error}
		defer os.file_info_delete(parent, context.temp_allocator)
		if parent.type != .Directory {return .Invalid_Dir}
	}
	document_close(doc)
	doc^ = {path = absolute, data = data, mode = mode}
	absolute, data = "", ""
	document_parse(doc)
	return nil
}

document_close :: proc(doc: ^Task_Document) {
	delete(doc.lines)
	delete(doc.data)
	delete(doc.path)
	doc^ = {}
}

document_theme :: proc(doc: ^Task_Document) -> Theme_Mode {
	if len(doc.lines) == 0 {return .System}
	return document_theme_line(doc.lines[0])
}

document_set_theme :: proc(doc: ^Task_Document, mode: Theme_Mode) -> os.Error {
	current := document_theme(doc)
	if current == mode {return nil}

	header: string
	switch mode {
	case .Dark: header = DARK_MODE_HEADER
	case .Light: header = LIGHT_MODE_HEADER
	case .System:
	}

	if current != .System {
		if mode == .System {return document_commit(doc, doc.lines[1:], mode)}
		lines := slice.clone(doc.lines[:])
		defer delete(lines)
		lines[0].text = header
		return document_commit(doc, lines, mode)
	}

	lines := make([]Document_Line, len(doc.lines) + 1)
	defer delete(lines)
	lines[0].text = header
	copy(lines[1:], doc.lines[:])
	return document_commit(doc, lines, mode)
}

document_theme_line :: proc(line: Document_Line) -> Theme_Mode {
	if line.status == nil {
		switch line.text {
		case DARK_MODE_HEADER: return .Dark
		case LIGHT_MODE_HEADER: return .Light
		}
	}
	return .System
}

document_add :: proc(doc: ^Task_Document, text: string) -> os.Error {
	text := strings.trim_space(text)
	if !document_title_valid(text) {return .Invalid_File}
	lines := make([]Document_Line, len(doc.lines) + 1)
	defer delete(lines)
	copy(lines, doc.lines[:])
	lines[len(doc.lines)] = {status = Task_Status.New, text = text, separator = " "}
	return document_commit(doc, lines)
}

document_edit :: proc(doc: ^Task_Document, index: int, text: string, status: Maybe(Task_Status) = nil) -> os.Error {
	text := strings.trim_space(text)
	if !document_task_index(doc, index) || !document_title_valid(text) {return .Invalid_File}
	lines := slice.clone(doc.lines[:])
	defer delete(lines)
	lines[index].text = text
	if status != nil {lines[index].status = status}
	return document_commit(doc, lines)
}

document_complete :: proc(doc: ^Task_Document, index: int) -> os.Error {
	if !document_task_index(doc, index) {return .Invalid_File}
	return document_move_to(doc, index, index, .Completed)
}

document_reopen :: proc(doc: ^Task_Document, index: int) -> os.Error {
	if !document_task_index(doc, index) || doc.lines[index].status != Task_Status.Completed {
		return .Invalid_File
	}
	return document_move_to(doc, index, index, .New)
}

document_delete :: proc(doc: ^Task_Document, index: int) -> os.Error {
	if !document_task_index(doc, index) {return .Invalid_File}
	lines := make([]Document_Line, len(doc.lines) - 1)
	defer delete(lines)
	copy(lines, doc.lines[:index])
	copy(lines[index:], doc.lines[index + 1:])
	return document_commit(doc, lines)
}

// before_index is a document line index. -1 appends to the destination status.
document_move :: proc(doc: ^Task_Document, index: int, status: Task_Status, before_index: int = -1) -> os.Error {
	if !document_task_index(doc, index) {return .Invalid_File}
	destination := before_index
	if destination == -1 {
		destination = len(doc.lines)
		#reverse for line, i in doc.lines {
			if line.status == status {
				destination = i + 1
				break
			}
		}
	} else if !document_task_index(doc, destination) || doc.lines[destination].status != status {
		return .Invalid_File
	}
	return document_move_to(doc, index, destination, status)
}

// Reorder among active tasks. -1 inserts after the final active task.
document_reorder :: proc(doc: ^Task_Document, index, before_index: int) -> os.Error {
	if !document_task_index(doc, index) || !document_line_is_active(doc.lines[index]) {return .Invalid_File}
	append_to_active := before_index == -1
	destination := len(doc.lines) if append_to_active else before_index
	if !append_to_active && (!document_task_index(doc, destination) || !document_line_is_active(doc.lines[destination])) {
		return .Invalid_File
	}
	#reverse for line, i in doc.lines[:destination] {
		if !document_line_is_active(line) {continue}
		// Dropping in the same visible slot should leave intervening lines in place.
		if i == index {return nil}
		if append_to_active {destination = i + 1}
		break
	}
	return document_move_to(doc, index, destination, doc.lines[index].status.?)
}

document_move_to :: proc(doc: ^Task_Document, index, destination: int, status: Task_Status) -> os.Error {
	destination := destination
	if destination > index {destination -= 1}
	if destination == index && doc.lines[index].status == status {return nil}
	lines := slice.clone(doc.lines[:])
	defer delete(lines)
	task := lines[index]
	task.status = status
	if destination < index {
		copy(lines[destination + 1:index + 1], lines[destination:index])
	} else if destination > index {
		copy(lines[index:destination], lines[index + 1:destination + 1])
	}
	lines[destination] = task
	return document_commit(doc, lines)
}

document_task_index :: proc(doc: ^Task_Document, index: int) -> bool {
	return index >= 0 && index < len(doc.lines) && doc.lines[index].status != nil
}

document_line_is_active :: proc(line: Document_Line) -> bool {
	return line.status != nil && line.status != Task_Status.Completed
}

document_title_valid :: proc(text: string) -> bool {
	return text != "" && strings.index_any(text, "\r\n\x00") < 0 && utf8.valid_string(text)
}

document_read :: proc(path: string, allocator := context.allocator) -> (data: string, mode: Maybe(os.Permissions), err: os.Error) {
	info, stat_error := os.lstat(path, context.temp_allocator)
	if stat_error == .Not_Exist {return "", nil, nil}
	if stat_error != nil {return "", nil, stat_error}
	defer os.file_info_delete(info, context.temp_allocator)
	if info.type != .Regular {return "", nil, .Invalid_File}
	bytes, read_error := os.read_entire_file(path, allocator)
	if read_error != nil {
		delete(bytes, allocator)
		return "", nil, read_error
	}
	return string(bytes), info.mode, nil
}

document_parse :: proc(doc: ^Task_Document) {
	data := doc.data
	doc.bom = strings.has_prefix(data, UTF8_BOM)
	if doc.bom {data = data[len(UTF8_BOM):]}
	doc.final_newline = data == "" || data[len(data) - 1] == '\n'
	doc.default_ending = "\n"
	start := 0
	for c, i in transmute([]byte)data {
		if c != '\n' {continue}
		end := i
		if end > start && data[end - 1] == '\r' {end -= 1}
		ending := data[end:i + 1]
		if start == 0 {doc.default_ending = ending}
		append(&doc.lines, document_parse_line(data[start:end], ending))
		start = i + 1
	}
	if start < len(data) {append(&doc.lines, document_parse_line(data[start:], ""))}
}

document_parse_line :: proc(text, ending: string) -> Document_Line {
	line := Document_Line{text = text, ending = ending}
	if text == "" {return line}
	for marker, status in TASK_MARKERS {
		if text[0] != marker {continue}
		line.status = status
		line.text = text[1:]
		if len(text) > 1 && (text[1] == ' ' || text[1] == '\t') {
			line.separator = text[1:2]
			line.text = text[2:]
		}
		break
	}
	return line
}

document_commit :: proc(doc: ^Task_Document, lines: []Document_Line, theme: Maybe(Theme_Mode) = nil) -> os.Error {
	if doc.path == "" {return .Invalid_Path}
	builder := strings.builder_make(0, len(doc.data))
	defer strings.builder_destroy(&builder)
	if doc.bom {strings.write_string(&builder, UTF8_BOM)}
	desired_theme := theme.? or_else document_theme(doc)
	if desired_theme == .System && len(lines) > 0 && document_theme_line(lines[0]) != .System {
		// Preserve the note in the body when clearing a header or moving a task.
		strings.write_string(&builder, doc.default_ending)
	}
	for line, i in lines {
		if status, is_task := line.status.?; is_task {
			strings.write_byte(&builder, TASK_MARKERS[status])
			strings.write_string(&builder, line.separator)
		}
		strings.write_string(&builder, line.text)
		// A trailing blank line needs a terminator to survive the next parse.
		if i < len(lines) - 1 || doc.final_newline || (line.status == nil && line.text == "") {
			strings.write_string(&builder, line.ending if line.ending != "" else doc.default_ending)
		}
	}
	data := strings.to_string(builder)
	if data == doc.data {return nil}
	owned_data, clone_error := strings.clone(data)
	if clone_error != nil {return clone_error}
	defer delete(owned_data)
	new_mode, write_error := document_write(doc, data)
	if write_error != nil {return write_error}
	delete(doc.lines)
	delete(doc.data)
	doc.lines, doc.data, doc.mode = nil, owned_data, new_mode
	owned_data = ""
	document_parse(doc)
	return nil
}

document_write :: proc(doc: ^Task_Document, data: string) -> (new_mode: os.Permissions, err: os.Error) {
	file, open_error := os.create_temp_file(filepath.dir(doc.path), ".todoodoo-*.tmp")
	if open_error != nil {return {}, open_error}
	staging, clone_error := strings.clone(os.name(file))
	published := false
	defer {
		if file != nil {os.close(file)}
		if !published && staging != "" {os.remove(staging)}
		delete(staging)
	}
	if clone_error != nil {return {}, clone_error}
	when ODIN_OS != .Windows {
		if mode, existed := doc.mode.?; existed {
			os.fchmod(file, mode) or_return
		}
	}
	written := os.write_string(file, data) or_return
	if written != len(data) {return {}, io.Error.Short_Write}
	os.sync(file) or_return
	staged_info := os.fstat(file, context.temp_allocator) or_return
	defer os.file_info_delete(staged_info, context.temp_allocator)
	close_error := os.close(file)
	file = nil
	if close_error != nil {return {}, close_error}

	// Compare the exact file bytes as close to the atomic replacement as possible.
	current, current_mode := document_read(doc.path, context.temp_allocator) or_return
	defer delete(current, context.temp_allocator)
	if current_mode != doc.mode || current != doc.data {return {}, DOCUMENT_CHANGED}
	os.rename(staging, doc.path) or_return
	published = true
	return staged_info.mode, nil
}
