# Post Processing 3D

A small light gallery demonstrating JSON-authored bloom, tone mapping, SSAO,
color adjustment, and optional depth of field. No external assets are required.

<img src="../../docs/screenshots/post-processing-3d.webp" alt="Glowing colored cubes in a light gallery with bloom and ambient occlusion enabled" width="720">

Build from the repository root:

```powershell
.\tools\odin.bat build examples/post_processing_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/post_processing_3d.exe
./build/post_processing_3d.exe
```

On Linux, use `tools/odin.sh`, omit `-linker:msvc`, and use
`-out:build/post_processing_3d`.

## Compare CMAA2 and SMAA Ultra

Launch with `./build/post_processing_3d.exe --cmaa2` on Windows or
`./build/post_processing_3d --cmaa2` on Linux. The example starts with Rune's
`cmaa2` profile option, and **F8** switches between it and SMAA Ultra. The
HUD shows the selected filter. **Space** still toggles the post-processing
profile and suspends the comparison while the profile is off. Launch without
the flag to use the scene's authored anti-aliasing setting.

The GLSL 3.30 fragment shader approximates CMAA2 with bounded searches for
staircase edges and a local filter for small corners. A GPU probe on Windows
with OpenGL 3.3 and an RTX 5070 verified that the shader smooths synthetic
staircases and corners while preserving flat regions, straight axis-aligned
edges, and a one-pixel vertical line. [Intel's CMAA2 paper](https://www.intel.com/content/www/us/en/developer/articles/technical/conservative-morphological-anti-aliasing-20.html)

## Controls

- **Space:** compare effects on/off.
- **B / O / D:** toggle bloom / ambient occlusion / depth of field.
- **T:** cycle tone mapping.
- **Up / Down:** change exposure.
- **Left-drag:** orbit.

Edit `scenes/main.scene.json` and save to hot reload. Keyboard adjustments are
runtime-only. The HUD is drawn after r3d and remains outside post-processing.
See [the engine documentation](../../docs/post-processing.md) for all settings,
camera overrides, code-first use, and console commands.

Controller: A toggles post-processing, B bloom, X SSAO, Y depth of field; LB cycles tonemapping; D-pad up/down adjusts exposure. Hold RB with the right stick to orbit; LT/RT zoom out/in. Hold Start for one second to exit. Button names use Xbox layout.
