# Post Processing 3D

A small light gallery demonstrating JSON-authored bloom, tone mapping, SSAO,
color adjustment, and optional depth of field. No external assets are required.

<img src="../../docs/screenshots/post-processing-3d.webp" alt="Glowing colored cubes in a light gallery with bloom and ambient occlusion enabled" width="720">

Build from the repository root:

```powershell
odin build examples/post_processing_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/post_processing_3d.exe
./build/post_processing_3d.exe
```

Linux uses `-out:build/post_processing_3d` and `./build/post_processing_3d`.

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
