package main

import "core:fmt"
import "rune:ecs"
import bridge "rune:r3d_bridge"
import r3d "r3d:r3d"
import rl "vendor:raylib"

Supersampling_Pixels :: struct {
	thin, edge, inside, background: int,
}

supersampling_frame :: proc(ctx: ^bridge.Context, world: ^ecs.World, scale: f32, expected: [2]i32) -> Supersampling_Pixels {
	assert(bridge.set_render_scale(ctx, scale))
	caller_downscale := r3d.GetDownscaleMode()
	rl.BeginDrawing()
	defer rl.EndDrawing()
	rl.ClearBackground(rl.BLACK)
	assert(bridge.draw_scene_ex(ctx, world, nil, {background_color = rl.BLACK}))
	assert(r3d.GetDownscaleMode() == caller_downscale, "the bridge must restore the caller's downscale mode")
	width, height: i32
	r3d.GetResolution(&width, &height)
	assert([2]i32{width, height} == expected, "the native scene must rasterize at the scaled resolution")
	image := rl.LoadImageFromScreen()
	defer rl.UnloadImage(image)
	assert(image.width == 320 && image.height == 240, "supersampling must retain the framebuffer size")
	return {
		thin = int(rl.GetImageColor(image, 160, 120).r),
		edge = int(rl.GetImageColor(image, 119, 120).r),
		inside = int(rl.GetImageColor(image, 130, 120).r),
		background = int(rl.GetImageColor(image, 190, 120).r),
	}
}

validate_supersampling_runtime :: proc(ctx: ^bridge.Context, registry: ^ecs.Component_Registry) {
	world := ecs.init()
	defer ecs.destroy(&world)
	camera := ecs.create_entity(&world)
	assert(ecs.add(&world, registry, camera, ecs.Transform{position = {0, 0, 100}, scale = {1, 1, 1}}))
	assert(ecs.add(&world, registry, camera, ecs.Camera3D{up = {0, 1, 0}, fovy = 240, active = true, projection = .orthographic}))
	profile := ecs.default_post_processing()
	profile.anti_aliasing = .disabled
	assert(ecs.add(&world, registry, camera, profile))
	ambient := ecs.create_entity(&world)
	assert(ecs.add(&world, registry, ambient, ecs.AmbientLight{color = {255, 255, 255, 255}, intensity = 1}))

	// At 100%, the thin bar lies between pixel centers and the broad block's
	// left edge misses the center of pixel 119. At 200%, each covers half of
	// the corresponding 2x2 source block.
	thin := ecs.create_entity(&world)
	assert(ecs.add(&world, registry, thin, ecs.Transform{position = {0.25, 0, 0}, scale = {0.4, 80, 1}}))
	assert(ecs.add(&world, registry, thin, ecs.MeshRenderer{primitive = "cube", color = {255, 255, 255, 255}}))
	block := ecs.create_entity(&world)
	assert(ecs.add(&world, registry, block, ecs.Transform{position = {-30.3, 0, 0}, scale = {20, 80, 1}}))
	assert(ecs.add(&world, registry, block, ecs.MeshRenderer{primitive = "cube", color = {255, 255, 255, 255}}))

	original_downscale := r3d.GetDownscaleMode()
	defer r3d.SetDownscaleMode(original_downscale)
	r3d.SetDownscaleMode(.NEAREST)
	native := supersampling_frame(ctx, &world, 1, {320, 240})
	assert(native.inside > 100 && native.thin <= 1 && native.edge <= 1 && native.background <= 1,
		"at native resolution the test geometry must straddle the pixel sample positions")
	full := supersampling_frame(ctx, &world, 2, {640, 480})
	fmt.printf("Supersampling 200%% display values for the thin bar, block edge, and interior %d, %d, %d\n", full.thin, full.edge, full.inside)
	assert(abs(full.inside - native.inside) <= 2 && full.background == native.background,
		"the resolve must preserve flat foreground and background colors")
	assert(abs(2 * full.thin - full.inside) <= 5 && abs(2 * full.edge - full.inside) <= 5,
		"2x2 averaging must recover the thin bar and give the broad edge half coverage")

	r3d.SetDownscaleMode(.RGSS)
	fractional := supersampling_frame(ctx, &world, 1.5, {480, 360})
	assert(fractional.thin > 5 && fractional.thin < fractional.inside,
		"fractional supersampling must also resolve the thin bar with partial coverage")
	odd := supersampling_frame(ctx, &world, 1.26, {403, 302})
	assert(abs(odd.inside - native.inside) <= 2 && odd.background == native.background,
		"the resolve must handle an odd source width without changing flat colors")
	assert(supersampling_frame(ctx, &world, 1, {320, 240}) == native,
		"returning to 100% must restore native sampling")
}
