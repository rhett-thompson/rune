package steamworks

import "core:dynlib"
import "core:os"
import "core:path/filepath"

Init_Result :: enum {
	OK,
	Already_Active,
	Unsupported_Platform,
	Library_Unavailable,
	Incompatible_Library,
	Steam_Unavailable,
	Wrong_App,
}

Store_Result :: enum {
	None,
	Stored,
	Retry,
	Rejected,
}

// A process may own one client. Keep its address stable after init and call
// this package from the main thread. A zero-value Client can be initialized.
Client :: struct {
	library:       dynlib.Library,
	api:           API,
	stats:         rawptr,
	pipe, user:    i32,
	app_id:        u32,
	store_pending: bool,
}

@(private)
active_client: ^Client

// Load the executable-adjacent x64 Steamworks redistributable. An expected
// App ID of zero accepts the valid App ID selected by the Steam client.
init :: proc(client: ^Client, expected_app_id: u32 = 0) -> Init_Result {
	when ODIN_ARCH != .amd64 || (ODIN_OS != .Windows && ODIN_OS != .Linux) {
		return .Unsupported_Platform
	} else {
		if client == nil {return .Steam_Unavailable}
		if active_client != nil {return .Already_Active}
		library_name :: "steam_api64.dll" when ODIN_OS == .Windows else "libsteam_api.so"
		executable, executable_error := os.get_executable_path(context.temp_allocator)
		if executable_error != nil {return .Library_Unavailable}
		defer delete(executable, context.temp_allocator)
		path, path_error := filepath.join({filepath.dir(executable), library_name}, context.temp_allocator)
		if path_error != nil {return .Library_Unavailable}
		defer delete(path, context.temp_allocator)
		library, loaded := dynlib.load_library(path)
		if !loaded {return .Library_Unavailable}
		defer if active_client != client {dynlib.unload_library(library)}

		api: API
		if !load_api(&api, library) {return .Incompatible_Library}
		if api.init_flat(nil) != 0 {return .Steam_Unavailable}
		defer if active_client != client {api.shutdown()}

		utils, stats := api.utils(), api.user_stats()
		if utils == nil || stats == nil {return .Incompatible_Library}
		app_id, pipe, user := api.get_app_id(utils), api.get_pipe(), api.get_user()
		if app_id == 0 || pipe == 0 || user == 0 {return .Steam_Unavailable}
		if expected_app_id != 0 && app_id != expected_app_id {return .Wrong_App}

		api.manual_init()
		client^ = {library=library, api=api, stats=stats, pipe=pipe, user=user, app_id=app_id}
		active_client = client
		return .OK
	}
}

shutdown :: proc(client: ^Client) {
	if client == nil || active_client != client {return}
	client.api.shutdown()
	dynlib.unload_library(client.library)
	client^ = {}
	active_client = nil
}

get_achievement :: proc(client: ^Client, api_name: cstring) -> (unlocked, ok: bool) {
	if client == nil || active_client != client || api_name == nil || (cast(^u8)api_name)^ == 0 {return}
	ok = client.api.get_achievement(client.stats, api_name, &unlocked)
	return
}

// Mark an achievement in Steam's local cache. Follow with store_stats.
set_achievement :: proc(client: ^Client, api_name: cstring) -> bool {
	if client == nil || active_client != client || api_name == nil || (cast(^u8)api_name)^ == 0 {return false}
	return client.api.set_achievement(client.stats, api_name)
}

// A successful request is in flight until pump returns a result. Callers can
// batch changes before storing and choose when to retry a failed submission.
store_stats :: proc(client: ^Client) -> bool {
	if client == nil || active_client != client || client.store_pending {return false}
	client.store_pending = client.api.store_stats(client.stats)
	return client.store_pending
}

// Dispatch once per frame. The result reports the outstanding store, if any.
pump :: proc(client: ^Client) -> (result: Store_Result) {
	if client == nil || active_client != client {return}
	client.api.run_frame(client.pipe)
	message: Callback_Message
	for client.api.next_callback(client.pipe, &message) {
		if client.store_pending {
			result = store_result(message, client.app_id, client.user)
			if result != .None {client.store_pending = false}
		}
		client.api.free_callback(client.pipe)
	}
	return
}

// Flat API declarations match Steamworks SDK 1.64. SteamUserStats013 is the
// interface with client stats preloaded and no RequestCurrentStats method.
@(private)
API :: struct {
	init_flat:       proc "c" (error: ^[1024]u8) -> i32,
	shutdown:        proc "c" (),
	get_pipe:        proc "c" () -> i32,
	get_user:        proc "c" () -> i32,
	utils:           proc "c" () -> rawptr,
	get_app_id:      proc "c" (utils: rawptr) -> u32,
	user_stats:      proc "c" () -> rawptr,
	get_achievement: proc "c" (stats: rawptr, name: cstring, unlocked: ^bool) -> bool,
	set_achievement: proc "c" (stats: rawptr, name: cstring) -> bool,
	store_stats:     proc "c" (stats: rawptr) -> bool,
	manual_init:     proc "c" (),
	run_frame:       proc "c" (pipe: i32),
	next_callback:   proc "c" (pipe: i32, data: ^Callback_Message) -> bool,
	free_callback:   proc "c" (pipe: i32),
}

// On x64 the field offsets match with either Valve callback packing. Linux
// differs in tail padding, so only the fields in the payload are declared.
@(private)
Callback_Message :: struct {
	user, id: i32,
	data:     rawptr,
	size:     i32,
}

@(private)
User_Stats_Stored :: struct #packed {
	game_id: u64,
	result:  i32,
}

@(private)
store_result :: proc(message: Callback_Message, app_id: u32, user: i32) -> Store_Result {
	USER_STATS_STORED_CALLBACK :: 1102
	GAME_ID_APP_MASK :: 0x00ff_ffff
	RESULT_OK :: 1
	RESULT_INVALID_PARAM :: 8
	if message.id != USER_STATS_STORED_CALLBACK || message.data == nil || message.size < size_of(User_Stats_Stored) {return .None}
	if message.user != 0 && message.user != user {return .None}
	stored := cast(^User_Stats_Stored)message.data
	if stored.game_id & GAME_ID_APP_MASK != u64(app_id) {return .None}
	switch stored.result {
	case RESULT_OK: return .Stored
	case RESULT_INVALID_PARAM: return .Rejected
	}
	return .Retry
}

@(private)
load_api :: proc(api: ^API, library: dynlib.Library) -> bool {
	return bind(library, "SteamAPI_InitFlat", &api.init_flat) &&
	       bind(library, "SteamAPI_Shutdown", &api.shutdown) &&
	       bind(library, "SteamAPI_GetHSteamPipe", &api.get_pipe) &&
	       bind(library, "SteamAPI_GetHSteamUser", &api.get_user) &&
	       bind(library, "SteamAPI_SteamUtils_v010", &api.utils) &&
	       bind(library, "SteamAPI_ISteamUtils_GetAppID", &api.get_app_id) &&
	       bind(library, "SteamAPI_SteamUserStats_v013", &api.user_stats) &&
	       bind(library, "SteamAPI_ISteamUserStats_GetAchievement", &api.get_achievement) &&
	       bind(library, "SteamAPI_ISteamUserStats_SetAchievement", &api.set_achievement) &&
	       bind(library, "SteamAPI_ISteamUserStats_StoreStats", &api.store_stats) &&
	       bind(library, "SteamAPI_ManualDispatch_Init", &api.manual_init) &&
	       bind(library, "SteamAPI_ManualDispatch_RunFrame", &api.run_frame) &&
	       bind(library, "SteamAPI_ManualDispatch_GetNextCallback", &api.next_callback) &&
	       bind(library, "SteamAPI_ManualDispatch_FreeLastCallback", &api.free_callback)
}

@(private)
bind :: proc(library: dynlib.Library, name: string, out: ^$T) -> bool {
	symbol, found := dynlib.symbol_address(library, name)
	if found {out^ = transmute(T)symbol}
	return found
}
