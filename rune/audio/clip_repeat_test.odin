package audio

import "core:encoding/json"
import "core:testing"
import "rune:ecs"
import rl "vendor:raylib"

@(test)
audio_avoid_repeat_configuration_is_opt_in :: proc(t: ^testing.T) {
	testing.expect(t, !ecs.default_audio_player().avoid_repeat)
	for source, index in ([4]string{
		`{"clips":["a.ogg","b.ogg"]}`,
		`{"clips":["a.ogg","b.ogg"],"avoid_repeat":true}`,
		`{"clips":["a.ogg","b.ogg"],"avoid_repeat":false}`,
		`{"clips":["a.ogg","b.ogg"],"avoid_repeat":"true"}`,
	}) {
		data: json.Value
		assert(json.unmarshal(transmute([]u8)source, &data, allocator=context.temp_allocator) == nil)
		player, valid := ecs.audio_player_from_json(data)
		testing.expect_value(t, valid, index != 3)
		testing.expect_value(t, player.avoid_repeat, index == 1)
	}
}

@(test)
audio_avoid_repeat_skips_duplicate_paths_and_preserves_ordered_clips :: proc(t: ^testing.T) {
	player := ecs.default_audio_player()
	player.avoid_repeat = true
	player.clips = []string{"a.ogg", "a.ogg", "b.ogg"}
	testing.expect_value(t, select_clip(player, 0, "a.ogg"), "b.ogg")
	testing.expect_value(t, select_clip(player, 0, "b.ogg"), "a.ogg")

	player.sequential = true
	testing.expect_value(t, select_clip(player, 1, "a.ogg"), "a.ogg")
	testing.expect_value(t, select_clip(player, 2, "b.ogg"), "b.ogg")

	player.sequential = false
	player.clips = []string{"a.ogg", "a.ogg"}
	testing.expect_value(t, select_clip(player, 0, "a.ogg"), "a.ogg")
	player.clips = []string{"a.ogg"}
	testing.expect_value(t, select_clip(player, 0, "a.ogg"), "a.ogg")
	player.clips = nil
	player.sound = "single.ogg"
	testing.expect_value(t, select_clip(player, 0, "single.ogg"), "single.ogg")
}

when #config(AUDIO_REPEAT_RUNTIME_TEST, false) {
	@(test)
	audio_avoid_repeat_preserves_previous_playback_after_preload_and_stop :: proc(t: ^testing.T) {
		registry := ecs.init_registry()
		defer ecs.destroy_registry(&registry)
		assert(ecs.register_builtin_components(&registry))
		world := ecs.init()
		defer ecs.destroy(&world)
		system := init(".")
		defer shutdown(&system)
		if !system.available {testing.fail_now(t, "Clip replay validation requires an audio device")}
		previous_volume := rl.GetMasterVolume()
		rl.SetMasterVolume(0)
		defer rl.SetMasterVolume(previous_volume)

		first :: "examples/first_person_3d/assets/audio/concrete_1.wav"
		second :: "examples/first_person_3d/assets/audio/concrete_2.wav"
		owner := rebind_test_player(&world, &registry, `{"steps":{"clips":["` + first + `","` + second + `"],"avoid_repeat":true}}`)
		key := ecs.Component_Instance{entity=owner, name="steps"}
		if !testing.expect(t, preload(&system, &world, owner, key.name)) {return}
		testing.expect(t, system.instances[key].path == first && system.instances[key].last_played_path == "",
			"preloading reserves resources without recording a previous play")

		if !testing.expect(t, play(&system, &world, owner, key.name)) {return}
		previous := system.instances[key].last_played_path
		if !testing.expect(t, previous == first || previous == second) {return}
		if !testing.expect(t, stop(&system, owner, key.name, 0)) {return}
		update(&system, &world)
		if !testing.expect(t, preload(&system, &world, owner, key.name)) {return}
		testing.expect_value(t, system.instances[key].last_played_path, previous)

		for _ in 0..<4 {
			if !testing.expect(t, play(&system, &world, owner, key.name)) {return}
			expected := second if previous == first else first
			current := system.instances[key]
			testing.expect_value(t, current.path, expected)
			testing.expect_value(t, current.last_played_path, expected)
			previous = current.last_played_path
		}
	}
}
