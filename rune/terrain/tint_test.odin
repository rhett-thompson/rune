package terrain

import "core:testing"

@(test)
tint_requires_material_layers :: proc(t: ^testing.T) {
	d := default_description()
	d.heightmap = "heights.r16"
	d.resolution = {2,2}
	d.tint = "colors.png"
	testing.expect(t,!description_valid(d))
	layer := default_layer()
	layer.material = "grass.png"
	d.layers = {layer}
	testing.expect(t,description_valid(d))
	d.tint = ""
	testing.expect(t,description_valid(d))
}

@(test)
tint_owns_samples_and_converts_before_interpolation :: proc(t: ^testing.T) {
	data := Data{description={resolution={2,2},tint="colors.png"},
		tint=[]u8{0,128,255, 64,192,255, 255,0,0, 0,255,0}}
	owned := clone(data)
	defer destroy(&owned)
	data.tint[0] = 255
	testing.expect(t,raw_data(owned.description.tint)!=raw_data(data.description.tint))
	testing.expect_value(t,tint_at(owned,0,0),[3]u8{0,56,255})
	testing.expect_value(t,tint_at(owned,1,0),[3]u8{12,137,255})
	testing.expect_value(t,tint_at(owned,0,1),[3]u8{255,0,0})
	testing.expect_value(t,tint_at(owned,2,0),[3]u8{255,255,255})
	testing.expect_value(t,tint_at(owned,-1,1),[3]u8{255,255,255})
	testing.expect_value(t,tint_at(Data{description=data.description},0,0),[3]u8{255,255,255})
}
