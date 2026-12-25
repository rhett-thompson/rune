package terrain

import "core:math"
import "core:os"
import stbi "vendor:stb/image"

@(private)
load_tint :: proc(path: string, resolution: [2]int) -> ([]u8,string) {
	bytes, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil {return nil,"could not read terrain tint"}
	w,h,channels: i32
	if len(bytes)==0 || len(bytes)>64*1024*1024 ||
	   stbi.info_from_memory(raw_data(bytes),i32(len(bytes)),&w,&h,&channels)==0 ||
	   int(w)!=resolution[0] || int(h)!=resolution[1] || (channels!=3 && channels!=4) {
		return nil,"terrain tint must be RGB or RGBA and match heightmap resolution (maximum 64 MiB)"
	}
	pixels := stbi.load_from_memory(raw_data(bytes),i32(len(bytes)),&w,&h,&channels,3)
	if pixels==nil {return nil,"could not decode terrain tint"}
	defer stbi.image_free(pixels)
	if int(w)!=resolution[0] || int(h)!=resolution[1] {return nil,"unexpected decoded terrain tint size"}
	tint := make([]u8,3*resolution[0]*resolution[1])
	copy(tint,pixels[:len(tint)])
	return tint,""
}

// Match the terrain layer shader's power curve before GPU interpolation.
// Chunk jobs only read this table, including when rebuilding shared edges.
@(private)
tint_table :: proc "contextless" () -> (table: [256]u8) {
	for &value,i in table {
		value = u8(math.round(math.pow(f32(i)/255,2.2)*255))
	}
	return
}

@(private)
linear_tint := tint_table()

// Linear RGB8 vertex multiplier. Missing or out-of-range samples are neutral.
tint_at :: proc(data: Data, x,z: int) -> [3]u8 {
	w,h := data.description.resolution[0],data.description.resolution[1]
	if len(data.tint)==0 || x<0 || z<0 || x>=w || z>=h {return {255,255,255}}
	i := 3*(z*w+x)
	if i+3 > len(data.tint) {return {255,255,255}}
	return {linear_tint[data.tint[i]],linear_tint[data.tint[i+1]],linear_tint[data.tint[i+2]]}
}
