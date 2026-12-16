package audio

import "core:testing"
import "rune:ecs"
import rl "vendor:raylib"

when #config(RUNE_PRELOAD_AUDIO_RUNTIME_TEST, false) {
	@(test)
	audio_preloaded_spatial_one_shot_applies_current_settings_on_first_play :: proc(t: ^testing.T) {
		registry := ecs.init_registry(); defer ecs.destroy_registry(&registry)
		assert(ecs.register_builtin_components(&registry))
		world := ecs.init(); defer ecs.destroy(&world)
		system := init("."); defer shutdown(&system)
		if !system.available {testing.fail_now(t, "Preloaded audio validation requires an audio device")}
		previous_volume := rl.GetMasterVolume()
		rl.SetMasterVolume(0)
		defer rl.SetMasterVolume(previous_volume)

		listener := ecs.create_entity(&world)
		listener_pose := ecs.default_transform()
		assert(ecs.add(&world, &registry, listener, listener_pose))
		assert(ecs.add(&world, &registry, listener, ecs.default_audio_listener()))
		bell :: `{"bell":{"sound":"examples/audio_components/assets/bell.wav","spatial":true,"min_distance":2,"max_distance":10,"max_voices":2}}`
		owner := rebind_test_player(&world, &registry, bell)
		owner_pose := ecs.default_transform()
		owner_pose.position.x = 2
		assert(ecs.add(&world, &registry, owner, owner_pose))
		key := ecs.Component_Instance{entity=owner, name="bell"}
		if !testing.expect(t, preload(&system, &world, owner, key.name)) {return}
		preloaded := system.instances[key]
		if !testing.expect(t, len(preloaded.voices) == 2) {return}
		preloaded_buffer := preloaded.voices[0].sound.stream.buffer

		update(&system, &world)
		testing.expect(t, system.update_stats.idle_preloaded_spatial_skipped == 1 && !system.instances[key].settings_initialized)
		system.force_preloaded_spatial_updates = true
		update(&system, &world)
		testing.expect(t, system.update_stats.idle_preloaded_spatial_updated == 1 && system.instances[key].pan == 1)
		system.force_preloaded_spatial_updates = false

		listener_pose.position.x = 8
		assert(ecs.set_transform(&world, listener, listener_pose))
		player, _ := ecs.get_audio_player(&world, owner, key.name)
		player.volume, player.pitch = 0.75, 0.8
		player.fade_out_on_stop = 0.25
		assert(ecs.set_audio_player(&world, owner, key.name, player))
		update(&system, &world)
		testing.expect(t, system.update_stats.idle_preloaded_spatial_skipped == 1 && system.instances[key].pan == 1)
		testing.expect(t, system.instances[key].fade_out_on_stop == 0.25)
		if !testing.expect(t, play(&system, &world, owner, key.name, 0.5)) {return}
		played := system.instances[key]
		testing.expect(t, played.started && played.next_sequence == 1 && played.voices[0].sound.stream.buffer == preloaded_buffer)
		testing.expect(t, played.volume == 0.1875 && played.pitch == 0.8 && played.pan == -1)
		listener_pose.position.x = 0
		assert(ecs.set_transform(&world, listener, listener_pose))
		update(&system, &world)
		testing.expect(t, system.update_stats.idle_preloaded_spatial_skipped == 0 && system.instances[key].pan == 1)

		autoplay_owner := rebind_test_player(&world, &registry, bell)
		autoplay_key := ecs.Component_Instance{entity=autoplay_owner, name="bell"}
		if !testing.expect(t, preload(&system, &world, autoplay_owner, autoplay_key.name)) {return}
		player, _ = ecs.get_audio_player(&world, autoplay_owner, autoplay_key.name)
		player.play_on_start = true
		assert(ecs.set_audio_player(&world, autoplay_owner, autoplay_key.name, player))
		update(&system, &world)
		testing.expect(t, system.update_stats.idle_preloaded_spatial_skipped == 0 && system.instances[autoplay_key].next_sequence == 1)
		assert(stop(&system, owner, key.name))
		update(&system, &world)
		testing.expect(t, system.update_stats.idle_preloaded_spatial_skipped == 0)
	}

	@(test)
	audio_idle_preload_respects_activation_and_clip_replacement :: proc(t: ^testing.T) {
		registry := ecs.init_registry(); defer ecs.destroy_registry(&registry)
		assert(ecs.register_builtin_components(&registry))
		world := ecs.init(); defer ecs.destroy(&world)
		system := init("."); defer shutdown(&system)
		if !system.available {testing.fail_now(t, "Preloaded audio validation requires an audio device")}
		previous_volume := rl.GetMasterVolume()
		rl.SetMasterVolume(0)
		defer rl.SetMasterVolume(previous_volume)

		parent := ecs.create_entity(&world)
		owner := rebind_test_player(&world, &registry, `{"cue":{"sound":"examples/audio_components/assets/bell.wav","spatial":true}}`)
		assert(ecs.set_parent(&world, owner, parent))
		key := ecs.Component_Instance{entity=owner, name="cue"}
		if !testing.expect(t, preload(&system, &world, owner, key.name)) {return}
		assert(ecs.set_enabled(&world, parent, false))
		update(&system, &world)
		testing.expect(t, system.instances[key].suspended && system.update_stats.idle_preloaded_spatial_skipped == 0)
		assert(ecs.set_enabled(&world, parent, true))
		update(&system, &world)
		testing.expect(t, !system.instances[key].suspended && system.update_stats.idle_preloaded_spatial_skipped == 1)

		player, _ := ecs.get_audio_player(&world, owner, key.name)
		player.sound = "examples/pong/assets/start.wav"
		assert(ecs.set_audio_player(&world, owner, key.name, player))
		update(&system, &world)
		testing.expect(t, system.update_stats.idle_preloaded_spatial_skipped == 0)
		testing.expect(t, system.instances[key].path == player.sound && !system.instances[key].started)
		if !testing.expect(t, play(&system, &world, owner, key.name)) {return}
		testing.expect(t, system.instances[key].voices[0].path == player.sound)
	}
}
