# Camera Switching

Choose the active scene camera at runtime.

**Controls:** 1, 2, and 3 select cameras.

The side camera (3) uses orthographic projection with a visible height of six
world units. The other cameras use the default perspective projection.

| Wide perspective camera | Orthographic side camera |
| --- | --- |
| <img src="../../docs/screenshots/camera-switching-wide.webp" alt="A blue cube and gold sphere seen from above on a receding grid" width="360"> | <img src="../../docs/screenshots/camera-switching-side.webp" alt="The same cube and sphere overlap in a side view with parallel grid lines" width="360"> |

To try per-camera clipping, add `"near": 0.1, "far": 7` to the
`Camera3D` on `side_camera` in [the scene](scenes/main.scene.json).
Select camera **3**. The nearer sphere stays visible and the cube falls
beyond the far plane. Cameras **1** and **2** keep their own ranges.
Remove both fields to restore the [default clip planes](../../docs/components.md#camera3d).
See [main.odin](main.odin) for the camera selection code.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
.\tools\odin.bat build examples/camera_switching -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/camera_switching.exe
./build/camera_switching.exe
```

[All examples](../README.md)

Controller: Hold D-pad left/up/right to select the wide/front/side camera. Hold Start for one second to exit. Button names use Xbox layout.
