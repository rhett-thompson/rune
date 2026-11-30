# Solar System

Animate a small solar system with Orbit and Rotator components.

<img src="../../docs/screenshots/solar-system.webp" alt="A yellow sun, a blue Earth, and a small gray moon over a 3D grid" width="720">

**Controls:** No movement controls.

**Try editing:** [scenes/main.scene.json](scenes/main.scene.json): hierarchy, orbit radii, and speeds. [main.odin](main.odin): orbit and rotation updates.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/solar_system -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/solar_system$exe"
```

[All examples](../README.md)

Controller: This showcase runs automatically; no gameplay actions are required. Hold Start for one second to exit. Button names use Xbox layout.
