package ecs

import "core:encoding/json"

// AudioListener identifies the entity used as the scene's audio reference
// point. It normally shares an entity with the active camera, but that is a
// scene convention rather than an ECS restriction.
AudioListener :: struct {
	active: bool,
}

Audio_Bus :: enum {master, music, sfx, ui}

audio_bus_name :: proc(bus: Audio_Bus) -> string {
	switch bus {
	case .master: return "master"
	case .music: return "music"
	case .sfx: return "sfx"
	case .ui: return "ui"
	}
	return ""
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

audio_player_from_json :: proc(data: json.Value) -> (AudioPlayer, bool) {
	object, ok := data.(json.Object)
	if !ok {return {}, false}

	result := default_audio_player()
	if value, found := object["bus"]; found {
		name, valid := value.(json.String)
		if !valid {return {}, false}
		switch name {
		case "master": result.bus = .master
		case "music": result.bus = .music
		case "sfx": result.bus = .sfx
		case "ui": result.bus = .ui
		case: return {}, false
		}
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
	return result, component_value_valid(result)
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
