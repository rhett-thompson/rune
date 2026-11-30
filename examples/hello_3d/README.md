# Hello 3D

Render a basic 3D scene through the R3D bridge and rotate its cube in an update callback.

<img src="../../docs/screenshots/hello-3d.png" alt="A red cube tilted above a perspective grid" width="720">

**Controls:** No movement controls.

**Try editing:** [scenes/main.scene.json](scenes/main.scene.json): cube and camera. [main.odin](main.odin): bridge lifetime and rotation speeds.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/hello_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/hello_3d$exe"
```

[All examples](../README.md)

Controller: This showcase runs automatically; no gameplay actions are required. Hold Start for one second to exit. Button names use Xbox layout.
