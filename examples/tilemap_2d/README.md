# Tilemap 2D

Move an animated knight through a tilemap with collision and camera following.

<img src="../../docs/screenshots/tilemap-2d.png" alt="A pixel-art knight exploring a layered tilemap with trees, borders, and a bounded camera" width="720">

**Controls:** WASD moves the knight.

**Try editing:** [assets/world.tileset.json](assets/world.tileset.json): tile definitions. [scenes/main.scene.json](scenes/main.scene.json): map layers and player settings. [main.odin](main.odin): movement and animation selection.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/tilemap_2d -o:none -linker:msvc -collection:rune=rune "-out:build/tilemap_2d$exe"
```

[All examples](../README.md)

Controller: D-pad moves the player. Hold Start for one second to exit. Button names use Xbox layout.
