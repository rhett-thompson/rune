# Tetris

Pause uses Rune's game pause state. Pause and restart are handled in `ui_update`
so both remain available while simulation is stopped.

Implement board collision, rotation, line clearing, scoring, and a ghost piece with plain Odin state.

<img src="../../docs/screenshots/tetris.png" alt="A falling block, its landing preview, and the next piece beside the playfield" width="540">

**Controls:** Left/Right or A/D moves; Down/S soft-drops; Space hard-drops; Up/X rotates clockwise; Z rotates counterclockwise; P pauses; R restarts.

**Try editing:** [main.odin](main.odin): board rules, timing, and drawing. [scenes/main.scene.json](scenes/main.scene.json): audio entities. The board is maintained in Odin, not as individual scene entities.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/tetris -o:none -linker:msvc -collection:rune=rune "-out:build/tetris$exe"
```

[All examples](../README.md)

Controller: D-pad moves and soft-drops; Up or X rotates clockwise, Y counterclockwise; A hard-drops; tap Start pauses; Back restarts. Hold Start for one second to exit. Button names use Xbox layout.
