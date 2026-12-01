package r3d_bridge

import "core:testing"
import "rune:assets"
import "rune:ecs"
import r3d "r3d:r3d"

@(test)
mesh_color_overlay_preserves_opaque_material_and_composes_after_override :: proc(t: ^testing.T) {
	ctx := new(Context)
	ctx.r3d_materials = make(map[string]R3D_Material_Asset)
	defer {delete(ctx.r3d_materials); free(ctx)}
	path :: "shared.material.json"
	base := r3d.Material{
		albedo = {color={30,40,90,255}, texture={id=4}},
		emission = {color={120,100,30,77}, energy=1.6, texture={id=7}},
		orm = {roughness=0.8},
		alphaCutoff = 0.01,
		transparencyMode = .DISABLED,
		blendMode = .MIX,
	}
	ctx.r3d_materials[path] = {material=base, authored=true}
	mesh := ecs.MeshRenderer{primitive="cube", material=path, color_overlay={210,10,60,85}}
	wanted := base
	wanted.albedo.color = {90,30,80,255}
	wanted.emission.color = {150,70,40,77}
	testing.expect(t, mesh_renderer_material(ctx,nil,mesh)==wanted, "the overlay strength blends RGB without changing opacity or render state")

	mesh.color = {30,40,90,111}
	mesh.override_material_color = true
	wanted.albedo.color = {90,30,80,111}
	wanted.emission.color = {90,30,80,111}
	wanted.transparencyMode = .ALPHA
	wanted.alphaCutoff = 0
	testing.expect(t, mesh_renderer_material(ctx,nil,mesh)==wanted, "the overlay acts on primitive override colors and keeps their alpha")

	mesh.override_material_color = false
	mesh.color_overlay.a = 0
	testing.expect(t, mesh_renderer_material(ctx,nil,mesh)==base && ctx.r3d_materials[path].material==base, "zero overlay restores the unchanged shared material")
}

@(test)
model_color_overlay_blends_each_resolved_material_slot :: proc(t: ^testing.T) {
	ctx := new(Context)
	ctx.r3d_materials = make(map[string]R3D_Material_Asset)
	defer {delete(ctx.r3d_materials); free(ctx)}
	manager := assets.Asset_Manager{material_previews=make(map[string]assets.Material_Data)}
	defer delete(manager.material_previews)
	wide_path :: "shared.material.json"
	slot_path :: "slot.material.json"
	manager.material_previews[wide_path] = {}
	manager.material_previews[slot_path] = {}
	wide := r3d.Material{
		albedo={color={30,40,90,255}, texture={id=4}},
		emission={color={120,100,30,77}, energy=1.6},
		normal={texture={id=9}},
	}
	slot := r3d.Material{
		albedo={color={90,100,0,111}},
		emission={color={15,25,0,88}, energy=3.2},
		transparencyMode=.PREPASS,
		blendMode=.ADDITIVE,
	}
	ctx.r3d_materials[wide_path] = {material=wide, authored=true, source_manager=&manager}
	ctx.r3d_materials[slot_path] = {material=slot, authored=true, source_manager=&manager}

	materials: [2]r3d.Material
	model := r3d.Model{materialCount=2, materials=raw_data(materials[:])}
	renderer := ecs.ModelRenderer{material=wide_path, materials=make(map[i32]string), color_overlay={210,10,60,85}}
	defer delete(renderer.materials)
	renderer.materials[1] = slot_path
	apply_model_materials(ctx,&manager,&model,renderer)

	expected_wide, expected_slot := wide, slot
	expected_wide.albedo.color = {90,30,80,255}
	expected_wide.emission.color = {150,70,40,77}
	expected_slot.albedo.color = {130,70,20,111}
	expected_slot.emission.color = {80,20,20,88}
	testing.expect(t, materials[0]==expected_wide && materials[1]==expected_slot, "model-wide and slot overrides keep their separate color and rendering properties")
	renderer.color_overlay.a = 0
	apply_model_materials(ctx,&manager,&model,renderer)
	testing.expect(t, materials[0]==wide && materials[1]==slot, "another model draw with zero strength uses the shared colors")
}

@(test)
color_overlay_changes_invalidate_instanced_props :: proc(t: ^testing.T) {
	w := ecs.init(); defer ecs.destroy(&w)
	r := ecs.init_registry(); defer ecs.destroy_registry(&r)
	assert(ecs.register_builtin_components(&r))
	ctx := new(Context); defer {release_render_cache(ctx); free(ctx)}
	cube, model := ecs.create_entity(&w), ecs.create_entity(&w)
	mesh_renderer := ecs.MeshRenderer{primitive="cube"}
	model_renderer := ecs.ModelRenderer{model="prop.obj"}
	assert(ecs.add(&w,&r,cube,ecs.default_transform()) && ecs.add(&w,&r,cube,mesh_renderer))
	assert(ecs.add(&w,&r,model,ecs.default_transform()) && ecs.add(&w,&r,model,model_renderer))
	prepare_render_cache(ctx,&w)
	testing.expect(t, prepare_prop_sources(ctx,&w,nil))
	ctx.frame_stats = {}
	testing.expect(t, !prepare_prop_sources(ctx,&w,nil))
	mesh_renderer.color_overlay = {255,30,20,100}
	assert(ecs.set_mesh_renderer(&w,cube,mesh_renderer))
	testing.expect(t, prepare_prop_sources(ctx,&w,nil) && !prepare_prop_sources(ctx,&w,nil))
	model_renderer.color_overlay = {255,80,20,100}
	assert(ecs.set_model_renderer(&w,model,model_renderer))
	testing.expect(t, prepare_prop_sources(ctx,&w,nil) && !prepare_prop_sources(ctx,&w,nil))
}
