package main

import "core:fmt"
import bridge "rune:r3d_bridge"
import r3d "r3d:r3d"
import gl "vendor:OpenGL"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"

when bridge.PRE_TRANSPARENCY_SHADERS_SUPPORTED {
	// Private target IDs from the pinned R3D src/modules/r3d_target.h.
	Linear_Depth_Target :: 3
	Geometry_Normal_Target :: 6
	@(default_calling_convention = "c")
	foreign {
		r3d_target_get :: proc(target: i32) -> u32 ---
	}

	validate_geometry_normal :: proc(cube: r3d.Mesh) {
		gl.load_up_to(3, 3, proc(pointer: rawptr, name: cstring) {(^rawptr)(pointer)^ = rlgl.GetProcAddress(name)})
		light := r3d.CreateLight(.DIR)
		defer r3d.DestroyLight(light)
		r3d.SetLightDirection(light, {0.1, -0.5, -1})
		r3d.EnableLight(light)
		camera := rl.Camera3D{position = {0, 0, 10}, up = {0, 1, 0}, fovy = 6, projection = .ORTHOGRAPHIC}
		prepass := r3d.MATERIAL_BASE
		prepass.transparencyMode = .PREPASS
		normals := make([][2]f32, 320 * 240)
		defer delete(normals)
		depth := make([]f32, 320 * 240)
		defer delete(depth)

		// Draw at alternate positions during the two frames with no consumer.
		// Depth must follow the geometry, while the normal texture must retain
		// its previous contents until a decal or a shadow requires a refresh.
		for pass in 0..<5 {
			if pass == 0 || pass == 4 {r3d.EnableShadow(light)}
			if pass == 1 {r3d.DisableShadow(light)}
			shifted := pass == 1 || pass == 2
			x := f32(-1) if shifted else f32(-3)
			rl.BeginDrawing()
			r3d.Begin(camera)
			r3d.DrawMesh(cube, r3d.MATERIAL_BASE, {x, 0, 0}, 1)
			r3d.DrawMesh(cube, prepass, {x + 4, 0, 0}, 1)
			if pass == 2 {r3d.DrawDecal(r3d.DECAL_BASE, {x, 0, 0}, 2)}
			r3d.End()
			rl.EndDrawing()

			width, height: i32
			r3d.GetResolution(&width, &height)
			assert(width == 320 && height == 240)
			binding: i32
			gl.GetIntegerv(gl.TEXTURE_BINDING_2D, &binding)
			gl.BindTexture(gl.TEXTURE_2D, r3d_target_get(Geometry_Normal_Target))
			gl.GetTexImage(gl.TEXTURE_2D, 0, gl.RG, gl.FLOAT, raw_data(normals))
			gl.BindTexture(gl.TEXTURE_2D, r3d_target_get(Linear_Depth_Target))
			gl.GetTexImage(gl.TEXTURE_2D, 0, gl.RED, gl.FLOAT, raw_data(depth))
			gl.BindTexture(gl.TEXTURE_2D, u32(binding))
			for index in ([2]u32{4, 6}) {
				mask: [4]bool
				gl.GetBooleani_v(gl.COLOR_WRITEMASK, index, &mask[0])
				assert(mask == [4]bool{true, true, true, true}, "geometry passes must restore all color writes")
			}
			for column, i in ([4]int{40, 120, 200, 280}) {
				pixel := 120 * 320 + column
				assert((depth[pixel] < 20) == ((i % 2 == 1) == shifted), "linear depth must track both moving blocks")
				written := (i % 2 == 1) == (pass == 2 || pass == 3)
				for channel in normals[pixel] {
					expected := f32(0.5) if written else 0
					assert(abs(channel - expected) < 0.001, "geometric normals must refresh only for shadows and decals")
				}
			}
		}
		fmt.println("Geometric normal transitions passed for opaque and prepass surfaces")
	}
}
