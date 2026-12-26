# Post processing

Rune's optional r3d bridge renders a `PostProcessing` component from scene JSON,
prefabs, or Odin. The core ECS and project validator do not depend on r3d.
The profile controls 3D rendering; sprites, debug overlays, and HUD drawn after
`r3d_bridge.draw_scene_ex` are outside its effects.
Camera-local foreground models can join the HDR scene through
`Scene3D_Settings.scene_overlay`, retaining their isolated depth while receiving
bloom, exposure, output conversion and final screen effects. See
[3D overlays](overlays-3d.md) for capture and composition.

## Scene authoring

Add a profile to a dedicated entity; no Transform is required:

```json
{
  "id": "post",
  "components": {
    "PostProcessing": {
      "anti_aliasing": "fxaa",
      "bloom": { "mode": "additive", "intensity": 0.12, "threshold": 1 },
      "film_grain": { "enabled": true, "intensity": 0.02 },
      "tonemap": { "mode": "aces", "exposure": 1 },
      "ssao": { "enabled": true, "radius": 1.5 },
      "color": { "saturation": 1.1 }
    }
  }
}
```

Every field is optional. Missing fields use Rune defaults, even within a
partially specified effect. An empty profile uses FXAA, linear tone mapping,
exposure/white/brightness/contrast/saturation of 1, and disables other effects.
All fields and defaults appear in
[`post-processing.schema.json`](../schemas/post-processing.schema.json).
Saving authored scene JSON triggers hot reload through the normal scene loader;
prefab overrides and runtime console inspection use the same component format.

## Anti-aliasing

Set `PostProcessing.anti_aliasing` to `"smaa_ultra"` to select R3D's Ultra
preset for that profile. `"smaa"` uses the renderer's existing SMAA preset.
The default is `"fxaa"`.

`"cmaa2"` selects Rune's single-pass GLSL approximation of Intel's CMAA2 shape
filter. It runs on the current frame after tone mapping and caller-owned R3D
OUTPUT shaders, before film grain and UI. Rune disables native anti-aliasing
for the draw when the shader is active. The pass is available on Windows and
Linux AMD64, with SMAA Ultra as the fallback on other targets or when the
shader fails to load. [Intel's CMAA2 article](https://www.intel.com/content/www/us/en/developer/articles/technical/conservative-morphological-anti-aliasing-20.html)

## Window presentation

By default, Rune presents scene depth along with color so later 3D draws
can test against the world. If only a HUD or other 2D drawing follows,
opt in per draw with `Scene3D_Settings.color_only_presentation`. This is a
bridge setting. It leaves internal scene depth, including
[filtered depth](filtered-depth.md), available to effects.

```odin
view := r3d_bridge.Scene3D_Settings{color_only_presentation = true}
r3d_bridge.draw_scene_ex(&bridge, world, manager, view)
```

On Windows and Linux AMD64, the patched renderer can skip the depth copy
when the view fills a non-multisampled window. Drawing the bridge's grid
or colliders keeps the regular path.

| View with color-only presentation enabled | Result |
| --- | --- |
| 1:1 scene output with native FXAA last | FXAA writes directly to the window. |
| 1:1 with film grain or another `FINAL` shader | The shader runs on the intermediate scene image before the color copy. |
| Other 1:1 draws or integer nearest-neighbor upscaling | The final copy can skip depth. |
| Cropped views, downscaling, other upscaling modes or offscreen targets | Rune keeps the regular presentation path. |

Keep the default for depth-tested tools or models drawn after the scene.
This includes [F3 and navmesh gizmos](../README.md#runtime-gizmos) when
they need to depth-test against the world. The engine draws them after
game draw systems, outside the bridge.
Avoid relying on depth from a fallback path. A resize or filter change can
make the next frame eligible for color-only output.

## Bloom and film grain

Bloom spreads HDR highlights before tone mapping. Emissive materials feed it;
`threshold` selects bright pixels, `soft_threshold` softens the cutoff, and
`filter_radius` controls the blur width. Raise `intensity` for a stronger glow.

Set `bloom.full_resolution` to `true` to retain more detail around thin
emitters. On Windows/Linux AMD64, this uses a full scene-resolution prefilter
and reconstruction while drawing the same coarse mip chain at the same scales
and blur offsets. The option costs an additional HDR texture and filtering
pass. An omitted field defaults to `false`, which uses half-resolution bloom.

`film_grain` adds fine monochrome noise after tone mapping and anti-aliasing:

```json
"film_grain": { "enabled": true, "intensity": 0.02, "size": 1, "speed": 24 }
```

It is disabled by default. Intensity is a normalized strength from 0 to 1;
0.01–0.03 is subtle. Size is 1–8 rendered pixels. Speed is 0–60 pattern changes
per second; zero freezes the pattern. Animation uses render time, including when
simulation is paused. Zero intensity skips the pass. Symmetric triangular noise
preserves neutral colors and reduces strength near black/white to retain contrast.

The bridge owns the `FINAL` shader stage while grain is active, then clears it
after the draw. Its cached shader is released at shutdown. The HUD and debug
overlays drawn afterward are unaffected. Custom chains can use `POST` or `OUTPUT`;
`FINAL` remains available when film grain is inactive.

For logos and other raylib 2D drawing after scene presentation, use
`render.Film_Grain_Effect` with `render.begin_film_grain(&effect, settings,
render_seconds)` / `render.end_film_grain(&effect)`. The settings type is
`ecs.Post_Film_Grain`; the adapter compiles the same GLSL kernel used by the R3D
pass and preserves texture/tint alpha. Draw an already-composited texture inside
the shader mode when the effect should follow a complete 2D composition. For
ordinary 2D primitives it applies to each source color before alpha blending.
Avoid nesting shader modes. Disabled/zero/invalid settings return false without
allocating; in that case draw normally and do not call `end_film_grain`.
The optional `pixel_scale` maps a reference renderer's pixel size to the current
physical framebuffer (for example, pass the 3D render scale for matching visible
cell sizes). The caller owns the cached shader and calls
`render.destroy_film_grain` before graphics shutdown; it also ends an active pass.

## Light shafts

`light_shafts` adds screen-space radial scattering around a finite light source.
Add it to the existing profile:

```json
"light_shafts": {
  "enabled": true,
  "source": "emitter",
  "color": [255,240,202,255],
  "intensity": 0.5,
  "radius": 0.7,
  "source_radius": 1,
  "samples": 32
}
```

Source is a stable entity ID with a Transform; it may be created at runtime.
The renderer resolves it each frame, including the bridge's additive parent
positions, so reload and replacement do not retain stale handles. Missing or
disabled sources contribute nothing. Radius is the effect extent in screen
heights; source_radius is a world radius enclosing the luminous mesh. A radius
that is too small lets the emitter occlude itself; a radius that is too large
allows nearby surfaces to be treated as part of the emitter.

The effect radially blurs a sky/emitter mask from opaque scene depth toward
the projected source. Near-pixel samples carry more weight, giving silhouettes
long radial shadow wedges. Architecture beyond the source also masks the sky;
the emitter's own depth and footprint remain bright. Scattering crosses
foreground surfaces to represent light in the air between them and the camera.
A wall filling the viewport contributes no shafts. A partially hidden core
can still produce beams through nearby openings. Fixed per-pixel sample jitter
reduces repeated silhouette bands without animated noise.
It turns off behind the camera and fades at the viewport edge. On Windows/Linux
AMD64, the shaft shader runs before height fog, transparent clouds, and built-in
bloom/tone mapping; clouds can cover the beams through alpha blending. Other
targets retain the previous `SCENE` chain after transparent rendering.
HUD is unaffected.
Samples from 8 to 64 trade smoothness for GPU cost. This approximates scattering
in screen space; transparent clouds do not write occlusion depth and cannot
cast shafts. It does not replace volumetric scattering or shadow maps.

`build/light_shafts_validation --runtime` (add `.exe` on Windows) checks real
GPU rendering, radial shadow contrast, foreground scattering, occluders beyond
the source, full-view walls, camera direction, off-screen sources, and toggles.
Headless validation checks defaults, strict ranges,
serialization, and ownership of the source ID.

## Fog

Add distance fog to the scene's existing `PostProcessing` profile.

```json
"fog": {
  "enabled": true,
  "mode": "linear",
  "color": [38, 49, 67, 255],
  "start": 12,
  "end": 45,
  "sky_affect": 0
}
```

This keeps nearby objects clear and fades distant geometry toward the
third-person example's background color. Distances are measured from the camera
in world units. `linear` uses `start` and `end`. `exp` and `exp2` use `density`,
with higher values producing thicker fog. `sky_affect` controls sky influence
from 0 to 1.

Set `enabled` to `false` to turn off distance fog and keep its mode and tuning.
The selected mode controls distance fog when `enabled` is `true`, `null`, or
omitted. The default mode is `disabled`.

Scene edits hot reload. The console can set `PostProcessing.fog.enabled`,
`.mode`, `.start`, `.end`, `.density`, and `.color` on the profile entity.

### Volumetric fog

`volumetric_fog` uses r3d's native ray-marched light scattering. Directional,
point, and spot lights illuminate the fog; their shadow maps shape the beams.
An emissive material alone does not illuminate it. The uniform medium affects
opaque geometry and the sky; it does not replace bounded, moving cloud volumes
or the separate upper and lower height-density layers.

```json
"volumetric_fog": {
  "enabled": true,
  "scattering_density": 0.01,
  "absorption_density": 0.03,
  "scattering_color": [255,255,255,255],
  "anisotropy": 0.5,
  "emission_color": [255,255,255,255],
  "emission_energy": 0,
  "sky_affect": 0.5,
  "length": 50,
  "step_size": 1
}
```

These values match r3d's defaults; the effect is disabled by default. Scattering
density increases visible light in the air; absorption density attenuates light.
Both must be finite and nonnegative. Anisotropy must be strictly between -1 and
1: zero scatters uniformly, positive values favor forward scattering, and
negative values favor backward scattering. Emission energy adds fog illumination
independent of lights and must be finite and nonnegative; zero disables emission.
Sky influence is 0–1. Length and step size are finite positive distances in world
units. Smaller steps improve sampling quality and increase GPU cost. The ratio
`length / step_size` must be at most 1024, bounding the ray-march work per pixel.

This group operates independently of `fog`, `height_fog`, `upper_height_fog`, and
`light_shafts`. Each can be enabled separately to compare them, or combined to
layer their effects. Runtime console edits use the same component paths, such as
`PostProcessing.volumetric_fog.enabled` and
`PostProcessing.volumetric_fog.scattering_density`.

### Height fog

`height_fog` adds an independent layer whose density decreases exponentially
with world Y. Use it to conceal lower terrain or structures in a deep haze:

```json
"height_fog": {
  "enabled": true,
  "color": [86, 102, 122, 255],
  "base_height": -60,
  "density": 0.008,
  "falloff": 0.055,
  "sky_distance": 1000
}
```

`density` is extinction per world unit at `base_height`; `falloff` is inverse
world units. Density follows `density * exp(-falloff * (y - base_height))`.
Increasing falloff confines fog more sharply below the base. Zero falloff gives
uniform density, and zero density has no effect. The layer is disabled by default.

The bridge integrates density along each camera-to-surface ray using scene
depth. Empty sky integrates over `sky_distance` world units so the lower
background blends with submerged geometry without an abrupt horizon band or
depending on the camera's far clip. Choose a sky distance beyond the structures
you want to conceal. The upper sky and nearby surfaces remain visible according
to the same density function. RGBA colors use the same sRGB convention as
distance fog; alpha is ignored. On Windows/Linux AMD64, transparent blending
follows this background pass; cloud volumes apply height fog at their own sample
distances as described below. Other transparent materials receive no separate
camera-to-surface height-fog integration. This layer provides extinction and
color, not volumetric light scattering or bounded fog banks.

For a second layer that thickens upward, add `upper_height_fog` to the same
profile. It has the same fields and defaults as `height_fog`, is disabled by
default, and can operate independently or alongside the lower layer:

```json
"upper_height_fog": {
  "enabled": true,
  "color": [160,188,215,255],
  "base_height": 210,
  "density": 0.012,
  "falloff": 0.03,
  "sky_distance": 1000
}
```

Upper density follows `density * exp(falloff * (y - base_height))`.
Keep `falloff` nonnegative; zero gives uniform fog for either layer. Base height
is the altitude where density equals the authored value, not a hard cutoff.
Raise it to expose more of tall structures; lower it to hide more. Each layer
uses its own sky distance. Both integrate analytic optical depth in log space,
avoiding overflow in dense upper/lower regions, and compose in one screen pass
(lower first, upper second). Zero-density and disabled layers contribute nothing.
If both are disabled or zero-density, the bridge adds no height-fog shader to
the chain. Existing profiles keep their original lower-fog behavior.

On Windows/Linux AMD64, the moon disk, light shafts, and height fog share a
bridge-owned chain after opaque surfaces, including unlit geometry, and before
transparent blending, in that order. [Cloud volumes](cloud-volumes.md) integrate
the same height fog to each ray sample's finite distance, so distant sky fog
cannot wash over nearby clouds. Their rays still stop at opaque scene depth.
The bridge clears this chain after each render and releases its cached shaders
at shutdown. Native `volumetric_fog` remains independent of this composition.
Other targets retain the previous `SCENE` chain and opaque-depth fog behavior.

## Custom pass before transparency

On targets with `r3d_bridge.PRE_TRANSPARENCY_SHADERS_SUPPORTED` (Windows and
Linux AMD64), set `Scene3D_Settings.pre_transparency_shader` to a loaded
`^r3d.ScreenShader`. It runs after the atmospheric effects and before transparent
surfaces blend. The shader can use `FetchColor(PIXCOORD)`, `SampleColor(uv)`,
and `SampleDepth(uv)` to displace the visible background with depth checks.
Scene depth here is the main linear depth, including opaque coverage from
alpha prepasses. Ordinary alpha surfaces leave this depth untouched.

The caller sets uniforms before drawing and keeps the shader and its samplers
alive through the draw. Rune clears the chain after each draw. Release the
shader with `r3d.UnloadScreenShader` before shutting down the bridge.
Leaving the field nil skips the pass. Unsupported targets ignore it.
The `tools/post_processing_validation` runtime check covers ordering after
height fog and clearing the pass between draws.

## Local air distortion

Games can supply bounded, moving air fields for heat shimmer, exhaust, or similar
effects without creating mesh entities:

```odin
air := [1]r3d_bridge.Distortion_Volume{
    {position={0,3,0}, radius={0.6,1.2,0.6}, strength=0.005, phase=0.8},
}
view := r3d_bridge.Scene3D_Settings{
    distortion_volumes=air[:],
    material_time=simulation_seconds,
    material_time_override=true,
}
r3d_bridge.draw_scene_ex(&bridge, world, manager, view)
```

`position` is the center of a world-axis ellipsoid; `radius` contains its positive
half extents. `strength` is a world-space displacement, so the apparent shimmer
shrinks with distance. Values around 0.005 are subtle at close viewing distances.
`phase` offsets the animation in radians. Animation follows the same clock as
time-enabled material shaders, including `material_time_override` for pause and
reproducible captures. Rune borrows the slice only for the draw. Empty slices and
nonpositive strengths contribute nothing; invalid values are skipped.

One cached screen pass samples the rendered background without adding tint or
opacity. Ray/ellipsoid intersections clip against opaque scene depth, fade at the
ellipsoid boundary and partial visible segments, and reject displaced samples
that would pull foreground silhouettes into the field. The nearest 32 visible
volumes are retained. Distant fields fade before the half-pixel radius cutoff.
The effect can only refract visible scene color. Transparent clouds do not
write opaque depth, so the effect cannot distinguish their depth.

The combined displacement at each pixel defaults to a limit of four internal
render pixels. Set a volume's `max_displacement_pixels` above four to allow
a larger offset. Where fields overlap, the largest limit among fields that
actually contribute after depth checks wins. Raising the limit leaves the
field's `strength` unchanged.

Rune projects the selected ellipsoids' enclosing boxes into a 64×48 tile mask.
Each bit identifies a candidate volume. The bridge clamps projected bounds
to the viewport and pads them by one tile. A near or far plane crossing or
an invalid projection keeps every tile for that volume. Empty tiles return
the original scene color immediately. The mask only
skips work, so the ray tests, animation, depth checks and displacement still use
the scene's internal resolution.

The bridge writes only the uniform matrices needed for those volumes and the
shader's stop marker. Inspect `Context.frame_stats.distortion_visible_volumes`
and `distortion_uniform_writes` for the selected volume and matrix counts.
`distortion_uniform_cpu_ms` times only the uniform setter loop. Tile generation
and upload happen before that timer starts. Set `Context.distortion_mode`
to `.Full_Uniforms` for an untiled reference with all sixteen matrices or
`.Disabled` to inspect the view without the effect.

On Windows/Linux AMD64, distortion runs after fog and transparent clouds, before
the camera-local foreground overlay and HDR effects. Weapons and later HUD/debug
draws stay undistorted. Other targets retain the atmospheric `SCENE` compatibility
chain. When three atmosphere passes, distortion, and a foreground overlay are all
active there, the four-pass native stage limit moves only the foreground overlay
to `POST`, after HDR effects and before output conversion. Its color remains
visible but does not contribute to bloom in that case. The bridge clears its
chains after each draw and releases the cached shader and tile texture at shutdown.
It owns `SCENE` while distortion or a foreground overlay is active, and owns
`POST` during that compatibility overflow case.

## Profile selection and lifetime

1. An enabled profile on the active Camera3D entity wins.
2. Otherwise, enabled profiles on entities without Camera3D are scene-wide
   candidates. The lowest entity handle wins if several exist. Prefer one
   global profile; handles reflect creation order.
3. Entity activation, including disabled ancestors, is respected.
   `PostProcessing.enabled = false` excludes just that profile. A disabled
   camera profile falls back to the scene-wide profile.

Each selected profile completely specifies the effects; camera profiles do
not merge with global profiles. Selection is evaluated on every draw, so camera
switches and runtime edits take effect on the next rendered frame, even paused.
There are no spatial volumes or automatic blending.

The bridge saves the existing r3d environment effects and anti-aliasing mode
when the first profile becomes active. When no profile remains (including after
removal, entity destruction, or scene reload), it restores those settings.
An active `smaa_ultra` profile also overrides the renderer's AA preset. Switching
away from Ultra or clearing the active profile restores the previous preset.
The CMAA2 fallback selects Ultra for that draw and restores the caller's preset
after presentation. `Context.frame_stats.cmaa2_active` reports whether the
shader ran in the most recent bridge draw.
Background and ambient lighting remain under their existing Rune controls.
Games that never activate a profile retain direct `r3d.GetEnvironment()` control.
While a profile is active, set its component fields instead of editing the same
r3d settings directly.

Games can apply user graphics preferences without changing authored scene
components by passing a complete borrowed profile for one draw:

```odin
profile, found := ecs.active_post_processing(world, camera)
if found {
    profile.ssgi.enabled = false
    view := r3d_bridge.Scene3D_Settings{post_processing_override=&profile}
    r3d_bridge.draw_scene_ex(&bridge, world, manager, view)
}
```

`post_processing_override` is read only during `draw_scene_ex`; Rune does not
retain the pointer or modify the profile. Nil retains normal camera/global
selection. A nonnil profile replaces the complete selected profile for native
effects, anti-aliasing, film grain, height fog (including clouds), and light shafts. Disabled or
invalid overrides suppress profile effects for that draw and use the captured
baseline, without falling back to an authored profile. Removing the override
resumes normal selection and baseline restoration. The caller owns the profile
and must keep its values and borrowed strings alive for the duration of the draw.

r3d still has global rendering state. These are settings selected for Rune's
active view, not isolated renderer instances. Auto exposure uses r3d's single
temporal history; use it on one continuous scene render path.

## SSAO during lens animation

Screen-space effects sample visible geometry on a pixel grid. Animating the
native perspective projection moves that grid across surfaces, so contact
occlusion can change even when its radius and intensity remain constant. Games
can keep the scene projection fixed and animate only its presentation crop:

```odin
view := r3d_bridge.Scene3D_Settings{sampling_fovy=75.8, ssao_reference_fovy=70}
r3d_bridge.draw_scene_ex(&bridge, world, manager, view)
```

Set `sampling_fovy` to the widest vertical perspective FOV the camera is expected
to reach. Rune renders the complete scene with that lens, then presents a
centered crop matching the active camera's visible FOV. Scene depth, ambient
effects, culling, clouds, and shadows all use the fixed projection. The ECS
camera remains unchanged for picking, gizmos, and later overlays. Color and
depth are cropped by the native presentation viewport; this adds no render
target, scene pass, or resolution reallocation.

The cropped draw temporarily uses linear presentation filtering so enlarging
the image does not replicate pixels in steps. Rune restores the prior native
upscale mode after the draw; ordinary scene draws retain their existing filter.

Zero retains the normal draw path. Orthographic cameras, invalid angles, and
sampling lenses narrower than the visible lens also use that path. Use a fixed
widest value throughout an animation; increasing it mid-animation changes the
sampling grid. Native integer viewport coordinates can leave at most half a
pixel of centering offset. Native diagnostic buffer outputs display the full
sampling lens, while normal scene output displays the crop.

The internal resolution stays unchanged. A narrower visible lens magnifies a
smaller part of that image, reducing effective pixel detail; 70 degrees viewed
from a 75.8-degree sampling lens uses about 90% of each image dimension. A game
can configure a higher fixed internal resolution if needed, at extra GPU cost.

SSAO's `radius` is measured in world units, while `max_radius` limits sampling
to a fraction of the rendered screen. A fixed screen limit changes its world
reach and near-camera attenuation when a perspective lens widens. Games with
animated FOV can keep that limit tied to their normal lens for each scene draw:

```odin
view := r3d_bridge.Scene3D_Settings{ssao_reference_fovy=70}
r3d_bridge.draw_scene_ex(&bridge, world, manager, view)
```

Set the reference to the view's base vertical FOV in degrees. Rune scales only
the native SSAO screen-radius cap by `tan(reference / 2) / tan(current / 2)`;
the effect's world radius, intensity, bias, and samples retain their authored
values. The correction is derived after profile selection and restored after
each draw, including when the renderer has no ECS post-processing profile.
It does not modify `PostProcessing` components. Zero is the default and keeps
the original fixed screen limit; disabled SSAO, orthographic cameras, and
invalid angles also retain the original setting. Sampling still depends on
visible geometry and resolution, so occlusion can change at newly visible
edges as the lens widens.

On Windows/Linux AMD64, Rune's native shader patch also reconstructs SSAO at
the exact full-resolution pixels selected by the depth pyramid and rejects
off-screen samples. Ambient-effect upsampling preserves constant values when
all depth comparisons are far apart: a white occlusion buffer remains white
on distant or grazing surfaces through lens animation. The same numerical
normalization applies to SSIL and SSGI's shared upsampling weights without
changing their relative bilateral weighting. See the
[native patch and GPU probes](../third_party/r3d-shadows/README.md).

## Effects and validation

On Windows and Linux AMD64, Rune clips negative color channels to zero after
tone mapping and color grading, before sRGB conversion. This keeps saturated
colors from gaining an unintended tint when contrast or saturation exceeds 1.
The runtime validator checks primary colors and black at elevated settings.

| Group | Controls |
| --- | --- |
| `anti_aliasing` | `disabled`, `fxaa`, `smaa`, `smaa_ultra`, `cmaa2` |
| `bloom` | `disabled`, `mix`, `additive`, `screen`; full resolution, intensity, threshold, soft threshold, levels, filter radius |
| `tonemap` | `linear`, `reinhard`, `filmic`, `aces`, `agx`; exposure multiplier and white point |
| `film_grain` | Enable, intensity 0–1, cell size 1–8 rendered pixels, animation speed 0–60 patterns/second |
| `color` | Brightness, contrast, saturation |
| `ssao` | Occlusion enable, sample count, intensity, power, radius, maximum screen radius, bias |
| `ssil` | Indirect light and occlusion strengths, sampling, radius, bias |
| `ssgi` | Global illumination enable, slices, edge fade, distance falloff, normal rejection, intensity, denoising |
| `ssr` | Reflections enable, ray/binary steps, step size, thickness, distance, edge fade |
| `fog` | Enable toggle, `disabled`/`linear`/`exp2`/`exp` mode, RGBA color, start/end, density, sky influence |
| `volumetric_fog` | Enable, scattering/absorption densities, scattering/emission RGBA colors, anisotropy strictly between -1 and 1, emission energy, sky influence, march length and step size |
| `height_fog` | Enable, RGBA color, world base height, density at base, exponential falloff, sky integration distance |
| `upper_height_fog` | Same controls as `height_fog`, with density increasing above the base height; disabled by default |
| `dof` | Enable, focus distance/scale, near scale, maximum blur |
| `auto_exposure` | Enable, minimum/maximum EV, EV compensation, bright/dark adaptation times |

JSON names use snake_case and lowercase mode strings. Unknown properties, wrong
scalar types, nonfinite values, and out-of-range values fail validation. Only
`fog.enabled` accepts `null`.
Counts and RGBA channels must be integers. Typed `ecs.add` and `ecs.set` enforce
the same value constraints; invalid writes leave the existing component intact.
Fog end must exceed start; maximum EV must be at least minimum EV.

On the patched Windows and Linux AMD64 renderer, setting `ssgi.edge_fade` or
`ssr.edge_fade` to zero disables fading at the screen border. Positive values
set the transition width in normalized screen coordinates.

Work limits are explicit: SSAO/SSIL samples 1–64, SSGI slices 1–32 and denoise
steps 0–8, SSR ray steps 1–256 and binary steps 0–32, and DoF blur 0–64.
Normalized fields are 0–1; radius, step size, focus scale, white point, and
adaptation times must be positive. Refer to the schema for individual bounds.

## Odin and console

```odin
profile := ecs.default_post_processing()
profile.anti_aliasing = .smaa_ultra
profile.bloom.mode = .additive
profile.tonemap.mode = .aces
ecs.add(world, registry, entity, profile)

value, found := ecs.get(world, entity, ecs.PostProcessing)
if found {
    value.tonemap.exposure = 1.5
    ecs.set(world, entity, value)
}
```

Named helpers `get_post_processing` and `set_post_processing` are also available.
Changes flow through normal component notifications and scene serialization.
`active_post_processing_entity(world, camera)` returns the selected profile's
owner and a success flag, using the same camera override/global fallback rules
as `active_post_processing`. Tools can use it to edit the rendered profile.

```powershell
.\tools\console.bat --directory build/console/post --command 'inspect post PostProcessing' --json
.\tools\console.bat --directory build/console/post --command 'set post PostProcessing.bloom.intensity 0.2' --json
.\tools\console.bat --directory build/console/post --command 'set post PostProcessing.enabled false' --json
```

Console changes are runtime-only. Edit scene JSON to persist them.
Custom fullscreen shader chains remain available through r3d's
`LoadScreenShader` and stage-chain APIs. On Windows/Linux AMD64, the bridge's
atmospheric chain runs before transparent blending; the public `SCENE` stage
receives the combined scene including clouds. Other targets reserve
`SCENE` for atmospheric effects. The bridge reserves `FINAL` while film grain
is active; this component does not load custom shader assets.

## Example and checks

From the repository root:

```powershell
.\tools\odin.bat build examples/post_processing_3d -o:none -thread-count:2 -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/post_processing_3d.exe
./build/post_processing_3d.exe --console-dir=build/console/post
```

On Linux:

```sh
sh tools/odin.sh build examples/post_processing_3d -o:none -thread-count:2 -collection:rune=rune -collection:r3d=third_party/r3d-odin -out:build/post_processing_3d
./build/post_processing_3d --console-dir=build/console/post
```

The example is also listed as **Post Processing 3D** in the launcher.

Space compares the profile with the baseline; B toggles bloom, O occlusion,
D depth of field, T cycles tone mapping, and Up/Down change exposure.
Left-drag orbits the camera. Edit
`examples/post_processing_3d/scenes/main.scene.json` while running to reload.
Glowing material JSON files demonstrate emission feeding bloom.

To check the renderer without building every example, run the focused
validator from the repository root on Windows after preparing R3D.

```powershell
.\tools\odin.bat build tools/post_processing_validation -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/post_processing_validation.exe
./build/post_processing_validation.exe --runtime
```

The runtime checks compare tiled distortion against the untiled path and
direct FXAA against intermediate output, including the film grain fallback.
They also exercise missing material maps, alpha cutouts, geometric normals,
changing forward lights and grouped directional lights. See the
[native validation results](../third_party/r3d-shadows/README.md#validation)
for Windows Intel Arc coverage and Linux cross-compilation limits.

`.\tools\validate.bat --all-examples` includes headless
post-processing validation. Adding `--runtime` exercises r3d effect rendering,
baseline restoration, and grain's monochrome pixel variation, animation, frozen
pattern, pixel size after AA, and cleanup on toggles/removal. The focused
post-processing validator checks scene loading and runtime edits for `smaa_ultra`
and `cmaa2`. Its `--runtime` checks cover staircase filtering, the caller's
OUTPUT chain, and the SMAA Ultra fallback. These checks passed on Windows
AMD64 with GLFW, OpenGL 3.3, and an RTX 5070. The Linux AMD64 native object
was cross-compiled.
Ultra rendering and preset restoration passed on Windows with GLFW and OpenGL 3.3
on an RTX 5070. Linux runtime validation requires a desktop or Xvfb. See
[atmosphere validation](cloud-volumes.md#validation) for focused cloud, moon,
height-fog, and light-shaft build/runtime commands on both platforms.
