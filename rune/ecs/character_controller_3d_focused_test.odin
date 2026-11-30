package ecs

import "core:math"
import "core:testing"
import b3 "vendor:box3d"

@(test)
character_controller_3d_focused_step_moves_only_the_selected_capsule :: proc(t:^testing.T) {
	lock_native_physics_test();defer unlock_native_physics_test()
	w:=init();defer destroy(&w)
	r:=init_registry();defer destroy_registry(&r);assert(register_builtin_components(&r))
	dash_test_box_3d(&w,&r,{0,-.5,0},{20,1,20})
	actor:=dash_test_actor_3d(&w,&r,{0,.025,0})
	other:=dash_test_actor_3d(&w,&r,{0,.025,3})
	rigid:=dash_test_box_3d(&w,&r,{-4,1,0},{.5,.5,.5})
	assert(add(&w,&r,rigid,RigidBody3D{body_type="dynamic",gravity_scale=0,velocity={1,0,0}}))
	assert(character_controller_3d_move(&w,actor,{1,0}) && character_controller_3d_move(&w,other,{1,0}))
	other_before:=w.transforms[other]
	rigid_before:=w.transforms[rigid]
	accumulator:=w.physics_3d_accumulator
	for _ in 0..<60 {assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))}
	testing.expect(t,w.transforms[actor].position[0]>3 && w.character_controller_states_3d[actor].grounded,"The selected capsule walks and grounds through the real native solver")
	testing.expect(t,w.transforms[other]==other_before && !w.character_controller_states_3d[other].active,"The other controller keeps its position and unconsumed movement request")
	testing.expect(t,w.transforms[rigid]==rigid_before && w.physics_3d_accumulator==accumulator,"Focused motion does not advance rigid bodies or the world's fixed-step clock")
}

@(test)
character_controller_3d_focused_step_syncs_moved_shapes_and_retains_capsule_collision :: proc(t:^testing.T) {
	lock_native_physics_test();defer unlock_native_physics_test()
	w:=init();defer destroy(&w)
	r:=init_registry();defer destroy_registry(&r);assert(register_builtin_components(&r))
	floor:=dash_test_box_3d(&w,&r,{0,-.5,0},{12,1,12})
	wall:=dash_test_box_3d(&w,&r,{5,1.5,0},{.1,3,12})
	actor:=dash_test_actor_3d(&w,&r,{0,.025,0})
	for _ in 0..<12 {assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))}
	pose:=w.transforms[wall];pose.position[0]=1;assert(set_transform(&w,wall,pose))
	assert(character_controller_3d_move(&w,actor,{1,0}))
	for _ in 0..<60 {assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))}
	state:=w.character_controller_states_3d[actor]
	testing.expect(t,w.transforms[actor].position[0]>.5 && w.transforms[actor].position[0]<.7 && state.support_entity==floor,"Current collider transforms block the swept capsule while the native world remains paused")
	testing.expect(t,state.dynamic_contact_count==0,"a solid static wall is not a dynamic contact")
	// Moving a support is also visible without a native World_Step.
	pose=w.transforms[floor];pose.position[2]=.4;assert(set_transform(&w,floor,pose))
	assert(character_controller_3d_move(&w,actor,{}))
	before:=w.transforms[actor].position
	assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))
	testing.expect(t,abs(w.transforms[actor].position[2]-before[2]-.4)<.001,"The ordinary moving-support contact carries the focused capsule")
	before=w.transforms[actor].position
	for invalid in ([4]f32{0,-1,math.nan_f32(),math.inf_f32(1)}) {
		testing.expect(t,!character_controller_3d_step(&w,actor,invalid) && w.transforms[actor].position==before,"Invalid elapsed time cannot alter the actor or native state")
	}
	testing.expect(t,!character_controller_3d_step(nil,actor,Physics3D_Fixed_Delta) && !character_controller_3d_step(&w,0,Physics3D_Fixed_Delta))
}

@(test)
character_controller_3d_dynamic_contacts_are_step_local_and_do_not_require_push_force :: proc(t:^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	w:=init(); defer destroy(&w)
	r:=init_registry(); defer destroy_registry(&r); assert(register_builtin_components(&r))
	floor:=dash_test_box_3d(&w,&r,{0,-0.5,0},{20,1,20})
	assert(add(&w,&r,floor,RigidBody3D{body_type="dynamic",gravity_scale=0}))
	sensor:=create_entity(&w)
	assert(add(&w,&r,sensor,Transform{position={0.75,0.5,0},scale={1,1,1}}))
	assert(add(&w,&r,sensor,BoxCollider{size={0.2,1,1},is_sensor=true}))
	assert(add(&w,&r,sensor,RigidBody3D{body_type="dynamic",gravity_scale=0}))
	crate:=create_entity(&w)
	assert(add(&w,&r,crate,Transform{position={2,0.5,0},scale={1,1,1}}))
	parts:=[1]BoxCollider_Box{{offset={0,0.65,0},size={1,0.5,1}}}
	assert(add(&w,&r,crate,BoxCollider{size={1,1,1},additional_boxes=parts[:]}))
	body:=RigidBody3D{body_type="dynamic",gravity_scale=0}
	assert(add(&w,&r,crate,body))
	actor:=dash_test_actor_3d(&w,&r,{0,0.025,0})
	config:=default_character_controller_3d(); config.push_force=0
	assert(set_character_controller_3d(&w,actor,config) && character_controller_3d_move(&w,actor,{1,0}))
	state:Character_Controller_State_3D
	for _ in 0..<60 {
		assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))
		state,_=get_character_controller_3d_state(&w,actor)
		if state.dynamic_contact_count>0 {break}
	}
	if !testing.expect(t,state.support_entity==floor && state.dynamic_contact_count==1 && state.dynamic_contacts[0].entity==crate,
		"the dynamic support and sensor are skipped, and both crate shapes share one contact") {return}
	contact:=state.dynamic_contacts[0]
	testing.expect(t,abs(contact.point[0]-1.5)<0.05 && contact.approach_speed>0,"the contact includes its surface point and closing speed")
	native,valid:=physics_3d_native_body(&w,crate); assert(valid)
	testing.expect(t,b3.Body_GetLinearVelocity(native).x==0,"zero push force leaves the native body still")

	// A focused step leaves the crate in place even as its native velocity changes.
	body.velocity={8,0,0}; assert(set_rigid_body_3d(&w,crate,body))
	assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))
	state,_=get_character_controller_3d_state(&w,actor)
	testing.expect(t,state.dynamic_contact_count==0 && state.dynamic_contacts[0].entity==0,
		"each step clears its old contact when the crate is moving away faster than the motor")
	assert(character_controller_3d_teleport(&w,actor,w.transforms[actor].position))
	body.velocity={-8,0,0}; assert(set_rigid_body_3d(&w,crate,body))
	assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))
	state,_=get_character_controller_3d_state(&w,actor)
	testing.expect(t,state.dynamic_contact_count==0,"a moving crate by itself does not make the idle character drive into it")

	body.velocity={}; assert(set_rigid_body_3d(&w,crate,body))
	config.push_force=50
	assert(set_character_controller_3d(&w,actor,config) && character_controller_3d_move(&w,actor,{1,0}))
	assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))
	state,_=get_character_controller_3d_state(&w,actor)
	testing.expect(t,state.dynamic_contact_count==1 && state.dynamic_contacts[0].entity==crate && b3.Body_GetLinearVelocity(native).x>0,
		"ordinary push force still applies a native impulse to the same contact")
}
