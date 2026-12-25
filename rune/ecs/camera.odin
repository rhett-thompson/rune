package ecs

import "core:encoding/json"
import "core:math"
import "rune:input"

// Camera2D uses the entity Transform position as its world-space target. Offset
// is the screen-space point where that target is drawn.
Camera2D :: struct {
	offset:   [2]f32,
	zoom:     f32,
	rotation: f32,
	active:   bool,
}

// CameraFollow2D moves a Camera2D entity's Transform toward a stable scene
// entity reference. Dead-zone and bounds values are expressed in world units.
CameraFollow2D :: struct {
	target:     Entity_Ref,
	dead_zone:  [2]f32,
	smoothing:  f32,
	bounds:     [4]f32,
	has_bounds: bool,
}

Camera_Projection :: enum {perspective, orthographic}

// Camera3D uses the entity's composed Transform position as its world position.
// Target and up remain explicit because they describe the view direction.
// fovy is a vertical angle in degrees for perspective, or a visible height in
// world units for orthographic. The zero-value projection is perspective.
// Each zero clip distance inherits that plane from the renderer at draw time.
Camera3D :: struct {
	target:     [3]f32,
	up:         [3]f32,
	fovy:       f32,
	active:     bool,
	projection: Camera_Projection,
	near, far:  f32,
}

// The renderer supplies its current clip distances. Reject ranges that collapse
// when sent to the f32 depth shaders or used by CPU picking.
resolve_camera_clip_planes :: proc(near, far: f32, default_near, default_far: f64) -> (f64, f64, bool) {
	n := default_near if near == 0 else f64(near)
	f := default_far if far == 0 else f64(far)
	if !(f32(n) > 0 && f32(f) > f32(n)) || math.is_inf(f32(f)) {return 0, 0, false}
	return n, f, true
}

Orbit_Pan_Mode :: enum {screen, horizontal}
Orbit_Zoom_Mode :: enum {absolute, relative}

// Target and orbit distances are world-space. The scene loop converts the
// computed camera position to its parent's local frame before storing it.
OrbitCamera3D :: struct {
	target:            [3]f32,
	yaw:               f32,
	pitch:             f32,
	distance:          f32,
	min_pitch:         f32,
	max_pitch:         f32,
	min_distance:      f32,
	max_distance:      f32,
	auto_yaw_speed:    f32,
	manual_action:     string,
	yaw_axis:          string,
	pitch_axis:        string,
	zoom_axis:         string,
	pad_yaw_axis:      string,
	pad_pitch_axis:    string,
	zoom_in_action:    string,
	zoom_out_action:   string,
	pad_orbit_speed:   f32,
	pad_zoom_speed:    f32,
	pan_action:        string,
	pan_x_axis:        string,
	pan_y_axis:        string,
	orbit_sensitivity: f32,
	zoom_sensitivity:  f32,
	pan_sensitivity:   f32,
	pan_mode:          Orbit_Pan_Mode,
	zoom_mode:         Orbit_Zoom_Mode,
}

// Resolved controls for one frame. Tool UIs own viewport/modal gating and drag
// capture before supplying these values; no global Input capture is changed.
// Mouse deltas are displacement, zoom is positive toward the target, pad_orbit
// contains normalized rate axes, and pad_zoom is positive away from the target.
Orbit_Camera_Input :: struct {
	orbiting, panning: bool,
	orbit_delta:      [2]f32,
	pan_delta:        [2]f32,
	zoom:             f32,
	pad_orbit:        [2]f32,
	pad_zoom:         f32,
}

default_camera_2d :: proc() -> Camera2D {
	return Camera2D{zoom = 1}
}

default_camera_3d :: proc() -> Camera3D {
	return Camera3D{target = {0, 0, 0}, up = {0, 1, 0}, fovy = 45}
}

default_orbit_camera_3d :: proc() -> OrbitCamera3D {
	return OrbitCamera3D {
		distance = 8,
		pitch = 25,
		min_pitch = -80,
		max_pitch = 80,
		min_distance = 1,
		max_distance = 100,
		manual_action = "orbit_camera",
		yaw_axis = "orbit_x",
		pitch_axis = "orbit_y",
		zoom_axis = "zoom",
		pad_yaw_axis = "orbit_x_pad",
		pad_pitch_axis = "orbit_y_pad",
		zoom_in_action = "zoom_in",
		zoom_out_action = "zoom_out",
		pad_orbit_speed = 180,
		pad_zoom_speed = 8,
		pan_x_axis = "pan_x",
		pan_y_axis = "pan_y",
		orbit_sensitivity = 0.35,
		zoom_sensitivity = 1,
		pan_sensitivity = 0.0015,
	}
}

camera_2d_from_json :: proc(data: json.Value) -> (Camera2D, bool) {
	object, ok := data.(json.Object)
	if !ok {return {}, false}

	result := default_camera_2d()
	if value, found := object["offset"];
	   found && !read_vector2(value, &result.offset) {return {}, false}
	if value, found := object["zoom"]; found {
		result.zoom, ok = read_number(value)
		if !ok || result.zoom <= 0 {return {}, false}
	}
	if value, found := object["rotation"]; found {
		result.rotation, ok = read_number(value)
		if !ok {return {}, false}
	}
	if value, found := object["active"]; found {
		result.active, ok = value.(json.Boolean)
		if !ok {return {}, false}
	}
	return result, true
}

camera_follow_2d_from_json :: proc(data: json.Value) -> (CameraFollow2D, bool) {
	object, ok := data.(json.Object)
	if !ok {return {}, false}
	result: CameraFollow2D
	target_value, has_target := object["target"]
	if !has_target {return {}, false}
	target_id, target_ok := target_value.(json.String)
	if !target_ok {return {}, false}
	result.target, target_ok = entity_ref_from_id(target_id)
	if !target_ok {return {}, false}
	if value, found := object["dead_zone"]; found {
		if !read_vector2(value, &result.dead_zone) ||
		   result.dead_zone[0] < 0 ||
		   result.dead_zone[1] < 0 {return {}, false}
	}
	if value, found := object["smoothing"]; found {
		result.smoothing, ok = read_number(value)
		if !ok || result.smoothing < 0 {return {}, false}
	}
	if value, found := object["bounds"]; found {
		if !read_vector4(value, &result.bounds) ||
		   result.bounds[2] <= result.bounds[0] ||
		   result.bounds[3] <= result.bounds[1] {return {}, false}
		result.has_bounds = true
	}
	return result, true
}

update_camera_follows_2d :: proc(world: ^World, dt: f32, viewport_size: [2]f32) {
	if world == nil || viewport_size[0] <= 0 || viewport_size[1] <= 0 {return}
	for camera_entity, follow in world.camera_follows_2d {
		if !is_enabled(world, camera_entity) {continue}
		camera, has_camera := get_camera_2d(world, camera_entity)
		camera_transform, has_camera_transform := get_transform(world, camera_entity)
		target_entity, target_found := resolve_entity_ref(world, follow.target)
		if !has_camera || !has_camera_transform || !target_found {continue}
		target_transform, has_target_transform := get_transform(world, target_entity)
		if !has_target_transform {continue}
		camera_transform = camera_follow_2d_transform(
			camera_transform,
			camera,
			follow,
			target_transform,
			viewport_size,
			dt,
		)
		set_transform(world, camera_entity, camera_transform)
	}
}

camera_follow_2d_transform :: proc(
	camera_transform: Transform,
	camera: Camera2D,
	follow: CameraFollow2D,
	target_transform: Transform,
	viewport_size: [2]f32,
	dt: f32,
) -> Transform {
	result := camera_transform
	desired := [2]f32{result.position[0], result.position[1]}
	half_dead_zone := follow.dead_zone * 0.5
	for axis in 0 ..< 2 {
		target := target_transform.position[axis]
		if target < desired[axis] - half_dead_zone[axis] {
			desired[axis] = target + half_dead_zone[axis]
		} else if target > desired[axis] + half_dead_zone[axis] {
			desired[axis] = target - half_dead_zone[axis]
		}
	}
	if follow.has_bounds {
		desired = clamp_camera_2d_target(desired, camera, follow.bounds, viewport_size)
	}
	alpha: f32 = 1
	if follow.smoothing > 0 {
		alpha = 0
		if dt > 0 {alpha = 1 - f32(math.exp(f64(-follow.smoothing * dt)))}
	}
	for axis in 0 ..< 2 {
		result.position[axis] += (desired[axis] - result.position[axis]) * alpha
	}
	if follow.has_bounds {
		clamped := clamp_camera_2d_target(
			{result.position[0], result.position[1]},
			camera,
			follow.bounds,
			viewport_size,
		)
		result.position[0] = clamped[0]
		result.position[1] = clamped[1]
	}
	return result
}

clamp_camera_2d_target :: proc(
	target: [2]f32,
	camera: Camera2D,
	bounds: [4]f32,
	viewport_size: [2]f32,
) -> [2]f32 {
	result := target
	zoom := camera.zoom
	if zoom <= 0 {zoom = 1}
	for axis in 0 ..< 2 {
		minimum := bounds[axis] + camera.offset[axis] / zoom
		maximum := bounds[axis + 2] - (viewport_size[axis] - camera.offset[axis]) / zoom
		if minimum <= maximum {
			result[axis] = clamp(result[axis], minimum, maximum)
		} else {
			bounds_center := (bounds[axis] + bounds[axis + 2]) * 0.5
			viewport_center_offset := (viewport_size[axis] * 0.5 - camera.offset[axis]) / zoom
			result[axis] = bounds_center - viewport_center_offset
		}
	}
	return result
}

camera_3d_from_json :: proc(data: json.Value) -> (Camera3D, bool) {
	object, ok := data.(json.Object)
	if !ok {return {}, false}

	result := default_camera_3d()
	if value, found := object["projection"]; found {
		projection, valid := value.(json.String)
		if !valid {return {}, false}
		switch projection {
		case "perspective": result.projection = .perspective
		case "orthographic": result.projection = .orthographic
		case: return {}, false
		}
	}
	if value, found := object["target"];
	   found && !read_vector3(value, &result.target) {return {}, false}
	if value, found := object["up"]; found && !read_vector3(value, &result.up) {return {}, false}
	if value, found := object["fovy"]; found {
		result.fovy, ok = read_number(value)
		if !ok || result.fovy <= 0 {return {}, false}
	}
	if value, found := object["near"]; found {
		result.near, ok = read_number(value)
		if !ok {return {}, false}
	}
	if value, found := object["far"]; found {
		result.far, ok = read_number(value)
		if !ok {return {}, false}
	}
	if !component_value_valid(result) {return {}, false}
	if value, found := object["active"]; found {
		result.active, ok = value.(json.Boolean)
		if !ok {return {}, false}
	}
	return result, true
}

orbit_camera_3d_from_json :: proc(data: json.Value) -> (OrbitCamera3D, bool) {
	object, ok := data.(json.Object)
	if !ok {return {}, false}

	result := default_orbit_camera_3d()
	if value, found := object["target"];
	   found && !read_vector3(value, &result.target) {return {}, false}
	if value, found := object["yaw"];
	   found {result.yaw, ok = read_number(value); if !ok {return {}, false}}
	if value, found := object["pitch"];
	   found {result.pitch, ok = read_number(value); if !ok {return {}, false}}
	if value, found := object["distance"];
	   found {result.distance, ok = read_number(value); if !ok || result.distance <= 0 {return {}, false}}
	if value, found := object["min_pitch"];
	   found {result.min_pitch, ok = read_number(value); if !ok {return {}, false}}
	if value, found := object["max_pitch"];
	   found {result.max_pitch, ok = read_number(value); if !ok {return {}, false}}
	if value, found := object["min_distance"];
	   found {result.min_distance, ok = read_number(value); if !ok || result.min_distance <= 0 {return {}, false}}
	if value, found := object["max_distance"];
	   found {result.max_distance, ok = read_number(value); if !ok || result.max_distance <= 0 {return {}, false}}
	if value, found := object["auto_yaw_speed"];
	   found {result.auto_yaw_speed, ok = read_number(value); if !ok {return {}, false}}
	if value, found := object["orbit_sensitivity"];
	   found {result.orbit_sensitivity, ok = read_number(value); if !ok || result.orbit_sensitivity <= 0 {return {}, false}}
	if value, found := object["zoom_sensitivity"];
	   found {result.zoom_sensitivity, ok = read_number(value); if !ok || result.zoom_sensitivity <= 0 {return {}, false}}
	if value, found := object["pan_sensitivity"]; found {
		result.pan_sensitivity, ok = read_number(value)
		if !ok || result.pan_sensitivity <= 0 || math.is_nan(result.pan_sensitivity) || math.is_inf(result.pan_sensitivity) {return {}, false}
	}
	if value, found := object["pan_mode"]; found {
		mode, valid := value.(json.String)
		if !valid {return {}, false}
		switch mode {
		case "screen": result.pan_mode = .screen
		case "horizontal": result.pan_mode = .horizontal
		case: return {}, false
		}
	}
	if value, found := object["zoom_mode"]; found {
		mode, valid := value.(json.String)
		if !valid {return {}, false}
		switch mode {
		case "absolute": result.zoom_mode = .absolute
		case "relative": result.zoom_mode = .relative
		case: return {}, false
		}
	}
	if value, found := object["manual_action"];
	   found {result.manual_action, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["yaw_axis"];
	   found {result.yaw_axis, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["pitch_axis"];
	   found {result.pitch_axis, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["zoom_axis"];
	   found {result.zoom_axis, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["pad_yaw_axis"];
	   found {result.pad_yaw_axis, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["pad_pitch_axis"];
	   found {result.pad_pitch_axis, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["zoom_in_action"];
	   found {result.zoom_in_action, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["zoom_out_action"];
	   found {result.zoom_out_action, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["pad_orbit_speed"]; found {
		result.pad_orbit_speed, ok = read_number(value)
		if !ok || result.pad_orbit_speed < 0 || math.is_nan(result.pad_orbit_speed) || math.is_inf(result.pad_orbit_speed) {return {}, false}
	}
	if value, found := object["pad_zoom_speed"]; found {
		result.pad_zoom_speed, ok = read_number(value)
		if !ok || result.pad_zoom_speed < 0 || math.is_nan(result.pad_zoom_speed) || math.is_inf(result.pad_zoom_speed) {return {}, false}
	}
	if value, found := object["pan_action"];
	   found {result.pan_action, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["pan_x_axis"];
	   found {result.pan_x_axis, ok = value.(json.String); if !ok {return {}, false}}
	if value, found := object["pan_y_axis"];
	   found {result.pan_y_axis, ok = value.(json.String); if !ok {return {}, false}}
	if result.min_pitch > result.max_pitch ||
	   result.min_distance > result.max_distance {return {}, false}
	result.pitch = clamp(result.pitch, result.min_pitch, result.max_pitch)
	result.distance = clamp(result.distance, result.min_distance, result.max_distance)
	return result, true
}

// Both overloads return a world-space pose; convert its position to the parent
// frame before storing it in a parented entity's local Transform. The mapped
// overload respects gameplay Input capture. Tools can call the resolved-input
// overload from ui_update while simulation is paused, using frame delta time.
update_orbit_camera_3d :: proc {
	update_orbit_camera_3d_mapped,
	update_orbit_camera_3d_resolved,
}

update_orbit_camera_3d_mapped :: proc(
	orbit: ^OrbitCamera3D,
	controls: ^input.Input,
	dt: f32,
) -> Transform {
	resolved := Orbit_Camera_Input{
		orbiting = len(orbit.manual_action) > 0 && input.is_down(controls, orbit.manual_action),
		panning = len(orbit.pan_action) > 0 && input.is_down(controls, orbit.pan_action),
	}
	if len(orbit.yaw_axis) > 0 {resolved.orbit_delta[0] = input.axis(controls, orbit.yaw_axis)}
	if len(orbit.pitch_axis) > 0 {resolved.orbit_delta[1] = input.axis(controls, orbit.pitch_axis)}
	if len(orbit.pan_x_axis) > 0 {resolved.pan_delta[0] = input.axis(controls, orbit.pan_x_axis)}
	if len(orbit.pan_y_axis) > 0 {resolved.pan_delta[1] = input.axis(controls, orbit.pan_y_axis)}
	if len(orbit.zoom_axis) > 0 {resolved.zoom = input.axis(controls, orbit.zoom_axis)}
	if len(orbit.pad_yaw_axis) > 0 {resolved.pad_orbit[0] = input.axis(controls, orbit.pad_yaw_axis)}
	if len(orbit.pad_pitch_axis) > 0 {resolved.pad_orbit[1] = input.axis(controls, orbit.pad_pitch_axis)}
	zoom_in := input.strength(controls, orbit.zoom_in_action) if len(orbit.zoom_in_action) > 0 else 0
	zoom_out := input.strength(controls, orbit.zoom_out_action) if len(orbit.zoom_out_action) > 0 else 0
	resolved.pad_zoom = zoom_out - zoom_in
	return update_orbit_camera_3d_resolved(orbit, resolved, dt)
}

update_orbit_camera_3d_resolved :: proc(
	orbit: ^OrbitCamera3D,
	controls: Orbit_Camera_Input,
	dt: f32,
) -> Transform {
	pad_dt := dt if dt > 0 && !math.is_nan(dt) && !math.is_inf(dt) else 0
	if controls.orbiting && !controls.panning {
		orbit.yaw -= controls.orbit_delta[0] * orbit.orbit_sensitivity
		orbit.pitch += controls.orbit_delta[1] * orbit.orbit_sensitivity
		orbit.yaw -= controls.pad_orbit[0] * orbit.pad_orbit_speed * pad_dt
		orbit.pitch += controls.pad_orbit[1] * orbit.pad_orbit_speed * pad_dt
	} else if !controls.panning && orbit.auto_yaw_speed != 0 {
		orbit.yaw += orbit.auto_yaw_speed * dt
	}
	zoom_scale := orbit.distance if orbit.zoom_mode == .relative else 1
	orbit.distance -= controls.zoom * zoom_scale * orbit.zoom_sensitivity
	orbit.distance += controls.pad_zoom * orbit.pad_zoom_speed * pad_dt
	orbit.pitch = clamp(orbit.pitch, orbit.min_pitch, orbit.max_pitch)
	orbit.distance = clamp(orbit.distance, orbit.min_distance, orbit.max_distance)
	for orbit.yaw >= 360 {orbit.yaw -= 360}
	for orbit.yaw < 0 {orbit.yaw += 360}

	yaw := orbit.yaw * f32(math.PI / 180)
	pitch := orbit.pitch * f32(math.PI / 180)
	if controls.panning {
		// Distance scales drag speed. Horizontal mode keeps the target's height
		// fixed while screen mode follows the camera's visible up direction.
		dx, dy := controls.pan_delta[0], controls.pan_delta[1]
		right := [3]f32{math.sin(yaw), 0, -math.cos(yaw)}
		up := [3]f32{-math.sin(pitch) * math.cos(yaw), math.cos(pitch), -math.sin(pitch) * math.sin(yaw)}
		if orbit.pan_mode == .horizontal {up = {-math.cos(yaw), 0, -math.sin(yaw)}}
		orbit.target += (up * dy - right * dx) * (orbit.distance * orbit.pan_sensitivity)
	}
	return orbit_camera_3d_pose(orbit^)
}

// Evaluate the current world-space orbit pose without consuming input or
// advancing time. Drawing can reuse a tool camera updated earlier in the frame.
orbit_camera_3d_pose :: proc(orbit: OrbitCamera3D) -> Transform {
	yaw := orbit.yaw * f32(math.PI / 180)
	pitch := orbit.pitch * f32(math.PI / 180)
	horizontal_distance := orbit.distance * f32(math.cos(f64(pitch)))
	return Transform {
		position = {
			orbit.target[0] + horizontal_distance * f32(math.cos(f64(yaw))),
			orbit.target[1] + orbit.distance * f32(math.sin(f64(pitch))),
			orbit.target[2] + horizontal_distance * f32(math.sin(f64(yaw))),
		},
		scale = {1, 1, 1},
	}
}

clamp :: proc(value, minimum, maximum: f32) -> f32 {
	if value < minimum {return minimum}
	if value > maximum {return maximum}
	return value
}
