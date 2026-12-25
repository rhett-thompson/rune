package r3d_bridge

import "core:path/filepath"
import "core:strings"
import r3d "r3d:r3d"
import "rune:assets"
import "rune:ecs"
import "rune:jobs"
import "rune:profile"
import "rune:render"
import "rune:shadows"
import rl "vendor:raylib"
import "vendor:raylib/rlgl"

Scene3D_Settings :: struct {
	particle_batches: []Particle3D_Batch,
	// Optional caller-owned screen pass after height fog and before alpha
	// blending. Borrowed for this draw on PRE_TRANSPARENCY_SHADERS_SUPPORTED targets.
	pre_transparency_shader: ^r3d.ScreenShader,
	// Borrowed world-axis ellipsoids of air distortion, composed after world
	// transparency and before the foreground overlay and HDR post processing.
	distortion_volumes: []Distortion_Volume,
	// Render borrowed camera-local color/emission textures before the scene pass.
	// They join scene HDR color before bloom, output conversion and final effects,
	// retaining their own depth instead of replacing the world depth buffer.
	scene_overlay: Scene_Overlay_Draw,
	scene_overlay_data: rawptr,
	// By default time-enabled material shaders follow raylib's elapsed seconds.
	// An explicit override supports a paused simulation or reproducible captures.
	material_time: f32,
	material_time_override: bool,
	// Borrowed complete profile for this draw. Nil selects the active ECS profile.
	// This does not edit any authored component; disabled/invalid overrides disable
	// profile effects for this draw instead of falling back to the ECS profile.
	post_processing_override: ^ecs.PostProcessing,
	// Optional widest perspective lens for stable scene sampling. Present a
	// centered crop at the active camera's visible FOV; zero uses that FOV directly.
	sampling_fovy: f32,
	// Keep the SSAO screen-radius limit at a reference perspective lens during
	// FOV animation. Zero retains the profile's fixed screen-space limit.
	ssao_reference_fovy: f32,
	grid_slices:      i32,
	grid_spacing:     f32,
	draw_colliders:   bool,
	background_color: rl.Color,
	// The caller will not depth-test any more 3D geometry against this view.
	// Allow the final window copy to omit depth. Internal scene depth is unchanged.
	color_only_presentation: bool,
}

Model_Asset :: struct {
	model:    r3d.Model,
	revision: u64,
	animations: r3d.AnimationLib,
	animations_loaded: bool,
	animations_attempted: bool,
	animation_sources_revision: u64,
}

R3D_Material_Asset :: struct {
	material:       r3d.Material,
	signature:      u64,
	asset_revision: u64,
	// Advances only when a complete GPU material is installed. Attempted
	// fingerprints can advance after failures while these resources stay live.
	installed_revision: u64,
	dependency_fingerprint, path_revision: u64,
	orm_manager: ^assets.Asset_Manager,
	orm_key: u64,
	authored: bool,
	source_manager: ^assets.Asset_Manager,
	owns_albedo:    bool,
	owns_emission:  bool,
	owns_normal:    bool,
	owns_orm:       bool,
	owns_shader:    bool,
	shader_time:    bool,
}

Context :: struct {
	// Advances when an installed model can change scene query bounds.
	model_bounds_version: u64,
	// Borrowed, optional CPU pool. Batch barriers precede World/GPU mutations.
	worker_pool: ^jobs.Pool,
	material_reloads: map[string]^Material_Reload_Request,
	material_reload_retries: map[^assets.Asset_Manager]bool,
	material_reload_tick: u64,
	material_reload_uploads: int,
	// Force immediate owner-thread material replacement while retaining the
	// pool for geometry. Change between draws; pending inputs remain owned.
	material_reload_synchronous: bool,
	instancing_enabled: bool,
	// Reject undeformed stock props before main-view material submission.
	// Leave off for native probe captures that need off-camera geometry.
	prop_frustum_culling_enabled: bool,
	prop_batches: map[Prop_Batch_Key]Prop_Batch,
	prop_buffer_pool: [dynamic]r3d.InstanceBuffer,
	particle_billboards: Particle_Billboard_Renderer,
	prop_sources: map[ecs.Entity]Prop_Source,
	prop_source_manager: ^assets.Asset_Manager,
	prop_material_revision: u64,
	prop_batches_ready: bool,
	gpu_timing_enabled: bool,
	gpu_timing: Gpu_Timing,
	// Compare material, primitive-render, and light caches against old behavior.
	render_optimizations_disabled: bool,
	render_cache: Render_Cache,
	light_properties: map[ecs.Entity]Light_Properties,
	light_sync_frame: u64,
	// Compare against the original per-mesh submission path when profiling.
	static_optimizations_disabled: bool,
	// Conservative CPU occlusion of static meshes/local lights; opt in per game.
	occlusion_enabled: bool,
	// Probe periodically when occlusion has recently hidden nothing. Skipped
	// moving views retain all meshes/lights instead of reusing an old proof.
	occlusion_adaptive_enabled: bool,
	occlusion: Occlusion_State,
	frame_stats: Render_Stats,
	static_frame: u64,
	static_nodes: map[ecs.Entity]Static_Transform_Node,
	static_groups: map[ecs.Entity]Static_Draw_Group,
	// Master switch; does not mutate any authored light or profile settings.
	shadows_disabled: bool,
	scene_shadow_defaults: map[ecs.Entity]shadows.Settings,
	scene_shadow_settings: map[ecs.Entity]shadows.Settings,
	cloud_volumes: Cloud_Volume_Renderer,
	cloud_volumes_disabled: bool,
	static_meshes: map[ecs.Entity]Static_Mesh_Cache,
	static_mesh_generation: u32,
	detail_meshes: [3]r3d.Mesh,
	terrain_shaders: [3]^r3d.SurfaceShader,
	terrain_layers: map[string]Terrain_Layer_Asset,
	animation_sources: [dynamic]Model_Animation_Source,
	animation_source_version: u64,
	skybox: Skybox_Cache,
	terrains: map[ecs.Entity]Terrain_Cache,
	terrain_world_generation: u32,
	post_processing_active:   bool,
	post_processing_baseline: r3d.Environment,
	post_processing_aa:       r3d.AntiAliasingMode,
	post_processing_aa_preset: Maybe(r3d.AntiAliasingPreset),
	cmaa2_shader: ^r3d.ScreenShader,
	cmaa2_attempted: bool,
	height_fog_shader:        ^r3d.ScreenShader,
	height_fog_attempted:     bool,
	film_grain_shader: ^r3d.ScreenShader,
	film_grain_attempted: bool,
	scene_overlay_shader: ^r3d.ScreenShader,
	scene_overlay_attempted: bool,
	light_shafts_shader: ^r3d.ScreenShader,
	light_shafts_attempted: bool,
	filtered_depth: Depth_Pass3D,
	filtered_depth_prop_cache_disabled: bool,
	depth_prop_frustum: Depth_Prop_Frustum,
	distortion_shader: ^r3d.ScreenShader,
	distortion_tiles: rl.Texture2D,
	distortion_attempted: bool,
	distortion_mode: Distortion_Mode, // Compare uniform writes or disable distortion for diagnostics.
	// Follow the window framebuffer by default; disable for a fixed internal resolution.
	match_framebuffer: bool,
	// Internal resolution relative to the physical framebuffer; defaults to one.
	// Used only when match_framebuffer is true. Change through set_render_scale.
	render_scale: f32,
	render_limits: [2]i32,
	root:             string,
	cube:             r3d.Mesh,
	cube_no_shadow:   r3d.Mesh,
	plane:            r3d.Mesh,
	plane_no_shadow:  r3d.Mesh,
	quad:             r3d.Mesh,
	quad_no_shadow:   r3d.Mesh,
	sphere:           r3d.Mesh,
	sphere_no_shadow: r3d.Mesh,
	models:           map[string]Model_Asset,
	barycentric_models: map[string]bool,
	animation_players: map[ecs.Entity]Model_Player,
	// Last animation preparation, including update calls and zero-delta draws.
	animation_stats: Animation_Stats,
	animation_world_generation: u32,
	r3d_materials:    map[string]R3D_Material_Asset,
	retained_paths:   map[string]string,
	scene_lights:     map[ecs.Entity]r3d.Light,
	world_generation: u32,
	initialized:      bool,
}

is_available :: proc() -> bool {
	return true
}

init :: proc(root: string, width, height: i32, settings: render.Settings_3D = render.Default_Settings_3D, worker_pool: ^jobs.Pool = nil) -> (Context, bool) {
	if !render.settings_3d_valid(settings) {return {}, false}
	// Set every type on each initialization so a new renderer starts with its
	// own settings. R3D clamps hints to the active GPU's texture-size limit.
	r3d.SetHint(.SHADOW_DIR_SIZE, settings.shadows.directional_resolution)
	r3d.SetHint(.SHADOW_SPOT_SIZE, settings.shadows.spot_resolution)
	r3d.SetHint(.SHADOW_OMNI_SIZE, settings.shadows.omni_resolution)
	if !r3d.Init(width, height) {return {}, false}
	r3d.SetAntiAliasingMode(.FXAA)
	result := Context {
		worker_pool = worker_pool,
		scene_shadow_defaults = make(map[ecs.Entity]shadows.Settings),
		scene_shadow_settings = make(map[ecs.Entity]shadows.Settings),
		light_properties = make(map[ecs.Entity]Light_Properties),
		static_meshes = make(map[ecs.Entity]Static_Mesh_Cache),
		static_nodes = make(map[ecs.Entity]Static_Transform_Node),
		static_groups = make(map[ecs.Entity]Static_Draw_Group),
		terrain_layers = make(map[string]Terrain_Layer_Asset),
		match_framebuffer = true,
		render_scale = 1,
		render_limits = render_target_limits(),
		terrains = make(map[ecs.Entity]Terrain_Cache),
		cube             = r3d.GenMeshCube(1, 1, 1),
		cube_no_shadow   = r3d.GenMeshCube(1, 1, 1),
		plane            = r3d.GenMeshPlane(1, 1, 1, 1),
		plane_no_shadow  = r3d.GenMeshPlane(1, 1, 1, 1),
		quad             = r3d.GenMeshQuad(1, 1, 1, 1, {0,0,1}),
		quad_no_shadow   = r3d.GenMeshQuad(1, 1, 1, 1, {0,0,1}),
		sphere           = r3d.GenMeshSphere(1, 24, 32),
		sphere_no_shadow = r3d.GenMeshSphere(1, 24, 32),
		models           = make(map[string]Model_Asset),
		barycentric_models = make(map[string]bool),
		animation_players = make(map[ecs.Entity]Model_Player),
		r3d_materials    = make(map[string]R3D_Material_Asset),
		retained_paths   = make(map[string]string),
		scene_lights     = make(map[ecs.Entity]r3d.Light),
		initialized      = true,
	}
	result.root = retain_path(&result, root)
	result.cube.shadowCastMode = .ON_DOUBLE_SIDED
	result.sphere.shadowCastMode = .ON_DOUBLE_SIDED
	result.cube_no_shadow.shadowCastMode = .DISABLED
	result.plane_no_shadow.shadowCastMode = .DISABLED
	result.quad.shadowCastMode = .ON_DOUBLE_SIDED
	result.quad_no_shadow.shadowCastMode = .DISABLED
	result.sphere_no_shadow.shadowCastMode = .DISABLED
	return result, true
}

shutdown :: proc(ctx: ^Context) {
	if !ctx.initialized {return}
	release_material_jobs(ctx)
	release_gpu_timing(ctx)
	release_render_cache(ctx)
	release_prop_buffer_pool(ctx)
	release_particle_billboards(ctx)
	release_static_meshes(ctx)
	delete(ctx.static_meshes)
	delete(ctx.static_nodes)
	delete(ctx.static_groups)
	release_terrains(ctx)
	for mesh in ctx.detail_meshes {if r3d.IsMeshValid(mesh) {r3d.UnloadMesh(mesh)}}
	for shader in ctx.terrain_shaders {if shader!=nil {r3d.UnloadSurfaceShader(shader)}}
	for _, layer in ctx.terrain_layers {rl.UnloadTexture(layer.texture)}
	delete(ctx.terrain_layers)
	delete(ctx.terrains)
	release_skybox(ctx)
	release_cloud_volumes(ctx)
	if ctx.height_fog_shader != nil {r3d.UnloadScreenShader(ctx.height_fog_shader)}
	ctx.height_fog_shader = nil
	ctx.height_fog_attempted = false
	if ctx.film_grain_shader!=nil {r3d.UnloadScreenShader(ctx.film_grain_shader)}
	ctx.film_grain_shader=nil
	ctx.film_grain_attempted=false
	if ctx.cmaa2_shader != nil {r3d.UnloadScreenShader(ctx.cmaa2_shader)}
	ctx.cmaa2_shader = nil
	ctx.cmaa2_attempted = false
	if ctx.scene_overlay_shader!=nil {r3d.UnloadScreenShader(ctx.scene_overlay_shader)}
	ctx.scene_overlay_shader=nil
	ctx.scene_overlay_attempted=false
	if ctx.light_shafts_shader!=nil {r3d.UnloadScreenShader(ctx.light_shafts_shader)}
	ctx.light_shafts_shader=nil
	ctx.light_shafts_attempted=false
	destroy_depth_pass_3d(&ctx.filtered_depth)
	if ctx.distortion_shader!=nil {r3d.UnloadScreenShader(ctx.distortion_shader)}
	if ctx.distortion_tiles.id!=0 {rl.UnloadTexture(ctx.distortion_tiles)}
	ctx.distortion_tiles={}
	ctx.distortion_shader=nil
	ctx.distortion_attempted=false
	destroy_scene_lights(ctx)
	destroy_animation_players(ctx)
	for _, asset in ctx.models {
		if asset.animations_loaded {r3d.UnloadAnimationLib(asset.animations)}
		r3d.UnloadModel(asset.model, false)
	}
	for _, asset in ctx.r3d_materials {
		unload_owned_material_maps(asset)
	}
	if r3d.IsMeshValid(ctx.cube) {r3d.UnloadMesh(ctx.cube)}
	if r3d.IsMeshValid(ctx.cube_no_shadow) {r3d.UnloadMesh(ctx.cube_no_shadow)}
	if r3d.IsMeshValid(ctx.plane) {r3d.UnloadMesh(ctx.plane)}
	if r3d.IsMeshValid(ctx.plane_no_shadow) {r3d.UnloadMesh(ctx.plane_no_shadow)}
	if r3d.IsMeshValid(ctx.quad) {r3d.UnloadMesh(ctx.quad)}
	if r3d.IsMeshValid(ctx.quad_no_shadow) {r3d.UnloadMesh(ctx.quad_no_shadow)}
	if r3d.IsMeshValid(ctx.sphere) {r3d.UnloadMesh(ctx.sphere)}
	if r3d.IsMeshValid(ctx.sphere_no_shadow) {r3d.UnloadMesh(ctx.sphere_no_shadow)}
	delete(ctx.models)
	delete(ctx.barycentric_models)
	delete(ctx.animation_players)
	delete(ctx.animation_sources)
	delete(ctx.r3d_materials)
	delete(ctx.scene_lights)
	delete(ctx.scene_shadow_defaults)
	delete(ctx.scene_shadow_settings)
	delete(ctx.light_properties)
	destroy_retained_paths(ctx)
	when PRE_TRANSPARENCY_SHADERS_SUPPORTED {set_bloom_full_resolution(false)}
	r3d.Close()
	ctx^ = {}
}

draw_scene :: proc(
	ctx: ^Context,
	world: ^ecs.World,
	asset_manager: ^assets.Asset_Manager,
) -> bool {
	return draw_scene_ex(ctx, world, asset_manager, {})
}

draw_scene_ex :: proc(
	ctx: ^Context,
	world: ^ecs.World,
	asset_manager: ^assets.Asset_Manager,
	settings: Scene3D_Settings,
) -> bool {
	return draw_scene_internal(ctx,world,asset_manager,settings,{})
}

// Normal scene visibility and depth stay intact. The optional filter selects
// an auxiliary depth view for screen-space occlusion consumers.
draw_scene_with_filtered_depth :: proc(ctx:^Context,world:^ecs.World,asset_manager:^assets.Asset_Manager,settings:Scene3D_Settings,filter:Depth_Pass_Filter) -> bool {
	return draw_scene_internal(ctx,world,asset_manager,settings,filter)
}

@(private)
draw_scene_internal :: proc(ctx:^Context,world:^ecs.World,asset_manager:^assets.Asset_Manager,settings:Scene3D_Settings,filter:Depth_Pass_Filter) -> bool {
	started:=rl.GetTime()
	ctx.frame_stats={}
	ctx.filtered_depth.valid=false
	if !ctx.initialized {return false}
	pump_material_jobs(ctx)
	prepare_gpu_timing(ctx)
	framebuffer := [2]i32{rl.GetRenderWidth(), rl.GetRenderHeight()}
	supersampled := false
	if ctx.match_framebuffer {
		size := scaled_framebuffer_dimensions(framebuffer, ctx.render_scale, ctx.render_limits)
		width, height := size[0], size[1]
		supersampled = width > framebuffer[0] || height > framebuffer[1]
		current_width, current_height: i32
		r3d.GetResolution(&current_width, &current_height)
		if width > 0 && height > 0 && (width != current_width || height != current_height) {
			r3d.SetResolution(width, height)
		}
	}
	prepare_terrains(ctx,world,asset_manager)
	prepare_static_meshes(ctx,world)
	prepare_animations(ctx, world, asset_manager, 0, false)
	entity, camera_component, found := ecs.active_camera_3d(world)
	profile, has_profile := scene_post_processing(world, entity, settings.post_processing_override)
	cmaa2_requested := has_profile && profile.anti_aliasing == .cmaa2
	cmaa2_active := found && cmaa2_requested && prepare_cmaa2(ctx)
	apply_post_processing_value(ctx, profile, has_profile, cmaa2_active)
	if !found {release_skybox(ctx); return false}
	camera,has_transform:=scene_camera_3d(world,entity,camera_component)
	if !has_transform {release_skybox(ctx); return false}
	visible_camera:=camera
	sampling_camera,viewport,sampling_projection:=scene_sampling_projection(camera,settings.sampling_fovy,framebuffer)
	camera=sampling_camera
	native,clip_valid:=native_camera_3d(camera,camera_component.near,camera_component.far)
	if !clip_valid {release_skybox(ctx); return false}
	// Present the crop continuously between source pixels. Native nearest
	// upscaling otherwise makes contact bands jump during lens animation.
	upscale_mode:=r3d.GetUpscaleMode()
	if sampling_projection {r3d.SetUpscaleMode(.LINEAR)}
	defer if sampling_projection {r3d.SetUpscaleMode(upscale_mode)}
	// Apply after profile selection and restore after this draw. Never accumulate
	// the correction in native state or change the authored ECS profile.
	environment:=r3d.GetEnvironment()
	ssao_max_radius:=environment.ssao.maxRadius
	environment.ssao.maxRadius=ssao_max_radius_for_lens(environment.ssao,camera,settings.ssao_reference_fovy)
	defer environment.ssao.maxRadius=ssao_max_radius
	if ctx.world_generation != world.generation {
		destroy_scene_lights(ctx)
		ctx.world_generation = world.generation
	}
	apply_background(settings)
	apply_skybox(ctx, world, asset_manager, entity)
	apply_ambient(world)
	create_scene_lights(ctx, world, asset_manager)
	// Raylib texture modes must finish before R3D begins its own render session.
	// The callback may use a separate lens and depth buffer for foreground models.
	overlay_enabled:=prepare_scene_overlay(ctx,asset_manager,settings,viewport,sampling_projection)
	// The auxiliary view must finish before native scene depth is produced.
	// Missing/ineffective filters use the original path without another view.
	shafts_enabled:=prepare_light_shafts(ctx,world,asset_manager,entity,camera,settings.post_processing_override)
	// Include auxiliary depth and the main view in one asynchronous GPU interval.
	// Overlay views have already finished; game UI and presentation follow later.
	gpu_slot:=begin_gpu_timing(ctx)
	geometry_prepared:=false
	material_settings:=settings
	filter_effective:=shafts_enabled && depth_pass_filter_effective(world,filter)
	if filter_effective && depth_pass_exclusions_outside_view(ctx,world,asset_manager,filter,camera,native,viewport,framebuffer) {
		ctx.frame_stats.filtered_depth_frustum_skipped=true
		filter_effective=false
	}
	if filter_effective {
		material_settings.material_time=f32(started) if !settings.material_time_override else settings.material_time
		material_settings.material_time_override=true
		depth_started:=rl.GetTime()
		prepare_static_groups(ctx,world)
		prepare_render_cache(ctx,world)
		geometry_prepared=true
		if render_scene_depth_internal(&ctx.filtered_depth,ctx,world,asset_manager,native,filter,material_settings.material_time,true) {
			ctx.frame_stats.filtered_depth_passes=1
			assets.resolve_asset_failure(asset_manager,"","Depth_Pass_Filter","")
		} else {
			// Keep the main frame visible without presenting an incorrectly masked effect.
			shafts_enabled=false
			assets.report_failure(asset_manager,{kind=.PostProcessing,field="Depth_Pass_Filter",detail="could not render the requested filtered scene depth; occlusion effect skipped"})
		}
		ctx.frame_stats.filtered_depth_cpu_ms=(rl.GetTime()-depth_started)*1000
	} else {
		assets.resolve_asset_failure(asset_manager,"","Depth_Pass_Filter","")
	}

	r3d.BeginPro({camera=native,viewport=viewport})
	prepare_cloud_volumes(ctx,world,asset_manager,camera,entity,settings.post_processing_override)
	static_started:=rl.GetTime()
	draw_static_meshes(ctx,world,asset_manager,camera,prepared=geometry_prepared)
	ctx.frame_stats.static_cpu_ms=(rl.GetTime()-static_started)*1000
	cull_scene_lights(ctx)
	draw_terrains(ctx,world,asset_manager)
	draw_terrain_details(ctx,world,asset_manager,camera.position)
	if ctx.render_optimizations_disabled {
		for root in ecs.root_entities(world) {draw_entity_tree(ctx,world,asset_manager,root,identity_transform(),.Plane_Only)}
		for root in ecs.root_entities(world) {draw_entity_tree(ctx,world,asset_manager,root,identity_transform(),.Non_Plane)}
	} else {
		draw_cached_entities(ctx,world,asset_manager,prepared=geometry_prepared)
	}
	draw_particles_3d(ctx,asset_manager,settings.particle_batches,camera)
	// Fog the opaque background before alpha clouds. Their own ray samples
	// integrate height fog only up to the sample, never to the sky behind them.
	chain: [4]^r3d.ScreenShader
	count: i32
	if prepare_moon_disk(ctx) {chain[count] = ctx.skybox.moon_shader; count += 1}
	if shafts_enabled {
		set_light_shaft_occlusion_depth(ctx,ctx.filtered_depth.target.texture if ctx.filtered_depth.valid else rl.Texture2D{})
		chain[count]=ctx.light_shafts_shader;count+=1
	}
	if prepare_height_fog(ctx, world, asset_manager, entity, settings.post_processing_override) {chain[count] = ctx.height_fog_shader; count += 1}
	when PRE_TRANSPARENCY_SHADERS_SUPPORTED {
		if settings.pre_transparency_shader != nil {
			chain[count] = settings.pre_transparency_shader
			count += 1
		}
	}
	if count > 0 {set_pre_transparency_shader_chain(raw_data(chain[:]),count)}
	grain_enabled:=prepare_film_grain(ctx,world,asset_manager,entity,settings.post_processing_override)
	if grain_enabled {r3d.SetScreenShaderChain(.FINAL, &ctx.film_grain_shader, 1)}
	distortion_enabled:=prepare_distortion(ctx,asset_manager,settings,camera)
	// Native stages hold four passes. Compatibility targets can need three
	// atmosphere passes plus distortion and overlay, so spill only the final
	// foreground composition into POST rather than dropping a pass.
	scene_chain: [5]^r3d.ScreenShader
	scene_count: i32
	when !PRE_TRANSPARENCY_SHADERS_SUPPORTED {copy(scene_chain[:count],chain[:count]); scene_count=count}
	if distortion_enabled {scene_chain[scene_count]=ctx.distortion_shader; scene_count+=1}
	if overlay_enabled {scene_chain[scene_count]=ctx.scene_overlay_shader; scene_count+=1}
	if distortion_enabled || overlay_enabled {r3d.SetScreenShaderChain(.SCENE,raw_data(scene_chain[:]),min(scene_count,4))}
	compatibility_overlay_post:=scene_count>4
	if compatibility_overlay_post {r3d.SetScreenShaderChain(.POST,&ctx.scene_overlay_shader,1)}
	backend_started:=rl.GetTime()
	update_material_shader_time(ctx, material_settings, backend_started)
	// For a full-frame 200% draw, the linear resolve averages four samples
	// per output pixel and presents the scene depth for later 3D draws.
	downscale_mode := r3d.GetDownscaleMode()
	if supersampled {r3d.SetDownscaleMode(.LINEAR)}
	cmaa2_fallback := cmaa2_requested && !cmaa2_active
	previous_aa_preset: r3d.AntiAliasingPreset
	if cmaa2_fallback {
		previous_aa_preset = r3d.GetAntiAliasingPreset()
		r3d.SetAntiAliasingPreset(.ULTRA)
	}
	when CMAA2_SUPPORTED {
		previous: ^r3d.ScreenShader
		if cmaa2_active {
			previous = swap_output_anti_aliasing_shader(ctx.cmaa2_shader)
		}
		if settings.color_only_presentation && settings.grid_slices <= 0 && !settings.draw_colliders {
			end_color_only()
		} else {r3d.End()}
		if cmaa2_active {swap_output_anti_aliasing_shader(previous)}
	} else {r3d.End()}
	if cmaa2_fallback {r3d.SetAntiAliasingPreset(previous_aa_preset)}
	ctx.frame_stats.cmaa2_active = cmaa2_active
	if supersampled {r3d.SetDownscaleMode(downscale_mode)}
	end_gpu_timing(ctx,gpu_slot)
	ctx.frame_stats.backend_cpu_ms=(rl.GetTime()-backend_started)*1000
	if count > 0 {set_pre_transparency_shader_chain(nil,0)}
	if grain_enabled {r3d.SetScreenShaderChain(.FINAL, nil, 0)}
	if distortion_enabled || overlay_enabled {r3d.SetScreenShaderChain(.SCENE, nil, 0)}
	if compatibility_overlay_post {r3d.SetScreenShaderChain(.POST,nil,0)}
	draw_debug_overlays(world, visible_camera, settings, native)
	finish_occlusion_frame(ctx)
	ctx.frame_stats.scene_cpu_ms=(rl.GetTime()-started)*1000
	return true
}

Render_Pass :: enum {
	Plane_Only,
	Non_Plane,
}

draw_entity_tree :: proc(
	ctx: ^Context,
	world: ^ecs.World,
	asset_manager: ^assets.Asset_Manager,
	entity: ecs.Entity,
	parent: ecs.Transform,
	pass: Render_Pass,
) {
	if !ecs.is_enabled(world, entity) {return}
	local := parent
	if transform, has_transform := ecs.get_transform(world, entity); has_transform {
		local = ecs.compose_transform_3d(parent, transform)
	}
	draw_entity(ctx, world, asset_manager, entity, local, pass)
	for child in ecs.child_entities(world, entity) {
		draw_entity_tree(ctx, world, asset_manager, child, local, pass)
	}
}

draw_entity :: proc(
	ctx: ^Context,
	world: ^ecs.World,
	asset_manager: ^assets.Asset_Manager,
	entity: ecs.Entity,
	transform: ecs.Transform,
	pass: Render_Pass,
	render_matrix: ^rl.Matrix = nil,
) {
	if pass==.Non_Plane {draw_cloud_volume(ctx,world,entity,transform,render_matrix)}
	mesh, has_mesh := ecs.get_mesh_renderer(world, entity)
	if has_mesh && mesh.primitive == "cube" {
		if pass != .Non_Plane {return}
		material := mesh_renderer_material(ctx, asset_manager, mesh)
		cube := ctx.cube if mesh.shadows else ctx.cube_no_shadow
		ctx.frame_stats.prop_draws+=1
		if render_matrix!=nil {
			r3d.DrawMeshPro(cube,material,render_matrix^)
		} else if is_unrotated(transform) && is_uniform_scale(transform.scale) {
			r3d.DrawMesh(cube, material, transform.position, transform.scale[0])
		} else {
			r3d.DrawMeshEx(
				cube,
				material,
				transform.position,
				rotation_quaternion(transform),
				transform.scale,
			)
		}
	}
	if has_mesh && mesh.primitive == "plane" {
		if pass != .Plane_Only {return}
		material := mesh_renderer_material(ctx, asset_manager, mesh)
		plane := ctx.plane if mesh.shadows else ctx.plane_no_shadow
		ctx.frame_stats.prop_draws+=1
		if render_matrix!=nil {
			r3d.DrawMeshPro(plane,material,render_matrix^)
		} else if is_unrotated(transform) && transform.scale[0] == transform.scale[2] {
			r3d.DrawMesh(plane, material, transform.position, transform.scale[0])
		} else {
			r3d.DrawMeshEx(
				plane,
				material,
				transform.position,
				rotation_quaternion(transform),
				transform.scale,
			)
		}
	}
	if has_mesh && mesh.primitive == "quad" {
		if pass != .Non_Plane {return}
		material := mesh_renderer_material(ctx, asset_manager, mesh)
		quad := ctx.quad if mesh.shadows else ctx.quad_no_shadow
		ctx.frame_stats.prop_draws+=1
		if render_matrix!=nil {r3d.DrawMeshPro(quad,material,render_matrix^)}
		else {r3d.DrawMeshEx(quad, material, transform.position, rotation_quaternion(transform), transform.scale)}
	}
	if sphere, has_sphere := ecs.get_sphere_renderer(world, entity); has_sphere {
		if pass != .Non_Plane {return}
		material := material_from_path(ctx, asset_manager, sphere.material, sphere.color)
		scale := transform.scale * sphere.radius
		sphere_mesh := ctx.sphere if sphere.shadows else ctx.sphere_no_shadow
		ctx.frame_stats.prop_draws+=1
		if render_matrix!=nil {
			r3d.DrawMeshPro(sphere_mesh,material,render_matrix^*rl.MatrixScale(sphere.radius,sphere.radius,sphere.radius))
		} else if is_unrotated(transform) && is_uniform_scale(scale) {
			r3d.DrawMesh(sphere_mesh, material, transform.position, scale[0])
		} else {
			r3d.DrawMeshEx(
				sphere_mesh,
				material,
				transform.position,
				rotation_quaternion(transform),
				scale,
			)
		}
	}
	if model_renderer, has_model := ecs.get_model_renderer(world, entity); has_model {
		if pass != .Non_Plane {return}
		loaded_model, loaded := load_model(ctx, asset_manager, model_renderer.model)
		if !loaded {return}
		material_view := resolve_model_material_view(ctx, asset_manager, &loaded_model, model_renderer, true)
		defer release_model_material_view(material_view)
		loaded_model = material_view.model
		ctx.frame_stats.prop_draws+=int(loaded_model.meshCount)
		if animated, found := ctx.animation_players[entity]; found && animated.ready {
			if render_matrix!=nil {r3d.DrawAnimatedModelPro(loaded_model,animated.player,render_matrix^)}
			else {r3d.DrawAnimatedModelEx(loaded_model, animated.player, transform.position,
				rotation_quaternion(transform), transform.scale)}
		} else {
			if render_matrix!=nil {r3d.DrawModelPro(loaded_model,render_matrix^)}
			else {r3d.DrawModelEx(loaded_model, transform.position,
				rotation_quaternion(transform), transform.scale)}
		}
	}
}

apply_background :: proc(settings: Scene3D_Settings) {
	color := settings.background_color
	if color.a == 0 {
		color = rl.Color{8, 10, 14, 255}
	}
	env := r3d.GetEnvironment()
	env.background.color = color
	env.background.energy = 1
	env.background.sky = {}
	env.background.rotation = quaternion128(1)
}

apply_ambient :: proc(world: ^ecs.World) {
	color := rl.Color{46, 51, 61, 255}
	energy: f32 = 1
	for entity in ecs.entities_with_component(world, "AmbientLight") {
		light, found := ecs.get_ambient_light(world, entity)
		if !found {continue}
		color = to_raylib_color(light.color)
		energy = light.intensity
	}
	env := r3d.GetEnvironment()
	env.ambient.color = color
	env.ambient.energy = energy
}

create_scene_lights :: proc(ctx: ^Context, world: ^ecs.World, manager: ^assets.Asset_Manager = nil) {
	ctx.light_sync_frame+=1
	for entity, light in ctx.scene_lights {
		if !ecs.is_alive(world, entity) ||
		   (!ecs.has_component_data(world, entity, "DirectionalLight") &&
		    !ecs.has_component_data(world, entity, "PointLight") &&
		    !ecs.has_component_data(world, entity, "SpotLight")) {
			if r3d.IsLightValid(light) {r3d.DestroyLight(light)}
			delete_key(&ctx.scene_lights, entity)
			delete_key(&ctx.scene_shadow_defaults, entity)
			delete_key(&ctx.scene_shadow_settings, entity)
			delete_key(&ctx.light_properties, entity)
			continue
		}
		if ctx.render_optimizations_disabled {r3d.DisableLight(light)}
	}
	for entity in ecs.entities_with_component(world, "DirectionalLight") {
		light, found := ecs.get_directional_light(world, entity)
		if !found {continue}
		if light.intensity <= 0 {continue}
		id := scene_light(ctx, entity, .DIR)
		if id==0 {continue}
		sync_light_properties(ctx,entity,id,light)
		sync_light_shadows(ctx,manager,entity,id,light)
	}
	for entity in ecs.entities_with_component(world, "PointLight") {
		light, has_light := ecs.get_point_light(world, entity)
		_, has_transform := ecs.get_transform(world, entity)
		if !has_light || !has_transform {continue}
		if light.intensity <= 0 {continue}
		id := scene_light(ctx, entity, .OMNI)
		if id==0 {continue}
		sync_light_properties(ctx,entity,id,light,ecs.world_transform_3d(world,entity).position)
		sync_light_shadows(ctx,manager,entity,id,light)
	}
	for entity in ecs.entities_with_component(world, "SpotLight") {
		light, has_light := ecs.get_spot_light(world, entity)
		_, has_transform := ecs.get_transform(world, entity)
		if !has_light || !has_transform {continue}
		if light.intensity <= 0 {continue}
		id := scene_light(ctx, entity, .SPOT)
		if id==0 {continue}
		sync_light_properties(ctx,entity,id,light,ecs.world_transform_3d(world,entity).position)
		sync_light_shadows(ctx,manager,entity,id,light)
	}
	for e,id in ctx.scene_lights {
		properties:=ctx.light_properties[e]
		if properties.frame!=ctx.light_sync_frame && r3d.IsLightEnabled(id) {r3d.DisableLight(id)}
	}
}

scene_light :: proc(ctx: ^Context, entity: ecs.Entity, light_type: r3d.LightType) -> r3d.Light {
	if id, found := ctx.scene_lights[entity]; found {
		if r3d.IsLightValid(id) && r3d.GetLightType(id) == light_type {
			return id
		}
		if r3d.IsLightValid(id) {
			r3d.DestroyLight(id)
		}
	}
	id := r3d.CreateLight(light_type)
	delete_key(&ctx.light_properties, entity)
	delete_key(&ctx.scene_shadow_settings, entity)
	if id==0 {
		delete_key(&ctx.scene_lights, entity)
		delete_key(&ctx.scene_shadow_defaults, entity)
		return 0
	}
	ctx.scene_shadow_defaults[entity] = native_shadow_defaults(id)
	ctx.scene_lights[entity] = id
	return id
}

destroy_scene_lights :: proc(ctx: ^Context) {
	for entity, light in ctx.scene_lights {
		if r3d.IsLightValid(light) {
			r3d.DestroyLight(light)
		}
		delete_key(&ctx.scene_lights, entity)
		delete_key(&ctx.scene_shadow_defaults, entity)
		delete_key(&ctx.scene_shadow_settings, entity)
		delete_key(&ctx.light_properties, entity)
	}
}

load_model :: proc(
	ctx: ^Context,
	asset_manager: ^assets.Asset_Manager,
	path: string,
) -> (
	r3d.Model,
	bool,
) {
	if len(path) == 0 {return {}, false}
	revision, watched := assets.model_revision(asset_manager, path)
	if !watched {return {}, false}
	previous, already_loaded := ctx.models[path]
	if already_loaded {assets.cache_model_bounds(asset_manager,path,previous.model.aabb)}
	if already_loaded && previous.revision == revision {return previous.model, true}
	full_path := resolve_path(ctx, path)
	cpath, _ := strings.clone_to_cstring(full_path)
	defer delete(cpath)
	loaded := import_model(cpath,ctx.barycentric_models[path])
	if loaded.meshCount <= 0 {
		assets.report_failure(
			asset_manager,
			assets.Diagnostic {
				kind = .Model,
				operation = .Reload if already_loaded else .Load,
				field = "ModelRenderer.model",
				asset_path = path,
				detail = "r3d could not load the model; keeping the previous model" if already_loaded else "r3d could not load the model",
			},
		)
		if already_loaded {
			previous.revision = revision
			ctx.models[path] = previous
			return previous.model, true
		}
		return {}, false
	}
	assets.resolve_asset_failure(asset_manager, "", "ModelRenderer.model", path)
	animations: r3d.AnimationLib
	if already_loaded && previous.animations_loaded {
		animations = import_animation_set(ctx, asset_manager, path, loaded)
		if !animation_library_valid(loaded, animations) {
			r3d.UnloadAnimationLib(animations)
			r3d.UnloadModel(loaded, true)
			previous.revision = revision
			ctx.models[path] = previous
			report_animation_failure(asset_manager, path, "reloaded model has no compatible animations; keeping the previous model")
			return previous.model, true
		}
	}
	if already_loaded {
		invalidate_model_players(ctx, path)
		if previous.animations_loaded {r3d.UnloadAnimationLib(previous.animations)}
		r3d.UnloadModel(previous.model, false)
	}
	unload_imported_materials(&loaded)
	enable_model_shadows(&loaded)
	assets.cache_model_bounds(asset_manager,path,loaded.aabb)
	if already_loaded && previous.animations_loaded {
		assets.resolve_asset_failure(asset_manager, "", "ModelAnimator.clip", path)
	}
	ctx.models[retain_path(ctx, path)] = Model_Asset {
		model    = loaded,
		revision = revision,
		animations = animations,
		animations_loaded = already_loaded && previous.animations_loaded,
		animations_attempted = already_loaded && previous.animations_loaded,
		animation_sources_revision = animation_source_revision(ctx, asset_manager, path),
	}
	if !already_loaded || loaded.aabb != previous.model.aabb {ctx.model_bounds_version += 1}
	return loaded, true
}

unload_imported_materials :: proc(model: ^r3d.Model) {
	for index in 0 ..< model.materialCount {
		r3d.UnloadMaterial(model.materials[index])
		model.materials[index] = r3d.GetDefaultMaterial()
	}
}

enable_model_shadows :: proc(model: ^r3d.Model) {
	for index in 0 ..< model.meshCount {
		model.meshes[index].shadowCastMode = .ON_DOUBLE_SIDED
	}
}

@(private)
Model_Material_View :: struct {
	model: r3d.Model,
	materials: []r3d.Material,
	mesh_materials: []i32,
}

@(private)
release_model_material_view :: proc(view: Model_Material_View) {
	delete(view.materials)
	delete(view.mesh_materials)
}

apply_model_materials :: proc(
	ctx: ^Context,
	asset_manager: ^assets.Asset_Manager,
	model: ^r3d.Model,
	renderer: ecs.ModelRenderer,
) {
	resolve_model_material_view(ctx,asset_manager,model,renderer,false)
}

@(private)
resolve_model_material_view :: proc(
	ctx: ^Context,
	asset_manager: ^assets.Asset_Manager,
	model: ^r3d.Model,
	renderer: ecs.ModelRenderer,
	include_mesh_defaults: bool,
) -> Model_Material_View {
	view := Model_Material_View{model=model^}
	if model.materialCount <= 0 {return view}
	material := r3d.GetDefaultMaterial()
	material.albedo.color = to_raylib_color(renderer.tint)
	for index in 0 ..< model.materialCount {
		model.materials[index] = material
	}
	// Asset defaults are shared by all model instances, below explicit component
	// overrides. This routine also resolves the instanced prop submission path.
	defaults := assets.model_material_defaults(asset_manager, renderer.model)
	for slot, path in defaults.materials {
		if slot < 0 || slot >= model.materialCount {continue}
		if _, loaded := assets.material_data(asset_manager, path); loaded {
			model.materials[slot] = material_from_path(ctx, asset_manager, path, renderer.tint)
		}
	}
	// Per-mesh defaults use a draw view whose arrays belong to Rune. The cached
	// model keeps its native arrays and original imported slot mapping.
	if include_mesh_defaults && len(defaults.meshes)>0 && model.meshCount>0 {
		view.materials = make([]r3d.Material,model.meshCount)
		view.mesh_materials = make([]i32,model.meshCount)
		for mesh in 0..<model.meshCount {
			view.materials[mesh] = model.materials[model.meshMaterials[mesh]]
			view.mesh_materials[mesh] = mesh
			if path,found := defaults.meshes[mesh]; found {
				if _,loaded := assets.material_data(asset_manager,path); loaded {
					view.materials[mesh] = material_from_path(ctx,asset_manager,path,renderer.tint)
				}
			}
		}
		view.model.materials = raw_data(view.materials)
		view.model.meshMaterials = raw_data(view.mesh_materials)
		view.model.materialCount = model.meshCount
	}
	resolved := &view.model
	if _, loaded := assets.material_data(asset_manager, renderer.material); loaded {
		r3d_material := material_from_path(ctx, asset_manager, renderer.material, renderer.tint)
		for index in 0 ..< resolved.materialCount {
			resolved.materials[index] = r3d_material
		}
	}
	for slot,path in renderer.materials {
		if slot<0 || slot>=model.materialCount {continue}
		if _, loaded := assets.material_data(asset_manager, path); loaded {
			override := material_from_path(ctx,asset_manager,path,renderer.tint)
			if view.mesh_materials==nil {
				resolved.materials[slot] = override
			} else {
				for mesh in 0..<model.meshCount {
					if model.meshMaterials[mesh]==slot {resolved.materials[mesh] = override}
				}
			}
		}
	}
	if renderer.color_overlay.a != 0 {
		for index in 0 ..< resolved.materialCount {
			resolved.materials[index] = apply_material_color_overlay(resolved.materials[index], renderer.color_overlay)
		}
	}
	return view
}

apply_material_color_overlay :: proc(base: r3d.Material, overlay: ecs.Color) -> r3d.Material {
	if overlay.a == 0 {return base}
	material := base
	color := to_raylib_color(overlay)
	weight := u16(overlay.a)
	remaining := 255 - weight
	for channel in 0 ..< 3 {
		tinted := u16(color[channel]) * weight
		material.albedo.color[channel] = u8((u16(base.albedo.color[channel]) * remaining + tinted + 127) / 255)
		material.emission.color[channel] = u8((u16(base.emission.color[channel]) * remaining + tinted + 127) / 255)
	}
	return material
}

mesh_renderer_material :: proc(ctx: ^Context, manager: ^assets.Asset_Manager, mesh: ecs.MeshRenderer) -> r3d.Material {
	material := material_from_path(ctx, manager, mesh.material, mesh.color)
	if mesh.override_material_color {
		color := to_raylib_color(mesh.color)
		material.albedo.color = color
		material.emission.color = color
		if color.a < 255 && material.transparencyMode == .DISABLED {
			material.transparencyMode = .ALPHA
			material.alphaCutoff = 0
		}
	}
	return apply_material_color_overlay(material, mesh.color_overlay)
}

@(private)
cached_authored_material :: #force_inline proc(ctx: ^Context, manager: ^assets.Asset_Manager, path: string) -> ^r3d.Material {
	if ctx.render_optimizations_disabled || path == "" {return nil}
	cached := &ctx.r3d_materials[path]
	if cached == nil || !cached.authored || cached.source_manager != manager ||
	   cached.path_revision != assets.material_path_revision(manager, path) {return nil}
	return &cached.material
}

material_from_path :: proc(
	ctx: ^Context,
	asset_manager: ^assets.Asset_Manager,
	path: string,
	fallback_color: ecs.Color,
) -> r3d.Material {
	ctx.frame_stats.material_requests+=1
	if cached := cached_authored_material(ctx, asset_manager, path); cached != nil {
		ctx.frame_stats.material_cache_hits += 1
		return cached^
	}
	if material, loaded := assets.material_data(asset_manager, path); loaded {
		result:=material_from_data(ctx, asset_manager, path, material)
		cached:=ctx.r3d_materials[path]; cached.authored=true
		if cached.source_manager==asset_manager && cached.dependency_fingerprint==assets.material_dependency_fingerprint(asset_manager,path,material) {
			cached.path_revision=assets.material_path_revision(asset_manager,path)
		} else {cached.path_revision=0}
		ctx.r3d_materials[path]=cached
		return result
	}
	material := r3d.GetDefaultMaterial()
	material.albedo.color = to_raylib_color(fallback_color)
	return material
}

material_from_data :: proc(
	ctx: ^Context,
	asset_manager: ^assets.Asset_Manager,
	path: string,
	data: assets.Material_Data,
) -> r3d.Material {
	ctx.frame_stats.material_hashes+=1
	signature := material_signature(data)
	asset_revision := assets.material_asset_revision(asset_manager)
	dependency_fingerprint := assets.material_dependency_fingerprint(asset_manager,path,data)
	previous: R3D_Material_Asset
	has_previous := false
	if len(path) > 0 {
		if cached, found := ctx.r3d_materials[path]; found {
			if cached.source_manager==asset_manager && cached.signature == signature && cached.dependency_fingerprint == dependency_fingerprint {
				cached.authored=false; ctx.r3d_materials[path]=cached
				return cached.material
			}
			previous, has_previous = cached, true
		}
	}
	prepared:^Material_Reload_Request
	if has_previous {
		deferred:bool
		prepared,deferred=prepare_material_reload(ctx,asset_manager,path,data,signature,dependency_fingerprint,previous)
		if deferred {return ctx.r3d_materials[path].material}
	}
	defer if prepared!=nil {finish_material_reload(ctx,path,prepared)}
	upload_started:=rl.GetTime()
	defer if prepared!=nil {ctx.frame_stats.material_reload_upload_cpu_ms+=(rl.GetTime()-upload_started)*1000}
	shader, shader_ok := load_material_surface_shader(ctx, asset_manager, path, data, has_previous)
	if !shader_ok && has_previous {
		// Keep the last working material after a shader edit fails. Record the
		// attempted revision so the compiler retries only after another asset edit.
		previous.signature, previous.asset_revision = signature, asset_revision
		previous.source_manager=asset_manager
		previous.dependency_fingerprint = dependency_fingerprint
		previous.authored = false
		ctx.r3d_materials[path] = previous
		return previous.material
	}
	maps_valid:=true

	material := r3d.GetDefaultMaterial()
	material.albedo.color = rl.Color {
		data.base_color[0],
		data.base_color[1],
		data.base_color[2],
		data.base_color[3],
	}
	asset := R3D_Material_Asset {
		signature      = signature,
		source_manager = asset_manager,
		asset_revision = asset_revision,
		installed_revision = previous.installed_revision+1,
		dependency_fingerprint = dependency_fingerprint,
		owns_shader    = shader != nil,
		shader_time    = shader != nil && data.surface_shader_time,
	}
	material.shader = shader
	if asset_manager != nil && len(data.texture) > 0 {
		if albedo, loaded := load_albedo_map(ctx, data, prepared); loaded {
			material.albedo = albedo
			asset.owns_albedo = true
			assets.resolve_asset_failure(asset_manager, path, "$.albedo", data.texture)
		} else {
			maps_valid=false
			assets.report_failure(
				asset_manager,
				assets.Diagnostic {
					kind = .Texture,
					operation = .Load,
					source_path = path,
					field = "$.albedo",
					asset_path = data.texture,
					detail = "r3d could not load the albedo map; using the material color",
				},
			)
		}
	}
	if asset_manager != nil && len(data.normal) > 0 {
		if normal, loaded := load_normal_map(ctx, data, prepared); loaded {
			material.normal = normal
			asset.owns_normal = true
			assets.resolve_asset_failure(asset_manager, path, "$.normal", data.normal)
		} else {
			maps_valid=false
			assets.report_failure(
				asset_manager,
				assets.Diagnostic {
					kind = .Texture,
					operation = .Load,
					source_path = path,
					field = "$.normal",
					asset_path = data.normal,
					detail = "r3d could not load the normal map; using the default normal",
				},
			)
		}
	}
	material.normal.scale = data.normal_scale
	material.emission.color = rl.Color {
		data.emission_color[0],
		data.emission_color[1],
		data.emission_color[2],
		data.emission_color[3],
	}
	material.emission.energy = data.emission_energy
	if asset_manager != nil && len(data.emission) > 0 {
		if emission, loaded := load_emission_map(ctx, data, prepared); loaded {
			material.emission = emission
			asset.owns_emission = true
			assets.resolve_asset_failure(asset_manager, path, "$.emission", data.emission)
		} else {
			maps_valid=false
			assets.report_failure(
				asset_manager,
				assets.Diagnostic {
					kind = .Texture,
					operation = .Load,
					source_path = path,
					field = "$.emission",
					asset_path = data.emission,
					detail = "r3d could not load the emission map; using the material emission color",
				},
			)
		}
	}
	has_orm_texture := false
	if asset_manager != nil && len(data.orm_texture) > 0 {
		if orm, loaded := load_orm_map(ctx, data, prepared); loaded {
			material.orm = orm
			has_orm_texture = true
			asset.owns_orm = true
			assets.resolve_asset_failure(asset_manager, path, "$.orm", data.orm_texture)
		} else {
			maps_valid=false
			assets.report_failure(
				asset_manager,
				assets.Diagnostic {
					kind = .Texture,
					operation = .Load,
					source_path = path,
					field = "$.orm",
					asset_path = data.orm_texture,
					detail = "r3d could not load the ORM map; using scalar material values",
				},
			)
		}
	} else if asset_manager != nil {
		if orm, key, loaded := assets.lease_material_orm_texture(asset_manager, data, path); loaded {
			material.orm.texture = orm
			asset.orm_manager,asset.orm_key=asset_manager,key
			has_orm_texture = true
		}
	}
	if has_orm_texture {
		material.orm.occlusion = data.ao_strength
	}
	if data.procedural.enabled && len(path) > 0 {
		if !apply_procedural_material(&material, &asset, data, prepared) {maps_valid=false}
	}
	material.orm.roughness = data.roughness
	material.orm.metalness = data.metallic
	material.orm.specular = data.specular
	material.alphaCutoff = data.alpha_cutoff
	material.transparencyMode = transparency_mode_from_name(data.transparency)
	material.blendMode = blend_mode_from_name(data.blend)
	material.cullMode = cull_mode_from_name(data.cull)
	material.billboardMode = billboard_mode_from_name(data.billboard)
	material.unlit = !data.lighting
	asset.material = material
	if has_previous && !maps_valid {
		unload_owned_material_maps(asset)
		remember_material_reload_attempt(ctx,asset_manager,path,previous,signature,dependency_fingerprint)
		return previous.material
	}
	assets.resolve_asset_failure(asset_manager,path,"material",path)
	if has_previous {unload_owned_material_maps(previous)}
	if prepared!=nil {
		ctx.frame_stats.material_reload_completed+=1
		// Rebuild owner-side material snapshots/terrain atlases after a GPU
		// replacement. Per-material dependency fingerprints remain selective.
		assets.bump_material_revision(asset_manager)
		asset.asset_revision=assets.material_asset_revision(asset_manager)
	}
	if len(path) > 0 {
		ctx.r3d_materials[retain_path(ctx, path)] = asset
	}
	return material
}

material_signature :: proc(data: assets.Material_Data) -> u64 {
	return assets.material_data_signature(data)
}

retain_path :: proc(ctx: ^Context, path: string) -> string {
	if len(path) == 0 {return ""}
	if owned, found := ctx.retained_paths[path]; found {return owned}
	owned, _ := strings.clone(path)
	ctx.retained_paths[owned] = owned
	return owned
}

destroy_retained_paths :: proc(ctx: ^Context) {
	paths := make([dynamic]string)
	defer delete(paths)
	for path in ctx.retained_paths {append(&paths, path)}
	delete(ctx.retained_paths)
	ctx.retained_paths = nil
	for path in paths {delete(path)}
}

load_albedo_map :: proc(ctx: ^Context, data: assets.Material_Data, prepared:^Material_Reload_Request=nil) -> (r3d.AlbedoMap, bool) {
	if prepared!=nil {texture,ok:=prepared_material_texture(prepared,0,data,true);return {texture=texture,color={data.base_color[0],data.base_color[1],data.base_color[2],data.base_color[3]}},ok}
	full_path := resolve_path(ctx, data.texture)
	cpath, _ := strings.clone_to_cstring(full_path)
	defer delete(cpath)
	result := r3d.LoadAlbedoMap(
		cpath,
		rl.Color{data.base_color[0], data.base_color[1], data.base_color[2], data.base_color[3]},
	)
	if !rl.IsTextureValid(result.texture) {return {}, false}
	assets.configure_texture(&result.texture, data.filter, data.mipmaps, data.wrap)
	return result, true
}

load_normal_map :: proc(ctx: ^Context, data: assets.Material_Data, prepared:^Material_Reload_Request=nil) -> (r3d.NormalMap, bool) {
	if prepared!=nil {texture,ok:=prepared_material_texture(prepared,1,data,false);return {texture=texture,scale=data.normal_scale},ok}
	full_path := resolve_path(ctx, data.normal)
	cpath, _ := strings.clone_to_cstring(full_path)
	defer delete(cpath)
	result := r3d.LoadNormalMap(cpath, data.normal_scale)
	if !rl.IsTextureValid(result.texture) {return {}, false}
	assets.configure_texture(&result.texture, data.filter, data.mipmaps, data.wrap)
	return result, true
}

load_emission_map :: proc(ctx: ^Context, data: assets.Material_Data, prepared:^Material_Reload_Request=nil) -> (r3d.EmissionMap, bool) {
	if prepared!=nil {texture,ok:=prepared_material_texture(prepared,2,data,true);return {texture=texture,color={data.emission_color[0],data.emission_color[1],data.emission_color[2],data.emission_color[3]},energy=data.emission_energy},ok}
	full_path := resolve_path(ctx, data.emission)
	cpath, _ := strings.clone_to_cstring(full_path)
	defer delete(cpath)
	result := r3d.LoadEmissionMap(
		cpath,
		rl.Color {
			data.emission_color[0],
			data.emission_color[1],
			data.emission_color[2],
			data.emission_color[3],
		},
		data.emission_energy,
	)
	if !rl.IsTextureValid(result.texture) {return {}, false}
	assets.configure_texture(&result.texture, data.filter, data.mipmaps, data.wrap)
	return result, true
}

load_orm_map :: proc(ctx: ^Context, data: assets.Material_Data, prepared:^Material_Reload_Request=nil) -> (r3d.OrmMap, bool) {
	if prepared!=nil {texture,ok:=prepared_material_texture(prepared,3,data,false);return {texture=texture,occlusion=data.ao_strength,roughness=data.roughness,metalness=data.metallic,specular=data.specular},ok}
	full_path := resolve_path(ctx, data.orm_texture)
	cpath, _ := strings.clone_to_cstring(full_path)
	defer delete(cpath)
	result := r3d.LoadOrmMap(cpath, data.ao_strength, data.roughness, data.metallic, data.specular)
	if !rl.IsTextureValid(result.texture) {return {}, false}
	assets.configure_texture(&result.texture, data.filter, data.mipmaps, data.wrap)
	return result, true
}

unload_owned_material_maps :: proc(asset: R3D_Material_Asset) {
	if asset.orm_manager!=nil {assets.release_material_orm_texture(asset.orm_manager,asset.orm_key)}
	if asset.owns_shader {r3d.UnloadSurfaceShader(asset.material.shader)}
	if asset.owns_albedo {
		r3d.UnloadAlbedoMap(asset.material.albedo)
	}
	if asset.owns_emission {
		r3d.UnloadEmissionMap(asset.material.emission)
	}
	if asset.owns_normal {
		r3d.UnloadNormalMap(asset.material.normal)
	}
	if asset.owns_orm {
		r3d.UnloadOrmMap(asset.material.orm)
	}
}

transparency_mode_from_name :: proc(name: string) -> r3d.TransparencyMode {
	if name == "prepass" {return .PREPASS}
	if name == "alpha" {return .ALPHA}
	return .DISABLED
}

blend_mode_from_name :: proc(name: string) -> r3d.BlendMode {
	if name == "additive" {return .ADDITIVE}
	if name == "multiply" {return .MULTIPLY}
	if name == "premultiplied_alpha" {return .PREMULTIPLIED_ALPHA}
	return .MIX
}

cull_mode_from_name :: proc(name: string) -> r3d.CullMode {
	if name == "front" {return .FRONT}
	if name == "none" {return .NONE}
	return .BACK
}

billboard_mode_from_name :: proc(name: string) -> r3d.BillboardMode {
	if name == "front" {return .FRONT}
	if name == "y_axis" {return .Y_AXIS}
	return .DISABLED
}

draw_debug_overlays :: proc(world: ^ecs.World, camera: rl.Camera3D, settings: Scene3D_Settings, native: r3d.Camera = {}) {
	// Grid and collider overlays are development tools, independent of scene
	// geometry. Mutable draw settings cannot restore them in a player build.
	when profile.Player_Build {return}
	if settings.grid_slices <= 0 && !settings.draw_colliders {return}
	rl.BeginMode3D(camera)
	// BeginMode3D pushes the projection stack. Override only this draw's matrix,
	// keeping the visible lens even when the scene used a larger sampling FOV.
	if native.nearPlane > 0 && rl.GetRenderWidth() > 0 && rl.GetRenderHeight() > 0 &&
	   (native.nearPlane != rlgl.GetCullDistanceNear() || native.farPlane != rlgl.GetCullDistanceFar()) {
		visible := native
		visible.fovy = f64(camera.fovy)
		aspect := f64(rl.GetRenderWidth()) / f64(rl.GetRenderHeight())
		rlgl.SetMatrixProjection(r3d.GetCameraProj(visible, aspect))
	}
	if settings.grid_slices > 0 {
		spacing := settings.grid_spacing
		if spacing <= 0 {spacing = 1}
		rl.DrawGrid(settings.grid_slices, spacing)
	}
	if settings.draw_colliders {
		draw_collision_debug(world)
	}
	rl.EndMode3D()
}

draw_collision_debug :: proc(world: ^ecs.World) {
	for entity in ecs.entities_with_component(world, "BoxCollider") {
		collider, has_collider := ecs.get_box_collider(world, entity)
		transform, has_transform := ecs.get_transform(world, entity)
		if !has_collider || !has_transform {continue}
		for index in 0..=len(collider.additional_boxes) {
			part:=ecs.box_collider_box(collider,index)
			pose:=ecs.box_collider_box_transform(transform,part)
			half := [3]f32 {
				part.size[0] * abs(pose.scale[0]) * 0.5,
				part.size[1] * abs(pose.scale[1]) * 0.5,
				part.size[2] * abs(pose.scale[2]) * 0.5,
			}
			box := rl.BoundingBox {min=pose.position-half,max=pose.position+half}
			rl.DrawBoundingBox(box, rl.LIME if collider.is_static else rl.YELLOW)
		}
	}
	for entity in ecs.entities_with_component(world, "SphereCollider") {
		collider, has_collider := ecs.get_sphere_collider(world, entity)
		transform, has_transform := ecs.get_transform(world, entity)
		if !has_collider || !has_transform {continue}
		scale := transform.scale[0]
		if transform.scale[1] > scale {scale = transform.scale[1]}
		if transform.scale[2] > scale {scale = transform.scale[2]}
		rl.DrawSphereWires(
			transform.position,
			collider.radius * scale,
			12,
			8,
			rl.LIME if collider.is_static else rl.YELLOW,
		)
	}
}

rotation_quaternion :: proc(transform: ecs.Transform) -> rl.Quaternion {
	return rl.QuaternionFromEuler(
		degrees_to_radians(transform.rotation[0]),
		degrees_to_radians(transform.rotation[1]),
		degrees_to_radians(transform.rotation[2]),
	)
}

is_unrotated :: proc(transform: ecs.Transform) -> bool {
	return transform.rotation[0] == 0 && transform.rotation[1] == 0 && transform.rotation[2] == 0
}

is_uniform_scale :: proc(scale: [3]f32) -> bool {
	return scale[0] == scale[1] && scale[1] == scale[2]
}

degrees_to_radians :: proc(value: f32) -> f32 {
	return value * 0.01745329252
}

resolve_path :: proc(ctx: ^Context, path: string) -> string {
	if filepath.is_abs(path) {return retain_path(ctx, path)}
	full_path, _ := filepath.join({ctx.root, path})
	owned := retain_path(ctx, full_path)
	delete(full_path)
	return owned
}

to_raylib_color :: proc(color: ecs.Color) -> rl.Color {
	return rl.Color{color.r, color.g, color.b, color.a}
}

identity_transform :: proc() -> ecs.Transform {
	return ecs.Transform{scale = {1, 1, 1}}
}
