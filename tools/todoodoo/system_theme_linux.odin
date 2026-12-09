package main

import "core:dynlib"
import "core:os"
import "core:reflect"
import "core:sync"
import "core:thread"
import "core:time"

// Resolve the optional host library at runtime to keep the executable usable
// on systems without GIO or a desktop portal.
Portal_Theme_API :: struct {
	__handle: dynlib.Library,
	bus_get_sync: proc "c" (bus_type: i32, cancellable: rawptr, error: ^rawptr) -> rawptr,
	dbus_connection_set_exit_on_close: proc "c" (connection: rawptr, exit_on_close: i32),
	dbus_connection_call_sync: proc "c" (connection: rawptr, bus_name, path, interface, method: cstring,
		params: rawptr, reply_type: cstring, flags: u32, timeout_ms: i32, cancellable: rawptr, error: ^rawptr) -> rawptr,
	object_unref: proc "c" (object: rawptr),
	variant_new: proc "c" (format: cstring, #c_vararg args: ..any) -> rawptr,
	variant_get_child_value: proc "c" (variant: rawptr, child: uint) -> rawptr,
	variant_get_variant: proc "c" (variant: rawptr) -> rawptr,
	variant_get_type_string: proc "c" (variant: rawptr) -> cstring,
	variant_get_uint32: proc "c" (variant: rawptr) -> u32,
	variant_unref: proc "c" (variant: rawptr),
}

portal_theme: Portal_Theme_API
portal_theme_unavailable, portal_theme_busy, portal_theme_dark: u32
last_portal_theme_read: time.Tick

system_prefers_dark :: proc() -> bool {
	if sync.atomic_load(&portal_theme_unavailable) == 0 && sync.atomic_load(&portal_theme_busy) == 0 &&
		(last_portal_theme_read == {} || time.tick_since(last_portal_theme_read) >= 2 * time.Second) {
		last_portal_theme_read = time.tick_now()
		sync.atomic_store(&portal_theme_busy, 1)
		if thread.create_and_start(read_portal_theme, self_cleanup = true) == nil {
			sync.atomic_store(&portal_theme_busy, 0)
		}
	}
	return sync.atomic_load(&portal_theme_dark) != 0
}

read_portal_theme :: proc() {
	defer sync.atomic_store(&portal_theme_busy, 0)
	if portal_theme.__handle == nil {
		// Without a session bus address, GIO can try to start a new bus just to
		// read appearance. Headless and minimal environments use light instead.
		if os.get_env("DBUS_SESSION_BUS_ADDRESS", context.temp_allocator) == "" {
			sync.atomic_store(&portal_theme_unavailable, 1)
			return
		}
		count, _ := dynlib.initialize_symbols(&portal_theme, "libgio-2.0.so.0", "g_")
		if count != reflect.struct_field_count(Portal_Theme_API) - 1 {
			if portal_theme.__handle != nil {dynlib.unload_library(portal_theme.__handle)}
			sync.atomic_store(&portal_theme_unavailable, 1)
			return
		}
		// GIO may retain internal D-Bus workers, so keep the library loaded for
		// the process lifetime. Our worker owns no window or application state.
	}

	connection := portal_theme.bus_get_sync(2, nil, nil) // G_BUS_TYPE_SESSION
	if connection == nil {return}
	defer portal_theme.object_unref(connection)
	portal_theme.dbus_connection_set_exit_on_close(connection, 0)
	// Read is available on version 1 and 2 portals. Its value can have two
	// levels of variant boxing.
	params := portal_theme.variant_new("(ss)", cstring("org.freedesktop.appearance"), cstring("color-scheme"))
	response := portal_theme.dbus_connection_call_sync(connection, "org.freedesktop.portal.Desktop",
		"/org/freedesktop/portal/desktop", "org.freedesktop.portal.Settings", "Read", params,
		"(v)", 0, 300, nil, nil)
	if response == nil {return}
	defer portal_theme.variant_unref(response)

	value := portal_theme.variant_get_child_value(response, 0)
	for string(portal_theme.variant_get_type_string(value)) == "v" {
		inner := portal_theme.variant_get_variant(value)
		portal_theme.variant_unref(value)
		value = inner
	}
	defer portal_theme.variant_unref(value)
	if string(portal_theme.variant_get_type_string(value)) == "u" {
		// 1 prefers dark, 2 prefers light, 0 has no preference.
		sync.atomic_store(&portal_theme_dark, u32(portal_theme.variant_get_uint32(value) == 1))
	}
}

// The Linux window manager owns the frame colors.
apply_native_window_theme :: proc(dark: bool, palette: ^Theme_Palette) {}
