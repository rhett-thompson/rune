# Material surface shaders

Material JSON can attach a project-relative r3d surface hook:

```json
{
  "lighting": true,
  "surface_shader": "assets/shaders/moving_surface.glsl",
  "surface_shader_time": true
}
```

The GLSL file defines `void vertex()` and/or `void fragment()`. Rune keeps r3d's
normal lighting and material pipeline; a hook changes surface inputs and outputs.
For example:

```glsl
#pragma usage opaque shadow
uniform float u_time;

void vertex() {
    TEXCOORD += vec2(0.01, 0.0) * u_time;
}

void fragment() {
    EMISSION *= 0.95 + 0.05 * sin(u_time + TEXCOORD.x * 6.283185);
}
```

Vertex `POSITION`, `NORMAL`, and `TEXCOORD` are mutable. With automatic
material fetching, the fragment hook receives `ALBEDO` and `ALPHA`.
The lit geometry pass also supplies `EMISSION`, `NORMAL_MAP`, `ROUGHNESS`,
`METALNESS`, `OCCLUSION`, and `SPECULAR`. Unlit and depth variants skip
the automatic emission, normal and ORM samples.

`NORMAL_MAP` encodes a tangent-space normal in the 0–1 range. In the
[patched forward pass](../third_party/r3d-shadows/shader-portability.patch),
lighting uses the normal texture sampled before the fragment hook. Changing
`NORMAL_MAP` alone in that hook has no effect on the forward lighting normal.
The r3d functions `SampleAlbedo`, `SampleNormal`, `SampleEmission`,
`SampleOrm`, and `FetchMaterial` support resampling the existing maps at other UVs.

Leave unused material maps unset. On Windows and Linux AMD64 the built-in
geometry shader can substitute the default texels directly. Custom hooks
keep the normal sampling path. When comparing a custom shader against the
built-in result, use the [pinned fallback texels](../third_party/r3d-shadows/README.md)
for any explicit substitutes. The default normal has red and green values
of `127/255`, slightly below `0.5`.

On Rune's patched Windows and Linux AMD64 renderer, the automatic material
fetch records the original alpha test. The renderer discards fragments that
fail either the original or final alpha test after the fragment hook runs.
This keeps neighboring pixels available for derivatives at cutout edges.
In your own hook, compute `fwidth` and implicit texture samples before
any per-pixel discard or early return. If a sample must remain conditional,
compute UV gradients first and supply them to `textureGrad`.

`surface_shader_time` defaults to false. Set it to true and declare
`uniform float u_time` to receive elapsed seconds every draw, with no texture
regeneration or re-upload. By default this follows raylib's `GetTime()`. Games
can pass `Scene3D_Settings{material_time=seconds, material_time_override=true}`
to use their simulation clock, pause the animation, or capture a reproducible
frame, including time zero. All time-enabled materials share that draw's clock.

Rune owns the compiled shader in its per-material cache. Material hot reload also
watches the shader source. A failed source reload keeps the last working material
and reports a diagnostic; a subsequent source edit retries. Removing
`surface_shader` releases the shader and returns to the standard material.
Custom shader materials use ordinary mesh submission rather than Rune's prop
instancing path. For `material_from_data`, provide a stable nonempty material
cache key so the bridge can own and release the shader.

## Triangle wireframes without UVs

Before a model's first load, opt into barycentric RGB vertex colors:

```odin
assert(r3d_bridge.enable_model_barycentric_colors(&bridge, "assets/character.fbx"))
```

Use the exact `ModelRenderer.model` path. Registration is idempotent, lasts for
the bridge's lifetime, and applies to later file reloads. It returns false for
an uninitialized bridge, an empty path, or a model already loaded without this
option. Ordinary models retain their imported vertex colors.

The importer expands triangle corners and writes red/green/blue one-hot vertex
colors, preserving positions, normals, UVs, skin weights and bone indices.
This uses more GPU vertex storage. It needs no UV atlas, extra draw, or separate
animation player. RGB vertex colors are reserved for triangle coordinates on
opted-in models; restore the material tint in the shader:

```glsl
varying vec3 v_barycentric;
void vertex() {
    // These are the pinned R3D vertex attribute and material-color uniform.
    v_barycentric = aColor.rgb;
    COLOR = uAlbedoColor;
}
void fragment() {
    vec3 width = max(fwidth(v_barycentric), vec3(0.00001));
    vec3 inside = smoothstep(width * 0.12, width * 0.65, v_barycentric);
    float edge = 1.0 - min(min(inside.x, inside.y), inside.z);
    EMISSION += vec3(0.05, 0.12, 0.2) * edge;
}
```

The project validator checks shader references; compilation requires a graphics
context. Run `tools/material_shader_validation` with `--runtime` to exercise GPU
clock updates, cache reuse, source reload, failure retention, and shader release.
