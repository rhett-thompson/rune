package assets

import "core:fmt"
import "rune:terrain"

Terrain_Asset :: struct {
	data: terrain.Data,
	revision: u64,
	descriptor_stamp, heightmap_stamp, tint_stamp: i64,
	watched_heightmap, watched_tint: string, // retained by manager
}

terrain_data :: proc(manager: ^Asset_Manager, path: string) -> (terrain.Data,u64,bool) {
	if manager == nil || path == "" {return {},0,false}
	context.allocator = manager_allocator(manager)
	if _,found := manager.terrains[path]; !found {
		manager.terrains[retain_path(manager,path)] = {}
		load_terrain(manager,path,.Load)
	}
	asset := manager.terrains[path]
	return asset.data,asset.revision,asset.revision != 0
}

load_terrain :: proc(manager: ^Asset_Manager, path: string, operation: Asset_Operation) {
	context.allocator = manager_allocator(manager)
	old := manager.terrains[path]
	tint: string
	data,watch,error := terrain.load(manager.root,path,&tint)
	// Track the attempted descriptor's references even when keeping the old
	// surface. Replacing or repairing a broken tint must trigger a new load.
	if error == "" || tint != "" || old.watched_heightmap != watch {
		resolve_failure(&manager.diagnostics,path,"heightmap",old.watched_heightmap)
	}
	if error == "" || old.watched_tint != tint {
		resolve_failure(&manager.diagnostics,path,"tint",old.watched_tint)
	}
	old.descriptor_stamp = modified_time(resolve_path(manager,path))
	old.watched_heightmap = retain_path(manager,watch)
	old.heightmap_stamp = modified_time(resolve_path(manager,watch))
	old.watched_tint = retain_path(manager,tint)
	old.tint_stamp = modified_time(resolve_path(manager,tint)) if tint!="" else 0
	if error != "" {
		field := "heightmap"
		if tint!="" {field,watch = "tint",tint}
		report_failure(manager,{kind=.Terrain,operation=operation,source_path=path,field=field,asset_path=watch,
			detail=fmt.tprint(error,"; keeping the last working terrain, or omitting terrain if none loaded")})
	} else {
		terrain.destroy(&old.data)
		old.data = data
		old.revision += 1
	}
	manager.terrains[path] = old
}

refresh_terrains :: proc(manager: ^Asset_Manager) {
	for path,asset in manager.terrains {
		if reload_stamp(manager, path, asset.descriptor_stamp) != asset.descriptor_stamp ||
		   (asset.watched_heightmap != "" && reload_stamp(manager, asset.watched_heightmap, asset.heightmap_stamp) != asset.heightmap_stamp) ||
		   (asset.watched_tint != "" && reload_stamp(manager, asset.watched_tint, asset.tint_stamp) != asset.tint_stamp) {
			load_terrain(manager,path,.Reload)
		}
	}
}

shutdown_terrains :: proc(manager: ^Asset_Manager) {
	context.allocator = manager_allocator(manager)
	for _, &asset in manager.terrains {terrain.destroy(&asset.data)}
	delete(manager.terrains)
	manager.terrains = nil
}
