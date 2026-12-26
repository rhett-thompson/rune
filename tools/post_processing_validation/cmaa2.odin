package main

import "core:fmt"
import "rune:ecs"
import bridge "rune:r3d_bridge"
import r3d "r3d:r3d"
import rl "vendor:raylib"

cmaa2_frame :: proc(ctx: ^bridge.Context, world: ^ecs.World, mode: ecs.Post_Anti_Aliasing) -> rl.Image {
	profile := ecs.default_post_processing()
	profile.anti_aliasing = mode
	rl.BeginDrawing()
	defer rl.EndDrawing()
	rl.ClearBackground(rl.BLACK)
	assert(bridge.draw_scene_ex(ctx, world, nil, {post_processing_override = &profile, background_color = rl.BLACK}))
	return rl.LoadImageFromScreen()
}

validate_cmaa2_runtime :: proc(ctx: ^bridge.Context, registry: ^ecs.Component_Registry) {
	world := ecs.init()
	defer ecs.destroy(&world)
	camera := ecs.create_entity(&world)
	assert(ecs.add(&world, registry, camera, ecs.Transform{position = {0, 0, 100}, scale = {1, 1, 1}}))
	assert(ecs.add(&world, registry, camera, ecs.Camera3D{up = {0, 1, 0}, fovy = 240, active = true, projection = .orthographic}))
	ambient := ecs.create_entity(&world)
	assert(ecs.add(&world, registry, ambient, ecs.AmbientLight{color = {255, 255, 255, 255}, intensity = 1}))
	block := ecs.create_entity(&world)
	assert(ecs.add(&world, registry, block, ecs.Transform{rotation = {0, 0, 14}, scale = {160, 80, 1}}))
	assert(ecs.add(&world, registry, block, ecs.MeshRenderer{primitive = "cube", color = {255, 255, 255, 255}}))
	validate_distortion_presentation(ctx, &world)
	validate_fxaa_presentation(ctx, &world)

	// Fill the caller's OUTPUT stage. All four passes must still execute while
	// the bridge draws CMAA2 and after switching back to native anti-aliasing.
	shader := r3d.LoadScreenShaderFromMemory(`void fragment() { COLOR = FetchColor(PIXCOORD) + vec3(0.0, 0.0, 0.05); }`)
	assert(shader != nil)
	defer r3d.UnloadScreenShader(shader)
	chain := [4]^r3d.ScreenShader{shader, shader, shader, shader}
	r3d.SetScreenShaderChain(.OUTPUT, raw_data(chain[:]), len(chain))
	defer r3d.SetScreenShaderChain(.OUTPUT, nil, 0)

	baseline := cmaa2_frame(ctx, &world, .disabled)
	defer rl.UnloadImage(baseline)
	background := rl.GetImageColor(baseline, 10, 10)
	assert(background.b >= 48 && background.b <= 54, "the caller's four output passes must be visible")

	when bridge.CMAA2_SUPPORTED {
		filtered := cmaa2_frame(ctx, &world, .cmaa2)
		defer rl.UnloadImage(filtered)
		assert(ctx.frame_stats.cmaa2_active && r3d.GetAntiAliasingMode() == .NONE,
			"CMAA2 must execute with native anti-aliasing disabled")
		assert(rl.GetImageColor(filtered, 10, 10) == background &&
			rl.GetImageColor(filtered, 160, 120) == rl.GetImageColor(baseline, 160, 120),
			"CMAA2 must preserve flat colors and the caller's output chain")
		changed := 0
		for y in 0..<baseline.height {
			for x in 0..<baseline.width {
				if rl.GetImageColor(filtered, x, y).r != rl.GetImageColor(baseline, x, y).r {changed += 1}
			}
		}
		fmt.printf("CMAA2 changed %d pixels on the tilted test block\n", changed)
		assert(changed > 0 && changed < 2000, "CMAA2 must filter staircase edges and preserve most pixels")
	}

	// Inject the cached shader-load failure and check the fallback against the
	// explicit native Ultra profile when the caller owns a different preset.
	saved_shader, saved_attempt := ctx.cmaa2_shader, ctx.cmaa2_attempted
	ctx.cmaa2_shader, ctx.cmaa2_attempted = nil, true
	defer {ctx.cmaa2_shader, ctx.cmaa2_attempted = saved_shader, saved_attempt}
	preset := r3d.GetAntiAliasingPreset()
	defer r3d.SetAntiAliasingPreset(preset)
	r3d.SetAntiAliasingPreset(.HIGH)
	fallback := cmaa2_frame(ctx, &world, .cmaa2)
	defer rl.UnloadImage(fallback)
	assert(!ctx.frame_stats.cmaa2_active && r3d.GetAntiAliasingMode() == .SMAA && r3d.GetAntiAliasingPreset() == .HIGH,
		"CMAA2 fallback must preserve the caller's native preset after drawing")
	ultra := cmaa2_frame(ctx, &world, .smaa_ultra)
	defer rl.UnloadImage(ultra)
	assert(r3d.GetAntiAliasingPreset() == .ULTRA)
	for y in 0..<baseline.height {
		for x in 0..<baseline.width {
			assert(rl.GetImageColor(fallback, x, y) == rl.GetImageColor(ultra, x, y), "fallback must draw SMAA Ultra")
		}
	}
	again := cmaa2_frame(ctx, &world, .disabled)
	defer rl.UnloadImage(again)
	assert(!ctx.frame_stats.cmaa2_active && rl.GetImageColor(again, 10, 10) == background,
		"switching filters must preserve the caller's output chain")
}
