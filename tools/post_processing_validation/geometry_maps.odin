package main

import "core:fmt"
import bridge "rune:r3d_bridge"
import r3d "r3d:r3d"
import gl "vendor:OpenGL"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"

when bridge.PRE_TRANSPARENCY_SHADERS_SUPPORTED {
	validate_geometry_maps :: proc(cube: r3d.Mesh) {
		gl.load_up_to(3, 3, proc(pointer: rawptr, name: cstring) {(^rawptr)(pointer)^ = rlgl.GetProcAddress(name)})
		width, height: i32
		r3d.GetResolution(&width, &height)
		assert(width == 320 && height == 240)
		saved := r3d.GetEnvironment()^
		defer r3d.SetEnvironment(&saved)
		env := r3d.ENVIRONMENT_BASE
		env.ambient.energy = 0 // Leave the diffuse target at the material's emission.
		r3d.SetEnvironment(&env)

		// The last two texels match load_white and load_normal in r3d_texture.c.
		texels := [6]rl.Color{
			{120, 175, 225, 128}, {180, 94, 255, 255}, {90, 165, 220, 255}, {190, 145, 65, 255},
			rl.WHITE, {127, 127, 255, 0},
		}
		maps: [6]rl.Texture2D
		defer {for texture in maps {rl.UnloadTexture(texture)}}
		for &pixel, i in texels {
			maps[i] = rl.LoadTextureFromImage({data = &pixel, width = 1, height = 1, mipmaps = 1, format = .UNCOMPRESSED_R8G8B8A8})
			assert(rl.IsTextureValid(maps[i]))
		}

		rl.BeginDrawing()
		r3d.Begin(rl.Camera3D{position = {0, 0, 10}, up = {0, 1, 0}, fovy = 6, projection = .ORTHOGRAPHIC})
		for mask in 0..<16 {
			material := r3d.MATERIAL_BASE
			material.albedo.color = {185, 150, 210, 255}
			material.normal.scale = 0.75
			material.orm.occlusion, material.orm.roughness, material.orm.metalness = 0.8, 0.6, 0.4
			material.emission.energy = 1.5
			if mask & 1 != 0 {material.albedo.texture = maps[0]}
			if mask & 2 != 0 {material.normal.texture = maps[1]}
			if mask & 4 != 0 {material.orm.texture = maps[2]}
			if mask & 8 != 0 {material.emission.texture = maps[3]}
			for row in 0..<4 {
				m := material
				m.priority = i32(mask * 4 + row)
				if row == 1 {
					if mask & 1 == 0 {m.albedo.texture = maps[4]}
					if mask & 2 == 0 {m.normal.texture = maps[5]}
					if mask & 4 == 0 {m.orm.texture = maps[4]}
					if mask & 8 == 0 {m.emission.texture = maps[4]}
				}
				if row >= 2 {m.alphaCutoff = 0.75}
				if row == 3 {m.albedo.color.a = 64}
				r3d.DrawMesh(cube, m, {0.5 * f32(mask) - 3.75, f32(row) - 1.5, 0}, 0.4)
			}
		}
		r3d.End()
		rl.EndDrawing()

		binding: i32
		gl.GetIntegerv(gl.TEXTURE_BINDING_2D, &binding)
		defer gl.BindTexture(gl.TEXTURE_2D, u32(binding))
		pixels := make([][4]f32, 320 * 240)
		defer delete(pixels)
		// Albedo, shading normal, ORM, diffuse and depth in the pinned r3d_target.h.
		for target, bit in ([5]i32{0, 1, 2, 4, Linear_Depth_Target}) {
			gl.BindTexture(gl.TEXTURE_2D, r3d_target_get(target))
			gl.GetTexImage(gl.TEXTURE_2D, 0, gl.RGBA, gl.FLOAT, raw_data(pixels))
			for mask in 0..<16 {
				p := 60 * 320 + 10 + mask * 20
				assert(pixels[p] == pixels[p + 40 * 320], fmt.tprintf("fallback mismatch for mask %d target %d", mask, target))
				if target == Linear_Depth_Target {
					assert(pixels[p][0] < 20, "solid material must write depth")
					assert((pixels[p + 80 * 320][0] < 20) == (mask & 1 == 0), "texture alpha must respect cutoff")
					assert(pixels[p + 120 * 320][0] > 20, "material alpha must respect cutoff")
				} else {
					changed := pixels[p] != pixels[60 * 320 + 10]
					assert(changed == (mask & (1 << uint(bit)) != 0), "only the selected map should change its target")
				}
			}
		}
		fmt.println("All 16 geometry map combinations and alpha cutouts passed")
	}
}
