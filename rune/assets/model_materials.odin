package assets

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strconv"

Model_Materials_Asset :: struct {
	sidecar_path: string,
	materials: map[i32]string,
	meshes: map[i32]string,
	modified_time: i64,
}

Model_Material_Defaults :: struct {
	materials, meshes: map[i32]string,
}

// Borrow defaults from <model path>.materials.json. Material keys address
// imported zero-based slots; mesh keys address imported zero-based meshes.
// Values are project-relative material paths.
// Missing files are watched quietly so editors may create them during play.
// Borrowed maps and strings may be replaced by refresh_materials or shutdown.
model_material_defaults :: proc(manager: ^Asset_Manager, model: string) -> Model_Material_Defaults {
	if manager == nil || model == "" {return {}}
	if cached, found := manager.model_materials[model]; found {return {cached.materials, cached.meshes}}
	sidecar := fmt.aprintf("%s.materials.json", model)
	defer delete(sidecar)
	path := retain_path(manager, sidecar)
	full_path := resolve_path(manager, path)
	modified := modified_time(full_path)
	defaults: Model_Material_Defaults
	if modified >= 0 {
		loaded, ok := load_model_material_defaults(full_path)
		if ok {
			defaults = loaded
		} else {
			report_failure(manager, {kind = .Material, operation = .Load, source_path = path,
				field = "$", asset_path = path, detail = "invalid model material defaults"})
		}
	}
	if manager.model_materials == nil {manager.model_materials = make(map[string]Model_Materials_Asset)}
	manager.model_materials[retain_path(manager, model)] = {
		sidecar_path=path, materials=defaults.materials, meshes=defaults.meshes, modified_time=modified,
	}
	return defaults
}

// Borrow imported-slot defaults, with the same lifetime as model_material_defaults.
model_material_paths :: proc(manager: ^Asset_Manager, model: string) -> map[i32]string {
	return model_material_defaults(manager, model).materials
}

// Borrow imported-mesh defaults, with the same lifetime as model_material_defaults.
model_mesh_material_paths :: proc(manager: ^Asset_Manager, model: string) -> map[i32]string {
	return model_material_defaults(manager, model).meshes
}

model_material_path :: proc(manager: ^Asset_Manager, model: string, slot: i32) -> string {
	return model_material_paths(manager, model)[slot]
}

// Return true after a valid replacement or removal of existing bindings.
@(private)
refresh_model_materials :: proc(manager: ^Asset_Manager) -> bool {
	changed := false
	for _, &cached in manager.model_materials {
		modified := reload_stamp(manager, cached.sidecar_path, cached.modified_time)
		if modified == cached.modified_time {continue}
		cached.modified_time = modified
		if modified < 0 {
			changed = changed || len(cached.materials) > 0 || len(cached.meshes) > 0
			destroy_model_material_paths(cached.materials)
			destroy_model_material_paths(cached.meshes)
			cached.materials, cached.meshes = nil, nil
			resolve_asset_failure(manager, cached.sidecar_path, "$", cached.sidecar_path)
			continue
		}
		defaults, ok := load_model_material_defaults(resolve_path(manager, cached.sidecar_path))
		if !ok {
			report_failure(manager, {kind = .Material, operation = .Reload, source_path = cached.sidecar_path,
				field = "$", asset_path = cached.sidecar_path,
				detail = "invalid model material defaults; keeping previous defaults"})
			continue
		}
		destroy_model_material_paths(cached.materials)
		destroy_model_material_paths(cached.meshes)
		cached.materials, cached.meshes = defaults.materials, defaults.meshes
		resolve_asset_failure(manager, cached.sidecar_path, "$", cached.sidecar_path)
		changed = true
	}
	return changed
}

// Successful data is owned by the caller, including every material path.
load_model_material_paths :: proc(path: string) -> (map[i32]string, bool) {
	defaults, ok := load_model_material_defaults(path)
	destroy_model_material_paths(defaults.meshes)
	return defaults.materials, ok
}

// Successful data owns both maps and their strings. Release with
// destroy_model_material_defaults after use.
load_model_material_defaults :: proc(path: string) -> (Model_Material_Defaults, bool) {
	bytes, error := os.read_entire_file(path, context.allocator)
	if error != nil {return {}, false}
	defer delete(bytes)
	value: json.Value
	json_error := json.unmarshal(bytes, &value)
	defer json.destroy_value(value)
	if json_error != nil {return {}, false}
	return model_material_defaults_from_json(value)
}

destroy_model_material_defaults :: proc(defaults: ^Model_Material_Defaults) {
	destroy_model_material_paths(defaults.materials)
	destroy_model_material_paths(defaults.meshes)
	defaults^ = {}
}

@(private)
model_material_paths_from_json :: proc(value: json.Value) -> (map[i32]string, bool) {
	defaults, ok := model_material_defaults_from_json(value)
	destroy_model_material_paths(defaults.meshes)
	return defaults.materials, ok
}

@(private)
model_material_defaults_from_json :: proc(value: json.Value) -> (Model_Material_Defaults, bool) {
	object, ok := value.(json.Object)
	if !ok {return {}, false}
	materials, has_materials := object["materials"]
	meshes, has_meshes := object["meshes"]
	if !has_materials && !has_meshes {return {}, false}
	result: Model_Material_Defaults
	valid := false
	defer if !valid {destroy_model_material_defaults(&result)}
	if has_materials {
		result.materials, ok = model_material_map_from_json(materials)
		if !ok {return {}, false}
	}
	if has_meshes {
		result.meshes, ok = model_material_map_from_json(meshes)
		if !ok {return {}, false}
	}
	valid = true
	return result, true
}

@(private)
model_material_map_from_json :: proc(value: json.Value) -> (map[i32]string, bool) {
	bindings, ok := value.(json.Object)
	if !ok {return nil, false}
	result := make(map[i32]string)
	valid := false
	defer if !valid {destroy_model_material_paths(result)}
	for key, value in bindings {
		slot, slot_ok := strconv.parse_int(key, 10)
		path, path_ok := value.(json.String)
		if !slot_ok || slot < 0 || slot > 2147483647 || !path_ok || path == "" || filepath.is_abs(path) {return nil, false}
		if _, duplicate := result[i32(slot)]; duplicate {return nil, false}
		result[i32(slot)] = clone_asset_string(path)
	}
	valid = true
	return result, true
}

@(private)
destroy_model_material_paths :: proc(materials: map[i32]string) {
	for _, path in materials {delete(path)}
	delete(materials)
}
