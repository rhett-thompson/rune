package r3d_bridge

import "core:testing"
import "rune:ecs"
import r3d "r3d:r3d"
import rl "vendor:raylib"

@(test)
mesh_renderer_color_override_preserves_shared_material :: proc(t:^testing.T) {
	ctx:=new(Context)
	ctx.r3d_materials=make(map[string]R3D_Material_Asset)
	defer {delete(ctx.r3d_materials); free(ctx)}
	path::"shared.material.json"
	base:=r3d.Material{
		albedo={color={255,215,164,255}},
		emission={color={255,201,139,255},energy=1.6},
		orm={roughness=0.8},
		alphaCutoff=0.01,
		transparencyMode=.DISABLED,
		blendMode=.MIX,
	}
	ctx.r3d_materials[path]={material=base,authored=true}
	mesh:=ecs.MeshRenderer{primitive="cube",material=path,color={114,38,207,1},override_material_color=true}
	tinted:=mesh_renderer_material(ctx,nil,mesh)
	color:=rl.Color{114,38,207,1}
	testing.expect(t,tinted.albedo.color==color && tinted.emission.color==color)
	testing.expect(t,tinted.transparencyMode==.ALPHA && tinted.alphaCutoff==0 && tinted.blendMode==base.blendMode,
		"even the smallest nonzero alpha reaches the standard blend")
	testing.expect(t,tinted.emission.energy==base.emission.energy && tinted.orm.roughness==base.orm.roughness)

	mesh.color={18,101,212,255}
	opaque:=mesh_renderer_material(ctx,nil,mesh)
	testing.expect(t,opaque.albedo.color==rl.Color{18,101,212,255} && opaque.transparencyMode==.DISABLED)
	mesh.override_material_color=false
	testing.expect(t,mesh_renderer_material(ctx,nil,mesh)==base && ctx.r3d_materials[path].material==base,
		"two overridden draws leave the shared material available to ordinary meshes")
	testing.expect(t,ctx.frame_stats.material_cache_hits==3 && len(ctx.r3d_materials)==1)
}

@(test)
mesh_renderer_color_override_invalidates_prop_batches :: proc(t:^testing.T) {
	w:=ecs.init(); defer ecs.destroy(&w)
	r:=ecs.init_registry(); defer ecs.destroy_registry(&r)
	assert(ecs.register_builtin_components(&r))
	ctx:=new(Context); defer {release_render_cache(ctx); free(ctx)}
	e:=ecs.create_entity(&w)
	mesh:=ecs.MeshRenderer{primitive="cube",material="shared.material.json",color={114,38,207,96}}
	assert(ecs.add(&w,&r,e,ecs.default_transform()) && ecs.add(&w,&r,e,mesh))
	prepare_render_cache(ctx,&w)
	testing.expect(t,prepare_prop_sources(ctx,&w,nil))
	ctx.frame_stats={}
	testing.expect(t,!prepare_prop_sources(ctx,&w,nil))
	mesh.override_material_color=true
	assert(ecs.set_mesh_renderer(&w,e,mesh))
	testing.expect(t,prepare_prop_sources(ctx,&w,nil),"opting into the color override invalidates a stationary batch")
	testing.expect(t,!prepare_prop_sources(ctx,&w,nil))
}
