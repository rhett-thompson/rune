package ecs

import "core:encoding/json"
import "core:mem"
import "core:strings"

// AudioListener identifies the entity used as the scene's audio reference
// point. It normally shares an entity with the active camera, but that is a
// scene convention rather than an ECS restriction.
AudioListener :: struct {
	active: bool,
}

// Built-ins have stable IDs. Additional IDs follow them in project order.
// Only names are portable between projects or across restarts.
Audio_Bus :: enum {master, music, sfx, ui, dialogue, ambience}
Builtin_Audio_Bus_Count :: len(Audio_Bus)

audio_bus_name :: proc(bus: Audio_Bus, audio_buses: []string = nil) -> string {
	if bus >= .master && int(bus) < Builtin_Audio_Bus_Count {
		names := [Audio_Bus]string{
			.master = "master", .music = "music", .sfx = "sfx", .ui = "ui",
			.dialogue = "dialogue", .ambience = "ambience",
		}
		return names[bus]
	}
	if int(bus) >= Builtin_Audio_Bus_Count {
		index := int(bus) - Builtin_Audio_Bus_Count
		if index < len(audio_buses) {return audio_buses[index]}
	}
	return ""
}

find_audio_bus :: proc(name: string, audio_buses: []string = nil) -> (Audio_Bus, bool) {
	for bus in Audio_Bus {
		if name == audio_bus_name(bus) {return bus, true}
	}
	for custom_name, index in audio_buses {
		if name == custom_name {return Audio_Bus(Builtin_Audio_Bus_Count + index), true}
	}
	return Audio_Bus(-1), false
}

valid_custom_audio_bus_name :: proc(name: string) -> bool {
	_, builtin := find_audio_bus(name)
	return !builtin && name != "" && strings.trim_space(name) == name
}

// Each owner keeps its own immutable table for the lifetime of its arena.
clone_audio_buses :: proc(audio_buses: []string, allocator: mem.Allocator) -> []string {
	if len(audio_buses) == 0 {return nil}
	names := make([]string, len(audio_buses), allocator)
	for name, i in audio_buses {names[i], _ = strings.clone(name, allocator)}
	return names
}

// AudioPlayer describes audio emitted by an entity. Compressed formats such as
// Ogg Vorbis normally stream. Set buffered to decode a whole clip for playback.
AudioPlayer :: struct {
	bus:           Audio_Bus,
	sound:         string,
	clips:         []string, // Non-empty list overrides sound.
	sequential:    bool, // Play a multi-clip list in order instead of choosing one per play.
	avoid_repeat:  bool, // Exclude the last played path when randomly selecting from other clips.
	volume:        f32,
	pitch:         f32,
	random_volume: f32,
	random_pitch:  f32,
	max_voices:    i32,
	buffered:      bool,
	looping:       bool,
	fade_out_on_stop: f32, // Seconds; zero stops immediately.
	spatial:       bool,
	min_distance:  f32,
	max_distance:  f32,
	play_on_start: bool,
}

default_audio_listener :: proc() -> AudioListener {
	return AudioListener{active = true}
}

default_audio_player :: proc() -> AudioPlayer {
	return AudioPlayer{bus = .sfx, volume = 1, pitch = 1, max_voices = 4, min_distance = 1, max_distance = 20}
}

audio_listener_from_json :: proc(data: json.Value) -> (AudioListener, bool) {
	object, ok := data.(json.Object)
	if !ok {return {}, false}

	result := default_audio_listener()
	if value, found := object["active"]; found {
		result.active, ok = value.(json.Boolean)
		if !ok {return {}, false}
	}
	return result, true
}

audio_player_from_json :: proc(data: json.Value, audio_buses: []string = nil) -> (AudioPlayer, bool) {
	object, ok := data.(json.Object)
	if !ok {return {}, false}

	result := default_audio_player()
	if value, found := object["bus"]; found {
		name, valid := value.(json.String)
		if !valid {return {}, false}
		result.bus, valid = find_audio_bus(name, audio_buses)
		if !valid {return {}, false}
	}
	if value, found := object["sound"]; found {
		result.sound, ok = value.(json.String)
		if !ok {return {}, false}
	}
	if value, found := object["clips"]; found {
		items, valid := value.(json.Array)
		if !valid {return {}, false}
		result.clips = make([]string, len(items), context.temp_allocator)
		for item, i in items {
			clip, valid := item.(json.String)
			if !valid || clip == "" {return {}, false}
			result.clips[i] = clip
		}
	}
	if value, found := object["sequential"]; found {
		result.sequential, ok = value.(json.Boolean)
		if !ok {return {}, false}
	}
	if value, found := object["avoid_repeat"]; found {
		result.avoid_repeat, ok = value.(json.Boolean)
		if !ok {return {}, false}
	}
	if value, found := object["volume"]; found {
		result.volume, ok = read_number(value)
		if !ok || result.volume < 0 {return {}, false}
	}
	if value, found := object["pitch"]; found {
		result.pitch, ok = read_number(value)
		if !ok || result.pitch <= 0 {return {}, false}
	}
	if value, found := object["random_volume"]; found {
		result.random_volume, ok = read_number(value)
		if !ok || result.random_volume < 0 {return {}, false}
	}
	if value, found := object["random_pitch"]; found {
		result.random_pitch, ok = read_number(value)
		if !ok || result.random_pitch < 0 {return {}, false}
	}
	if value, found := object["max_voices"]; found {
		number, number_ok := read_number(value)
		if !number_ok || number < 1 || number != f32(i32(number)) {return {}, false}
		result.max_voices = i32(number)
	}
	if value, found := object["buffered"]; found {
		result.buffered, ok = value.(json.Boolean)
		if !ok {return {}, false}
	}
	if value, found := object["looping"];
	   found {result.looping, ok = value.(json.Boolean); if !ok {return {}, false}}
	if value, found := object["fade_out_on_stop"]; found {
		result.fade_out_on_stop, ok = read_number(value)
		if !ok || !finite_nonnegative(result.fade_out_on_stop) {return {}, false}
	}
	if value, found := object["spatial"];
	   found {result.spatial, ok = value.(json.Boolean); if !ok {return {}, false}}
	if value, found := object["min_distance"]; found {
		result.min_distance, ok = read_number(value)
		if !ok || result.min_distance < 0 {return {}, false}
	}
	if value, found := object["max_distance"]; found {
		result.max_distance, ok = read_number(value)
		if !ok || result.max_distance < result.min_distance {return {}, false}
	}
	if value, found := object["play_on_start"];
	   found {result.play_on_start, ok = value.(json.Boolean); if !ok {return {}, false}}
	return result, audio_player_valid(result, audio_buses)
}

// JSON parsing borrows clip strings and temporary slice storage. World entry
// points copy both, just as typed setters must copy caller-owned clip lists.
retain_audio_player :: proc(world: ^World, value: AudioPlayer) -> AudioPlayer {
	owned := value
	owned.sound = retain_scene_string(world, value.sound)
	owned.clips = make([]string, len(value.clips), scene_data_allocator(world))
	for clip, i in value.clips {owned.clips[i] = retain_scene_string(world, clip)}
	return owned
}
