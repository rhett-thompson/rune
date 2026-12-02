package r3d_bridge

import "core:fmt"
import "core:strings"
import r3d "r3d:r3d"

CMAA2_SUPPORTED :: PRE_TRANSPARENCY_SHADERS_SUPPORTED

@(private)
prepare_cmaa2 :: proc(ctx: ^Context) -> bool {
	when CMAA2_SUPPORTED {
		if !ctx.cmaa2_attempted {
			ctx.cmaa2_attempted = true
			source :: #load("cmaa2.glsl", string)
			ctx.cmaa2_shader = r3d.LoadScreenShaderFromMemory(strings.clone_to_cstring(source, context.temp_allocator))
			if ctx.cmaa2_shader == nil {fmt.eprintln("Could not load the CMAA2 shader. Falling back to SMAA Ultra.")}
		}
		return ctx.cmaa2_shader != nil
	} else {
		return false
	}
}
