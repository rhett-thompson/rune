package main

import "core:fmt"
import bridge "rune:r3d_bridge"
import r3d "r3d:r3d"
import gl "vendor:OpenGL"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"

when bridge.PRE_TRANSPARENCY_SHADERS_SUPPORTED {
	// Compare the linear RGB16F diffuse and specular targets before grading.
	// Each row contains one RGB sample per material, from dielectric to metal.
	Light_Samples :: [2][3][3]f32
	Light_Selection :: bit_set[0..=7]

	sample_direct_lights :: proc(cube: r3d.Mesh, lights: [8]r3d.Light, enabled: Light_Selection, pixels: [][3]f32) -> (result: Light_Samples) {
		for light, i in lights {
			if i in enabled {r3d.EnableLight(light)} else {r3d.DisableLight(light)}
		}
		camera := rl.Camera3D{position = {0, 0, 10}, up = {0, 1, 0}, fovy = 6, projection = .ORTHOGRAPHIC}
		rl.BeginDrawing()
		r3d.Begin(camera)
		for x, i in ([3]f32{-2, 0, 2}) {
			material := r3d.MATERIAL_BASE
			material.albedo.color = {208, 153, 118, 255}
			material.orm.metalness = f32(i) * 0.5
			material.orm.roughness = 0.8 - f32(i) * 0.2
			r3d.DrawMesh(cube, material, {x, 0, 0}, 1)
		}
		r3d.End()
		rl.EndDrawing()

		binding: i32
		gl.GetIntegerv(gl.TEXTURE_BINDING_2D, &binding)
		defer gl.BindTexture(gl.TEXTURE_2D, u32(binding))
		// R3D_TARGET_DIFFUSE and R3D_TARGET_SPECULAR in src/modules/r3d_target.h.
		for target, row in ([2]i32{4, 5}) {
			gl.BindTexture(gl.TEXTURE_2D, r3d_target_get(target))
			gl.GetTexImage(gl.TEXTURE_2D, 0, gl.RGB, gl.FLOAT, raw_data(pixels))
			for x, i in ([3]int{80, 160, 240}) {
				result[row][i] = pixels[120 * 320 + x]
			}
		}
		return
	}

	validate_directional_lights :: proc(cube: r3d.Mesh) {
		gl.load_up_to(3, 3, proc(pointer: rawptr, name: cstring) {(^rawptr)(pointer)^ = rlgl.GetProcAddress(name)})
		width, height: i32
		r3d.GetResolution(&width, &height)
		assert(width == 320 && height == 240)
		pixels := make([][3]f32, 320 * 240)
		defer delete(pixels)
		saved := r3d.GetEnvironment()^
		defer r3d.SetEnvironment(&saved)
		env := r3d.ENVIRONMENT_BASE
		env.ambient.energy = 0
		r3d.SetEnvironment(&env)

		lights: [8]r3d.Light
		defer {for light in lights {r3d.DestroyLight(light)}}
		colors := [3]rl.Vector3{{1, 0.3, 0.1}, {0.2, 1, 0.4}, {0.4, 0.1, 1}}
		for i in 0..<len(lights) {
			light := r3d.CreateLight(.OMNI if i == 3 else .DIR)
			lights[i] = light
			r3d.SetLightColorLinear(light, colors[i % 3])
			r3d.SetLightEnergy(light, 1 + f32(i) * 0.25)
			r3d.SetLightSpecular(light, 1 - f32(i) * 0.1)
			if i == 3 {
				r3d.SetLightPosition(light, {-2, 0, 1.25})
				r3d.SetLightRange(light, 1.5)
			} else {
				r3d.SetLightDirection(light, {f32(i) * 0.2 - 0.6, -0.15, 1 if i == 7 else -1})
			}
		}
		single: [8]Light_Samples
		for i in 0..<len(lights) {
			single[i] = sample_direct_lights(cube, lights, {i}, pixels)
			if i == 7 {
				assert(single[i] == Light_Samples{}, "back-facing light must contribute nothing")
			} else {
				assert(single[i][0][0][0] > 0 && single[i][1][0][0] > 0, "expected lit diffuse and specular targets")
			}
		}
		// Vary batch length, interrupt directionals with a local light, then
		// replace the entire three-light list without changing its length.
		for enabled in ([]Light_Selection{
			{0, 1, 2}, {0, 1, 2, 4, 5, 6}, {0, 1, 2, 3, 4, 5, 6, 7},
			{2, 3, 4, 5}, {0, 1, 2}, {4, 5, 6}, {3},
		}) {
			actual := sample_direct_lights(cube, lights, enabled, pixels)
			for row in 0..<2 {
				for material in 0..<3 {
					expected: [3]f32
					for i in 0..<len(lights) {
						if i in enabled {expected += single[i][row][material]}
					}
					// Allow for half-float rounding at each additive blend.
					for value, channel in expected {
						got := actual[row][material][channel]
						assert(abs(got - value) <= 0.005 * value + 0.000001,
							fmt.tprintf("lights %v target %d material %d channel %d: %f vs %f", enabled, row, material, channel, got, value))
					}
				}
			}
		}
		fmt.println("Directional and mixed-light diffuse and specular sums passed")
	}
}
