# Box3D Ball Drop

Simulate spheres and boxes with Box3D and draw their shapes directly through raylib.

<img src="../../docs/screenshots/box3d-ball-drop.png" alt="Colorful rigid-body spheres fall onto a sloped platform" width="720">

**Controls:** R reloads the scene and resets the bodies.

**Try editing:** [scenes/main.scene.json](scenes/main.scene.json): body and collider settings. [main.odin](main.odin): shape rendering and native body rotation access.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/box3d_balls -o:none -linker:msvc -collection:rune=rune "-out:build/box3d_balls$exe"
```

[All examples](../README.md)

Controller: Back resets the scene. Hold Start for one second to exit. Button names use Xbox layout.
