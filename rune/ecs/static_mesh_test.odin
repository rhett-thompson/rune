package ecs

import "core:mem"
import "core:testing"
import "rune:geometry"

@(private)
static_mesh_test_triangle :: proc() -> geometry.Mesh {
	mesh: geometry.Mesh
	for point in ([3][3]f32{{0,0,0},{0,0,2},{2,0,0}}) {
		append(&mesh.vertices,geometry.Vertex{position=point,normal={0,1,0},color={255,255,255,255}})
	}
	append(&mesh.indices,0,1,2)
	append(&mesh.uvs,[2]f32{0,0},[2]f32{0,1},[2]f32{1,0})
	return mesh
}

@(test)
static_mesh_uvs_follow_world_copy_and_owned_transfer_lifetimes :: proc(t:^testing.T) {
	frame: mem.Dynamic_Arena
	mem.dynamic_arena_init(&frame); defer mem.dynamic_arena_destroy(&frame)
	w:=init(); defer destroy(&w)
	r:=init_registry(); defer destroy_registry(&r); assert(register_builtin_components(&r))
	entity:=create_entity(&w); assert(add(&w,&r,entity,default_transform()))
	{
		context.allocator=mem.dynamic_arena_allocator(&frame)
		input:=static_mesh_test_triangle()
		assert(set_static_mesh(&w,entity,input,collidable=false))
		input.uvs[2]={2,2}
	}
	copied:=w.static_meshes[entity].data
	if !testing.expect(t,copied.vertices.allocator==context.allocator && copied.indices.allocator==context.allocator &&
		copied.uvs.allocator==context.allocator,"retained geometry belongs to the World") {return}
	mem.dynamic_arena_reset(&frame)
	testing.expect(t,copied.uvs[2]==[2]f32{1,0})
	testing.expect(t,memory_stats(&w).static_mesh_bytes==u64(cap(copied.vertices)*size_of(geometry.Vertex)+
		cap(copied.indices)*size_of(u32)+cap(copied.uvs)*size_of([2]f32)))

	owned:=static_mesh_test_triangle(); defer geometry.destroy_mesh(&owned)
	borrowed:=owned
	borrowed.uvs=copied.uvs
	testing.expect(t,!set_static_mesh_owned(&w,entity,&borrowed,collidable=false),"UV aliases cannot outlive replacement")
	testing.expect(t,raw_data(w.static_meshes[entity].data.uvs)==raw_data(copied.uvs) &&
		raw_data(borrowed.uvs)==raw_data(copied.uvs),"failed replacement leaves both arrays untouched")
	uv_buffer:=raw_data(owned.uvs)
	assert(set_static_mesh_owned(&w,entity,&owned,collidable=false))
	testing.expect(t,raw_data(w.static_meshes[entity].data.uvs)==uv_buffer && raw_data(owned.uvs)==nil)
}

@(test)
static_collision_mesh_replaces_render_data_and_preserves_native_queries :: proc(t:^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	w:=init(); defer destroy(&w)
	r:=init_registry(); defer destroy_registry(&r); assert(register_builtin_components(&r))
	entity:=create_entity(&w); assert(add(&w,&r,entity,default_transform()))
	mesh:=static_mesh_test_triangle(); defer geometry.destroy_mesh(&mesh)
	assert(set_static_mesh(&w,entity,mesh))
	assert(static_mesh_query_acceleration(&w,entity)!=nil)
	assert(set_static_collision_mesh(&w,entity,mesh))
	state:=w.static_meshes[entity]
	testing.expect(t,state.collision_only && state.mesh!=nil && state.query_mesh==nil && memory_stats(&w).static_mesh_bytes==0)
	testing.expect(t,static_mesh_query_acceleration(&w,entity)==nil && !set_static_mesh_opacity(&w,entity,0.5))
	for &v in mesh.vertices {v.position[1]+=5}
	hit,found:=physics_3d_raycast(&w,{0.5,1,0.5},{0,-2,0})
	testing.expect(t,found && hit.entity==entity && hit.component=="StaticMesh","Box3D owns the original collision surface")
	testing.expect(t,!set_static_collision_mesh(&w,entity,{}) && w.static_meshes[entity].mesh==state.mesh)
	assert(set_static_mesh(&w,entity,mesh,collidable=false))
	_,found=physics_3d_raycast(&w,{0.5,1,0.5},{0,-2,0})
	testing.expect(t,!found && !w.static_meshes[entity].collision_only && set_static_mesh_opacity(&w,entity,0.5))
	assert(set_static_collision_mesh(&w,entity,mesh))
	geometry.destroy_mesh(&mesh)
	hit,found=physics_3d_raycast(&w,{0.5,6,0.5},{0,-2,0})
	testing.expect(t,found && hit.entity==entity,"caller input can be freed immediately")
	assert(destroy_entity(&w,entity))
	_,found=physics_3d_raycast(&w,{0.5,6,0.5},{0,-2,0})
	testing.expect(t,!found && len(w.static_meshes)==0)
}
