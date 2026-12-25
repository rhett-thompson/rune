package ecs

import "core:math"
import "rune:particles"
import "rune:shadows"

// These constraints are shared by JSON readers and typed setters. Keep checks
// on hot gameplay paths scalar: no JSON serialization or scratch allocation.
component_value_valid :: proc(value: $T) -> bool {
	when T == Camera3D {
		return finite_nonnegative(value.near) && finite_nonnegative(value.far) &&
		       (value.far == 0 || value.near < value.far)
	}
	when T == OrbitCamera3D {
		return (value.pan_mode == .screen || value.pan_mode == .horizontal) &&
		       (value.zoom_mode == .absolute || value.zoom_mode == .relative)
	}
	when T == DirectionalLight || T == PointLight || T == SpotLight {
		return finite_nonnegative(value.fog_energy.(f32) or_else 1) && shadows.overrides_valid(value.shadow_overrides)
	}
	when T == CloudVolume {return cloud_volume_valid(value)}
	when T == Trigger3D {return trigger_3d_valid(value)}
	when T == Interactable3D || T == Interactor3D {return interaction_component_3d_valid(value)}
	when T == NavMesh3D {return (value.runtime && value.asset=="") || (!value.runtime && value.asset!="")}
	when T == NavAgent3D {return nav_agent_3d_valid(value)}
	when T == BoxCollider2D || T == CircleCollider2D || T == CapsuleCollider2D || T == SegmentCollider2D {
		if !physics_query_vector_valid(value.offset) {return false}
	}
	when T == PolygonCollider2D {
		return physics_query_vector_valid(value.offset) && polygon_vertices_valid_2d(value.vertices)
	}
	when T == BoxCollider2D || T == SegmentCollider2D {
		if value.one_way && value.is_sensor {return false}
	}
	when T == SegmentCollider2D {
		return segment_points_valid_2d(value.start, value.end) && (!value.one_way || value.start[1] == value.end[1])
	}
	when T == CharacterController3D {return character_controller_3d_valid(value)}
	when T == CharacterController2D {return character_controller_2d_valid(value)}
	when T == CapsuleCollider2D {
		return finite_nonnegative(value.radius) && value.radius > 0 &&
		       finite_nonnegative(value.height) && value.height * 0.5 >= value.radius &&
		       (value.axis == .vertical || value.axis == .horizontal)
	}
	when T == ParticleEmitter2D {
		return particles.valid(value)
	} else when T == Lifetime {
		return finite_nonnegative(value.seconds)
	} else when T == ShapeRenderer2D {
		if value.shape != .rectangle && value.shape != .circle {return false}
		for v in value.size {if !finite_nonnegative(v) || v == 0 {return false}}
		for v in value.origin {if math.is_nan(v) || math.is_inf(v) {return false}}
		return finite_nonnegative(value.radius) && value.radius > 0 &&
		       finite_nonnegative(value.line_width) && value.line_width > 0 &&
		       value.draw_order >= -1000000 && value.draw_order <= 1000000
	} else when T == Transform {
		for v in value.position {if math.is_nan(v) || math.is_inf(v) {return false}}
		for v in value.rotation {if math.is_nan(v) || math.is_inf(v) {return false}}
		for v in value.scale {if math.is_nan(v) || math.is_inf(v) {return false}}
	} else when T == RigidBody2D || T == RigidBody3D {
		if value.body_type != "dynamic" && value.body_type != "kinematic" && value.body_type != "static" {return false}
		if !finite_nonnegative(value.gravity_scale) {return false}
		for v in value.velocity {if math.is_nan(v) || math.is_inf(v) {return false}}
		when T == RigidBody3D {
			for v in value.angular_velocity {if math.is_nan(v) || math.is_inf(v) {return false}}
			return finite_nonnegative(value.linear_damping) && finite_nonnegative(value.angular_damping)
		}
	} else when T == BoxCollider || T == BoxCollider2D {
		for size in value.size {if !(size > 0) || math.is_inf(size) {return false}}
		when T == BoxCollider {
			if len(value.additional_boxes)>MAX_ADDITIONAL_COLLIDER_BOXES {return false}
			for box in value.additional_boxes {
				if !physics_query_vector_valid(box.offset) {return false}
				for size in box.size {if !(size>0) || math.is_inf(size) {return false}}
			}
			return finite_nonnegative(value.friction) && finite_nonnegative(value.restitution) && finite_nonnegative(value.rolling_resistance)
		}
	} else when T == SphereCollider || T == CircleCollider2D {
		if !(value.radius > 0) || math.is_inf(value.radius) {return false}
		when T == SphereCollider {
			return finite_nonnegative(value.friction) && finite_nonnegative(value.restitution) && finite_nonnegative(value.rolling_resistance)
		}
	} else when T == ModelAnimator {
		return value.speed != 0 && !math.is_nan(value.speed) && !math.is_inf(value.speed) && finite_nonnegative(value.blend_time)
	} else when T == SpriteAnimator {
		return value.animation != "" && value.clip != "" && value.speed > 0 && !math.is_inf(value.speed)
	} else when T == AudioPlayer {
		return audio_player_valid(value)
	} else when T == CharacterController {
		return value.radius > 0 && value.height > 0 && value.eye_height > 0 && value.eye_height <= value.height &&
		       value.gravity > 0 && value.jump_speed > 0
	}
	return true
}

audio_player_valid :: proc(value: AudioPlayer, audio_buses: []string = nil) -> bool {
	if value.bus < .master || int(value.bus) >= Builtin_Audio_Bus_Count + len(audio_buses) {return false}
	for clip in value.clips {if clip == "" {return false}}
	return (value.sound != "" || len(value.clips) > 0) && finite_nonnegative(value.volume) && value.pitch > 0 && !math.is_inf(value.pitch) &&
	       finite_nonnegative(value.random_volume) && finite_nonnegative(value.random_pitch) && value.max_voices >= 1 &&
	       finite_nonnegative(value.fade_out_on_stop) &&
	       finite_nonnegative(value.min_distance) && value.max_distance >= value.min_distance && !math.is_inf(value.max_distance)
}

finite_nonnegative :: proc(value: f32) -> bool {
	return value >= 0 && !math.is_inf(value)
}

// Call after validation and ownership transfer. All component write paths use
// this boundary so notifications and native/cache updates happen exactly once.
commit_component_value :: proc(
	world: ^World,
	entity: Entity,
	name: string,
	storage: ^map[Entity]$T,
	value: T,
	kind: Component_Change_Kind = .Changed,
) {
	previous, existed := storage^[entity]
	stored_value := value
	when T == DirectionalLight || T == PointLight || T == SpotLight {
		stored_value = retain_light_strings(world, value)
	}
	when T == PostProcessing {
		stored_value.light_shafts.source = retain_scene_string(world,value.light_shafts.source)
	}
	when T == Terrain {
		stored_value.asset = retain_scene_string(world,value.asset)
		if !existed || previous.collision != value.collision || previous.friction != value.friction {physics_3d_remove_entity(world,entity)}
	}
	when T == Skybox {
		stored_value.texture = retain_scene_string(world, value.texture)
		stored_value.atmosphere.sun = retain_scene_string(world, value.atmosphere.sun)
		stored_value.atmosphere.moon = retain_scene_string(world, value.atmosphere.moon)
	}
	when T == PolygonCollider2D {
		// Clone before releasing previous storage: setters can reuse a borrowed slice.
		stored_value.vertices = make([][2]f32, len(value.vertices))
		copy(stored_value.vertices, value.vertices)
		if !existed || !polygon_colliders_equal_2d(previous, value) {physics_2d_remove_entity(world, entity)}
		if existed {delete(previous.vertices)}
	}
	when T == BoxCollider {
		// Clone before releasing previous storage: callers may reuse a getter's
		// borrowed slice while changing scalar settings.
		stored_value.additional_boxes=make([]BoxCollider_Box,len(value.additional_boxes))
		copy(stored_value.additional_boxes,value.additional_boxes)
		if !existed || !box_colliders_equal(previous,value) {physics_3d_remove_entity(world,entity)}
		if existed {delete(previous.additional_boxes)}
	}
	when T == CharacterController2D {
		if !existed {physics_2d_remove_entity(world,entity)}
		if !existed || previous != value {character_controller_2d_reset_state(world,entity,preserve_posture=true)}
	}
	when T == Lifetime {delete_key(&world.lifetime_elapsed, entity)}
	when T == ParticleEmitter2D {
		// Capacity/seed changes restart the bounded pool. Appearance and rate
		// edits preserve existing particles and apply to subsequent births.
		if !existed || previous.max_particles != value.max_particles || previous.seed != value.seed {
			remove_particle_state_2d(world, entity)
		}
	} else when T == Transform {
		physics_2d_transform_edited(world, entity, previous, value)
		physics_3d_transform_edited(world, entity, previous, value)
	} else when T == RigidBody2D {
		physics_2d_body_edited(world, entity, previous, value)
	} else when T == RigidBody3D {
		physics_3d_body_edited(world, entity, previous, value)
	} else when T == BoxCollider2D || T == CircleCollider2D || T == CapsuleCollider2D || T == SegmentCollider2D {
		if !existed || previous != value {physics_2d_remove_entity(world, entity)}
	} else when T == SphereCollider {
		if !existed || previous != value {physics_3d_remove_entity(world, entity)}
	} else when T == ModelAnimator {
		stored_value.clip = retain_scene_string(world, value.clip)
		stored_value.events = retain_scene_string(world, value.events)
		if !existed || previous.clip != value.clip || previous.autoplay != value.autoplay {
			world.model_animation_states[entity] = {}
		}
	} else when T == SpriteAnimator {
		if !existed || previous.animation != value.animation ||
		   previous.clip != value.clip || previous.autoplay != value.autoplay {
			world.sprite_animation_states[entity] = {}
		}
	}
	storage^[entity] = stored_value
	record_component_change(world, entity, name, kind)
}

// Authored settings replace configuration, while the simulation owns these
// fields. Typed gameplay setters can still update them explicitly.
preserve_simulation_state :: proc(world: ^World, entity: Entity, value: $T) -> T {
	result := value
	when T == CharacterController {
		if previous, found := world.character_controllers[entity]; found {
			result.grounded = previous.grounded
			result.vertical_velocity = previous.vertical_velocity
		}
	} else when T == RigidBody2D {
		if previous, found := world.rigid_bodies_2d[entity]; found {
			result.grounded = previous.grounded
		}
	}
	return result
}

invalidate_component_physics :: proc(world: ^World, entity: Entity, name: string) {
	switch name {
	case "Transform":
		physics_2d_remove_entity(world, entity)
		physics_3d_remove_entity(world, entity)
	case "CharacterController2D", "RigidBody2D", "BoxCollider2D", "CircleCollider2D", "CapsuleCollider2D", "PolygonCollider2D", "SegmentCollider2D":
		physics_2d_remove_entity(world, entity)
	case "RigidBody3D", "BoxCollider", "SphereCollider":
		physics_3d_remove_entity(world, entity)
	}
}
