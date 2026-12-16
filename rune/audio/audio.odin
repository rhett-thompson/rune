package audio

import "core:math"
import "core:math/linalg"
import "core:mem"
import "core:strings"
import "core:time"
import "rune:ecs"
import "rune:profile"
import rl "vendor:raylib"

Audio_Voice :: struct {
	path: string,
	suspended: bool,
	sound:         rl.Sound,
	volume_offset: f32,
	pitch_offset:  f32,
	sequence:      u64,
}

Buffered_Source :: struct {
	sound: rl.Sound,
	references: int,
}

Audio_Update_Stats :: struct {
	update_cpu_ms: f64,
	idle_preloaded_spatial_skipped, idle_preloaded_spatial_updated: int,
}

Audio_Instance :: struct {
	suspended: bool,
	stream_paused: bool,
	resume_stream: bool,
	resume_sound: bool,
	configured_sound: string,
	configured_clips: []string,
	configured_buffered: bool,
	configured_sequential: bool,
	sources: map[string]rl.Sound, // Each clip has an independent playback alias.
	sound:                rl.Sound,
	voices:               [dynamic]Audio_Voice,
	music:                rl.Music,
	streaming:            bool,
	path:                 string,
	last_played_path:     string, // Preloading or loading a clip does not count as playback.
	clip_index:           int,
	sequence_has_next:    bool,
	started:              bool,
	stop_requested:       bool,
	stop_fading:          bool,
	fade_out_on_stop:     f32,
	stop_fade_duration, stop_fade_elapsed: f32,
	settings_initialized: bool,
	volume, pitch, pan:   f32,
	playback_gain:        f32,
	volume_offset:        f32,
	pitch_offset:         f32,
	next_sequence:        u64,
}

// Audio_System owns one raylib playback instance per named AudioPlayer
// component instance. By default, playback mode is selected by file format.
Audio_System :: struct {
	mixer:            Mixer,
	reverb:           ^Reverb_State,
	root:             string,
	instances:        map[ecs.Component_Instance]Audio_Instance,
	buffered_sources: map[string]Buffered_Source,
	retained_strings: map[string]string,
	arena:            ^mem.Dynamic_Arena,
	available:        bool,
	owns_device:      bool,
	update_stats:     Audio_Update_Stats, // Last update in development builds.
	force_preloaded_spatial_updates: bool, // Development benchmark control.
}

// Use the same validated project.audio_buses list as the component registry.
// The system copies these names at startup and keeps the routing table fixed.
init :: proc(project_root: string, audio_buses: []string = nil) -> Audio_System {
	arena, _ := mem.new(mem.Dynamic_Arena)
	assert(arena != nil)
	mem.dynamic_arena_init(arena)
	// raylib's device is process-wide; reuse a device opened by another owner.
	opened_device := !rl.IsAudioDeviceReady()
	if opened_device {rl.InitAudioDevice()}
	available := rl.IsAudioDeviceReady()
	system := Audio_System {
		mixer            = project_mixer(audio_buses, mem.dynamic_arena_allocator(arena)),
		instances        = make(map[ecs.Component_Instance]Audio_Instance),
		buffered_sources = make(map[string]Buffered_Source),
		retained_strings = make(map[string]string),
		arena            = arena,
		available        = available,
		owns_device      = opened_device && available,
	}
	system.root = retain_string(&system, project_root)
	return system
}

shutdown :: proc(system: ^Audio_System) {
	if system == nil {return}
	for _, instance in system.instances {
		unload_instance(system, instance)
	}
	shutdown_reverb(system)
	delete(system.instances)
	delete(system.buffered_sources)
	delete(system.retained_strings)
	if system.owns_device && rl.IsAudioDeviceReady() {rl.CloseAudioDevice()}
	if system.arena != nil {
		mem.dynamic_arena_destroy(system.arena)
		mem.free(system.arena)
	}
	system^ = {}
}

retain_string :: proc(system: ^Audio_System, value: string) -> string {
	if len(value) == 0 {return ""}
	if owned, found := system.retained_strings[value]; found {return owned}
	owned, _ := strings.clone(value, mem.dynamic_arena_allocator(system.arena))
	system.retained_strings[owned] = owned
	return owned
}

// update synchronizes configured players, starts play_on_start sounds, and
// advances clip sequences and restarts looping sounds when their current play ends.
update :: proc(system: ^Audio_System, world: ^ecs.World, dt: f32 = 0) {
	update_started: time.Tick
	when !profile.Player_Build {
		update_started = time.tick_now()
		system.update_stats = {}
	}
	defer {
		when !profile.Player_Build {
			system.update_stats.update_cpu_ms = time.duration_milliseconds(time.tick_since(update_started))
		}
	}
	update_mixer(&system.mixer,dt)
	if !system.available {return}
	update_reverb_gains(system)
	remove_missing_instances(system, world)
	if len(world.audio_players) == 0 {return}
	listener_entity, _, listener_found := ecs.active_audio_listener(world)
	// The typed instance table already contains every entity/name pair. Walking
	// it once avoids scanning all instances again for each audio entity.
	for key, player in world.audio_players {
		current := &system.instances[key]
		if current == nil && !player.play_on_start {continue}
		suspended := !ecs.is_enabled(world, key.entity) || (current != nil && current.stream_paused)
		if current != nil && current.suspended != suspended {
			suspend_instance(system, key, suspended)
			current = &system.instances[key]
		}
		if suspended {continue}

		// A reserved voice pool with no playback history needs no per-frame
		// instance setup. Clip edits still rebind and first play applies live settings.
		sequential := plays_clip_sequence(player)
		if current != nil && player.spatial && !player.play_on_start && !player.looping && !sequential &&
		   !current.streaming && !current.started && !current.stop_requested && !current.stop_fading &&
		   current.next_sequence == 0 && len(current.voices) > 0 && same_clip_configuration(current^, player) {
			current.fade_out_on_stop = player.fade_out_on_stop
			when !profile.Player_Build {
				if !system.force_preloaded_spatial_updates {
					system.update_stats.idle_preloaded_spatial_skipped += 1
					continue
				}
				system.update_stats.idle_preloaded_spatial_updated += 1
			} else {continue}
		}
		choose := current == nil || (player.play_on_start && !current.started && !current.stop_requested)
		if !ensure_instance(system, key, player, choose) {continue}
		instance := system.instances[key]
		instance.fade_out_on_stop = player.fade_out_on_stop
		if instance.stop_fading && dt > 0 && !math.is_nan(dt) && !math.is_inf(dt) {
			instance.stop_fade_elapsed = min(instance.stop_fade_duration, instance.stop_fade_elapsed+dt)
			if instance.stop_fade_elapsed >= instance.stop_fade_duration {stop_instance(&instance)}
		}
		system.instances[key] = instance
		starting := player.play_on_start && !instance.started && !instance.stop_requested
		if sequential && instance.started && !instance.stop_requested &&
		   has_next_clip(instance, player) && !source_is_playing(instance) {
			if !advance_clip_sequence(system, key, player, instance.clip_index) {
				stop_instance(&instance)
				system.instances[key] = instance
				continue
			}
			instance = system.instances[key]
			starting = true
		}
		restarting :=
			!sequential &&
			!instance.streaming &&
			player.looping &&
			instance.started &&
			!rl.IsSoundPlaying(instance.sound)
		if starting && !sequential && !instance.streaming && !player.looping {
			play_one_shot(system, world, key, player, listener_entity, listener_found)
			instance = system.instances[key]
			instance.started = true
			system.instances[key] = instance
			continue
		}
		if starting || restarting {randomize_settings(system, key, player)}
		apply_settings(system, world, key, player, listener_entity, listener_found, starting || restarting)
		instance = system.instances[key]
		configure_looping(&instance, player)
		if starting {
			play_instance(&instance)
			instance.started = true
		} else if restarting {
			rl.PlaySound(instance.sound)
		}
		if instance.streaming && instance.started {
			rl.UpdateMusicStream(instance.music)
		}
		if starting || sequential || (instance.streaming && instance.started) {
			system.instances[key] = instance
		}
	}
}

play :: proc(
	system: ^Audio_System,
	world: ^ecs.World,
	entity: ecs.Entity,
	instance_name: string,
	gain: f32 = 1,
) -> bool {
	if !system.available || !valid_gain(gain) || !ecs.is_enabled(world, entity) {return false}
	update_reverb_gains(system)
	key := ecs.Component_Instance {
		entity = entity,
		name   = instance_name,
	}
	if !system.instances[key].stream_paused {suspend_instance(system, key, false)}
	player, found := ecs.get_audio_player(world, entity, instance_name)
	if !found || !ensure_instance(system, key, player, true) {return false}
	listener_entity, _, listener_found := ecs.active_audio_listener(world)
	instance := system.instances[key]
	sequential := plays_clip_sequence(player)
	if instance.stream_paused || sequential {
		stop_instance(&instance)
		instance.suspended = false
	}
	instance.fade_out_on_stop = player.fade_out_on_stop
	instance.playback_gain = gain
	instance.stop_requested, instance.stop_fading = false, false
	instance.stop_fade_duration, instance.stop_fade_elapsed = 0, 0
	instance.settings_initialized = false
	system.instances[key] = instance
	if !sequential && !instance.streaming && !player.looping {
		play_one_shot(system, world, key, player, listener_entity, listener_found)
		apply_settings(system, world, key, player, listener_entity, listener_found)
		return true
	}
	randomize_settings(system, key, player)
	apply_settings(system, world, key, player, listener_entity, listener_found, true)
	instance = system.instances[key]
	configure_looping(&instance, player)
	play_instance(&instance)
	instance.started = true
	system.instances[key] = instance
	return true
}

// Apply a runtime multiplier to all playback on an existing named player.
// The next audio update applies it without restarting or changing the component.
set_gain :: proc(system: ^Audio_System, entity: ecs.Entity, instance_name: string, gain: f32) -> bool {
	if system == nil || !system.available || !valid_gain(gain) {return false}
	key := ecs.Component_Instance{entity=entity, name=instance_name}
	instance, found := system.instances[key]
	if !found {return false}
	instance.playback_gain = gain
	system.instances[key] = instance
	return true
}

// Retain a playing stream's decoder and cursor until an explicit resume,
// play, or stop. An activation-suspended stream can also be explicitly paused.
pause_stream :: proc(system: ^Audio_System, entity: ecs.Entity, instance_name: string) -> bool {
	if system == nil || !system.available {return false}
	key := ecs.Component_Instance{entity=entity, name=instance_name}
	instance, found := system.instances[key]
	if !found || !instance.streaming || !instance.started || instance.stop_requested {return false}
	if !instance.resume_stream && !rl.IsMusicStreamPlaying(instance.music) && !sequence_pending(instance) {return false}
	instance.stream_paused = true
	system.instances[key] = instance
	suspend_instance(system, key, true)
	return true
}

// Restore an explicitly paused stream at its retained cursor. Apply current
// settings and the requested gain before rejoining the native mixer.
resume_stream :: proc(system: ^Audio_System, world: ^ecs.World, entity: ecs.Entity, instance_name: string, gain: f32 = 1) -> bool {
	if system == nil || world == nil || !system.available || !valid_gain(gain) || !ecs.is_enabled(world,entity) {return false}
	key := ecs.Component_Instance{entity=entity, name=instance_name}
	instance, found := system.instances[key]
	if !found || !instance.stream_paused || (!instance.resume_stream && !sequence_pending(instance)) {return false}
	player, configured := ecs.get_audio_player(world,entity,instance_name)
	if !configured || !same_clip_configuration(instance,player) {return false}
	instance.stream_paused = false
	instance.playback_gain = gain
	system.instances[key] = instance
	update_reverb_gains(system)
	listener_entity, _, listener_found := ecs.active_audio_listener(world)
	apply_settings(system, world, key, player, listener_entity, listener_found, true)
	suspend_instance(system, key, false)
	return true
}

// Negative one uses the configured duration; zero forces an immediate stop.
// Repeated requests leave an in-progress fade's remaining time unchanged.
stop :: proc(system: ^Audio_System, entity: ecs.Entity, instance_name: string, fade_seconds: f32 = -1) -> bool {
	if !system.available || math.is_nan(fade_seconds) || math.is_inf(fade_seconds) || (fade_seconds < 0 && fade_seconds != -1) {return false}
	key := ecs.Component_Instance {
		entity = entity,
		name   = instance_name,
	}
	instance, found := system.instances[key]
	if !found {return false}
	duration := instance.fade_out_on_stop if fade_seconds == -1 else fade_seconds
	if duration > 0 && !instance.suspended && is_playing(system,entity,instance_name) {
		if instance.stop_fading {return true}
		instance.stop_requested, instance.stop_fading = true, true
		instance.stop_fade_duration, instance.stop_fade_elapsed = duration, 0
	} else {
		stop_instance(&instance)
	}
	system.instances[key] = instance
	return true
}

stop_instance :: proc(instance: ^Audio_Instance) {
	if instance.streaming {rl.StopMusicStream(instance.music)}
	else {
		rl.StopSound(instance.sound)
		for &voice in instance.voices {rl.StopSound(voice.sound); voice.suspended = false}
	}
	instance.resume_stream, instance.resume_sound = false, false
	instance.stream_paused = false
	instance.started, instance.stop_fading = false, false
	instance.stop_requested = true
	instance.stop_fade_duration, instance.stop_fade_elapsed = 0, 0
	instance.settings_initialized = false
}

stop_fade_gain :: proc(instance: Audio_Instance) -> f32 {
	if !instance.stop_requested {return 1}
	if !instance.stop_fading {return 0}
	return clamp(1-instance.stop_fade_elapsed/instance.stop_fade_duration,0,1)
}

is_stopping :: proc(system: ^Audio_System, entity: ecs.Entity, instance_name: string) -> bool {
	instance, found := system.instances[ecs.Component_Instance{entity=entity,name=instance_name}]
	return system.available && found && instance.stop_fading
}

is_playing :: proc(system: ^Audio_System, entity: ecs.Entity, instance_name: string) -> bool {
	instance, found :=
		system.instances[ecs.Component_Instance{entity = entity, name = instance_name}]
	if !system.available || !found || instance.stream_paused {return false}
	// Callers can poll before update services the next clip.
	if !instance.suspended && sequence_pending(instance) {return true}
	if source_is_playing(instance) {return true}
	if instance.streaming {return false}
	for voice in instance.voices {
		if rl.IsSoundPlaying(voice.sound) {return true}
	}
	return false
}

// Return the active stream's clip-local cursor and duration in seconds.
// A paused stream retains its cursor. Buffered, preloaded and ended clips have no cursor.
stream_time :: proc(system: ^Audio_System, entity: ecs.Entity, instance_name: string) -> (elapsed, duration: f32, ok: bool) {
	if system == nil || !system.available {return 0, 0, false}
	instance, found := system.instances[ecs.Component_Instance{entity=entity, name=instance_name}]
	if !found || !instance.streaming || !instance.started || !rl.IsMusicValid(instance.music) {return 0, 0, false}
	if !instance.resume_stream && !rl.IsMusicStreamPlaying(instance.music) {return 0, 0, false}
	duration = rl.GetMusicTimeLength(instance.music)
	elapsed = rl.GetMusicTimePlayed(instance.music)
	if duration <= 0 || math.is_nan(duration) || math.is_inf(duration) || math.is_nan(elapsed) || math.is_inf(elapsed) {
		return 0, 0, false
	}
	return clamp(elapsed, 0, duration), duration, true
}

source_is_playing :: proc(instance: Audio_Instance) -> bool {
	if instance.streaming {return rl.IsMusicStreamPlaying(instance.music)}
	return rl.IsSoundPlaying(instance.sound)
}

plays_clip_sequence :: proc(player: ecs.AudioPlayer) -> bool {
	return player.sequential && len(player.clips) > 1
}

has_next_clip :: proc(instance: Audio_Instance, player: ecs.AudioPlayer) -> bool {
	return player.looping || instance.clip_index + 1 < len(player.clips)
}

sequence_pending :: proc(instance: Audio_Instance) -> bool {
	return instance.started && !instance.stop_requested && instance.sequence_has_next
}

configure_looping :: proc(instance: ^Audio_Instance, player: ecs.AudioPlayer) {
	sequential := plays_clip_sequence(player)
	instance.sequence_has_next = sequential && has_next_clip(instance^, player)
	if instance.streaming {instance.music.looping = player.looping && !sequential}
}

advance_clip_sequence :: proc(system: ^Audio_System, key: ecs.Component_Instance, player: ecs.AudioPlayer, index: int) -> bool {
	// Skip unavailable clips, with at most one pass through the list.
	count := len(player.clips)
	for offset in 1..=count {
		next := index + offset
		if !player.looping && next >= count {break}
		if ensure_instance(system, key, player, true, next % count) {return true}
	}
	return false
}

select_clip :: proc(player: ecs.AudioPlayer, clip_index: int, last_played_path: string) -> string {
	if len(player.clips) == 0 {return player.sound}
	if plays_clip_sequence(player) {return player.clips[clip_index]}
	if player.avoid_repeat && last_played_path != "" {
		eligible_count := 0
		for clip in player.clips {
			if clip != last_played_path {eligible_count += 1}
		}
		if eligible_count > 0 {
			choice := rl.GetRandomValue(0, i32(eligible_count-1))
			for clip in player.clips {
				if clip == last_played_path {continue}
				if choice == 0 {return clip}
				choice -= 1
			}
		}
	}
	return player.clips[rl.GetRandomValue(0, i32(len(player.clips)-1))]
}

same_clip_configuration :: proc(instance: Audio_Instance, player: ecs.AudioPlayer) -> bool {
	if instance.configured_sound != player.sound || len(instance.configured_clips) != len(player.clips) ||
	   instance.configured_buffered != player.buffered || instance.configured_sequential != player.sequential {return false}
	for clip, i in player.clips {if instance.configured_clips[i] != clip {return false}}
	return true
}

ensure_instance :: proc(system: ^Audio_System, key: ecs.Component_Instance, player: ecs.AudioPlayer, choose: bool, clip_index: int = 0) -> bool {
	instance, found := system.instances[key]
	compatible := found && same_clip_configuration(instance, player)
	if compatible && !choose {return true}
	path := select_clip(player, clip_index, instance.last_played_path)
	if compatible && instance.path == path {
		if instance.clip_index != clip_index {
			instance.clip_index = clip_index
			system.instances[key] = instance
		}
		return true
	}
	streaming := !player.buffered && is_streaming_path(path)
	if compatible && !streaming {
		if sound, cached := instance.sources[path]; cached {
			if instance.streaming {
				unroute_reverb_source(system, instance.music.stream)
				rl.UnloadMusicStream(instance.music)
				instance.music={}; instance.streaming=false
			} else {rl.StopSound(instance.sound)} // Aliases remain independent.
			instance.sound, instance.path = sound, retain_string(system, path)
			instance.clip_index = clip_index
			instance.settings_initialized = false
			system.instances[key] = instance
			return true
		}
	}
	sound: rl.Sound
	music: rl.Music
	loaded: bool
	if streaming {_, music, loaded = load_source(system, path, true)}
	else {sound, loaded = acquire_buffered_sound(system, path)}
	if !loaded {
		if found && !compatible {
			unload_instance(system, instance)
			delete_key(&system.instances, key)
		}
		return false
	}
	// Streams remain a single playback channel. Buffered clips share a source
	// cache and a bounded alias pool, so selecting a new clip never cuts a tail.
	if found && (!compatible || instance.streaming || streaming) {
		unload_instance(system, instance)
		instance, found = {playback_gain=instance.playback_gain,last_played_path=instance.last_played_path}, false
	} else if !found {
		instance.playback_gain = 1
	}
	if !found {
		instance.configured_sound = retain_string(system, player.sound)
		instance.configured_buffered = player.buffered
		instance.configured_sequential = player.sequential
		instance.configured_clips = make([]string, len(player.clips))
		for clip, i in player.clips {instance.configured_clips[i] = retain_string(system, clip)}
		if !streaming {
			instance.sources = make(map[string]rl.Sound)
			instance.voices = make([dynamic]Audio_Voice)
		}
	} else {rl.StopSound(instance.sound)}
	instance.path = retain_string(system, path)
	instance.clip_index = clip_index
	instance.streaming = streaming
	instance.settings_initialized = false
	if streaming {instance.music = music} else {
		instance.sound = sound
		instance.sources[instance.path] = sound
	}
	owned_key := key
	owned_key.name = retain_string(system, key.name)
	system.instances[owned_key] = instance
	return true
}

remove_missing_instances :: proc(system: ^Audio_System, world: ^ecs.World) {
	for key, instance in system.instances {
		if _, found := ecs.get_audio_player(world, key.entity, key.name); found {continue}
		unload_instance(system, instance)
		delete_key(&system.instances, key)
	}
}

apply_settings :: proc(
	system: ^Audio_System,
	world: ^ecs.World,
	key: ecs.Component_Instance,
	player: ecs.AudioPlayer,
	listener_entity: ecs.Entity,
	listener_found: bool,
	starting: bool = false,
) {
	instance := system.instances[key]
	spatial_gain, pan := spatial_factors(world,key.entity,player,listener_entity,listener_found)
	source_gain := spatial_gain*instance.playback_gain*stop_fade_gain(instance)
	gain := source_gain*bus_gain(&system.mixer,player.bus)
	player_volume := max(0, player.volume + instance.volume_offset)
	volume := player_volume*gain
	pitch := max(0.01, player.pitch + instance.pitch_offset)
	if !instance.streaming {
		// Every alias has independent variation. Update active voices as well as
		// the source sound so bus fades cannot leave older one-shots audible.
		for voice in instance.voices {
			voice_volume := max(0, player.volume + voice.volume_offset)
			route_reverb_source(system, voice.sound.stream, player.bus, voice_volume*source_gain, false)
			rl.SetSoundVolume(voice.sound, voice_volume*gain)
			rl.SetSoundPitch(voice.sound,max(0.01,player.pitch+voice.pitch_offset))
			rl.SetSoundPan(voice.sound,pan)
		}
	}
	if instance.streaming {
		route_reverb_source(system, instance.music.stream, player.bus, player_volume*source_gain, starting)
	} else {
		// An old looping source or one-shot alias can still be playing after a
		// looping setting edit. Reconcile its send while preserving dry playback.
		route_reverb_source(system, instance.sound.stream, player.bus, player_volume*source_gain,
			starting && (player.looping || plays_clip_sequence(player)))
	}
	if instance.settings_initialized &&
	   instance.volume == volume &&
	   instance.pitch == pitch &&
	   instance.pan == pan {return}
	if instance.streaming {
		rl.SetMusicVolume(instance.music, volume)
		rl.SetMusicPitch(instance.music, pitch)
		rl.SetMusicPan(instance.music, pan)
	} else if player.looping || plays_clip_sequence(player) {
		rl.SetSoundVolume(instance.sound, volume)
		rl.SetSoundPitch(instance.sound, pitch)
		rl.SetSoundPan(instance.sound, pan)
	}
	instance.settings_initialized = true
	instance.volume = volume
	instance.pitch = pitch
	instance.pan = pan
	system.instances[key] = instance
}

randomize_settings :: proc(
	system: ^Audio_System,
	key: ecs.Component_Instance,
	player: ecs.AudioPlayer,
) {
	instance := system.instances[key]
	instance.volume_offset = random_variation(player.random_volume)
	instance.pitch_offset = random_variation(player.random_pitch)
	instance.settings_initialized = false
	system.instances[key] = instance
}

random_variation :: proc(amount: f32) -> f32 {
	if amount <= 0 {return 0}
	unit := f32(rl.GetRandomValue(-100000, 100000)) / 100000
	return unit * amount
}

play_one_shot :: proc(
	system: ^Audio_System,
	world: ^ecs.World,
	key: ecs.Component_Instance,
	player: ecs.AudioPlayer,
	listener_entity: ecs.Entity,
	listener_found: bool,
) {
	instance := system.instances[key]
	ensure_voice_count(system, &instance, player.max_voices)
	if len(instance.voices) == 0 {return}
	voice_index := 0
	oldest_sequence := ~u64(0)
	for &voice, index in instance.voices {
		if !rl.IsSoundPlaying(voice.sound) {
			voice_index = index
			oldest_sequence = 0
			break
		}
		if voice.sequence < oldest_sequence {
			oldest_sequence = voice.sequence
			voice_index = index
		}
	}
	voice := &instance.voices[voice_index]
	if voice.path != instance.path {
		alias := buffered_voice(system, instance.path)
		if !rl.IsSoundValid(alias) {
			system.instances[key] = instance
			return
		}
		unroute_reverb_source(system, voice.sound.stream)
		rl.UnloadSoundAlias(voice.sound)
		voice.sound = alias
		voice.path = instance.path
	} else if rl.IsSoundPlaying(voice.sound) {rl.StopSound(voice.sound)}
	voice.suspended = false
	voice.volume_offset = random_variation(player.random_volume)
	voice.pitch_offset = random_variation(player.random_pitch)
	instance.next_sequence += 1
	voice.sequence = instance.next_sequence
	spatial_gain, pan := spatial_factors(
		world,
		key.entity,
		player,
		listener_entity,
		listener_found,
	)
	source_volume := max(0, player.volume + voice.volume_offset) * spatial_gain * instance.playback_gain
	volume := source_volume * bus_gain(&system.mixer,player.bus)
	route_reverb_source(system, voice.sound.stream, player.bus, source_volume, true)
	rl.SetSoundVolume(voice.sound, volume)
	rl.SetSoundPitch(voice.sound, max(0.01, player.pitch + voice.pitch_offset))
	rl.SetSoundPan(voice.sound, pan)
	rl.PlaySound(voice.sound)
	instance.last_played_path = voice.path
	instance.started = true
	system.instances[key] = instance
}

ensure_voice_count :: proc(system: ^Audio_System, instance: ^Audio_Instance, requested: i32) {
	target := max(requested, 1)
	for len(instance.voices) > int(target) {
		sound := instance.voices[len(instance.voices)-1].sound
		unroute_reverb_source(system, sound.stream)
		rl.UnloadSoundAlias(sound)
		pop(&instance.voices)
	}
	for len(instance.voices) < int(target) {
		alias := buffered_voice(system, instance.path)
		if !rl.IsSoundValid(alias) {break}
		append(&instance.voices, Audio_Voice{sound = alias, path = instance.path})
	}
}

spatial_factors :: proc(
	world: ^ecs.World,
	entity: ecs.Entity,
	player: ecs.AudioPlayer,
	listener_entity: ecs.Entity,
	listener_found: bool,
) -> (
	f32,
	f32,
) {
	gain: f32 = 1
	// raylib 6 uses signed stereo pan: -1 left, 0 center, +1 right.
	pan: f32 = 0
	if player.spatial && listener_found {
		if ecs.has_component_data(world, listener_entity, "Transform") &&
		   ecs.has_component_data(world, entity, "Transform") {
			listener_transform := ecs.world_transform_3d(world, listener_entity)
			player_transform := ecs.world_transform_3d(world, entity)
			offset := player_transform.position - listener_transform.position
			distance := linalg.length(offset)
			gain = attenuation(distance, player.min_distance, player.max_distance)
			if distance > 0 {
				right := listener_right(world, listener_entity, listener_transform)
				pan = clamp(linalg.dot(offset / distance, right), -1, 1)
			}
		}
	}
	return gain, pan
}

// Camera3D target/up are explicit world-space vectors, independent of its
// Transform rotation. Standalone listeners use their composed local +X axis.
listener_right :: proc(world: ^ecs.World, entity: ecs.Entity, transform: ecs.Transform) -> [3]f32 {
	if camera, found := ecs.get_camera_3d(world, entity); found {
		right := linalg.cross(camera.target - transform.position, camera.up)
		length := linalg.length(right)
		if length > 0.000001 && !math.is_nan(length) && !math.is_inf(length) {return right / length}
	}
	rotation := transform.rotation * f32(math.PI / 180)
	orientation := linalg.quaternion_from_pitch_yaw_roll(rotation[0], rotation[1], rotation[2])
	return linalg.quaternion_mul_vector3(orientation, [3]f32{1, 0, 0})
}

attenuation :: proc(distance, min_distance, max_distance: f32) -> f32 {
	if distance <= min_distance {return 1}
	if max_distance <= min_distance || distance >= max_distance {return 0}
	return 1 - (distance - min_distance) / (max_distance - min_distance)
}

is_streaming_path :: proc(path: string) -> bool {
	lower := strings.to_lower(path, context.temp_allocator)
	return(
		strings.has_suffix(lower, ".mp3") ||
		strings.has_suffix(lower, ".ogg") ||
		strings.has_suffix(lower, ".flac") ||
		strings.has_suffix(lower, ".xm") ||
		strings.has_suffix(lower, ".mod") ||
		strings.has_suffix(lower, ".qoa") \
	)
}

play_instance :: proc(instance: ^Audio_Instance) {
	if instance.streaming {rl.PlayMusicStream(instance.music)} else {rl.PlaySound(instance.sound)}
	instance.last_played_path = instance.path
}

unload_instance :: proc(system: ^Audio_System, instance: Audio_Instance) {
	if rl.IsMusicValid(instance.music) {
		unroute_reverb_source(system, instance.music.stream)
		rl.UnloadMusicStream(instance.music)
	}
	for voice in instance.voices {
		if rl.IsSoundValid(voice.sound) {
			unroute_reverb_source(system, voice.sound.stream)
			rl.UnloadSoundAlias(voice.sound)
		}
	}
	delete(instance.voices)
	for path, sound in instance.sources {release_buffered_sound(system, path, sound)}
	delete(instance.sources)
	delete(instance.configured_clips)
}

// Activation is serviced by audio.update even while simulation is paused.
suspend_instance :: proc(system: ^Audio_System, key: ecs.Component_Instance, suspended: bool) {
	instance, found := system.instances[key]
	if !found || instance.suspended == suspended {return}
	if instance.streaming {
		if suspended {
			instance.resume_stream = rl.IsMusicStreamPlaying(instance.music)
			if instance.resume_stream {rl.PauseMusicStream(instance.music)}
		} else if instance.resume_stream {
			rl.ResumeMusicStream(instance.music)
			instance.resume_stream = false
		}
	} else {
		if suspended {
			instance.resume_sound = rl.IsSoundPlaying(instance.sound)
			if instance.resume_sound {rl.PauseSound(instance.sound)}
		} else if instance.resume_sound {
			rl.ResumeSound(instance.sound)
			instance.resume_sound = false
		}
		for &voice in instance.voices {
			if suspended {
				voice.suspended = rl.IsSoundPlaying(voice.sound)
				if voice.suspended {rl.PauseSound(voice.sound)}
			} else if voice.suspended {
				rl.ResumeSound(voice.sound)
				voice.suspended = false
			}
		}
	}
	instance.suspended = suspended
	system.instances[key] = instance
}
