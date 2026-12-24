package assets

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:testing"

@(test)
asset_caches_keep_manager_allocator_through_frame_reset_and_reload :: proc(t: ^testing.T) {
	root, err := os.make_directory_temp("", "rune-asset-cache-*", context.allocator)
	if !testing.expect(t, err == nil) {return}
	defer delete(root)
	defer os.remove(root)
	events := fmt.tprintf("%s/events.json", root)
	sidecar := fmt.tprintf("%s/model.glb.materials.json", root)
	authored := fmt.tprintf("%s/preview.json", root)
	sprite := fmt.tprintf("%s/sprite.json", root)
	defer os.remove(events)
	defer os.remove(sidecar)
	defer os.remove(authored)
	defer os.remove(sprite)
	assert(os.write_entire_file(authored, `{"albedo":"base.png"}`) == nil)
	assert(os.write_entire_file(sprite, `{"texture":"sheet.png","frame_size":[8,8],"clips":{"idle":{"frames":[0]}}}`) == nil)

	tracker: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker, context.allocator)
	tracker.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	defer mem.tracking_allocator_destroy(&tracker)
	frame: mem.Dynamic_Arena
	mem.dynamic_arena_init(&frame)
	defer mem.dynamic_arena_destroy(&frame)

	owner := mem.tracking_allocator(&tracker)
	context.allocator = owner
	manager := init_manager(root)
	context.temp_allocator = mem.dynamic_arena_allocator(&frame)
	context.allocator = context.temp_allocator
	defer {
		shutdown(&manager)
		testing.expect(t, len(tracker.bad_free_array) == 0, "the manager only frees its own allocations")
		testing.expect(t, len(tracker.allocation_map) == 0, "shutdown releases manager data while the caller uses frame scratch")
	}

	for name, index in ([2]string{"first", "second"}) {
		track := fmt.tprint(`{"clips":{"walk":[{"time":1,"name":"`, name, `"}]}}`, sep = "")
		slots := fmt.tprint(`{"materials":{"0":"`, name, `.json"},"meshes":{"1":"trim.json"}}`, sep = "")
		assert(os.write_entire_file(events, track) == nil)
		assert(os.write_entire_file(sidecar, slots) == nil)
		if index > 0 {
			// Force a reload independent of filesystem timestamp resolution.
			for _, &cached in manager.model_events {cached.modified_time = -2}
			for _, &cached in manager.model_materials {cached.modified_time = -2}
			// The same public refresh calls also replace authored assets.
			for _, &cached in manager.materials {cached.modified_time = -2}
			for _, &cached in manager.animations {cached.modified_time = -2}
			refresh_animations(&manager)
			refresh_materials(&manager)
		}
		base, base_ok := authored_material_data(&manager, "preview.json")
		clip, clip_revision, clip_ok := animation(&manager, "sprite.json")
		testing.expect(t, base_ok && rawptr(raw_data(base.texture)) in tracker.allocation_map)
		testing.expect(t, clip_ok && clip_revision == u64(index + 1) && rawptr(raw_data(clip.texture)) in tracker.allocation_map)
		assert(set_material_preview(&manager, strings.clone("preview.json"), {texture = fmt.tprintf("%s.png", name)}))
		markers, revision, ok := model_events(&manager, strings.clone("events.json"))
		defaults := model_material_defaults(&manager, strings.clone("model.glb"))
		if !testing.expect(t, ok && revision == u64(index + 1) && len(markers.clips["walk"]) == 1) {return}

		// Check ownership before recycling any storage that a regression could leave live.
		testing.expect(t, manager.material_previews.allocator == owner && manager.material_dependencies.allocator == owner)
		testing.expect(t, manager.material_texture_watches.allocator == owner && manager.material_file_versions.allocator == owner)
		testing.expect(t, rawptr(raw_data(manager.material_previews["preview.json"].texture)) in tracker.allocation_map)
		testing.expect(t, manager.model_events.allocator == owner && markers.clips.allocator == owner)
		testing.expect(t, rawptr(raw_data(markers.clips["walk"])) in tracker.allocation_map)
		testing.expect(t, rawptr(raw_data(markers.clips["walk"][0].name)) in tracker.allocation_map)
		testing.expect(t, manager.model_materials.allocator == owner)
		testing.expect(t, defaults.materials.allocator == owner && defaults.meshes.allocator == owner)
		testing.expect(t, rawptr(raw_data(defaults.materials[0])) in tracker.allocation_map)
		testing.expect(t, rawptr(raw_data(defaults.meshes[1])) in tracker.allocation_map)
		for path in manager.retained_paths {
			if !testing.expect(t, rawptr(raw_data(path)) in tracker.allocation_map) {return}
		}
		if testing.failed(t) {return}

		if index == 0 {
			// Failed reloads keep the old markers and queue a diagnostic for later delivery.
			assert(os.write_entire_file(events, `{}`) == nil)
			for _, &cached in manager.model_events {cached.modified_time = -2}
			refresh_animations(&manager)
			pending := pending_diagnostics(&manager)
			if !testing.expect(t, len(pending) == 1 && rawptr(raw_data(pending[0].detail)) in tracker.allocation_map) {return}
		}
		mem.dynamic_arena_reset(&frame)
		_ = make([]byte, 4096, context.temp_allocator)
		preview, found := material_data(&manager, "preview.json")
		testing.expect(t, found && preview.texture == fmt.tprintf("%s.png", name))
		testing.expect(t, material_path_revision(&manager, "preview.json") != 0)
		current, current_revision, loaded := model_events(&manager, "events.json")
		testing.expect(t, loaded && current_revision == revision)
		testing.expect(t, len(current.clips["walk"]) == 1 && current.clips["walk"][0].name == name)
		cached := model_material_defaults(&manager, "model.glb")
		testing.expect(t, cached.materials[0] == fmt.tprintf("%s.json", name) && cached.meshes[1] == "trim.json")
	}
	pending := pending_diagnostics(&manager)
	testing.expect(t, len(pending) == 1 && pending[0].asset_path == "events.json" && pending[0].operation == .Reload)
	testing.expect(t, len(manager.diagnostics.reported) == 0, "a successful reload resolves the failure")
	clear_pending_diagnostics(&manager)
	testing.expect(t, clear_material_preview(&manager, "preview.json"))
	restored, found := material_data(&manager, "preview.json")
	testing.expect(t, found && restored.texture == "base.png")
	assert(set_material_preview(&manager, "preview.json", {texture = "temporary.png"}))
	clear_material_previews(&manager)
	testing.expect(t, !has_material_preview(&manager, "preview.json"))
	assert(set_material_preview(&manager, "remaining.json", {texture = "remaining.png"}))
}
