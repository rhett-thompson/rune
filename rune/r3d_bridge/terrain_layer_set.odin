package r3d_bridge

import "core:fmt"
import "rune:assets"
import "rune:terrain"
import rl "vendor:raylib"
import "vendor:raylib/rlgl"
import r3d "r3d:r3d"

Terrain_Layer_Set :: struct {
	atlases: [2]rl.Texture2D,
	parameters: rl.Texture2D,
	signature: u64,
	paint: Terrain_Paint,
}

Terrain_Paint_Source :: struct {
	id: u32,
	revision: u64,
}

Terrain_Paint :: struct {
	texture: rl.Texture2D,
	max_lod: f32,
	manager: ^assets.Asset_Manager,
	sources: [terrain.MAX_CONTROL_MAPS]Terrain_Paint_Source,
	controls: terrain.Control_Map,
}

release_terrain_paint :: proc(paint: ^Terrain_Paint) {
	if paint.texture.id != 0 {rl.UnloadTexture(paint.texture)}
	delete(paint.controls.pixels)
	paint^ = {}
}

release_terrain_layer_set :: proc(set:^Terrain_Layer_Set) {
	for texture in ([3]rl.Texture2D{set.atlases[0],set.atlases[1],set.parameters}) {
		if texture.id!=0 {rl.UnloadTexture(texture)}
	}
	release_terrain_paint(&set.paint)
	set^={}
}

// Allocate on the GPU and upload one tile at a time. A full-sized eight-column
// material atlas would otherwise need another 128 MiB of CPU staging memory.
terrain_atlas_texture :: proc(width,height: i32) -> rl.Texture2D {
	format :: rl.PixelFormat.UNCOMPRESSED_R8G8B8A8
	id := rlgl.LoadTexture(nil,width,height,i32(format),1)
	return {id=id,width=width,height=height,mipmaps=1,format=format}
}

@(private)
read_terrain_tile :: proc(source: rl.Texture2D, width,height: i32) -> rl.Image {
	image := rl.LoadImageFromTexture(source)
	if image.data==nil {return {}}
	rl.ImageFormat(&image,.UNCOMPRESSED_R8G8B8A8)
	if image.width!=width || image.height!=height {rl.ImageResizeNN(&image,width,height)}
	if image.data==nil || image.format!=.UNCOMPRESSED_R8G8B8A8 || image.width!=width || image.height!=height {
		if image.data!=nil {rl.UnloadImage(image)}
		return {}
	}
	return image
}

upload_terrain_tile :: proc(atlas,source: rl.Texture2D, x,y,width,height: i32, pixels: []u8 = nil) -> bool {
	image := read_terrain_tile(source,width,height)
	if image.data==nil {return false}
	defer rl.UnloadImage(image)
	if pixels!=nil {copy(pixels,([^]u8)(image.data)[:4*width*height])}
	rl.UpdateTextureRec(atlas,{f32(x),f32(y),f32(width),f32(height)},image.data)
	return true
}

pack_terrain_layers :: proc(layers:[]Terrain_Layer_Asset, width_limit:i32) -> (rl.Texture2D,bool) {
	size:i32=8
	for layer in layers {size=max(size,layer.texture.width)}
	columns := max(1,i32(len(layers)))
	// Keep power-of-two cells so each mip stays aligned, even on 4096px GPUs.
	if columns*size>width_limit {size/=2}
	texture:=terrain_atlas_texture(columns*size,4*size)
	if !rl.IsTextureValid(texture) {return {},false}
	for layer,i in layers {
		if !upload_terrain_tile(texture,layer.texture,i32(i)*size,0,size,4*size) {
			rl.UnloadTexture(texture)
			return {},false
		}
	}
	rl.GenTextureMipmaps(&texture)
	return texture,true
}

pack_terrain_controls :: proc(paint: ^Terrain_Paint, textures: []rl.Texture2D) -> bool {
	width,height:i32=1,1
	for texture in textures {width=max(width,texture.width); height=max(height,texture.height)}
	width,height=min(width,2048),min(height,2048)
	group_bytes := 4*int(width)*int(height)
	pixels,allocation_error := make([]u8,len(textures)*group_bytes)
	if allocation_error!=nil {return false}
	paint.controls = {width=int(width),height=int(height),pixels=pixels}
	// CPU queries retain the exact level-zero bytes in descriptor order.
	for texture,i in textures {
		image := read_terrain_tile(texture,width,height)
		if image.data==nil {return false}
		copy(pixels[i*group_bytes:][:group_bytes],([^]u8)(image.data)[:group_bytes])
		rl.UnloadImage(image)
	}
	paint.texture,paint.max_lod=terrain_control_texture(paint.controls,len(textures))
	if !rl.IsTextureValid(paint.texture) {return false}
	rl.SetTextureFilter(paint.texture,.TRILINEAR if paint.texture.mipmaps>1 else .BILINEAR)
	rl.SetTextureWrap(paint.texture,.CLAMP)
	return true
}

// A staging set owns only replaced resources. Its caller publishes it after
// the dependent detail batches are ready.
stage_terrain_layer_set :: proc(ctx: ^Context, manager: ^assets.Asset_Manager, current,staged: ^Terrain_Layer_Set,
		d: terrain.Description, base: r3d.Material, source: string) {
	layers:[terrain.MAX_LAYERS]Terrain_Layer_Asset
	controls:[terrain.MAX_CONTROL_MAPS]rl.Texture2D
	paint_sources:[terrain.MAX_CONTROL_MAPS]Terrain_Paint_Source
	manager_changed := current.paint.manager!=manager
	signature:u64=1
	ready:=true
	for layer,i in d.layers {
		ok:bool
		layers[i],ok=terrain_layer(ctx,manager,layer.material,source,fmt.tprintf("layers[%d].material",i),base)
		ready=ready && ok
		signature=assets.hash_value(signature,layers[i].texture.id)
		signature=assets.hash_value(signature,layers[i].signature)
		signature=assets.hash_value(signature,layers[i].revision)
		signature=assets.hash_value(signature,layers[i].color)
		signature=assets.hash_value(signature,layers[i].pbr)
		signature=assets.hash_value(signature,layers[i].sampling)
	}
	for path,i in d.control_maps {
		ok:bool
		controls[i],ok=assets.material_texture(manager,path,"bilinear",false,source,fmt.tprintf("control_maps[%d]",i))
		ready=ready && ok
		paint_sources[i]={controls[i].id,assets.texture_revision(manager,path)}
	}
	if !ready {return}
	ok := true
	if current.parameters.id==0 || manager_changed || current.signature!=signature {
		staged.signature=signature
		ok=pack_terrain_layer_set(staged,d,layers[:len(d.layers)],max(4096,ctx.render_limits[0]))
	}
	if ok && (current.paint.texture.id==0 || manager_changed || current.paint.sources!=paint_sources) {
		staged.paint.manager=manager
		staged.paint.sources=paint_sources
		ok=pack_terrain_controls(&staged.paint,controls[:len(d.control_maps)])
	}
	if !ok {
		release_terrain_layer_set(staged)
		assets.report_failure(manager,{kind=.Texture,operation=.Load,source_path=source,field="layers",asset_path=source,detail="could not pack terrain layers; retaining the previous set"})
		return
	}
	assets.resolve_asset_failure(manager,source,"layers",source)
}

pack_terrain_layer_set :: proc(set: ^Terrain_Layer_Set, d: terrain.Description, layers: []Terrain_Layer_Asset, width_limit: i32) -> bool {
	// Keep the original groups for existing terrains. Wider groups still fit
	// R3D's four samplers together with the parameter and control textures.
	slots := 8 if len(layers)>8 else 4
	for group in 0..<len(set.atlases) {
		start,end := min(group*slots,len(layers)),min((group+1)*slots,len(layers))
		texture,ok := pack_terrain_layers(layers[start:end],width_limit)
		if !ok {return false}
		set.atlases[group]=texture
	}
	parameters:[6][terrain.MAX_LAYERS][4]f32
	for layer,i in d.layers {
		atlas:=set.atlases[i/slots]
		sampling:=layers[i].sampling
		sampling[1]=f32(atlas.height/4)
		sampling[2]=f32(atlas.mipmaps-1) if layers[i].sampling[2]>0 else 0
		parameters[0][i]=layers[i].color; parameters[1][i]=layers[i].pbr
		parameters[2][i]=sampling
		parameters[3][i]={layer.tile_size[0],layer.tile_size[1],layer.weight,f32(terrain.layer_weight_source(layer))}
		parameters[4][i]=layer.height; parameters[5][i]=layer.slope
	}
	image:=rl.Image{data=&parameters,width=terrain.MAX_LAYERS,height=6,mipmaps=1,format=.UNCOMPRESSED_R32G32B32A32}
	set.parameters=rl.LoadTextureFromImage(image)
	return rl.IsTextureValid(set.parameters)
}

publish_terrain_layer_set :: proc(current,staged: ^Terrain_Layer_Set) {
	if staged.parameters.id != 0 {
		current.atlases,staged.atlases = staged.atlases,current.atlases
		current.parameters,staged.parameters = staged.parameters,current.parameters
		current.signature = staged.signature
	}
	if staged.paint.texture.id != 0 {current.paint,staged.paint = staged.paint,current.paint}
}

bind_terrain_layer_set :: proc(set: ^Terrain_Layer_Set, shader: ^r3d.SurfaceShader, d: terrain.Description) {
	r3d.SetSurfaceShaderSampler(shader,"u_layers_a",set.atlases[0])
	r3d.SetSurfaceShaderSampler(shader,"u_layers_b",set.atlases[1])
	r3d.SetSurfaceShaderSampler(shader,"u_parameters",set.parameters)
	r3d.SetSurfaceShaderSampler(shader,"u_controls",set.paint.texture)
	info:=[4]f32{d.size[0],d.size[1],f32(len(d.layers)),f32(len(d.control_maps))}
	r3d.SetSurfaceShaderUniform(shader,"u_terrain",&info)
	r3d.SetSurfaceShaderUniform(shader,"u_control_max_lod",&set.paint.max_lod)
}
