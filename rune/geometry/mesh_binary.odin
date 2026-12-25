package geometry

import "core:hash/xxhash"

// Both RGMS versions use little-endian IEEE f32 values, RGBA and u32 indices.
// UV-free meshes keep their exact v1 encoding. Version 2 adds one UV pair
// per vertex between the vertex and index blocks, even if all pairs are zero.
MESH_BINARY_VERSION :: u32(2)
MESH_BINARY_HEADER_BYTES :: 24
MESH_BINARY_VERTEX_BYTES :: 28
MESH_BINARY_UV_BYTES :: 8

@(private="package")
mesh_binary_put_u32 :: proc(bytes: []u8, value: u32) {
	for i in 0..<4 {bytes[i]=u8(value>>uint(i*8))}
}

@(private="package")
mesh_binary_get_u32 :: proc(bytes: []u8) -> u32 {
	value: u32
	for i in 0..<4 {value |= u32(bytes[i])<<uint(i*8)}
	return value
}

@(private="package")
mesh_binary_put_u64 :: proc(bytes: []u8, value: u64) {
	for i in 0..<8 {bytes[i]=u8(value>>uint(i*8))}
}

@(private="package")
mesh_binary_get_u64 :: proc(bytes: []u8) -> u64 {
	value: u64
	for i in 0..<8 {value |= u64(bytes[i])<<uint(i*8)}
	return value
}

// The caller owns the bytes and releases them with delete. Invalid input never
// mutates the source mesh. Nonempty meshes use the existing geometry limits.
encode_mesh :: proc(mesh: Mesh) -> ([]u8, string) {
	empty:=len(mesh.vertices)==0 && len(mesh.indices)==0 && len(mesh.uvs)==0
	if !empty && !valid(mesh) {return nil,"invalid geometry mesh"}
	size:=MESH_BINARY_HEADER_BYTES+len(mesh.vertices)*MESH_BINARY_VERTEX_BYTES+len(mesh.uvs)*MESH_BINARY_UV_BYTES+len(mesh.indices)*4
	bytes:=make([]u8,size)
	copy(bytes[:4],"RGMS")
	mesh_binary_put_u32(bytes[4:8],MESH_BINARY_VERSION if len(mesh.uvs)>0 else 1)
	mesh_binary_put_u32(bytes[8:12],u32(len(mesh.vertices)))
	mesh_binary_put_u32(bytes[12:16],u32(len(mesh.indices)))
	offset:=MESH_BINARY_HEADER_BYTES
	for vertex in mesh.vertices {
		for n in vertex.position {mesh_binary_put_u32(bytes[offset:offset+4],transmute(u32)n);offset+=4}
		for n in vertex.normal {mesh_binary_put_u32(bytes[offset:offset+4],transmute(u32)n);offset+=4}
		for color,i in vertex.color {bytes[offset+i]=color};offset+=4
	}
	for uv in mesh.uvs {
		for n in uv {mesh_binary_put_u32(bytes[offset:offset+4],transmute(u32)n);offset+=4}
	}
	for index in mesh.indices {mesh_binary_put_u32(bytes[offset:offset+4],index);offset+=4}
	mesh_binary_put_u64(bytes[16:24],xxhash.XXH3_64(bytes[MESH_BINARY_HEADER_BYTES:]))
	return bytes,""
}

// Counts, exact length and checksum are checked before allocating mesh arrays.
// Successful results own their arrays; destroy_mesh also handles empty meshes.
decode_mesh :: proc(bytes: []u8) -> (Mesh, string) {
	if len(bytes)<MESH_BINARY_HEADER_BYTES || string(bytes[:4])!="RGMS" {return {},"invalid geometry mesh header"}
	version:=mesh_binary_get_u32(bytes[4:8])
	if version!=1 && version!=MESH_BINARY_VERSION {return {},"unsupported geometry mesh version"}
	vertex_count,index_count:=mesh_binary_get_u32(bytes[8:12]),mesh_binary_get_u32(bytes[12:16])
	if vertex_count>1000000 || index_count>6000000 || index_count%3!=0 || (vertex_count==0)!=(index_count==0) {return {},"invalid geometry mesh counts"}
	vertices,indices:=int(vertex_count),int(index_count)
	uv_bytes:=MESH_BINARY_UV_BYTES if version==MESH_BINARY_VERSION else 0
	if len(bytes)!=MESH_BINARY_HEADER_BYTES+vertices*(MESH_BINARY_VERTEX_BYTES+uv_bytes)+indices*4 {return {},"invalid geometry mesh length"}
	if mesh_binary_get_u64(bytes[16:24])!=xxhash.XXH3_64(bytes[MESH_BINARY_HEADER_BYTES:]) {return {},"geometry mesh checksum mismatch"}
	if vertices==0 {return {},""}
	mesh:=Mesh{vertices=make([dynamic]Vertex,vertices),indices=make([dynamic]u32,indices)}
	success:=false
	defer if !success {destroy_mesh(&mesh)}
	offset:=MESH_BINARY_HEADER_BYTES
	for &vertex in mesh.vertices {
		for &n in vertex.position {n=transmute(f32)mesh_binary_get_u32(bytes[offset:offset+4]);offset+=4}
		for &n in vertex.normal {n=transmute(f32)mesh_binary_get_u32(bytes[offset:offset+4]);offset+=4}
		copy(vertex.color[:],bytes[offset:offset+4]);offset+=4
	}
	if uv_bytes>0 {
		mesh.uvs=make([dynamic][2]f32,vertices)
		for &uv in mesh.uvs {
			for &n in uv {n=transmute(f32)mesh_binary_get_u32(bytes[offset:offset+4]);offset+=4}
		}
	}
	for &index in mesh.indices {index=mesh_binary_get_u32(bytes[offset:offset+4]);offset+=4}
	if !valid(mesh) {return {},"invalid geometry mesh data"}
	success=true
	return mesh,""
}
