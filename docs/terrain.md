# Heightmap terrain

Rune terrain is a file-authored landscape. A heightmap supplies one height at
each X/Z coordinate, a descriptor supplies its dimensions and material, and a
scene entity places it in the world. Terrain supports fixed-resolution mesh
chunks, lighting and shadows, static collision, live asset reload, and runtime
height previews.

Projects may set `"jobs": {"worker_count": 3}` and forward
`worker_pool = game.worker_pool` when calling `r3d_bridge.init`. Terrain CPU
vertices and indices are then built in waves of at most eight chunks using
independent output buffers. The owner joins each wave, uploads in the same Z/X
order, and frees its CPU buffers before the next wave. Detail types also scatter
in parallel while preserving each type's deterministic candidate order. GPU
creation, cache replacement, and World changes remain on the owning thread.
Failed GPU installation keeps the last working cache. A nil pool retains the
synchronous serial path; no job survives the current preparation stage or a
scene reload. See [CPU jobs](jobs.md) for pool and allocator ownership.

Bridge `frame_stats.terrain_prepare_cpu_ms` measures CPU construction/scatter
and batch waits; `terrain_upload_cpu_ms` measures chunk upload and detail-buffer
allocation on the render thread. These are elapsed CPU-side times, not GPU
execution times. `terrain_chunks_built` counts generated chunks and
`terrain_job_batches` counts pool-enabled batches. They reset for each draw;
unchanged terrain reuses its cache and reports no rebuild work.

```json
"Transform": {"position": [-128, 0, -128]},
"Terrain": {"asset": "assets/hills.terrain.json"}
```

The entity requires `Transform`. `Terrain.collision` and `Terrain.shadows` default
to `true`; `Terrain.friction` defaults to `0.8`. Terrain owns a static body and
cannot share its entity with another 3D collider, rigid body, or character
controller. Place those on separate entities.

## Descriptor and heightmap

```json
{
  "heightmap": "assets/hills.png",
  "resolution": [257, 257],
  "size": [256, 256],
  "height_scale": 48,
  "height_offset": -6,
  "chunk_cells": 64,
  "uv_scale": [32, 32],
  "material": "assets/ground.material.json"
}
```

Use paths relative to the **project root**, including inside the descriptor.
The runtime terrain loader accepts absolute paths, but the
[publisher](publishing.md) rejects them even for files inside the project.
VS Code uses [the terrain schema](../schemas/terrain.schema.json) for
completion in `*.terrain.json` files.

- `resolution` counts samples, including the final row and column. Each axis
  supports 2–513 samples. Rectangular maps and partial chunks are supported.
- `size` is the total local X/Z extent, default `[256,256]`. The first sample is
  at `(0,height,0)` and the last at `(size.x,height,size.z)`.
- `heightmap` accepts grayscale PNG without alpha (8-bit or 16-bit), or `.r16`
  containing unsigned little-endian 16-bit samples. Use 16-bit for smooth slopes.
  PNG dimensions must match `resolution`; raw files must contain exactly
  `width * height * 2` bytes. PNG decoding preserves 16-bit precision.
- Columns run along +X; rows run along +Z. The top-left image pixel is the
  local origin. Height is `height_offset + normalized_sample * height_scale`.
- `height_scale` defaults to 32 and `height_offset` to 0. Zero height scale
  produces flat ground. Both descriptor and component fields are validated.
- `chunk_cells` accepts 8, 16, 32, 64, or 128, default 64. The example has
  sixteen 64×64-cell render chunks, totaling 131,072 triangles.
- `uv_scale` repeats the material across the entire terrain, default `[16,16]`.
  The material uses the existing PBR material format. Terrain sets its texture
  maps to repeat; a material shared with other meshes therefore repeats there too.
  An empty material path uses a green fallback.

## Material and texture blending

### Up to 16 layers

Use a `layers` list for 1–16 materials per terrain. Rune blends color, normals,
roughness, metalness, occlusion and specular in one surface pass. Paths are
relative to the project root.

```json
"layers": [
  {"name":"Meadow grass", "surface":"grass", "material":"assets/grass.material.json", "tile_size":[4,4], "height":[0,4,20,28], "slope":[-1,0,18,32]},
  {"name":"Sand", "material":"assets/sand.material.json", "height":[-100001,-100000,0,4]},
  {"name":"Rock", "material":"assets/rock.material.json", "tile_size":[6,6], "slope":[18,32,90,91]},
  {"name":"Snow", "material":"assets/snow.material.json", "height":[20,28,100000,100001]}
]
```

Each layer has:

- `name` is an optional display label. `surface` is an optional case-sensitive
  gameplay tag. Layers can share a tag even if they have different names and
  materials. Games decide what a tag means for footsteps or other effects.
- `material` is a material JSON, including procedural generation, or a color image.
- `tile_size` sets the X/Z terrain units per texture repeat and defaults to `[4,4]`.
- `weight` is a nonnegative contribution multiplier from `0` through `1000`.
  It defaults to `1`.
- `height` and `slope` specify four increasing values for fade-in start/end,
  then fade-out start/end. Equal endpoints give hard edges. Heights and slopes
  use terrain-local coordinates. The default bands are
  `[-100001,-100000,100000,100001]` and `[-1,0,90,91]`.

Automatic weights multiply the height and slope bands by `weight`, then normalize
the result across active layers. Unrestricted layers with equal weights blend
equally. If every weight is zero, layer 0 covers the surface.

For painted placement, supply one RGBA image in `control_maps` for each group
of four layers, including a partial final group. Use three maps for 9–12
layers and four for 13–16. Omit `control_maps` for automatic placement.
For example, a 16-layer terrain uses all four maps.

```json
"control_maps": [
  "assets/weights_0.png", "assets/weights_1.png",
  "assets/weights_2.png", "assets/weights_3.png"
]
```

Red, green, blue and alpha select consecutive layers. In order, the four
maps control layers 0–3, 4–7, 8–11 and 12–15. Each layer's
`weight_source` chooses how its paint and bands contribute.

| `weight_source` | With control maps | Without control maps |
| --- | --- | --- |
| `default` or omitted | Painted channel | Height × slope bands |
| `bands` | Height × slope bands | Height × slope bands |
| `paint_and_bands` | Painted channel × height × slope bands | Height × slope bands |

Every source is multiplied by `weight`, then normalized with the other layers.
Use `bands` for rock that can appear on an unpainted slope. It blends with any
painted grass that remains active there. Use `paint_and_bands` for rock whose
painted coverage should also follow the slope range.

Channels are linear weights and need not sum to 255. Unused channels are
ignored, and a zero total across layers selects layer 0. Maps cover the whole
terrain from X/Z origin at the image's top-left to its opposite corner.
Preserve alpha when exporting because it carries the fourth layer's weight.

Close views sample the control maps bilinearly. When a screen pixel covers
multiple texels, the shader blends adjacent mip levels using the X and Z
footprints of the pixel. Each level clamps to its own map's texel centers.
Only the rendered coverage changes with viewing distance. Surface queries and
detail placement always use the packed level-zero weights. Mip filtering of
control maps is independent of each material's filtering settings.

For per-vertex color, add `"tint": "assets/ground-tint.png"` alongside
`layers`. At least one layer is required. Use an RGB or RGBA PNG matching
the heightmap's exact resolution and orientation, up to 64 MiB encoded.
The alpha channel is ignored. Rune converts display-space RGB to linear
vertex colors with the layer shader's 2.2 power curve before interpolation.
For example, a byte value of 128 becomes 56 in the linear vertex color.
The interpolated tint multiplies the surface albedo. Omit it for white.
Tint uses the vertex color attribute, so the terrain still uses four custom
samplers. It leaves painted weights, surface tags and scatter rules unchanged.

Each material retains its own filtering and independent procedural resolution
(8–1024). Use `"filter":"point", "mipmaps":false` for crisp texels while
keeping smooth weight-map transitions. Up to eight layers use groups of four
materials per GPU atlas. Terrains with 9–16 layers use groups of eight.
Rune resizes color, normal and ORM maps with nearest sampling to the largest
map size in their group, up to 1024 pixels per side. If the group would
exceed the renderer's width limit, Rune reduces its 1024-pixel cells to 512.
For example, eight full-resolution layers in one atlas need 8192 pixels of
texture width. For control maps, the bridge takes the largest source width
and height independently, caps each at 2048 and resizes smaller or larger
maps to that common grid with nearest-neighbor sampling. It retains these
packed pixels for CPU queries and filters.
Large sets cost more texture memory and sampling work. Use only the layers needed.

Material and control-map edits hot reload without rebuilding terrain geometry.
Successful paint reloads refresh surface-filtered details. Invalid reloads
retain the last working mask and details. If a layer or control map fails
on first load, the renderer uses the base terrain material and reports a
diagnostic. A missing or invalid `tint` instead prevents the terrain itself
from loading until repaired. Use a white base
material to preserve layer colors. Base lighting, emission, alpha and shadows
still control the entire terrain; layer transparency/emission are not blended.

Do not combine a nonempty `layers` list with an enabled legacy `blend` object.
Omitting both keeps the single base material. The Highland Walk example uses
eight layers with automatic height/slope placement.

Use `r3d_bridge.terrain_surface_weight(ctx, world, hit.entity, hit.point,
"grass")` with a terrain raycast to get the combined weight for a tag. The
query transforms the world point into terrain-local X/Z and uses committed
heights and the bridge's installed control maps. Check the returned boolean for
availability, including on the first frame before terrain material preparation.
An unknown or empty tag, disabled terrain, or point outside the terrain returns
`false`. Code that already owns terrain data
can use `terrain.layer_weights` or `terrain.surface_weight` with local X/Z.
`layer_weights` returns a `[terrain.MAX_LAYERS]f32` array with 16 entries.
For paint, supply a `terrain.Control_Map` with the dimensions of one map
and its linear RGBA8 pixels. Concatenate complete maps in descriptor order,
with X varying fastest inside each row. Unused whole maps may follow the
required ones, up to four in total. Existing two-map buffers remain valid
for terrains with up to eight layers. The CPU evaluator uses the same bands,
interpolated packed vertex normals and clamped bilinear sampling as the
renderer at mip level zero.

### Legacy three-layer blend

Add an optional `blend` object to the terrain descriptor to mix three materials
or color textures automatically. Paths are relative to the project root, as for the
heightmap. Omit both `blend` and `layers` to use only the base material.

```json
"blend": {
  "grass": "assets/grass.material.json",
  "dirt": "assets/dirt.material.json",
  "rock": "assets/rock.material.json",
  "dirt_height": [3, 9],
  "rock_slope": [20, 38],
  "noise_scale": 0.12,
  "noise_strength": 0.2
}
```

Supply all three paths to enable blending. Dirt covers low ground, fading to
grass between the two `dirt_height` values. Rock overrides that mix as the slope
increases between the two `rock_slope` angles (degrees, 0–90). Both ranges must
increase. These thresholds use local terrain coordinates, so moving or rotating
the entity keeps its painted appearance attached. Noise adds irregularity to
the transitions; `noise_strength: 0` disables it. The values above are defaults.

The renderer projects textures along three axes and blends those projections
using the surface normal, reducing stretching on steep faces. `uv_scale` controls
repeats across the full X/Z extent; the vertical repeat rate averages those two
rates. Each JSON layer uses its material's `filter` and `mipmaps` settings.
For a retro layer, use `"filter": "point", "mipmaps": false`; procedural
`resolution` remains independent and can be as low as 8. Scene FXAA can still
soften edges, so disable it for a fully crisp result. Image paths use mipmaps
and anisotropic filtering. All layers repeat across the terrain.

Blending multiplies the material's albedo; use a white `base_color` and no base
texture for the original layer colors. A `.json` path loads a material, including
procedural generation and file-map overrides. If any layer uses a material,
the renderer also blends layer normals, roughness, metalness, occlusion and
specular strength. These replace the corresponding base surface channels.
Base lighting, emission, alpha and shadows still control the whole terrain;
layer transparency and emission are not blended.

Images and materials can be mixed: an image contributes color, a flat normal,
and the base material's scalar roughness, metalness and specular. Three image
paths retain the original color-only blend with base normal and ORM maps.

Material-layer maps are cached in one atlas per layer. Maps within a layer are
resampled with nearest sampling to a shared square power-of-two size (8–1024);
larger file maps are reduced to 1024. Cell-aware wrapping and mip selection keep
color, normal and ORM data separate, including at a distance. Anisotropic
filtering uses up to the requested 4, 8 or 16 directional samples.

Material and texture edits hot reload without rebuilding terrain geometry.
Invalid replacements retain the previous loaded assets. An unavailable layer
falls back to the base material with an asset diagnostic. Descriptor edits reload
the blend settings with the terrain. Remove `blend` or set it to `{}` to disable it.

## Grass, trees, rocks and other details

Add a `details` list to scatter decorative objects directly from the terrain asset:

```json
"details": [
  {"name":"Grass", "kind":"grass", "count":60000, "seed":42, "height":[0,23], "slope":[0,24], "scale":[0.9,1.6], "draw_distance":55},
  {"name":"Pines", "kind":"tree", "count":420, "seed":71, "height":[2,23], "slope":[0,23], "draw_distance":280},
  {"name":"Rocks", "kind":"rock", "count":650, "seed":183, "scale":[0.35,1.35], "draw_distance":150},
  {"name":"Flowers", "kind":"model", "model":"assets/flower.glb", "material":"assets/flower.material.json", "count":500, "seed":12}
]
```

The built-in grass tufts, pine trees and rocks use original low-poly geometry
with vertex colors, so they require no downloaded assets. Custom static models
use `kind:"model"` and a project-relative `model` path. Author them with +Y up
and the pivot at ground level. The optional material JSON applies to every mesh
in a prototype and can use procedural maps. Without it, the renderer uses white
with mesh vertex colors; imported model material textures are not retained.

`count` is the number of candidate cells spread across the terrain, not a
guaranteed final object count. The seeded jitter pattern is repeatable; candidates
outside inclusive `height` or `slope` ranges are omitted. Height and slope use
terrain-local coordinates. Add `"surface":"grass", "surface_min":0.5` to
keep candidates where layers tagged `grass` contribute at least half of the
total weight. The check sums all matching layers. A positive threshold requires
a matching tag, and a threshold of `0` leaves the surface filter disabled.
Filtered rules wait for terrain layers to install. Change seeds between detail
types for independent placement patterns. `scale` sets the min/max uniform
scale, with random yaw and subtle shade variation added automatically. Ground
placement uses the exact terrain triangles. Detail positions follow terrain
transforms and regenerate after successful heightmap or descriptor edits.

Defaults are 1,000 candidates, seed 0, scale `[0.8,1.2]`, unrestricted height,
and slope `[0,35]`. `align_to_normal` tilts objects onto the ground; it defaults
to true for rocks and false for other kinds. `shadows` defaults to false for
grass and true otherwise. Built-in tree height is approximately 5.2 units,
rock height 1.13 units, and grass blade height 0.35–0.6 units, before scaling.

Details use GPU instancing rather than individual scene entities. `draw_distance`
is measured from the camera in world units (default 60 for grass, 250 otherwise).
Grass shrinks smoothly through the last 20% of that distance; other details are
culled at the limit. Terrain supports at most 32 detail definitions, 100,000
candidates per definition, and 250,000 candidates total. Increase counts with
care: dense shadow-casting geometry has a rendering cost. Candidate world
positions and rotations are cached until the terrain transform or normal
alignment changes; successful terrain edits replace the batch.

Optional `density_distance` and `density_min` settings thin any detail kind,
including custom models, as the camera moves away:

```json
"density_distance": [12, 90],
"density_min": 0.25
```

This keeps full density through 12 world units, progressively removes roots
between 12 and 90 units, then retains approximately 25% until `draw_distance`.
Each root has a stable seeded selection, so returning to a distance restores
the same subset without moving or reshuffling the grass. Removed roots briefly
shrink before culling to soften the transition. The retained fraction is
statistical; small populations need not match it exactly. The near/far endpoints
must satisfy `0 <= near < far <= draw_distance`, and `density_min` must be in
`[0,1]`. The default `density_distance: [0,0]` disables thinning and preserves
existing rendering; the default minimum fraction is `0.25`. A minimum of zero
can remove all roots by the far endpoint, while one retains full density.

Opaque details retain their source order in contiguous chunks of at most 64
roots, with root bounds spanning at most eight world units per axis. Eight-root
blocks within each chunk provide finer distance bounds. Whole groups known to
be inside or outside the cutoff skip individual distance tests and cache their
own conservative movement proofs. Boundary and fading blocks still evaluate
their roots exactly. Conservative
camera movement radii reuse proven selections, and unchanged contiguous source
ranges avoid repacking. Boundary roots still use the exact distance test;
built-in grass keeps its smooth scaling through the outer fade band.

Density-enabled batches compact into one contiguous instance range, so thinning
does not turn sparse chunk prefixes into thousands of draw submissions. Their
changed selections upload that range; stationary views still reuse the buffer.
Per-root dropout thresholds are cached with candidate poses. Replacing a sole
range discards the previous GPU stream storage to avoid waiting for its frame;
partial chunk updates preserve all other ranges.
Details without density thinning retain the chunk policy below.

Each chunk reserves a range in the existing instance buffer. Only changed
prefixes are uploaded, preserving other ranges, and adjacent visible ranges
coalesce into a draw. Transparent materials retain one ordered range because
the native renderer can reorder separate transparent submissions. Camera
rotation alone does not change distance selection. Candidate poses, chunk and
block bounds, source indices, and staging arrays are owned by the batch and
included in renderer cache memory estimates.

`Context.frame_stats.terrain_detail_rebuilds` counts batches whose packed instance
data or visible counts changed; `terrain_detail_uploads` counts batches with an
actual GPU write. `terrain_detail_chunk_uploads`, `terrain_detail_draw_ranges`,
and `terrain_detail_candidates_tested` report changed prefixes, submitted ranges,
and individual root cutoff tests. The `terrain_detail_pack_cpu_ms`,
`terrain_detail_upload_cpu_ms`, and `terrain_detail_draw_cpu_ms` counters separate
CPU selection, GPU buffer updates, and draw submission time.

These details are decorative: they do not create colliders, navigation obstacles,
or individually interactable entities. Use regular scene/prefab entities for
trees or rocks that need those behaviors.

Invalid descriptor edits retain the working terrain and detail buffers. Model
and material assets use their existing hot-reload paths. Removing a terrain or
replacing the scene releases its detail instance buffers and owned CPU arrays,
including cached candidate poses.

## Geometry and collision

Normals use neighboring samples across chunk boundaries. Collision uses the
same triangle diagonal as rendering, stored in one native Box3D triangle mesh
per terrain entity so collision edges remain connected across render chunks.
Collision is one-sided, facing upward. It works with `CharacterController3D`,
dynamic rigid bodies, physics queries, layer masks, and contact events. Query
hits identify the component as `Terrain`. During a runtime height preview,
collision continues to use the last committed heights.

Terrain supports rotation, translation, and positive nonuniform scale.
The parent scales and rotates the terrain's local offset before adding its
own position. Orientations compose through quaternions and scales multiply
componentwise. See [Transform](components.md#transform) for the limits of
rotated nonuniform scale. A missing Transform, nonpositive world scale or
disabled ancestor omits both rendering and collision.

## Code, reload, and lifetime

Terrain also feeds the [3D navigation baker](navigation-3d.md). It uses the same
heightmap triangles and world transform as collision, filters slopes/headroom,
and combines the landscape with static obstacles. Run from the repository root
with Windows PowerShell:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
.\tools\odin.bat run tools/navmesh_baker -linker:msvc -collection:rune=rune "-out:build/navmesh_baker$exe" -- examples/terrain_3d/terrain.navbake.json
```

Press **N** in Highland Walk to inspect the result.
Re-run the bake after saving authored heightmap changes. The output navmesh hot
reloads separately from the terrain, and its cell size controls the
approximation between samples.

```odin
settings := ecs.default_terrain()
settings.asset = "assets/hills.terrain.json"
ecs.add(world, registry, entity, settings)

// In a custom loop, synchronize newly added terrain before sampling.
ecs.sync_terrains(world, manager)
data, revision, ready := ecs.terrain_runtime(world, entity)
if ready {
    local_height, inside := terrain.sample_height(data, 12, 34)
}
```

Import `rune:terrain` for CPU data loading, grid positions/normals, and local
height sampling. `sample_height` interpolates the actual terrain triangles.
For world-space hits on collision-enabled terrain, use `ecs.physics_3d_raycast`.
Setting `settings.collision = false` before installation keeps local sampling
available and excludes the terrain from physics queries.
Reacquire read-only `terrain_runtime` data after terrain edits or terrain
synchronization. `terrain.clone` creates an independent owned copy, released
with `terrain.destroy`.

For a standalone loader, call
`data, watched_heightmap, err := terrain.load(root, path, &watched_tint)`
with a `watched_tint: string` variable. Omit the last argument if you only
need the heightmap watch path. An empty error string means success. Release
the owned result with `terrain.destroy(&data)`. Both watch paths use scratch
storage, so copy them before resetting the temporary allocator. Once the
heightmap decodes, the loader reports the requested tint path even if the
tint fails to load. This lets a file watcher retry when the image is repaired.

`data.tint` contains display-space RGB bytes in heightmap order, with X
varying fastest. `terrain.tint_at(data, x, z)` takes integer grid indices
and returns the linear RGB8 multiplier used at that vertex. Missing tint
or an out-of-bounds sample returns white.

### Preview and commit height edits

Once the terrain is loaded, call `ecs.update_terrain_region` on the World
owner before drawing. A scene system can use `ui_update` to preview a brush
while simulation is paused.
Supply nonempty half-open sample bounds `[x0,x1) × [z0,z1)` within the
resolution and exactly `(x1-x0) * (z1-z0)` heights in row-major order, with X
varying fastest. Each value is an absolute terrain-local elevation from
`-100000` through `200000` before the entity's transform. Rune applies
`height_scale` and `height_offset` when decoding the file. Patches already
supply the resulting local heights. Rune copies the submitted data and returns
`false` for an invalid patch without applying any samples. A valid patch that
matches the existing samples succeeds without marking more work.

For example, this patch sets the neighboring samples at `(12,34)` and `(13,34)`.

```odin
previewed := ecs.update_terrain_region(world, entity, 12, 34, 14, 35, {8.5, 8.75})
```

The terrain surface uses the edited samples at the next successful bridge draw.
The bridge rebuilds chunks whose positions or normals depend on the edited
samples, including neighboring chunks at a seam.
`ecs.terrain_dirty_region(world, entity)` returns a `terrain.Sample_Rect` with
the union of changed sample bounds since the last successful commit, including
samples edited back to their original values. Its boolean reports whether
edits are pending. Rendering leaves this region available for the editor.

Call `ecs.commit_terrain_region(world, entity)` once per stroke or when physics
needs to catch up. A commit with pending edits builds one Box3D mesh for the
whole terrain to preserve shared edge information. It prepares that mesh even
if the entity currently has collision disabled. A commit with no pending
edits succeeds without rebuilding. Physics installs the new mesh on the next
query or simulation sync when collision is enabled. The bridge refreshes
height- and slope-dependent details from the committed heights. Box3D can
reject a commit whose heights exceed its native bounds. A failed commit keeps
the current collider, committed detail data, and pending preview available for
retry. A world-space physics query before commit sees the
previous collision surface, while `terrain_runtime` and
`terrain.sample_height` expose the preview.

These edits belong to the World. Game editors own saving authored heightmaps;
runtime patches and commits only affect the loaded terrain and are absent from
checkpoints. Scene replacement discards them. A successful heightmap, tint or
descriptor reload supersedes them, and an invalid file retains them.

### File reload and ownership

The scene-owning engine synchronizes terrain before start callbacks and before
simulation each frame. `hot_reload.terrains` defaults to true and observes the
project's normal polling interval. Descriptor, heightmap and tint edits reload
while the simulation is paused. Invalid files retain the last working surface
and collider; a missing first asset omits the terrain and reports a diagnostic.
Creating or repairing a watched file retries loading. Material edits follow
the existing material hot-reload setting.

Callback loops call `assets.refresh_terrains(manager)` at their polling interval
and `ecs.sync_terrains(world, manager)` before physics and drawing. GPU chunks
belong to the r3d bridge, collision meshes and runtime sample copies to the
World, and source data to the asset manager. Shut the bridge down while the
graphics context is still alive, as with other 3D examples.

Successful heightmap, tint or descriptor file reloads rebuild the whole terrain,
and collision commits also scale with the whole terrain. Brush input and the
timing of commits belong to the game editor. Use separate model entities for
caves and overhangs.

## Example and checks

```powershell
.\tools\odin.bat build examples/terrain_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/terrain_3d.exe
./build/terrain_3d.exe --console-dir=build/console/terrain
```

On Linux, use `sh tools/odin.sh`, omit `-linker:msvc`, and use
`-out:build/terrain_3d` before running that executable.

`tools/terrain_validation` checks decoding, collision, character traversal,
activation, hierarchy edits, reload recovery, and ownership. It compares
committed height patches against collision from a full asset rebuild. Its GPU
checks cover unaffected chunk reuse, seam edits, queued updates, and detail
refresh on commit. It also compares tagged CPU weights with the rendered
blend, checks selective detail refresh on paint reload, and verifies layer
colors, normal and ORM blending, point filtering, atlas mip isolation,
minified rectangular and square paint maps, vertex tint and tint-only
recovery, all 16 control channels, reload retention, noise continuity, and shader
cleanup. Use `.\tools\validate.bat --runtime` to include the GPU checks in
the repository validation run.

Run `terrain_validation --runtime-jobs` to repeat the native GPU checks with a
three-thread shared pool and a one-slot queue. It also checks rebuild counters
and unchanged-cache reuse, exercising caller fallback as well as background
construction. CPU-only serial/parallel equality and output ownership are covered
by `rune/r3d_bridge/terrain_jobs_test.odin`. The tint and 16-layer checks
passed in both runtime modes with Odin `84bc3fc` and MSVC on Windows AMD64,
hidden GLFW/Win32, Intel Arc graphics and OpenGL 3.3. The pixel checks
compare minified 17x513 and 256x256 masks at the center and edge and verify
that surface queries retain the authored coverage. Linux and GPU performance
remain unverified for these additions.

To run its GPU checks independently:

```powershell
.\tools\odin.bat build tools/terrain_validation -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/terrain_validation.exe
./build/terrain_validation.exe --runtime
```

Use `--runtime-details` instead to run only the detail GPU checks, including
visibility caching, staging allocation reuse, reload, and transformed placement.

The optional `--runtime` validation suite includes the correctness checks above.

For height preview performance, build the validator with `-o:speed` and run
`terrain_validation --region-benchmark`. The benchmark compares the same
49-sample brush in a single 64-cell chunk on 129×129, 257×257, and 513×513 grids.
It checks that each edit replaces one GPU mesh and reports CPU medians from
five edits per size. The timings separate applying the patch, preparing the
bridge cache, and committing collision. Bridge preparation includes CPU
geometry, GPU upload calls, and cache replacement. Drawing, presentation,
GPU completion, and the later native body installation are outside the timings.

Linux GPU checks need a desktop or Xvfb. PNG decoding uses Odin's
`vendor:stb/image`. The toolchain installer builds its native Linux archive
when missing. For an existing Odin installation without
`vendor/stb/lib/stb_image.a`, run its
`vendor/stb/src/build_stb.sh unix` script. Windows libraries ship with Odin.
