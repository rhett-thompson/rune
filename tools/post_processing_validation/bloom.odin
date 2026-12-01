package main

import "core:fmt"
import "rune:ecs"
import bridge "rune:r3d_bridge"
import r3d "r3d:r3d"
import rl "vendor:raylib"

BLOOM_SAMPLE_RADIUS :: 64
Bloom_Line :: [2 * BLOOM_SAMPLE_RADIUS + 1]int

bloom_line :: proc(ctx: ^bridge.Context, w: ^ecs.World, x: i32) -> Bloom_Line {
	bridge.apply_post_processing(ctx, w, 0)
	// One world unit covers one framebuffer pixel with this orthographic lens.
	camera := rl.Camera3D{
		position = {0, 0, 100}, target = {}, up = {0, 1, 0},
		fovy = 240, projection = .ORTHOGRAPHIC,
	}
	emitter := r3d.MATERIAL_BASE
	emitter.albedo.color = rl.BLACK
	emitter.emission.color = rl.WHITE
	emitter.emission.energy = 8

	rl.BeginDrawing()
	rl.ClearBackground(rl.BLACK)
	r3d.Begin(camera)
	r3d.DrawMeshEx(ctx.cube, emitter, {f32(x - 160) + 0.5, 0, 0}, rl.Quaternion(1), {1, 96, 1})
	r3d.End()
	image := rl.LoadImageFromScreen()
	rl.EndDrawing()
	defer rl.UnloadImage(image)
	assert(image.width == 320 && image.height == 240, "bloom fixture needs its 1:1 pixel mapping")

	line: Bloom_Line
	for &sum, i in line {
		for y in 108..<132 {
			sum += int(rl.GetImageColor(image, x + i32(i) - BLOOM_SAMPLE_RADIUS, i32(y)).r)
		}
		sum /= 24
	}
	return line
}

bloom_phase_error :: proc(even, odd: Bloom_Line) -> int {
	error: int
	for offset in -4..=4 {
		if offset == 0 {continue}
		i := BLOOM_SAMPLE_RADIUS + offset
		error += abs(even[i] - odd[i])
	}
	return error
}

bloom_outer_halo :: proc(line: Bloom_Line) -> (sum, radius: int) {
	for offset in 6..=BLOOM_SAMPLE_RADIUS {
		left, right := line[BLOOM_SAMPLE_RADIUS - offset], line[BLOOM_SAMPLE_RADIUS + offset]
		sum += left + right
		if min(left, right) >= 6 {radius = offset}
	}
	return sum, radius
}

validate_bloom_resolution_runtime :: proc(ctx: ^bridge.Context, w: ^ecs.World, registry: ^ecs.Component_Registry, e: ecs.Entity) {
	environment := r3d.GetEnvironment()
	environment.background.color = rl.BLACK
	profile := ecs.default_post_processing()
	profile.anti_aliasing = .disabled
	profile.bloom.intensity = 0.35
	profile.bloom.threshold = 0.65
	profile.bloom.soft_threshold = 0.7
	profile.bloom.filter_radius = 2.5
	profile.bloom.levels = 0
	assert(ecs.add(w, registry, e, profile))
	off := bloom_line(ctx, w, 160)
	fmt.printf("Bloom disabled, HDR emitter and neighboring display values %v\n", off[BLOOM_SAMPLE_RADIUS - 4:BLOOM_SAMPLE_RADIUS + 5])
	assert(off[BLOOM_SAMPLE_RADIUS] > 200 && off[BLOOM_SAMPLE_RADIUS - 1] <= 2 && off[BLOOM_SAMPLE_RADIUS + 1] <= 2,
		"the bloom fixture draws a one-pixel-wide HDR emitter with no halo")

	profile.bloom.mode = .additive
	assert(ecs.set(w, e, profile))
	half_even, half_odd := bloom_line(ctx, w, 160), bloom_line(ctx, w, 161)
	profile.bloom.full_resolution = true
	assert(ecs.set(w, e, profile))
	full_even, full_odd := bloom_line(ctx, w, 160), bloom_line(ctx, w, 161)
	half_phase_error := bloom_phase_error(half_even, half_odd)
	full_phase_error := bloom_phase_error(full_even, full_odd)
	fmt.printf("Thin emitter bloom phase error in display code values, half %d and full %d\n", half_phase_error, full_phase_error)
	assert(full_even[BLOOM_SAMPLE_RADIUS + 1] > 5 && full_even[BLOOM_SAMPLE_RADIUS - 1] > 5,
		"full bloom must still illuminate pixels beside the emitter")
	assert(full_phase_error + 2 < half_phase_error,
		"full-resolution bloom must reduce halo changes when the scene shifts by one pixel")

	profile.bloom.levels = 0.375
	assert(ecs.set(w, e, profile))
	// Its first frame after allocation must be independent of a prior half-resolution pass.
	r3d.SetResolution(322, 240)
	r3d.SetResolution(320, 240)
	full_broad := bloom_line(ctx, w, 160)
	profile.bloom.full_resolution = false
	assert(ecs.set(w, e, profile))
	half_broad := bloom_line(ctx, w, 160)
	full_sum, full_radius := bloom_outer_halo(full_broad)
	half_sum, half_radius := bloom_outer_halo(half_broad)
	fmt.printf("Wide bloom outer halo, half sum %d radius %d px, full sum %d radius %d px\n", half_sum, half_radius, full_sum, full_radius)
	assert(half_radius > 6 && half_radius < BLOOM_SAMPLE_RADIUS && full_radius < BLOOM_SAMPLE_RADIUS &&
		abs(full_radius - half_radius) <= 1 && abs(full_sum - half_sum) <= max(24, half_sum / 5),
		"full-resolution bloom must preserve the coarse halo budget and approximate width")

	profile.bloom.levels = 0
	assert(ecs.set(w, e, profile))
	assert(bloom_line(ctx, w, 160) == half_even, "returning to half resolution must restore the original halo")
	profile.bloom.mode = .disabled
	profile.bloom.full_resolution = true
	assert(ecs.set(w, e, profile))
	assert(bloom_line(ctx, w, 160) == off, "full resolution must not bypass the bloom toggle")
}
