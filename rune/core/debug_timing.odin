package core

import "core:fmt"
import "core:time"
import "rune:console"

// Draw in native screen space after game UI, so captures include these readouts.
draw_debug_timing :: proc(engine: ^Engine) {
	when Player_Build {return}
	state := &engine.debug
	if !state.stopwatch_visible && !state.fps_visible && !state.frametime_visible {return}

	values: [3]cstring
	count := 0
	if state.stopwatch_visible {
		elapsed := debug_stopwatch_elapsed(state, time.tick_now())
		milliseconds := i64(elapsed / time.Millisecond)
		seconds := milliseconds / 1000
		values[count] = fmt.ctprintf("%02d:%02d:%02d.%03d",
			seconds / 3600, seconds / 60 % 60, seconds % 60, milliseconds % 1000)
		count += 1
	}
	if state.fps_visible && state.fps > 0 {
		values[count] = fmt.ctprintf("%.1f", state.fps)
		count += 1
	}
	if state.frametime_visible && state.frame_ms > 0 {
		values[count] = fmt.ctprintf("%.2f", state.frame_ms)
		count += 1
	}
	console.draw_timing_overlay(&engine.console, values[:count])
}
