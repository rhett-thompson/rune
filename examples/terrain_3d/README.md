# Highland Walk

A 256×256-unit landscape authored as a 16-bit PNG heightmap and terrain JSON.
Rune renders sixteen chunks and provides matching static triangle collision.
Eight procedural materials—grass, dirt, rock, sand, moss, granite, snow and clay—blend
across the landscape based on local height and slope. Three-axis texture
projection keeps steep faces from stretching.
Color, normals and roughness blend together. Edit the layer material files
in `assets` to change noise, colors, bump strength, resolution or filtering.
Seeded grass tufts, pine trees and rocks populate the landscape using GPU
instancing. Change `details` in `assets/hills.terrain.json` to adjust counts,
seeds, height/slope limits, scale, shadows or draw distance. Custom static models
can be scattered with `kind:"model"`, `model` and an optional `material` path.
Details are decorative; terrain collision and the baked navmesh describe the ground.

<img src="../../docs/screenshots/highland-walk.webp" alt="A first-person view of a grassy hillside with scattered pines and rocks" width="720">

From the repository root:

```powershell
.\tools\odin.bat build examples/terrain_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/terrain_3d.exe
./build/terrain_3d.exe
```

On Linux, use `sh tools/odin.sh` and omit `.exe` and `-linker:msvc`. The example is also available in the
launcher.

WASD moves, Shift sprints, Space jumps, Escape captures/releases the mouse,
and R resets the player. **N** toggles the baked navigation wireframe. Mouse look starts active. After releasing the cursor,
click inside the window or press Escape to recapture it. The HUD shows the
current mouse mode. Close the window to exit. Walking off the map resets
the player after falling below it.

Edit `assets/hills.png` in a grayscale image editor, or change
`assets/hills.terrain.json` while the example runs. The heightmap and descriptor
reload together with collision. A corrupt edit keeps the last working terrain.
Use the runtime console's `pause`, `step`, `inspect`, `profile`, and `capture`
commands for repeatable inspection; see [the terrain guide](../../docs/terrain.md).
Opening the console temporarily releases and shows the mouse; closing restores
the previous gameplay mode. Click a supported object outside the console panel
to inspect it, then use `inspect @picked` or `set @picked ...` in commands. Terrain
and decorative GPU instances are outside the console's supported picking geometry.

Tune each entry in `layers` in `assets/hills.terrain.json`: `height` and `slope`
set fade-in start/end and fade-out start/end, `weight` adjusts contribution, and
`tile_size` sets terrain units per repeat. The base material is white so it
preserves the texture colors. Optional `control_maps` can replace automatic
rules with two RGBA weight maps for the eight layers.

To try [vertex tint](../../docs/terrain.md#up-to-16-layers), create a
257×257 RGB PNG at `examples/terrain_3d/assets/hills-tint.png`. Start with
white and paint a patch of pale green. Add `"tint": "assets/hills-tint.png"`
next to `heightmap` in `assets/hills.terrain.json`. The patch colors the
ground without moving trees or changing layer weights. Remove the field
to restore the original colors.

The example includes a navmesh baked directly from the transformed terrain's
heightmap triangles. After changing the heightmap or its placement, rebuild it:

```powershell
.\tools\odin.bat run tools/navmesh_baker -linker:msvc -collection:rune=rune -out:build/navmesh_baker.exe -- examples/terrain_3d/terrain.navbake.json
```

The running example hot reloads the result. `terrain.navbake.json` uses 3-unit
cells and a 40-degree slope limit; smaller cells retain more terrain detail but
increase output size. This coarse bake conservatively rounds radius clearance up
to a full cell. See the [navigation guide](../../docs/navigation-3d.md).

The heightmap is an original procedural sample shipped under Rune's license.
The procedural layer materials also ship under Rune's license. Sculpting, manually
painted layer masks, streaming, and LOD are outside this example.

Controller: Left stick or D-pad moves; right stick looks while cursor capture is active, A jumps, LT sprints, R3 toggles capture, X toggles the navigation overlay and Back resets. Hold Start for one second to exit. Button names use Xbox layout.
