package r3d_bridge

import "core:testing"
import "rune:assets"
import "rune:ecs"
import r3d "r3d:r3d"
import rl "vendor:raylib"

@(test)
model_mesh_defaults_preserve_imported_slots_and_component_precedence :: proc(t: ^testing.T) {
	ctx := new(Context)
	ctx.r3d_materials = make(map[string]R3D_Material_Asset)
	defer {delete(ctx.r3d_materials); free(ctx)}
	manager := assets.Asset_Manager{
		material_previews=make(map[string]assets.Material_Data),
		model_materials=make(map[string]assets.Model_Materials_Asset),
		retained_paths=make(map[string]string),
		diagnostics=assets.init_diagnostic_log(),
	}
	defer {
		delete(manager.material_previews)
		delete(manager.model_materials)
		for path in manager.retained_paths {delete(path)}
		delete(manager.retained_paths)
		assets.destroy_diagnostic_log(&manager.diagnostics)
	}
	paths := [5]string{"base.material.json","first.material.json","second.material.json","wide.material.json","slot.material.json"}
	colors := [5]rl.Color{{40,20,10,255},{20,80,30,255},{40,60,110,255},{90,80,70,255},{120,90,50,255}}
	expected: [5]r3d.Material
	for path,index in paths {
		manager.material_previews[path] = {}
		expected[index] = r3d.GetDefaultMaterial()
		expected[index].albedo.color = colors[index]
		ctx.r3d_materials[path] = {material=expected[index],authored=true,source_manager=&manager}
	}
	slot_defaults := make(map[i32]string)
	mesh_defaults := make(map[i32]string)
	defer {delete(slot_defaults); delete(mesh_defaults)}
	slot_defaults[0],slot_defaults[1] = paths[0],paths[0]
	mesh_defaults[0],mesh_defaults[1] = paths[1],paths[2]
	manager.model_materials["model.glb"] = {materials=slot_defaults,meshes=mesh_defaults}
	native_materials: [2]r3d.Material
	native_indices := [3]i32{1,1,0}
	model := r3d.Model{materials=raw_data(native_materials[:]),materialCount=2,meshCount=3,meshMaterials=raw_data(native_indices[:])}
	renderer := ecs.ModelRenderer{model="model.glb",tint={255,255,255,255},materials=make(map[i32]string)}
	defer delete(renderer.materials)

	{
		view := resolve_model_material_view(ctx,&manager,&model,renderer,true)
		defer release_model_material_view(view)
		testing.expect(t,view.model.materialCount==3 && view.model.meshMaterials[0]==0 && view.model.meshMaterials[1]==1)
		testing.expect(t,view.model.materials[0]==expected[1] && view.model.materials[1]==expected[2] && view.model.materials[2]==expected[0],
			"meshes sharing an imported slot can receive distinct asset defaults")
	}
	legacy_apply: proc(^Context,^assets.Asset_Manager,^r3d.Model,ecs.ModelRenderer) = apply_model_materials
	legacy_apply(ctx,&manager,&model,renderer)
	testing.expect(t,native_materials[0]==expected[0] && native_materials[1]==expected[0] && model.materialCount==2,
		"the public slot-only material procedure keeps its existing signature and behavior")
	renderer.material = paths[3]
	renderer.materials[1] = paths[4]
	renderer.color_overlay = {210,30,60,80}
	{
		view := resolve_model_material_view(ctx,&manager,&model,renderer,true)
		defer release_model_material_view(view)
		slot := apply_material_color_overlay(expected[4],renderer.color_overlay)
		wide := apply_material_color_overlay(expected[3],renderer.color_overlay)
		testing.expect(t,view.model.materials[0]==slot && view.model.materials[1]==slot && view.model.materials[2]==wide,
			"component overrides address original imported slots before the color overlay")
	}
	renderer.material = "missing-model-mesh-default-test.material.json"
	renderer.materials[1] = renderer.material
	renderer.color_overlay = {}
	{
		view := resolve_model_material_view(ctx,&manager,&model,renderer,true)
		defer release_model_material_view(view)
		testing.expect(t,view.model.materials[0]==expected[1] && view.model.materials[1]==expected[2] && view.model.materials[2]==expected[0],
			"unavailable component paths retain each mesh's asset defaults")
	}
	testing.expect(t,model.materialCount==2 && model.materials==raw_data(native_materials[:]) &&
		model.meshMaterials==raw_data(native_indices[:]) && native_indices==[3]i32{1,1,0},
		"temporary draw views leave the native arrays and slot mapping intact")
	manager.model_materials["model.glb"] = {}
	renderer.material = ""
	clear(&renderer.materials)
	{
		view := resolve_model_material_view(ctx,&manager,&model,renderer,true)
		defer release_model_material_view(view)
		testing.expect(t,view.materials==nil && view.mesh_materials==nil && view.model.materialCount==2,
			"models without mesh defaults retain their imported material layout")
	}
}
