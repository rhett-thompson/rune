package r3d_bridge

import "rune:terrain"
import rl "vendor:raylib"

// Mip levels use the GPU's halved atlas dimensions. Keep a 2x2 grid
// (2x1 for two maps) until a thin rectangle becomes a single strip.
// Match control_level in terrain_layers.glsl. Trailing odd pixels are
// unused. Stop sampling before a level cannot hold all the maps.
@(private)
Control_Level :: struct {
	offset, width, height: int,
	columns, tile_width, tile_height: int,
}

@(private)
control_level :: proc(offset,width,height,groups: int) -> Control_Level {
	columns := min(2,groups)
	if width==1 {columns=1}
	if height==1 {columns=groups}
	rows := (groups+columns-1)/columns
	return {offset,width,height,columns,width/columns,height/rows}
}

@(private)
control_start :: proc(level: Control_Level, group: int) -> int {
	return level.offset+(group/level.columns)*level.tile_height*level.width+(group%level.columns)*level.tile_width
}

// Box-filter each weight channel independently. Integer overlap lengths
// include partial source texels at odd boundaries and never premultiply alpha.
@(private)
downsample_control :: proc(pixels: [][4]u8, src,dst: Control_Level, group: int) {
	in_start,out_start := control_start(src,group),control_start(dst,group)
	w,h := src.tile_width,src.tile_height
	dw,dh := dst.tile_width,dst.tile_height
	area := w*h
	for y in 0..<dh {
		top,bottom := y*h,(y+1)*h
		for x in 0..<dw {
			left,right := x*w,(x+1)*w
			sum: [4]int
			for sy in top/dh..<(bottom+dh-1)/dh {
				wy := min((sy+1)*dh,bottom)-max(sy*dh,top)
				for sx in left/dw..<(right+dw-1)/dw {
					wx := min((sx+1)*dw,right)-max(sx*dw,left)
					for channel,c in pixels[in_start+sy*src.width+sx] {sum[c]+=int(channel)*wx*wy}
				}
			}
			for value,c in sum {pixels[out_start+y*dst.width+x][c]=u8((value+area/2)/area)}
		}
	}
}

@(private)
terrain_control_texture :: proc(data: terrain.Control_Map, groups: int) -> (rl.Texture2D,f32) {
	if groups==0 {return terrain_atlas_texture(1,1),0}
	width := data.width * min(groups,2)
	height := data.height * (2 if groups>2 else 1)
	// A single map or square power-of-two tiles stay aligned until the
	// last per-map texel. Generate these common chains directly on the GPU.
	if groups==1 || (data.width==data.height && data.width&(data.width-1)==0) {
		texture := terrain_atlas_texture(i32(width),i32(height))
		if !rl.IsTextureValid(texture) {return texture,0}
		w,h := f32(data.width),f32(data.height)
		for i in 0..<groups {
			rl.UpdateTextureRec(texture,{f32(i%2)*w,f32(i/2)*h,w,h},&data.pixels[i*4*data.width*data.height])
		}
		if max(data.width,data.height)>1 {rl.GenTextureMipmaps(&texture)}
		return texture,f32(max(0,texture.mipmaps-(2 if groups>1 else 1)))
	}

	// A whole-atlas GPU reduction can mix adjacent maps at an odd edge.
	// Upload a complete chain but leave levels below the usable limit blank.
	levels: [13]Control_Level // 4096 down to 1
	count,total,last := 0,0,0
	for w,h := width,height; ; w,h = max(1,w/2),max(1,h/2) {
		level := control_level(total,w,h,groups)
		levels[count]=level
		if level.tile_width>0 && level.tile_height>0 {last=count}
		count+=1
		total+=w*h
		if w==1 && h==1 {break}
	}
	pixels,err := make([][4]u8,total)
	if err!=nil {return {},0}
	defer delete(pixels)
	for i in 0..<groups {
		start:=control_start(levels[0],i)
		for y in 0..<data.height {
			source := (i*data.height+y)*data.width
			copy(([^]u8)(&pixels[start+y*width])[:4*data.width],data.pixels[4*source:][:4*data.width])
		}
		for lod in 1..=last {downsample_control(pixels,levels[lod-1],levels[lod],i)}
	}
	return rl.LoadTextureFromImage({data=raw_data(pixels),width=i32(width),height=i32(height),
		format=.UNCOMPRESSED_R8G8B8A8,mipmaps=i32(count)}),f32(last)
}
