package core

import "core:fmt"
import "core:os"
import "core:testing"
import "rune:ecs"
import "rune:save"
import "rune:scene"

@(test)
project_audio_buses_survive_scene_edits_and_checkpoint_reordering :: proc(t: ^testing.T) {
	directory, err := os.make_directory_temp("", "rune-audio-buses-*", context.allocator)
	if !testing.expect(t, err == nil) {return}
	defer delete(directory)
	defer os.remove(directory)
	project_path := fmt.tprintf("%s/project.json", directory)
	scene_path := fmt.tprintf("%s/main.scene.json", directory)
	sound_path := fmt.tprintf("%s/clip.wav", directory)
	defer os.remove(project_path)
	defer os.remove(scene_path)
	defer os.remove(sound_path)
	assert(os.write_entire_file(project_path, `{
		"name":"Custom buses","window":{},"startup_scene":"main.scene.json","audio_buses":["radio","rain"]
	}`) == nil)
	assert(os.write_entire_file(sound_path, "fixture") == nil)
	scene_text := proc(bus: string) -> string {
		return fmt.tprint(`{"name":"Main","entities":[{"id":"actor","components":{"AudioPlayer":{
			"line":{"sound":"clip.wav","bus":"`, bus, `"},"step":{"sound":"clip.wav"},
			"greeting":{"sound":"clip.wav","bus":"dialogue"}
		}}}]}`, sep = "")
	}
	assert(os.write_entire_file(scene_path, scene_text("radio")) == nil)
	project, valid := load_project(project_path)
	if !testing.expect(t, valid, "load a project with custom buses in its startup scene") {return}
	registry := ecs.init_registry(project.audio_buses)
	defer ecs.destroy_registry(&registry)
	destroy_project(&project)
	assert(ecs.register_builtin_components(&registry))
	world, loaded := scene.load(scene_path, &registry)
	if !testing.expect(t, loaded, scene.last_load_error()) {return}
	defer ecs.destroy(&world)
	entity, _ := ecs.find_entity_by_id(&world, "actor")
	line, found := ecs.get_audio_player(&world, entity, "line")
	step, present := ecs.get_audio_player(&world, entity, "step")
	testing.expect(t, found && present && step.bus == .sfx)
	greeting, voiced := ecs.get_audio_player(&world, entity, "greeting")
	testing.expect(t, voiced && greeting.bus == .dialogue)
	radio := line.bus
	testing.expect_value(t, ecs.audio_bus_name(radio, registry.audio_buses), "radio")

	assert(os.write_entire_file(scene_path, scene_text("rain")) == nil)
	snapshot, reloaded := scene.load(scene_path, &registry)
	if !testing.expect(t, reloaded) {return}
	testing.expect(t, ecs.apply_value_snapshot(&world, &snapshot))
	ecs.destroy(&snapshot)
	updated, _ := ecs.get_audio_player(&world, entity, "line")
	testing.expect_value(t, ecs.audio_bus_name(updated.bus, registry.audio_buses), "rain")
	updated.bus = radio
	testing.expect(t, ecs.set_audio_player(&world, entity, "line", updated))
	testing.expect(t, ecs.compact_scene_storage(&world))

	manager, ready := save.init(directory, {game_id = "bus-test", game_version = 1, directory = directory})
	defer save.destroy(&manager)
	assert(ready && save.register_component(&manager, &registry, ecs.AudioPlayer))
	assert(save.begin_scene(&manager, &world, "main.scene.json"))
	if !testing.expect(t, save.capture(&manager, &world), save.last_error(&manager)) {return}
	checkpoint, copied := save.clone_checkpoint(&manager.checkpoint)
	assert(copied)
	defer save.destroy_checkpoint(&checkpoint)
	// A subsequent run can declare the same names in a different order.
	next := ecs.init_registry({"rain", "radio"})
	defer ecs.destroy_registry(&next)
	assert(ecs.register_builtin_components(&next))
	restored, ok := save.prepare_scene(&manager, &checkpoint, "main.scene.json", &next, nil)
	if !testing.expect(t, ok, save.last_error(&manager)) {return}
	defer ecs.destroy(&restored)
	owner, _ := ecs.find_entity_by_id(&restored, "actor")
	saved, exists := ecs.get_audio_player(&restored, owner, "line")
	testing.expect(t, exists && saved.bus != radio && ecs.audio_bus_name(saved.bus, next.audio_buses) == "radio")
	restored_greeting, restored_voice := ecs.get_audio_player(&restored, owner, "greeting")
	testing.expect(t, restored_voice && restored_greeting.bus == .dialogue)
}
