# R3D shadows and post-processing patches

This is an altered build of R3D's native light, shader, draw, and target modules. The exact
changes are in [stable-projection.patch](stable-projection.patch),
[light-scissor.patch](light-scissor.patch),
[receiver-plane.patch](receiver-plane.patch),
[ssao-reconstruction.patch](ssao-reconstruction.patch),
[pre-transparency.patch](pre-transparency.patch),
[foreground-view.patch](foreground-view.patch),
[depth-only.patch](depth-only.patch),
[ambient-effects.patch](ambient-effects.patch),
[bloom-resolution.patch](bloom-resolution.patch),
[output-antialiasing.patch](output-antialiasing.patch),
[output-color.patch](output-color.patch),
[shader-portability.patch](shader-portability.patch),
[scene-output.patch](scene-output.patch),
[forward-lights.patch](forward-lights.patch),
[deferred-lighting.patch](deferred-lighting.patch),
[optional-geometry-normal.patch](optional-geometry-normal.patch),
[direct-fxaa.patch](direct-fxaa.patch),
[geometry-maps.patch](geometry-maps.patch), and
[directional-batches.patch](directional-batches.patch). Rune's bridge loads the included
objects on Windows AMD64 and Linux AMD64. They replace four members of the
bundled native archive without modifying the r3d-odin submodule or its bindings.
Other targets use the upstream renderer.

The output shader clamps negative linear channels to zero after grading and
before the fractional power in sRGB conversion. Contrast and saturation above
one can push dark channels below zero. Passing those values to GLSL `pow`
can add spurious color on some drivers. The runtime post-processing validator
checks saturated primary colors and black through the actual output pass.

The portability patch also clips negative bloom inputs before sRGB conversion.
Shadow fades use increasing interpolation limits. Equal spot cutoffs give a
hard cone, and zero screen-edge fade disables the SSGI or SSR border fade.
Sky and billboard directions have defined fallbacks at the poles. Material
and decal clipping runs after texture reads and custom fragment derivatives.
Depth and normal buffer reads use explicit level zero in divergent ray loops.

In the pinned shader loader, the early-exit macro broke out of its own loop
and let a failed compilation report success. The patch unwinds the source
stack once and returns failure, allowing material reload to retain the last
working shader. The material validator intentionally sends an undeclared
vertex input to the GPU to check this path.

The scene output patch uses zero reflection levels to signal an absent SSR
target. Composition then adds diffuse and specular directly and skips the
albedo, ORM and reflection reads. The existing calculation remains active
when an SSR target is present.

The forward pass updates its existing light uniform buffer in place. It
selects lights per mesh as before, reusing the preceding draw's complete
block only on a byte-for-byte match. Each pass starts with an empty cache.
Environment probes keep their own upload path.

Deferred point and spot lights evaluate their range and cone attenuation
before reading material textures. Only an exact zero skips shading. The
directional shadow branch fetches its geometric normal only when it samples
the shadow map. With no queued decals or visible directional shadow maps,
indexed color masks suppress the geometric-normal clear and writes for
opaque and alpha-prepass draws. The texture remains allocated and bound.
Check indices 6 in `R3D_TARGET_ALL_DEFERRED` and 4 in `R3D_TARGET_GBUFFER`
when updating the native pin. Linear depth remains at G-buffer location 5.

Built-in geometry skips texture fetches for missing albedo, normal, emission
and ORM maps using a draw-uniform mask. The constants must match the pinned
`load_white` and `load_normal` texels, including 127/255 for the normal's
first two channels. Custom surface shaders keep their own material sampling.
The opaque pass reuses the built-in model and normal uniforms only for a
byte-identical transform within that pass.

Deferred lighting groups up to four consecutive unshadowed directionals per
draw. The group shares its material, position and view reads, with the full
diffuse and specular calculation per light. Local lights, shadowed lights
and singletons keep the individual path. Accumulation stays in draw order,
using full precision inside the group before additive blending over emission
in the RGB16F targets. This can change final rounding. Keep
`RUNE_DIRECTIONAL_CAP` in sync with the two vec4 uniforms per light in
`shaders/deferred/lighting.frag`. Neither patch changes native structure sizes.

`Scene3D_Settings.color_only_presentation` opts into color-only output for views
with no later depth consumers. It applies to a full window at 1:1 or an
integral nearest upscale. Crops, other filters, offscreen destinations,
multisampled windows and Rune debug geometry keep the existing presentation
path. The scene depth buffer and all internal passes remain available.

When FXAA is the last scene effect at 1:1, it can write directly to the
window. Both FXAA paths explicitly round to the nearest RGB16F value
with ties to even and set opaque alpha. A FINAL effect such as grain keeps
the intermediate image. The direct path also checks the requested scene
output and framebuffer size.

Full-resolution bloom evaluates the existing highlight prefilter at each scene
pixel. It retains the half-resolution mip chain and its filter offsets for the
coarse halo, and reconstructs that halo directly onto the full-resolution bloom
target. The target is allocated on first use and follows changes to the internal
render resolution.

The draw module also provides a temporary output anti-aliasing slot for Rune's
CMAA2 shader. R3D runs the slot after the caller's OUTPUT chain and before the
native anti-aliasing and FINAL stages. Rune restores the slot after each draw.

Local point/spot lighting uses a screen-space scissor rectangle. Projecting all
eight influence-box corners is only conservative when the box is entirely in
front of the near plane. The upstream path also divided corners behind the
camera by negative clip W, which could remove valid illumination in rectangular
strips along any viewport edge as the camera turned. `light-scissor.patch`
retains the whole target when a bound crosses the near/eye plane or projects to
nonfinite coordinates. Fully front-facing bounds keep their tight rectangle,
clamped before integer conversion and rounded outward to include edge pixels.
This fixes direct-light clipping independently of shadows and post effects.

`foreground-view.patch` adds Rune's HDR render-view capture hook. It runs the
ordinary R3D geometry, lighting and HDR effect passes, then exposes borrowed
scene color and depth before output conversion. The bridge immediately copies
them into a caller-owned foreground target. Per-view capture isolates and
restores existing light enabled states and screen shader chains; the bridge
restores the environment. Auto exposure stays on the final scene because the
native renderer has one adaptation history. This hook introduces no second
SSAO algorithm or shader. See `rune/r3d_bridge/render_view.odin` and
`docs/overlays-3d.md` for the profile and ownership contracts.

`depth-only.patch` adds a separate opaque-depth capture for filtered scene
depth. It shares ordinary submissions and the native depth shaders, preserving
cutouts, skinning, vertex deformation and alpha-prepass coverage while omitting
unlit forward surfaces. Capture exits before lights, probes, G-buffer color or
post processing, and never changes light enables, screen chains or exposure
history. The bridge linearizes the borrowed hardware depth immediately into a
caller-owned R32 texture. See `docs/filtered-depth.md` and
`tools/filtered_depth_validation` for the geometry, sampler restoration,
perspective/orthographic, resize and cleanup checks.

R3D fits directional shadows around a sphere centered halfway along the camera's
view. Turning the camera moves that sphere and its caster clipping planes.
Distant objects can enter or leave the shadow volume, changing shadows on
stationary surfaces. Texel snapping alone does not prevent this coverage change.

The replacement centers the sphere at the camera position, with a radius large
enough to contain the far-plane corners in every orientation. Camera rotation
now leaves the shadow matrix and caster volume unchanged. Camera movement still
follows the player with upstream texel snapping. Light direction, FOV, aspect
ratio, and shadow range changes still update the projection. A 70-degree 16:9
view uses approximately 13% fewer texels per world
unit than upstream in return for consistent coverage in every direction.

Directional surface sampling corrects each comparison depth to the receiver
plane at the sampled texel center. A grazing surface otherwise compares several
different depths with one reference, producing stripes; raising the bias hides
those stripes but can also remove shadows cast by small objects. Each existing
Vogel tap uses four weighted, exact-center comparisons to preserve bilinear
filtering. The analytic plane calculation uses geometry normals, including the
existing geometry-normal buffer for deferred rendering, independently of
material normal maps. Degenerate and nonfinite planes fall back to the authored
bias. A half D16 quantization step covers shadow-depth rounding.

Spot/point shadows and volumetric directional samples retain the upstream
sampling. Map formats, sizes, update modes, and native layouts are unchanged.
Surface directional sampling issues 32 texture comparisons instead of eight
hardware-filtered lookups; adjacent taps reuse depth texels, but this increases
shader work and should be included in GPU profiling.

R3D calculates SSAO from a half-resolution depth pyramid that selects one of
four full-resolution pixels in each block. The replacement reconstructs each
view position at that selected pixel, matching the selected normal, instead of
placing its depth at the block center. The existing frame uniform provides the
exact full-resolution dimensions, including odd-sized render targets. Samples
outside the texture or without finite geometry contribute no occlusion.
The existing selector sampler slot is refreshed when normal buffers are bound;
native structure layouts and public APIs remain unchanged.

The shared ambient-effect upsampler now normalizes depth weights without an
epsilon dilution. Previously all four exponential depth weights could become
very small on distant or grazing surfaces. Replacing their sum with an epsilon
turned a white SSAO buffer into dark ambient shading as the lens changed.
Subtracting the smallest depth error among taps with positive bilinear support
keeps at least one weight finite and preserves their relative values. Dividing
by their actual positive sum preserves constant input values. SSIL and SSGI use
the same corrected interpolation weights, so their indirect radiance no longer
fades because of numerical rejection alone. The sampling and lighting settings
remain authored values; animated lenses can still use Rune's separate
`ssao_reference_fovy` screen-radius correction.

SSAO skips taps that land on the receiver with a nonnegative bias and taps
whose depth difference already puts them outside the occlusion radius. SSAO,
SSIL, and SSGI also share a single half-resolution geometry input pass when
enabled together. The depth selector, sample budgets, and denoising stay the same.

The draw module provides a Rune-owned screen shader chain after opaque surfaces,
including unlit geometry, and before transparent blending. Rune's bridge orders
the moon disk, screen-space shafts, and height fog in this chain; volumetric
clouds apply height fog at their actual ray-march sample distances. Public
`SCENE` screen effects still run after transparent rendering. The chain stores
at most four shader pointers outside
the pinned native core state, preserving the public screen-stage enum and all
private module layouts. With an empty chain, the original pass order is retained.
Scene-target swaps return the processed image to transparent rendering, and
transparent surfaces continue to test opaque depth without writing it.

## Rebuild

The build shares Rune's exact R3D, raylib header, and Zig pins in
[sources.json](../r3d-importer/sources.json): R3D
`86303391c92e32418181a8133848a15ba02f060d`, r3d-odin
`66315303455641dc4f097630c14d3adb56ba2a48`, and Zig 0.15.2.
The private core and shader states use the pinned CMake defaults recorded in
[r3d_config.h](r3d_config.h), including `R3D_MAX_SCREEN_SHADERS=4`. Rebuild and
revalidate all four objects when upgrading the bundled native library. The build
applies the patches in the order listed above.

Ordinary Odin builds use the checked-in objects. Rebuilding exports the pinned
revision into a fresh directory under `build/`, verifies the raylib header
hashes (including `rlgl.h`) and compiler version, and applies only the recorded
patches. It preserves the source checkout and publishes objects only after all
requested builds pass.
Python 3 is required for the pinned upstream GLSL embedding scripts; no Python
packages are required. Ordinary builds do not need Python or Zig.

From the repository root on Windows:

```powershell
.\tools\build_r3d_shadows.bat --r3d-source path/to/r3d --raylib-headers path/to/headers --zig path/to/zig --python path/to/python --target All
```

`--target All` builds Windows and Linux objects using the installed Windows SDK
and MSVC headers for the Windows target. On Linux use
`sh tools/build_r3d_shadows.sh` with the same arguments and `--target Linux`.
No Assimp source checkout is required.
The header generator indexes only shader entry points and rejects missing
version directives; include fragments such as `include/user/scene.vert` must
never replace the same-named scene entry point.

## Validation

On Windows AMD64 with Intel Arc Graphics, the post-processing runtime
validator matched explicit RGBA8 fallback texels across all 16 material
map combinations and checked both material and texture alpha cutouts.
It compared linear diffuse and specular values against single-light sums
for three materials, including a back-facing light, a local light between
directionals, and more lights than fit in one group. The comparison allows
for RGB16F blend rounding. Linux AMD64 was cross-compiled only.

`tools/post_processing_validation --runtime` alternates opaque and alpha
prepass meshes through directional shadows, a decal and views with neither.
It checks linear depth, geometric normals and color-mask restoration. It
also checks repeated and changing local light lists on transparent and
opaque meshes, including pixels just outside both light ranges.

On Windows AMD64 with Intel Arc Graphics, graded FXAA edges differed by
one display level when only the direct path used half packing. Explicit
rounding on both paths matched the intermediate reference for every pixel
with and without subsequent film grain. The geometry and light checks,
`light_scissor_validation --runtime` and `light_shadow_validation --runtime`
also passed. Linux AMD64 objects were cross-compiled only.

`tools/post_processing_validation --runtime` compares overlapping distortion
volumes against the untiled reference before and after opting into color-only
presentation. The 320×240 tilted-block fixture matched every pixel at 50%
and 100% scale on Windows AMD64 with Intel Arc Graphics (32.0.101.8991).
The Linux AMD64 objects were cross-compiled.

On Windows AMD64 with Intel Arc Graphics and GLSL 3.30 (32.0.101.8991),
`tools/material_shader_validation --runtime` retained the previous material
through a GPU compiler failure and accepted the repaired source.
`tools/post_processing_validation --runtime` exercised zero SSGI and SSR edge
fades, grading and bloom. Cloud volume and light shadow runtime checks passed
on the same setup. Linux AMD64 objects were cross-compiled only.

On 2026-12-01, `tools/post_processing_validation --runtime` passed on Windows
AMD64 with GLFW, an RTX 5070, and OpenGL 3.3. Full-resolution bloom eliminated
the measured halo change after a one-pixel shift of a thin emitter. The outer
halo reached 39 pixels in both modes, including the first full-resolution
frame after a resize. The Linux AMD64 objects were cross-compiled.

`tools/light_scissor_validation` calls the actual pinned native rectangle
function for 30 headless bounds checks. Build it with Rune's compiler guard,
the Rune/R3D collections, and the platform linker. Run the executable with
`--runtime` for 24 hidden point-light/opaque-receiver cases covering all four
viewport edges, front-only controls, and camera turns of -1, 0, and +1 degrees.
Shadows, post effects, and Rune's optional occlusion are disabled. An optional
output-directory argument saves on/off captures and `report.json`; `--observe`
records a broken baseline without asserting the rendered result.

On 2026-10-27, Windows AMD64, pinned October Odin/MSVC, GLFW/OpenGL 3.3 and an
RTX 5070 reproduced zero light contribution in all 12 crossing cases before the
fix. All 30 bounds checks and 24 rendered cases passed afterward; all 12
front-only control gains were unchanged. Existing light-shadow runtime checks
(including 2,592 directional orientations) and foreground-view rendering passed.
Windows and Linux AMD64 objects were rebuilt with the pinned helper; these
runtime observations cover Windows, not Linux.

```powershell
.\tools\odin.bat build tools/light_shadow_validation -o:none -thread-count:2 -collection:rune=rune -collection:r3d=third_party/r3d-odin -linker:msvc -out:build/light_shadow_validation.exe
./build/light_shadow_validation.exe --runtime
.\tools\odin.bat build tools/shadow_render_probe -o:none -thread-count:2 -collection:rune=rune -collection:r3d=third_party/r3d-odin -linker:msvc -out:build/shadow_render_probe.exe
./build/shadow_render_probe.exe build/shadow-render-probe
```

The runtime test checks bit-exact shadow matrix invariance under camera
rotation, coverage of all far-plane corners across 2,592 combinations, native
state-layout agreement, and manual map/matrix update synchronization alongside
existing light/profile tests. Windows runtime validation passes. The Linux
object is cross-compiled; Linux runtime verification remains required.

The render probe compares shadows enabled/disabled in actual captured pixels,
including small floor/facade casters and illuminated grazing receivers. This
checks visible shadow contrast and self-occlusion separately from matrix
stability.

The SSAO [lens probe](../../tools/ssao_fov_probe/README.md) checks contact
shading through FOV animation. The separate
[upsampling probe](../../tools/ssao_upsample_probe/README.md) checks distant,
grazing floor surfaces through even, odd, and portrait render sizes, comparing
raw white SSAO with the final shaded output. A clean raw buffer must not darken
the corresponding surface during upsampling.

The [atmosphere checks](../../docs/cloud-volumes.md#validation) provide focused
Windows/Linux build and runtime commands for cloud depth, both height-fog
layers, moon/fog composition, and screen-space shafts. Windows runtime checks
pass; the Linux draw object is cross-compiled, with Linux runtime verification
still required.

R3D's [zlib license](../r3d-importer/LICENSE.r3d) and the
[raylib/raymath notices](../r3d-importer/README.md#notices) apply to this altered
build. Keep those notices with distributed native objects and the existing
bundled library notices in [THIRD_PARTY.md](../../THIRD_PARTY.md).
