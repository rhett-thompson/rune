package r3d_bridge

import "rune:ecs"
import "rune:assets"
import r3d "r3d:r3d"
import rl "vendor:raylib"

Static_Mesh_Cache :: struct {
	mesh: r3d.Mesh,
	revision: u64,
	pose: ecs.Transform,
	transform: rl.Matrix,
	bounds: rl.BoundingBox,
	pose_cached: bool,
	node_version: u64,
	enabled, valid, shadows: bool,
	occlusion_excluded: bool,
	occlusion_faces: []Occlusion_Face,
	occlusion_world_faces: []Occlusion_World_Face,
	occlusion_world_transform: rl.Matrix,
	occlusion_world_ready: bool,
	occlusion_clip_faces: []Occlusion_Clip_Face,
	occlusion_clip_basis: rl.Matrix,
	occlusion_clip_ready: bool,
	occlusion_faces_ready, occlusion_opaque, occlusion_eligible, occluded: bool,
	occlusion_cull: r3d.CullMode,
}

release_static_meshes :: proc(ctx: ^Context) {
	for _,&cache in ctx.static_meshes {r3d.UnloadMesh(cache.mesh); release_occlusion_faces(&cache)}
	clear(&ctx.static_meshes)
	clear(&ctx.static_nodes)
	for _,group in ctx.static_groups {delete(group.members)}
	clear(&ctx.static_groups)
	ctx.occlusion={}
}

prepare_static_meshes :: proc(ctx: ^Context, world: ^ecs.World) {
	if ctx.static_mesh_generation!=world.generation {release_static_meshes(ctx); ctx.static_mesh_generation=world.generation}
	removed := make([dynamic]ecs.Entity,context.temp_allocator)
	for entity in ctx.static_meshes {
		if state,ok:=world.static_meshes[entity]; !ok || state.collision_only {append(&removed,entity)}
	}
	for entity in removed {
		cache:=ctx.static_meshes[entity]
		r3d.UnloadMesh(cache.mesh); release_occlusion_faces(&cache)
		delete_key(&ctx.static_meshes,entity)
		if !cache.occlusion_excluded {ctx.occlusion.dirty=true}
	}
	for entity,state in world.static_meshes {
		if state.collision_only {continue}
		old,replacing:=ctx.static_meshes[entity]
		if replacing && old.revision==state.revision {continue}
		vertices:=make([]r3d.Vertex,len(state.data.vertices))
		authored:=len(state.data.uvs)>0
		for v,i in state.data.vertices {
			n:=v.normal
			uv,tangent:=static_mesh_projection(v.position,n)
			if authored {uv=state.data.uvs[i]}
			vertices[i]=r3d.MakeVertex(v.position,uv,n,tangent,rl.Color{v.color[0],v.color[1],v.color[2],v.color[3]})
		}
		data:=r3d.MeshData{vertices=raw_data(vertices),indices=raw_data(state.data.indices),
			vertexCount=i32(len(vertices)),indexCount=i32(len(state.data.indices)),
			vertexCapacity=i32(len(vertices)),indexCapacity=i32(len(state.data.indices))}
		// Run on the graphics owner. R3D uses its shared scratch stack to derive
		// tangents and handedness from the packed UVs that the shader receives.
		if authored {r3d.GenMeshDataTangents(&data,.TRIANGLES)}
		mesh:=r3d.LoadMesh(.TRIANGLES,data,nil)
		delete(vertices)
		if !r3d.IsMeshValid(mesh) {continue}
		mesh.shadowCastMode=.ON_DOUBLE_SIDED
		if replacing {r3d.UnloadMesh(old.mesh); release_occlusion_faces(&old)}
		ctx.static_meshes[entity]={mesh=mesh,revision=state.revision,occlusion_excluded=state.occlusion_excluded}
		ctx.frame_stats.static_uploads += 1
		if !state.occlusion_excluded || (replacing && !old.occlusion_excluded) {ctx.occlusion.dirty=true}
	}
}

// Dominant-axis planar UVs keep wall detail from collapsing to a single row.
// Tangent handedness follows the projected V axis on either side of a surface.
static_mesh_projection :: proc(p,n:[3]f32) -> ([2]f32,[4]f32) {
	if abs(n[0])>abs(n[1]) && abs(n[0])>=abs(n[2]) {return {p[2]*0.25,p[1]*0.25},{0,0,1,-1 if n[0]>0 else 1}}
	if abs(n[2])>abs(n[1]) {return {p[0]*0.25,p[1]*0.25},{1,0,0,1 if n[2]>0 else -1}}
	return {p[0]*0.25,p[2]*0.25},{1,0,0,-1 if n[1]>0 else 1}
}

draw_static_meshes :: proc(ctx: ^Context, world: ^ecs.World, manager:^assets.Asset_Manager,camera:rl.Camera3D,prepared:bool=false) {
	ctx.frame_stats.static_meshes = len(ctx.static_meshes)
	if ctx.static_optimizations_disabled {
		for entity,cache in ctx.static_meshes {
			if !ecs.is_enabled(world,entity) {continue}
			pose,valid:=ecs.terrain_transform(world,entity)
			if !valid {continue}
			if !prepared {ctx.frame_stats.static_enabled += 1}
			submit_static_mesh(ctx,world,manager,entity,cache,{},&pose)
		}
		return
	}
	if !prepared {prepare_static_groups(ctx,world)}
	occlusion_started:=rl.GetTime()
	prepare_occlusion(ctx,world,manager,camera)
	ctx.frame_stats.occlusion_cpu_ms=(rl.GetTime()-occlusion_started)*1000
	if ctx.occlusion_enabled {ctx.frame_stats.occlusion_occluders=ctx.occlusion.count}
	frustum:=r3d.GetFrustum()
	for _,group in ctx.static_groups {
		ctx.frame_stats.static_clusters += 1
		outside:=!r3d.FrustumIntersectsBoundingBox(&frustum,group.bounds)
		if outside {ctx.frame_stats.static_clusters_outside_view += 1}
		// Camera-hidden casters may still shadow visible objects. Let R3D
		// test their cluster against each shadow frustum during End().
		if outside && (ctx.shadows_disabled || !group.shadows) {
			ctx.frame_stats.static_meshes_skipped += len(group.members)
			continue
		}
		r3d.BeginCluster(group.bounds)
		for entity in group.members {
			cache:=ctx.static_meshes[entity]
			if outside && !cache.shadows {
				ctx.frame_stats.static_meshes_skipped += 1
				continue
			}
			hidden:=ctx.occlusion_enabled && ctx.occlusion.prepared && cache.occluded
			if hidden {
				ctx.frame_stats.static_meshes_occluded+=1
				ctx.frame_stats.static_scene_triangles_avoided+=int(cache.mesh.indexCount)/3
				if ctx.shadows_disabled || !cache.shadows {ctx.frame_stats.static_meshes_skipped+=1; continue}
				ctx.frame_stats.static_shadow_only+=1
			}
			submit_static_mesh(ctx,world,manager,entity,cache,cache.transform,shadow_only=hidden)
		}
		r3d.EndCluster()
	}
}

// A draw-local material preserves the shared authored asset and GPU mesh.
static_mesh_opacity_material :: proc(base:r3d.Material,opacity:f32) -> r3d.Material {
	material:=base
	if opacity>=1 {return material}
	material.albedo.color.a=u8(f32(base.albedo.color.a)*opacity)
	if material.transparencyMode==.DISABLED {material.transparencyMode=.ALPHA}
	if material.blendMode==.PREMULTIPLIED_ALPHA {
		for i in 0..<3 {material.albedo.color[i]=u8(f32(base.albedo.color[i])*opacity)}
		material.emission.energy*=opacity
	}
	return material
}

submit_static_mesh :: proc(ctx:^Context,world:^ecs.World,manager:^assets.Asset_Manager,entity:ecs.Entity,cache:Static_Mesh_Cache,transform:rl.Matrix,uncached_pose:^ecs.Transform=nil,shadow_only:=false) {
	opacity:=f32(1)
	if state,found:=world.static_meshes[entity]; found {
		if state.collision_only {return}
		opacity=state.opacity
	}
	if opacity<=0 {return}
	material:=r3d.GetDefaultMaterial()
	mesh:=cache.mesh
	if renderer,found:=ecs.get_mesh_renderer(world,entity); found && renderer.primitive=="static" {
		material=mesh_renderer_material(ctx,manager,renderer)
		mesh.shadowCastMode=.ON_DOUBLE_SIDED if renderer.shadows else .DISABLED
	}
	material=static_mesh_opacity_material(material,opacity)
	if shadow_only {mesh.shadowCastMode=.ONLY_DOUBLE_SIDED}
	if uncached_pose!=nil {
		pose:=uncached_pose^
		r3d.DrawMeshEx(mesh,material,pose.position,rotation_quaternion(pose),pose.scale)
	} else {r3d.DrawMeshPro(mesh,material,transform)}
	ctx.frame_stats.static_submitted += 1
	ctx.frame_stats.static_triangles_submitted += int(mesh.indexCount)/3
}
