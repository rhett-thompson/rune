package main

import "core:fmt"
import "rune:ecs"
import bridge "rune:r3d_bridge"
import r3d "r3d:r3d"
import rl "vendor:raylib"

// Use the tilted block's contrasting edges to detect lost distortion or a
// change in texel selection during the final window copy.
validate_distortion_presentation :: proc(ctx: ^bridge.Context, world: ^ecs.World) {
	saved_mode, saved_scale := ctx.distortion_mode, ctx.render_scale
	defer ctx.distortion_mode = saved_mode
	defer bridge.set_render_scale(ctx, saved_scale)
	volumes := []bridge.Distortion_Volume{
		{position = {0, 40, 30}, radius = {46, 35, 11}, strength = 7},
		{position = {12, 38, 50}, radius = {21, 25, 12}, strength = 6},
		{position = {-55, -55, 30}, radius = {30, 15, 9}, strength = 8},
	}
	for scale in ([2]f32{0.5, 1}) {
		assert(bridge.set_render_scale(ctx, scale))
		frames: [4]rl.Image
		for mode, i in ([4]bridge.Distortion_Mode{.Disabled, .Full_Uniforms, .Used_Uniforms, .Used_Uniforms}) {
			ctx.distortion_mode = mode
			rl.BeginDrawing()
			rl.ClearBackground(rl.BLACK)
			assert(bridge.draw_scene_ex(ctx, world, nil, {
				background_color = rl.BLACK, distortion_volumes = volumes,
				material_time_override = true, color_only_presentation = i == 3,
			}))
			frames[i] = rl.LoadImageFromScreen()
			rl.EndDrawing()
		}
		changed, missed, copied := 0, 0, 0
		for y in 0..<frames[0].height {
			for x in 0..<frames[0].width {
				reference := rl.GetImageColor(frames[1], x, y)
				if rl.GetImageColor(frames[0], x, y) != reference {changed += 1}
				if rl.GetImageColor(frames[2], x, y) != reference {missed += 1}
				if rl.GetImageColor(frames[3], x, y) != reference {copied += 1}
			}
		}
		for frame in frames {rl.UnloadImage(frame)}
		fmt.printf("Scale %.1f, distorted pixels %d, tiled differences %d, color-only differences %d\n", scale, changed, missed, copied)
		assert(changed > 0 && missed == 0 && copied == 0)
	}
}

presentation_frame :: proc(ctx: ^bridge.Context, world: ^ecs.World, profile: ^ecs.PostProcessing, color_only: bool) -> rl.Image {
	rl.BeginDrawing()
	defer rl.EndDrawing()
	rl.ClearBackground(rl.BLACK)
	assert(bridge.draw_scene_ex(ctx, world, nil, {
		background_color = {38, 70, 144, 255}, post_processing_override = profile,
		color_only_presentation = color_only,
	}))
	return rl.LoadImageFromScreen()
}

// Compare the window and intermediate paths on graded colors and sloping
// edges. Static grain forces a FINAL stage after FXAA in the second pair.
validate_fxaa_presentation :: proc(ctx: ^bridge.Context, world: ^ecs.World) {
	saved_scale := ctx.render_scale
	defer bridge.set_render_scale(ctx, saved_scale)
	assert(bridge.set_render_scale(ctx, 1))
	profile := ecs.default_post_processing()
	profile.color.contrast = 1.1
	profile.color.saturation = 1.92
	profile.anti_aliasing = .disabled
	raw := presentation_frame(ctx, world, &profile, false)
	defer rl.UnloadImage(raw)
	profile.anti_aliasing = .fxaa
	plain := presentation_frame(ctx, world, &profile, false)
	defer rl.UnloadImage(plain)
	for grain in ([2]bool{false, true}) {
		profile.film_grain = {enabled = grain, intensity = 0.08, size = 2, speed = 0}
		reference := plain
		if grain {reference = presentation_frame(ctx, world, &profile, false)}
		defer if grain {rl.UnloadImage(reference)}
		window := presentation_frame(ctx, world, &profile, true)
		defer rl.UnloadImage(window)
		assert(r3d.GetAntiAliasingMode() == .FXAA)
		changed, different, peak := 0, 0, 0
		for y in 0..<window.height {
			for x in 0..<window.width {
				a := rl.GetImageColor(reference, x, y)
				b := rl.GetImageColor(window, x, y)
				if a != rl.GetImageColor(plain if grain else raw, x, y) {changed += 1}
				if a != b {
					different += 1
					peak = max(peak, abs(int(a.r) - int(b.r)), abs(int(a.g) - int(b.g)),
						abs(int(a.b) - int(b.b)), abs(int(a.a) - int(b.a)))
				}
			}
		}
		fmt.printf("Native FXAA, FINAL grain %t, effect pixels %d, window differences %d, peak %d\n", grain, changed, different, peak)
		assert(changed > 0, "each reference must show its filter")
		assert(different == 0, "window FXAA must preserve the reference color and subsequent FINAL effects")
	}
}
