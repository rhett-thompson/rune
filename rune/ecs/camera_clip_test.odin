package ecs

import "core:encoding/json"
import "core:testing"

@(test)
camera_clip_planes_validate_and_round_trip :: proc(t: ^testing.T) {
	ranges := [4][2]f64{{0.25,100},{0.125,100},{0.25,50},{0.5,10}}
	for document, i in ([]string{
		`{}`, `{"near":0.125}`, `{"far":50}`, `{"near":0.5,"far":10,"projection":"orthographic"}`,
		`{"near":-1}`, `{"far":-1}`, `{"near":0.5,"far":0.5}`, `{"near":5,"far":1}`,
		`{"near":"1"}`, `{"far":null}`,
	}) {
		data: json.Value
		assert(json.unmarshal(transmute([]u8)document, &data, allocator=context.temp_allocator) == nil)
		camera, parsed := camera_3d_from_json(data)
		testing.expect(t, parsed == (i < 4), document)
		if !parsed || i >= len(ranges) {continue}
		near, far, ok := resolve_camera_clip_planes(camera.near, camera.far, 0.25, 100)
		expected := ranges[i]
		testing.expect(t, ok && near == expected[0] && far == expected[1], document)
		snapshot, written := component_value_json(camera)
		assert(written)
		copy, loaded := camera_3d_from_json(snapshot)
		testing.expect(t, loaded && copy == camera, document)
	}
	for pair in ([2][2]f32{{0,0.25},{100,0}}) {
		_, _, valid := resolve_camera_clip_planes(pair[0], pair[1], 0.25, 100)
		testing.expect(t, !valid, "An inherited plane can make the effective range invalid")
	}
}

@(test)
camera_clip_edits_preserve_the_last_valid_component :: proc(t: ^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	w := init(); defer destroy(&w)
	r := init_registry(); defer destroy_registry(&r)
	assert(register_builtin_components(&r))
	e := create_entity(&w)
	camera := default_camera_3d()
	camera.near, camera.far = 1, 80
	assert(add(&w, &r, e, camera))
	assert(set_runtime_field(&w, &r, e, "Camera3D", "far", json.Integer(20)))
	camera.far = 20
	testing.expect(t, !set_runtime_field(&w, &r, e, "Camera3D", "near", json.Integer(21)))
	for pair in ([4][2]f32{{-1,20},{1,1},{transmute(f32)u32(0x7fc00000),20},{1,transmute(f32)u32(0x7f800000)}}) {
		invalid := camera
		invalid.near, invalid.far = pair[0], pair[1]
		testing.expect(t, !set_camera_3d(&w, e, invalid) && !add(&w, &r, e, invalid))
		current, found := get_camera_3d(&w, e)
		testing.expect(t, found && current == camera)
	}
}
