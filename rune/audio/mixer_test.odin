package audio

import "core:testing"

@(test)
dialogue_and_ambience_are_independent_builtin_buses :: proc(t: ^testing.T) {
	mixer := default_mixer()
	bus, found := find_bus(&mixer, "dialogue")
	testing.expect(t, found && bus == .dialogue && bus_name(&mixer, .dialogue) == "dialogue")
	testing.expect(t, mixer.buses[.dialogue] == Bus_State{volume = 1})
	ambient, available := find_bus(&mixer, "ambience")
	testing.expect(t, available && ambient == .ambience && bus_name(&mixer, .ambience) == "ambience")
	testing.expect(t, mixer.buses[.ambience] == Bus_State{volume = 1})
	assert(mute_bus(&mixer, .sfx, true))
	assert(set_bus_volume(&mixer, .master, 0.5))
	assert(fade_bus(&mixer, .dialogue, 0, 2))
	assert(fade_bus(&mixer, .ambience, 0, 4))
	update_mixer(&mixer, 1)
	testing.expect(t, bus_gain(&mixer, .dialogue) == 0.25 && bus_gain(&mixer, .music) == 0.5)
	assert(mute_bus(&mixer, .dialogue, true))
	testing.expect(t, bus_gain(&mixer, .dialogue) == 0 && bus_gain(&mixer, .ui) == 0.5)
	testing.expect(t, bus_gain(&mixer, .ambience) == 0.375)
}

@(test)
custom_buses_are_owned_and_local_to_each_mixer :: proc(t: ^testing.T) {
	name := []u8{'v', 'o', 'i', 'c', 'e'}
	names := []string{string(name), "rain"}
	mixer := project_mixer(names, context.temp_allocator)
	name[0] = 'x'
	names[1] = "wind"
	voice, found := find_bus(&mixer, "voice")
	rain, exists := find_bus(&mixer, "rain")
	testing.expect(t, found && exists && voice != rain && bus_name(&mixer, voice) == "voice")
	for bus in Bus {
		id, ok := find_bus(&mixer, bus_name(&mixer, bus))
		testing.expect(t, ok && id == bus && id != voice && id != rain)
	}
	other := project_mixer([]string{"rain", "wind"}, context.temp_allocator)
	_, wrong_project := find_bus(&other, "voice")
	missing, wrong_case := find_bus(&mixer, "Voice")
	testing.expect(t, !wrong_project && !wrong_case && bus_name(&other, voice) == "rain")
	testing.expect(t, !mute_bus(&mixer, missing, true) && bus_gain(&mixer, .master) == 1)

	baseline := default_mixer()
	testing.expect(t, baseline == project_mixer(nil, context.temp_allocator))
	_, accepted := bus_state(&baseline, voice)
	testing.expect(t, !accepted && bus_gain(&baseline, voice) == 0 && bus_name(&baseline, voice) == "")
	for invalid in ([]Bus{Bus(-1), Bus(bus_count(&mixer))}) {
		_, ok := bus_state(&mixer, invalid)
		testing.expect(t, !ok && !set_bus_volume(&mixer, invalid, 0.5) &&
			!mute_bus(&mixer, invalid, true) && !fade_bus(&mixer, invalid, 0, 1))
	}
}

@(test)
custom_bus_fades_and_mutes_compose_with_master :: proc(t: ^testing.T) {
	mixer := project_mixer([]string{"voice", "rain"}, context.temp_allocator)
	voice, _ := find_bus(&mixer, "voice")
	rain, _ := find_bus(&mixer, "rain")
	initial, ok := bus_state(&mixer, voice)
	testing.expect(t, ok && initial == Bus_State{volume = 1})
	testing.expect(t, set_bus_volume(&mixer, .master, 0.5) && fade_bus(&mixer, voice, 0, 2))
	update_mixer(&mixer, 1)
	testing.expect(t, bus_gain(&mixer, voice) == 0.25 && bus_gain(&mixer, rain) == 0.5 &&
		bus_gain(&mixer, .sfx) == 0.5)
	testing.expect(t, mute_bus(&mixer, voice, true) && bus_gain(&mixer, voice) == 0)
	update_mixer(&mixer, 0.5)
	testing.expect(t, mute_bus(&mixer, voice, false) && bus_gain(&mixer, voice) == 0.125)
	testing.expect(t, set_bus_volume(&mixer, voice, 0.75))
	update_mixer(&mixer, 2)
	testing.expect(t, bus_gain(&mixer, voice) == 0.375 && initial.volume == 1)
	testing.expect(t, mute_bus(&mixer, .master, true) && bus_gain(&mixer, voice) == 0 &&
		bus_gain(&mixer, rain) == 0)
}
