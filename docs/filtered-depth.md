# Filtered scene depth

`rune:r3d_bridge` can render an auxiliary depth buffer while omitting selected
entity subtrees. Selection belongs to the calling game and does not alter
material files, renderer components, entity activation, or the normal scene
depth buffer. Objects behind excluded geometry still contribute their own
depth.

## Use with scene effects

```odin
ignored := [1]ecs.Entity{decorative_effect_root}
filter := r3d_bridge.Depth_Pass_Filter{ignored_subtrees=ignored[:]}
ok := r3d_bridge.draw_scene_with_filtered_depth(
    &bridge, world, asset_manager, scene_settings, filter,
)
```

`ignored_subtrees` is borrowed through the call. Each live root excludes itself
and its descendants, including descendants reached through grouping entities
without transforms. Empty lists, zero/stale handles, disabled subtrees, and
subtrees without supported rendered geometry do not request an auxiliary pass.
Collision-only static meshes contribute no depth. A separate renderer on the
same entity or a child still participates in filtering.
Games must reacquire entity handles after scene replacement or restoration.

Pass the same settings as `draw_scene_ex`, with the filter as a separate
final argument. Active screen-space light shafts use auxiliary depth
when the filter excludes enabled geometry that may touch the sampling frustum.
With matching main and auxiliary projections, Rune can skip the pass when
each excluded draw is outside the frustum or is a static mesh that draws only
in the ordinary alpha pass. This check uses the current cached material and
runtime mesh opacity. An alpha prepass can still write depth. Unknown geometry,
custom surface shaders, billboards, and projection differences keep the
auxiliary pass eligible. Other native effects sample the main scene depth.

The normal color and depth draws still contain the excluded objects. A filtered
pass omits their geometry from the auxiliary draw; it does not erase their
pixels from an already rendered depth image. This retains rear-wall depth and
prevents light leaking through architecture hidden behind an excluded object.

## Use the depth texture directly

```odin
depth_pass: r3d_bridge.Depth_Pass3D
// Keep depth_pass alive across frames; destroy it before graphics shutdown.
// Call after preparing scene geometry and animation caches for this draw.
valid := r3d_bridge.render_scene_depth(
    &depth_pass, &bridge, world, asset_manager, camera, filter, material_time,
)
if valid {
    depth_texture := depth_pass.target.texture
    // Bind this borrowed texture to the consuming effect.
}
```

The texture's red channel contains positive linear view-space Z in world units,
not normalized hardware depth or Euclidean camera distance. It uses the native
internal render resolution, with bottom-left texture coordinates and the
far-plane distance in clear pixels. The camera and sampling projection must
match the consuming draw; `draw_scene_with_filtered_depth` handles that match for its
built-in consumer. Its main and auxiliary draws use the same resolved
[`Camera3D`](components.md#camera3d) clip planes, including depth conversion
and the check for exclusions outside the frustum.

For a standalone draw, the `rl.Camera3D` argument cannot carry clip distances.
Pass `near=component.near, far=component.far` after `material_time` to match
an ECS camera. Each argument defaults to zero and inherits the current rlgl
distance for that plane. An invalid resolved range returns false and clears
`depth_pass.valid`.

The pass shares cached transforms and static frustum clusters with the main
draw. A dedicated native depth-only capture retains opaque and alpha-cutout
depth, vertex shader deformation, animated model poses, terrain and alpha
prepass coverage. It skips G-buffer color, lighting, probes, composition and
post processing. Hardware depth is converted to positive view-space Z for both
perspective and orthographic cameras before the main view overwrites it.
Material participation still matches `FetchDepth`: unlit forward draws and
ordinary alpha surfaces do not become occluders. Normal CPU occlusion is
bypassed because removing an occluder can reveal geometry hidden in the main
scene. Exclusions are indexed once per pass rather than walking each excluded
root's ancestry for every draw.

Before submitting ordinary stock cubes, planes, and quads, Rune tests their
prepared bounds against the auxiliary view's own frustum. It reuses oriented
bounds while the composed pose and local bounds match, and reuses the test
result while the native clipping planes also match. Live renderer and material
checks still run on each geometric rejection. Bounds touching the frustum,
compound renderers, custom surface shaders, billboards, and unavailable
material or geometry information retain their submissions. The main renderer
continues to submit geometry for the scene and shadow passes independently.

Cloud volumes and code-owned particle batches are not part of this opaque depth
pass; they do not write the normal opaque scene depth either. Standalone calls
require prepared terrain, static-mesh, and animation caches for the intended
draw. The integrated scene entry point prepares those caches automatically.

`render_scene_depth` returns false and clears `valid` for an ineffective filter,
uninitialized renderer, unavailable native hooks, or a failed pass. Check its
return value every draw rather than reusing a previous frame's pixels.
An earlier target may remain allocated for reuse after failure, but its contents
are invalid whenever `valid` is false.
`pass_count` counts successful auxiliary renders. The helper uses the same
native-hook target support as `render_view_3d`: Windows and Linux amd64;
unsupported targets return false.

`Context.filtered_depth` is renderer-owned and released by bridge shutdown.
`frame_stats.filtered_depth_passes` and `filtered_depth_cpu_ms` report the
auxiliary work; ordinary scene draw counts remain separate. Both are zero
when the integrated effect does not need a filtered pass.
`filtered_depth_frustum_skipped` identifies integrated views that used main
depth because no excluded draw could contribute opaque depth in the frustum.
Standalone `render_scene_depth`
still produces the requested auxiliary texture for effective filters.
`filtered_depth_props_submitted` and `filtered_depth_props_rejected` count
ordinary render-list entries sent to the auxiliary draw path and skipped by its
frustum test. The counters exclude static clusters, terrain, and subtrees
selected by the filter.
`filtered_depth_prop_bounds_built` and `filtered_depth_prop_bounds_reused`
count oriented bounds preparation and reuse. `filtered_depth_prop_frustum_tests`
and `filtered_depth_prop_frustum_reused` count tests and reused results.
`filtered_depth_prop_cpu_ms` includes culling and submission in the prop loop.
`gpu_backend_ms` measures the scene GPU timestamp interval including auxiliary
depth, its copy and the main view through the final scene draw or blit.
It excludes earlier overlay views, game UI and the window buffer swap,
and can include GPU idle time during CPU submission. It is
not a sum of GPU shader execution times.
Separately created `Depth_Pass3D` values belong to the caller: reuse them across
frames and call `destroy_depth_pass_3d` before closing the graphics context.
Resizing or destroying a pass invalidates borrowed textures. Rendering and
cleanup run on the graphics/World owner thread, outside an active R3D session.

See `rune/r3d_bridge/filtered_depth_test.odin` for CPU filtering/default-path
checks. Runtime verification should include an excluded foreground object over
an included wall, an excluded object over empty sky, matching camera sampling,
an offscreen exclusion that reenters the frustum, and resource resize/cleanup.

The Windows amd64 GPU fixture is `tools/filtered_depth_validation`. Build it
with Rune's compiler guard, then run its executable separately as described in
[the tool's README](../tools/filtered_depth_validation/README.md).
It changes the camera range between draws, checks the pre-draw frustum
and confirms that the global rlgl planes stay unchanged. It also checks
rear-wall visibility behind an excluded mesh, shaft-sampler selection and
restoration, normal scene color and depth, unlit materials, cutouts, vertex
animation, target resizing, orthographic linearization and cleanup.
The per-camera, geometry and depth checks passed on Windows AMD64 with
Intel Arc Graphics and OpenGL 3.3. Linux runtime coverage remains separate.
