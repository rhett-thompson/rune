package r3d_bridge

import "core:testing"

@(test)
control_levels_isolate_odd_and_thin_maps :: proc(t: ^testing.T) {
	for groups in 2..=4 {
		for size in ([5][2]int{{7,5},{1,47},{47,1},{31,6},{5,37}}) {
			width,height := size.x*2,size.y*(2 if groups>2 else 1)
			pixels := make([][4]u8,width*height*2+4)
			defer delete(pixels)
			src := control_level(0,width,height,groups)
			for i in 0..<groups {
				start := control_start(src,i)
				for y in 0..<size.y {for x in 0..<size.x {
					pixels[start+y*width+x][i]=255
				}}
			}
			for {
				dst := control_level(src.offset+src.width*src.height,max(1,src.width/2),max(1,src.height/2),groups)
				if dst.tile_width==0 || dst.tile_height==0 {break}
				for i in 0..<groups {
					downsample_control(pixels,src,dst,i)
					expected: [4]u8
					expected[i]=255
					start := control_start(dst,i)
					for y in 0..<dst.tile_height {for x in 0..<dst.tile_width {
						testing.expect_value(t,pixels[start+y*dst.width+x],expected)
					}}
				}
				src=dst
			}
		}
	}
}

@(test)
control_levels_include_last_texel_without_alpha_premultiplication :: proc(t: ^testing.T) {
	pixels: [9][4]u8
	pixels[0]={255,0,0,0}
	pixels[2]={0,0,0,255}
	downsample_control(pixels[:],control_level(0,6,1,2),control_level(6,3,1,2),0)
	testing.expect_value(t,pixels[6],[4]u8{85,0,0,85})
}
