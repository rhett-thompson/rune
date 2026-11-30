package ecs

import "core:testing"

@(test)
physics_3d_hits_report_opted_in_solid_collisions_after_body_type_changes :: proc(t: ^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	r:=init_registry(); defer destroy_registry(&r); assert(register_builtin_components(&r))
	for speed,variant in ([4]f32{6,6,0.5,6}) {
		w:=init(); defer destroy(&w)
		wall:=dash_test_box_3d(&w,&r,{1.16,0,0},{0.2,4,4})
		sensor:=create_entity(&w)
		assert(add(&w,&r,sensor,Transform{position={0.45,0,0},scale={1,1,1}}))
		assert(add(&w,&r,sensor,BoxCollider{size={0.1,4,4},is_static=true,is_sensor=true}))
		body:=create_entity(&w)
		assert(add(&w,&r,body,default_transform()))
		assert(add(&w,&r,body,SphereCollider{radius=0.2}))
		assert(add(&w,&r,body,RigidBody3D{body_type="kinematic"}))
		physics_3d_update(&w,Physics3D_Fixed_Delta)
		assert(set_rigid_body_3d(&w,body,RigidBody3D{body_type="dynamic",velocity={speed,0,0},enable_hit_events=variant!=0}))
		if variant==3 {
			// An opt-in flag on the ECS body also survives native shape rebuilds.
			assert(set_sphere_collider(&w,body,SphereCollider{radius=0.22}))
		}
		wall_began,sensor_began:bool
		hits:=0
		for _ in 0..<150 {
			physics_3d_update(&w,Physics3D_Fixed_Delta)
			for event in physics_3d_events(&w) {
				if event.kind!=.Begin {continue}
				if event.is_sensor && event.a.entity==sensor && event.b.entity==body {sensor_began=true}
				if !event.is_sensor && ((event.a.entity==wall && event.b.entity==body) ||
				   (event.a.entity==body && event.b.entity==wall)) {wall_began=true}
			}
			for hit in physics_3d_hit_events(&w) {
				hits+=1
				sphere_first:=hit.a.entity==body
				sphere,solid:=hit.a,hit.b
				if !sphere_first {sphere,solid=hit.b,hit.a}
				testing.expect(t,sphere==Physics_Shape{body,"SphereCollider"} && solid==Physics_Shape{wall,"BoxCollider"},
					"hit reports name both participating solid shapes")
				testing.expect(t,abs(hit.point[0]-1.06)<0.075 && abs(hit.point[1])<0.01 && abs(hit.point[2])<0.01 &&
					hit.normal[0]*(1 if sphere_first else -1)>0.99 && hit.approach_speed>1,
					"the hit gives its world point, native A-to-B normal, and positive approach speed")
			}
		}
		testing.expect(t,wall_began && sensor_began,"ordinary contact and sensor begins still arrive for all speeds and hit flags")
		testing.expect(t,(hits>0)==(variant==1 || variant==3),"hits require opt-in and a relative speed above the native threshold")
		testing.expect(t,len(physics_3d_hit_events(&w))==0,"the hit stream clears as the body remains against the wall")
	}
}
