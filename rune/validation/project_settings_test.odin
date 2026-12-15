package validation

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

@(test)
project_runtime_settings_validate_ranges_shapes_and_unknown_fields :: proc(t: ^testing.T) {
	directory, directory_error := os.make_directory_temp("", "rune-project-settings-*", context.allocator)
	if !testing.expect(t, directory_error == nil) {return}
	defer delete(directory)
	defer os.remove(directory)
	path := fmt.tprintf("%s/project.json", directory)
	defer os.remove(path)
	cases := []struct {fields, diagnostic: string}{
		{``, ""},
		{`,"audio_buses":[]`, ""},
		{`,"audio_buses":["Voice","voice","Room tone","UI","Dialogue","Ambience"]`, ""},
		{`,"audio_buses":null`, "$.audio_buses"},
		{`,"audio_buses":{"voice":1}`, "$.audio_buses"},
		{`,"audio_buses":[42]`, "$.audio_buses[0]"},
		{`,"audio_buses":[""]`, "$.audio_buses[0]"},
		{`,"audio_buses":[" voice"]`, "$.audio_buses[0]"},
		{`,"audio_buses":["voice\t"]`, "$.audio_buses[0]"},
		{`,"audio_buses":["master"]`, "$.audio_buses[0]"},
		{`,"audio_buses":["music"]`, "$.audio_buses[0]"},
		{`,"audio_buses":["sfx"]`, "$.audio_buses[0]"},
		{`,"audio_buses":["ui"]`, "$.audio_buses[0]"},
		{`,"audio_buses":["wind","dialogue"]`, "$.audio_buses[1]"},
		{`,"audio_buses":["wind","ambience"]`, "$.audio_buses[1]"},
		{`,"audio_buses":["voice","wind","voice"]`, "$.audio_buses[2]"},
		{`,"jobs":{}`, ""},
		{`,"jobs":{"worker_count":0}`, ""},
		{`,"jobs":{"worker_count":32,"queue_capacity":4096}`, ""},
		{`,"jobs":{"worker_count":2.0,"queue_capacity":1}`, ""},
		{`,"jobs":null`, "$.jobs"},
		{`,"jobs":{"worker_count":-1}`, "$.jobs.worker_count"},
		{`,"jobs":{"worker_count":33}`, "$.jobs.worker_count"},
		{`,"jobs":{"worker_count":2.5}`, "$.jobs.worker_count"},
		{`,"jobs":{"queue_capacity":0}`, "$.jobs.queue_capacity"},
		{`,"jobs":{"queue_capacity":4097}`, "$.jobs.queue_capacity"},
		{`,"jobs":{"queue_capacity":null}`, "$.jobs.queue_capacity"},
		{`,"jobs":{"threads":2}`, "$.jobs.threads"},
		{`,"timing_overlays":{}`, ""},
		{`,"timing_overlays":{"stopwatch":true,"fps":true,"frame_time":false}`, ""},
		{`,"timing_overlays":null`, "$.timing_overlays"},
		{`,"timing_overlays":{"stopwatch":"true"}`, "$.timing_overlays.stopwatch"},
		{`,"timing_overlays":{"fps":1}`, "$.timing_overlays.fps"},
		{`,"timing_overlays":{"frame_time":null}`, "$.timing_overlays.frame_time"},
		{`,"timing_overlays":{"frametime":true}`, "$.timing_overlays.frametime"},
		{`,"physics_3d":{},"render_3d":{}`, ""},
		{`,"physics_3d":{"worker_count":1}`, ""},
		{`,"physics_3d":{"worker_count":32}`, ""},
		{`,"physics_3d":{"worker_count":2.0}`, ""},
		{`,"render_3d":{"shadows":{}}`, ""},
		{`,"render_3d":{"shadows":{"directional_resolution":2,"spot_resolution":8192,"omni_resolution":3072}}`, ""},
		{`,"render_3d":{"shadows":{"spot_resolution":2e0}}`, ""},
		{`,"custom_game_setting":42`, ""},
		{`,"physics_3d":null`, "$.physics_3d"},
		{`,"physics_3d":[]`, "$.physics_3d"},
		{`,"physics_3d":true`, "$.physics_3d"},
		{`,"physics_3d":{"worker_count":0}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"worker_count":33}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"worker_count":-1}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"worker_count":1.5}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"worker_count":1.00000001}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"worker_count":1e100}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"worker_count":"2"}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"worker_count":true}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"worker_count":null}`, "$.physics_3d.worker_count"},
		{`,"physics_3d":{"workerCount":2}`, "$.physics_3d.workerCount"},
		{`,"render_3d":null`, "$.render_3d"},
		{`,"render_3d":[]`, "$.render_3d"},
		{`,"render_3d":{"shadow":{}}`, "$.render_3d.shadow"},
		{`,"render_3d":{"shadows":null}`, "$.render_3d.shadows"},
		{`,"render_3d":{"shadows":[]}`, "$.render_3d.shadows"},
		{`,"render_3d":{"shadows":{"directional":4096}}`, "$.render_3d.shadows.directional"},
		{`,"render_3d":{"shadows":{"directional_resolution":1}}`, "$.render_3d.shadows.directional_resolution"},
		{`,"render_3d":{"shadows":{"spot_resolution":8193}}`, "$.render_3d.shadows.spot_resolution"},
		{`,"render_3d":{"shadows":{"omni_resolution":-2}}`, "$.render_3d.shadows.omni_resolution"},
		{`,"render_3d":{"shadows":{"spot_resolution":2048.000001}}`, "$.render_3d.shadows.spot_resolution"},
		{`,"render_3d":{"shadows":{"spot_resolution":true}}`, "$.render_3d.shadows.spot_resolution"},
		{`,"render_3d":{"shadows":{"spot_resolution":"2048"}}`, "$.render_3d.shadows.spot_resolution"},
		{`,"render_3d":{"shadows":{"spot_resolution":null}}`, "$.render_3d.shadows.spot_resolution"},
	}
	for sample in cases {
		document := fmt.tprint(`{"name":"Project settings validation","window":{}`, sample.fields, `}`)
		if !testing.expect(t, os.write_entire_file(path, document) == nil) {return}
		report := validate_project(path)
		defer destroy_report(&report)
		testing.expect(t, is_valid(&report) == (sample.diagnostic == ""), document)
		if sample.diagnostic != "" && testing.expect(t, len(report.diagnostics) == 1, document) {
			testing.expect_value(t, report.diagnostics[0].path, sample.diagnostic)
		}
	}
}

@(test)
audio_bus_names_reach_nested_prefab_players :: proc(t: ^testing.T) {
	directory, err := os.make_directory_temp("", "rune-validation-buses-*", context.allocator)
	if !testing.expect(t, err == nil) {return}
	defer delete(directory)
	defer os.remove(directory)
	project := fmt.tprintf("%s/project.json", directory)
	scene := fmt.tprintf("%s/main.scene.json", directory)
	prefab := fmt.tprintf("%s/actor.prefab.json", directory)
	sound := fmt.tprintf("%s/line.wav", directory)
	defer os.remove(project)
	defer os.remove(scene)
	defer os.remove(prefab)
	defer os.remove(sound)
	if !testing.expect(t, os.write_entire_file(project, `{
		"name":"Audio test","window":{},"startup_scene":"main.scene.json","audio_buses":["wind","voice"]
	}`) == nil) {return}
	if !testing.expect(t, os.write_entire_file(scene, `{
		"name":"Main","entities":[{"id":"actor","prefab":"actor.prefab.json"}]
	}`) == nil) {return}
	if !testing.expect(t, os.write_entire_file(prefab, `{
		"name":"Actor","components":{},
		"children":[{"id":"speaker","components":{"AudioPlayer":{
			"line":{"sound":"line.wav","bus":"voice"},
			"greeting":{"sound":"line.wav","bus":"dialogue"},
			"background":{"sound":"line.wav","bus":"ambience"},
			"chime":{"sound":"line.wav","bus":"ui"}
		}}}]
	}`) == nil) {return}
	if !testing.expect(t, os.write_entire_file(sound, "fixture") == nil) {return}

	startup := validate_project(project)
	defer destroy_report(&startup)
	testing.expect(t, is_valid(&startup))
	additional := validate_project_scene(project, scene)
	defer destroy_report(&additional)
	testing.expect(t, is_valid(&additional))
	explicit := validate_scene_with_layers(scene, nil, {"voice"})
	defer destroy_report(&explicit)
	testing.expect(t, is_valid(&explicit))
	direct := init_report()
	defer destroy_report(&direct)
	validate_prefab(&direct, prefab, directory, {"voice"})
	testing.expect(t, is_valid(&direct))

	for buses in ([][]string{nil, {"Voice"}}) {
		report := validate_scene_with_layers(scene, nil, buses)
		defer destroy_report(&report)
		if testing.expect(t, len(report.diagnostics) == 1) {
			problem := report.diagnostics[0]
			testing.expect_value(t, problem.path, "$.entities[0].children[0].components.AudioPlayer.line.bus")
			testing.expect(t, strings.contains(problem.message, "voice"))
		}
	}
}
