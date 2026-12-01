package main

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "rune:assets"
import "rune:ecs"
import bridge "rune:r3d_bridge"
import r3d "r3d:r3d"
import rl "vendor:raylib"

// The first four named placeholders merge into slot zero. The fifth differs
// only in opacity and imports as slot one. Geometry stays identical in both files.
write_model_material_fixture :: proc(path: string, unique_materials: bool = false) {
	Document :: `{
		"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0,1,2,3,4]}],
		"nodes":[{"mesh":0,"translation":[-2,0,0]},{"mesh":1,"translation":[-1,0,0]},
		         {"mesh":2},{"mesh":3,"translation":[1,0,0]},{"mesh":4,"translation":[2,0,0]}],
		"meshes":[
		 {"name":"Mesh_0","primitives":[{"attributes":{"POSITION":0,"TEXCOORD_0":1},"indices":2,"material":0}]},
		 {"name":"Mesh_1","primitives":[{"attributes":{"POSITION":0,"TEXCOORD_0":1},"indices":2,"material":1}]},
		 {"name":"Mesh_2","primitives":[{"attributes":{"POSITION":0,"TEXCOORD_0":1},"indices":2,"material":2}]},
		 {"name":"Mesh_3","primitives":[{"attributes":{"POSITION":0,"TEXCOORD_0":1},"indices":2,"material":3}]},
		 {"name":"Mesh_4","primitives":[{"attributes":{"POSITION":0,"TEXCOORD_0":1},"indices":2,"material":4}]}],
		"materials":[
		 {"name":"Authored_0","pbrMetallicRoughness":{"baseColorFactor":[1,1,1,1],"metallicFactor":0,"roughnessFactor":0.8}},
		 {"name":"Authored_1","pbrMetallicRoughness":{"baseColorFactor":[1,1,1,1],"metallicFactor":0,"roughnessFactor":0.8}},
		 {"name":"Authored_2","pbrMetallicRoughness":{"baseColorFactor":[1,1,1,1],"metallicFactor":0,"roughnessFactor":0.8}},
		 {"name":"Authored_3","pbrMetallicRoughness":{"baseColorFactor":[1,1,1,1],"metallicFactor":0,"roughnessFactor":0.8}},
		 {"name":"Authored_4","alphaMode":"BLEND","pbrMetallicRoughness":{"baseColorFactor":[1,1,1,0.9],"metallicFactor":0,"roughnessFactor":0.8}}],
		"buffers":[{"byteLength":92}],
		"bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":48,"target":34962},
		               {"buffer":0,"byteOffset":48,"byteLength":32,"target":34962},
		               {"buffer":0,"byteOffset":80,"byteLength":12,"target":34963}],
		"accessors":[{"bufferView":0,"componentType":5126,"count":4,"type":"VEC3","min":[-0.4,-0.4,0],"max":[0.4,0.4,0]},
		             {"bufferView":1,"componentType":5126,"count":4,"type":"VEC2"},
		             {"bufferView":2,"componentType":5123,"count":6,"type":"SCALAR"}]
	}`
	document: json.Value
	assert(json.unmarshal(transmute([]u8)string(Document),&document,allocator=context.temp_allocator)==nil)
	if unique_materials {
		for material,index in document.(json.Object)["materials"].(json.Array) {
			pbr := material.(json.Object)["pbrMetallicRoughness"].(json.Object)
			pbr["roughnessFactor"] = json.Float(0.8+f64(index)*0.01)
		}
	}
	encoded,error := json.marshal(document,allocator=context.temp_allocator)
	assert(error==nil)
	json_size := (len(encoded)+3)/4*4
	glb := make([]u8,28+json_size+92)
	defer delete(glb)
	header := [5]u32{0x46546c67,2,u32(len(glb)),u32(json_size),0x4e4f534a}
	copy(glb,mem.slice_to_bytes(header[:]))
	for &byte in glb[20:20+json_size] {byte=32}
	copy(glb[20:],encoded)
	binary_header := [2]u32{92,0x004e4942}
	offset := 20+json_size
	copy(glb[offset:],mem.slice_to_bytes(binary_header[:]))
	positions := [12]f32{-0.4,-0.4,0,0.4,-0.4,0,0.4,0.4,0,-0.4,0.4,0}
	uvs := [8]f32{0,0,1,0,1,1,0,1}
	indices := [6]u16{0,1,2,0,2,3}
	copy(glb[offset+8:],mem.slice_to_bytes(positions[:]))
	copy(glb[offset+56:],mem.slice_to_bytes(uvs[:]))
	copy(glb[offset+88:],mem.slice_to_bytes(indices[:]))
	assert(os.write_entire_file(path,glb)==nil)
}

model_material_pixels :: proc(ctx: ^bridge.Context, world: ^ecs.World, manager: ^assets.Asset_Manager) -> [5]rl.Color {
	sample(ctx,world,manager)
	image := rl.LoadImageFromScreen()
	defer rl.UnloadImage(image)
	camera := rl.Camera3D{position={0,0,7},target={0,0,0},up={0,1,0},fovy=35,projection=.PERSPECTIVE}
	result: [5]rl.Color
	for &pixel,index in result {
		point := rl.GetWorldToScreenEx({f32(index)-2,0,0},camera,image.width,image.height)
		pixel = rl.GetImageColor(image,i32(point.x),i32(point.y))
	}
	return result
}

assert_model_material_pixels :: proc(actual,expected: [5]rl.Color) {
	for pixel,index in actual {
		target := expected[index]
		assert(abs(int(pixel.r)-int(target.r))<=2 && abs(int(pixel.g)-int(target.g))<=2 && abs(int(pixel.b)-int(target.b))<=2,
			fmt.tprintf("model mesh %d resolved color %v, expected %v",index,pixel,target))
	}
}

refresh_model_material_sidecar :: proc(manager: ^assets.Asset_Manager, model: string) {
	cached := manager.model_materials[model]
	cached.modified_time = -2
	manager.model_materials[model] = cached
	assets.refresh_materials(manager)
}

assert_cached_material_mapping :: proc(ctx: ^bridge.Context, path: string, native: r3d.Model) {
	actual := ctx.models[path].model
	assert(actual.materialCount==2 && actual.materials==native.materials && actual.meshMaterials==native.meshMaterials,
		"mesh defaults preserve the cached native material arrays")
	for slot,index in ([5]i32{0,0,0,0,1}) {assert(actual.meshMaterials[index]==slot)}
}

validate_model_mesh_materials :: proc(ctx: ^bridge.Context, registry: ^ecs.Component_Registry, manager: ^assets.Asset_Manager) {
	Model :: "mesh-defaults-runtime.glb"
	Sidecar :: "build/mesh-defaults-runtime.glb.materials.json"
	Fixture :: "build/mesh-defaults-runtime.glb"
	Distinct :: "build/mesh-distinct-runtime.glb"
	Red :: rl.Color{255,0,0,255}
	Green :: rl.Color{0,255,0,255}
	Blue :: rl.Color{0,0,255,255}
	Yellow :: rl.Color{255,255,0,255}
	White :: rl.Color{255,255,255,255}
	defer os.remove(Fixture)
	defer os.remove(Distinct)
	defer os.remove(Sidecar)
	paths := [4]string{"mesh-default-red.material.json","mesh-default-green.material.json","mesh-default-blue.material.json","mesh-default-yellow.material.json"}
	defer for path in paths {os.remove(fmt.tprintf("build/%s",path))}
	colors := [4]rl.Color{Red,Green,Blue,Yellow}
	for path,index in paths {
		full := fmt.tprintf("build/%s",path)
		color := colors[index]
		text := fmt.tprintf(`{{"lighting":true,"base_color":[%d,%d,%d,255]}}`,color.r,color.g,color.b)
		assert(os.write_entire_file(full,text)==nil)
	}
	write_model_material_fixture(Fixture)
	write_model_material_fixture(Distinct,true)
	cpath,_ := strings.clone_to_cstring(Distinct,context.temp_allocator)
	unique := bridge.import_model(cpath)
	assert(unique.meshCount==5 && unique.materialCount==5)
	for index:i32=0; index<5; index+=1 {assert(unique.meshMaterials[index]==index)}
	r3d.UnloadModel(unique,true)

	world := ecs.init()
	defer ecs.destroy(&world)
	camera := ecs.create_entity(&world)
	assert(ecs.add(&world,registry,camera,ecs.Transform{position={0,0,7},scale={1,1,1}}))
	assert(ecs.add(&world,registry,camera,ecs.Camera3D{active=true,target={0,0,0},up={0,1,0},fovy=35}))
	entity := ecs.create_entity(&world)
	assert(ecs.add(&world,registry,entity,ecs.Transform{scale={1,1,1}}))
	renderer := ecs.ModelRenderer{model=Model,tint={255,255,255,255}}
	assert(ecs.add(&world,registry,entity,renderer))
	r3d.SetOutputMode(.ALBEDO)
	r3d.SetAntiAliasingMode(.NONE)
	defer r3d.SetOutputMode(.SCENE)
	ctx.instancing_enabled=false
	defer {ctx.instancing_enabled=false}
	assert(os.write_entire_file(Sidecar,`{"materials":{"0":"mesh-default-red.material.json","1":"mesh-default-yellow.material.json"}}`)==nil)
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{Red,Red,Red,Red,Yellow})
	native := ctx.models[Model].model
	assert_cached_material_mapping(ctx,Model,native)

	assert(os.write_entire_file(Sidecar,`{"materials":{"0":"mesh-default-red.material.json","1":"mesh-default-yellow.material.json"},"meshes":{"1":"mesh-default-green.material.json","2":"mesh-default-blue.material.json"}}`)==nil)
	refresh_model_material_sidecar(manager,Model)
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{Red,Green,Blue,Red,Yellow})
	assert_cached_material_mapping(ctx,Model,native)
	renderer.material=paths[2]
	assert(ecs.set(&world,entity,renderer))
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{Blue,Blue,Blue,Blue,Blue})
	renderer.materials=make(map[i32]string)
	renderer.materials[0]=paths[1]
	defer delete(renderer.materials)
	assert(ecs.set(&world,entity,renderer))
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{Green,Green,Green,Green,Blue})
	renderer.material=""
	clear(&renderer.materials)
	assert(ecs.set(&world,entity,renderer))
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{Red,Green,Blue,Red,Yellow})
	assert_cached_material_mapping(ctx,Model,native)

	second := ecs.create_entity(&world)
	assert(ecs.add(&world,registry,second,ecs.Transform{position={0,1,0},scale={1,1,1}}))
	assert(ecs.add(&world,registry,second,renderer))
	ctx.instancing_enabled=true
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{Red,Green,Blue,Red,Yellow})
	assert(ctx.frame_stats.instanced_batches>=5 && ctx.frame_stats.prop_instances>=10 && ctx.frame_stats.prop_draws_avoided>=5,
		"mesh defaults reach native model instance batches")
	assert_cached_material_mapping(ctx,Model,native)
	assert(os.write_entire_file(Sidecar,`{"materials":{"0":"mesh-default-red.material.json","1":"mesh-default-yellow.material.json"},"meshes":{"1":"mesh-default-blue.material.json","2":"mesh-default-green.material.json"}}`)==nil)
	refresh_model_material_sidecar(manager,Model)
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{Red,Blue,Green,Red,Yellow})
	assert(ctx.frame_stats.prop_draws_avoided>=5,"mesh-only sidecar changes update existing instance batches")
	assert_cached_material_mapping(ctx,Model,native)
	assert(ecs.destroy_entity(&world,second))
	ctx.instancing_enabled=false

	// A replacement is loaded before the old model is destroyed. The view must
	// never substitute its Odin allocations into the native unload path.
	write_model_material_fixture(Fixture)
	watched := manager.models[Model]
	watched.modified_time=-2
	manager.models[Model]=watched
	assets.refresh_models(manager)
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{Red,Blue,Green,Red,Yellow})
	native=ctx.models[Model].model
	assert_cached_material_mapping(ctx,Model,native)
	assert(os.remove(Sidecar)==nil)
	refresh_model_material_sidecar(manager,Model)
	assert_model_material_pixels(model_material_pixels(ctx,&world,manager),{White,White,White,White,White})
	assert_cached_material_mapping(ctx,Model,native)
	fmt.println("PASS model mesh defaults, imported-slot precedence, sidecar reload/deletion, instancing and native array ownership")
}
