package core

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import "rune:assets"
import "rune:audio"
import "rune:console"
import "rune:ecs"
import "rune:gizmos"
import "rune:input"
import "rune:jobs"
import "rune:pathutil"
import "rune:render"
import "rune:scene"
import "rune:save"
import "rune:validation"
import rl "vendor:raylib"

Window_Settings :: struct {
	width:      i32,
	height:     i32,
	title:      string,
	fullscreen: bool,
	// mode takes precedence over the legacy fullscreen flag.
	mode:       string,
	high_dpi:   bool,
	resizable:  bool,
	hidden:     bool,
	vsync:      bool,
	// Independent software frame cap. Zero disables frame limiting.
	target_fps: i32,
	msaa_4x:    bool,
	show_fps:   bool,
}

Hot_Reload_Settings :: struct {
	shadow_profiles: bool,
	navmeshes:        bool,
	enabled:          bool,
	poll_interval_ms: i32,
	scenes:           bool,
	prefabs:          bool,
	textures:         bool,
	models:           bool,
	terrains:         bool,
	materials:        bool,
	animations:       bool,
	tilesets:         bool,
}

default_hot_reload_settings :: proc() -> Hot_Reload_Settings {
	when Player_Build {return {}}
	return Hot_Reload_Settings {
		shadow_profiles = true,
		navmeshes = true,
		enabled = true,
		poll_interval_ms = 250,
		scenes = true,
		prefabs = true,
		textures = true,
		models = true,
		terrains = true,
		materials = true,
		animations = true,
		tilesets = true,
	}
}

Timing_Overlay_Settings :: struct {
	stopwatch:  bool,
	fps:        bool,
	frame_time: bool,
}

Project :: struct {
	render_2d:        render.Resolution_Settings,
	render_3d:        render.Settings_3D,
	physics_3d:       Physics_3D_Settings,
	jobs:             Jobs_Settings,
	name:             string,
	startup_scene:    string,
	window:           Window_Settings,
	background_color: [4]u8,
	hot_reload:       Hot_Reload_Settings,
	gizmos:           gizmos.Settings,
	timing_overlays:  Timing_Overlay_Settings,
	input:            string,
	// Additional mixer buses in project order. Built-ins are always available.
	audio_buses:      []string,
	// Layer names map to project-defined bit positions from 1 through 63.
	// Default is always engine-defined at bit 0 and does not need an entry.
	layers:           map[string]u8,
	raw_json:         json.Value,
	arena:            ^mem.Dynamic_Arena `json:"-"`,
}

System_Update_Proc :: #type proc(engine: ^Engine, world: ^ecs.World)
System_Draw_Proc :: #type proc(engine: ^Engine, world: ^ecs.World)
System_Reload_Proc :: #type proc(engine: ^Engine, world: ^ecs.World)

// System keeps game behavior in Odin while component data remains in JSON.
// Systems run in registration order within their update and draw phases.
System :: struct {
	name:              string,
	start:             System_Update_Proc,
	fixed_update:      System_Update_Proc,
	post_physics:      System_Update_Proc,
	update:            System_Update_Proc,
	// Consume animation markers before particles/audio. Optional 3D bridges
	// should advance their animators in an update callback before this phase.
	post_animation:    System_Update_Proc,
	// Runs every rendered frame, before simulation, including while paused.
	ui_update:         System_Update_Proc,
	pre_draw:          System_Draw_Proc,
	draw:              System_Draw_Proc,
	// Draw after the reference canvas is presented, at native UI resolution.
	draw_ui:           System_Draw_Proc,
	on_scene_reloaded: System_Reload_Proc,
	// Save-enabled games use this instead of start after restoring a world.
	on_save_restored:  System_Reload_Proc,
	// Capture game-owned global progress before a checkpoint or scene departure.
	before_save:       System_Update_Proc,
	shutdown:          System_Update_Proc,
}

Engine :: struct {
	saves:              save.Manager,
	save_request:       Save_Request,
	save_result:        Save_Result,
	save_processing:    bool,
	canvas:             render.Canvas,
	window:             Window_State,
	cursor:             Cursor_State,
	debug:              Debug_State,
	project:            Project,
	project_directory:  string,
	registry:           ecs.Component_Registry,
	assets:             assets.Asset_Manager,
	console:            console.Console,
	audio:              audio.Audio_System,
	gizmos:             gizmos.Settings,
	input:              input.Input,
	// Owned pool; systems and optional renderers borrow it until shutdown.
	worker_pool:        ^jobs.Pool,
	systems:            [dynamic]System,
	scene_watches:      map[string]map[string]i64,
	active_scene_path:  string,
	hot_reload_elapsed: f32,
	hot_reload_due:     bool,
	delta_time:         f32,
	frame_delta_time:   f32,
	game_paused:        bool,
	fixed_delta_time:   f32,
	fixed_accumulator:  f32,
	active_world:       ecs.World,
	has_active_world:   bool,
	scene_loop_active:  bool,
	is_running:         bool,
	exit_requested:     bool,
	gamepad_exit_disabled: bool,
	gamepad_exit_state: Gamepad_Exit_State,
	fps_sample_started: f64,
	fps_sample_frames:  u64,
}

Update_Proc :: #type proc(engine: ^Engine)
Draw_Proc :: #type proc(engine: ^Engine)

// Native window dragging can pause the game loop for seconds. Simulation uses
// a capped delta so a resumed frame cannot throw moving entities through the
// world or off screen.
Max_Simulation_Delta: f32 : 0.1

load_project :: proc(path: string) -> (Project, bool) {
	validation_report := validation.validate_project(path)
	defer validation.destroy_report(&validation_report)
	if !validation.is_valid(&validation_report) {return {}, false}
	arena, _ := mem.new(mem.Dynamic_Arena)
	assert(arena != nil)
	mem.dynamic_arena_init(arena)
	allocator := mem.dynamic_arena_allocator(arena)
	project := Project {
		window = Window_Settings{show_fps = true, high_dpi = true},
		render_3d = render.Default_Settings_3D,
		physics_3d = Physics_3D_Settings{worker_count = 1},
		jobs = Jobs_Settings{queue_capacity = jobs.Default_Queue_Capacity},
		hot_reload = default_hot_reload_settings(),
		gizmos     = gizmos.default_settings(),
		arena      = arena,
	}
	data, read_error := os.read_entire_file(path, allocator)
	if read_error != nil {
		destroy_project(&project)
		return {}, false
	}

	if json.unmarshal(data, &project, allocator = allocator) != nil {
		destroy_project(&project)
		return {}, false
	}
	if json.unmarshal(data, &project.raw_json, allocator = allocator) != nil {
		destroy_project(&project)
		return {}, false
	}
	if !render.resolution_valid(project.render_2d) {destroy_project(&project); return {},false}
	if !render.settings_3d_valid(project.render_3d) ||
	   project.physics_3d.worker_count < 1 || project.physics_3d.worker_count > ecs.Physics3D_Max_Workers {
		destroy_project(&project)
		return {}, false
	}
	if !jobs_settings_valid(project.jobs) {destroy_project(&project); return {}, false}
	for layer_name, layer_index in project.layers {
		if layer_name == "Default" || layer_index == ecs.Default_Layer || layer_index >= 64 {
			destroy_project(&project)
			return {}, false
		}
	}
	if project.hot_reload.poll_interval_ms <= 0 {
		project.hot_reload.poll_interval_ms = 250
	}
	apply_project_profile(&project)

	return project, true
}

// destroy_project releases the typed settings and preserved raw JSON returned
// by load_project. Engine shutdown handles this for engine-owned projects.
destroy_project :: proc(project: ^Project) {
	if project == nil || project.arena == nil {return}
	mem.dynamic_arena_destroy(project.arena)
	mem.free(project.arena)
	project^ = {}
}

project_allocator :: proc(project: ^Project) -> mem.Allocator {
	return mem.dynamic_arena_allocator(project.arena)
}

// Defer showing the native window until run presents its first complete frame.
// Custom loops finish startup with show_window after their first EndDrawing.
init :: proc(project_path: string, defer_window_show: bool = false) -> (Engine, bool) {
	return init_with_window(project_path, defer_window_show, open_project_window)
}

@(private)
open_project_window :: proc(settings: Window_Settings) {
	title, _ := strings.clone_to_cstring(settings.title)
	defer delete(title)
	// Configure geometry and display mode before exposing the native surface.
	// Always set this explicitly: raylib retains flags across CloseWindow.
	flags: rl.ConfigFlags = {.WINDOW_HIDDEN}
	if settings.msaa_4x {flags += {.MSAA_4X_HINT}}
	if settings.high_dpi {flags += {.WINDOW_HIGHDPI}}
	if settings.resizable {flags += {.WINDOW_RESIZABLE}}
	if settings.vsync {flags += {.VSYNC_HINT}}
	rl.SetConfigFlags(flags)
	rl.InitWindow(settings.width, settings.height, title)
}

@(private)
init_with_window :: proc(project_path: string, defer_window_show: bool, open_window: proc(settings: Window_Settings)) -> (Engine, bool) {
	absolute_path, path_error := pathutil.absolute(project_path, context.temp_allocator)
	if path_error != nil {return {}, false}
	project, ok := load_project(absolute_path)
	if !ok {
		return {}, false
	}

	if project.window.width <= 0 {
		project.window.width = 1280
	}
	if project.window.height <= 0 {
		project.window.height = 720
	}
	if len(project.window.title) == 0 {
		project.window.title = project.name
	}
	// JSON projects that omit background_color decode to transparent black. Use
	// the previous white clear color until a project explicitly supplies alpha.
	if project.background_color[3] == 0 {
		project.background_color = {255, 255, 255, 255}
	}

	registry := ecs.init_registry(project.audio_buses)
	if !ecs.register_builtin_components(&registry) {
		ecs.destroy_registry(&registry)
		destroy_project(&project)
		return {}, false
	}
	project_directory_view, _ := filepath.split(absolute_path)
	project_directory, _ := strings.clone(project_directory_view, project_allocator(&project))
	input_path := project.input
	if len(input_path) > 0 {
		input_path, _ = filepath.join({project_directory, input_path}, project_allocator(&project))
	}
	input_data: input.Input
	if len(input_path) > 0 {
		input_ok: bool
		input_data, input_ok = input.load(input_path)
		if !input_ok {
			ecs.destroy_registry(&registry)
			destroy_project(&project)
			return {}, false
		}
	}

	worker_pool: ^jobs.Pool
	if project.jobs.worker_count > 0 {
		worker_pool = jobs.create(project.jobs.worker_count, project.jobs.queue_capacity)
		if worker_pool == nil {
			input.destroy(&input_data)
			ecs.destroy_registry(&registry)
			destroy_project(&project)
			return {}, false
		}
	}
	open_window(project.window)
	// InitWindow can return without a graphics context. Even window setup
	// and normal shutdown assume a live backend at this point.
	if !rl.IsWindowReady() {
		fmt.eprintln("Rune could not create a window. Check the display and graphics driver.")
		jobs.destroy(worker_pool)
		input.destroy(&input_data)
		ecs.destroy_registry(&registry)
		destroy_project(&project)
		return {}, false
	}
	reset_window_mode()
	initial_window_size, initial_window_position := fit_window_to_monitor()
	// SetConfigFlags ORs flags retained after CloseWindow. Apply both states so
	// a later engine with V-Sync off cannot inherit prior synchronization.
	apply_vsync(project.window.vsync)
	// Reset raylib's global target even for uncapped projects or reinitialization.
	rl.SetTargetFPS(project.window.target_fps)

	asset_manager := assets.init(project_directory)
	audio_system := audio.init(project_directory, project.audio_buses)
	dev_console := console.init()
	when !Player_Build {
		register_debug_commands(&dev_console)
		for argument in os.args[1:] {
			prefix :: "--console-dir="
			if strings.has_prefix(argument, prefix) {
				if !console.enable_remote(&dev_console, argument[len(prefix):]) {
					console.error(&dev_console, "Could not enable local console inbox.")
				}
			}
		}
	}
	engine := Engine {
			project = project,
			project_directory = project_directory,
			window = Window_State{
				size = initial_window_size, position = initial_window_position,
				saved = true, geometry_pending_until = rl.GetTime()+1,
				target_fps = project.window.target_fps,
				show_pending = true,
			},
			registry = registry,
			assets = asset_manager,
			audio = audio_system,
			gizmos = project.gizmos,
			console = dev_console,
			input = input_data,
			worker_pool = worker_pool,
			systems = make([dynamic]System),
			scene_watches = make(map[string]map[string]i64),
			fixed_delta_time = ecs.Physics2D_Fixed_Delta,
			is_running = true,
			fps_sample_started = rl.GetTime(),
		}
	if worker_pool != nil && !assets.configure_asset_jobs(&engine.assets,worker_pool) {
		shutdown(&engine)
		return {},false
	}
	mode := Window_Mode.Fullscreen if project.window.fullscreen else Window_Mode.Windowed
	if project.window.mode != "" {mode, _ = parse_window_mode(project.window.mode)}
	set_window_mode(&engine, mode)
	if project.window.hidden && !set_window_hidden(&engine, true) {
		shutdown(&engine)
		return {}, false
	}
	if !defer_window_show {show_window(&engine)}
	when !Player_Build {
		settings := project.timing_overlays
		engine.debug.fps_visible = settings.fps
		engine.debug.frametime_visible = settings.frame_time
		if settings.stopwatch {
			engine.debug.stopwatch_visible = true
			engine.debug.stopwatch_running = true
			engine.debug.stopwatch_started = time.tick_now()
		}
	}
	return engine, true
}

// input_state exposes project-defined input actions and axes to game systems.
input_state :: proc(engine: ^Engine) -> ^input.Input {return &engine.input}

// project_json exposes the full root project.json document, including
// game-defined fields that are not part of Rune's typed Project settings.
project_json :: proc(engine: ^Engine) -> json.Value {return engine.project.raw_json}

// project_value returns a top-level project.json value by key. Use this for
// game-owned global settings while keeping Rune's required settings typed.
project_value :: proc(engine: ^Engine, key: string) -> (json.Value, bool) {
	object, ok := engine.project.raw_json.(json.Object)
	if !ok {return {}, false}
	value, found := object[key]
	return value, found
}

// developer_console exposes the engine-owned diagnostic history. Development
// builds also support command registration and interactive inspection; player
// builds retain logging while registration/execution and console UI are disabled.
developer_console :: proc(engine: ^Engine) -> ^console.Console {
	engine.console.user_data = engine
	return &engine.console
}

// component_registry exposes the engine-initialized registry. Built-in
// components are ready after init; games only register their own components.
component_registry :: proc(engine: ^Engine) -> ^ecs.Component_Registry {
	return &engine.registry
}

// asset_manager exposes project-relative asset loading and texture caching to
// render systems. Asset paths in scene JSON resolve from the project directory.
asset_manager :: proc(engine: ^Engine) -> ^assets.Asset_Manager {
	return &engine.assets
}

// gizmo_settings exposes runtime debug visualization flags. F3 toggles the
// overlay while a game is running; projects may also configure the default
// category flags in project.json. Player builds never draw this overlay.
gizmo_settings :: proc(engine: ^Engine) -> ^gizmos.Settings {
	return &engine.gizmos
}

// draw_gizmos renders the runtime debug overlay for callback-based programs.
// The engine-owned rune.run workflow draws it automatically after registered
// draw systems.
draw_gizmos :: proc(engine: ^Engine, world: ^ecs.World) {
	when Player_Build {return}
	gizmos.draw_scene(world, engine.gizmos)
}

// AudioPlayer is repeatable, so playback commands address an entity and its
// stable component instance name.
// The engine owns per-entity sound instances and the audio device if it opened it.
preload_audio :: proc(engine: ^Engine, world: ^ecs.World, entity: ecs.Entity, instance_name: string) -> bool {
	return audio.preload(&engine.audio,world,entity,instance_name)
}

play_audio :: proc(
	engine: ^Engine,
	world: ^ecs.World,
	entity: ecs.Entity,
	instance_name: string,
	gain: f32 = 1,
) -> bool {
	return audio.play(&engine.audio, world, entity, instance_name, gain)
}

set_audio_gain :: proc(engine: ^Engine, entity: ecs.Entity, instance_name: string, gain: f32) -> bool {
	return engine != nil && audio.set_gain(&engine.audio, entity, instance_name, gain)
}

pause_audio_stream :: proc(engine: ^Engine, entity: ecs.Entity, instance_name: string) -> bool {
	return engine != nil && audio.pause_stream(&engine.audio, entity, instance_name)
}

resume_audio_stream :: proc(
	engine: ^Engine,
	world: ^ecs.World,
	entity: ecs.Entity,
	instance_name: string,
	gain: f32 = 1,
) -> bool {
	return engine != nil && audio.resume_stream(&engine.audio, world, entity, instance_name, gain)
}

stop_audio :: proc(engine: ^Engine, entity: ecs.Entity, instance_name: string, fade_seconds: f32 = -1) -> bool {
	return audio.stop(&engine.audio, entity, instance_name, fade_seconds)
}

audio_is_playing :: proc(engine: ^Engine, entity: ecs.Entity, instance_name: string) -> bool {
	return audio.is_playing(&engine.audio, entity, instance_name)
}

audio_is_stopping :: proc(engine: ^Engine, entity: ecs.Entity, instance_name: string) -> bool {
	return audio.is_stopping(&engine.audio, entity, instance_name)
}

// Query the current streamed clip in seconds. Paused streams keep their cursor.
audio_stream_time :: proc(engine: ^Engine, entity: ecs.Entity, instance_name: string) -> (elapsed, duration: f32, ok: bool) {
	if engine == nil {return 0, 0, false}
	return audio.stream_time(&engine.audio, entity, instance_name)
}

// Preserve active playback across scene replacement. Call before the first
// audio update of the destination World. Its player must use the same sources
// and buffering mode.
rebind_audio :: proc(
	engine: ^Engine,
	world: ^ecs.World,
	source_entity: ecs.Entity,
	source_name: string,
	destination_entity: ecs.Entity,
	destination_name: string,
) -> bool {
	if engine == nil {return false}
	return audio.rebind(&engine.audio,world,source_entity,source_name,destination_entity,destination_name)
}

// register_system appends a game system to the deterministic lifecycle order.
// Names must be unique so accidental duplicate registration is rejected.
register_system :: proc(engine: ^Engine, system: System) -> bool {
	if len(system.name) == 0 {return false}
	for registered in engine.systems {
		if registered.name == system.name {return false}
	}
	append(&engine.systems, system)
	return true
}

// layer_names returns the project-defined layer-to-bit mapping for scene
// loading and systems that need to build a filter mask.
layer_names :: proc(engine: ^Engine) -> map[string]u8 {
	return engine.project.layers
}

// load_scene is the normal runtime entry point. It supplies the project's
// optional layer names while scene.load remains useful for standalone tools.
load_scene :: proc(engine: ^Engine, path: string) -> (ecs.World, bool) {
	world, loaded := scene.load_with_layers(path, &engine.registry, engine.project.layers, project_scene_options(engine))
	if loaded {
		engine.active_scene_path = watch_scene(engine, path)
	}
	return world, loaded
}

// load_active_scene gives the Engine clear ownership of the ordinary runtime
// World. Tools and advanced code can continue using load_scene directly.
load_active_scene :: proc(engine: ^Engine, path: string) -> bool {
	resolved_path := path
	joined_path: string
	defer if len(joined_path) > 0 {delete(joined_path)}
	if !filepath.is_abs(resolved_path) {
		joined_path, _ = filepath.join({engine.project_directory, resolved_path})
		resolved_path = joined_path
	}
	world, loaded := load_scene(engine, resolved_path)
	if !loaded {return false}
	if engine.has_active_world {ecs.destroy(&engine.active_world)}
	engine.active_world = world
	engine.has_active_world = true
	if engine.saves.initialized {
		absolute_path, _ := pathutil.absolute(resolved_path, context.temp_allocator)
		return save.begin_scene(&engine.saves, &engine.active_world, absolute_path)
	}
	return true
}

// change_scene replaces the engine-owned World while preserving the registered
// system lifecycle. The old scene remains active when the new scene cannot be
// loaded. Calls made by an update system take effect immediately, before the
// remaining systems and draw phase run.
// With saves configured, the change is queued for the next frame boundary and
// carries per-scene progress; inspect last_save_result for completion.
change_scene :: proc(engine: ^Engine, path: string) -> bool {
	if engine == nil || !engine.has_active_world || len(path) == 0 {return false}
	if engine.saves.initialized {return request_saved_scene(engine, path)}
	resolved_path := path
	joined_path: string
	defer if len(joined_path) > 0 {delete(joined_path)}
	if !filepath.is_abs(resolved_path) {
		joined_path, _ = filepath.join({engine.project_directory, resolved_path})
		resolved_path = joined_path
	}
	next_world, loaded := scene.load_with_layers(
		resolved_path,
		&engine.registry,
		engine.project.layers,
		project_scene_options(engine),
	)
	if !loaded {return false}
	if engine.scene_loop_active {run_shutdown_systems(engine, &engine.active_world)}
	ecs.destroy(&engine.active_world)
	engine.active_world = next_world
	engine.has_active_world = true
	engine.active_scene_path = watch_scene(engine, resolved_path)
	if engine.scene_loop_active {run_start_systems(engine, &engine.active_world)}
	return true
}

active_world :: proc(engine: ^Engine) -> (^ecs.World, bool) {
	if engine == nil || !engine.has_active_world {return nil, false}
	return &engine.active_world, true
}

last_scene_error :: proc() -> string {return scene.last_load_error()}

// reload_scene_if_changed updates a loaded World when its scene or any nested
// referenced prefab changes. Component-value-only scene saves are applied onto
// the existing World and return false so cached Entity handles stay valid and
// reload callbacks do not run. Structural changes still rebuild the World and
// return true; game code must reacquire cached entity IDs after that.
reload_scene_if_changed :: proc(engine: ^Engine, world: ^ecs.World, path: string) -> bool {
	when Player_Build {return false}
	started := debug_profile_started()
	defer engine.debug.sample.scene_reload_ms += debug_profile_elapsed_ms(started)
	if !engine.project.hot_reload.enabled ||
	   !engine.project.hot_reload.scenes ||
	   !engine.hot_reload_due ||
	   !scene_changed(engine, path) {return false}
	reloaded, loaded := scene.load_with_layers(path, &engine.registry, engine.project.layers, project_scene_options(engine))
	if !loaded {return false}
	if ecs.apply_value_snapshot(world, &reloaded) {
		ecs.destroy(&reloaded)
		engine.active_scene_path = watch_scene(engine, path)
		return false
	}
	ecs.destroy(world)
	world^ = reloaded
	engine.active_scene_path = watch_scene(engine, path)
	return true
}

watch_scene :: proc(engine: ^Engine, path: string) -> string {
	owned_scene_path := ""
	for watched_path in engine.scene_watches {
		if watched_path == path {
			owned_scene_path = watched_path
			break
		}
	}
	if len(owned_scene_path) == 0 {
		owned_scene_path, _ = strings.clone(path)
	}
	if previous, watched := engine.scene_watches[owned_scene_path]; watched {
		destroy_scene_watch(previous)
		delete_key(&engine.scene_watches, owned_scene_path)
	}
	when Player_Build {
		// Retain the owned scene path for transitions and saves without polling
		// or collecting scene/prefab dependencies in a distributed game.
		engine.scene_watches[owned_scene_path] = make(map[string]i64)
		return owned_scene_path
	}
	paths, found := scene.dependency_paths(path)
	if !found {
		engine.scene_watches[owned_scene_path] = make(map[string]i64)
		return owned_scene_path
	}
	defer scene.destroy_dependency_paths(paths)
	watch := make(map[string]i64)
	for dependency_path in paths {
		if dependency_path != path && !engine.project.hot_reload.prefabs {continue}
		if _, exists := watch[dependency_path]; exists {continue}
		owned_dependency, _ := strings.clone(dependency_path)
		watch[owned_dependency] = pathutil.modified_time(dependency_path)
	}
	engine.scene_watches[owned_scene_path] = watch
	return owned_scene_path
}

destroy_scene_watch :: proc(watch: map[string]i64) {
	paths := make([dynamic]string)
	defer delete(paths)
	for path in watch {append(&paths, path)}
	delete(watch)
	for path in paths {delete(path)}
}

scene_changed :: proc(engine: ^Engine, path: string) -> bool {
	watch, found := engine.scene_watches[path]
	if !found {
		watch_scene(engine, path)
		return false
	}
	for dependency_path, recorded_time in watch {
		if pathutil.modified_time(dependency_path) != recorded_time {return true}
	}
	return false
}

// run follows a familiar game-object lifecycle: on_update changes game state,
// then on_draw presents that state. Rendering is deliberately outside update so
// component systems never have to mix simulation with raylib draw calls.
run_callbacks :: proc(engine: ^Engine, on_update: Update_Proc, on_draw: Draw_Proc) {
	defer shutdown(engine)
	bind_debug_console(engine, nil)
	frame_arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&frame_arena)
	defer mem.dynamic_arena_destroy(&frame_arena)
	// Publish interrupted batches while the loop's scratch allocator is alive.
	defer stop_debug_console(engine)

	for !engine.exit_requested && !window_should_close(engine) {
		context.temp_allocator = mem.dynamic_arena_allocator(&frame_arena)
		defer {
			engine.console.result_data = {}
			engine.console.frame_metadata = {}
			mem.dynamic_arena_reset(&frame_arena)
		}
		begin_frame(engine)
		if engine.exit_requested {break}
		simulation_budget := debug_simulation_budget(engine)
		for tick_index in 0..<simulation_budget {
			if engine.exit_requested {break}
			debug_prepare_simulation_tick(engine, tick_index)
			if !debug_simulation_tick(engine) {break}
			started := rl.GetTime()
			on_update(engine)
			elapsed_ms := (rl.GetTime() - started) * 1000
			engine.debug.sample.update_ms += elapsed_ms
			engine.debug.sample.game_systems_ms += elapsed_ms
			if engine.debug.steps_remaining > 0 {engine.debug.fixed_steps += 1}
			debug_simulation_finished(engine)
			if engine.save_request.action != .None {break}
		}

		draw_started := rl.GetTime()
		rl.BeginDrawing()
		if !render.begin_canvas(&engine.canvas,engine.project.render_2d) {request_exit(engine)}
		clear_background(engine)
		game_draw_started := debug_profile_started()
		on_draw(engine)
		engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(game_draw_started)
		render.end_canvas(&engine.canvas)
		flush_asset_diagnostics(engine)
		draw_debug_timing(engine)
		engine.console.frame_metadata = debug_frame_metadata(engine)
		console.finish_frame(&engine.console)
		draw_debug_selection(engine)
		console.draw(&engine.console)
		engine.debug.sample.render_ms = (rl.GetTime() - draw_started) * 1000
		rl.EndDrawing()
		show_window(engine)
		update_fps_title(engine)
		debug_profile_finished_frame(engine)
	}
}

run_project :: proc(engine: ^Engine) -> bool {
	if engine == nil || !engine.is_running {return false}
	defer shutdown(engine)
	if !engine.has_active_world {
		if len(engine.project.startup_scene) == 0 ||
		   !load_active_scene(engine, engine.project.startup_scene) {
			return false
		}
	}
	run_scene_loop(engine, &engine.active_world)
	return true
}

// run supports the simple engine-owned startup-scene workflow as well as the
// original callback loop used by low-level raylib examples.
run :: proc {
	run_project,
	run_callbacks,
}

// run_scene drives registered systems against a loaded World. It preserves the
// callback-based run API for small programs while providing the normal ECS
// lifecycle for games. Scene reload notifications happen before update systems.
run_scene :: proc(engine: ^Engine, world: ^ecs.World) {
	defer ecs.destroy(world)
	defer shutdown(engine)
	run_scene_loop(engine, world)
}

run_scene_loop :: proc(engine: ^Engine, world: ^ecs.World) {
	bind_debug_console(engine, world)
	engine.scene_loop_active = true
	run_start_systems(engine, world)
	defer {
		run_shutdown_systems(engine, world)
		engine.scene_loop_active = false
		engine.debug.world = nil
	}
	frame_arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&frame_arena)
	defer mem.dynamic_arena_destroy(&frame_arena)
	defer stop_debug_console(engine)
	for !engine.exit_requested && !window_should_close(engine) {
		// Scratch results belong to this frame; keep blocks for reuse without
		// resetting temporary allocations owned by the caller of run_scene.
		context.temp_allocator = mem.dynamic_arena_allocator(&frame_arena)
		defer {
			engine.console.result_data = {}
			engine.console.frame_metadata = {}
			mem.dynamic_arena_reset(&frame_arena)
		}
		begin_frame(engine)
		if engine.exit_requested {break}
		if world == &engine.active_world {process_save_requests(engine)}
		if len(engine.active_scene_path) > 0 &&
		   reload_scene_if_changed(engine, world, engine.active_scene_path) {
			run_scene_reload_systems(engine, world)
		}
		profiled_sync_terrains(engine, world)
		profiled_sync_navigation_3d(engine, world)
		render.update_tilesets(world, &engine.assets)
		game_systems_started := debug_profile_started()
		for system in engine.systems {
			if system.ui_update != nil {system.ui_update(engine, world)}
		}
		engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(game_systems_started)
		simulation_budget := debug_simulation_budget(engine)
		for tick_index in 0..<simulation_budget {
			if engine.exit_requested {break}
			debug_prepare_simulation_tick(engine, tick_index)
			if !debug_simulation_tick(engine) {break}
			fixed_started := rl.GetTime()
			run_fixed_pipeline(engine, world)
			engine.debug.sample.fixed_update_ms += (rl.GetTime() - fixed_started) * 1000
			update_started := rl.GetTime()
			update_orbit_cameras_3d(engine, world)
			run_update_systems(engine, world)
			ecs.update_camera_follows_2d(
				world,
				engine.delta_time,
				canvas_size(engine),
			)
			render.update_sprite_animators(world, &engine.assets, engine.delta_time)
			post_animation_started := debug_profile_started()
			for system in engine.systems {
				if system.post_animation != nil {system.post_animation(engine, world)}
			}
			engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(post_animation_started)
			ecs.update_particles_2d(world, engine.delta_time, engine.worker_pool)
			ecs.update_lifetimes(world, engine.delta_time)
			engine.debug.sample.update_ms += (rl.GetTime() - update_started) * 1000
			debug_simulation_finished(engine)
			// Process queued saves/loads at the next frame boundary before another
			// simulation tick, just as ordinary stepping does.
			if engine.save_request.action != .None {break}
		}
		audio.update(&engine.audio, world, engine.frame_delta_time)

		draw_started := rl.GetTime()
		rl.BeginDrawing()
		if !render.begin_canvas(&engine.canvas,engine.project.render_2d) {request_exit(engine)}
		clear_background(engine)
		run_pre_draw_systems(engine, world)
		render.draw_scene_2d(world, &engine.assets)
		run_draw_systems(engine, world)
		draw_gizmos(engine, world)
		render.end_canvas(&engine.canvas)
		draw_ui_started := debug_profile_started()
		for system in engine.systems {if system.draw_ui != nil {system.draw_ui(engine,world)}}
		engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(draw_ui_started)
		flush_asset_diagnostics(engine)
		draw_debug_timing(engine)
		engine.console.frame_metadata = debug_frame_metadata(engine)
		console.finish_frame(&engine.console)
		draw_debug_selection(engine)
		console.draw(&engine.console)
		engine.debug.sample.render_ms = (rl.GetTime() - draw_started) * 1000
		rl.EndDrawing()
		show_window(engine)
		update_fps_title(engine)
		debug_profile_finished_frame(engine)
	}
}

// Measure completed frames against wall time, including presentation/frame
// limiting. Simulation delta is capped and would overstate FPS after stalls.
update_fps_title :: proc(engine: ^Engine) {
	when Player_Build {return}
	engine.fps_sample_frames += 1
	now := rl.GetTime()
	elapsed := now - engine.fps_sample_started
	if elapsed < 1 {return}
	fps := u64(f64(engine.fps_sample_frames) / elapsed + 0.5)
	engine.debug.fps = f64(engine.fps_sample_frames) / elapsed
	if engine.project.window.show_fps {
		rl.SetWindowTitle(fmt.ctprintf("%s | %d FPS", engine.project.window.title, fps))
	}
	engine.fps_sample_started = now
	engine.fps_sample_frames = 0
}

// request_exit stops the active loop after the current frame. GPU-backed
// systems are then shut down before the engine closes the raylib window.
request_exit :: proc(engine: ^Engine) {
	if engine != nil {engine.exit_requested = true}
}

// Game pause is independent of the developer console's pause/step controls.
// UI updates, rendering, file polling, and audio servicing continue.
set_paused :: proc(engine: ^Engine, paused: bool) {
	if engine == nil || engine.game_paused == paused {return}
	engine.game_paused = paused
	engine.fixed_accumulator = 0
}

is_paused :: proc(engine: ^Engine) -> bool {
	return engine != nil && (engine.game_paused || (!Player_Build && engine.debug.paused))
}

run_start_systems :: proc(engine: ^Engine, world: ^ecs.World) {
	profiled_sync_terrains(engine, world)
	profiled_sync_navigation_3d(engine, world)
	for system in engine.systems {
		if system.start != nil {system.start(engine, world)}
	}
}

run_fixed_pipeline :: proc(engine: ^Engine, world: ^ecs.World) {
	engine.fixed_accumulator += engine.delta_time
	steps := 0
	for engine.fixed_accumulator >= engine.fixed_delta_time && steps < 8 {
		game_systems_started := debug_profile_started()
		for system in engine.systems {
			if system.fixed_update != nil {system.fixed_update(engine, world)}
		}
		engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(game_systems_started)
		navigation_started := debug_profile_started()
		ecs.update_navigation_3d(world, engine.fixed_delta_time, engine.worker_pool)
		engine.debug.sample.navigation_3d_ms += debug_profile_elapsed_ms(navigation_started)
		physics_2d_started := debug_profile_started()
		ecs.physics_2d_update(world, engine.fixed_delta_time)
		engine.debug.sample.physics_2d_ms += debug_profile_elapsed_ms(physics_2d_started)
		physics_3d_started := debug_profile_started()
		ecs.physics_3d_update(world, engine.fixed_delta_time)
		engine.debug.sample.physics_3d_ms += debug_profile_elapsed_ms(physics_3d_started)
		ecs.update_triggers_3d(world)
		game_systems_started = debug_profile_started()
		for system in engine.systems {
			if system.post_physics != nil {system.post_physics(engine, world)}
		}
		engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(game_systems_started)
		engine.debug.fixed_steps += 1
		engine.fixed_accumulator -= engine.fixed_delta_time
		steps += 1
	}
	if steps == 8 {engine.fixed_accumulator = 0}
}

run_shutdown_systems :: proc(engine: ^Engine, world: ^ecs.World) {
	for index := len(engine.systems) - 1; index >= 0; index -= 1 {
		system := engine.systems[index]
		if system.shutdown != nil {system.shutdown(engine, world)}
	}
}

run_update_systems :: proc(engine: ^Engine, world: ^ecs.World) {
	started := debug_profile_started()
	defer engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(started)
	for system in engine.systems {
		if system.update != nil {system.update(engine, world)}
	}
}

run_draw_systems :: proc(engine: ^Engine, world: ^ecs.World) {
	started := debug_profile_started()
	defer engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(started)
	for system in engine.systems {
		if system.draw != nil {system.draw(engine, world)}
	}
}

run_pre_draw_systems :: proc(engine: ^Engine, world: ^ecs.World) {
	started := debug_profile_started()
	defer engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(started)
	for system in engine.systems {
		if system.pre_draw != nil {system.pre_draw(engine, world)}
	}
}

run_scene_reload_systems :: proc(engine: ^Engine, world: ^ecs.World) {
	profiled_sync_terrains(engine, world)
	profiled_sync_navigation_3d(engine, world)
	started := debug_profile_started()
	defer engine.debug.sample.game_systems_ms += debug_profile_elapsed_ms(started)
	for system in engine.systems {
		if system.on_scene_reloaded != nil {system.on_scene_reloaded(engine, world)}
	}
}

update_orbit_cameras_3d :: proc(engine: ^Engine, world: ^ecs.World) {
	for entity in ecs.entities_with_component(world, "OrbitCamera3D") {
		orbit, has_orbit := ecs.get_orbit_camera_3d(world, entity)
		camera, has_camera := ecs.get_camera_3d(world, entity)
		if !has_orbit || !has_camera {continue}
		transform := ecs.update_orbit_camera_3d(&orbit, &engine.input, engine.delta_time)
		if parent, parented:=ecs.get_parent(world,entity); parented {
			position, valid:=ecs.inverse_transform_point_3d(ecs.world_transform_3d(world,parent),transform.position)
			if !valid {continue}
			transform.position=position
		}
		camera.target = orbit.target
		ecs.set_orbit_camera_3d(world, entity, orbit)
		ecs.set_transform(world, entity, transform)
		ecs.set_camera_3d(world, entity, camera)
	}
}

begin_frame :: proc(engine: ^Engine) {
	update_window_state(engine)
	engine.debug.frame += 1
	engine.debug.frame_started = rl.GetTime()
	engine.debug.sample = {}
	real_delta := rl.GetFrameTime()
	// Keep the previous completed frame's elapsed time, including frame pacing.
	when !Player_Build {engine.debug.frame_ms = f64(real_delta) * 1000}
	update_gamepad_exit(engine, real_delta)
	engine.delta_time = real_delta
	if engine.delta_time > Max_Simulation_Delta {
		engine.delta_time = Max_Simulation_Delta
	}
	engine.frame_delta_time = engine.delta_time
	engine.hot_reload_due = hot_reload_poll_due(engine)
	asset_refresh_started := debug_profile_started()
	assets.pump_asset_jobs(&engine.assets)
	when !Player_Build {
		assets.advance_reload_poll(&engine.assets, asset_reload_kinds(engine.project.hot_reload), engine.hot_reload_due)
	}
	engine.debug.sample.asset_refresh_ms += debug_profile_elapsed_ms(asset_refresh_started)
	flush_asset_diagnostics(engine)
	// This runs before update resets frame capture. Respect a UI that captured
	// the preceding frame, as well as the console's current focus.
	if !Player_Build && !console.is_open(&engine.console) && !engine.input.captured && rl.IsKeyPressed(.F3) {
		engine.gizmos.enabled = !engine.gizmos.enabled
		if engine.gizmos.enabled {
			console.info(&engine.console, "Gizmos enabled")
		} else {
			console.info(&engine.console, "Gizmos disabled")
		}
	}
	input.update(&engine.input)
	sync_cursor_activity(engine)
	sync_console_cursor(engine)
	console_was_open := console.is_open(&engine.console)
	console.update(&engine.console)
	sync_console_cursor(engine)
	if !console.is_open(&engine.console) {clear_debug_selection(engine)}
	if console_was_open || console.is_open(&engine.console) {input.capture(&engine.input)}
	if console_was_open && console.is_open(&engine.console) && rl.IsMouseButtonPressed(.LEFT) {
		debug_pick_scene(engine, rl.GetMousePosition(),
			{f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())},
			{f32(rl.GetRenderWidth()), f32(rl.GetRenderHeight())})
	}
	finish_exit_console(engine)
}

// Escape belongs to the open console. raylib's desktop event polling resets
// the close flag on the next frame, so consuming it here preserves games'
// custom exit-key settings without replacing them with SetExitKey.
@(private)
window_should_close :: proc(engine: ^Engine) -> bool {
	if console.is_open(&engine.console) && rl.IsKeyPressed(.ESCAPE) {return false}
	return rl.WindowShouldClose()
}

flush_asset_diagnostics :: proc(engine: ^Engine) {
	if engine == nil {return}
	for diagnostic in assets.pending_diagnostics(&engine.assets) {
		message := assets.format_diagnostic(diagnostic)
		console.error(&engine.console, message)
		delete(message)
	}
	assets.clear_pending_diagnostics(&engine.assets)
}

clear_background :: proc(engine: ^Engine) {
	rl.ClearBackground(
		rl.Color {
			engine.project.background_color[0],
			engine.project.background_color[1],
			engine.project.background_color[2],
			engine.project.background_color[3],
		},
	)
}

@(private)
asset_reload_kinds :: proc(settings: Hot_Reload_Settings) -> assets.Asset_Reload_Kinds {
	kinds: assets.Asset_Reload_Kinds
	if !settings.enabled {return kinds}
	if settings.shadow_profiles {kinds += {.Shadow_Profiles}}
	if settings.textures {kinds += {.Textures}}
	if settings.models {kinds += {.Models}}
	if settings.terrains {kinds += {.Terrains}}
	if settings.navmeshes {kinds += {.Navmeshes}}
	if settings.materials {kinds += {.Materials}}
	if settings.animations {kinds += {.Animations}}
	if settings.tilesets {kinds += {.Tilesets}}
	return kinds
}

hot_reload_poll_due :: proc(engine: ^Engine) -> bool {
	when Player_Build {return false}
	if !engine.project.hot_reload.enabled {return false}
	engine.hot_reload_elapsed += engine.delta_time
	interval := f32(engine.project.hot_reload.poll_interval_ms) / 1000
	if engine.hot_reload_elapsed < interval {return false}
	engine.hot_reload_elapsed = 0
	return true
}

shutdown :: proc(engine: ^Engine) {
	if engine.is_running {
		delete(engine.debug.navmesh_entity)
		engine.debug.navmesh_entity = ""
		engine.gizmos.navmesh_entity = ""
		engine.gizmos.navmesh_runtime_entity = 0
		delete(engine.save_request.name)
		engine.save_request = {}
		save.destroy(&engine.saves)
		stop_debug_console(engine)
		assets.configure_asset_jobs(&engine.assets,nil)
		jobs.destroy(engine.worker_pool)
		engine.worker_pool = nil
		if engine.has_active_world {
			ecs.destroy(&engine.active_world)
			engine.has_active_world = false
		}
		audio.shutdown(&engine.audio)
		console.destroy(&engine.console)
		render.destroy_canvas(&engine.canvas)
		assets.shutdown(&engine.assets)
		ecs.destroy_registry(&engine.registry)
		scene_paths := make([dynamic]string)
		for path, watch in engine.scene_watches {
			append(&scene_paths, path)
			destroy_scene_watch(watch)
		}
		delete(engine.scene_watches)
		for path in scene_paths {delete(path)}
		delete(scene_paths)
		delete(engine.systems)
		input.destroy(&engine.input)
		destroy_project(&engine.project)
		restore_shutdown_cursor(engine)
		// CloseWindow retains config flags. A retained fullscreen flag would
		// bypass hidden creation when another engine starts in this process.
		rl.SetWindowState({.WINDOW_HIDDEN})
		when ODIN_OS == .Windows {
			// GLFW ignores hide requests in exclusive fullscreen. Hide the
			// native surface before restoring its mode so shutdown stays hidden.
			ShowWindow(rl.GetWindowHandle(), 0) // SW_HIDE
		}
		reset_window_mode()
		if engine.window.hidden {restore_hidden_event_policy(engine)}
		rl.CloseWindow()
		engine.is_running = false
	}
}
