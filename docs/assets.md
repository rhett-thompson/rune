# Asset loading and background reload

Rune's asset manager owns its cached textures, fonts, material definitions,
and related CPU data. Keep asset-manager access and graphics work on the owning
game thread. Cached GPU handles are borrowed and can change after a successful
reload; reacquire them through the manager when needed.

Create the manager with a persistent `context.allocator` and keep it alive
through `assets.shutdown`. Material previews and definitions, model material
defaults, model event markers, sprite animations, and navmeshes use the
manager's allocator for retained data across loads, edits, and reloads. Their
getters return borrowed data. Copy anything needed across replacement,
preview removal, or shutdown. Standalone loaders such as
`assets.load_model_events_data` still return caller-owned data.

Headless tools that assemble a partial `assets.Asset_Manager` should initialize
`retained_paths = make(map[string]string, owner)` with a persistent allocator.
Otherwise a zero-value path table takes its allocator from the first insertion.

For explicit names such as `model.door`, use the optional
[`rune:assetcatalog` lookup](assetcatalog.md), then pass its returned path to the
existing loader. It does not change the asset manager or authored JSON.

## Imported mesh tangent frames

The 3D bridge repairs unusable imported tangent frames in
`rune/r3d_bridge/importer_tangents.odin`. Missing UVs can leave the pinned R3D
importer with a +X fallback tangent, parallel to an X-facing normal. The normal
map shader then normalizes a zero bitangent and can render the surface black,
even with a neutral normal map and otherwise correct lighting and transforms.

Model conversion temporarily retains native CPU mesh data, replaces zero or
parallel tangents with a deterministic normal-orthogonal direction, and supplies
missing handedness. Valid authored frames and all other vertex attributes remain
unchanged. Only repaired meshes are uploaded again through `R3D_UpdateMesh`;
all temporary CPU buffers are released before publishing the model. A failed
repair upload rejects the replacement so the existing model reload path keeps
its last working resource. Model conversion, upload and cleanup stay on the
graphics owner. Raw `R3D_LoadModel*` calls bypass this bridge repair.

Use `tools/imported_tangent_validation --runtime` for the no-UV X-facing OBJ
rotated 90 degrees, compared with a baked-normal control under point lighting.
The package tests also cover degenerate frames, handedness and preservation of
authored attributes. This repairs the shading basis; it does not author UVs for
textured assets or replace missing geometry normals.

## Engine texture reload

Projects that enable the engine CPU pool with `jobs.worker_count` also use it
for supported raster texture replacements in the 2D asset-manager cache:

```json
"jobs": { "worker_count": 3 }
```

First loads remain synchronous, including a first missing-file result. During
hot reload, the manager keeps returning the last working texture while a worker
reads and decodes a replacement. The worker receives an owned absolute path,
file timestamp, bounded input reservation, and private result/error storage.
It does not access the asset manager, raylib callbacks, renderer state, or GPU.
The isolated decoder is provided by `rune/image_decode` and its private native
library; importing ordinary vendor stb symbols would not isolate raylib's
decoder globals.

Asset and scene watches share `pathutil.modified_time`. On Windows, ordinary
files and absent optional sidecars use a timestamp-only query. Long paths,
reparse points, and other unusual responses use the standard `core:os` lookup.
An absent model material sidecar remains watched, so creating it still updates
the model's material defaults after a poll sees it.

Development asset polls share a timestamp per watched path across enabled asset
types. The engine starts a sweep on the configured interval. With a worker pool,
one job samples an owned snapshot of paths and the owner applies completed
results on a later frame. Without a pool, or when submission fails, the owner
samples a bounded batch each frame. Owner-side reload handlers still confirm
changed stamps before reloading. Scene watches, explicit refreshes, and texture
upload validation continue to read current timestamps.

At the next frame boundary, the game thread polls completed requests without
waiting, verifies that their source timestamp and cache entry are still current,
and uploads a limited number of results before simulation/rendering. Newer
edits discard obsolete pixels before upload and coalesce into one fresh request
for that path. Queue pressure defers work; it never runs a rejected decode
inline. Successful installs notify material dependencies. Failed reads, invalid
payloads, oversized inputs/results, and failed uploads retain the old texture.
An unsuccessful source timestamp is attempted once until the file changes.

The background decoder supports PNG, JPEG, BMP, TGA, HDR/PIC, PSD, GIF, and
PNM/PPM/PGM images. Native compressed formats and other raylib-only formats use
their existing synchronous reload path. Fonts also retain synchronous reload.
These changes do not make scene loading, R3D model importing, or every asset
format asynchronous.

## Standalone managers and custom loops

An unconfigured manager retains its synchronous behavior. `assets.refresh`
remains an explicit synchronous operation: it drains and discards outstanding
texture requests, then loads changed textures/fonts before returning. Tools can
continue using it when a completed replacement is required immediately.

To use background replacements in a custom loop, borrow a pool explicitly:

```odin
assert(assets.configure_asset_jobs(&manager, pool))

// Every frame, before drawing with cached handles:
assets.pump_asset_jobs(&manager)
// At the desired file polling interval:
assets.refresh_background(&manager)
```

`configure_asset_jobs` accepts optional `Texture_Reload_Limits`. Start from
`assets.Default_Texture_Reload_Limits`; the defaults allow four requests, at
most 64 MiB of compressed input and 64 MiB of decoded output per request,
256 MiB of aggregate reserved input/output payload, two submissions per poll,
and one GPU upload attempt per frame. Each accepted request reserves its
snapshotted input length plus the complete decoded-output limit, so the byte
budget can admit fewer requests than the count limit. Reservations exclude
temporary native decoder scratch, allocator overhead, and GPU/driver storage;
they are not a total process-memory limit. File reads on workers cannot grow
beyond their snapshotted input reservation.

The manager owns stable request/group storage and native pixel results. The
pool remains caller-owned and must outlive those requests. Manager shutdown
waits for accepted jobs and frees their results before releasing cached GPU
resources. Detach with `assets.configure_asset_jobs(&manager, nil)` or shut down
the manager before destroying its pool. Reconfiguration also drains accepted
work and belongs outside a latency-sensitive update. The engine performs this
ordering for its owned manager and pool.

`assets.texture_reload_stats` reports current request/reservation counts and
completed/discarded installs for inspection. Normal asset memory estimates do
not include the native decoder's temporary scratch.

## 3D material replacements

Pass `worker_pool = game.worker_pool` to `r3d_bridge.init` to enable background
replacements of already-cached procedural materials and direct
albedo/normal/emission/ORM textures. First loads and a nil-pool renderer remain
synchronous. The same pool can serve the manager and renderer; each consumer
owns its requests and has its own upload limits.

Tools requiring immediate replacement can set
`Context.material_reload_synchronous = true` between draws while retaining the
pool for terrain/geometry. Background input uses regular files through
`core:os`; custom raylib file callbacks are not invoked on workers. Keep those
callback-dependent material replacements synchronous. Explicit `assets.refresh`
provides the corresponding synchronous manager operation.

Workers read bounded files through `rune:image_decode` and generate independent
procedural pixels. They never mutate the manager, renderer, or GPU. Old
materials remain installed while requests run or the queue is full. A request
must still match the current material fingerprint and all snapshotted source
timestamps before installation. Failed replacements retain the last working
material and are suppressed until another relevant change. The private decoder
supports more formats than some installed raylib builds; synchronous first-load
format support still follows the existing native loader.

Cached instance batches retry after admission failures and stale completions,
including when no material job was admitted. Terrain atlases follow successful
material installations, retaining their handles and pixels during pending or
failed replacements and across unrelated material edits. Control-map textures
carry a revision for each successful installation. The terrain bridge uses it
to publish packed control pixels and dependent surface-filtered detail batches
together, without rebuilding the ground mesh or collider.

The optional terrain `tint` image follows `hot_reload.terrains` alongside the
descriptor and heightmap. A successful tint edit rebuilds the whole terrain
and replaces unsaved height edits. A failed reload keeps the previous terrain
and watches for a repair. Save pending sculpt edits before changing the tint.
See [terrain reload and ownership](terrain.md#file-reload-and-ownership).

`draw_scene_ex` automatically calls `r3d_bridge.pump_material_jobs` before
material submission. It freezes which completions are eligible and permits at
most one material replacement per draw. Direct custom material loops call that
pump before beginning native submission. This prevents a worker finishing
mid-submission from causing old GPU resources to be freed later in the same
draw. These are count budgets, not hard elapsed-time guarantees for a large
upload or shader compilation.

The renderer admits two requests, limits each input file to 64 MiB and each
request's prepared outputs/workspace reservation to 256 MiB. Compressed input
and native decoder scratch can add temporary memory beyond retained output;
these limits are not a total process-memory estimate. Unused completed results
are reclaimed after two unrequested pump boundaries. Keep the borrowed pool and
manager alive through bridge shutdown, which joins and frees every request.

Separate-channel generated ORM, full models, skyboxes, fonts, and other
unsupported containers keep their existing synchronous paths. Procedural color
upload now transfers an independent image copy to R3D instead of encoding and
decoding a temporary PNG. R3D consumes that copy; private decoder pixels are
always freed through their own native allocator.

`Context.frame_stats` includes `material_reload_started`,
`material_reload_completed`, `material_reload_discarded`,
`material_reload_deferred`, `material_reload_pending`, and
`material_reload_upload_cpu_ms`. The last field measures owner-thread
construction/installation elapsed time; worker preparation is asynchronous.

## Material cache ownership

Per-material fingerprints include authored/preview data and watched dependency
generations. Unrelated edits preserve existing maps and shaders. The aggregate
revision remains useful for rebuilding instance/batch metadata. Generated ORM
textures are manager-owned and renderer materials hold explicit leases;
affected retired entries stay alive until the final lease is released. Renderer
materials must be destroyed before their manager. Merely comparing the material
data signature would miss texture/shader file edits and is insufficient.
Cache hits also compare the source manager: equal path, fingerprint, and revision
values from different managers do not establish that the GPU resource is current.

## Validation

The `rune/assets/texture_reload_test.odin` headless test covers input/reservation
bounds, isolated decode failure, and retry suppression. Its optional
`assets.texture_background_reload_keeps_old_pixels_discards_stale_and_drains`
test uses `RUNE_TEXTURE_RELOAD_GPU_TESTS=true` and `ODIN_TEST_THREADS=1`; it
requires a graphics context and checks actual pixels, queue pressure, stale
results, missing-file recovery, upload limits, synchronous compatibility, and
shutdown. These checks passed with the pinned October Odin toolchain, MSVC,
static raylib 6, GLFW/Win32, and OpenGL 3.3 on an NVIDIA GTX 1060. They do not
establish Linux GPU behavior or a speedup for a particular game.

`tools/material_reload_validation --runtime` checks selective reuse, own-source
edits, shader failure retention, sampler variants, and generated ORM lifetime.
`tools/material_async_validation --runtime` checks queued/full pools, stale
previews, corrupt PNG/JPEG payload recovery, RGB/RGBA sRGB uploads, pump limits,
shutdown draining, serial compatibility, and actual cached prop/terrain draws.
It checks queue-full/stale retry progress and exact atlas retention through a
corrupt image edit and repair. Both passed on the same Windows
configuration. The private decoder and headless asset tests also passed on
Ubuntu 26.04.1 WSL2 with the pinned October Odin compiler. Linux GPU checks were
not run because an isolated Xvfb display was unavailable.
