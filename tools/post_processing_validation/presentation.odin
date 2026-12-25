package main

import "core:fmt"
import "rune:ecs"
import bridge "rune:r3d_bridge"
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
