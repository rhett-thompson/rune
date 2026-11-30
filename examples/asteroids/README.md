# Asteroids

Asteroids are live ECS components: movement, collisions, rendering, and spawning
query the world. Console component edits apply immediately, and disabled
asteroids stop moving, drawing, and colliding.

Build an arcade loop with pooled bullets, asteroid spawning, particles, and audio.

<img src="../../docs/screenshots/asteroids.png" alt="A triangular ship fires blue shots among outlined asteroids in the first wave" width="720">

**Controls:** A/D or Left/Right turns; W or Up thrusts; Space fires; R restarts.

**Try editing:** [game.odin](game.odin): gameplay and drawing. [asteroid_spawner.odin](asteroid_spawner.odin): spawning. [components.odin](components.odin) and [scenes/main.scene.json](scenes/main.scene.json): game data.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/asteroids -o:none -linker:msvc -collection:rune=rune "-out:build/asteroids$exe"
```

[All examples](../README.md)

Controller: Left stick or D-pad turns; A thrusts, RT fires and Back restarts. Hold Start for one second to exit. Button names use Xbox layout.
