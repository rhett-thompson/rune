# Rendering, UI, and audio

Resolve every repository path below relative to `RUNE_ROOT`. Ordinary component
asset paths default to `GAME_ROOT`; see [gameplay-and-scenes.md](gameplay-and-scenes.md)
for the explicit `prefab://` path prefix.

## Rendering ownership

For film grain on raylib 2D logos or overlays drawn after scene presentation,
use `render.Film_Grain_Effect` and `begin_film_grain` / `end_film_grain` with
`ecs.Post_Film_Grain` settings and the render clock. It shares the R3D grain GLSL
kernel and preserves coverage alpha. Draw normally when begin returns false;
avoid nested shader modes and destroy the effect before graphics shutdown.
See `docs/post-processing.md` for whole-composition and pixel-scale behavior.

The scene-owning `rune.run(&game)` loop calls `render.draw_scene_2d` automatically.
Provide an active `Camera2D` entity with its own `Transform`; the renderer derives
the target from that transform and draws configured sprites, tilemaps, text,
particles, and shapes. Do not draw the same scene again in a registered `draw`
callback. Inspect `rune/core/core.odin` and `rune/render/render.odin`; start with
the sprite scene example (`examples/sprite_scene_2d/README.md`).

3D rendering requires an explicitly owned `r3d_bridge.Context`. Initialize it
after `rune.init` creates the window, check success, call
`r3d_bridge.draw_scene` or `draw_scene_ex` from the owning system's `draw`, and
call `r3d_bridge.shutdown` from its shutdown callback before the engine closes
the window. The bridge owns its native renderer and caches; `Engine` does not
destroy a separately created bridge. Follow
Hello 3D (`examples/hello_3d/main.odin`) and
`rune/r3d_bridge/r3d_bridge.odin`, including guarded initialization when handling
scene reloads. If a system releases resources in `shutdown`, initialize them in
both `start` and `on_save_restored` when saves are enabled: restoration does not
call `start`. Structural hot reload uses `on_scene_reloaded` without shutdown;
retain valid resources and refresh their World-dependent references there.
Builds importing the bridge also need
`-collection:r3d=<RUNE_ROOT>/third_party/r3d-odin`; JSON components alone do not
initialize or draw R3D. For animated models, explicitly advance
`r3d_bridge.update_animations` during update; drawing alone does not advance time.
For relocatable games, pass `game.project_directory` as the bridge's root after
`rune.init_project()` (or explicit `rune.init`). The bridge has its own root;
hard-coded example paths do not become portable just because core startup is.

Use `r3d_bridge.set_render_scale(&bridge, scale)` with framebuffer matching
to set 3D resolution from 0.5 to 2 times the physical framebuffer dimensions.
Values above 1 supersample 3D. A full-frame draw at 2 averages four rendered
samples per output pixel while the window and UI keep their native resolution.
See `docs/display.md` for sizing and fixed-resolution views.

Set `MeshRenderer.override_material_color` to apply the component's `color`
to the albedo and emission of one cube, plane, quad, or installed static mesh.
The bridge retains the source material's maps and emission energy. Alpha below
255 selects alpha blending when the source material has transparency disabled.
See `docs/components.md#meshrenderer`.

For shader wireframes on imported models, call
`r3d_bridge.enable_model_barycentric_colors(&bridge, model_path)` before the
first model load. This reserves RGB vertex colors for triangle coordinates,
expands indexed corners while preserving skinning, and applies on reloads.
Opted-in shaders must restore material tint after reading the raw `aColor`
attribute; see `docs/surface-shaders.md`. This avoids requiring a UV atlas.

`Project.render_3d.shadows` supplies startup map resolutions shared by each
light type: `directional_resolution` defaults to 4096, while `spot_resolution`
and `omni_resolution` default to 2048. Forward `game.project.render_3d` as the
fourth argument to `r3d_bridge.init`; the separately owned bridge cannot read
core project settings automatically. Dimensions must be integers from 2 through
8192, with native clamping to the GPU texture-size limit. A three-argument init
uses the defaults. For typed overrides without a project, begin with
`render.default_settings_3d()` from `rune:render`. The settings apply before native
renderer initialization and require shutdown/reinitialization to change; light
shadow profiles retain per-light filtering, bias, and update settings. See
`docs/shadows.md` and `rune/render/settings_3d.odin`.

Forward `worker_pool = game.worker_pool` to `r3d_bridge.init` when the project
enables `jobs.worker_count`. The bridge borrows the engine-owned pool and joins
each CPU batch before uploading or replacing terrain caches. Shutdown the
bridge before the engine as usual. Terrain construction builds at most eight
CPU chunks per wave, gathers in the original Z/X order, and retains the previous
working cache if GPU installation fails. Detail types scatter independently and
keep their candidate order. No World mutation or graphics calls run in jobs.
See `docs/jobs.md`, `docs/terrain.md`, and `rune/r3d_bridge/terrain_jobs.odin`.

The same borrowed pool enables skeletal pose batches across independent
characters. The bridge first finishes owner-thread model/library reloads, then
gathers players and timeline/event changes. Jobs run only local pose, Rune's
pose blend, and model-space accumulation; each player owns its output buffers
and a validated parent-first bone order. Frozen and first-frame poses also work
when imported child indices precede their parents. Skeletons and clip tracks
remain read-only. The owner waits before skin
texture upload, blend-storage release, and player-cache publication. Playback
state and marker events are updated on the owner during gathering. Do not
concurrently mutate borrowed players or reuse a bridge from another thread.
Small workloads and queue saturation run inline. `Context.animation_stats`
records the last preparation, including draw-time preparation; see
`docs/model-animation.md` and `rune/r3d_bridge/animation.odin`.

The engine's shared pool also advances large 2D particle batches after gameplay;
custom loops pass it to `ecs.update_particles_2d(world,dt,pool)` once per tick.
Drawing remains owner-thread raylib submission. Code-owned 3D pools opt in with
`particles.update_3d(&pool,dt,game.worker_pool)` and still need a game-owned tick.
For R3D billboards, the bridge reserves CPU streams on the owner, joins parallel
classification and per-batch packing/sorting, then uploads distinct instance
buffers for each draw. Input slices stay immutable through the draw; sphere
submission stays on the owner. Keep the bridge alive only while its borrowed
pool exists. See `docs/particles.md` for lifetimes, frame statistics, fallback
behavior and `tools/particle_worker_validation` for CPU/GPU parity checks.

Alpha billboard sorting is stable for equal numeric camera depths. Large batches
use a radix sort; small batches use typed merges. Retained sort scratch belongs
to each batch, is reserved on the owner before dispatch, appears in renderer
memory estimates, and is released at shutdown. Direct CPU helper users also
delete `Particle_Billboard_Batch.sort_scratch` with their other prepared arrays.

## Native material and lighting checks

Leave missing material maps unset. The patched built-in geometry shader can
use their default texels directly. Custom shaders retain the original sampling
path. Consecutive unshadowed directional lights can share a deferred draw
without changing the light budget. Grouped contributions round to RGB16F
once per group. Compare linear diffuse and specular values before tone mapping
when checking small differences. See `third_party/r3d-shadows/README.md`
and `tools/post_processing_validation --runtime`.

Check the active pass before debugging a custom normal. Forward lighting
uses the normal texture sampled before the fragment hook. The bridge also
leaves the native spot cutoffs at their defaults even when the light gizmo
uses an authored `outer_angle`. See `docs/surface-shaders.md` and
`docs/components.md#spotlight`.

## Custom pass before transparency

When `r3d_bridge.PRE_TRANSPARENCY_SHADERS_SUPPORTED` is true, pass a loaded
`^r3d.ScreenShader` through `Scene3D_Settings.pre_transparency_shader` to
sample scene color and main depth after fog, before transparent surfaces.
Rune borrows the shader for one draw. Keep its samplers alive through that
draw and unload the shader before bridge shutdown. Other targets ignore
the field. See `docs/post-processing.md` and `rune/r3d_bridge/r3d_bridge.odin`.

## Camera clipping and presentation

Set `Camera3D.near` and `far` independently in world units. Each zero
inherits the corresponding rlgl plane. Use `ecs.resolve_camera_clip_planes`
with the renderer's defaults before constructing a CPU picking ray. An
invalid resolved range fails the draw. The console already uses the active
camera's range for picks and brackets. The R3D bridge applies the same
range to its grid and collider draws. F3 and navmesh gizmos use raylib's
global clip distances. Foreground views have their own
`Render_View3D_Settings.near` and `far`. See `docs/components.md#camera3d`
and `docs/overlays-3d.md`.

When only 2D UI follows a window draw, `Scene3D_Settings.color_only_presentation`
allows the bridge to skip copying depth on supported native targets. FXAA
can then render straight to a full, non-MSAA window at 1:1 if no FINAL
effects follow it and the bridge draws no debug grid or colliders.
Leave the default for later 3D passes that test scene depth, including
scene-loop gizmos that need world occlusion. See
`docs/post-processing.md#window-presentation` for filter and scaling rules.

## Distortion volumes

Pass world-space ellipsoids through `Scene3D_Settings.distortion_volumes` and
keep the slice alive through the draw. `Distortion_Volume.strength` is a
world-space displacement. The pass caps the combined displacement at four
internal render pixels by default. Set `max_displacement_pixels` above four for
a stronger effect. The higher limit applies where that volume contributes after
depth checks. The default path rejects empty screen tiles before evaluating
the volume list. Compare against `Context.distortion_mode=.Full_Uniforms`
at fixed material time for an untiled reference. See
`rune/r3d_bridge/distortion.odin` and `distortion.glsl`.

## Foreground render views

Set `Scene_Color_Overlay.opacity` on the layer returned by `render_view_3d`
to fade its coverage, color, and emission together during composition. Use
values from 0 (hidden) to 1 (full opacity). Omission keeps full opacity.
See `docs/overlays-3d.md` for setup and texture ownership.

## Filtered scene depth

`r3d_bridge.draw_scene_with_filtered_depth(ctx, world, assets, settings, filter)`
uses the same settings as `draw_scene_ex`. Pass a separate final
argument `Depth_Pass_Filter{ignored_subtrees=roots}` with
roots borrowed through the call. Geometry behind excluded subtrees still writes
depth; materials, entity activation, main scene depth, and normal color remain
unchanged. Built-in light shafts consume this buffer when active. Empty, stale,
disabled, or non-rendering exclusions retain the original path without an
additional allocation or pass. When the two projections match, the integrated
draw uses main depth when every exclusion is outside the sampling frustum or
a static mesh known to draw only in the ordinary alpha pass. A current cached
material and the draw opacity determine alpha participation. Depth prepass
materials, unknown bounds and deformed geometry remain eligible for auxiliary
depth. Other native effects sample the main depth.

The auxiliary path uses native depth-only shaders and shared cached transforms,
then linearizes hardware depth for the effect. It does not rerun lighting or
color post processing. Its own frustum can reject stock props with bounds that
remain valid under their materials. Inspect `filtered_depth_props_submitted`
and `filtered_depth_props_rejected` to distinguish this from a skipped pass.
Bounds are reused for unchanged poses and stock geometry. Frustum results also
require matching native clipping planes, with live material and renderer checks
on every rejection.
Scene GPU timestamps include this pass and the main view through scene output,
with possible idle gaps during CPU submission. Earlier overlay views, game UI
and the window buffer swap remain outside that interval.

For another consumer, call `render_scene_depth` with a caller-owned
`Depth_Pass3D`. Its `.target.texture` red channel is positive linear view-space
Z in world units at the native internal resolution. Match the consuming camera
and sampling projection. Pass `near=component.near, far=component.far` to
`render_scene_depth` because `rl.Camera3D` carries neither distance.
Check the return value and `.valid` each draw, and destroy
the pass before graphics shutdown. The integrated buffer is owned by the bridge.
Native-hook support matches `render_view_3d` (Windows/Linux amd64); unavailable
hooks return false without valid stale output. See `docs/filtered-depth.md`.

## Asset loading and reload ownership

First-use asset getters and explicit `assets.refresh` remain synchronous and
belong to the owning game thread. Engine texture polling uses background
preparation when `jobs.worker_count` enables its pool; custom loops configure
`assets.configure_asset_jobs`, pump completed work, and call
`assets.refresh_background`. Even path resolution retains strings in manager maps, and
diagnostic helpers mutate pending/deduplication state. A CPU job needs copied
paths/settings and owned result/error buffers, rather than a manager pointer.
Keep GPU upload, cache publication, revision changes, and old-resource disposal
on the owner. Existing borrowed data can expire on a successful refresh.

The engine samples watched asset timestamps across frames, sharing one result
per path within a sweep. Refresh handlers apply changes on the owner when the
sweep completes. Direct refreshes and texture-upload validation use current
timestamps. See `docs/assets.md` for the polling and ownership contract.

The manager's raylib texture cache and the bridge's directly loaded R3D material
maps are separate paths; improving `assets.texture` alone does not change normal
3D albedo/normal/emission loading. Model and skybox timestamp refresh mostly
advances revisions; their heavy native work is deferred until renderer use, so
`profile`'s `asset_refresh` field alone does not account for all loading stalls.
See `rune/assets/assets.odin`, `rune/r3d_bridge/r3d_bridge.odin`, and
`rune/r3d_bridge/procedural_material.odin`.

Do not move `r3d_bridge.import_model` or `R3D_LoadModelFromImporter` wholesale
onto workers: conversion creates native GPU resources and uses shared R3D
scratch. Native image imports also need a decoder/linkage audit; an Odin
`vendor:stb/image` import does not establish an isolated thread-safe decoder.
See the bug-triage notes on
[native asset import and decoder boundaries](../../rune-bug-triage/references/dependency-pitfalls.md#native-asset-import-and-decoder-boundaries).
Rune's `rune:image_decode` uses a separately pinned native decoder with private
symbols and thread-local error buffers. It is the supported background image
path; ordinary vendor decoder calls retain their prior constraints. See
`third_party/rune-image/README.md` and `docs/assets.md`.

The bridge uses its borrowed pool for replacements of cached procedural
materials and direct albedo/normal/emission/ORM images. First loads stay
synchronous. Workers own copied settings, paths, pixels and errors; existing
GPU materials stay installed until a current result is ready. The bridge
automatically pumps at the start of `draw_scene_ex`, freezes completion
eligibility before submission, and installs at most one material per draw.
Custom direct-material loops call `r3d_bridge.pump_material_jobs` before native
submission. Superseded or unused results are discarded, and shutdown drains
accepted work. Keep the pool and asset manager alive until bridge shutdown.
Separate-channel generated ORM, fonts, full model import, and unsupported image
containers retain their synchronous paths. Preview save/clear ordering still
applies; with workers enabled, GPU preview replacement can span frames.

Material caches use per-path revisions and complete variant/dependency
fingerprints. Unrelated material or preview edits preserve an unchanged
material's maps and shader. Source generations include watched texture/shader
changes and completed GPU texture installs, including late installs after file
polling already observed their timestamp. Authored-path fast hits are metadata
lookups with no per-draw file stats. The aggregate manager revision still
invalidates instance/batch metadata. See `rune/assets/material_dependencies.odin`
and the bridge material getters. Terrain atlases follow successful GPU material
installations, preserving their handles while replacements are pending or fail.
Cached batches retry queue admission failures and obsolete completions through
ordinary drawing; tools do not need to force material getters to make progress.

Generated separate-channel ORM is manager-owned. Bridge materials retain leases;
retired source entries remain alive until their last lease is released, and
unused replaced editor variants are reclaimed. The legacy borrowing getter
expires on affected refresh/clear. Release bridge leases before manager shutdown.
On 2026-10-28, the pinned October compiler/MSVC on Windows AMD64/OpenGL 3.3 with
an NVIDIA GTX 1060 passed the serial asset tests and
`tools/material_reload_validation --runtime`, including unrelated preview reuse,
own image/shader edits, failed-shader retention, distinct sampler variants and
ORM retirement/release. These checks do not establish Linux runtime behavior.

On patched Windows and Linux AMD64 builds the surface hook runs before
automatic alpha rejection. Both original and final alpha still determine
coverage. See `docs/surface-shaders.md` for derivative ordering. On Windows
AMD64 with Intel Arc and GLSL 3.30, `tools/material_shader_validation --runtime`
confirmed that a failed vertex compile preserved the previous material and
that a subsequent valid edit recovered. The Linux object was cross-compiled.

Camera-local 3D foreground views use `r3d_bridge.Render_View3D` and
`render_view_3d` with their own camera and `ecs.PostProcessing` profile. Submit
ordinary R3D geometry through its callback and reuse the bridge model/material
caches. Native SSAO, lighting and HDR effects run through the regular pipeline;
scene-linear foreground color joins the world before shared output effects.
Existing lights are isolated by default and native state is restored after each
view. Use this from `Scene3D_Settings.scene_overlay` before the world session,
and call `destroy_render_view_3d` before bridge shutdown. Legacy
`render.Overlay3D` remains available for raylib and partial-alpha layers.
See `docs/overlays-3d.md` for profile, coverage and ownership contracts.

For a single-camera scene with many offscreen stock primitives, enable
`Context.prop_frustum_culling_enabled` and inspect `props_outside_view`.
This skips eligible submissions before material resolution. JSON meshes
default to `shadows: true` and bypass this check while bridge shadows are
enabled, even in a scene without shadow lights. Leave culling off for
native probe captures that need off-camera geometry. See
`docs/static-geometry.md` for cache and fallback rules.

For frequently moving render details such as decals, set `occlusion=false`
when installing a runtime mesh through `ecs.set_static_mesh` or
`ecs.set_static_mesh_owned`. The mesh skips CPU occlusion and its movement
preserves cached visibility proofs for the rest of the scene. Pass
`collidable=false` independently for render-only geometry. See
`docs/static-geometry.md`.

Toggle distance fog with `PostProcessing.fog.enabled`. Set it to `false` to
disable distance fog and keep the configured mode and tuning. `true`, `null`,
and an omitted `enabled` use the selected mode. In Odin, `Post_Fog.enabled` is
`Maybe(bool)` and `nil` uses the selected mode. See `docs/post-processing.md`.

Set `PostProcessing.bloom.full_resolution` to `true` on Windows/Linux AMD64
when thin emitters need finer glow sampling. The extra full-resolution HDR
layer uses the existing coarse mip chain and blur offsets. See
`docs/post-processing.md`.

## 3D anti-aliasing

Set `PostProcessing.anti_aliasing` to `"smaa_ultra"` in scene or prefab JSON,
or `.smaa_ultra` in Odin, to select R3D's Ultra preset for the active profile.
`"smaa"` uses the renderer's existing SMAA preset, and `"fxaa"` is the default.
See `docs/post-processing.md#anti-aliasing`.

Set `anti_aliasing` to `"cmaa2"` or `.cmaa2` to use Rune's fragment-shader
approximation. The bridge runs it after caller-owned R3D `.OUTPUT` passes and
disables native AA while the shader runs. It uses SMAA Ultra on unsupported
targets or if compilation fails. Inspect `Context.frame_stats.cmaa2_active`
after a bridge draw to distinguish the shader from fallback. The Post
Processing 3D example can compare both filters with `--cmaa2`.

## Terrain height previews

Apply an in-memory patch with `ecs.update_terrain_region(world, entity, x0, z0,
x1, z1, heights)` before the bridge draws. The bounds are half-open sample
indices, and the slice holds absolute local elevations from `-100000` through
`200000` in row-major order, with X varying fastest. Rune copies the data and
validates the full patch.
`ui_update` runs while the simulation is paused. `ecs.terrain_runtime` exposes
the preview heights as borrowed read-only data. Reacquire it after edits and
terrain synchronization. `ecs.terrain_dirty_region` reports the union of
changed samples pending a successful commit.

Ground chunks update on the next successful draw, including their shared
vertex normals. `ecs.commit_terrain_region` rebuilds the single collision mesh
and makes the committed heights available to decorative details. Native
queries and simulation install the new collision mesh on sync. Check the
result before depending on the new collision surface. Save heightmap files
through the game editor. A successful descriptor, heightmap or tint reload
or scene replacement supersedes runtime edits. Material and paint edits
reuse the ground mesh. See `docs/terrain.md` and `rune/ecs/terrain.odin`.

Terrain details support optional `density_distance` and `density_min` settings
for deterministic distance thinning of built-in and custom models. See
`docs/terrain.md` for defaults, valid ranges, and transition behavior.

Author up to 16 material layers per terrain. For painted weights, supply
one RGBA control map per group of four layers, including any partial group.
The four maps cover indices 0–3, 4–7, 8–11 and 12–15. Omit the maps for
automatic height and slope bands. The shader filters distant paint with
mipmaps. CPU surface queries and detail placement use base-level weights.

For a color variation that leaves placement and surface tags unchanged,
set `tint` on a layered terrain descriptor to an RGB or RGBA PNG matching
the heightmap grid. Alpha is ignored. The publisher follows the image from
the descriptor. A missing tint can also fail navigation baking because the
collector reopens the terrain asset. See `schemas/terrain.schema.json`
and `docs/terrain.md`.

Tag terrain layers with `surface` for gameplay classification. A tag can cover
several layers. Set the layer's `weight_source` to `bands` for automatic
coverage even with control maps, or `paint_and_bands` to constrain painted
coverage. The omitted setting keeps the default paint or automatic behavior.
Set `surface` and a positive `surface_min` on a detail rule to require a
minimum combined weight from tagged layers. Mask reloads refresh filtered
scatter from committed terrain heights. For gameplay, call
`r3d_bridge.terrain_surface_weight` with a terrain raycast's entity and world
point and check its availability boolean. Use `terrain.layer_weights` or
`terrain.surface_weight` for local X/Z with caller-owned data and packed mask
pixels. Size weight arrays with `terrain.MAX_LAYERS`. In `terrain.Control_Map`,
store complete RGBA8 images consecutively, in descriptor order, using the
width and height of one image. See `docs/terrain.md` for coverage, texture
limits, reload and ownership rules.

## Orbit navigation in tool viewports

`ecs.OrbitCamera3D` stores a world-space target/distance and yaw/pitch in degrees.
Use `ecs.default_orbit_camera_3d()` before applying overrides. Existing defaults
retain camera-plane panning (`pan_mode = .screen`) and world-unit wheel zoom
(`zoom_mode = .absolute`). Choose `.horizontal` panning to move on world XZ
without changing target Y. Relative zoom changes distance by
`-zoom * distance * zoom_sensitivity`; it affects the wheel/zoom axis, while
held pad zoom remains world units/second. See `docs/components.md`, OrbitCamera3D,
and `rune/ecs/camera.odin` for the complete contract.

The mapped `ecs.update_orbit_camera_3d(&orbit, &game.input, dt)` overload respects
gameplay input capture. For a game-owned viewport, pass an
`ecs.Orbit_Camera_Input` value instead: `orbiting`/`panning` enable gestures,
`orbit_delta`/`pan_delta` are per-frame displacements, and positive `zoom` moves
toward the target. `pad_orbit` contains normalized rate axes and positive
`pad_zoom` moves away; `dt` scales those rate inputs. Panning takes priority over
orbiting. The caller owns viewport focus, modal gating, and drag capture; the
resolved overload does not change global input capture.

For navigation while paused, call the resolved overload once from `ui_update`
with frame delta time. The scene's automatic orbit update remains tied to
simulation; avoid advancing the same camera twice. Tool state need not be an ECS
entity. Both overloads return a world-space `Transform`; use `orbit.target` for
`Camera3D.target` and convert position into parent-local space when storing it
on a parented entity. `ecs.orbit_camera_3d_pose(orbit)` evaluates the current
world pose without advancing time or input, suitable for drawing and picking.
The game continues to own selection/floor framing, cutaway rules, and preview
scale.

`rune/ecs/orbit_camera_input_test.odin` covers resolved/mapped input, pan/zoom
modes, pause-independent mouse displacement, snapshot round trips, and typed
mode validation. These tests and `tools/component_validation` pass on Windows;
physical viewport focus and mouse drag capture still need game-level exercise.

## Transform and collision conventions

For 2D layering, set each rendering component's `draw_order`; Transform Z does
not determine drawing order. Native 2D colliders use the entity's own position
and scale, keep body rotation fixed, and ignore parent transforms and Transform
rotation. Moving a visual parent or rotating a sprite can therefore separate
rendering from collision. Choose collider geometry/orientation according to
`docs/physics.md`; verify authoring against `rune/ecs/physics_2d.odin` and
`rune/render/render.odin` rather than assuming matching transform behavior.

## Choose collision queries or rendered picking

For finite-width obstruction, use `ecs.physics_3d_sphere_cast` against native
colliders and `r3d_bridge.scene_sphere_cast` against rendered geometry, including
render-only CPU meshes. Sweep distance is sphere-centre travel; initial overlaps
stop at zero. Rendered mesh triangles are tested from both sides, including
edges. Imported models and scaled spheres use conservative bounds; terrain and
shader effects are excluded. Combine the queries when both native-only and
render-only surfaces must block. The CPU entry point is
`render.scene_sphere_cast_3d`; see `rune/r3d_bridge/scene_query.md`.

Use `r3d_bridge.scene_sphere_cast_batch` for related sweeps against the same
unchanged World. Supply equally sized, caller-owned request and result slices.
Positive-radius sweeps share hierarchy traversal, bounds and transforms, and
skip disabled and excluded subtrees. Zero-radius requests use ordinary ray
picking. Each call refreshes results and retains scalar-query semantics.
See `rune/r3d_bridge/scene_query.md` and the CPU-only entry point
`render.scene_sphere_cast_batch_3d`.

For owner-thread visual preparation, `r3d_bridge.scene_sampling_frustum`
encloses both the main render and its auxiliary depth projection before drawing.
Pass the draw's sampling FOV. `frustum_may_intersect_transformed_box` tests an
undeformed local box at its current pose. A failed camera lookup or unknown
geometry calls for the ordinary preparation path.

Rendered sweeps lazily cache a World-owned BVH of visible static triangles.
Replacing/removing meshes releases it; no physics body is added. Run queries
on the World owner thread and replace geometry through its setters.

Use `ecs.physics_2d_raycast`/`physics_3d_raycast` for native colliders and
`r3d_bridge.scene_raycast` for supported rendered geometry, including render-only
meshes. Both take an origin and bounded translation: use `end - origin` or a
normalized direction multiplied by the intended range.
For a ray query limited to selected assemblies, pass a nonempty
`included_subtrees` slice to `r3d_bridge.scene_raycast` or
`render.scene_raycast_3d`. Disabled ancestry and `ignored_subtrees` still exclude
surfaces; an empty inclusion slice queries the full scene. Guard empty gameplay
target lists before querying when they should produce no hit.

Rendered picking supports cubes, planes, quads, spheres, and runtime static
meshes. Imported models require a supplied bridge with those assets already
cached; queries do not load them. Model hits use conservative static bounding
boxes, so recesses and animated poses are not tested. These queries follow the
composed 3D hierarchy, exclude terrain and volumes, and do not evaluate shader
displacement or transparency. Read `rune/r3d_bridge/scene_query.md` and
`docs/physics.md` before selecting a query. For character-capsule hits, follow
the separate controller query guidance in
[gameplay-and-scenes.md](gameplay-and-scenes.md).

For a read-only scene query without an R3D dependency, use
`render.scene_pick_2d(world, assets, world_point)` or
`render.scene_pick_3d(world, origin, translation, assets)`. The 2D query follows
render hierarchy and draw order for shapes, sprite/text bounds, occupied tiles,
and live particles. It borrows cached textures/fonts when dimensions are needed.
The 3D query returns the nearest supported primitive, sphere, runtime static
mesh triangle, or cached imported model bound. Its translation is a bounded
segment, as with raycasts above. Imported model bounds are CPU metadata
published to the asset manager after successful renderer loads; the renderer
continues to own the model resources. Neither query loads assets or uses native
colliders. See `rune/render/picking_2d.odin`, `rune/render/picking_3d.odin`, and
`rune/assets/assets.odin`.

To form a bounded 3D picking segment without a graphics context, current core
exposes `rune.debug_pick_camera_ray(camera, point, viewport, near, far)`. Its
screen point and dimensions are in the presented canvas coordinate system;
convert native mouse coordinates first when the game uses a scaled canvas.
It returns origin, translation and validity for perspective or orthographic
cameras. Raylib also exposes `GetScreenToWorldRay`/`GetScreenToWorldRayEx`;
`GetMouseRay` is not the name in the pinned binding. For interactive move/rotate
handles, use `rune/gizmos/transform_3d.md`; the caller owns input, document edits
and undo history. See `rune/core/debug_picking.odin` and `rune/render/resolution.odin`.

The open runtime console uses these queries when clicking outside its panel:
an active `Camera3D` hit takes priority, then an active `Camera2D` hit. This
inspects the current entity without retaining scene pointers or changing the
command draft. It retains only the selected entity handle and picking dimension,
recomputes its own supported rendered bounds each frame, and draws amber corner
brackets with a dark backing. The native debug overlay runs after the game canvas,
game UI, and console frame capture, before the console panel. It needs no F3
gizmos or GPU resources and changes no materials, shaders, depth state, or entity
data. Closing the console, clicking empty canvas, rebinding the scene, or deleting
the selected entity clears it. Disabling the entity or an ancestor, offscreen
bounds, or otherwise temporarily undrawable bounds hide the brackets while
retaining a valid selection.
Engine entity commands can resolve this selection as `@picked`; custom commands
can query `rune.debug_picked_entity(game)` for the current handle and validity.
The alias, component completion, and field completion remain valid while the
entity is disabled, so `enable @picked` can restore its local activation flag.
A disabled ancestor still keeps it inactive. The alias clears with the selection
and never retains scene pointers. Console
focus temporarily shows a free cursor, allowing picks in first-person games;
set the desired gameplay cursor mode with `rune.set_cursor_mode` so closing the
console restores it. See `docs/runtime-console.md` (Cursor ownership).
If gamepad cursor auto-hide is enabled, mouse movement, buttons, or scrolling
reveals the free pointer before picking (`docs/gamepads.md`).

For the same CPU-only bounds, use
`render.scene_selection_bounds_2d(world, assets, entity, camera)` or
`render.scene_selection_bounds_3d(world, assets, entity, camera, viewport, near, far)`.
They return a rectangle in canvas coordinates plus a valid flag. The console
maps those coordinates through canvas presentation into native logical UI space.
These helpers borrow scene/cache data and do not load assets. Geometry queries
do not test texture transparency, animated model deformation, shader displacement,
terrain, or volumes. Custom draw calls/cameras
and mixed rendering order can differ from this picking policy. See
`docs/runtime-console.md` (Picking scene objects) and
`rune/core/debug_picking.odin`.

Geometry and coordinate tests live in `rune/render/picking_2d_test.odin`,
`rune/render/picking_3d_test.odin`, `rune/render/selection_2d_test.odin`,
`rune/render/selection_3d_test.odin`, `rune/core/debug_picking_test.odin`, and
`rune/core/debug_selection_test.odin`.
`tools/debug_console_validation` also accepts `--runtime` to check picks against
rendered pixels and selection overlays. Console captures require a non-hidden
window; the validator reveals for successful capture cases and separately checks
hidden capture errors. Earlier pixel checks were verified on
Windows with OpenGL 3.3/NVIDIA at 1000x800 logical and framebuffer resolution,
using a 400x400 fit canvas and perspective and orthographic 3D cameras. These
fixtures check live bounds, unchanged object surface colors and pixels outside
the brackets, visible amber markers, and clean console frame captures. This does
not establish coverage for custom drawing, animated model deformation, other
graphics backends, or physical HiDPI displays; headless coordinate tests cover
simulated framebuffer scaling separately.

For console-driven runs, project `window.hidden: true` retains the graphics
context while suppressing automatic reveal. Use `rune.set_window_hidden` for
runtime visibility, and reveal/settle before console capture. Readback happens
before presentation; requiring visibility is a supported capture contract, not
a claim that every hidden framebuffer read fails. See `docs/display.md` and
`rune/console/capture.odin`.

## Renderer color overlays

Set `color_overlay` on `MeshRenderer` or `ModelRenderer` and write the
component back with its typed setter. The RGB channels blend into the resolved
material colors for that draw. The fourth channel controls strength from 0
(disabled) to 255 (full color). The renderer keeps each material's maps,
lighting settings, and opacity. Other entities sharing a material are unaffected.
Set the strength back to zero when temporary feedback expires. See
`docs/components.md` for the scene JSON field.

## Live material authoring

Keep the allocator used by `assets.init` alive through `assets.shutdown`.
The manager owns preview and authored material strings, model sidecars,
animation markers, and cached navmeshes across frame resets. Reacquire
borrowed values after cache replacement. For partial managers in headless
tools, initialize `retained_paths` with the intended owner before loading
anything. See `docs/assets.md` and `rune/assets/assets.odin`.

For live material authoring, `assets.set_material_preview(manager, path, data)`
owns a deep copy and updates that path's dependencies plus the aggregate instance
revision. All uses of the same path share the preview. Getters return
borrowed strings; clone retained values with `assets.clone_material_data` and
release them with `destroy_material_data`. `material_data` sees the preview;
`authored_material_data` bypasses it. Clear one or all previews when live
authoring ends. Saving remains tool-owned: write JSON preserving required source
fields, call `refresh_materials`, then clear the preview. See
`docs/procedural-materials.md` and `rune/assets/material_preview.odin` for
ownership and authoring limits.

Imported models can share material defaults through the optional
`<model path>.materials.json` sidecar. Use `materials` for imported slot indices
and `meshes` for individual imported mesh indices. A mesh default overrides its
slot default. Component `ModelRenderer.material` and imported-slot `materials`
overrides take priority in ordinary, animated, and instanced rendering.
`assets.model_material_paths`, `model_material_path`, and
`model_mesh_material_paths` borrow cached defaults. `refresh_materials` watches
sidecar creation, changes, and removal. Invalid replacement JSON retains both
previous maps. Paths inside the sidecar are project-relative. The publisher
follows both maps. See `docs/components.md` (ModelRenderer) and
`rune/assets/model_materials.odin`.

The bridge repairs missing/parallel imported tangent frames before caching
models, preserving valid authored frames and releasing temporary CPU mesh data.
Raw `R3D_LoadModel*` calls bypass this repair. A no-UV model can otherwise render
black despite correct normals because a parallel fallback tangent makes the
normal-map shader's bitangent undefined. Keep this generic repair in the bridge;
do not bake game-specific rotations or disable lighting to compensate. See
`docs/assets.md` and `tools/imported_tangent_validation`.

## Canvas and coordinates

Use `rune.set_window_display(game, mode, index, size)` during update for
zero-based raylib monitor indices and native client sizes. Check the selected
monitor with `rune.window_monitor_info(game, index)`. Borderless fills the
desktop and takes no size. Fullscreen defaults to desktop resolution. Query
`sizes := rune.window_monitor_resolutions(index)` for additional supported
dimensions and `defer delete(sizes)`. The pinned static Windows/Linux AMD64
builds expose mode enumeration. Shared builds use desktop fullscreen.
The game owns preference storage and fallback for disconnected displays.
See `docs/display.md` and `rune/core/window_monitors.odin`.

Read display settings (`docs/display.md`) before custom drawing or picking.
`pre_draw`, automatic 2D scene rendering, registered `draw`, and gizmos share the
game canvas. `draw_ui` follows canvas presentation at native logical resolution.
Use `rune.canvas_size(game)` for game layout; convert pointer positions with
`rune.mouse_canvas_position(game)`, reject its false inside flag for letterbox
bars, then apply `rl.GetScreenToWorld2D` for world picking. Raw window mouse
coordinates do not describe a scaled reference canvas.

Use `GetScreenWidth/Height` for native UI coordinates and `GetRenderWidth/Height`
for physical framebuffer allocations. Avoid multiplying logical drawing or mouse
coordinates by DPI again. For custom camera drawing, enter from screen space
with `render.begin_camera_2d(camera)` and pair it with `rl.EndMode2D`; the helper
preserves the current screen transform and render-texture coordinates
(`rune/render/camera.odin`). Prefer native output plus bridge render scaling for
3D rather than the 2D reference canvas.

## Clay UI and input

Declare Clay widgets and layout in Odin; Rune has no separate UI JSON format.
Keep initialized `ui.Context` storage at a stable address; do not return or copy
it. Initialize after the window exists and destroy before window shutdown. The
context owns its arena but borrows fonts/textures, which must remain valid.
For small text, request a smaller `raster_size` from `assets.font` to reduce
downscaling from the default 64-pixel scalable font atlas.
The UI guide (`docs/ui.md`), Clay example (`examples/clay_ui/main.odin`), and
`rune/ui/ui.odin` define the lifecycle; Clay requires no additional collection.

Build once per frame in `ui_update`, including while paused. Read
`ui.read_input(&context, rune.input_state(game), game.frame_delta_time)` once,
preserve its blocked state, and also block when the console owns input. Call
`input.capture` every frame a modal owns gameplay input, including its closing
frame. Balance panels and `ui.begin`/`ui.finish`; render commands in `draw_ui`
outside camera modes. Use stable unique widget IDs. Custom loops call
`rune.begin_frame` before updates to sample input/console, then explicitly drive
layout and drawing; the low-level callback `run` overload does not dispatch
registered systems. See `rune/ui/input.odin` for mapped or synthetic inputs.

For a UI-only desktop utility, run `rune:ui` in a raylib loop. Set
`.WINDOW_HIGHDPI` before `rl.InitWindow` to opt into raylib's
desktop scaling. Sample `GetMousePosition` into `ui.Inputs` and give `ui.begin`
those inputs and the `GetScreenWidth/Height` dimensions. Use those same logical
units for custom controls and pointer hit tests. Finish layout with `ui.finish`
and draw between raylib's `BeginDrawing` and `EndDrawing`. On Windows and
Linux/X11, convert a logical minimum size to window pixels for
`SetWindowMinSize` and refresh the limit when the window's content scale changes.
Implement drag capture in the application. `ui.bounds` returns boxes from the
last completed layout. For draggable rows, intersect hit tests with the
containing scroll viewport and exclude interactive controls within the row.
To draw a custom icon over a button, pass a custom command to `ui.draw`.
Give its floating element the row's scroll clip and pass pointer input
through to the underlying `ui.button`.
Resolve the theme palette before layout and use it consistently for `ui.Style`,
custom panels, and raylib drawing.

Use `ui.scroll_panel` for long control lists. Explicit next/previous navigation
and `ui.focus_widget(ctx, id)` reveal the focused widget inside its scroll panels,
including nested viewports. Call `ui.focus_widget` during the layout for custom
navigation. Blocked input leaves focus in place. Idle focus preserves
mouse-wheel scroll positions. The context input
overload above adds controller left-stick navigation and repeat to mapped D-pad
and keyboard actions.

Pass a borrowed texture as `icon` and its UI size as `icon_size` to `ui.button`.
Use empty text for an image-only button. `icon_above = true` stacks the image and
label. Give the button enough `style.height` for both and keep the texture valid
through `ui.draw`. The image shares the button's pointer target and focus. See
`docs/ui.md`.

For icon pickers, pass `icons` and `icon_size` to `ui.dropdown`. Match texture
indices to the labels. The selected icon also appears on the trigger, and
options with missing icons display text alone. Keep the textures valid through
`ui.draw`. Set `align_left = true` to align the trigger and option icons and
labels in columns, including rows without an icon.

`ui.slider` highlights pointer hover, keyboard/controller focus, and dragging
while enabled and unblocked. Its fill and outline use `style.text`, preserving
selection feedback even at minimum or maximum values; keep that color distinct
from `style.accent` in custom themes. See `docs/ui.md`.

Use `ui.text_area(ctx, id, &area, wrap = true)` to wrap multiline text to the
control's viewport width. Wrapping changes only the display and keeps the
caller-owned text intact. Omitting `wrap` keeps horizontal and vertical scrolling.
See `docs/ui.md`.

Text inputs clip their contents and each consumes a native Clay scroll entry.
Rune's patched header sizes these entries by the element limit, supporting
inspectors with many numeric fields. Native artifacts must be rebuilt from that
header; see `third_party/clay/README.rune.md` and the many-field regression in
`rune/ui/scroll_nested_test.odin` when diagnosing native capacity errors.
The patched Windows AMD64 object and Linux AMD64 archive passed all 30 serial
headless UI tests on 2026-10-18; Linux coverage used Ubuntu WSL. Other targets
and rendered-pixel behavior are not established by those headless tests.

## Audio lifetime and commands

The engine owns its audio system across scene changes. Avoid additional raw
`InitAudioDevice`/`CloseAudioDevice` calls; an existing device is borrowed, and
its owner must outlive borrowers. Address repeatable `AudioPlayer` components
by entity and instance name: `rune.play_audio(game, world, entity, "bell")`,
`stop_audio`, and `preload_audio`. Preloading loads buffered variants and reserves
voices without playing or randomly choosing a clip. Streams retain one channel.
Preloaded spatial buffered one-shots apply spatial settings at first playback.
Buffered players in the same audio system share decoded samples for each path.
Their playback settings and voices remain independent, and the last owner
releases the samples. Preloading disabled entities is supported.
Use the optional `gain` argument on `rune.play_audio` to set an initial runtime
multiplier from 0 to 1. `rune.set_audio_gain` changes that multiplier on the next
audio update without restarting playback or editing the component. Each
explicit play defaults to a multiplier of 1. Use the runtime gain to blend
individual players while retaining the Music bus controls.
`rune.pause_audio_stream` retains a playing stream's decoder and cursor, and
`rune.resume_audio_stream` applies a requested gain before continuing playback.
Check the resume result to handle a missing stream or an incompatible source.
`rune.audio_stream_time` reads the active clip's elapsed time and duration in
seconds. It also reports paused positions. Check the success flag for buffered,
missing, or finished clips before scheduling gameplay from the cursor.
Set `AudioPlayer.sequential` to play two or more clips in authored order.
Autoplay and explicit play start with the first clip, and
`looping` wraps to the first after the last. A sequence plays one streamed or
buffered clip at a time. Pausing a streamed clip also retains its sequence index.
For randomized clip lists, enable `AudioPlayer.avoid_repeat` to exclude the
last successfully started clip for that player when another path exists.
A list with one distinct path can replay it. Sequential playback keeps its
authored order.
Set `AudioPlayer.buffered` to decode compressed short effects such as Ogg Vorbis
into memory. Ordinary buffered one-shots can use overlapping voices. The default
selects playback mode by format.
To continue playback across scene replacement or structural reload, retain the
old entity handle and call `rune.rebind_audio(game, new_world, old_entity,
"theme", new_entity, "theme")` during destination initialization, before the
first audio update. The live destination must have identical sound, clip list,
buffering mode, and sequential mode, and no existing playback instance. The old
World may already be destroyed.
Rebinding preserves the decoder, sequence index, buffered voices, playback gain,
explicit pause, and pending fades. Games decide which transitions retain
playback and avoid fading or explicitly replaying that player. Destination
settings apply on the next update.
Configure an active `AudioListener` for spatial playback. Automatic servicing
continues while paused, which does not itself mute audio. Use
`audio.set_bus_reverb(&game.audio, .sfx, wet)` for a room send on sound effects.
The game supplies a level from 0 to 1 for the current listener environment. A
zero send fades new reflections out while the stereo return decays. Raw raylib
playback bypasses Rune's mixer. Read audio buses (`docs/audio-mixer.md`),
Audio Components (`examples/audio_components/main.odin`), and ownership sources
`rune/audio/audio.odin`, `rune/audio/preload.odin`, `rune/audio/rebind.odin`, and
`rune/core/core.odin`.

### Custom audio buses

Add `"audio_buses": ["weather", "footsteps"]` at the root of `project.json`
for independently controlled groups. Keep names unique, case-sensitive,
nonempty and free of surrounding whitespace. The built-ins `master`, `music`,
`sfx`, `ui`, `dialogue`, and `ambience` are reserved. Use `.dialogue` for speech
and `.ambience` for background sounds. Remove any older custom declarations
of these names and keep the existing `bus` fields on players.
Restart after editing the list. Scene and prefab
players can switch between declared names on reload and default to `sfx`.

Resolve `bus, ok := audio.find_bus(&game.audio.mixer, "weather")` and check
`ok` before using `bus` for volume, mute, fade, reverb or typed player edits.
Read `audio.bus_state(&game.audio.mixer, bus)` for a snapshot of any bus.
`mixer.buses` holds only the built-ins. Custom handles follow project order.
Persist names and resolve handles once per engine. The mixer owns the strings
returned by `audio.bus_name` for custom buses.

Rune initializes both the registry and audio system with `project.audio_buses`.
Standalone callers pass that same ordered list to `ecs.init_registry` and
`audio.init(project_directory, project.audio_buses)`. Both copy it. See
`rune/audio/mixer.odin` and `docs/audio-mixer.md`. The Windows
`tools/mixer_validation --runtime` checks buffered and streamed routing and
samples reverb with output muted. It does not assess perceived loudness.

| Specialized work | Read next |
| --- | --- |
| Skeletal/sprite animation, markers, and transitions | `docs/model-animation.md`, `docs/model-animation-events.md`, `docs/animation-events.md`, `docs/animation-transitions.md` |
| Materials and foreground rendering | `docs/procedural-materials.md`, `docs/overlays-3d.md` |
| Post-processing and asset examples | `examples/post_processing_3d/README.md`, `examples/procedural_material_3d/README.md`, `docs/asset_credits.json` |
