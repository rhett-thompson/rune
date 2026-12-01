package ecs

import "core:math"
import "core:testing"

@(test)
character_controller_3d_path_checks_the_whole_capsule_and_both_endpoints :: proc(t: ^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	w:=init(); defer destroy(&w)
	r:=init_registry(); defer destroy_registry(&r); assert(register_builtin_components(&r))
	start:=[3]f32{-3,Character_Skin_3D,0}
	destination:=[3]f32{3,Character_Skin_3D,0}
	actor:=dash_test_actor_3d(&w,&r,start)
	dash_test_box_3d(&w,&r,{-4,-0.5,0},{4,1,8})
	dash_test_box_3d(&w,&r,{4,-0.5,0},{4,1,8})
	sensor:=create_entity(&w)
	assert(add(&w,&r,sensor,Transform{position={0,1,0},scale={1,1,1}}))
	assert(add(&w,&r,sensor,BoxCollider{size={0.1,2,2},is_static=true,is_sensor=true}))

	before:=w.transforms[actor]
	accumulator:=w.physics_3d_accumulator
	testing.expect(t,character_controller_3d_path_clear(&w,actor,start,destination),
		"Parallel ground contact, a gap, and a sensor leave the route clear")
	testing.expect(t,character_controller_3d_path_clear(&w,actor,start,start),"A clear zero-length route is valid")

	obstacle:=dash_test_box_3d(&w,&r,{0,1,0.45},{0.08,2,0.4})
	testing.expect(t,!character_controller_3d_path_clear(&w,actor,start,destination),
		"A thin obstruction off the centreline still catches the capsule")
	assert(set_entity_layer_mask(&w,obstacle,2))
	testing.expect(t,character_controller_3d_path_clear(&w,actor,start,destination),"An excluded layer leaves the route clear")
	assert(set_entity_layer_mask(&w,obstacle,Default_Layer_Mask))
	pose:=w.transforms[obstacle]
	pose.position={3,1,0}; assert(set_transform(&w,obstacle,pose))
	testing.expect(t,!character_controller_3d_path_clear(&w,actor,start,destination) &&
		!character_controller_3d_path_clear(&w,actor,destination,start) &&
		!character_controller_3d_path_clear(&w,actor,destination,destination),
		"A moved solid makes the destination, initial position, and zero-length route fail clearance")
	testing.expect(t,w.transforms[actor]==before && w.physics_3d_accumulator==accumulator &&
		!w.character_controller_states_3d[actor].active,"The query leaves actor and simulation state intact")
	testing.expect(t,!character_controller_3d_path_clear(nil,actor,start,destination) &&
		!character_controller_3d_path_clear(&w,0,start,destination) &&
		!character_controller_3d_path_clear(&w,actor,start,{math.inf_f32(1),0,0}))
}

@(test)
character_controller_3d_path_uses_standing_clearance_by_default_and_the_motor_gravity_frame :: proc(t: ^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	w:=init(); defer destroy(&w)
	r:=init_registry(); defer destroy_registry(&r); assert(register_builtin_components(&r))
	dash_test_box_3d(&w,&r,{0,-0.5,0},{12,1,8})
	dash_test_box_3d(&w,&r,{0,1.45,0},{1,0.4,2})
	actor:=dash_test_actor_3d(&w,&r,{-2,Character_Skin_3D,0})
	assert(character_controller_3d_crouch(&w,actor,true))
	assert(character_controller_3d_step(&w,actor,Physics3D_Fixed_Delta))
	start:=w.transforms[actor].position
	destination:=start+[3]f32{4,0,0}
	testing.expect(t,!character_controller_3d_path_clear(&w,actor,start,destination) &&
		character_controller_3d_path_clear(&w,actor,start,destination,standing=false),
		"The taller standing capsule hits a low beam that the current crouched capsule clears")

	dash_test_box_3d(&w,&r,{0,4,1.4},{0.1,1,0.2})
	start={-2,4,0}; destination={2,4,0}
	testing.expect(t,character_controller_3d_path_clear(&w,actor,start,destination))
	assert(character_controller_3d_move_on_plane(&w,actor,{},{0,0,1}))
	testing.expect(t,!character_controller_3d_path_clear(&w,actor,start,destination),
		"The capsule checks the full standing height along the motor's local up")
}
