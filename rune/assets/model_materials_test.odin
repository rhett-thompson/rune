package assets

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"
import "rune:memory"

@(test)
model_material_defaults_parse_slot_paths_and_reject_invalid_data :: proc(t: ^testing.T) {
	value: json.Value
	document: string = `{"materials":{"0":"materials/a.json","3":"materials/b.json"}}`
	testing.expect(t, json.unmarshal(transmute([]u8)document, &value) == nil)
	defer json.destroy_value(value)
	paths, ok := model_material_paths_from_json(value)
	defer destroy_model_material_paths(paths)
	testing.expect(t, ok && len(paths) == 2 && paths[0] == "materials/a.json" && paths[3] == "materials/b.json")
	invalid_documents := []string{
		`{}`, `{"materials":[]}`, `{"materials":{"-1":"materials/a.json"}}`,
		`{"materials":{"2147483648":"materials/a.json"}}`,
		`{"materials":{"0":""}}`, `{"materials":{"0":13}}`,
		`{"materials":{"0":"materials/a.json","00":"materials/b.json"}}`,
	}
	for invalid_document in invalid_documents {
		invalid: json.Value
		if !testing.expect(t, json.unmarshal(transmute([]u8)invalid_document, &invalid) == nil) {continue}
		parsed, parsed_ok := model_material_paths_from_json(invalid)
		testing.expect(t, !parsed_ok, invalid_document)
		destroy_model_material_paths(parsed)
		json.destroy_value(invalid)
	}
}

@(test)
model_material_defaults_watch_creation_replace_invalid_and_removal :: proc(t: ^testing.T) {
	file, error := os.create_temp_file("", "rune-model-materials-*.obj")
	if !testing.expect(t, error == nil) {return}
	model, _ := strings.clone(os.name(file))
	defer delete(model)
	testing.expect(t, os.close(file) == nil)
	defer os.remove(model)
	sidecar := fmt.aprintf("%s.materials.json", model)
	defer delete(sidecar)
	defer os.remove(sidecar)
	manager := material_preview_test_manager()
	defer shutdown(&manager)
	testing.expect(t, len(model_material_paths(&manager, model)) == 0)
	testing.expect(t, len(manager.diagnostics.pending) == 0, "absent optional sidecars are quiet")
	testing.expect(t, os.write_entire_file(sidecar, `{"materials":{"0":"materials/first.json"}}`) == nil)
	refresh_materials(&manager)
	testing.expect(t, model_material_path(&manager, model, 0) == "materials/first.json")
	revision := material_asset_revision(&manager)
	testing.expect(t, revision == 2, "sidecar creation invalidates existing renderer and instance caches")
	testing.expect(t, os.write_entire_file(sidecar, `{"materials":{"0":false}}`) == nil)
	// Force a distinct observed time rather than relying on filesystem resolution.
	cached := manager.model_materials[model]; cached.modified_time = -2; manager.model_materials[model] = cached
	refresh_materials(&manager)
	testing.expect(t, model_material_path(&manager, model, 0) == "materials/first.json")
	testing.expect(t, material_asset_revision(&manager) == revision, "invalid replacements retain the working material")
	testing.expect(t, os.write_entire_file(sidecar, `{"materials":{"0":"materials/second.json"}}`) == nil)
	cached = manager.model_materials[model]; cached.modified_time = -2; manager.model_materials[model] = cached
	refresh_materials(&manager)
	testing.expect(t, model_material_path(&manager, model, 0) == "materials/second.json")
	testing.expect(t, material_asset_revision(&manager) == revision + 1)
	testing.expect(t, os.remove(sidecar) == nil)
	refresh_materials(&manager)
	testing.expect(t, model_material_path(&manager, model, 0) == "")
	testing.expect(t, material_asset_revision(&manager) == revision + 2, "removing the sidecar restores unassigned slots")
}

@(test)
model_material_defaults_parse_mesh_maps_atomically_and_own_paths :: proc(t: ^testing.T) {
	for document in ([]string{
		`{"meshes":{"3":"materials/cloth.json"}}`,
		`{"materials":{},"meshes":{"3":"materials/cloth.json"},"tool":{"version":1}}`,
		`{"materials":{"0":"materials/stone.json"},"meshes":{"3":"materials/cloth.json"}}`,
	}) {
		value: json.Value
		if !testing.expect(t, json.unmarshal(transmute([]u8)document, &value) == nil) {continue}
		defaults, ok := model_material_defaults_from_json(value)
		json.destroy_value(value)
		testing.expect(t, ok && defaults.meshes[3] == "materials/cloth.json", "owned defaults outlive the parsed JSON")
		destroy_model_material_defaults(&defaults)
		testing.expect(t, defaults.materials == nil && defaults.meshes == nil)
	}
	for document in ([]string{
		`{"unrelated":{}}`, `{"meshes":[]}`, `{"meshes":null}`,
		`{"meshes":{"-1":"materials/a.json"}}`,
		`{"meshes":{"2147483648":"materials/a.json"}}`,
		`{"meshes":{"0":"materials/a.json","00":"materials/b.json"}}`,
		`{"meshes":{"0":""}}`, `{"meshes":{"0":true}}`,
		`{"materials":{"0":"materials/a.json"},"meshes":{"0":false}}`,
		`{"materials":null,"meshes":{"0":"materials/a.json"}}`,
	}) {
		value: json.Value
		if !testing.expect(t, json.unmarshal(transmute([]u8)document, &value) == nil) {continue}
		defaults, ok := model_material_defaults_from_json(value)
		json.destroy_value(value)
		testing.expect(t, !ok && defaults.materials == nil && defaults.meshes == nil, document)
		destroy_model_material_defaults(&defaults)
	}
}

@(test)
model_mesh_material_defaults_reload_both_maps_and_preserve_invalid_replacements :: proc(t: ^testing.T) {
	file, error := os.create_temp_file("", "rune-model-mesh-materials-*.obj")
	if !testing.expect(t, error == nil) {return}
	model, _ := strings.clone(os.name(file))
	defer delete(model)
	assert(os.close(file) == nil)
	defer os.remove(model)
	sidecar := fmt.aprintf("%s.materials.json", model)
	defer delete(sidecar)
	defer os.remove(sidecar)
	manager := material_preview_test_manager()
	defer shutdown(&manager)
	testing.expect(t, len(model_mesh_material_paths(&manager, model)) == 0)
	testing.expect(t, len(manager.diagnostics.pending) == 0)
	initial_memory := memory_stats(&manager).map_bytes
	assert(os.write_entire_file(sidecar, `{"meshes":{"3":"materials/cloth.json"}}`) == nil)
	refresh_materials(&manager)
	defaults := model_material_defaults(&manager, model)
	testing.expect(t, len(defaults.materials) == 0 && defaults.meshes[3] == "materials/cloth.json")
	revision := material_asset_revision(&manager)
	testing.expect(t, revision == 2, "mesh-only creation invalidates material consumers")
	testing.expect(t, memory_stats(&manager).map_bytes == initial_memory + memory.map_bytes(defaults.meshes),
		"memory statistics include the owned mesh mapping")

	for document in ([]string{
		`{"materials":{"0":"materials/stone.json"},"meshes":{"3":false}}`,
		`{"materials":false,"meshes":{"3":"materials/other.json"}}`,
	}) {
		assert(os.write_entire_file(sidecar, document) == nil)
		cached := manager.model_materials[model]
		cached.modified_time = -2
		manager.model_materials[model] = cached
		refresh_materials(&manager)
		defaults = model_material_defaults(&manager, model)
		testing.expect(t, len(defaults.materials) == 0 && defaults.meshes[3] == "materials/cloth.json")
		testing.expect(t, material_asset_revision(&manager) == revision, "either invalid map retains both previous maps")
	}
	assert(os.write_entire_file(sidecar, `{"materials":{"0":"materials/stone.json"},"meshes":{"3":"materials/cloth.json"}}`) == nil)
	cached := manager.model_materials[model]
	cached.modified_time = -2
	manager.model_materials[model] = cached
	refresh_materials(&manager)
	defaults = model_material_defaults(&manager, model)
	testing.expect(t, defaults.materials[0] == "materials/stone.json" && defaults.meshes[3] == "materials/cloth.json")
	testing.expect(t, material_asset_revision(&manager) == revision + 1)

	loaded, ok := load_model_material_defaults(sidecar)
	testing.expect(t, ok && loaded.materials[0] == defaults.materials[0] && loaded.meshes[3] == defaults.meshes[3])
	testing.expect(t, raw_data(loaded.meshes[3]) != raw_data(defaults.meshes[3]), "the owned loader is independent of cached defaults")
	destroy_model_material_defaults(&loaded)
	legacy, legacy_ok := load_model_material_paths(sidecar)
	testing.expect(t, legacy_ok && legacy[0] == "materials/stone.json", "the legacy loader still returns slot paths")
	destroy_model_material_paths(legacy)

	assert(filepath.is_abs(model))
	invalid: Model_Material_Defaults
	invalid_paths := make(json.Object)
	defer delete(invalid_paths)
	invalid_paths["3"] = json.String(model)
	value := make(json.Object)
	defer delete(value)
	value["meshes"] = invalid_paths
	invalid, ok = model_material_defaults_from_json(value)
	testing.expect(t, !ok && invalid.meshes == nil, "mesh paths remain project-relative")
	destroy_model_material_defaults(&invalid)

	assert(os.remove(sidecar) == nil)
	refresh_materials(&manager)
	defaults = model_material_defaults(&manager, model)
	testing.expect(t, len(defaults.materials) == 0 && len(defaults.meshes) == 0)
	testing.expect(t, material_asset_revision(&manager) == revision + 2, "deletion removes slot and mesh defaults together")
}
