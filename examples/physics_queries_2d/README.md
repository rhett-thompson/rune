# Physics Queries 2D

Read contact events, collect sensor pickups, and visualize ray and circle queries after physics runs.

<img src="../../docs/screenshots/physics-queries-2d.png" alt="A ray and circular overlap query extending from the green player toward gold pickups between blue walls" width="720">

**Controls:** A/D moves. Gold boxes are pickups; blue boxes are walls. The ray points right and the circle marks the overlap query.

**Try editing:** [main.odin](main.odin): control and after_physics. [scenes/main.scene.json](scenes/main.scene.json): sensors and walls. Use the developer console's reload command to restore collected pickups.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/physics_queries_2d -o:none -linker:msvc -collection:rune=rune "-out:build/physics_queries_2d$exe"
```

[All examples](../README.md)

Controller: D-pad left/right moves the player. Hold Start for one second to exit. Button names use Xbox layout.
