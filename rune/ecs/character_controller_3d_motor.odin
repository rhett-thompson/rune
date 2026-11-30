package ecs

import "core:math"
import b3 "vendor:box3d"

character_approach_3d :: proc(current,target:[3]f32,amount:f32)->[3]f32 {
	difference := target-current
	length := character_length_3d(difference)
	if length <= amount || length == 0 {return target}
	return current+difference*(amount/length)
}
// Lift the requested planar heading onto the ground, then retain its surface
// speed. Orthogonal projection bends diagonal headings across a slope.
character_ground_velocity_3d :: proc(velocity,normal,up:[3]f32,speed:f32)->[3]f32 {
	horizontal:=velocity-up*character_dot_3d(velocity,up)
	tangent:=horizontal-up*(character_dot_3d(horizontal,normal)/character_dot_3d(up,normal))
	length:=character_length_3d(tangent)
	if length<=1e-6 {return {}}
	return tangent*(speed/length)
}
character_support_3d :: proc(world:^World,state:^Character_Controller_State_3D,hit:Raycast_Hit_3D,position:[3]f32) {
	state.support_entity = hit.entity
	state.ground_normal = hit.normal
	state.support_world_point = position
	if native,valid := physics_3d_native_body(world,hit.entity); valid {
		point := b3.Pos{position[0],position[1],position[2]}
		state.support_local_point = character_array_3d(b3.Body_GetLocalPoint(native,point))
		state.support_velocity = character_array_3d(b3.Body_GetWorldPointVelocity(native,point))
	} else {state.support_entity=0;state.support_velocity={}}
}

character_push_3d :: proc(query:^Character_Plane_Query_3D,position,velocity:[3]f32,force,dt:f32,state:^Character_Controller_State_3D) {
	for plane,i in query.planes {
		owner := query.owners[i]
		if owner == state.support_entity || plane.plane.offset < -0.01 {continue}
		normal := character_array_3d(plane.plane.normal)
		vertical := character_dot_3d(normal,query.up)
		normal-=query.up*vertical
		length := character_length_3d(normal)
		if length < 0.01 {continue}
		normal /= length
		// Keep the first-plane impulse rule. Reports instead use the first
		// qualifying lateral plane, even when the body also has a floor plane.
		push := force != 0
		if push {
			for prior in query.owners[:i] {if prior == owner {push=false;break}}
		}
		report := state.dynamic_contact_count < len(state.dynamic_contacts) &&
			abs(vertical) < query.min_up && character_dot_3d(velocity,normal) < 0
		if report {
			for contact in state.dynamic_contacts[:state.dynamic_contact_count] {if contact.entity == owner {report=false;break}}
		}
		if !push && !report {continue}
		native,valid := physics_3d_native_body(query.world,owner)
		if !valid || b3.Body_GetType(native) != .dynamicBody {continue}
		point := position+query.points[i]
		native_point := b3.Pos{point[0],point[1],point[2]}
		relative := velocity-character_array_3d(b3.Body_GetWorldPointVelocity(native,native_point))
		approach_speed := -character_dot_3d(relative,normal)
		if approach_speed <= 0 {continue}
		if report {
			state.dynamic_contacts[state.dynamic_contact_count]={entity=owner,point=point,approach_speed=approach_speed}
			state.dynamic_contact_count+=1
		}
		if push {b3.Body_ApplyLinearImpulse(native,character_vec_3d(-normal*force*dt),native_point,true)}
	}
}

// Called once after each native 3D step. The mover is a query capsule, not a rigid body.
character_controllers_3d_step :: proc(world:^World,dt:f32,only_entity:Entity=0) {
	query := Character_Plane_Query_3D{caller_context=context,world=world}
	defer delete(query.planes)
	defer delete(query.owners)
	defer delete(query.points)
	for entity,config in world.character_controllers_3d {
		if only_entity!=0 && entity!=only_entity {continue}
		if !character_controller_3d_ready(world,entity) {
			delete_key(&world.character_controller_states_3d,entity)
			continue
		}
		query.entity=entity
		state := world.character_controller_states_3d[entity]
		external_velocity:=state.pending_external_velocity
		state.pending_external_velocity={}
		pose := world.transforms[entity]
		position := pose.position
		if state.free_motion {
			state={active=true,free_motion=true,velocity=state.velocity,previous_position=position,height=config.height}
			pose.position+=state.velocity*dt
			if set_transform(world,entity,pose) {world.character_controller_states_3d[entity]=state}
			continue
		}
		state.dynamic_contact_count=0
		state.dynamic_contacts={}
		up := state.up
		if character_length_3d(up) < 0.0001 {up={0,1,0}}
		query.up=up
		if state.dashing {state.velocity=state.dash_resume_velocity}
		state.previous_position=position
		was_active:=state.active
		if !state.active {state.height=config.height;state.active=true}
		state.stepped,state.stand_blocked=false,false
		min_up := math.cos(config.max_slope_angle*Radians_Per_Degree)
		query.min_up=min_up
		was_grounded := state.grounded
		carried_support := false

		// Follow the previous contact point, including platform rotation. Sweep
		// the carry so a moving support cannot carry the capsule through a wall.
		if state.grounded && state.support_entity != 0 {
			native,valid := physics_3d_native_body(world,state.support_entity)
			if valid && is_enabled(world,state.support_entity) {
				point := b3.Body_GetWorldPoint(native,character_vec_3d(state.support_local_point))
				current := [3]f32{f32(point.x),f32(point.y),f32(point.z)}
				displacement := current-state.support_world_point
				state.support_velocity = displacement/dt
				position=character_slide_3d(&query,position,displacement,config.radius,state.height)
				carried_support=true
			} else {state.grounded=false;state.support_entity=0;state.support_velocity={}}
		}
		// Feet stay fixed when changing posture. A taller capsule must fit first.
		requested_height := config.crouch_height if state.crouch_requested else config.height
		if requested_height > state.height {
			state.stand_blocked=!character_clearance_3d(world,entity,position,config.radius,requested_height,up)
		}
		if !state.stand_blocked {state.height=requested_height}
		state.crouched=state.height < config.height-0.001

		probe_distance := f32(0.04)
		if was_grounded {probe_distance=max(probe_distance,config.ground_snap_distance)}
		if character_dot_3d(state.velocity,up) <= 0 || state.grounded {
			hit,landing,grounded := character_ground_3d(world,entity,position,config.radius,state.height,probe_distance,min_up,up)
			state.grounded=grounded
			if grounded {
				position=landing
				previous_support,previous_support_velocity:=state.support_entity,state.support_velocity
				character_support_3d(world,&state,hit,position)
				// Ground movement is relative to its support; air movement includes
				// inherited world motion. Convert only when changing that frame.
				if !was_grounded && was_active {state.velocity-=state.support_velocity}
				else if was_grounded && previous_support!=state.support_entity {state.velocity+=previous_support_velocity-state.support_velocity}
			}
		} else {state.grounded=false}
		if was_grounded && !state.grounded {
			state.velocity+=state.support_velocity
			state.inherited_velocity=state.support_velocity
		}
		if state.grounded {
			state.coyote_remaining=config.coyote_time
			state.inherited_velocity=state.support_velocity
		} else {state.coyote_remaining=max(0,state.coyote_remaining-dt)}
		if state.jump_requested {state.jump_buffer_remaining=config.jump_buffer_time+dt}
		else {state.jump_buffer_remaining=max(0,state.jump_buffer_remaining-dt)}
		state.jump_requested=false

		speed := config.move_speed
		if state.crouched {speed=config.crouch_speed}
		else if state.sprint_requested {speed*=config.sprint_multiplier}
		desired := [3]f32{state.move[0]*speed,0,state.move[1]*speed}
		if state.use_world_move {desired=state.world_move*speed}
		desired-=up*character_dot_3d(desired,up)
		horizontal := state.velocity-up*character_dot_3d(state.velocity,up)
		moving_on_ground:=state.grounded
		current:=horizontal
		acceleration := config.air_acceleration
		if state.grounded {
			// The previous grounded velocity already includes the slope's rise.
			// Preserve that magnitude instead of losing it by flattening every
			// tick. A fresh landing discards falling speed before ground movement.
			current_speed:=character_length_3d(state.velocity) if was_grounded else character_length_3d(horizontal)
			current=character_ground_velocity_3d(horizontal,state.ground_normal,up,current_speed)
			desired=character_ground_velocity_3d(desired,state.ground_normal,up,character_length_3d(desired))
			acceleration=config.acceleration
			desired_speed := character_length_3d(desired)
			if desired_speed < 0.0001 || (state.navigation_braking &&
				desired_speed < character_length_3d(current) && character_dot_3d(current,desired) > 0) {
				acceleration=config.braking
			}
		} else {
			desired+=state.inherited_velocity-up*character_dot_3d(state.inherited_velocity,up)
		}
		current=character_approach_3d(current,desired,acceleration*dt)
		if state.grounded {
			state.velocity=current
			state.jump_cut_available=false
		} else {
			state.velocity=current+up*character_dot_3d(state.velocity,up)
			vertical:=character_dot_3d(state.velocity,up)
			state.velocity+=up*(max(-config.max_fall_speed,vertical-config.gravity*dt)-vertical)
		}

		jumped := false
		if state.jump_buffer_remaining > 0 && (state.grounded || state.coyote_remaining > 0) {
			if state.grounded {
				state.velocity+=state.support_velocity-up*character_dot_3d(state.support_velocity,up)
			}
			state.velocity+=up*(config.jump_speed+character_dot_3d(state.inherited_velocity-state.velocity,up))
			state.grounded=false
			state.support_entity=0
			state.coyote_remaining,state.jump_buffer_remaining=0,0
			state.jump_cut_available=true
			jumped=true
		}
		if state.jump_cut_available && (state.jump_release_requested || (jumped && state.jump_buffer_released)) {
			relative_up := character_dot_3d(state.velocity-state.inherited_velocity,up)
			if relative_up > 0 {state.velocity+=up*(relative_up*(config.jump_cut_multiplier-1))}
			state.jump_cut_available=false
		}
		state.jump_release_requested=false
		ordinary_velocity:=state.velocity
		// Contact-point carry already supplied this step's support displacement.
		// Retain takeoff momentum in state, but do not sweep it twice on the
		// transition step. Following airborne steps integrate it normally.
		takeoff_carry:[3]f32
		if carried_support && !state.grounded {takeoff_carry=state.inherited_velocity}
		dash_time:f32
		if state.dashing {
			dash_time=min(dt,state.dash_remaining)
			state.velocity=character_dash_velocity_3d(&state,ordinary_velocity,up)
		}
		// External motion bypasses input acceleration/braking and never becomes
		// stored momentum. Preserve its surface speed along walkable slopes.
		external_velocity-=up*character_dot_3d(external_velocity,up)
		if state.grounded {
			external_velocity=character_ground_velocity_3d(external_velocity,state.ground_normal,up,character_length_3d(external_velocity))
		}
		// Sweep the burst and any remainder separately. A duration shorter than
		// this step travels only speed*duration, then resumes ordinary movement.
		for slice in 0..<2 {
			slice_time:=dash_time if slice==0 else dt-dash_time
			if slice_time<=0 {continue}
			velocity:=state.velocity if slice==0 else ordinary_velocity
			velocity+=external_velocity-takeoff_carry
			start:=position
			translation:=velocity*slice_time
			position=character_slide_3d(&query,position,translation,config.radius,state.height)
			if state.grounded && !jumped {
				stepped:bool
				position,stepped=character_try_step_3d(&query,start,translation,position,config,state.height,min_up)
				state.stepped=state.stepped || stepped
			}
		}
		// Preserve vertical velocity on slopes but cancel a jump at a ceiling.
		character_collect_planes_3d(&query,position,config.radius,state.height)
		character_push_3d(&query,position,state.velocity+external_velocity,config.push_force,dt,&state)
		for plane in query.planes {
			if plane.plane.offset < -0.01 {continue}
			normal:=character_array_3d(plane.plane.normal)
			if character_dot_3d(normal,up) < -0.1 && character_dot_3d(state.velocity,up) > 0 {
				state.velocity-=up*character_dot_3d(state.velocity,up)
				ordinary_velocity-=up*max(0,character_dot_3d(ordinary_velocity,up))
			}
		}
		if !jumped && (state.grounded || character_dot_3d(state.velocity,up) <= 0) {
			distance := f32(0.04)
			if state.grounded {distance=max(distance,config.ground_snap_distance)}
			hit,landing,grounded:=character_ground_3d(world,entity,position,config.radius,state.height,distance,min_up,up)
			if grounded {
				position=landing
				previous_support,previous_support_velocity:=state.support_entity,state.support_velocity
				character_support_3d(world,&state,hit,position)
				if !moving_on_ground && was_active {
					state.velocity-=state.support_velocity
					ordinary_velocity-=state.support_velocity
				} else if moving_on_ground && previous_support!=state.support_entity {
					state.velocity+=previous_support_velocity-state.support_velocity
					ordinary_velocity+=previous_support_velocity-state.support_velocity
				}
				surface_speed:=character_length_3d(state.velocity) if moving_on_ground else
					character_length_3d(state.velocity-up*character_dot_3d(state.velocity,up))
				state.velocity=character_ground_velocity_3d(state.velocity,hit.normal,up,surface_speed)
				ordinary_speed:=character_length_3d(ordinary_velocity) if moving_on_ground else
					character_length_3d(ordinary_velocity-up*character_dot_3d(ordinary_velocity,up))
				ordinary_velocity=character_ground_velocity_3d(ordinary_velocity,hit.normal,up,ordinary_speed)
				state.inherited_velocity={}
			} else if state.grounded {
				state.velocity+=state.support_velocity
				ordinary_velocity+=state.support_velocity
				state.inherited_velocity=state.support_velocity
			}
			state.grounded=grounded
		}
		if !state.grounded {state.support_entity=0;state.ground_normal={}}
		// The final snap can land on a different support from the initial probe.
		for contact,i in state.dynamic_contacts[:state.dynamic_contact_count] {
			if contact.entity != state.support_entity {continue}
			state.dynamic_contact_count-=1
			copy(state.dynamic_contacts[i:],state.dynamic_contacts[i+1:state.dynamic_contact_count+1])
			state.dynamic_contacts[state.dynamic_contact_count]={}
			break
		}
		if state.dashing {
			state.dash_remaining=max(0,state.dash_remaining-dt)
			state.dash_resume_velocity=ordinary_velocity
			if state.dash_remaining<=0.000001 {
				state.velocity=ordinary_velocity
				character_dash_clear_3d(&state)
			}
		}
		pose.position=position
		// Simulation writes bypass authored teleport/reset notifications.
		if world.transforms[entity] != pose {record_component_change(world,entity,"Transform",.Changed)}
		world.transforms[entity]=pose
		world.character_controller_states_3d[entity]=state
	}
}
