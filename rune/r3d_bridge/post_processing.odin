package r3d_bridge

import "core:math"
import r3d "r3d:r3d"
import "rune:ecs"
import rl "vendor:raylib"

// A borrowed override replaces the complete selected profile without changing
// ECS state. Disabling it suppresses all profiles for the draw; nil keeps the
// ordinary camera/global selection rules.
scene_post_processing :: proc(world: ^ecs.World, camera: ecs.Entity, override: ^ecs.PostProcessing = nil) -> (ecs.PostProcessing, bool) {
	if override != nil {return override^, override.enabled && ecs.post_processing_valid(override^)}
	if world == nil {return {}, false}
	return ecs.active_post_processing(world, camera)
}

// A fixed pixel cap changes its world-space reach and close-range attenuation
// when the lens changes. Scale that cap by the same projection factor as the
// unbounded SSAO radius, so both quantities keep their ratio at a fixed depth.
@(private)
ssao_max_radius_for_lens :: proc(value:r3d.EnvSSAO,camera:rl.Camera3D,reference_fovy:f32) -> f32 {
	if !value.enabled || camera.projection!=.PERSPECTIVE {return value.maxRadius}
	if math.is_nan(reference_fovy) || math.is_inf(reference_fovy) || reference_fovy<=0 || reference_fovy>=180 {return value.maxRadius}
	if math.is_nan(camera.fovy) || math.is_inf(camera.fovy) || camera.fovy<=0 || camera.fovy>=180 {return value.maxRadius}
	if math.is_nan(value.maxRadius) || math.is_inf(value.maxRadius) || value.maxRadius<=0 {return value.maxRadius}
	if camera.fovy==reference_fovy {return value.maxRadius}
	scale:=math.tan(f64(reference_fovy)*math.PI/360)/math.tan(f64(camera.fovy)*math.PI/360)
	radius:=f32(f64(value.maxRadius)*scale)
	if math.is_nan(radius) || math.is_inf(radius) || radius<=0 {return value.maxRadius}
	return radius
}

// Convert without touching background, sky or ambient lighting. Returning a
// value also lets headless tools verify the renderer mapping without a GPU.
post_processing_environment :: proc(base: r3d.Environment, value: ecs.PostProcessing) -> r3d.Environment {
	env := base
	env.bloom = {
		mode = r3d.Bloom(value.bloom.mode),
		levels = value.bloom.levels,
		intensity = value.bloom.intensity,
		threshold = value.bloom.threshold,
		softThreshold = value.bloom.soft_threshold,
		filterRadius = value.bloom.filter_radius,
	}
	env.tonemap = {
		mode = r3d.Tonemap(value.tonemap.mode),
		exposure = value.tonemap.exposure,
		white = value.tonemap.white,
	}
	env.color = {
		brightness = value.color.brightness,
		contrast = value.color.contrast,
		saturation = value.color.saturation,
	}
	env.ssao = {
		enabled = value.ssao.enabled,
		sampleCount = value.ssao.sample_count,
		intensity = value.ssao.intensity,
		power = value.ssao.power,
		maxRadius = value.ssao.max_radius,
		radius = value.ssao.radius,
		bias = value.ssao.bias,
	}
	env.ssil = {
		enabled = value.ssil.enabled,
		sampleCount = value.ssil.sample_count,
		giIntensity = value.ssil.gi_intensity,
		aoIntensity = value.ssil.ao_intensity,
		aoPower = value.ssil.ao_power,
		maxRadius = value.ssil.max_radius,
		radius = value.ssil.radius,
		bias = value.ssil.bias,
	}
	env.ssgi = {
		enabled = value.ssgi.enabled,
		sliceCount = value.ssgi.slice_count,
		edgeFade = value.ssgi.edge_fade,
		distanceFalloff = value.ssgi.distance_falloff,
		normalRejection = value.ssgi.normal_rejection,
		intensity = value.ssgi.intensity,
		denoiseSteps = value.ssgi.denoise_steps,
	}
	env.ssr = {
		enabled = value.ssr.enabled,
		maxRaySteps = value.ssr.max_ray_steps,
		binarySteps = value.ssr.binary_steps,
		stepSize = value.ssr.step_size,
		thickness = value.ssr.thickness,
		maxDistance = value.ssr.max_distance,
		edgeFade = value.ssr.edge_fade,
	}
	env.fog = {
		mode = r3d.Fog(value.fog.mode) if (value.fog.enabled.(bool) or_else true) else .DISABLED,
		color = rl.Color{value.fog.color[0], value.fog.color[1], value.fog.color[2], value.fog.color[3]},
		start = value.fog.start,
		end = value.fog.end,
		density = value.fog.density,
		skyAffect = value.fog.sky_affect,
	}
	env.volumetricFog = {
		enabled = value.volumetric_fog.enabled,
		scatteringDensity = value.volumetric_fog.scattering_density,
		// The r3d binding keeps the upstream spelling of absorption.
		absortionDensity = value.volumetric_fog.absorption_density,
		scatteringColor = rl.Color{value.volumetric_fog.scattering_color[0], value.volumetric_fog.scattering_color[1], value.volumetric_fog.scattering_color[2], value.volumetric_fog.scattering_color[3]},
		anisotropy = value.volumetric_fog.anisotropy,
		emissionColor = rl.Color{value.volumetric_fog.emission_color[0], value.volumetric_fog.emission_color[1], value.volumetric_fog.emission_color[2], value.volumetric_fog.emission_color[3]},
		emissionEnergy = value.volumetric_fog.emission_energy,
		skyAffect = value.volumetric_fog.sky_affect,
		length = value.volumetric_fog.length,
		stepSize = value.volumetric_fog.step_size,
	}
	env.dof = {
		mode = .ENABLED if value.dof.enabled else .DISABLED,
		focusPoint = value.dof.focus_point,
		focusScale = value.dof.focus_scale,
		nearScale = value.dof.near_scale,
		maxBlurSize = value.dof.max_blur_size,
	}
	env.autoExposure = {
		enabled = value.auto_exposure.enabled,
		minEV = value.auto_exposure.min_ev,
		maxEV = value.auto_exposure.max_ev,
		exposureCompensation = value.auto_exposure.exposure_compensation,
		adaptationToBright = value.auto_exposure.adaptation_to_bright,
		adaptationToDark = value.auto_exposure.adaptation_to_dark,
	}
	return env
}

// Save the game-owned baseline only while a Rune profile owns these fields.
// Removing/disabling the last profile restores it; old code-only games remain
// free to configure r3d directly. Global r3d state is not a per-camera renderer.
apply_post_processing :: proc(ctx: ^Context, world: ^ecs.World, camera: ecs.Entity, override: ^ecs.PostProcessing = nil) {
	value, found := scene_post_processing(world, camera, override)
	apply_post_processing_value(ctx, value, found, false)
}

@(private)
apply_post_processing_value :: proc(ctx: ^Context, value: ecs.PostProcessing, found, cmaa2_active: bool) {
	when PRE_TRANSPARENCY_SHADERS_SUPPORTED {
		set_bloom_full_resolution(found && value.bloom.full_resolution)
	}

	ultra_smaa := found && value.anti_aliasing == .smaa_ultra
	if ultra_smaa {
		preset := r3d.GetAntiAliasingPreset()
		if ctx.post_processing_aa_preset == nil {ctx.post_processing_aa_preset = preset}
		if preset != .ULTRA {r3d.SetAntiAliasingPreset(.ULTRA)}
	} else if preset, saved := ctx.post_processing_aa_preset.?; saved {
		r3d.SetAntiAliasingPreset(preset)
		ctx.post_processing_aa_preset = nil
	}

	if !found {
		if ctx.post_processing_active {
			env := r3d.GetEnvironment()
			background, ambient := env.background, env.ambient
			env^ = ctx.post_processing_baseline
			env.background, env.ambient = background, ambient
			r3d.SetAntiAliasingMode(ctx.post_processing_aa)
			ctx.post_processing_active = false
		}
		return
	}
	if !ctx.post_processing_active {
		ctx.post_processing_baseline = r3d.GetEnvironment()^
		ctx.post_processing_aa = r3d.GetAntiAliasingMode()
		ctx.post_processing_active = true
	}
	env := r3d.GetEnvironment()
	env^ = post_processing_environment(env^, value)
	aa: r3d.AntiAliasingMode
	switch value.anti_aliasing {
	case .smaa_ultra: aa = .SMAA
	case .cmaa2: aa = .NONE if cmaa2_active else .SMAA
	case .disabled, .fxaa, .smaa: aa = r3d.AntiAliasingMode(value.anti_aliasing)
	}
	if r3d.GetAntiAliasingMode() != aa {r3d.SetAntiAliasingMode(aa)}
}

