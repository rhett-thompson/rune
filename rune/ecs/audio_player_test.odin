package ecs

import "core:encoding/json"
import "core:testing"

@(test)
audio_player_bus_edits_are_scoped_to_the_project :: proc(t: ^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	registry := init_registry({"voice", "weather"})
	assert(register_builtin_components(&registry))
	world := init()
	defer destroy(&world)
	entity := create_entity(&world)
	data: json.Value
	source: string = `{"line":{"sound":"voice.wav","bus":"voice"}}`
	assert(json.unmarshal(transmute([]u8)source, &data, allocator = context.temp_allocator) == nil)
	assert(add_component(&world, &registry, entity, "AudioPlayer", data))
	assert(set_runtime_field(&world, &registry, entity, "AudioPlayer", "line.bus", json.String("weather")))
	version := change_version(&world)
	testing.expect(t, !set_runtime_field(&world, &registry, entity, "AudioPlayer", "line.bus", json.String("missing")))
	player, found := get_audio_player(&world, entity, "line")
	testing.expect(t, found && audio_bus_name(player.bus, registry.audio_buses) == "weather")
	for bus in ([]Audio_Bus{Audio_Bus(-1), Audio_Bus(Builtin_Audio_Bus_Count + len(registry.audio_buses))}) {
		player.bus = bus
		testing.expect(t, !set_audio_player(&world, entity, "line", player))
	}
	testing.expect_value(t, change_version(&world), version)
	destroy_registry(&registry)
	snapshot, ok := runtime_component_json(&world, entity, "AudioPlayer")
	if !testing.expect(t, ok) {return}
	testing.expect(t, snapshot.(json.Object)["line"].(json.Object)["bus"].(json.String) == "weather")
}

@(test)
audio_player_buffering_defaults_and_roundtrips :: proc(t: ^testing.T) {
	parse := proc(source: string) -> json.Value {
		value: json.Value
		assert(json.unmarshal(transmute([]u8)source, &value, allocator = context.temp_allocator) == nil)
		return value
	}
	automatic, valid := audio_player_from_json(parse(`{"sound":"clip.ogg"}`))
	testing.expect(t, valid && !automatic.buffered, "omitting buffered uses the format's default")
	_, valid = audio_player_from_json(parse(`{"sound":"clip.ogg","buffered":"true"}`))
	testing.expect(t, !valid, "buffered must be a boolean")

	registry := init_registry()
	defer destroy_registry(&registry)
	assert(register_builtin_components(&registry))
	world := init()
	defer destroy(&world)
	entity := create_entity(&world)
	assert(add_component(&world, &registry, entity, "AudioPlayer", parse(`{"effect":{"sound":"clip.ogg","buffered":true}}`)))
	data, serialized := runtime_component_json(&world, entity, "AudioPlayer")
	if !testing.expect(t, serialized, "serialize the buffered player") {return}
	copy := create_entity(&world)
	assert(add_component(&world, &registry, copy, "AudioPlayer", data))
	buffered, found := get_audio_player(&world, copy, "effect")
	testing.expect(t, found && buffered.buffered, "copying runtime JSON preserves the selected playback mode")
}
