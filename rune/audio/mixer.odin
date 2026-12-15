package audio

import "core:math"
import "core:mem"
import "rune:ecs"

Bus :: ecs.Audio_Bus
Bus_State :: struct {
	volume: f32,
	muted: bool,
	start, target, elapsed, duration: f32,
}

// Built-in controls stay inline. The audio system owns the optional project
// names and states for its lifetime, in the same order as project.json.
Mixer :: struct {
	buses: [Bus]Bus_State,
	custom: ^Custom_Buses,
}

@(private)
Custom_Buses :: struct {
	names: []string,
	states: []Bus_State,
}

default_mixer :: proc() -> Mixer {
	result: Mixer
	for &bus in result.buses {bus.volume = 1}
	return result
}

@(private)
project_mixer :: proc(names: []string, allocator: mem.Allocator) -> Mixer {
	result := default_mixer()
	if len(names) == 0 {return result}
	custom, err := mem.new(Custom_Buses, allocator)
	assert(err == .None)
	custom.names = ecs.clone_audio_buses(names, allocator)
	custom.states = make([]Bus_State, len(names), allocator)
	for &bus in custom.states {bus.volume = 1}
	result.custom = custom
	return result
}

@(private)
custom_bus_names :: proc(mixer: ^Mixer) -> []string {
	if mixer.custom == nil {return nil}
	return mixer.custom.names
}

// Handles are local to this project's bus order. Persist names instead.
find_bus :: proc(mixer: ^Mixer, name: string) -> (Bus, bool) {
	if mixer == nil {return Bus(-1), false}
	return ecs.find_audio_bus(name, custom_bus_names(mixer))
}

// Returns a borrowed name, or an empty string for an invalid handle.
bus_name :: proc(mixer: ^Mixer, bus: Bus) -> string {
	if mixer == nil {return ""}
	return ecs.audio_bus_name(bus, custom_bus_names(mixer))
}

@(private)
bus_state_ptr :: proc(mixer: ^Mixer, bus: Bus) -> ^Bus_State {
	if mixer == nil || bus < .master {return nil}
	if int(bus) < ecs.Builtin_Audio_Bus_Count {return &mixer.buses[bus]}
	index := int(bus) - ecs.Builtin_Audio_Bus_Count
	if mixer.custom == nil || index >= len(mixer.custom.states) {return nil}
	return &mixer.custom.states[index]
}

// Read a snapshot of a built-in or custom bus before master gain.
bus_state :: proc(mixer: ^Mixer, bus: Bus) -> (Bus_State, bool) {
	state := bus_state_ptr(mixer, bus)
	if state == nil {return {}, false}
	return state^, true
}

set_bus_volume :: proc(mixer: ^Mixer, bus: Bus, volume: f32) -> bool {
	state := bus_state_ptr(mixer, bus)
	if state == nil || !valid_gain(volume) {return false}
	state.volume = volume
	state.duration = 0
	return true
}

mute_bus :: proc(mixer: ^Mixer, bus: Bus, muted: bool) -> bool {
	state := bus_state_ptr(mixer, bus)
	if state == nil {return false}
	state.muted = muted
	return true
}

// A new fade starts at the current volume. Muting does not discard a fade.
fade_bus :: proc(mixer: ^Mixer, bus: Bus, volume, seconds: f32) -> bool {
	state := bus_state_ptr(mixer, bus)
	if state == nil || !valid_gain(volume) ||
		seconds < 0 || math.is_nan(seconds) || math.is_inf(seconds) {return false}
	if seconds == 0 {return set_bus_volume(mixer,bus,volume)}
	state.start, state.target, state.elapsed, state.duration = state.volume, volume, 0, seconds
	return true
}

update_mixer :: proc(mixer: ^Mixer, dt: f32) {
	if mixer == nil || dt <= 0 || math.is_nan(dt) || math.is_inf(dt) {return}
	for i in 0..<bus_count(mixer) {
		bus := bus_state_ptr(mixer, Bus(i))
		if bus.duration <= 0 {continue}
		bus.elapsed = min(bus.duration, bus.elapsed+dt)
		bus.volume = bus.start+(bus.target-bus.start)*(bus.elapsed/bus.duration)
		if bus.elapsed == bus.duration {bus.volume = bus.target; bus.duration = 0}
	}
}

bus_gain :: proc(mixer: ^Mixer, bus: Bus) -> f32 {
	channel := bus_state_ptr(mixer, bus)
	if channel == nil {return 0}
	master := mixer.buses[.master]
	if master.muted || channel.muted {return 0}
	return master.volume if bus == .master else master.volume*channel.volume
}

@(private)
bus_count :: proc(mixer: ^Mixer) -> int {
	return ecs.Builtin_Audio_Bus_Count + len(custom_bus_names(mixer))
}

@(private)
valid_gain :: proc(value: f32) -> bool {return value >= 0 && value <= 1 && !math.is_nan(value)}
