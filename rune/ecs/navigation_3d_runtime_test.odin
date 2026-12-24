package ecs

import "core:testing"
import "core:encoding/json"
import "core:mem"
import "core:os"
import "core:strings"
import "rune:assets"
import "rune:navigation"

@(test)
runtime_navigation_surface_json_and_source_contract :: proc(t:^testing.T) {
	for text in ([]string{`{"runtime":true}`,`{"runtime":true,"asset":""}`,`{"asset":"level.navmesh.json"}`}) {
		value:json.Value
		assert(json.unmarshal(transmute([]u8)text,&value,allocator=context.temp_allocator)==nil)
		_,valid:=nav_component_3d_from_json(value,NavMesh3D)
		testing.expect(t,valid,text)
	}
	for text in ([]string{`{}`,`{"runtime":false}`,`{"runtime":true,"asset":"level.navmesh.json"}`,`{"runtime":"true"}`}) {
		value:json.Value
		assert(json.unmarshal(transmute([]u8)text,&value,allocator=context.temp_allocator)==nil)
		_,valid:=nav_component_3d_from_json(value,NavMesh3D)
		testing.expect(t,!valid,text)
	}
}

@(test)
runtime_navigation_surface_borrows_geometry_and_leaves_owner_alive :: proc(t:^testing.T) {
	lock_native_physics_test();defer unlock_native_physics_test()
	w:=init();defer destroy(&w)
	r:=init_registry();defer destroy_registry(&r)
	assert(register_builtin_components(&r))
	// Stack storage makes accidental ownership transfer/freeing fail immediately.
	vertices:=[3][3]f32{{0,0,0},{0,0,4},{4,0,0}}
	triangles:=[1]navigation.Triangle_3D{{vertices={0,1,2},neighbors={-1,-1,-1},normal={0,1,0},center={4.0/3,0,4.0/3}}}
	mesh:=navigation.Mesh_3D{vertices=vertices[:],triangles=triangles[:],agent_height=2}
	e:=create_entity(&w)
	assert(add(&w,&r,e,NavMesh3D{runtime=true}))
	_,ready:=navigation_mesh_3d(&w,e)
	testing.expect(t,!ready,"a runtime component is unavailable until bound")
	testing.expect(t,set_navigation_mesh_3d(&w,e,mesh))
	bound,found:=navigation_mesh_3d(&w,e)
	testing.expect(t,found && raw_data(bound.vertices)==raw_data(mesh.vertices) && raw_data(bound.triangles)==raw_data(mesh.triangles),
		"binding retains the same geometry without copying")
	options:=navigation.Path_Options_3D{radius=0.2,height=1,max_slope=30,max_projection=1}
	testing.expect(t,prepare_navigation_path_3d(&w,e,{1,0,1},options) && w.navigation_3d.meshes[e].clearance_preparation_count==1,
		"preparation also borrows stack-backed arrays without transferring ownership")
	revision,revision_ready:=navigation_mesh_revision_3d(&w,e)
	testing.expect(t,revision_ready && revision>0)
	sync_navigation_3d(&w,nil)
	testing.expect(t,w.navigation_3d.meshes[e].revision==revision,"asset sync leaves runtime bindings alone")
	testing.expect(t,set_navigation_triangle_blocked_3d(&w,e,0,true))
	blocked_revision,blocked_ready:=navigation_mesh_revision_3d(&w,e)
	testing.expect(t,triangles[0].blocked && blocked_ready && blocked_revision>revision,"blocking affects owner flags and invalidates routes")
	testing.expect(t,w.navigation_3d.meshes[e].clearance_preparation_count==0,"blocking clears stack-backed preparation without freeing its geometry")
	assert(clear_navigation_mesh_3d(&w,e))
	_,ready=navigation_mesh_3d(&w,e)
	testing.expect(t,!ready && vertices[2]==([3]f32{4,0,0}) && triangles[0].blocked,"clear removes only the borrowed binding")
	cleared_revision,cleared_ready:=navigation_mesh_revision_3d(&w,e)
	testing.expect(t,!cleared_ready && cleared_revision==0,"unbound surfaces have no usable revision")
	assert(set_navigation_mesh_3d(&w,e,mesh))
	rebound_revision,rebound_ready:=navigation_mesh_revision_3d(&w,e)
	testing.expect(t,rebound_ready && rebound_revision>blocked_revision,"replacement exposes a new revision")
	assert(remove_component(&w,e,"NavMesh3D"))
	testing.expect(t,len(w.navigation_3d.meshes)==0 && triangles[0].blocked,"component removal does not free owner arrays")
	assert(add(&w,&r,e,NavMesh3D{runtime=true}))
	assert(set_navigation_mesh_3d(&w,e,mesh))
	// The deferred world destruction must also leave borrowed stack arrays alone.
}

@(test)
navigation_first_target_survives_frame_allocator_reset :: proc(t: ^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	mesh, error := navigation.build_mesh_3d({version=1, agent_height=2,
		vertices=[][3]f32{{0,0,0},{0,0,4},{4,0,0}}, triangles=[][3]i32{{0,1,2}}})
	assert(error == "")
	defer navigation.destroy_mesh_3d(&mesh)
	registry := init_registry(); defer destroy_registry(&registry)
	assert(register_builtin_components(&registry))
	for target_first in ([2]bool{false, true}) {
		frame: mem.Dynamic_Arena
		mem.dynamic_arena_init(&frame); defer mem.dynamic_arena_destroy(&frame)
		w := init(); defer destroy(&w)
		surface := create_entity(&w)
		assert(set_entity_metadata(&w, surface, "surface", "", "", Default_Layer_Mask))
		assert(add(&w, &registry, surface, NavMesh3D{runtime=true}))
		agent := create_entity(&w)
		pose := default_transform(); pose.position = {0.5,0,0.5}
		config := default_nav_agent_3d(); config.mesh = {id="surface"}; config.radius = 0
		assert(add(&w, &registry, agent, pose))
		assert(add(&w, &registry, agent, config))

		if !target_first {assert(set_navigation_mesh_3d(&w, surface, mesh))}
		context.temp_allocator = mem.dynamic_arena_allocator(&frame)
		{
			context.allocator = context.temp_allocator
			// Explicit initialization must also preserve still-empty maps.
			if target_first {ensure_navigation_3d(&w)}
			assert(set_navigation_target_3d(&w, agent, {2,0,0.5}))
			if target_first {assert(set_navigation_mesh_3d(&w, surface, mesh))}
		}
		// Do not invalidate a live map if a regression captured frame memory.
		if !testing.expect(t, w.navigation_3d.agents.allocator == context.allocator &&
			w.navigation_3d.meshes.allocator == context.allocator, "both maps use the World allocator in either binding order") {continue}
		for _ in 0..<12 {
			mem.dynamic_arena_reset(&frame)
			update_navigation_3d(&w, 0.1)
		}
		state, ok := get_navigation_state_3d(&w, agent)
		testing.expect(t, ok && state.has_target && state.status == .Arrived && len(w.navigation_3d.agents) == 1,
			"the first target survives reuse of the frame arena for navigation scratch")
	}
}

@(test)
navigation_asset_sync_keeps_manager_and_world_allocations_separate :: proc(t: ^testing.T) {
	lock_native_physics_test(); defer unlock_native_physics_test()
	file, err := os.create_temp_file("", "rune-nav-*.navmesh.json")
	if !testing.expect(t, err == nil) {return}
	path := strings.clone(os.name(file), context.temp_allocator)
	assert(os.close(file) == nil)
	defer os.remove(path)
	assert(os.write_entire_file(path, `{"version":1,"agent_radius":0,"agent_height":2,
		"vertices":[[0,0,0],[0,0,4],[4,0,0]],"triangles":[[0,1,2]]}`) == nil)

	cache, scene: mem.Tracking_Allocator
	mem.tracking_allocator_init(&cache, context.allocator); defer mem.tracking_allocator_destroy(&cache)
	mem.tracking_allocator_init(&scene, context.allocator); defer mem.tracking_allocator_destroy(&scene)
	frame: mem.Dynamic_Arena
	mem.dynamic_arena_init(&frame); defer mem.dynamic_arena_destroy(&frame)
	registry := init_registry(); defer destroy_registry(&registry)
	assert(register_builtin_components(&registry))
	{
		manager := assets.Asset_Manager{retained_paths=make(map[string]string, mem.tracking_allocator(&cache))}
		context.allocator = mem.tracking_allocator(&scene)
		w := init(); defer destroy(&w)
		entity := create_entity(&w)
		assert(add(&w, &registry, entity, NavMesh3D{asset=path}))
		context.temp_allocator = mem.dynamic_arena_allocator(&frame)
		context.allocator = context.temp_allocator
		defer assets.shutdown(&manager)
		defer destroy_navigation_3d(&w)
		for revision in 1..=2 {
			if revision == 2 {
				// Force a reload without depending on the filesystem clock.
				for _, &cached in manager.navmeshes {cached.stamp = -2}
				assets.refresh_navmeshes(&manager)
			}
			sync_navigation_3d(&w, &manager)
			asset := manager.navmeshes[path]
			bound := w.navigation_3d.meshes[entity]
			testing.expect(t, manager.navmeshes.allocator == mem.tracking_allocator(&cache) &&
				w.navigation_3d.meshes.allocator == mem.tracking_allocator(&scene))
			testing.expect(t, asset.revision == u64(revision) && bound.asset_revision == asset.revision)
			testing.expect(t, rawptr(raw_data(asset.mesh.vertices)) in cache.allocation_map &&
				rawptr(raw_data(asset.mesh.triangles)) in cache.allocation_map, "the manager retains the source mesh")
			testing.expect(t, rawptr(raw_data(bound.mesh.vertices)) in scene.allocation_map &&
				rawptr(raw_data(bound.mesh.triangles)) in scene.allocation_map &&
				rawptr(raw_data(bound.source)) in scene.allocation_map, "the World owns its independent copy")
			if testing.failed(t) {return}
			mem.dynamic_arena_reset(&frame)
		}
	}
	testing.expect(t, len(cache.allocation_map) == 0 && len(scene.allocation_map) == 0)
}

@(test)
runtime_navigation_rebinding_invalidates_routes_and_preserves_target :: proc(t:^testing.T) {
	lock_native_physics_test();defer unlock_native_physics_test()
	w:=init();defer destroy(&w)
	r:=init_registry();defer destroy_registry(&r)
	assert(register_builtin_components(&r))
	mesh,error:=navigation.build_mesh_3d({version=1,agent_height=2,vertices=[][3]f32{{0,0,0},{0,0,4},{4,0,0}},triangles=[][3]i32{{0,1,2}}})
	assert(error=="")
	defer navigation.destroy_mesh_3d(&mesh)
	e:=create_entity(&w)
	assert(set_entity_metadata(&w,e,"runtime_surface","","",Default_Layer_Mask))
	assert(add(&w,&r,e,NavMesh3D{runtime=true}))
	assert(set_navigation_mesh_3d(&w,e,mesh))
	// Clear before the mesh owner's deferred destruction (the world dies later).
	defer clear_navigation_mesh_3d(&w,e)
	agent:=create_entity(&w)
	pose:=default_transform();pose.position={0.5,0,0.5}
	assert(add(&w,&r,agent,pose))
	config:=default_nav_agent_3d();config.mesh={id="runtime_surface"};config.radius=0;config.height=1;config.repath_interval=60
	assert(add(&w,&r,agent,config))
	assert(set_navigation_target_3d(&w,agent,{2,0,0.5}))
	update_navigation_3d(&w,0.1)
	state,_:=get_navigation_state_3d(&w,agent)
	testing.expect(t,state.status==.Moving && state.path_status==.Complete)
	first_revision:=w.navigation_3d.agents[agent].revision
	assert(clear_navigation_mesh_3d(&w,e))
	update_navigation_3d(&w,0.1)
	state,_=get_navigation_state_3d(&w,agent)
	testing.expect(t,state.status==.Unavailable && state.has_target,"clearing stops agents without discarding destinations")
	assert(set_navigation_mesh_3d(&w,e,mesh))
	assert(set_navigation_triangle_blocked_3d(&w,e,0,true))
	update_navigation_3d(&w,0.1)
	state,_=get_navigation_state_3d(&w,agent)
	testing.expect(t,state.status==.No_Path && w.navigation_3d.agents[agent].revision>first_revision,
		"rebound geometry forces a fresh query before the ordinary repath timer")
	assert(set_navigation_triangle_blocked_3d(&w,e,0,false))
	update_navigation_3d(&w,0.1)
	state,_=get_navigation_state_3d(&w,agent)
	testing.expect(t,state.status==.Moving && state.path_status==.Complete)
	assert(set_enabled(&w,e,false))
	_,ready:=navigation_mesh_3d(&w,e)
	testing.expect(t,!ready,"runtime surfaces respect hierarchy activation")
	_,revision_ready:=navigation_mesh_revision_3d(&w,e)
	testing.expect(t,!revision_ready,"revision readiness matches mesh readiness")
}
