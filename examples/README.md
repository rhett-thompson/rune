# Examples

Start with **Sprite Scene 2D** for the smallest scene-to-screen example, or follow
Basics in order for component registration, movement, and prefabs. Feature demos
focus on one engine facility; games show how those pieces fit together.

Run commands from the repository root. Keep each example in place: some use assets
from neighboring examples. Start the launcher with `launcher.bat` on Windows or
`sh launcher.sh` on Linux. Both entry points find the checkout automatically and
write executables to `build/`; the Linux entry point does not require PowerShell.
The launcher, validation helpers, and documented example commands use `-o:none`
to disable compiler optimization for faster iteration. This also applies to
example tests run by the validation helpers.

The launcher supplies any extra collections. To invoke Odin directly:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/launcher -o:none -linker:msvc -collection:rune=rune "-out:build/launcher$exe"
```

These direct commands use Windows' built-in PowerShell. On Linux, use
`sh launcher.sh` or omit the `.exe` suffix and `-linker:msvc` in the direct Odin
commands. Each guide below also has a direct run command. For R3D setup and Linux
display requirements, see
[Linux development](../docs/linux.md) and the [repository README](../README.md).

Scene examples hot reload JSON when saved. Odin changes require a rebuild. Close
the window to quit; the developer console is available with the backtick key.
The launcher supports D-pad/stick navigation, A to run, and B to exit. Hold START
for one second to exit any Rune example. Individual READMEs list controller
bindings and pointer interactions; see [gamepad input](../docs/gamepads.md) and
[Steam Deck staging](../docs/steam-deck.md) for setup and deployment.

## Basics

| Example | What it covers |
| --- | --- |
| [Hello World](hello_world/README.md) | A greeting loaded from a scene. |
| [Sprite Scene 2D](sprite_scene_2d/README.md) | One sprite, one camera, one scene. |
| [Custom Mover](custom_mover/README.md) | Your first movement component. |
| [Prefabs 2D](prefabs_2d/README.md) | Reuse a sprite with scene overrides. |

## 2D

| Example | What it covers | Preview |
| --- | --- | --- |
| [Shapes 2D](shapes_2d/README.md) | Texture-free shapes, activation, and timed entity expiry. | <img src="../docs/screenshots/shapes-2d.png" alt="A rotated blue rectangle, a filled orange circle, an outlined green ellipse, and a temporary purple bar" width="144"> |
| [Sprite Animation 2D](sprite_animation_2d/README.md) | Sprite clips and playback controls. | <img src="../docs/screenshots/sprite-animation-2d.png" alt="A pixel-art knight and a gold coin playing separate sprite clips" width="144"> |
| [Animation Events 2D](animation_events_2d/README.md) | Frame-timed footsteps, strike damage, and particles at variable speeds. | <img src="../docs/screenshots/animation-events-2d.png" alt="The knight's strike triggers an orange impact burst and reduces the training target to 90 health" width="144"> |
| [Tweening 2D](tweening_2d/README.md) | Compare six easing curves. | |
| [Scene Transition 2D](scene_transition_2d/README.md) | Fade between two scenes. | <img src="../docs/screenshots/scene-transition-blue.png" alt="The blue scene with its blue orb before a transition" width="144"> |
| [Checkpoint Saves](save_load_2d/README.md) | Save slots, pickups, spawned objects, and progress across rooms. | <img src="../docs/screenshots/checkpoint-saves.png" alt="Room A with a dropped gold coin beside the player and a HUD showing 90 health and 10 coins" width="144"> |
| [Tilemap 2D](tilemap_2d/README.md) | Explore a layered, collidable map. | <img src="../docs/screenshots/tilemap-2d.png" alt="A pixel-art knight exploring a layered tilemap with trees, borders, and a bounded camera" width="144"> |
| [Physics Platformer 2D](physics_platformer_2d/README.md) | Run and jump with 2D physics. | |
| [Physics Queries 2D](physics_queries_2d/README.md) | Pickups, raycasts, and overlaps. | <img src="../docs/screenshots/physics-queries-2d.png" alt="A ray and circular overlap query extending from the green player toward gold pickups between blue walls" width="144"> |
| [2D Colliders](colliders_2d/README.md) | Capsules, offset shapes, sensors, and collider gizmos. | <img src="../docs/screenshots/colliders-2d.png" alt="Green debug outlines around a capsule player, horizontal capsule platform, offset circle, and gold sensor" width="144"> |
| [2D Ramps](ramps_2d/README.md) | Slopes, moving platforms, one-way collision, jumps, and dashes. | <img src="../docs/screenshots/ramps-2d.png" alt="A capsule character at the base of a course with a slope, a segment bridge, moving platforms, and one-way ledges" width="144"> |
| [Particles 2D](particles_2d/README.md) | A fountain, smoke, and a burst. | <img src="../docs/screenshots/particles-2d.png" alt="A gold fountain, a column of smoke, and a cyan particle burst" width="144"> |
| [Clay UI](clay_ui/README.md) | A pause menu with focus and volume. | <img src="../docs/screenshots/clay-ui.png" alt="A pause menu with a focused Resume button and a master volume slider" width="144"> |
| [Runtime Rebinding](runtime_rebinding/README.md) | Change and save movement keys. | <img src="../docs/screenshots/runtime-rebinding.png" alt="A blue movement marker beneath a readout showing the current left and right arrow bindings" width="144"> |
| [Relay Arena](relay_multiplayer/README.md) | Host/join menu, room codes, and host-authoritative two-player replication through a self-hosted relay. | <img src="../docs/screenshots/relay-arena-guest.png" alt="The same arena from the guest's window with the orange guest outlined as the local player" width="144"> |

## 3D

| Example | What it covers | Preview |
| --- | --- | --- |
| [Pocket Planets](planetary_3d/README.md) | Third-person planetary gravity, sculpted icosahedrons, interplanetary jumps, and rolling Box3D props. | <img src="../docs/screenshots/pocket-planets.png" alt="An astronaut on a low-poly planet with launch markers pointing to nearby worlds" width="144"> |
| [Navigation 3D](navigation_3d/README.md) | Triangle navmeshes, click-to-move agents, ramps, and blocked routes. | <img src="../docs/screenshots/navigation-3d.png" alt="A blue capsule follows a gold route across a triangulated course beside a Movement settings panel" width="144"> |
| [Hello 3D](hello_3d/README.md) | A rotating cube and a camera. | <img src="../docs/screenshots/hello-3d.png" alt="A red cube tilted above a perspective grid" width="144"> |
| [Textured Model 3D](textured_model_3d/README.md) | Load simple and textured OBJ models, orbit, and inspect material maps. | |
| [Procedural Materials 3D](procedural_material_3d/README.md) | Tweak noise, colors, bump, and roughness on built-in materials. | <img src="../docs/screenshots/procedural-materials-3d.webp" alt="A sphere, cube, and flat swatch with the same procedural wood grain" width="144"> |
| [Skeletal Animation 3D](skeletal_animation_3d/README.md) | Independent animation playback. | <img src="../docs/screenshots/skeletal-animation-3d.webp" alt="Three colored arm models in different poses beside the walking character" width="144"> |
| [Post Processing 3D](post_processing_3d/README.md) | Bloom, tone mapping, occlusion, and depth of field. | <img src="../docs/screenshots/post-processing-3d.webp" alt="Glowing colored cubes in a light gallery with bloom and ambient occlusion enabled" width="144"> |
| [Skybox 3D](skybox_3d/README.md) | Atmospheric scattering, directional sun, and procedural skies. | <img src="../docs/screenshots/skybox-3d.webp" alt="An orange cube and a teal sphere on a lookout platform under an atmospheric sky" width="144"> |
| [Terrain 3D](terrain_3d/README.md) | Heightmap landscapes with chunked meshes, collision, and hot reload. | <img src="../docs/screenshots/highland-walk.webp" alt="A first-person view of a grassy hillside with scattered pines and rocks" width="144"> |
| [Orbit Camera](orbit_camera/README.md) | Control a camera with the mouse. | <img src="../docs/screenshots/orbit-camera.png" alt="An orbiting camera looks down at a blue cube and gold sphere on a grid" width="144"> |
| [Camera Switching](camera_switching/README.md) | Switch between three cameras. | <img src="../docs/screenshots/camera-switching-wide.webp" alt="A blue cube and gold sphere seen from above on a receding grid" width="144"> |
| [First Person 3D](first_person_3d/README.md) | Walk, look, jump, and sprint. | <img src="../docs/screenshots/first-person-3d.webp" alt="A first-person view of the movement course with a blue ramp, orange stairs, and a purple crawl tunnel" width="144"> |
| [Third Person 3D](third_person_3d/README.md) | Capsule movement course with crouching, platforms, and an orbit camera. | <img src="../docs/screenshots/third-person-3d.webp" alt="A third-person view of the player near a guide and the red wireframe hazard zone" width="144"> |
| [Audio Components](audio_components/README.md) | Distance and mixer controls. | |
| [Box3D Ball Drop](box3d_balls/README.md) | Drop and roll rigid bodies. | <img src="../docs/screenshots/box3d-ball-drop.png" alt="Colorful rigid-body spheres fall onto a sloped platform" width="144"> |
| [Solar System](solar_system/README.md) | Orbits and parented transforms. | <img src="../docs/screenshots/solar-system.webp" alt="A yellow sun, a blue Earth, and a small gray moon over a 3D grid" width="144"> |

## Games

| Example | What it covers | Preview |
| --- | --- | --- |
| [Pong](pong/README.md) | Paddles, serves, and scoring. | <img src="../docs/screenshots/pong.png" alt="Blue and orange paddles track a white ball across the center line" width="144"> |
| [Asteroids](asteroids/README.md) | Wrap, shoot, and split asteroids. | <img src="../docs/screenshots/asteroids.png" alt="A triangular ship fires blue shots among outlined asteroids in the first wave" width="144"> |
| [Tanks](tanks/README.md) | Tank battles with ricocheting shells. | <img src="../docs/screenshots/tanks.png" alt="Blue and orange tanks aim across walls in a gridded arena" width="144"> |
| [Tetris](tetris/README.md) | Falling blocks and line clearing. | <img src="../docs/screenshots/tetris.png" alt="A falling block, its landing preview, and the next piece beside the playfield" width="144"> |
| [Dungeon Crawler](dungeoncrawler/README.md) | Explore rooms and fight monsters. | |

## Networking

| Example | What it covers | Preview |
| --- | --- | --- |
| [Relay Arena](relay_multiplayer/README.md) | Two Rune windows, a self-hosted relay, guest input, stable entity IDs, and host-authoritative player positions. | <img src="../docs/screenshots/relay-arena-host.png" alt="Both players connected over UDP with the blue host outlined as the local player" width="144"> |

Select Relay Arena in the launcher's 2D tab to start a local relay server and
two game windows. The first hosts a room and the second joins it automatically.
Move with WASD or the arrow keys; both windows show the same players. Close both
windows to stop the relay and return to the launcher. Its guide also includes
manual relay setup, the host/join menu, and scripted headless checks.

## Maintaining examples

Keep introductory examples focused on one feature. Put controls and live feedback
on screen, and explain setup or implementation in the example's README. Prefer
explicit engine setup over a shared helper that hides the calls being taught.

Format Odin sources with the example settings, then run the headless checks:

```powershell
odinfmt -path:examples -config:examples/odinfmt.json -w
.\tools\validate.bat --all-examples
```
