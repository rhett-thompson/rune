package assets

import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"
import "rune:terrain"
import rl "vendor:raylib"

@(test)
terrain_tint_watch_recovers_and_keeps_manager_owned_data :: proc(t: ^testing.T) {
	root, err := os.make_directory_temp("", "rune-terrain-tint-*", context.allocator)
	if !testing.expect(t, err==nil) {return}
	defer delete(root)
	defer os.remove(root)
	descriptor := fmt.tprintf("%s/ground.json",root)
	heightmap := fmt.tprintf("%s/h.r16",root)
	tint := fmt.tprintf("%s/color.png",root)
	defer os.remove(descriptor)
	defer os.remove(heightmap)
	defer os.remove(tint)
	assert(os.write_entire_file(descriptor,`{"heightmap":"h.r16","resolution":[2,2],"layers":[{"material":"grass.png"}],"tint":"color.png"}`)==nil)
	assert(os.write_entire_file(heightmap,"00000000")==nil)
	texels := [4]rl.Color{{128,0,255,0},rl.RED,rl.GREEN,rl.BLUE}
	size: i32
	png := rl.ExportImageToMemory({data=&texels,width=2,height=2,format=.UNCOMPRESSED_R8G8B8A8,mipmaps=1},".png",&size)
	assert(png!=nil && size>0)
	defer rl.MemFree(png)

	tracker: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker,context.allocator)
	tracker.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	defer mem.tracking_allocator_destroy(&tracker)
	frame: mem.Dynamic_Arena
	mem.dynamic_arena_init(&frame)
	defer mem.dynamic_arena_destroy(&frame)
	context.allocator = mem.tracking_allocator(&tracker)
	manager := init_manager(root)
	context.temp_allocator = mem.dynamic_arena_allocator(&frame)
	context.allocator = context.temp_allocator
	defer {
		shutdown(&manager)
		testing.expect(t,len(tracker.bad_free_array)==0 && len(tracker.allocation_map)==0)
	}
	_,_,ready := terrain_data(&manager,"ground.json")
	testing.expect(t,!ready)
	pending := pending_diagnostics(&manager)
	if !testing.expect(t,len(pending)==1 && pending[0].field=="tint" && pending[0].asset_path=="color.png") {return}
	clear_pending_diagnostics(&manager)
	for i in 0..<2 {
		assert(os.write_entire_file(tint,([^]u8)(png)[:size])==nil)
		begin_reload_poll(&manager,{.Terrains})
		testing.expect(t,len(manager.reload_poll.paths)==3)
		for manager.reload_poll.kinds!={} {advance_reload_poll(&manager,{.Terrains},false)}
		data,revision,ok := terrain_data(&manager,"ground.json")
		if !testing.expect(t,ok && revision==u64(i+1) && len(manager.diagnostics.reported)==0) {return}
		if !testing.expect(t,rawptr(raw_data(data.tint)) in tracker.allocation_map &&
			rawptr(raw_data(data.description.tint)) in tracker.allocation_map) {return}
		mem.dynamic_arena_reset(&frame)
		_ = make([]byte,4096,context.temp_allocator)
		testing.expect(t,data.description.tint=="color.png" && terrain.tint_at(data,0,0)==[3]u8{56,0,255})
		if i==0 {
			assert(os.remove(tint)==nil)
			refresh_terrains(&manager)
			held,rev,loaded := terrain_data(&manager,"ground.json")
			testing.expect(t,loaded && rev==revision && raw_data(held.tint)==raw_data(data.tint))
			testing.expect(t,len(manager.diagnostics.reported)==1)
		}
	}
}
