package ecs

import "rune:geometry"
import b3 "vendor:box3d"

// Runtime-only geometry. World owns CPU/native resources; the rendering bridge
// owns its GPU copy. Removing the entity or replacing the World releases both.
Static_Mesh :: struct {
	data: geometry.Mesh,
	mesh: ^b3.MeshData,
	query_mesh: ^b3.MeshData, // Lazy BVH of visible triangles; never installs collision.
	revision: u64,
	opacity: f32,
	collision_only: bool, // Box3D owns the only geometry. No render or picking data.
	occlusion_excluded: bool, // Bypass the renderer's CPU occlusion pass.
	body_transform: Transform,
	body_layers: u64,
}

// Optional collision geometry lets callers simplify physics independently of
// visible detail. collidable=false installs only render data (e.g. surface paint).
// occlusion=false keeps the mesh out of CPU occlusion. Both inputs remain
// caller-owned; invalid replacements are atomic.
set_static_mesh :: proc(world: ^World, entity: Entity, data: geometry.Mesh, collision: ^geometry.Mesh = nil, collidable := true, occlusion := true) -> bool {
	return install_static_mesh(world, entity, data, collision, collidable, occlusion, .Copy)
}

// Install a native collider without a CPU render copy, draw or GPU upload.
// The caller retains the input mesh. This replaces any prior static mesh.
set_static_collision_mesh :: proc(world: ^World, entity: Entity, collision: geometry.Mesh) -> bool {
	return install_static_mesh(world, entity, collision, nil, true, false, .Collision_Only)
}

// Move independently owned, persistent vertex/index/UV buffers into the World.
// Success zeros data; failure leaves it and the installed mesh unchanged.
// Collision remains caller-owned and is copied by Box3D, including when it is data.
set_static_mesh_owned :: proc(world: ^World, entity: Entity, data: ^geometry.Mesh, collision: ^geometry.Mesh = nil, collidable := true, occlusion := true) -> bool {
	if world == nil || data == nil {return false}
	// Reject borrowed installed buffers before removal can invalidate them.
	for _, state in world.static_meshes {
		if raw_data(state.data.vertices) == raw_data(data.vertices) ||
		   raw_data(state.data.indices) == raw_data(data.indices) ||
		   (raw_data(data.uvs) != nil && raw_data(state.data.uvs) == raw_data(data.uvs)) {return false}
	}
	if !install_static_mesh(world, entity, data^, collision, collidable, occlusion, .Transfer) {return false}
	data^ = {}
	return true
}

@(private)
Static_Mesh_Storage :: enum {Copy, Transfer, Collision_Only}

@(private)
install_static_mesh :: proc(world: ^World, entity: Entity, data: geometry.Mesh, collision: ^geometry.Mesh, collidable, occlusion: bool, storage: Static_Mesh_Storage) -> bool {
	if world == nil {return false}
	if !is_alive(world,entity) || !geometry.valid(data) {return false}
	if !collidable && collision!=nil {return false}
	shape_data:=data
	if collision!=nil {if !geometry.valid(collision^) {return false}; shape_data=collision^}
	if _,ok := terrain_transform(world,entity); !ok {return false}
	for name in ([6]string{"Terrain","RigidBody3D","BoxCollider","SphereCollider","CharacterController3D","CharacterController"}) {
		if has_component_data(world,entity,name) {return false}
	}
	mesh: ^b3.MeshData
	if collidable {
		// Weld positions before identifying collision edges, independently of the
		// split render normals/colors. Box3D copies input buffers in CreateMesh.
		vertices := make([dynamic]b3.Vec3)
		defer delete(vertices)
		indices := make([]i32,len(shape_data.indices))
		defer delete(indices)
		lookup := make(map[[3]f32]i32)
		defer delete(lookup)
		for index,i in shape_data.indices {
			p := shape_data.vertices[index].position
			id,found := lookup[p]
			if !found {id=i32(len(vertices)); lookup[p]=id; append(&vertices,b3.Vec3{p[0],p[1],p[2]})}
			indices[i]=id
		}
		mesh = b3.CreateMesh({vertices=raw_data(vertices),indices=raw_data(indices),vertexCount=i32(len(vertices)),triangleCount=i32(len(indices)/3),identifyEdges=true,useMedianSplit=true},nil,0)
		if mesh==nil {return false}
	}
	copy_data: geometry.Mesh
	switch storage {
	case .Copy:
		context.allocator = world.static_meshes.allocator
		append(&copy_data.vertices,..data.vertices[:]); append(&copy_data.indices,..data.indices[:])
		if len(data.uvs)>0 {append(&copy_data.uvs,..data.uvs[:])}
	case .Transfer:
		copy_data = data
	case .Collision_Only:
		// The native mesh above has already copied the welded positions and indices.
	}
	remove_static_mesh(world,entity)
	world.static_mesh_revision += 1
	world.static_meshes[entity] = {data=copy_data,mesh=mesh,revision=world.static_mesh_revision,
		opacity=1,occlusion_excluded=!occlusion,collision_only=storage==.Collision_Only}
	if mesh != nil {world.physics_3d.needs_sync = true}
	return true
}

// Runtime draw opacity only: geometry, native collision, and their revisions
// remain unchanged. Installing/replacing a mesh resets opacity to one.
set_static_mesh_opacity :: proc(world: ^World, entity: Entity, opacity: f32) -> bool {
	if world==nil || !is_alive(world,entity) || !(opacity>=0 && opacity<=1) {return false}
	state,found:=world.static_meshes[entity]
	if !found || state.collision_only {return false}
	state.opacity=opacity
	world.static_meshes[entity]=state
	return true
}

remove_static_mesh :: proc(world: ^World, entity: Entity) {
	state,found := world.static_meshes[entity]
	if !found {return}
	if state.mesh != nil {
		physics_3d_remove_entity(world,entity)
		b3.DestroyMesh(state.mesh)
	}
	if state.query_mesh!=nil {b3.DestroyMesh(state.query_mesh)}
	geometry.destroy_mesh(&state.data)
	delete_key(&world.static_meshes,entity)
}

// Borrowed acceleration for visible CPU triangles, independently of any
// simplified collision mesh. Released on replacement or entity/World teardown.
static_mesh_query_acceleration :: proc(world:^World,entity:Entity) -> ^b3.MeshData {
	if world==nil {return nil}
	state,found:=world.static_meshes[entity]
	if !found || state.collision_only {return nil}
	if state.query_mesh!=nil {return state.query_mesh}
	vertices:=make([]b3.Vec3,len(state.data.vertices));defer delete(vertices)
	indices:=make([]i32,len(state.data.indices));defer delete(indices)
	for vertex,i in state.data.vertices {vertices[i]={vertex.position[0],vertex.position[1],vertex.position[2]}}
	for index,i in state.data.indices {indices[i]=i32(index)}
	state.query_mesh=b3.CreateMesh({vertices=raw_data(vertices),vertexCount=i32(len(vertices)),indices=raw_data(indices),triangleCount=i32(len(indices)/3),useMedianSplit=true},nil,0)
	world.static_meshes[entity]=state
	return state.query_mesh
}

destroy_static_meshes :: proc(world: ^World) {
	for entity in world.static_meshes {remove_static_mesh(world,entity)}
	delete(world.static_meshes); world.static_meshes=nil
}

sync_static_mesh_bodies :: proc(world: ^World) {
	for entity,&state in world.static_meshes {
		if state.mesh==nil {continue}
		t,valid := terrain_transform(world,entity)
		if !is_enabled(world,entity) || !valid {physics_3d_remove_entity(world,entity); continue}
		layers,_ := entity_layer_mask(world,entity)
		if _,exists := world.box3d_bodies[entity]; exists {
			if state.body_transform==t && state.body_layers==layers {continue}
			physics_3d_remove_entity(world,entity)
		}
		native := create_box3d_body_id(world,{body_type="static"},t)
		shape := b3.CreateMeshShape(native,create_box3d_shape_def(world,entity,0.8,0,0),state.mesh,{t.scale[0],t.scale[1],t.scale[2]})
		world.physics_3d.shapes[b3.StoreShapeId(shape)]={entity,"StaticMesh"}
		world.box3d_bodies[entity]=native
		state.body_transform=t; state.body_layers=layers
	}
}
