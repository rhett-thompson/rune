package main

import "core:fmt"
import r3d "r3d:r3d"
import rl "vendor:raylib"

// The first two blocks share one light list, then the second pair needs a
// different list of the same length. Bake positions into mesh bounds so the
// native forward light selection sees the same coordinates as the shader.
validate_forward_lights :: proc() {
	saved := r3d.GetEnvironment()^
	defer r3d.SetEnvironment(&saved)
	env := r3d.ENVIRONMENT_BASE
	env.ambient.energy = 0
	env.background.color = rl.BLACK
	r3d.SetEnvironment(&env)
	camera := rl.Camera3D{position = {0, 0, 10}, up = {0, 1, 0}, fovy = 6, projection = .ORTHOGRAPHIC}
	meshes: [5]r3d.Mesh
	defer {for mesh in meshes {r3d.UnloadMesh(mesh)}}
	for x, i in ([5]f32{-3, -1.5, 1.5, 3, 0}) {
		data := r3d.GenMeshDataCube(1, 1, 0.25)
		defer r3d.UnloadMeshData(data)
		r3d.TranslateMeshData(&data, {x, 0, 0})
		meshes[i] = r3d.LoadMesh(.TRIANGLES, data, nil)
	}
	lights := [2]r3d.Light{r3d.CreateLight(.OMNI), r3d.CreateLight(.OMNI)}
	defer {for light in lights {r3d.DestroyLight(light)}}
	for light, i in lights {
		r3d.SetLightPosition(light, {-2.25 + 4.5 * f32(i), 0, 1.25})
		r3d.SetLightRange(light, 2.4)
		r3d.SetLightEnergy(light, 8)
		r3d.EnableLight(light)
	}
	red, blue := rl.Color{255, 0, 0, 255}, rl.Color{0, 0, 255, 255}
	for transparent in ([2]bool{true, false}) {
		material := r3d.MATERIAL_BASE
		if transparent {
			material.transparencyMode = .ALPHA
			material.albedo.color.a = 192
		}
		for swapped in ([2]bool{false, true}) {
			r3d.SetLightColor(lights[0], blue if swapped else red)
			r3d.SetLightColor(lights[1], red if swapped else blue)
			rl.BeginDrawing()
			rl.ClearBackground(rl.BLACK)
			r3d.Begin(camera)
			for mesh, i in meshes {
				material.priority = i32(i)
				r3d.DrawMesh(mesh, material, {}, 1)
			}
			r3d.End()
			image := rl.LoadImageFromScreen()
			rl.EndDrawing()
			defer rl.UnloadImage(image)
			for x, i in ([4]i32{40, 100, 220, 280}) {
				pixel := rl.GetImageColor(image, x, 120)
				lit, dark := pixel.r, pixel.b
				if (i >= 2) != swapped {lit, dark = dark, lit}
				assert(lit > 64 && dark <= 3 && pixel.g <= 3, "mesh must receive only its current local light")
			}
			// Both light scissors cover the center. Neither sphere reaches
			// the front face at this pixel, so both contributions are zero.
			center := rl.GetImageColor(image, 160, 120)
			assert(max(center.r, center.g, center.b) <= 3, "outside-range lights must leave the center dark")
		}
	}
	fmt.println("Transparent and opaque light list checks passed")
}
