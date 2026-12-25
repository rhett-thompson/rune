package r3d_bridge

import "core:fmt"
import "core:math"
import "core:strings"
import "rune:assets"
import r3d "r3d:r3d"
import rl "vendor:raylib"
import "vendor:raylib/rlgl"

// A borrowed world-axis ellipsoid of moving air. Radius contains half extents;
// strength is a world-space displacement, phase is an animation offset in radians.
Distortion_Volume :: struct {
	position, radius: [3]f32,
	strength: f32,
	phase: f32,
	// Contributing volumes can raise the composite displacement limit above 4 pixels.
	max_displacement_pixels: u8,
}

Max_Distortion_Volumes :: 32

Distortion_Mode :: enum {Used_Uniforms, Full_Uniforms, Disabled}

distortion_volume_bounds :: proc(v: Distortion_Volume) -> (rl.BoundingBox, bool) {
	for value in v.position {if math.is_nan(value) || math.is_inf(value) || abs(value)>1e12 {return {}, false}}
	for value in v.radius {if !(value>0.0001) || math.is_inf(value) || value>1e8 {return {}, false}}
	if !(v.strength>0) || math.is_inf(v.strength) || math.is_nan(v.phase) || math.is_inf(v.phase) {return {}, false}
	return {v.position-v.radius, v.position+v.radius}, true
}

// A fixed shortlist keeps both upload size and fragment work bounded. AABB
// frustum tests are conservative around ellipsoid edges and camera crossings.
select_distortion_volumes :: proc(volumes: []Distortion_Volume, camera: rl.Camera3D, frustum: ^r3d.Frustum, height: i32) -> (selected: [Max_Distortion_Volumes]Distortion_Volume, count: int) {
	if height<=0 {return}
	forward:=rl.Vector3Normalize(camera.target-camera.position)
	if rl.Vector3LengthSqr(forward)<0.5 {return}
	if camera.projection==.PERSPECTIVE && !perspective_angle_valid(camera.fovy) {return}
	if camera.projection==.ORTHOGRAPHIC && (!(camera.fovy>0) || math.is_inf(camera.fovy)) {return}
	distances: [Max_Distortion_Volumes]f32
	for volume in volumes {
		v:=volume
		bounds,valid:=distortion_volume_bounds(v)
		if !valid || !r3d.FrustumIntersectsBoundingBox(frustum,bounds) {continue}
		radius:=max(v.radius[0],max(v.radius[1],v.radius[2]))
		depth:=rl.Vector3DotProduct(v.position-camera.position,forward)
		if depth+radius<=0 {continue}
		pixels:=radius*f32(height)/camera.fovy
		if camera.projection==.PERSPECTIVE {
			pixels=radius*f32(height)/(2*max(depth-radius,0.0001)*math.tan(camera.fovy*f32(math.PI)/360))
		}
		if pixels<=0.5 {continue}
		// Fade before the half-pixel cutoff so distant effects do not pop.
		fade:=clamp((pixels-0.5)/1.5,0,1)
		v.strength*=fade*fade*(3-2*fade)
		distance:=rl.Vector3DistanceSqr(v.position,camera.position)
		index:=count
		if count==Max_Distortion_Volumes {
			if distance>=distances[count-1] {continue}
			index=count-1
		} else {count+=1}
		for index>0 && distance<distances[index-1] {
			selected[index]=selected[index-1]; distances[index]=distances[index-1]; index-=1
		}
		selected[index]=v; distances[index]=distance
	}
	return
}

// R3D's custom parser has sixteen uniforms and does not support arrays. Each
// mat4 carries two volumes in consecutive vec4 columns, without matrix math.
// Store the displacement limit in 16-wide phase bands since the wrapped
// phase stays within +/-2*pi. Zero preserves the original phase encoding.
pack_distortion_volumes :: proc(volumes: []Distortion_Volume, time: f32) -> (packed: [16][4][4]f32) {
	clock:=time
	if math.is_nan(clock) || math.is_inf(clock) {clock=0}
	for v,index in volumes {
		if index>=Max_Distortion_Volumes {break}
		_,valid:=distortion_volume_bounds(v)
		if !valid {continue}
		phase:=f32(math.mod(f64(v.phase)+f64(clock)*2,2*math.PI))+16*f32(v.max_displacement_pixels)
		column:=(index%2)*2
		packed[index/2][column]={v.position[0],v.position[1],v.position[2],v.strength}
		packed[index/2][column+1]={1/v.radius[0],1/v.radius[1],1/v.radius[2],phase}
	}
	return
}

distortion_uniform_write_count :: proc(volume_count: int) -> int {
	if volume_count<=0 {return 0}
	// The shader stops at the first zero-strength slot. An odd count
	// carries that slot in its last matrix; an even count needs another.
	return min(Max_Distortion_Volumes/2, volume_count/2+1)
}

// One bit per selected ellipsoid in a 12 KiB GPU lookup texture, independent
// of the render resolution. The screen shader still runs at full resolution.
Distortion_Tile_Columns :: 64
Distortion_Tile_Rows :: 48
Distortion_Tiles :: [Distortion_Tile_Rows][Distortion_Tile_Columns][4]u8

distortion_tile_bounds :: proc(v: Distortion_Volume, view_projection: rl.Matrix) -> (lo, hi: [2]int) {
	size := [2]int{Distortion_Tile_Columns, Distortion_Tile_Rows}
	lo = size
	// Project the enclosing box using the active backend viewport. If a corner
	// crosses a clip plane, keep every tile and let the exact ray test decide.
	for x in ([2]f32{-1,1}) {for y in ([2]f32{-1,1}) {for z in ([2]f32{-1,1}) {
		point:=v.position+v.radius*[3]f32{x,y,z}
		ndc,valid:=project_occlusion_point(point,view_projection)
		if !valid {return {},size}
		for axis in 0..<2 {
			tile:=int(clamp(ndc[axis]*0.5+0.5,0,1)*f32(size[axis]))
			// Pad one tile on either side for CPU/GPU rounding at boundaries.
			lo[axis]=min(lo[axis],max(0,tile-1))
			hi[axis]=max(hi[axis],min(size[axis],tile+2))
		}
	}}}
	return
}

distortion_tile_mask :: proc(volumes: []Distortion_Volume, view_projection: rl.Matrix) -> (tiles: Distortion_Tiles) {
	for v,i in volumes {
		if i>=Max_Distortion_Volumes {break}
		lo,hi:=distortion_tile_bounds(v,view_projection)
		for y in lo[1]..<hi[1] {for x in lo[0]..<hi[0] {
			tiles[y][x][i/8] |= u8(1)<<uint(i%8)
		}}
	}
	return
}

prepare_distortion_tiles :: proc(ctx: ^Context, volumes: []Distortion_Volume) {
	// The white fallback accepts every slot, including for reference captures.
	texture:=rl.Texture2D{id=rlgl.GetTextureIdDefault(),width=1,height=1,mipmaps=1,format=.UNCOMPRESSED_R8G8B8A8}
	if ctx.distortion_mode!=.Full_Uniforms {
		tiles:=distortion_tile_mask(volumes,r3d.GetMatrixViewProjection())
		if ctx.distortion_tiles.id==0 {
			image:=rl.Image{data=&tiles,width=Distortion_Tile_Columns,height=Distortion_Tile_Rows,mipmaps=1,format=.UNCOMPRESSED_R8G8B8A8}
			ctx.distortion_tiles=rl.LoadTextureFromImage(image)
		} else {
			rl.UpdateTexture(ctx.distortion_tiles,&tiles)
		}
		if ctx.distortion_tiles.id!=0 {texture=ctx.distortion_tiles}
	}
	r3d.SetScreenShaderSampler(ctx.distortion_shader,"u_tiles",texture)
}

prepare_distortion :: proc(ctx: ^Context, manager: ^assets.Asset_Manager, settings: Scene3D_Settings, camera: rl.Camera3D) -> bool {
	if ctx.distortion_mode==.Disabled || len(settings.distortion_volumes)==0 {return false}
	width,height: i32
	r3d.GetResolution(&width,&height)
	frustum:=r3d.GetFrustum()
	selected,count:=select_distortion_volumes(settings.distortion_volumes,camera,&frustum,height)
	if count==0 {return false}
	if !ctx.distortion_attempted {
		ctx.distortion_attempted=true
		source :: #load("distortion.glsl",string)
		ctx.distortion_shader=r3d.LoadScreenShaderFromMemory(strings.clone_to_cstring(source,context.temp_allocator))
		if ctx.distortion_shader==nil {
			assets.report_failure(manager,{kind=.PostProcessing,field="Scene3D_Settings.distortion_volumes",detail="could not load air distortion shader"})
		} else {assets.resolve_asset_failure(manager,"","Scene3D_Settings.distortion_volumes","")}
	}
	if ctx.distortion_shader==nil {return false}
	prepare_distortion_tiles(ctx,selected[:count])
	packed:=pack_distortion_volumes(selected[:count],material_shader_clock(settings,rl.GetTime()))
	writes:=len(packed) if ctx.distortion_mode==.Full_Uniforms else distortion_uniform_write_count(count)
	started:=rl.GetTime()
	for i in 0..<writes {r3d.SetScreenShaderUniform(ctx.distortion_shader,fmt.ctprintf("u_volumes%d",i),&packed[i])}
	ctx.frame_stats.distortion_uniform_cpu_ms=(rl.GetTime()-started)*1000
	ctx.frame_stats.distortion_visible_volumes=count
	ctx.frame_stats.distortion_uniform_writes=writes
	return true
}
