# Rune dependency pitfalls

The original baseline was verified on 2026-10-16 against Rune through `861a3d4`.
Recheck the current pin and implementation before applying them. Paths are
relative to the Rune checkout; existing source and maintained docs take priority
over this historical baseline.

## High DPI in standalone desktop UI

See `rune/ui/render.odin` and `docs/display.md` for Rune's side of the
standalone UI behavior.

- Rune enables `.WINDOW_HIGHDPI` for engine windows by default. A standalone
  `rune:ui` loop owns raylib startup and needs to set the flag before
  `rl.InitWindow`. In raylib 6's Windows/GLFW backend the flag enables the
  monitor scaling hint. The UI draw pass uses logical units for layout,
  pointer hits, and clipping on the default framebuffer. See
  [GLFW initialization](https://github.com/raysan5/raylib/blob/6.0/src/platforms/rcore_desktop_glfw.c#L1356-L1372)
  and [scissor setup](https://github.com/raysan5/raylib/blob/6.0/src/rcore.c#L1007-L1031).
- Raylib 6 forwards `SetWindowMinSize` to GLFW unchanged. Win32 and X11 apply
  that limit in client pixels. A UI that needs a logical minimum converts it
  using the content scale and updates it when the scale changes. See
  [raylib's window limits](https://github.com/raysan5/raylib/blob/6.0/src/platforms/rcore_desktop_glfw.c#L627-L637),
  [GLFW's Win32 sizing](https://github.com/raysan5/raylib/blob/6.0/src/external/glfw/src/win32_window.c#L1009-L1030),
  and [GLFW's X11 sizing](https://github.com/raysan5/raylib/blob/6.0/src/external/glfw/src/x11_window.c#L251-L294).

Standalone Rune UI testing on 2026-12-09 used pinned Odin `84bc3fc` and static
raylib 6/GLFW. At 175% scaling on Windows AMD64, a `960x610` logical startup
size produced a `1680x1067` physical client area with `.WINDOW_HIGHDPI` and
`960x610` without it. Both windows reported per-monitor v2 DPI awareness. With
the flag enabled, the `720x400` logical minimum gave a `1260x700` physical
minimum. Window-targeted mouse and pixel checks covered pointer interaction,
scrolling, and clipping.

On Ubuntu 24.04.3 under WSL2, the same logical sizes produced a `1200x762`
initial window and a `900x500` minimum in `WM_NORMAL_HINTS`. The isolated Xvfb
display used software GLX and `Xft.dpi: 120` (125% scaling).

## High DPI and Camera2D

Relevant files: `rune/render/camera.odin`, `rune/render/render.odin`,
`rune/gizmos/gizmos.odin`, `docs/display.md`,
`tools/particle_validation/main.odin`.

- Raw raylib 6 `BeginMode2D` resets the modelview and applies only the camera
  matrix, losing `BeginDrawing`'s screen scale. `EndMode2D` restores that scale
  on the default framebuffer. This can split world drawing from logical overlays
  and mouse coordinates at non-unit DPI.
- Rune already provides `render.begin_camera_2d(camera)`: save the current
  screen modelview, enter raylib camera mode, then compose `screen * camera`.
  The built-in renderer and 2D gizmos use it. Custom drawing should call the
  helper from screen space, outside another camera mode, and pair it with
  `rl.EndMode2D()`.
- A render texture begins with an identity modelview and texture-pixel
  projection. The helper preserves those units. Unconditionally adding monitor
  DPI to every camera path would break offscreen rendering.
- Use `GetScreenWidth/Height` and logical mouse positions for screen-space
  layout/picking; use `GetRenderWidth/Height` for physical framebuffer targets.
  Do not multiply already logical mouse coordinates by DPI without examining
  the conversion being performed.
- The claimed 5.5-to-6.0 move of screen scaling from `BeginMode2D` to `EndMode2D`
  was false: [5.5](https://github.com/raysan5/raylib/blob/5.5/src/rcore.c#L1003-L1021)
  already used the same begin/end logic as
  [6.0](https://github.com/raysan5/raylib/blob/6.0/src/rcore.c#L942-L960).

Verification: record actual screen size, framebuffer size, DPI, and backend.
`WINDOW_HIGHDPI` alone does not establish a non-unit scale. At 125% Linux/X11,
raw camera drawing and picking failed while Rune's helper passed; Rune's
particle/gizmo and offscreen runtime checks passed too. The existing particle
validator requires `--runtime` and can also pass at 100%, so check the measured
condition. Compare visible pixels and inverse camera picking with a translated,
rotated, zoomed camera. The world-coordinate error is not generally just
`world / scale` when the camera has an offset or target.

The recorded fractional run used Ubuntu 24.04 under WSL2, an isolated Xvfb/X11
display with `Xft.dpi: 120`, and Mesa llvmpipe software rendering. The focused
probe measured screen `640x480`, framebuffer `800x600`, and DPI `1.25` on both
axes. This does not establish native Wayland or physical desktop GPU coverage.
On a display already configured for the scale being tested, the maintained
particle/gizmo/offscreen checks can be built and run from the checkout with:

```sh
mkdir -p build
sh tools/odin.sh build tools/particle_validation -collection:rune=rune \
    -collection:r3d=third_party/r3d-odin -out:build/particle_validation
./build/particle_validation --runtime
```

This validator does not by itself distinguish raw raylib from Rune or exercise
mouse picking; add the focused comparison when those are the reported symptoms.

## Shared raylib and window modes

Relevant files: `rune/core/window*.odin`, `rune/core/core.odin`,
`tools/window_validation/main.odin`, `tools/validate.sh`, `tools/validate.bat`,
`docs/display.md`.

- The pinned static raylib exposed GLFW symbols that its shared library hid.
  A static build passing does not establish shared-library compatibility.
  Inspect the actual vendor `RAYLIB_SHARED` default rather than assuming it.
- Rune window handling uses exported raylib APIs and bounded platform-specific
  Win32/X11 queries. Avoid direct calls into raylib's private GLFW instance or
  linking another GLFW copy to operate on its state. Treat native handles
  according to the backend's documented type.
- `rune.shutdown` restores a visible, unlocked cursor through raylib before
  hiding or destroying its window, and resets the tracked cursor state directly
  so console ownership cannot restore capture during teardown. Keep normal
  shutdown in the cleanup path when investigating pointer reports; forced
  process termination does not run it. Check `rune/core/cursor.odin` and the
  shutdown ordering in `rune/core/core.odin`. Do not compensate with system
  pointer settings or Win32 `ShowCursor` counter loops.
  Run `./build/window_validation.exe --cursor-shutdown-runtime` after building
  the validator; `--runtime` includes it too. All seven native Windows/GLFW
  cases passed on 2026-10-25, covering windowed visible/hidden/captured/raw
  capture/console ownership and borderless/fullscreen capture. The fixture waits
  up to 30 seconds for actual foreground ownership, which Windows can deny.
  A transparent remote-desktop cursor may retain `CURSOR_SHOWING`, so the test
  also checks its handle changed. Initial confinement is asserted only in
  windowed capture cases; borderless/fullscreen bounds may already equal the
  desktop. All modes must restore the original desktop bounds on shutdown.
  Post-destruction cursor assertions observe global desktop state after the
  test window relinquishes ownership. If they fail, inspect the native query's
  return value, flags, handle, clip bounds, and foreground owner separately;
  failure in the visible baseline alone does not establish a capture-release bug.
- Window-mode fixes must retain ordinary borderless behavior, fullscreen,
  restored geometry/maximization, DPI, and frame pacing. Native resize and window
  decoration callbacks can lag a request; cached dimensions may be stale.
- Custom engine loops should call `rune.begin_frame`, which processes pending
  window state. Follow the current display docs instead of copying old GLFW
  workarounds.
- Startup creates a hidden native window through initial sizing and mode setup.
  `rune.init(path, defer_window_show = true)` and
  `rune.init_project(defer_window_show = true)` keep it hidden through game asset
  and preference loading; false remains the default and reveals before return
  unless project `window.hidden` is true.
  Built-in scene/callback loops reveal after the first completed `EndDrawing`;
  custom loops call `rune.show_window(&game)` after their first full
  `EndDrawing`. Its later calls do nothing, preserving an intentionally hidden
  window. It also respects persistent hiding. Win32 exclusive fullscreen forces
  visibility, so that startup mode is queued until reveal while windowed/borderless
  changes apply during deferred startup. Use
  `rune.window_mode(&game)` for the queued request and the no-argument query for
  native state. `tools/window_validation --deferred-startup-runtime` covers the
  lifecycle; inspect visible startup separately on the affected desktop.
- Project `window.hidden: true` keeps both engine-owned loops hidden.
  `rune.set_window_hidden` and `window hidden` / `window show` change runtime
  visibility. Mode changes while persistently hidden are queued. Hiding an
  exclusive-fullscreen window leaves native fullscreen and retains the requested
  mode for reveal: GLFW ignores a direct fullscreen hide, even though raylib sets
  its cached hidden flag. Inspect native visibility in addition to `hidden`, and
  distinguish `window_metrics(&game).mode` from its `requested_mode`.
- In the pinned raylib 6 backend, `RestoreWindow` acts only on resizable windows.
  Rune's explicit show temporarily enables resizing for restoration and then
  restores the original setting; see `rune/core/window.odin`. On 2026-10-25,
  combined hidden/deferred-startup checks passed with static and shared raylib
  on Windows/GLFW at 100% scaling (NVIDIA RTX 5070, OpenGL 3.3, pinned October
  Odin/MSVC). They checked both cached `IsWindowMinimized` and native `IsIconic`
  after explicit show, retained resizable/always-run settings, and native-hidden
  startup of the next engine. This does not establish minimized restoration on
  other desktop backends.
- Closing while still minimized, including while hidden, retains raylib's
  minimized flag across `CloseWindow`. A subsequent engine in the same process
  can replay minimization and expose the startup surface. This remains a pinned
  backend limitation: a native restore can map/focus the window, so shutdown
  does not attempt it solely to clear retained state. Prefer hidden automation
  over minimization, or explicitly `window show` before shutdown/reinitialization
  to restore a minimized window. Separate process-per-run launches do not
  inherit this state. Check `rune/core/core.odin`, `rune/core/window.odin`, and
  `tools/window_validation/main.odin` when changing this lifecycle.
- Console capture reads the drawn framebuffer before presentation and rejects
  hidden windows at command acceptance and execution with
  `data.error: "capture_window_hidden"`. Failures must finish transport/batch
  replies and leave no PNG. A visible flag does not guarantee settled buffers:
  `tools/window_validation/main.odin` allows multiple frames for readback after
  mode changes. Do not infer a compositor or driver failure from a deliberate
  hidden-capture rejection, or promise capture readiness after exactly one frame.
- Hidden does not mean headless or physically input-isolated. The graphics
  context still needs a display backend, and Rune continues gamepad sampling.
  Hidden/occluded swap pacing may differ; fixed paused simulation delta does not
  make frame callbacks or wall-time-driven game logic deterministic.

Use the shared window validator link check and relevant runtime transitions.
Distinguish WSLg/X11 software-rendering coverage from native Wayland, desktop
GPU drivers, or other untested backends.

## Clay dropdown clipping and native archives

Relevant files: `rune/ui/dropdown.odin`, `rune/ui/dropdown_test.odin`,
`rune/ui/render.odin`, `third_party/clay/README.rune.md`,
`third_party/clay/clay.h`, `third_party/clay/clay-odin/clay.odin`.

- The floating dropdown intentionally escapes the enclosing menu's scroll clip
  and uses its own viewport. Options visible outside the ancestor clip should
  remain clickable. The nested dropdown test asserts this behavior; its failure
  messages do not mean that inheriting the menu clip is desirable.
- The upstream Linux archive contained two `clay.o` members. The linker selected
  an older implementation that ignored `clipTo = None`, even though the committed
  header and binding supported it. Rebuilding from that header corrected both
  rendering and pointer hits. Rune now ships the rebuilt archive.
- Compare the platform artifact actually selected by the binding, its ABI,
  archive membership (`ar t`), and symbol index/definitions (`nm`). If needed,
  inspect the implementation selected in the linked executable.
- The pinned upstream header allocates only ten persistent scroll-container
  entries. Every clip, including a single-line text input, uses one. Rune's
  header patch bounds this storage by `maxElementCount`; `Clay_MinMemorySize`
  includes it through the same initializer. A header-only edit does not update
  an already linked native artifact. Rebuild the relevant artifact from the
  patched header, then run the many-field inspector regression in
  `rune/ui/scroll_nested_test.odin` and the serial UI suite. The patched Windows
  object built with MSVC 19.51 passed all 30 serial headless UI tests on
  2026-10-18 before publication. The Linux AMD64 archive built with Zig 0.15.2 /
  Clang 20.1.2 and GNU ar 2.42 passed all 30 serial UI tests in Ubuntu WSL against
  both the staged and published copies with pinned Odin
  `dev-2026-10-nightly:84bc3fc` on the same date. See the native artifact notes
  for exact compilation flags, runtime limits, and remaining platforms.
- Build a fresh archive in a unique scratch directory; updating a malformed
  archive in place can preserve duplicate members. Follow the staged
  build/test/publish recipe in `third_party/clay/README.rune.md`. Keep the
  header, binding, and native implementation consistent.

Run the UI suite serially on the affected platform. A correctly applied
`ODIN_TEST_NAMES=ui.test_name` filter should select one test; a trailing comma
does not imply that all tests should run. Check the runner output before calling
a run isolated or attributing a failure to concurrency.

## Audio device availability and ownership

Relevant files: `rune/audio/audio.odin`, `rune/audio/preload.odin`,
`tools/mixer_validation/main.odin`, `tools/audio_stop_validation/`,
`docs/audio-mixer.md`.

- Repeated raw `InitAudioDevice` calls can trigger native backend failures.
  Rune checks `IsAudioDeviceReady()` before initializing and records
  `owns_device` only when Rune opened a device successfully.
- Shutdown releases Rune-owned sounds, aliases, and streams before closing the
  device, and closes it only when Rune owns it. An externally initialized device
  must remain open. Borrowers must be destroyed before the owner: this ownership
  flag is not reference counting.
- Check both already-initialized/external ownership and Rune-owned lifecycle
  cases. `available` or `IsAudioDeviceReady()` does not prove audible playback.
  A PulseAudio assertion alone does not prove a permanent daemon failure or
  justify changing stop/playback semantics.

Use the mixer ownership regression and audio runtime validators as appropriate;
record whether an actual playback backend was available.

## Local-light rectangles at viewport edges

On 2026-10-27, pinned R3D `86303391c92e32418181a8133848a15ba02f060d`
reproduced rectangular direct-light cutoffs during small camera turns on Windows
AMD64/GLFW/OpenGL 3.3 with an RTX 5070. This remained with shadows and screen
effects disabled. Projecting an influence AABB's eight corners is not conservative
when it crosses the camera near/eye plane. Rune's owned native
`third_party/r3d-shadows/light-scissor.patch` retains the whole target for those
bounds and rounds wholly front-facing rectangles outward. Rebuild the native
objects through `tools/build_r3d_shadows.bat` or `.sh`; editing Odin or the patch
alone does not update an already linked game. Use
`tools/light_scissor_validation` for headless native bounds checks and its
`--runtime` hidden receiver/edge/camera-turn regression. See the native README
for exact validation coverage; a Windows run does not establish Linux behavior.

## Native ambient effects

`third_party/r3d-shadows/ambient-effects.patch` skips zero-contribution SSAO
taps and shares half-resolution geometry inputs across SSAO, SSIL, and SSGI.
Rebuild the shader and draw objects together with `tools/build_r3d_shadows.bat`
or `.sh`. The helpers apply the recorded patch sequence to the pinned source;
see `third_party/r3d-shadows/README.md` for inputs and platform targets.

Use `tools/post_processing_validation --runtime` for separate and combined
effect paths, `tools/ssao_contact_probe` in `stable` mode for contact shading,
and `tools/ssao_upsample_probe` for distant unoccluded surfaces. On 2026-11-23,
these passed with pinned Odin `84bc3fc`, Windows AMD64/MSVC, GLFW/Win32,
RTX 5070 and OpenGL 3.3. The complete contact fixture covered 18 combinations
of geometry, viewport and effect. Both platform objects rebuilt with Zig
0.15.2; these runtime checks cover Windows.

## Native asset import and decoder boundaries

On 2026-11-02, a no-UV OBJ with +X normals and a runtime -90 degree Y rotation
reproduced black point-lit surfaces on Windows AMD64/MSVC, Odin `84bc3fc`,
OpenGL 3.3 and an NVIDIA RTX 3090 at R3D pin
`86303391c92e32418181a8133848a15ba02f060d`. GPU diagnostic surface shaders
confirmed that the world normal and front-facing flag were correct; the
importer's +X fallback tangent was parallel to the normal. Normalizing their
cross product produced an undefined bitangent, poisoning neutral normal-map
shading. A model with the same rotation baked into its geometry did not expose
that degenerate fallback. Do not infer a normal-matrix sign bug from that
comparison alone. The bridge's `importer_tangents.odin` repairs only degenerate
packed frames and missing handedness through existing mesh APIs, then releases
temporary retained CPU data. Use its package tests and
`tools/imported_tangent_validation --runtime`; raw native model imports bypass
the repair. Its eight GPU cases, the two focused tangent package tests, and the
rebuilt game's rear-wall visual check passed on that Windows setup. Linux GPU
behavior remains unverified.

Rune's importer pins are recorded in `third_party/r3d-importer/sources.json`;
the wrapper and ownership boundary are in `rune/r3d_bridge/importer.odin`.
`LoadModelFromImporter` converts the imported scene into meshes, skeleton
textures, and material textures, using GPU calls and shared R3D scratch. Keep
that conversion on the graphics owner. Pinned R3D's texture importer already
starts decode workers before owner-thread uploads; a blocking top-level loader
does not imply that its internals are serial or globally reentrant.

### Model sidecar slots after Assimp material processing

Sidecar `materials` and `ModelRenderer.materials` keys address the returned
import slots. Sidecar `meshes` keys address individual imported meshes.
Inspect `materialCount` and `meshMaterials` after `r3d_bridge.import_model`.
The pinned R3D importer enables `aiProcess_RemoveRedundantMaterials`; Rune's
`third_party/r3d-importer/fbx-pivots.patch` retains that setting. The pinned
Assimp pass discards unused materials, merges matching material hashes, and
rewrites mesh material indices. Its material hash excludes names. See the
[R3D baseline flags](https://github.com/Bigfoot71/r3d/blob/86303391c92e32418181a8133848a15ba02f060d/src/r3d_importer.c#L21),
[Assimp remapping](https://github.com/assimp/assimp/blob/cf7b652190827878a4726709f0998ce170e55ce8/code/PostProcessing/RemoveRedundantMaterials.cpp#L114),
and [hashing rules](https://github.com/assimp/assimp/blob/cf7b652190827878a4726709f0998ce170e55ce8/code/Material/MaterialSystem.cpp#L526).

On 2026-12-01 at Rune `470045c` with local renderer changes, a hidden
GLFW/Win32 probe using Odin `84bc3fc`, MSVC, static raylib 6/R3D, OpenGL 3.3,
and an RTX 5070 imported five GLB meshes with four equivalent named
materials and one alpha-blended material. It returned two slots and
`meshMaterials = [0,0,0,0,1]`. Distinct roughness factors produced five
slots with identity mapping. Rendered pixels confirmed that slot 0 painted
the first four meshes, that slot 4 was silently ignored, and that updating the
sidecar to slot 1 painted the fifth on the next draw. This covers the ordinary
Windows bridge draw and sidecar refresh.

The renderer resolves mesh defaults below explicit component overrides, using
the original imported slot mapping for component slot overrides. Ordinary,
animated, and instanced draws use the same resolver. Mesh-specific materials
use temporary draw arrays while the cached model retains its native arrays.
`R3D_UnloadModel` frees the native material and mesh-slot arrays even with its
material-resource unload flag disabled. The publisher follows both binding
maps in `rune_publish/content.odin`.
See `docs/components.md`, `rune/assets/model_materials.odin`, and the
[pinned model unload](https://github.com/Bigfoot71/r3d/blob/86303391c92e32418181a8133848a15ba02f060d/src/r3d_model.c#L139).

On 2026-12-01, `static_mesh_material_validation --runtime` verified distinct
mesh-default pixels within a merged slot, explicit component precedence,
sidecar load and deletion, mesh-only edits to warm instanced batches, and
native arrays through model reload. It passed on the Windows setup above and
Ubuntu 24.04.2 WSL2 under Xvfb with Mesa 25.2.8 llvmpipe and OpenGL 4.5.
Windows `model_animation_validation --runtime` also passed with a mesh sidecar
on the skinned arm fixture. The Linux graphics run used software rendering.

### Import and decoder concurrency

At the pinned Assimp revision, its C interface uses a shared `gLastErrorString`
for import failures and error retrieval. Independent property stores in Rune's
FBX patch do not isolate that state. A proposed background import lane must
cover all competing C import/error entrypoints, including synchronous model and
animation calls, or use a native API with per-import error ownership. See
[pinned Assimp.cpp](https://github.com/assimp/assimp/blob/cf7b652190827878a4726709f0998ce170e55ce8/code/Common/Assimp.cpp#L95).

The pinned raylib texture module defines `STBI_NO_THREAD_LOCALS`; its image
decoder error/settings state cannot be assumed private to a worker. See
[pinned rtextures.c](https://github.com/raysan5/raylib/blob/c1ab645ca298a2801097931d1079b10ff7eb9df8/src/rtextures.c#L143).
On 2026-10-28, Windows AMD64/MSVC artifact inspection found TLS state in Odin's
standalone stb image archive and ordinary global state in static raylib. Actual
MSVC link maps for a mixed-import probe and `tools/terrain_validation` resolved
the `stbi_*` image calls to raylib's `rtextures.obj`. Importing
`vendor:stb/image` therefore did not isolate decoding on that toolchain. Audit
the final native symbol providers, compile flags, callbacks, and error paths
before adding concurrent decode; a private symbol-prefixed decoder is one
possible integration boundary. Linux symbol resolution and concurrent failure
behavior were not validated by those Windows link checks.

Raylib file/log callbacks and directory-path scratch also have shared native
state. A Rune-only decoder lock does not automatically cover R3D's internal
workers. Treat these as source/artifact constraints, not a reproduced runtime
race. Rune's background path now uses `rune:image_decode` and
`third_party/rune-image`: pinned STB 2.30 with internal decoder symbols and
request-local copied errors. In addition to its failure pointer, the private
build makes STB's mutable unknown-PNG-chunk message buffer thread-local. Both
COFF/ELF archives are audited for private symbol providers and TLS; concurrent
valid/malformed decode and pixel/format tests passed on Windows AMD64 and
Ubuntu 26.04.1 WSL2 with pinned Odin `84bc3fc`. This does not make legacy
raylib/R3D decode calls or Assimp imports safe on arbitrary workers. Keep cache
publication and graphics calls on the owner. See the decoder README for pins,
TLS patch, rebuild/audit commands, allocator ownership, and validation limits.

## Skeletal pose worker boundary

At R3D pin `86303391c92e32418181a8133848a15ba02f060d`, the inspected call graph
of `R3D_ComputeAnimationLocalPose` and `R3D_ComputeAnimationModelPose` reads the
player's animation library/skeleton and writes its own pose arrays. Channel
interpolation and hierarchy accumulation use stack temporaries, with no shared
scratch, allocation, callbacks or graphics calls. See pinned
[r3d_animation_player.c](https://github.com/Bigfoot71/r3d/blob/86303391c92e32418181a8133848a15ba02f060d/src/r3d_animation_player.c#L225)
and [common/r3d_anim.c](https://github.com/Bigfoot71/r3d/blob/86303391c92e32418181a8133848a15ba02f060d/src/common/r3d_anim.c#L121).
This is a narrow boundary: player loading/unloading and
`R3D_UploadAnimationPose` touch GL; animation-time advancement can invoke native
callbacks. `R3D_UpdateAnimationPlayer` combines CPU work with upload and must
not replace the CPU-only pose evaluator in a worker.

The native model-pose loop assumes parent-first bone indices. Assimp can return
child-first indices: a newly frozen imported pose can therefore be distorted,
while continuous playback appears to converge after several evaluations.
Rune's `animation_hierarchy.odin` caches a validated parent-first order per
player and accumulates the current local pose in that order; skin indices and
clip channels stay unchanged. `animation_hierarchy_test.odin` covers an unordered
chain, stable repeated evaluation, native matrix conventions, and invalid rigs.
The production worker path uses this order; direct native calls still retain
the native ordering assumption.

Rune completes resource reloads before collecting independent player work,
keeps model/library/player resources alive through the synchronous batch, and
uploads and publishes the evaluated player cache only after the barrier. A model
or clip reload releases all referencing players before its old skeleton/library.
Review this ordering when
changing `rune/r3d_bridge/animation.odin`, `load_model`, or native dependencies;
matching source pins alone do not prove a bundled binary's concurrent behavior.
See `docs/model-animation.md` for the public ownership contract.

On 2026-10-28, `tools/animation_worker_benchmark` exercised the checked-in native
archives on Windows AMD64/MSVC and Linux AMD64 under WSL2 with the pinned Odin
compiler. Its gated probe verified distinct non-owner thread IDs, overlapping
native CPU pose evaluation, and exact serial/parallel poses. It creates no
graphics context and excludes import, skin upload, and drawing; those paths need
their separate runtime checks. The tool's README describes workload and timing
limits, including dispatch overhead on small batches.
The bridge's runtime worker suite also passed native GPU readbacks and ordinary
draws on Windows AMD64/GLFW Win32 with MSVC, static raylib 6/R3D, GTX 1060 and
OpenGL 3.3; see `docs/model-animation.md`. Linux GPU behavior remains unverified.

## Terrain height edits and collision seams

`rune/assets/terrains.odin` loads a complete replacement on successful file
reload. `ecs.update_terrain_region` changes World-owned samples with per-chunk
render revisions. `rune/r3d_bridge/terrain.odin` checks those revisions against
each bridge context's installed meshes. The World keeps pending sample bounds
until `ecs.commit_terrain_region` succeeds. Both a commit with pending edits and
a source replacement build one native collision mesh, even if collision is
disabled. Decorative details use committed heights. Transforms and independent
material or control-map reloads reuse the ground meshes. See `docs/terrain.md`
for the current API contracts.

Adjacent render chunks share border vertices. `rune/terrain/terrain.odin`
derives vertex normals from samples one step away on either axis, and
`rune/r3d_bridge/terrain_jobs.odin` uses them for chunk vertices and tangents.
Exercise interior, seam, and corner edits, including changes one sample from a
seam. Check that unaffected chunks retain their GPU handles. A bridge context
that skips drawing and terrain preparation can miss revisions. Compare its
next draw against current samples after multiple edits and after a commit.
Height and slope also affect detail placement in `rune/terrain/details.odin`.

The [Odin `dev-2026-10` Windows AMD64 release](https://github.com/odin-lang/Odin/releases/tag/dev-2026-10)
ships Box3D bindings, C source, and a static library under `vendor/box3d`. Check
the release archive against `toolchain.json` when comparing vendor source. Its
Box3D files differ from the tagged Git tree. `b3Shape_SetMesh` swaps a complete
immutable mesh. `b3CreateMesh` copies inputs and builds the full tree and edge
metadata, so reusing Rune's input arrays leaves that work on the commit path.
The bundled height-field API also builds complete data, quantizes heights, and
has no regional setter. Relevant vendor files are `src/include/box3d/collision.h`
and `types.h`, plus `src/src/shape.c`, `mesh.c`, and `height_field.c` under
`vendor/box3d`. Box3D identifies shared edges within each mesh. A native check
with the pinned Windows static library marked the common edge of two coplanar
triangles in one indexed mesh. The same triangles in separate shapes on one
static body had no shared-edge flags. Test character and rigid-body traversal
across seams before changing the one-mesh collision layout.

For scale comparisons, hold sample spacing, edit footprint, and chunk size
constant. In the full file-reload baseline at Rune `537f090` on 2026-11-14, a
49-sample `.r16` edit inside one 64-cell chunk replaced 4, 16, and 64 GPU chunks
on 129², 257², and 513² grids.
The next unchanged draw built zero chunks, and native raycasts matched sampled
heights after reload. In the three-render-worker run, median `ecs.sync_terrains`
elapsed time over five edits per size was about 6, 25, and 111 ms. This was an
optimized Odin `84bc3fc` build with MSVC on Windows AMD64, static raylib 6/R3D,
GLFW/Win32, a Ryzen 5900X, and an RTX 5070 with OpenGL 3.3. Stage timings exclude
file writes, normal drawing and presentation, and GPU completion. Measure asset
reload, ECS sync, native query/shape installation, and render prep/upload
separately. For runtime edits, measure patch, draw preparation, and collision
commit separately. Use `tools/terrain_validation --runtime-jobs` for reload
retention and GPU correctness. These checks cover Windows.

On the same Windows setup, `tools/terrain_validation --region-benchmark` with
`-o:speed` rebuilt one of the 4, 16, or 64 GPU chunks for each corresponding
grid size. Across five edits per size, patch medians were 0.003 ms and bridge
preparation medians were 0.438, 0.477, and 0.440 ms, including upload calls.
Full collision commits took 6.031, 27.142, and 119.882 ms. The fixture had no
decorative details. CPU timings exclude ordinary drawing, presentation, GPU
completion, and native body installation on a subsequent query or physics sync.

### Terrain layer weights and painted details

For 1–16 layers, check the map count in `schemas/terrain.schema.json` and
`rune/terrain/layers.odin`. Painted terrains need one RGBA map per four
layers, rounded up. In `rune/r3d_bridge/terrain_layer_set.odin`, the CPU
keeps each map contiguous in descriptor order. The GPU starts with up to
two columns and two rows. Thin rectangular mips can become a single strip.
For edge bleed, compare `control_level` in
`rune/r3d_bridge/terrain_control_mips.odin` and `terrain_layers.glsl`.
Check the per-level half-texel clamp and the last usable mip. Compare CPU
queries against level zero. Distant pixels blend adjacent levels while
detail placement keeps the original weights.

The native limit in `third_party/r3d-shadows/r3d_config.h` is four custom
samplers. The terrain shader uses two material atlases, one parameter texture
and one control texture. Material atlas groups change from four to eight
slots above eight layers. Check the renderer width limit if a 1024-pixel
material looks softer on a larger terrain palette. See `docs/terrain.md`
and the GPU checks in `tools/terrain_validation/layers.odin`.

`rune/terrain/layers.odin` validates surface tags and per-layer weight sources.
The default source keeps the legacy paint-or-bands behavior. `paint_and_bands`
limits a painted layer to its bands. `bands` allows an unpainted automatic
layer to contribute alongside painted layers. For weight parity, compare
`rune/terrain/layer_weights.odin` and `rune/r3d_bridge/terrain_layers.glsl`.
Both interpolate the vertex normals decoded from R3D's signed normalized
8-bit attributes before evaluating layer slope. The separate detail slope
filter in `rune/terrain/details.odin` uses a triangle face normal. R3D's packing
rounds each clamped component times 127 before upload. See
[`src/r3d_pack.c` at Rune's R3D pin](https://github.com/Bigfoot71/r3d/blob/86303391c92e32418181a8133848a15ba02f060d/src/r3d_pack.c#L39).

The terrain asset watcher tracks the descriptor, heightmap and optional
tint image. Tint changes rebuild terrain vertices. Inspect the linear RGB8
conversion in `rune/terrain/tint.odin` for color mismatches. Check tint-only
failure and repair with `rune/assets/terrain_tint_test.odin`. A control
image goes through the texture reload path and advances its installed texture
revision only on success. The bridge resizes control groups with nearest
sampling to a common size capped at 2048 pixels per side. Its CPU query and
filtered details use the same packed RGBA data that the shader samples at
level zero. Preserve alpha, authored multipliers, normalized
contributions and the all-zero layer-0 fallback in tests.

Test paint-only reloads independently of descriptor and heightmap reloads.
Verify that they update surface-filtered details from committed heights with
ground mesh, unfiltered detail and collision reuse. Corrupt input should leave
the installed paint and filtered scatter available. See `docs/terrain.md`
for the authoring and query contracts.

## R3D preparation and apparently dirty submodules

Relevant files: `third_party/r3d-compat/README.md`,
`third_party/r3d-compat/bindings.patch`, `third_party/r3d-compat/files.blobs`,
`tools/prepare_r3d.sh`, `tools/prepare_r3d.bat`.

Rune keeps the official upstream submodule pin and applies a parent-owned
compatibility patch locally. That expected submodule diff is reproducible from
already tracked Rune files. Inspect its provenance before resetting it or
creating a submodule commit and changing the gitlink.

The preparation helper validates the exact pin and canonical tracked diff,
rejecting unrelated tracked or untracked changes. `--check` accepts pristine or
already prepared input without applying the patch; passing it alone does not
make pristine input ready for manual builds. Run actual preparation when needed.

## False color after grading

When a saturated blue picks up red, compare the same view with contrast and
saturation set to 1. Check the embedded output shader before changing materials.
On Intel Arc graphics under Windows AMD64/OpenGL, a blue background at contrast
1.1 and saturation 2 produced RGB (173, 173, 255) when the sRGB power received
negative inputs. The fix in `third_party/r3d-shadows/output-color.patch` clips
negative channels after grading. Rebuild both shader objects with
`tools/build_r3d_shadows.bat --target All` and the pinned dependencies listed
in `third_party/r3d-shadows/README.md`, then relink applications. The
`tools/post_processing_validation --runtime` primary-color and black checks
passed on that Windows setup. Linux was cross-compiled only.

## Shader portability

For missing distortion, compare the same frozen view in `.Used_Uniforms`
and `.Full_Uniforms` modes. The latter accepts every volume in every tile.
Check the final copy separately by clearing `color_only_presentation`.
At native scale with FXAA last, enabling this option can bypass the
intermediate scene image. Compare the same input with and without FINAL
effects. The shader preserves RGB16F rounding before window conversion.
`tools/post_processing_validation --runtime` compares both paths on a
tilted block. Its Intel Arc Windows pixel results and the cross-compiled
Linux coverage are documented in `third_party/r3d-shadows/README.md`.

If CPU time spikes during transparent draws, time light-block updates
separately from GPU work. Reallocating storage even once per pass can
stall submission on Intel Arc. `third_party/r3d-shadows/forward-lights.patch`
updates existing storage and compares adjacent light blocks within one pass.
For missing decal or shadow detail, check the indexed write masks in
`optional-geometry-normal.patch` against both target lists. The deferred
shader needs geometric normals for directional shadow taps.

For shading differences on meshes without maps, compare the built-in geometry
path with explicit fallback textures. The pinned normal has red and green
channels of 127/255. For directional light differences, check the batch limit,
the reset to single-light mode, and the first draw's LightBlock binding.
The linear attachment tests in `tools/post_processing_validation` account for
RGB16F rounding differences between per-light and grouped additive blending.

Inspect the driver log for every requested surface variant. On Windows AMD64
with Intel Arc and GLSL 3.30, the reserved identifier `filter` failed in
geometry and both shadow passes. The pinned R3D loader still returned a handle
because its stack-exit macro broke out of an inner loop. Rune's
`third_party/r3d-shadows/shader-portability.patch` returns failure after one
stack pop. Run `tools/material_shader_validation --runtime` to check recovery.
The expected undeclared-input diagnostic must leave the previous pixels and
material intact. This check passed on that driver. Linux was cross-compiled.

For divergent edges, compute gradients before per-pixel branches or discards.
Use explicit level zero for single-level depth and normal textures. Check
`pow` bases, coincident or reversed `smoothstep` limits and zero-length axes
even after a successful compile. See `third_party/r3d-shadows/README.md` for
patch order and validation coverage.

## Full-resolution bloom

`third_party/r3d-shadows/bloom-resolution.patch` keeps the existing half-size
mip chain and reconstructs the finest bloom at scene resolution. The target
module retains the layout that the bundled core and utility objects read.
Rebuild the draw and target objects together and use
`tools/post_processing_validation --runtime` to compare fine halo stability
and coarse halo width after a resize.

## Filtered depth and repeated rendered sweeps

For discrepancies between visible geometry, console picks and auxiliary
depth, check the active camera's resolved clip planes. A standalone
`render_scene_depth` takes `near` and `far` separately from the raylib camera.
Check both projections and a camera switch with different ranges against
`docs/filtered-depth.md` and `rune/r3d_bridge/camera.odin`.
Distinguish the bridge's grid and collider overlays from the scene-loop
F3 and navmesh gizmos. The latter call raylib's `BeginMode3D` in
`rune/gizmos/gizmos.odin` with global clip distances. Keep window depth
available when checking their occlusion against scene geometry.

Use `scene_sphere_cast_batch` for related finite-width queries against one
unchanged World. It shares traversal and composed transforms and rejects world
bounds before inverse transforms/triangle BVHs. Preserve sphere widths, initial
overlaps, hierarchy edits and render-only geometry when measuring alternatives;
turning an effect off does not necessarily stop a game's independent queries.
See `rune/r3d_bridge/scene_query.md` and `rune/render/sphere_cast_3d_test.odin`.

Filtered depth uses the owned `third_party/r3d-shadows/depth-only.patch`, applied
after the foreground-view patch. Rebuild both native targets after changing it;
Odin-only edits do not update linked objects. The depth-only shaders retain
cutouts, deformation and alpha-prepass coverage, exclude unlit/ordinary alpha
surfaces, and skip color/lighting/post stages. Normal CPU occlusion cannot be
reused because excluded objects can reveal previously hidden architecture.

Scene GPU timestamps include auxiliary depth and the main view through the
final scene draw or blit. They can contain GPU idle gaps while CPU submissions
arrive. Earlier overlay views, game UI and the window buffer swap fall outside
this interval. Compare CPU render and filtered-depth timings alongside it.
See `docs/filtered-depth.md` for the current ownership and sampling contracts.

On 2026-10-31, `tools/filtered_depth_validation` and
`tools/foreground_view_validation --runtime` passed on Windows AMD64/MSVC,
Odin `84bc3fc`, static raylib 6, GLFW/Win32, OpenGL 3.3 and an RTX 5070 with
R3D pin `86303391c92e32418181a8133848a15ba02f060d`. Coverage includes rear-wall
depth, sampler restoration, alpha/prepass membership, cutouts, vertex animation,
perspective/orthographic linearization, resize/cleanup, foreground SSAO, HDR and
light-state isolation. Linux objects were cross-compiled; Linux GPU behavior
remains unverified.
