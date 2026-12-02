package main

import example_text "../shared/text"

import "core:fmt"
import "core:os"
import rune "rune:core"
import "rune:ecs"
import "rune:input"
import "rune:r3d_bridge"
import rl "vendor:raylib"

bridge: r3d_bridge.Context
profile: ecs.Entity
compare_aa: bool
cmaa2_selected: bool

start :: proc(game: ^rune.Engine, world: ^ecs.World) {
	if !bridge.initialized {
		ok: bool
		bridge, ok = r3d_bridge.init("examples/post_processing_3d", rl.GetRenderWidth(), rl.GetRenderHeight(), settings = game.project.render_3d, worker_pool = game.worker_pool)
		if !ok {fmt.eprintln("Could not initialize r3d")}
	}
	profile, _ = ecs.find_entity_by_id(world, "post")
}

update :: proc(game: ^rune.Engine, world: ^ecs.World) {
	controls := rune.input_state(game)
	if compare_aa && !controls.captured && rl.IsKeyPressed(.F8) {cmaa2_selected = !cmaa2_selected}
	value, found := ecs.get(world, profile, ecs.PostProcessing)
	if !found {return}
	previous := value
	if input.pressed(controls, "toggle") {value.enabled = !value.enabled}
	if input.pressed(controls, "bloom") {value.bloom.mode = .additive if value.bloom.mode == .disabled else .disabled}
	if input.pressed(controls, "ssao") {value.ssao.enabled = !value.ssao.enabled}
	if input.pressed(controls, "dof") {value.dof.enabled = !value.dof.enabled}
	if input.pressed(controls, "tonemap") {value.tonemap.mode = ecs.Post_Tonemap_Mode((int(value.tonemap.mode) + 1) % 5)}
	if input.pressed(controls, "exposure_up") {value.tonemap.exposure = min(8, value.tonemap.exposure + 0.1)}
	if input.pressed(controls, "exposure_down") {value.tonemap.exposure = max(0, value.tonemap.exposure - 0.1)}
	if value != previous {ecs.set(world, profile, value)}
}

draw :: proc(game: ^rune.Engine, world: ^ecs.World) {
	settings := r3d_bridge.Scene3D_Settings{background_color = {9,13,22,255}}
	comparison_profile: ecs.PostProcessing
	comparison_active: bool
	if compare_aa {
		camera, _, _ := ecs.active_camera_3d(world)
		comparison_profile, comparison_active = ecs.active_post_processing(world, camera)
		if comparison_active {
			comparison_profile.anti_aliasing = .cmaa2 if cmaa2_selected else .smaa_ultra
			settings.post_processing_override = &comparison_profile
		}
	}
	r3d_bridge.draw_scene_ex(&bridge, world, rune.asset_manager(game), settings)
	value, _ := ecs.get(world, profile, ecs.PostProcessing)
	rl.DrawRectangle(0, 0, rl.GetScreenWidth(), 140, {8,12,20,225})
	example_text.draw("POST PROCESSING / LIGHT GALLERY", 28, 20, 28, {225,238,255,255})
	example_text.draw(fmt.ctprintf("Profile: %s   |   Bloom: %s   |   SSAO: %s   |   DoF: %s   |   %v / exposure %.1fx",
		"ON" if value.enabled else "OFF", "ON" if value.bloom.mode != .disabled else "OFF",
		"ON" if value.ssao.enabled else "OFF", "ON" if value.dof.enabled else "OFF",
		value.tonemap.mode, value.tonemap.exposure), 28, 60, 18, {135,205,230,255})
	example_text.draw("Keys: Space/B/O/D/T | Pad: A/B/X/Y/LB | Up/Down exposure", 28, 91, 18, {185,196,213,255})
	if compare_aa {
		label: cstring = "SMAA Ultra  |  F8 switches to CMAA2"
		if !comparison_active {
			label = "AA comparison paused while the profile is off"
		} else if bridge.frame_stats.cmaa2_active {
			label = "CMAA2  |  F8 switches to SMAA Ultra"
		} else if cmaa2_selected {
			label = "SMAA Ultra  |  CMAA2 shader unavailable"
		}
		example_text.draw(label, 28, 115, 18, {135,205,230,255})
	}
	example_text.draw("Mouse / RB + RS orbit | LT/RT zoom. Edit scenes/main.scene.json to reload.", 28, rl.GetScreenHeight()-35, 18, {210,220,235,255})
}

shutdown :: proc(game: ^rune.Engine, world: ^ecs.World) {
	r3d_bridge.shutdown(&bridge)
}

main :: proc() {
	for arg in os.args[1:] {
		if arg == "--cmaa2" {compare_aa = true}
	}
	cmaa2_selected = compare_aa
	game, ok := rune.init("examples/post_processing_3d/project.json")
	if !ok {fmt.eprintln("Could not load post-processing project"); return}
	defer rune.shutdown(&game)
	if !example_text.init(&game.assets) { fmt.eprintln("Could not load shared example font"); return }
	if !rune.register_system(&game, {name = "post_processing", start = start, on_scene_reloaded = start,
		update = update, draw = draw, shutdown = shutdown}) {return}
	if !rune.run(&game) {fmt.eprintln(rune.last_scene_error())}
}
