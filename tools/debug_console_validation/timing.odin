package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import "rune:console"
import rune "rune:core"
import "rune:ecs"
import rl "vendor:raylib"

timing_command_result :: proc(dev: ^console.Console, command: string) -> json.Object {
	errors := dev.error_count
	assert(console.execute(dev, command) && dev.error_count == errors, command)
	return dev.result_data.(json.Object)
}

timing_result_number :: proc(result: json.Object, key: string) -> f64 {
	value, ok := ecs.read_number(result[key])
	assert(ok, key)
	return f64(value)
}

validate_timing_overlay_commands :: proc() {
	game := rune.Engine{console = console.init()}
	dev := &game.console
	defer console.destroy(dev)
	rune.register_debug_commands(dev)
	rune.bind_debug_console(&game, nil)
	for command in ([3]string{"fps", "frametime", "stopwatch"}) {
		assert(!timing_command_result(dev, command)["enabled"].(json.Boolean))
	}
	assert(timing_command_result(dev, "fps on")["enabled"].(json.Boolean))
	assert(!timing_command_result(dev, "frametime")["enabled"].(json.Boolean))
	assert(timing_command_result(dev, "frametime on")["enabled"].(json.Boolean))
	assert(!timing_command_result(dev, "fps off")["enabled"].(json.Boolean))
	assert(timing_command_result(dev, "frametime")["enabled"].(json.Boolean))

	result := timing_command_result(dev, "stopwatch on")
	assert(result["enabled"].(json.Boolean) && !result["running"].(json.Boolean))
	assert(timing_result_number(result, "elapsed_seconds") == 0)
	assert(console.execute(dev, "pause") && rune.is_paused(&game))
	assert(timing_command_result(dev, "stopwatch start")["running"].(json.Boolean))
	time.sleep(5 * time.Millisecond)
	result = timing_command_result(dev, "stopwatch off")
	assert(!result["enabled"].(json.Boolean) && result["running"].(json.Boolean))
	running := timing_result_number(result, "elapsed_seconds")
	assert(running > 0 && game.debug.simulation_updates == 0)
	result = timing_command_result(dev, "stopwatch start")
	assert(result["enabled"].(json.Boolean) && timing_result_number(result, "elapsed_seconds") >= running)
	result = timing_command_result(dev, "stopwatch stop")
	assert(result["enabled"].(json.Boolean) && !result["running"].(json.Boolean))
	frozen := timing_result_number(result, "elapsed_seconds")
	assert(frozen >= running)
	assert(timing_result_number(timing_command_result(dev, "stopwatch"), "elapsed_seconds") == frozen)
	assert(timing_result_number(timing_command_result(dev, "stopwatch start"), "elapsed_seconds") >= frozen)
	assert(!timing_command_result(dev, "stopwatch off")["enabled"].(json.Boolean))
	result = timing_command_result(dev, "stopwatch reset")
	assert(!result["enabled"].(json.Boolean) && result["running"].(json.Boolean))
	assert(timing_result_number(result, "elapsed_seconds") == 0)
	assert(!timing_command_result(dev, "stopwatch stop")["running"].(json.Boolean))
	assert(timing_result_number(timing_command_result(dev, "stopwatch reset"), "elapsed_seconds") == 0)

	for command in ([3]string{"fps toggle", "frametime off extra", "stopwatch start extra"}) {
		errors := dev.error_count
		assert(console.execute(dev, command) && dev.error_count == errors + 1, command)
	}
	assert(!timing_command_result(dev, "fps")["enabled"].(json.Boolean))
	assert(timing_command_result(dev, "frametime")["enabled"].(json.Boolean))
	assert(!timing_command_result(dev, "stopwatch")["running"].(json.Boolean))
	completion_line(dev, "fps o")
	expect_completion(dev, "fps off")
	expect_completion(dev, "fps on")
	completion_line(dev, "frametime of")
	expect_completion(dev, "frametime off")
	completion_line(dev, "stopwatch st")
	expect_completion(dev, "stopwatch start")
	expect_completion(dev, "stopwatch stop")
}

Timing_Test_Background :: rl.Color{111, 67, 79, 255}

timing_test_draw :: proc(game: ^rune.Engine) {
	assert(game.debug.frame < 200, "timing overlay inbox must complete")
	startup := game.project.timing_overlays
	assert(startup.stopwatch && startup.fps && startup.frame_time, "console commands must preserve project startup settings")
	rl.DrawRectangle(0, 0, rl.GetScreenWidth(), rl.GetScreenHeight(), Timing_Test_Background)
}

validate_timing_capture :: proc(path: string, expected_rows: int) {
	path_c, _ := strings.clone_to_cstring(path, context.temp_allocator)
	image := rl.LoadImage(path_c)
	assert(image.data != nil, path)
	defer rl.UnloadImage(image)
	left, top := image.width, image.height
	right, bottom: i32
	ink_pixels, row_count: int
	row_left := [3]i32{image.width, image.width, image.width}
	in_row := false
	for y: i32 = 0; y < image.height; y += 1 {
		line_left := image.width
		for x: i32 = 0; x < image.width; x += 1 {
			if rl.GetImageColor(image, x, y) == Timing_Test_Background {continue}
			assert(x >= image.width / 2 && y < image.height / 2, "only the top-right readouts may change capture pixels")
			line_left = min(line_left, x)
			right = max(right, x)
			ink_pixels += 1
		}
		if line_left == image.width {
			in_row = false
			continue
		}
		if !in_row {
			assert(row_count < expected_rows, "unexpected timing readout in capture")
			row_count += 1
			in_row = true
		}
		row_left[row_count - 1] = min(row_left[row_count - 1], line_left)
		left = min(left, line_left)
		top = min(top, y)
		bottom = y
	}
	assert(row_count == expected_rows, "each visible readout must have its own line of text")
	if row_count == 0 {return}
	area := int(right - left + 1) * int(bottom - top + 1)
	assert(4*ink_pixels < 3*area, "the scene should remain visible around the glyphs")
	for index in 1..<row_count {
		assert(abs(row_left[0] - row_left[index]) <= max(2, image.width / 100),
			"readouts should share a left edge apart from font bearings")
	}
}

validate_timing_overlay_views :: proc() {
	directory, err := os.make_directory_temp("build", "console-timing-*", context.temp_allocator)
	assert(err == nil)
	defer os.remove(directory)
	project := fmt.tprintf("%s/project.json", directory)
	defer os.remove(project)
	assert(os.write_entire_file(project, `{
		"name":"Console timing validation",
		"window":{"width":600,"height":400,"target_fps":60,"vsync":false},
		"timing_overlays":{"stopwatch":true,"fps":true,"frame_time":true},
		"hot_reload":{"enabled":false}
	}`) == nil)
	for scene_loop in ([2]bool{false, true}) {
		game, loaded := rune.init(project)
		assert(loaded)
		game.console.is_open = scene_loop
		assert(console.enable_remote(&game.console, directory))
		request := fmt.tprintf("%s/request.batch", directory)
		reply := fmt.tprintf("%s/request.result.json", directory)
		defer os.remove(reply)
		paths: [5]string
		for &path, index in paths {path = fmt.tprintf("%s/frame-%d.png", directory, index)}
		defer for path in paths {os.remove(path)}
		commands := fmt.tprintf("pause\nprofile 70\ncapture %s\nstopwatch\nfps\nframetime\nstopwatch off\ncapture %s\nfps off\ncapture %s\nframetime off\nstopwatch on\nstopwatch stop\ncapture %s\nstopwatch off\ncapture %s\nquit",
			paths[0], paths[1], paths[2], paths[3], paths[4])
		assert(os.write_entire_file(request, commands) == nil)
		if scene_loop {
			world := ecs.init()
			assert(rune.register_system(&game, {name = "timing-overlay-validation", draw_ui = proc(engine: ^rune.Engine, world: ^ecs.World) {timing_test_draw(engine)}}))
			rune.run_scene(&game, &world)
		} else {
			rune.run_callbacks(&game, proc(engine: ^rune.Engine) {assert(false, "simulation must stay paused")}, timing_test_draw)
		}
		bytes, read_error := os.read_entire_file(reply, context.temp_allocator)
		assert(read_error == nil)
		result: console.Remote_Batch_Result
		assert(json.unmarshal(bytes, &result, allocator = context.temp_allocator) == nil)
		assert(result.ok && result.complete && result.completed == 17)
		for entry in result.results[3:6] {
			assert(entry.data.(json.Object)["enabled"].(json.Boolean), "the project should enable each readout before any toggle command")
		}
		stopwatch := result.results[3].data.(json.Object)
		assert(stopwatch["running"].(json.Boolean) && timing_result_number(stopwatch, "elapsed_seconds") > 0,
			"the configured stopwatch should count during a paused startup")
		assert(timing_result_number(result.results[4].data.(json.Object), "fps") > 0)
		assert(timing_result_number(result.results[5].data.(json.Object), "frame_ms") > 0)
		expected_rows := [5]int{3, 2, 1, 1, 0}
		for path, index in paths {
			validate_timing_capture(path, expected_rows[index])
		}
	}
	fmt.println("Console timing overlays: command results and captured HUD passed in both engine loops")
}
