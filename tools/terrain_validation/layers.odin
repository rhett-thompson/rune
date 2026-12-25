package main

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "rune:assets"
import "rune:ecs"
import "rune:terrain"
import bridge "rune:r3d_bridge"
import rl "vendor:raylib"
import r3d "r3d:r3d"

validate_layer_list :: proc() {
	prefix:=`{"heightmap":"tools/terrain_validation/fixtures/precision.png","resolution":[2,2],`
	path:="build/layer-list.terrain.json"
	for fields in ([]string{
		`"layers":null`,
		`"layers":[{}]`,
		`"layers":[{"material":"x","unexpected":true}]`,
		`"layers":[{"material":"x","tile_size":[0,4]}]`,
		`"layers":[{"material":"x","height":[0,2,1,3]}]`,
		`"layers":[{"material":"x","slope":[0,1,2]}]`,
		`"layers":[{"material":"x","weight":-1}]`,
		`"layers":[{"material":"x"}],"control_maps":["a.png","b.png"]`,
		`"control_maps":["a.png"]`,
		`"tint":"tools/terrain_validation/fixtures/color.png"`,
		`"layers":[{"material":"x"}],"tint":null`,
		`"layers":[{"material":"x"}],"tint":""`,
		`"layers":[{"material":"x"}],"tint":"tools/terrain_validation/fixtures/eight-bit.png"`,
		`"layers":[{"material":"x"}],"blend":{"grass":"a","dirt":"b","rock":"c"}`,
	}) {
		assert(write_fixture(path,fmt.tprint(prefix,fields,"}"))==nil)
		data,_,error:=terrain.load(".",path); assert(error!="","reject malformed layer settings"); terrain.destroy(&data)
	}
	d:=terrain.default_description(); d.heightmap="tools/terrain_validation/fixtures/precision.png"; d.resolution={2,2}
	layers:[17]terrain.Layer
	for &layer in layers {layer=terrain.default_layer(); layer.material="test.material.json"}
	maps:=[5]string{"a.png","b.png","c.png","d.png","e.png"}
	for sample in ([]struct{layer_count,map_count:int, valid:bool}{
		{9,3,true},{12,4,false},{13,4,true},{16,0,true},{16,4,true},{16,3,false},{16,5,false},{17,0,false},
	}) {
		d.layers=layers[:sample.layer_count]
		d.control_maps=maps[:sample.map_count]
		bytes,_:=json.marshal(d,allocator=context.temp_allocator); assert(write_fixture(path,bytes)==nil)
		data,_,error:=terrain.load(".",path)
		assert((error=="")==sample.valid,fmt.tprintf("%d layers with %d control maps: %s",sample.layer_count,sample.map_count,error))
		if sample.valid {assert(len(data.description.layers)==sample.layer_count && len(data.description.control_maps)==sample.map_count)}
		terrain.destroy(&data)
	}
	assert(write_fixture(path,fmt.tprint(prefix,`"layers":[{"name":"Base","material":"base.material.json"}]} `))==nil)
	data,_,error:=terrain.load(".",path); assert(error=="",error)
	assert(data.description.layers[0].weight==1 && data.description.layers[0].tile_size==[2]f32{4,4},"layer defaults")
	copy:=terrain.clone(data); terrain.destroy(&data)
	assert(copy.description.layers[0].name=="Base" && copy.description.layers[0].material=="base.material.json","layer strings survive source destruction")
	terrain.destroy(&copy)
	fmt.println("PASS layer-list bounds, defaults, malformed rules and clone ownership")
}

layer_color_matches :: proc(pixel,source:rl.Color) -> bool {
	// ALBEDO reports linear values. Only the red channel uses intermediate tones.
	red:=math.pow(f32(source.r)/255,2.2)*255
	return abs(f32(pixel.r)-red)<2 && pixel.g==source.g && pixel.b==source.b && pixel.a==source.a
}

validate_layer_rendering :: proc(ctx:^bridge.Context,manager:^assets.Asset_Manager,r:^ecs.Component_Registry) {
	d:=terrain.default_description()
	d.heightmap="build/terrain-test.r16"; d.resolution={17,17}; d.size={16,16}; d.height_scale=0
	d.material="build/layers-base.material.json"
	assert(write_fixture(d.material,`{"base_color":[255,255,255,255],"lighting":true}`)==nil)
	layers:[16]terrain.Layer
	colors:[16]rl.Color
	for &layer,i in layers {
		layer=terrain.default_layer()
		layer.material=fmt.tprintf("build/layers-%d.material.json",i)
		layer.surface=fmt.tprintf("surface-%d",i)
		// Four reds distinguish the slots, green and blue distinguish groups.
		colors[i]={u8(255-85*(i%4)),u8(255*(i/4%2)),u8(255*(i/8)),255}
		write_layer_fixture(layer.material,colors[i],roughness=f32(i+1)/20,metallic=f32(i)/15)
	}
	d.layers=layers[:]
	path:="build/layers-runtime.terrain.json"
	w:=ecs.init(); defer ecs.destroy(&w)
	camera:=ecs.create_entity(&w)
	assert(add_transform(&w,r,camera,{position={8,30,8},scale={1,1,1}}))
	assert(ecs.add_component(&w,r,camera,"Camera3D",parse(`{"active":true,"target":[8,0,8],"up":[0,0,-1],"fovy":40}`)))
	e:=ecs.create_entity(&w)
	assert(add_transform(&w,r,e,{scale={1,1,1}}))
	t:=ecs.default_terrain(); t.asset=path
	assert(ecs.add(&w,r,e,t))
	r3d.SetOutputMode(.ALBEDO)
	for expected,index in colors {
		// Only one layer admits the flat ground at height zero.
		for &layer in layers {layer.height={1,1,2,2}}
		layers[index].height={-1,-1,1,1}
		bytes,_:=json.marshal(d,allocator=context.temp_allocator); assert(write_fixture(path,bytes)==nil)
		assets.refresh_terrains(manager); ecs.sync_terrains(&w,manager)
		pixel:=blend_center_pixel(ctx,&w,manager)
		assert(layer_color_matches(pixel,expected),fmt.tprintf("height band %d selects its color: %v from %v",index,pixel,expected))
		weight,found:=bridge.terrain_surface_weight(ctx,&w,e,{8,0,8},layers[index].surface)
		assert(found && weight==1,"CPU query selects the same height band")
	}
	r3d.SetOutputMode(.ORM)
	pixel:=blend_center_pixel(ctx,&w,manager)
	assert(abs(int(pixel.g)-204)<3 && pixel.b>253,"sixteenth layer retains roughness and metalness")
	// Grow the descriptor one RGBA group at a time. Default paint overrides bands.
	r3d.SetOutputMode(.ALBEDO)
	controls:=[4]string{"build/layers-0.png","build/layers-1.png","build/layers-2.png","build/layers-3.png"}
	for expected,index in colors {
		groups:=index/4+1
		d.layers=layers[:4*groups]
		d.control_maps=controls[:groups]
		for control,group in d.control_maps {
			channels:[4]u8
			if index/4==group {channels[index%4]=255}
			write_surface_map(control,{channels[0],channels[1],channels[2],channels[3]})
		}
		if index%4==0 {
			bytes,_:=json.marshal(d,allocator=context.temp_allocator); assert(write_fixture(path,bytes)==nil)
			assets.refresh_terrains(manager); ecs.sync_terrains(&w,manager)
		}
		assets.refresh(manager)
		pixel=blend_center_pixel(ctx,&w,manager)
		assert(layer_color_matches(pixel,expected),fmt.tprintf("control channel %d selects its color: %v from %v",index,pixel,expected))
		weight,found:=bridge.terrain_surface_weight(ctx,&w,e,{8,0,8},layers[index].surface)
		assert(found && weight==1,"CPU query selects the same painted channel")
	}
	// Retain the last group's alpha and add the first group's red.
	write_surface_map(controls[0],{255,0,0,0})
	assets.refresh(manager); pixel=blend_center_pixel(ctx,&w,manager)
	assert(abs(int(pixel.r)-128)<2 && abs(int(pixel.g)-128)<2 && abs(int(pixel.b)-128)<2,
		"overlapping red and cyan layers normalize across control maps")
	weight,found:=bridge.terrain_surface_weight(ctx,&w,e,{8,0,8},layers[15].surface)
	assert(found && weight==0.5,"CPU query normalizes across control maps")
	// Only the top-left texel of the fourth map has alpha. At the center its
	// contribution is 1/4 before normalization against the solid first map.
	texels:=[4]rl.Color{{0,0,0,255},{},{},{}}
	write_surface_image(controls[3],{data=&texels,width=2,height=2,mipmaps=1,format=.UNCOMPRESSED_R8G8B8A8})
	assets.refresh(manager); pixel=blend_center_pixel(ctx,&w,manager)
	weight,found=bridge.terrain_surface_weight(ctx,&w,e,{8,0,8},layers[15].surface)
	assert(found && abs(weight-0.2)<0.00001 && abs(int(pixel.r)-204)<3 && abs(int(pixel.g)-51)<3 && pixel.g==pixel.b,
		"bilinear sampling matches across control maps of different sizes")
	weight,found=bridge.terrain_surface_weight(ctx,&w,e,{0,0,0},layers[15].surface)
	assert(found && weight==0.5,"the fourth control map starts at the terrain origin")
	for control in controls {write_surface_map(control,rl.BLANK)}
	assets.refresh(manager); pixel=blend_center_pixel(ctx,&w,manager)
	assert(pixel==colors[0],"empty mask falls back to first layer")
	validate_control_minification_and_tint(ctx,&w,manager,e,path,d)
	// Restore the last channel and change its procedural normal map live.
	write_surface_map(controls[3],{0,0,0,255})
	assets.refresh(manager)
	revision:=ctx.terrains[e].revision
	write_layer_fixture(layers[15].material,colors[15],roughness=0.8,metallic=1,bump=0.2)
	assets.refresh_materials(manager)
	r3d.SetOutputMode(.NORMAL)
	normal_colors:int
	blend_center_pixel(ctx,&w,manager,unique_red=&normal_colors)
	assert(normal_colors>2 && ctx.terrains[e].revision==revision,"sixteenth-layer normals hot reload without rebuilding terrain")
	r3d.SetOutputMode(.ALBEDO)
	// Invalid material edits retain the packed layer set without a terrain reload.
	packed:=ctx.terrains[e].layer_set.atlases[1].id
	assert(write_fixture(layers[15].material,"invalid")==nil)
	assets.refresh_materials(manager)
	pixel=blend_center_pixel(ctx,&w,manager)
	assert(pixel==colors[15] && ctx.terrains[e].layer_set.atlases[1].id==packed,"invalid sixteenth material retains set")
	assert(ecs.destroy_entity(&w,e)); render_frame(ctx,&w,manager)
	assert(len(ctx.terrains)==0,"layer set is released when terrain is removed")
	r3d.SetOutputMode(.SCENE)
	fmt.println("PASS 16 independent terrain materials, ORM, all 16 control channels, CPU queries, live masks and cleanup")
}

validate_control_minification_and_tint :: proc(ctx: ^bridge.Context, w: ^ecs.World, manager: ^assets.Asset_Manager, e: ecs.Entity, path: string, original: terrain.Description) {
	d := original
	d.tint = "build/layer-tint.png"
	tint := rl.GenImageColor(17,17,{128,255,255,0})
	defer rl.UnloadImage(tint)
	write_surface_image(d.tint,tint)
	bytes,_ := json.marshal(d,allocator=context.temp_allocator)
	assert(write_fixture(path,bytes)==nil)
	assets.refresh_terrains(manager)
	ecs.sync_terrains(w,manager)
	pixel := blend_center_pixel(ctx,w,manager)
	assert(abs(int(pixel.r)-56)<=2 && pixel.g==0 && pixel.b==0,fmt.tprintf("tint multiplies linear albedo, ignoring alpha: %v",pixel))
	revision := ctx.terrains[e].revision
	write_surface_map(d.tint,rl.WHITE) // Wrong dimensions.
	assets.refresh_terrains(manager)
	ecs.sync_terrains(w,manager)
	assert(blend_center_pixel(ctx,w,manager)==pixel && ctx.terrains[e].revision==revision,"bad tint keeps the installed surface")
	rl.ImageClearBackground(&tint,rl.WHITE)
	write_surface_image(d.tint,tint)
	assets.refresh_terrains(manager)
	ecs.sync_terrains(w,manager)
	assert(blend_center_pixel(ctx,w,manager)==rl.Color{255,0,0,255} && ctx.terrains[e].revision>revision,"tint-only repair updates rendered vertex colors")

	// The mask spans 16 units horizontally and one vertically. Alternating
	// alpha rows should average at a distance while CPU queries stay exact.
	d.tint=""
	d.size={16,1}
	assert(ecs.set_transform(w,e,{position={0,0,7.5},scale={1,1,1}}))
	bytes,_=json.marshal(d,allocator=context.temp_allocator)
	assert(write_fixture(path,bytes)==nil)
	assets.refresh_terrains(manager)
	ecs.sync_terrains(w,manager)
	write_surface_map(d.control_maps[0],{255,0,0,0})
	for size in ([2][2]i32{{17,513},{256,256}}) {
		stripes := rl.GenImageColor(size.x,size.y,rl.BLANK)
		defer rl.UnloadImage(stripes)
		for y:i32=0; y<size.y; y+=2 {
			rl.ImageDrawRectangle(&stripes,0,y,size.x,1,{0,0,0,255})
		}
		write_surface_image(d.control_maps[3],stripes)
		assets.refresh(manager)
		pixel=blend_center_pixel(ctx,w,manager)
		assert(abs(int(pixel.r)-170)<4 && abs(int(pixel.g)-85)<4 && pixel.g==pixel.b,
			fmt.tprintf("minification averages alpha stripes without leaking between control groups: %v at %v",pixel,size))
		weight,ok:=bridge.terrain_surface_weight(ctx,w,e,{8,0,7.5},"surface-15")
		assert(ok && weight==0.5,"paint query uses the first texel at level zero")
		// Move the left edge under the center pixel. At coarse mips the
		// fourth tile's left neighbor must contribute no blank texels.
		assert(ecs.set_transform(w,e,{position={7.98,0,7.5},scale={1,1,1}}))
		edge:=blend_center_pixel(ctx,w,manager)
		assert(abs(int(edge.r)-int(pixel.r))<3 && abs(int(edge.g)-int(pixel.g))<3 && edge.g==edge.b,
			fmt.tprintf("minified tile edge matches its interior: %v vs %v",edge,pixel))
		assert(ecs.set_transform(w,e,{position={0,0,7.5},scale={1,1,1}}))
	}
	write_surface_map(d.control_maps[0],rl.BLANK)
	bytes,_=json.marshal(original,allocator=context.temp_allocator)
	assert(write_fixture(path,bytes)==nil)
	assert(ecs.set_transform(w,e,{scale={1,1,1}}))
	assets.refresh_terrains(manager)
	ecs.sync_terrains(w,manager)
	render_frame(ctx,w,manager)
	fmt.println("PASS terrain tint pixels, invalid reload retention and recovery, isolated rectangular and square control mips")
}
