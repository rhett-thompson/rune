package r3d_bridge

import "core:math"
import "core:testing"
import r3d "r3d:r3d"
import rl "vendor:raylib"

@(test)
distortion_tiles_preserve_overlaps_and_clear_old_slots :: proc(t: ^testing.T) {
	projection:=rl.MatrixPerspective(60*math.PI/180,1,0.1,100)
	volumes:[Max_Distortion_Volumes]Distortion_Volume
	for &v in volumes {v={position={0,0,-10},radius={0.25,0.25,0.25},strength=0.1}}
	tiles:=distortion_tile_mask(volumes[:],projection)
	testing.expect(t,tiles[24][32]==[4]u8{255,255,255,255},"all 32 overlapping slots survive")
	testing.expect(t,tiles[0][0]==[4]u8{},"empty tiles can skip the distortion march")
	volumes[8].position={0,0,0}
	tiles=distortion_tile_mask(volumes[:9],projection)
	testing.expect(t,tiles[24][32]==[4]u8{255,1,0,0},"a shorter list leaves no stale volume bits")
	testing.expect(t,tiles[0][0]==[4]u8{0,1,0,0} && tiles[47][63]==[4]u8{0,1,0,0},"a crossing ellipsoid is always evaluated")
}

@(test)
distortion_tiles_cover_projected_bounds :: proc(t: ^testing.T) {
	volume:=Distortion_Volume{position={1.5,-1.25,-8},radius={1.75,1.25,0.5},strength=0.1}
	for projection in ([2]rl.Matrix{rl.MatrixPerspective(53*math.PI/180,1.6,0.1,100),rl.MatrixOrtho(-7,7,-4,4,0.1,100)}) {
		vp:=projection*rl.MatrixLookAt({1,1,0},{0,0,-8},{0,1,0})
		tiles:=distortion_tile_mask([]Distortion_Volume{volume},vp)
		for x in -1..=1 {for y in -1..=1 {for z in -1..=1 {
			p:=volume.position+volume.radius*[3]f32{f32(x),f32(y),f32(z)}
			clip:=vp*rl.Vector4{p.x,p.y,p.z,1}
			tx:=int((clip.x/clip.w*0.5+0.5)*Distortion_Tile_Columns)
			ty:=int((clip.y/clip.w*0.5+0.5)*Distortion_Tile_Rows)
			testing.expect(t,tiles[ty][tx][0]==1,"projected box corners and interior stay inside the broad phase")
		}}}
	}
}

@(test)
distortion_shortlist_rejects_hidden_invalid_and_subpixel_volumes_and_keeps_nearest :: proc(t: ^testing.T) {
	// An axis-aligned frustum is enough to test conservative culling without a
	// graphics context. View direction is -Z, bounded by X/Y +/-10, Z -100..-0.1.
	frustum:=r3d.Frustum{planes={{0,0,1,100},{0,0,-1,-0.1},{0,1,0,10},{0,-1,0,10},{-1,0,0,10},{1,0,0,10}}}
	camera:=rl.Camera3D{target={0,0,-1},up={0,1,0},fovy=60,projection=.PERSPECTIVE}
	volumes: [40]Distortion_Volume
	for i in 0..<len(volumes) {volumes[i]={position={0,0,-f32(40-i)},radius={1,1,1},strength=0.005,phase=f32(i)}}
	selected,count:=select_distortion_volumes(volumes[:],camera,&frustum,540)
	testing.expect(t,count==Max_Distortion_Volumes)
	testing.expect(t,selected[0].position[2]== -1 && selected[count-1].position[2]== -32,"the nearest 32 survive independently of caller order")
	valid:=Distortion_Volume{position={0,0,-5},radius={1,1,1},strength=0.005}
	invalid: [8]Distortion_Volume
	for &v in invalid {v=valid}
	invalid[0].position={0,0,5}
	invalid[1].position={30,0,-5}
	invalid[2].radius[0]=0
	invalid[3].radius[1]=math.nan_f32()
	invalid[4].strength=0
	invalid[5].phase=math.inf_f32(1)
	invalid[6].position[0]=math.nan_f32()
	invalid[7].radius={0.001,0.001,0.001}
	_,count=select_distortion_volumes(invalid[:],camera,&frustum,540)
	testing.expect(t,count==0,"behind-camera, off-screen, invalid and subpixel effects do not enter the pass")
	crossing:=valid; crossing.position={0,0,0}; crossing.radius={2,2,2}
	_,count=select_distortion_volumes([]Distortion_Volume{crossing},camera,&frustum,540)
	testing.expect(t,count==1,"a near-plane crossing stays visible when the camera enters the volume")
}

@(test)
distortion_packing_preserves_all_slots_and_simulation_clock :: proc(t: ^testing.T) {
	volumes: [Max_Distortion_Volumes]Distortion_Volume
	for &v,i in volumes {v={position={f32(i),2,3},radius={2,4,8},strength=0.005,phase=f32(i)*0.1}}
	settings:=Scene3D_Settings{material_time=0.75,material_time_override=true}
	packed:=pack_distortion_volumes(volumes[:],material_shader_clock(settings,100))
	for v,i in volumes {
		column:=(i%2)*2
		testing.expect(t,packed[i/2][column]==[4]f32{v.position[0],2,3,0.005})
		shape:=packed[i/2][column+1]
		testing.expect(t,shape[0]==0.5 && shape[1]==0.25 && shape[2]==0.125,"GLSL columns receive inverse world radii")
		testing.expect(t,abs(shape[3]-(v.phase+1.5))<0.00001,"paused simulation time drives every independent phase")
	}
	short:=pack_distortion_volumes(volumes[:1],0)
	testing.expect(t,short[0][2]==[4]f32{} && short[15]==[4][4]f32{},"packing clears unused slots before submitting them to the shader")
}

@(test)
distortion_packing_preserves_phase_with_an_opt_in_displacement_limit :: proc(t: ^testing.T) {
	volumes:=[3]Distortion_Volume{
		{radius={1,1,1},strength=0.3,phase=-6.25},
		{radius={1,1,1},strength=0.3,phase=-6.25,max_displacement_pixels=16},
		{radius={1,1,1},strength=0.3,phase=6.25,max_displacement_pixels=255},
	}
	packed:=pack_distortion_volumes(volumes[:],0)
	testing.expect(t,packed[0][1].w==volumes[0].phase,"default volumes keep their original phase encoding")
	for v,index in volumes {
		encoded:=packed[index/2][1+(index%2)*2].w
		limit:=math.floor((encoded+8)/16)
		testing.expect(t,limit==f32(v.max_displacement_pixels) && abs(encoded-16*limit-v.phase)<0.00025,
			"the packed cap remains separate from the wrapped phase at both ends of its range")
	}
}

@(test)
distortion_uniform_prefix_terminates_shrinking_volume_lists :: proc(t: ^testing.T) {
	volumes: [Max_Distortion_Volumes]Distortion_Volume
	for &v,i in volumes {v={position={f32(i),2,3},radius={1,1,1},strength=0.005}}
	full:=pack_distortion_volumes(volumes[:],0)
	testing.expect(t,distortion_uniform_write_count(0)==0,"the empty list needs no writes")
	for count in 1..=len(volumes) {
		packed:=pack_distortion_volumes(volumes[:count],0)
		writes:=distortion_uniform_write_count(count)
		// Model native uniforms that still contain the previous frame's full list.
		retained:=full
		copy(retained[:writes],packed[:writes])
		visible:=0
		for i in 0..<len(volumes) {
			if retained[i/2][(i%2)*2].w<=0 {break}
			visible+=1
		}
		testing.expect(t,visible==count,"stale matrices after the stop marker cannot contribute")
		testing.expect(t,writes*2>=count && (writes==len(full) || writes*2>count))
	}
	testing.expect(t,distortion_uniform_write_count(1)==1 && distortion_uniform_write_count(2)==2)
	testing.expect(t,distortion_uniform_write_count(Max_Distortion_Volumes)==len(full))
}
