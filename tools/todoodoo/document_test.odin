package main

import "core:os"
import "core:testing"

@(test)
document_creates_and_edits_a_text_file :: proc(t: ^testing.T) {
	directory := document_test_directory("todoodoo-create-*")
	defer testing.expect_value(t, os.remove(directory), nil)
	path := document_test_path(directory, "todo.txt")
	defer os.remove(path)
	doc: Task_Document
	defer document_close(&doc)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	testing.expect(t, !os.exists(path))
	if !testing.expect_value(t, document_add(&doc, "  Pick a café  "), nil) {return}
	document_expect_file(t, path, "? Pick a café\n")
	if !testing.expect_value(t, document_edit(&doc, 0, "Reserve a table", .In_Progress), nil) {return}
	document_expect_file(t, path, "* Reserve a table\n")
	testing.expect(t, document_add(&doc, "one\n$ two") != nil)
	testing.expect(t, document_edit(&doc, 0, " ") != nil)
	document_expect_file(t, path, "* Reserve a table\n")
	if !testing.expect_value(t, document_delete(&doc, 0), nil) {return}
	document_expect_file(t, path, "")
	testing.expect_value(t, len(doc.lines), 0)
}

@(test)
document_moves_and_reorders_tasks_without_reformatting_notes :: proc(t: ^testing.T) {
	directory := document_test_directory("todoodoo-move-*")
	defer testing.expect_value(t, os.remove(directory), nil)
	path := document_test_path(directory, "todo.txt")
	defer os.remove(path)
	assert(os.write_entire_file(path, UTF8_BOM + "Release\r\n?\tfirst\r\n  ? a note\n* second\r\n\r\n$ archived") == nil)
	doc: Task_Document
	defer document_close(&doc)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	testing.expect_value(t, len(doc.lines), 6)
	testing.expect(t, doc.lines[2].status == nil)
	testing.expect_value(t, doc.lines[1].text, "first")
	if !testing.expect_value(t, document_move(&doc, 1, .In_Progress, 3), nil) {return}
	document_expect_file(t, path, UTF8_BOM + "Release\r\n  ? a note\n*\tfirst\r\n* second\r\n\r\n$ archived")
	if !testing.expect_value(t, document_move(&doc, 2, .In_Progress), nil) {return}
	document_expect_file(t, path, UTF8_BOM + "Release\r\n  ? a note\n* second\r\n*\tfirst\r\n\r\n$ archived")
	if !testing.expect_value(t, document_move(&doc, 5, .In_Progress, 2), nil) {return}
	document_expect_file(t, path, UTF8_BOM + "Release\r\n  ? a note\n* archived\r\n* second\r\n*\tfirst\r\n\r\n")
}

@(test)
document_completion_and_reopening_change_only_the_task_marker :: proc(t: ^testing.T) {
	directory := document_test_directory("todoodoo-complete-*")
	defer testing.expect_value(t, os.remove(directory), nil)
	path := document_test_path(directory, "todo.txt")
	defer os.remove(path)
	assert(os.write_entire_file(path, UTF8_BOM + "dark mode\r\n*\t  Café  \n?\r\n?\t  \t") == nil)
	doc: Task_Document
	defer document_close(&doc)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	if !testing.expect_value(t, document_complete(&doc, 1), nil) {return}
	if !testing.expect_value(t, document_complete(&doc, 2), nil) {return}
	if !testing.expect_value(t, document_complete(&doc, 3), nil) {return}
	testing.expect_value(t, document_complete(&doc, 0), os.Error(os.General_Error.Invalid_File))
	document_expect_file(t, path, UTF8_BOM + "dark mode\r\n$\t  Café  \n$\r\n$\t  \t")
	if !testing.expect_value(t, document_reopen(&doc, 1), nil) {return}
	if !testing.expect_value(t, document_reopen(&doc, 2), nil) {return}
	if !testing.expect_value(t, document_reopen(&doc, 3), nil) {return}
	testing.expect_value(t, document_reopen(&doc, 0), os.Error(os.General_Error.Invalid_File))
	testing.expect_value(t, document_reopen(&doc, 1), os.Error(os.General_Error.Invalid_File))
	testing.expect_value(t, document_reopen(&doc, 4), os.Error(os.General_Error.Invalid_File))
	document_expect_file(t, path, UTF8_BOM + "dark mode\r\n?\t  Café  \n?\r\n?\t  \t")
}

@(test)
document_reorders_mixed_active_tasks_without_changing_statuses :: proc(t: ^testing.T) {
	directory := document_test_directory("todoodoo-reorder-*")
	defer testing.expect_value(t, os.remove(directory), nil)
	path := document_test_path(directory, "todo.txt")
	defer os.remove(path)
	original := UTF8_BOM + "dark mode\r\n? first\n$ archived\r\nA note\n*\tsecond\r\n? third\r\n$ done\nTrailing note"
	assert(os.write_entire_file(path, original) == nil)
	doc: Task_Document
	defer document_close(&doc)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	if !testing.expect_value(t, document_reorder(&doc, 1, 4), nil) {return}
	testing.expect_value(t, document_reorder(&doc, 1, 2), os.Error(os.General_Error.Invalid_File))
	testing.expect_value(t, document_reorder(&doc, 2, 4), os.Error(os.General_Error.Invalid_File))
	document_expect_file(t, path, original)
	if !testing.expect_value(t, document_reorder(&doc, 4, 1), nil) {return}
	document_expect_file(t, path, UTF8_BOM + "dark mode\r\n*\tsecond\r\n? first\n$ archived\r\nA note\n? third\r\n$ done\nTrailing note")
	if !testing.expect_value(t, document_reorder(&doc, 1, -1), nil) {return}
	document_expect_file(t, path, UTF8_BOM + "dark mode\r\n? first\n$ archived\r\nA note\n? third\r\n*\tsecond\r\n$ done\nTrailing note")
}

@(test)
document_preserves_other_editors_changes_and_last_open_file :: proc(t: ^testing.T) {
	directory := document_test_directory("todoodoo-reload-*")
	defer testing.expect_value(t, os.remove(directory), nil)
	path := document_test_path(directory, "todo.txt")
	defer os.remove(path)
	invalid := document_test_path(directory, "invalid.txt")
	defer os.remove(invalid)
	assert(os.write_entire_file(path, "? initial") == nil)
	assert(os.write_entire_file(invalid, "\x00 invalid") == nil)
	doc: Task_Document
	defer document_close(&doc)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	testing.expect_value(t, document_open(&doc, invalid), os.Error(os.General_Error.Invalid_File))
	testing.expect_value(t, doc.lines[0].text, "initial")
	assert(os.write_entire_file(path, "? updated outside") == nil)
	testing.expect_value(t, document_add(&doc, "new"), os.Error(DOCUMENT_CHANGED))
	testing.expect_value(t, document_set_theme(&doc, .Dark), os.Error(DOCUMENT_CHANGED))
	testing.expect_value(t, document_theme(&doc), Theme_Mode.System)
	testing.expect_value(t, doc.lines[0].text, "initial")
	document_expect_file(t, path, "? updated outside")
	if !testing.expect_value(t, document_open(&doc, doc.path), nil) {return}
	if !testing.expect_value(t, document_add(&doc, "new"), nil) {return}
	document_expect_file(t, path, "? updated outside\n? new")
}

@(test)
document_keeps_the_theme_header_with_edited_tasks :: proc(t: ^testing.T) {
	directory := document_test_directory("todoodoo-theme-*")
	defer testing.expect_value(t, os.remove(directory), nil)
	path := document_test_path(directory, "todo.txt")
	defer os.remove(path)
	assert(os.write_entire_file(path, UTF8_BOM + "? first\r\nNote\r\n$ last") == nil)
	doc: Task_Document
	defer document_close(&doc)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	if !testing.expect_value(t, document_set_theme(&doc, .Dark), nil) {return}
	document_expect_file(t, path, UTF8_BOM + "dark mode\r\n? first\r\nNote\r\n$ last")
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	testing.expect_value(t, document_theme(&doc), Theme_Mode.Dark)
	testing.expect(t, doc.lines[0].status == nil)
	if !testing.expect_value(t, document_add(&doc, "new"), nil) {return}
	testing.expect(t, document_move(&doc, 4, .New, 0) != nil)
	if !testing.expect_value(t, document_move(&doc, 4, .New, 1), nil) {return}
	document_expect_file(t, path, UTF8_BOM + "dark mode\r\n? new\r\n? first\r\nNote\r\n$ last")
	if !testing.expect_value(t, document_set_theme(&doc, .Light), nil) {return}
	testing.expect_value(t, document_theme(&doc), Theme_Mode.Light)
	document_expect_file(t, path, UTF8_BOM + "light mode\r\n? new\r\n? first\r\nNote\r\n$ last")
	if !testing.expect_value(t, document_set_theme(&doc, .System), nil) {return}
	testing.expect_value(t, document_theme(&doc), Theme_Mode.System)
	document_expect_file(t, path, UTF8_BOM + "? new\r\n? first\r\nNote\r\n$ last")
}

@(test)
document_reads_theme_only_from_the_first_raw_line :: proc(t: ^testing.T) {
	directory := document_test_directory("todoodoo-theme-notes-*")
	defer testing.expect_value(t, os.remove(directory), nil)
	path := document_test_path(directory, "todo.txt")
	defer os.remove(path)
	doc: Task_Document
	defer document_close(&doc)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	if !testing.expect_value(t, document_set_theme(&doc, .System), nil) {return}
	testing.expect(t, !os.exists(path))
	other_lines := [?]string{
		"? dark mode\nlight mode\n",
		"Dark mode\nlight mode\n",
		" dark mode\nlight mode\n",
	}
	for text in other_lines {
		assert(os.write_entire_file(path, text) == nil)
		if !testing.expect_value(t, document_open(&doc, path), nil) {return}
		testing.expect_value(t, document_theme(&doc), Theme_Mode.System)
		if !testing.expect_value(t, document_set_theme(&doc, .System), nil) {return}
		document_expect_file(t, path, text)
	}
	assert(os.write_entire_file(path, "dark mode\nlight mode\n? a task") == nil)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	if !testing.expect_value(t, document_set_theme(&doc, .System), nil) {return}
	testing.expect_value(t, document_theme(&doc), Theme_Mode.System)
	document_expect_file(t, path, "\nlight mode\n? a task")
	assert(os.write_entire_file(path, "? intro\nlight mode\n? a task") == nil)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	if !testing.expect_value(t, document_move(&doc, 0, .New), nil) {return}
	testing.expect_value(t, document_theme(&doc), Theme_Mode.System)
	document_expect_file(t, path, "\nlight mode\n? a task\n? intro")
	assert(os.write_entire_file(path, "? intro\nlight mode\n? a task") == nil)
	if !testing.expect_value(t, document_open(&doc, path), nil) {return}
	if !testing.expect_value(t, document_delete(&doc, 0), nil) {return}
	testing.expect_value(t, document_theme(&doc), Theme_Mode.System)
	document_expect_file(t, path, "\nlight mode\n? a task")
}

// Odin's runner gives every test the same random seed. Distinct directory patterns
// keep test paths separate even when workers generate the same random sequence.
document_test_directory :: proc(pattern: string) -> string {
	path, error := os.make_directory_temp("", pattern, context.temp_allocator)
	assert(error == nil)
	return path
}

document_test_path :: proc(directory, name: string) -> string {
	path, error := os.join_path({directory, name}, context.temp_allocator)
	assert(error == nil)
	return path
}

document_expect_file :: proc(t: ^testing.T, path, expected: string) {
	data, error := os.read_entire_file(path, context.allocator)
	defer delete(data)
	if !testing.expect_value(t, error, nil) {return}
	testing.expect_value(t, string(data), expected)
}
