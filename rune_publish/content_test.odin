package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"
import "rune:pathutil"

content_test_root :: proc(t: ^testing.T) -> string {
	testing.expect(t, os.make_directory_all("build") == nil || os.is_directory("build"))
	root, error := os.make_directory_temp("build", "publisher-content-*", context.allocator)
	testing.expect(t, error == nil)
	absolute, absolute_error := pathutil.absolute(root)
	testing.expect(t, absolute_error == nil)
	return absolute
}

content_test_cleanup :: proc(root: string) {
	build, _ := pathutil.absolute("build")
	assert(root != build && publisher_path_is_within(build, root))
	content_test_remove_tree(root)
}

// Use deterministic no-follow recursion instead of the Windows shell operation
// used by remove_all. lstat keeps cleanup from traversing link targets.
content_test_remove_tree :: proc(path: string) {
	info, error := os.lstat(path, context.allocator)
	assert(error == nil)
	if info.type == .Directory {
		entries, read_error := os.read_all_directory_by_path(path, context.allocator)
		assert(read_error == nil)
		for entry in entries {child, _ := filepath.join({path, entry.name}); content_test_remove_tree(child)}
	}
	assert(os.remove(path) == nil)
}

content_test_write :: proc(t: ^testing.T, root, relative, text: string) {
	path, _ := filepath.join({root, relative})
	parent, _ := filepath.split(path)
	testing.expect(t, os.make_directory_all(parent) == nil || os.is_directory(parent))
	testing.expect(t, os.write_entire_file(path, transmute([]u8)text) == nil, relative)
}

content_test_game :: proc(t: ^testing.T, root: string) {
	content_test_write(t, root, "project.json", `{"name":"Content test","window":{},"startup_scene":"scenes/main.scene.json"}`)
	content_test_write(t, root, "scenes/main.scene.json", `{"name":"Main","entities":[]}`)
}

@(test)
content_collects_copies_and_validates_package :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	root := content_test_root(t)
	defer content_test_cleanup(root)
	content_test_game(t, root)
	content_test_write(t, root, "assets/nested/custom data.json", `{"absolute_string":"C:/game data","path":"../custom"}`)
	content_test_write(t, root, "licenses/game.txt", "Game notice")
	testing.expect(t, os.make_directory(fmt.aprintf("%s/assets/empty", root)) == nil)
	collector := Content_Collector{files=make([dynamic]Publish_File), destinations=make(map[string]string), spellings=make(map[string]string), executable_name="game.exe"}
	for path in ([]string{"project.json", "scenes/", "assets/", "licenses/game.txt"}) {
		relative, source, error := content_resolve_source(root, path)
		if !testing.expect(t, error == "", error) {return}
		error = content_add_path(&collector, source, relative)
		if !testing.expect(t, error == "", error) {return}
	}
	_, error := content_include_file(&collector, root, "assets/nested/custom data.json")
	testing.expect(t, error == "", "repeated references should reuse a collected file")
	files := collector.files[:]
	testing.expect(t, len(files) == 5)
	stage, _ := filepath.join({root, "stage"})
	testing.expect(t, os.make_directory(stage) == nil)
	testing.expect(t, copy_publish_files(files, stage) == "")
	testing.expect(t, os.is_directory(fmt.aprintf("%s/assets/empty", stage)))
	testing.expect(t, validate_staged_project(stage) == "")
	testing.expect(t, copy_publish_files(files, stage) != "", "copy must not overwrite existing package files")
}

@(test)
content_rejects_escapes_missing_case_and_reserved_paths :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	root := content_test_root(t)
	defer content_test_cleanup(root)
	content_test_game(t, root)
	content_test_write(t, root, "assets/item.bin", "item")
	content_test_write(t, root, "manifest.json", "reserved")
	content_test_write(t, root, "licenses/rune/custom.txt", "reserved namespace")
	content_test_write(t, root, "game.exe", "reserved executable")
	collector := Content_Collector{files=make([dynamic]Publish_File), destinations=make(map[string]string), spellings=make(map[string]string), executable_name="game.exe"}
	for path in ([]string{"missing.bin", "../outside", "/absolute", `C:\absolute`, "ASSETS/item.bin", "assets/ITEM.bin", "assets/item.bin/child", "assets", "manifest.json", "licenses/rune/custom.txt", "game.exe"}) {
		_, error := content_include_file(&collector, root, path)
		testing.expect(t, error != "", fmt.aprintf("accepted invalid include: %s", path))
	}
	testing.expect(t, publisher_path_is_within(root, fmt.aprintf("%s/child", root)))
	testing.expect(t, !publisher_path_is_within(root, fmt.aprintf("%s-sibling/file", root)))
}

@(test)
content_validates_code_loaded_scenes_and_prefab_relative_assets :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	root := content_test_root(t)
	defer content_test_cleanup(root)
	content_test_game(t, root)
	content_test_write(t, root, "assets/image.png", "image")
	content_test_write(t, root, "prefabs/thing.prefab.json", `{"name":"Thing","components":{"SpriteRenderer":{"texture":"prefab://../assets/image.png"}}}`)
	content_test_write(t, root, "scenes/main.scene.json", `{"name":"Main","entities":[{"id":"thing","prefab":"../prefabs/thing.prefab.json"}]}`)
	testing.expect(t, validate_staged_project(root) == "", "contained prefab:// assets must resolve from the authoring file")
	content_test_write(t, root, "scenes/code-loaded.json", `{"name":"Other","entities":[{"id":"x","components":{"SpriteRenderer":{"texture":"assets/not-included.png"}}}]}`)
	error := validate_staged_project(root)
	testing.expect(t, strings.contains(error, "not-included.png"), error)
}

@(test)
content_rejects_authored_external_references_and_wrong_case :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	root := content_test_root(t)
	defer content_test_cleanup(root)
	content_test_game(t, root)
	content_test_write(t, root, "assets/image.png", "image")
	for reference in ([]string{"../outside.png", "/absolute.png", "C:/absolute.png", "assets/IMAGE.png", "prefab://../../outside.png"}) {
		text := config_test_replace(`{"name":"Main","entities":[{"components":{"SpriteRenderer":{"texture":"$path"}}}]}`, "$path", reference)
		content_test_write(t, root, "scenes/main.scene.json", text)
		error := validate_staged_project(root)
		testing.expect(t, error != "", reference)
	}
	// Absolute references to a real source file must not pass through validation.
	path := content_slashes(fmt.aprintf("%s/assets/image.png", root))
	content_test_write(t, root, "scenes/main.scene.json", config_test_replace(`{"name":"Main","entities":[{"components":{"SpriteRenderer":{"texture":"$path"}}}]}`, "$path", path))
	testing.expect(t, validate_staged_project(root) != "")
}

@(test)
content_checks_material_animation_terrain_and_model_sidecars :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	root := content_test_root(t)
	defer content_test_cleanup(root)
	content_test_game(t, root)
	content_test_write(t, root, "assets/model.gltf", `{"asset":{"version":"2.0"},"buffers":[{"uri":"model.bin"}],"images":[{"uri":"tex%20one.png"}]}`)
	content_test_write(t, root, "assets/model.bin", "buffer")
	content_test_write(t, root, "assets/tex one.png", "texture")
	testing.expect(t, validate_staged_project(root) == "")
	content_test_write(t, root, "assets/model.gltf.materials.json", `{"materials":{"0":"assets/default.material.json"}}`)
	planned := []Publish_File{
		{destination="project.json"}, {destination="scenes/main.scene.json"},
		{destination="assets/model.gltf"}, {destination="assets/model.bin"}, {destination="assets/tex one.png"},
	}
	testing.expect(t, validate_content_inventory(root, planned) == "", "an optional sidecar outside the inventory must not affect validation")
	testing.expect(t, strings.contains(validate_staged_project(root), "default.material.json"))
	content_test_write(t, root, "assets/default.material.json", `{}`)
	testing.expect(t, validate_staged_project(root) == "")
	content_test_write(t, root, "assets/model.gltf.materials.json", `{"meshes":{"1":"assets/mesh.material.json"}}`)
	testing.expect(t, strings.contains(validate_staged_project(root), "meshes.1"))
	content_test_write(t, root, "assets/mesh.material.json", `{}`)
	testing.expect(t, validate_staged_project(root) == "", "a meshes-only sidecar is valid")
	content_test_write(t, root, "assets/model.gltf.materials.json", `{"materials":{},"meshes":{"1":"assets/mesh.material.json","01":"assets/default.material.json"}}`)
	testing.expect(t, strings.contains(validate_staged_project(root), "invalid model material binding"))
	content_test_write(t, root, "assets/model.gltf.materials.json", `{"materials":{},"meshes":[]}`)
	testing.expect(t, strings.contains(validate_staged_project(root), "meshes: expected an object"))
	content_test_write(t, root, "assets/model.gltf.materials.json", `{"materials":{"0":"assets/default.material.json"}}`)
	content_test_write(t, root, "assets/model.obj", "mtllib model.mtl\nv 0 0 0\n")
	testing.expect(t, strings.contains(validate_staged_project(root), "model.mtl"))
	content_test_write(t, root, "assets/model.mtl", "newmtl test\nmap_Kd tex one.png\n")
	testing.expect(t, validate_staged_project(root) == "")
	content_test_write(t, root, "assets/test.material.json", `{"normal":"../external.png"}`)
	testing.expect(t, strings.contains(validate_staged_project(root), "external.png"))
	testing.expect(t, os.remove(fmt.aprintf("%s/assets/test.material.json", root)) == nil)
	content_test_write(t, root, "assets/test.animation.json", `{"texture":"missing-animation.png"}`)
	testing.expect(t, strings.contains(validate_staged_project(root), "missing-animation.png"))
	testing.expect(t, os.remove(fmt.aprintf("%s/assets/test.animation.json", root)) == nil)
	content_test_write(t, root, "assets/test.terrain.json", `{"heightmap":"missing-heightmap.r16"}`)
	testing.expect(t, strings.contains(validate_staged_project(root), "missing-heightmap.r16"))
}

@(test)
content_rejects_symlink_files_directories_and_ancestors :: proc(t: ^testing.T) {
	when ODIN_OS == .Linux {
		arena: mem.Dynamic_Arena
		mem.dynamic_arena_init(&arena)
		defer mem.dynamic_arena_destroy(&arena)
		context.allocator = mem.dynamic_arena_allocator(&arena)
		root := content_test_root(t)
		defer content_test_cleanup(root)
		content_test_game(t, root)
		content_test_write(t, root, "assets/real/file.bin", "real")
		link := fmt.aprintf("%s/linked", root)
		testing.expect(t, os.symlink(fmt.aprintf("%s/assets/real", root), link) == nil)
		_, _, error := content_resolve_source(root, "linked/file.bin")
		testing.expect(t, error != "", "linked ancestors must be rejected")
		_, _, error = content_resolve_source(root, "linked/")
		testing.expect(t, error != "", "linked directories must be rejected")
		testing.expect(t, os.remove(link) == nil)
		testing.expect(t, os.symlink(fmt.aprintf("%s/assets/real/file.bin", root), link) == nil)
		_, _, error = content_resolve_source(root, "linked")
		testing.expect(t, error != "", "linked files must be rejected")
	}
}
