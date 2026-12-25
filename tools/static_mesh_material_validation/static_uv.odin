package main

import "core:fmt"
import "core:os"
import "rune:assets"
import "rune:ecs"
import "rune:geometry"
import bridge "rune:r3d_bridge"
import rl "vendor:raylib"

// Green identifies the authored, mirrored frame. Blue identifies the valid
// all-zero UV channel. Red catches a projected basis or invalid tangent.
STATIC_UV_SHADER :: `#pragma usage opaque
void fragment() {
    bool mirrored = distance(TEXCOORD, vec2(0.25, 0.75)) < 0.02 &&
                    TANGENT.y > 0.99 && BITANGENT.x > 0.99;
    bool constantUV = all(equal(TEXCOORD, vec2(0.0))) &&
                      length(cross(NORMAL, TANGENT)) > 0.99;
    ALBEDO = vec3(0.0);
    SPECULAR = 0.0;
    EMISSION = mirrored ? vec3(0.0, 1.0, 0.0) :
               (constantUV ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0));
}`

validate_static_uv_and_collision :: proc(ctx:^bridge.Context,registry:^ecs.Component_Registry,manager:^assets.Asset_Manager) {
	path :: "static-uv.material.json"
	assert(os.write_entire_file("build/"+path,`{"lighting":true,"surface_shader":"static-uv.glsl"}`)==nil)
	defer os.remove("build/"+path)
	assert(os.write_entire_file("build/static-uv.glsl",STATIC_UV_SHADER)==nil)
	defer os.remove("build/static-uv.glsl")
	w:=ecs.init(); defer ecs.destroy(&w)
	camera:=ecs.create_entity(&w)
	assert(ecs.add(&w,registry,camera,ecs.default_transform()))
	assert(ecs.add(&w,registry,camera,ecs.Camera3D{active=true,target={0,0,-1},up={0,1,0},fovy=60}))
	entity:=ecs.create_entity(&w)
	assert(ecs.add(&w,registry,entity,ecs.default_transform()))
	assert(ecs.add(&w,registry,entity,ecs.MeshRenderer{primitive="static",material=path,color={255,255,255,255},shadows=false}))
	mesh:geometry.Mesh; defer geometry.destroy_mesh(&mesh)
	for p in ([4][3]f32{{-1,-1,-4},{1,-1,-4},{1,1,-4},{-1,1,-4}}) {
		append(&mesh.vertices,geometry.Vertex{position=p,normal={0,0,1},color={255,255,255,255}})
		append(&mesh.uvs,[2]f32{0.25+p.y*0.25,0.75+p.x*0.25})
	}
	append(&mesh.indices,0,1,2,0,2,3)
	assert(ecs.set_static_mesh(&w,entity,mesh))
	green:=sample(ctx,&w,manager)
	assert(green.g>180 && green.r<10 && green.b<10,fmt.tprintf("authored coordinates with rotated tangent and mirrored bitangent: %v",green))
	assert(ecs.set_static_collision_mesh(&w,entity,mesh))
	black:=sample(ctx,&w,manager)
	assert(black.r<5 && black.g<5 && black.b<5 && len(ctx.static_meshes)==0 && len(ctx.static_groups)==0,
		"collision-only replacement evicts the old GPU mesh and group")
	hit,found:=ecs.physics_3d_raycast(&w,{0,0,0},{0,0,-10})
	assert(found && hit.entity==entity,"native collision remains active")
	_,picked:=bridge.scene_raycast(&w,{0,0,0},{0,0,-10},bridge=ctx)
	assert(!picked,"rendered picks ignore collision-only triangles")
	for &uv in mesh.uvs {uv={}}
	assert(ecs.set_static_mesh_owned(&w,entity,&mesh,collidable=false))
	blue:=sample(ctx,&w,manager)
	assert(blue.b>180 && blue.r<10 && blue.g<10 && len(ctx.static_meshes)==1,
		fmt.tprintf("all-zero UVs stay constant and provide a finite tangent after restoring rendering: %v",blue))
	fmt.println("PASS authored static UVs, mirrored tangent frame, collision-only replacement and restored render data")
}
