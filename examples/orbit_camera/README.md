# Orbit Camera

Use a scene OrbitCamera3D component with mapped mouse input.

<img src="../../docs/screenshots/orbit-camera.png" alt="An orbiting camera looks down at a blue cube and gold sphere on a grid" width="720">

**Controls:** The camera orbits automatically; left-drag takes manual control,
middle-drag pans, and the mouse wheel zooms. Automatic rotation pauses while
panning. Pan speed scales with the distance from the orbit target.

**Try editing:** [scenes/main.scene.json](scenes/main.scene.json): target, orbit, and pan settings. [input/default.input.json](input/default.input.json): mouse bindings and axes. [main.odin](main.odin): rendering and control hints. The shared OrbitCamera3D controller handles camera movement.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/orbit_camera -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/orbit_camera$exe"
```

[All examples](../README.md)

Controller: Hold RB and move the right stick to orbit; LT/RT zoom out/in. Screen-plane panning remains a middle-button drag interaction. Hold Start for one second to exit. Button names use Xbox layout.
