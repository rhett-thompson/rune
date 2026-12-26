# Rune

<img src="logo-readme.svg" alt="Rune logo" width="360">

Rune is a lightweight, code-first 2D and 3D game engine written in Odin. Projects,
scenes, prefabs, materials, tilesets, sprite animations, and input mappings are readable JSON files;
gameplay behavior remains Odin code.

Rune uses raylib for its platform layer, 2D rendering, input, and audio; r3d
provides the advanced 3D rendering path; and Odin's vendor bindings provide
Box2D and Box3D physics.

## Example screenshots

| 2D and UI | 3D |
| --- | --- |
| [Particles 2D](examples/particles_2d/README.md)<br><img src="docs/screenshots/particles-2d.png" alt="A gold fountain, a column of smoke, and a cyan particle burst" width="400"> | [Pocket Planets](examples/planetary_3d/README.md)<br><img src="docs/screenshots/pocket-planets.png" alt="An astronaut on a low-poly planet with launch markers pointing to nearby worlds" width="400"> |
| [Clay UI](examples/clay_ui/README.md)<br><img src="docs/screenshots/clay-ui.png" alt="A pause menu with a focused Resume button and a master volume slider" width="400"> | [Highland Walk](examples/terrain_3d/README.md)<br><img src="docs/screenshots/highland-walk.webp" alt="A first-person view of a grassy hillside with scattered pines and rocks" width="400"> |
| [Tetris](examples/tetris/README.md)<br><img src="docs/screenshots/tetris.png" alt="A falling block, its landing preview, and the next piece beside the playfield" width="400"> | [Post Processing 3D](examples/post_processing_3d/README.md)<br><img src="docs/screenshots/post-processing-3d.webp" alt="Glowing colored cubes in a light gallery with bloom and ambient occlusion enabled" width="400"> |

[Browse all examples](examples/README.md).

## License

Rune's original code is free and open source under the [zlib license](LICENSE).
It may be used in commercial and closed-source games without royalties.
Third-party code and example assets retain their own licenses; see
[THIRD_PARTY.md](THIRD_PARTY.md) for notices and asset licensing status.

## JSON editing

Rune schemas in `schemas/` provide completion, hover documentation, and
validation for project, scene, prefab, input, and built-in component data.
The checked-in VS Code settings associate each Rune JSON filename pattern with
its schema automatically. Custom Odin component blocks remain valid, although
their game-specific fields are not completed by the built-in schemas.

See the [built-in component reference](docs/components.md) for all 49 components,
their JSON fields and defaults, dependencies, runtime behavior, and linked guides.

## Scene authoring boundary

Scene documents are the source of truth for authored levels. Game level editors
and other game-owned authoring tools own creating, editing, and saving them.
Rune owns validating, loading, and instantiating scene data into runtime Worlds.

An editor keeps its authored document and uses Rune's loading, instantiation,
and ECS APIs to populate game objects for previews or play. Saving writes the
editor's document, preserving its prefab references, overrides, and portable
asset paths. A runtime World contains expanded prefabs, resolved defaults and
paths, and gameplay changes; it does not replace that authoring source.

Scene export from a runtime World is outside the engine's scope. Keep scene
creation and saving in game-owned tools; do not add engine scene-export APIs or
console commands. Component serialization and inspection remain useful building
blocks for those tools. [Checkpoint saves](docs/save-load.md) preserve selected
gameplay progress over authored scenes without rewriting the scene documents.

## Current capabilities

- [Self-hosted networking](docs/networking.md): the standalone [Rune Relay application](rune_relay/README.md), reliable room controls, and authenticated UDP gameplay. Try the [Relay Arena example](examples/relay_multiplayer/README.md) for a two-player Rune scene with host-authoritative movement, prediction, stable entity IDs, and replicated positions.

- [Shadow profiles](docs/shadows.md): reusable per-light shadow settings, overrides, update policies, hot reload, and global disabling.

- [Procedural materials](docs/procedural-materials.md): seamless noise-generated color, bump, and roughness maps with seed, scale, detail, and color controls. Try [Procedural Materials 3D](examples/procedural_material_3d/README.md).

- [Live material authoring](docs/procedural-materials.md): shared material previews without file writes, plus [per-slot and per-mesh model material defaults](docs/components.md#modelrenderer) in hot-reloadable sidecar files.

- [Skeletal animation events](docs/model-animation-events.md): reusable JSON marker tracks, reverse playback, silent seeks, and destination-clip events during blends. The skeletal example includes marker-driven sounds and effects.

- [Sprite animation events](docs/animation-events.md): frame markers and a buffered Odin API for synchronized sounds, damage, and effects. Try [Animation Events 2D](examples/animation_events_2d/README.md).

- [3D navigation](docs/navigation-3d.md): navmesh baking from static geometry and heightmap terrain, path queries, fixed-step agents, capsule-controller integration, and hot reload. Try [Navigation 3D](examples/navigation_3d/README.md).

- [Checkpoint saves](docs/save-load.md): opt-in components, game globals, spawned/deleted entities, per-scene progress, backups, and migrations. Try [Checkpoint Saves](examples/save_load_2d/README.md).

- [Heightmap terrain](docs/terrain.md) supports chunked 3D landscapes, native collision, PNG/r16 heightmaps, up to 16 material layers, mipmapped paint masks, height and slope rules, and optional vertex tint. Decorative details use GPU instancing. Try [Highland Walk](examples/terrain_3d/README.md).
- [Runtime static geometry](docs/static-geometry.md) supports voxel surface extraction, textured meshes with optional UVs, binary mesh storage, and shared or separate render and collision geometry.
- [Memory diagnostics and maintenance](docs/memory.md): backing-buffer statistics, reclaimable component JSON, scene compaction, acknowledged change cleanup, and generated-mesh ownership transfer.

- [Audio mixer buses](docs/audio-mixer.md) support volume, mute, fades, and reverb for built-in and project-defined buses.
- [2D resolution policies](docs/display.md): fit, stretch, integer scaling, and canvas mouse mapping.
- [3D character controller](docs/character-controller-3d.md): fixed-step capsule movement, slopes, stairs, crouching, moving platforms, arbitrary gravity, free motion, dashes, and per-step external velocity.
- [3D interactions](docs/interactions-3d.md): character reach, facing and visibility checks, press/hold actions, and prompts. The third-person course includes a door, pickup, and guide.
- [3D trigger zones](docs/triggers-3d.md): box/sphere volumes, layer filtering, and enter/stay/exit events for characters and colliders. Try the third-person checkpoint and hazard.
- [Animation transitions](docs/animation-transitions.md): queued sprite clips and skeletal pose blends.
- [3D post processing](docs/post-processing.md): scene/camera profiles, distance and height fog, ray-marched volumetric fog, screen-space light shafts, localized air distortion, bloom, tone mapping, occlusion, focus, and hot reload. Try [Post Processing 3D](examples/post_processing_3d/README.md).
- [3D foreground overlays](docs/overlays-3d.md): camera-local models with independent depth, including composition before scene HDR post processing for shared bloom, exposure, and tone mapping on Windows/Linux AMD64.
- [Cloud volumes](docs/cloud-volumes.md): bounded 3D density, ray-marched opacity, directional shading, opaque-depth occlusion, and height fog at cloud sample distances.
- [3D particles](docs/particles.md#code-owned-3d-bursts): code-owned particle pools with additive HDR bursts and instanced, alpha-blended billboards.

- raylib-backed engine lifecycle and registered update/draw systems;
- JSON projects, scenes, prefabs, materials, tilesets, sprite animations, input mappings, and schemas;
- a typed ECS with reflected Odin/JSON custom components and hierarchy;
- cached, hot-reloadable texture, model, material, tileset, sprite-animation, and font assets;
- selective material invalidation and optional background texture/procedural reloads that retain working resources; see [asset loading](docs/assets.md);
- independent buffered sound and streamed music playback per audio player;
- scene-owned sprites, tilemaps, text, 3D models, PBR materials, lights, and shadows;
- input actions and runtime rebinding, audio components, tweening, and navigation;
- generic pools for reusable Odin values, with generation-checked handles;
- reusable 2D particle emitters with JSON settings, textures, and Odin-triggered bursts;
- optional Clay UI with responsive layouts, buttons, sliders, dropdowns, text fields, multiline editing, scroll panels, and mouse/keyboard/gamepad focus;
- fixed-step Box2D physics and Box3D rigid bodies;
- runtime console, gizmos, validation tools, and complete example games.

See [ROADMAP.md](ROADMAP.md) for current priorities.

## Setup

Windows AMD64 and Linux AMD64 are equal development targets. Install Git and the
Odin toolchain recorded in [toolchain.json](toolchain.json): `dev-2026-10`, tested
with `dev-2026-10-nightly:84bc3fc` on Windows AMD64 and Linux AMD64 under WSL2.
Keep Odin's `base`, `core`, and `vendor` directories with the compiler, and put
its directory on `PATH`.

On Windows, Odin also requires MSVC and the Windows SDK from Visual Studio's
Desktop development with C++ workload. See the
[official Odin installation guide](https://odin-lang.org/docs/install/) for setup.
For Linux dependencies, Bash commands, and runtime testing, see
[Linux development](docs/linux.md). Development helpers use `.bat` files on Windows
and `.sh` files on Linux. The Deck staging helper additionally requires Python 3. Windows
JSON/process helpers use the built-in `cscript.exe` host. Full headless Linux
validation and a hidden Clay UI runtime check passed under WSL2. Linux desktop
GPU/audio behavior, physical controllers, and Steam Deck hardware remain unverified.
See the [Linux verification status](docs/linux.md#verification-status).
macOS is not yet a release target.

Use the official GitHub repository's clone URL with `git clone --recurse-submodules`.

**Install r3d before running 3D examples, including First Person 3D.** From the
Rune checkout, run this command to download the pinned r3d bindings and native
libraries into `third_party/r3d-odin`:

```powershell
git submodule update --init --recursive
.\tools\prepare_r3d.bat
```

This is required if you cloned without `--recurse-submodules`; it is safe to run
again if the dependency is already installed. The launcher does not download
r3d automatically. Without it, examples that use r3d cannot build.

Preparation applies the two recorded R3D 0.11 binding corrections while keeping
the official upstream revision pinned. It is safe to repeat and rejects
unrelated dependency edits. Rune's launchers, validators, and generated project
build scripts prepare initialized bindings automatically; run it before manual
Odin builds. On Linux, use `sh tools/prepare_r3d.sh` after submodule initialization.
See [the binding corrections](third_party/r3d-compat/README.md) for the patch and
release-export checks.

On Windows, add `-linker:msvc` to direct `odin build`, `odin run`, and
`odin test` commands. Rune's Windows launcher and build/validation helpers
select MSVC automatically. Odin `dev-2026-10` defaults to the RAD linker, which
cannot link the MSVC `/GL` objects in Odin's bundled zlib library used by r3d,
and has crashed while linking Rune's Clay UI and window validators. The Windows
commands below include the MSVC flag. Linux commands use the platform default;
omit `-linker:msvc` when adapting a Windows command to Linux.

Existing games created with `new_project.bat` have a copied build helper. Add
`-linker:msvc` to the Odin command in that game's `build.bat` when upgrading;
newly generated projects receive the updated helper automatically.

Then check the compiler:

```powershell
odin version
```

Run the complete headless validation suite and representative builds on Windows with:

```powershell
.\tools\validate.bat --all-examples
```

On Linux, use `sh tools/validate.sh --all-examples`. The helpers have matching
arguments and propagate failures to the calling shell.

For individual builds, checks, or tests, `tools/odin.bat`, `tools/odin.sh`, and
`tools/odin.ps1` serialize compiler commands through a shared temporary-file
lock. Pass the usual Odin arguments to the batch or shell wrapper; PowerShell
uses `./tools/odin.ps1 -OdinArguments @('build', 'examples/hello_world', '-o:none',
'-collection:rune=rune', '-linker:msvc', '-out:build/hello_world.exe')`. Windows uses built-in
file locking; Linux requires `flock` from util-linux. Compile interactive
programs with `build`, then launch the executable after the wrapper returns so
compiler memory and the lock are released before play. Direct Odin commands
bypass the lock.

For Windows commands with `-linker:msvc`, the compiler wrapper also locates MSVC
through `tools/find_msvc.bat`. It preserves a valid `VCToolsInstallDir` or
developer-shell `PATH` selection; otherwise it uses Visual Studio's `vswhere.exe`
to find the newest complete toolset in each installation, preferring newer
installations. It checks for the linker and C runtime libraries, skips incomplete
versions, and works without the default-toolset metadata. The selection is local
to that compiler invocation; MSVC and the Windows SDK still need to be installed.

This compiles all registered examples and the launcher, runs the validators, and checks
the project files. Omit `--all-examples` for representative builds only. The
compiler's vendor packages supply raylib, Box2D, and Box3D; the recursive submodule
supplies the pinned r3d binding and native libraries for the advanced 3D examples.

Add `--runtime` to also exercise rendering, animation, window handling, UI,
particles, and audio using the existing runtime validators. This requires a
desktop session with working graphics and audio, or a virtual display on Linux.
Validation is run locally; pushing to GitHub does not run automated checks.

For an isolated export and first-project test, see [the release check](docs/release.md).
Licensing and asset-credit work is tracked in [THIRD_PARTY.md](THIRD_PARTY.md).

## Example launcher

Browse, build, and run the examples from one small launcher:

On Windows, run `launcher.bat`. On Linux, run:

```sh
sh launcher.sh
```

Both scripts find the checkout from their own location and put the launcher in
`build/`. A desktop session is required. When Odin is unavailable, an already
built launcher runs `build/<example>` directly; set `RUNE_EXAMPLES_PREBUILT=1`
to select this mode explicitly. See [Linux development](docs/linux.md) for dependencies.

The launcher, validation helpers, and documented example build/run/test commands
use `-o:none` to disable compiler optimization for faster iteration.

To invoke Odin directly from the checkout with Windows' built-in PowerShell:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/launcher -o:none -linker:msvc -collection:rune=rune "-out:build/launcher$exe"
```

The other direct Odin commands below use this `build/` directory and `$exe`
variable. From Bash, use the shell launcher or follow the Linux guide's commands.

Use the category tabs to filter examples. Left/Right switches tabs; Up/Down or
the mouse wheel browses the list; Enter or a click runs the selected example.
D-pad or left stick navigates, A launches, and B exits. Hold START for one
second to exit a Rune example and return to the launcher.
The launcher keeps the active category when the example closes. Each example
remains an independent Odin program and can still be run directly using its
documented command, including the required linker and collection flags. Launcher
entries and descriptions live in `examples/examples.json`. See the
[example guide](examples/README.md) for a learning order, controls, and files to edit.

Selecting **Relay Arena** in the **2D** tab starts a local relay server and
two game windows, with the host and guest connected automatically. Close both
windows to stop the relay and return to the launcher. In prebuilt mode, stage
both `build/rune_relay` and `build/relay_multiplayer` (`.exe` on Windows).

`RUNE_EXAMPLE_ARGS` forwards arguments to examples in both build and prebuilt
modes. Quotes group paths containing spaces, for example
`RUNE_EXAMPLE_ARGS='--console-dir="build/console inbox"' sh launcher.sh` in Bash.
See [gamepad input](docs/gamepads.md) for controller APIs and
[Steam Deck staging](docs/steam-deck.md) for building and uploading a portable tree.

Create an independent game from the starter template, without modifying an
example. From the engine checkout:

```powershell
$runeRoot = (Get-Location).Path
.\tools\new_project.bat --path ../MyGame --name 'My Game'
Push-Location ../MyGame
.\build.bat --rune-root $runeRoot --run
Pop-Location
```

On Linux, use `sh tools/new_project.sh --path ../MyGame --name 'My Game'`, then
`sh build.sh --rune-root /path/to/rune --run` from the new game directory.

The new folder contains code, scene/input JSON, `publish.json`, an empty
`assets.json` catalog, local schemas, and both build scripts.
The initial scene is empty. The script builds into the game's `build/` directory.
The generated entry point uses `rune.init_project()` to find `../project.json`
relative to that executable, so it also runs from an unrelated working directory.
Engine paths containing spaces work.
The project-creation helper refuses to overwrite an existing directory.

Pass `--release` to the generated `build.bat` or `build.sh` for an optimized `-o:speed` build.
Use optimized builds when profiling; generated projects use Odin's default minimal optimization.
Runtime checks remain enabled, and hot reload still follows `project.json`.

Pass `--player` instead for an optimized player build on Windows or Linux. It
sets `-define:RUNE_PLAYER=true` and uses static raylib. Player builds disable the
developer console/inbox, hot reload, gizmos, and FPS title updates even if project
settings request them. Assertions and runtime checks remain enabled; diagnostic
console logs also go to stderr. Stage `project.json` and game content beside the
player executable before launching it. The helpers reject `--player --run`
because they do not yet stage a package. See [game publishing](docs/publishing.md)
for the current APIs, manual layout, and remaining publishing work.

The standalone [Rune Publish command-line tool](rune_publish/README.md) creates
complete game packages. Edit the game's `publish.json`, then run
`..\rune\tools\publish.bat --project .` on Windows or
`sh ../rune/tools/publish.sh --project .` on Linux, adapting the engine path.
The command builds the player, stages included content and notices, validates
references/native dependencies, and produces a fresh folder plus ZIP/tar.gz
under the game's `build/publish/`. It refuses existing outputs. The publisher
supplies the Rune/r3d collections; list other collections/defines in the config.
The publisher includes `project.json` and `assets.json` and follows the startup
scene, input mappings, and known dependencies. Register other runtime files,
such as code-loaded scenes and custom data, in `assets.json`. Use `--dry-run`
to validate the package plan before building the game.
See [publishing configuration and build](docs/publishing.md#publishing-configuration-and-build)
for platform prerequisites, Linux compatibility limits, and output options.

Games can opt into Steam achievements using the runtime-loaded
`rune:steamworks` package. The game owns its App ID, achievement definitions,
and Steam depot staging. [Steamworks setup](docs/steamworks.md)

Existing games keep their copied entry points and build helpers. Adopt
`rune.init_project()` and compare both helpers with the current template to use
this workflow. Explicit `rune.init(path)` still resolves relative paths from the
caller's working directory, then retains an absolute project/resource root.
Pass `game.project_directory` to `r3d_bridge.init`, and use
`rune.resource_path(&game, "assets/file.json")` for custom project-relative file
I/O; the returned path is owned by the caller. Save-enabled games already default
to OS user-data storage. Game-owned settings and file logging must also use a
writable user location rather than the installed content tree.

To run the template directly from the engine checkout:

```powershell
.\templates\blank_project\build.bat --rune-root . --run
```

## Runtime lifecycle

Check the success flag from `rune.init_project()` or `rune.init(path)` before
creating a renderer or scheduling shutdown. Even a hidden window needs a
working display. See [startup visibility and failure handling](docs/display.md#startup-visibility).

The normal workflow registers components and systems, then lets the engine load
and own the project's startup scene:

```odin
rune.register_system(&game, rune.System{
    name = "movement",
    start = acquire_scene_state,
    ui_update = update_ui,
    fixed_update = update_physics_controls,
    post_physics = handle_physics_events,
    update = update_gameplay,
    post_animation = handle_animation_events,
    pre_draw = draw_background,
    draw = draw_overlay,
    draw_ui = draw_interface,
    on_scene_reloaded = acquire_scene_state,
    shutdown = release_game_state,
})

if !rune.run(&game) {
    fmt.eprintln(rune.last_scene_error())
}
```

The scene loop samples input and the console, polls scene reloads, and calls
`ui_update` before simulation. It then runs fixed-step systems and physics,
post-physics systems, normal update systems, sprite animation, `post_animation`
systems, particles, lifetimes, and audio. Drawing runs `pre_draw`,
automatic 2D scene rendering, `draw`, and gizmos inside the game canvas, followed
by `draw_ui` and the console at native UI resolution. Use `pre_draw` for content
behind the scene, `draw` for game overlays, and `draw_ui` for menus that should
stay sharp when the game canvas is scaled. UI updates and drawing continue
while simulation is paused.
`post_physics` runs after both native physics backends on every fixed step.
Use it for contact/sensor events so a frame containing several steps does not
skip intermediate events. Use `game.fixed_delta_time` in fixed-step callbacks
and `game.delta_time` in normal updates.
`rune.run(&game, on_update, on_draw)` remains available as a low-level callback
loop for focused utilities and probes that intentionally do not use an
engine-owned scene or registered systems.

Change the engine-owned scene from a system with a project-relative path:

```odin
if !rune.change_scene(game, "scenes/level_2.scene.json") {
    fmt.eprintln(rune.last_scene_error())
}
```

Without configured saves, the new scene is loaded before the current one is
disturbed. Rune then runs system shutdown callbacks, destroys the old World, installs the new World, and
runs start callbacks. A load failure leaves the current scene running.

With saves configured, `change_scene` queues a transition for the next frame
boundary, preserving per-scene progress. Check `last_save_result` for completion;
revisited scenes invoke `on_save_restored`. See [checkpoint saves](docs/save-load.md).

`Transform`, `SpriteRenderer`, `SpriteAnimator`, `MeshRenderer`, `SphereRenderer`, `Camera2D`, `Camera3D`, `AudioListener`, and `AudioPlayer` are data
components. Their behavior stays in Odin systems, rather than turning scene
JSON into scripts.

The engine caps simulation delta time at 0.1 seconds. Native window dragging
can pause a raylib frame loop; capping the resumed frame prevents movement and
physics from jumping across the world. Rendering still pauses while the OS owns
the window-drag operation.

## Registered systems

Systems are ordered Odin behavior over component data. `start` runs after a
scene exists, and `shutdown` runs in reverse registration order before its
World is destroyed. Scene changes therefore receive the same lifecycle as startup and application shutdown.

```odin
rune.register_system(&game, rune.System{
    name = "movement",
    update = movement_system,
})
rune.run(&game)
```

## Runtime console

Development builds include a lightweight developer console. Press the
grave/backtick key (`` ` ``) to open it and `Esc` to close it. Tab completes
registered command names and supported arguments, including live entity IDs and
component names. Matching suggestions appear above the input. Up/Down moves the
highlight, and Enter accepts the highlighted token. Click any visible suggestion
to accept it too; press Enter after acceptance to execute.
Repeated Tab cycles alphabetically, and Shift+Tab cycles backward. Ctrl+Up/Down
browses command history, as does Up/Down when suggestions are hidden. The built-in
`help`, `clear`, and `capture` commands are always available. The console is
rendered after game draw callbacks and registered draw systems, so it remains
visible over both 2D and 3D scenes.

With the console open, left-click a scene object outside the panel to print its
ID, hierarchy, and current component values without changing your command draft.
Amber corner brackets follow its rendered bounds while the console is open.
They draw as a separate debug overlay without changing the object's rendering.
Use `@picked` in entity arguments, for example `inspect @picked Transform` or
`set @picked Transform.position.1 2`. Completion also follows the picked entity.
The alias remains valid after `disable @picked`, so `enable @picked` can restore
it; its brackets hide while it is inactive.
Picking uses active scene cameras and supported 2D/3D geometry; see
[object picking](docs/runtime-console.md#picking-scene-objects) for bounds and
custom rendering limits.

Use `stopwatch start` to show and start a stopwatch. Use `fps on` and
`frametime on` to show live frame cadence. The readouts stay visible when you
close the console. To enable readouts at startup, set `stopwatch`, `fps`, or
`frame_time` in the top-level `timing_overlays` object in `project.json`.
See [timing overlays](docs/runtime-console.md#timing-overlays) for startup
settings and runtime controls.

`capture` saves the current rendered frame to `build/captures/frame-<timestamp>.png`.
Use `capture build/captures/example.png` to choose a PNG path. Paths are relative
to the game's working directory, and parent directories are created as needed.
The capture includes game UI, gizmos, and visible timing readouts. Rune draws the
developer console and picked-object brackets after the capture.
It runs after drawing completes, so the success message means the PNG was saved.
Hidden windows reject capture with `data.error: "capture_window_hidden"`.
Use `window show` and allow any mode transition to settle before capturing.

For local tools or coding agents, enable a command inbox when launching a game:

```powershell
./build/tilemap_2d.exe --console-dir=build/console/tilemap
```

From another terminal, send any registered command through the same dispatcher:

```powershell
.\tools\console.bat --directory build/console/tilemap --command 'help'
.\tools\console.bat --directory build/console/tilemap --command 'capture build/captures/tilemap.png'
```

Add `--json` for structured replies with `ok`, `lines`, and `data`. Commands can
inspect current component values, pause and step simulation, inject input,
validate runtime edits, reload a scene, read logs, and profile CPU timings.
Runtime edits do not save source files.

See [Runtime console commands](docs/runtime-console.md)
for the command reference, repeatable inspection workflow, and inbox limits.

Register game-specific commands from Odin. Command handlers own the game
behavior; the JSON formats remain declarative. Their names participate in Tab
completion automatically; pass an optional completion callback to
`console.register` to suggest arguments. See
[custom argument completion](docs/runtime-console.md#custom-argument-completion).

```odin
import "rune:console"

spawn_command :: proc(dev_console: ^console.Console, arguments: string) {
    console.info(dev_console, "Spawn requested")
    // Create game entities here.
}

dev_console := rune.developer_console(&game)
console.register(dev_console, "spawn", "Spawn a test entity.", spawn_command)
console.info(dev_console, "Game initialized")
```

Handlers can return structured data with `console.set_result`. It copies values
into frame scratch storage; deferred handlers must set their result on the frame
they finish. `console.read_logs` and `ecs.runtime_component_json` return independent
snapshots using `context.temp_allocator` by default. Pass a longer-lived allocator
to retain a snapshot across frames or scene reloads.

Code can also call `console.execute(dev_console, "spawn")`. Handlers report
failures with `console.error`; local replies contain the command's recent console
output and an `ok` flag. Custom game loops should call `console.update` before
updates and `console.finish_frame` after scene drawing but before `console.draw`
and `EndDrawing`, as both engine-owned loops already do.

The engine-owned loops capture project input while the console is open,
including its opening and closing frames. Gameplay action queries return an
empty state and axes return zero. Opening the console releases and shows the
mouse; closing restores the gameplay cursor mode. After initialization, use
`rune.set_cursor_mode(&game, .captured)` for first-person mouse look, `.hidden`
for a hidden free cursor, or `.visible` for a visible free cursor. Changes while
the console is open take effect when it closes. `rune.cursor_mode(&game)` returns
the desired gameplay mode. Raw raylib input remains available, so systems
reading it directly must handle console focus themselves. Custom loops should
call `input.capture` after input and console updates whenever the console was or
is open that frame. See [console cursor ownership](docs/runtime-console.md#cursor-ownership)
for custom loops and direct raylib cursor calls.

Runtime asset failures are written to stderr and copied into this console. The
message identifies the asset type, load or reload operation, source material or
component field, referenced path, and fallback behavior. Repeated failures are
deduplicated until that asset successfully loads again; invalid hot-reload
replacements keep the last working texture, font, material, or model.

## Runtime gizmos

Rune includes a small debug visualization layer for scene data. In projects
using the scene-owning `rune.run`, gizmos are disabled by default; press `F3` to toggle
them at runtime. The overlay can
draw transform axes, active and inactive cameras, 2D and 3D collision bounds,
tilemap solid cells, audio listener/player ranges, and light positions,
directions, ranges, and spot cones. It renders after
registered draw systems and before the developer console.

Use `navmesh on` in the console to show baked 3D navigation surfaces and triangle
edges, or `navmesh on navigation` to select a stable `NavMesh3D` scene entity ID.
Walkable triangles are cyan and blocked triangles are red. `navmesh off` hides
them; `navmesh` reports the current setting. Navigation display is disabled by
default and independent of F3, so it can be shown without other gizmos. Disabled
entities and unavailable meshes are skipped; asset reloads and runtime blocking
are reflected each frame. The scene loop uses the active `Camera3D`.

F3 and navmesh gizmos use raylib's global clip planes. They can differ from
the R3D grid and collider overlays when the active camera overrides
[`near` or `far`](docs/components.md#camera3d). Keep scene depth available
when these gizmos should be occluded by world geometry.

Projects can set the startup defaults in `project.json`:

```json
"gizmos": {
  "enabled": false,
  "transforms": true,
  "cameras": true,
  "physics_2d": true,
  "physics_3d": true,
  "tilemaps": true,
  "audio": true,
  "lights": true,
  "navmeshes": false,
  "navmesh_entity": "",
  "transform_size": 24
}
```

Callback-based examples can draw the same overlay explicitly:

```odin
rune.draw_gizmos(game, &world)
```

With a custom camera, call `gizmos.draw_navmeshes_3d(&world,
game.gizmos.navmesh_entity, game.gizmos.navmesh_runtime_entity)` inside that
camera's `BeginMode3D`/`EndMode3D` block
when `game.gizmos.navmeshes` is true. Import `rune:gizmos` for this helper.

## Tweening and easing

`rune:tween` is a small code-only utility for transient interpolation such as
camera motion, UI fades, and gameplay feedback. It is not a scene component:
JSON continues to describe initial state, while Odin systems decide when a
tween begins. Create and update tween instances from a game's update callback
or registered update system.

```odin
import "rune:tween"

move := tween.make(0.35, tween.ease_out_cubic)

// In an update callback:
tween.update(&move, game.delta_time)
position := tween.value_vec2(&move, {0, 0}, {300, 120})
```

The package supplies linear, sine, quad, cubic, quart, back, bounce, and
elastic easing functions, along with scalar, 2D-vector, 3D-vector, and float
RGBA color interpolation. Set `mode` to `.Restart` or `.Ping_Pong` and
`repeat` to the number of additional passes (`-1` repeats indefinitely) when
needed. Run its non-windowed validation with:

```powershell
odin run tools/tween_validation -linker:msvc -collection:rune=rune "-out:build/tween_validation$exe"
```

The runnable [`tweening_2d`](examples/tweening_2d) example loads an orb from
scene JSON, then uses a ping-pong tween to animate its position and color.
Left-click to cycle through easing equations:

```powershell
odin run examples/tweening_2d -o:none -linker:msvc -collection:rune=rune "-out:build/tweening_2d$exe"
```

[`scene_transition_2d`](examples/scene_transition_2d) demonstrates replacing
the runtime `World` with another JSON scene. A left click fades to black,
loads the next scene, then fades back in:

```powershell
odin run examples/scene_transition_2d -o:none -linker:msvc -collection:rune=rune "-out:build/scene_transition_2d$exe"
```

[`third_person_3d`](examples/third_person_3d) demonstrates a code-driven
third-person controller: the player and active camera are separate JSON
entities, while Odin moves the player relative to camera yaw and updates the
follow camera. It uses the same `CharacterController3D` capsule motor and movement
course as the first-person example: ramps, stairs, a crawl tunnel, a moving
platform, and a pushable crate. Use WASD to move, Space to jump, Shift to sprint,
Ctrl to crouch, and the mouse wheel to zoom. Hold the left mouse button to orbit
the camera, or the right mouse button to orbit and turn the player. The visible
character follows the motor's crouch height; the camera pulls inward around
obstacles. See the [example guide](examples/third_person_3d/README.md) for tuning.

```powershell
odin run examples/third_person_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/third_person_3d$exe"
```

[`planetary_3d`](examples/planetary_3d) takes the same built-in capsule motor
around four sculpted icosahedron planetoids. Walk on their undersides, hold jump
at golden launch markers to cross gravity wells, and push rolling Box3D props.
It includes a gravity-following third-person camera, footsteps, and landing audio.
See the [Pocket Planets guide](examples/planetary_3d/README.md).

```powershell
odin run examples/planetary_3d -o:none -linker:msvc -collection:rune=rune -out:build/planetary_3d.exe
```

## Clay UI

`rune:ui` adds optional Clay layouts, styled buttons, sliders, dropdowns,
single-line and multiline text editing, scroll panels, images, pointer capture,
and keyboard/gamepad focus. Build UI in `System.ui_update`, which continues while
gameplay is paused, and draw it in `System.draw_ui`. The
[Clay UI guide](docs/ui.md) covers input ownership, fonts, lifecycle, and the
resizable pause-menu example:

```powershell
odin build examples/clay_ui -o:none -linker:msvc -collection:rune=rune -out:build/clay_ui.exe
./build/clay_ui.exe
```

## Entity activation, shapes, and lifetimes

Scene/prefab entities accept `"enabled": false`. `ecs.set_enabled` suspends an
entity and its descendants while preserving data; normal queries, rendering,
physics, and built-in simulation honor the effective setting. Audio pauses and
resumes through its regular update. Console `enable` / `disable` commands expose
the same runtime control.

`ShapeRenderer2D` renders filled or outlined rectangles and circles without
textures. `Lifetime` destroys an entity and its children after a configured
number of simulation seconds, suspending its countdown while disabled or paused.
See the [feature guide](docs/entity_features.md) and
[Shapes 2D example](examples/shapes_2d/README.md).

## 2D particles

For scene-owned visual effects, `ParticleEmitter2D` provides continuous emission,
Odin-triggered bursts, randomized lifetime and velocity, gravity, size/color
fades, and optional textures with additive blending. The engine updates and
renders particles automatically through the active 2D camera. See the
[particle API and example](docs/particles.md).

## 3D particles

For code-owned effects, `rune:particles` provides fixed-capacity `Pool3D` storage
for world-space bursts. Game code advances the pool during simulation and lends
its live particles to the renderer. The r3d bridge supports additive HDR spheres
and instanced, alpha-blended billboards with depth testing and scene post processing.
A raylib-only drawing path is also available. These pools have no ECS component
or automatic engine update. See [3D particle bursts](docs/particles.md#code-owned-3d-bursts)
for emission, drawing, and ownership rules.

## Generic object pools

[`rune:pool`](rune/pool/pool.odin) provides reusable storage for engine internals
and game-owned Odin values such as bullets, particles, or transient work items.
It is independent of raylib and the ECS. It does not activate/deactivate entities
or instantiate prefabs; those lifecycles remain the caller's responsibility.

```odin
import "rune:pool"

Bullet :: struct {
    position, velocity: [2]f32,
    life: f32,
}

bullets: pool.Pool(Bullet)
if !pool.init(&bullets, 32, .Fixed) { return }
defer pool.destroy(&bullets)

handle, spawned := pool.acquire(&bullets, Bullet{life = 2})
if spawned {
    bullet := pool.get(&bullets, handle)
    bullet.position = {10, 20}
    pool.release(&bullets, handle)
    assert(pool.get(&bullets, handle) == nil)
}

// Start a fresh cursor for each traversal. Releasing the current item is safe.
cursor := 0
for {
    bullet, handle := pool.next(&bullets, &cursor)
    if bullet == nil { break }
    bullet.life -= dt // Your update callback's delta time.
    if bullet.life <= 0 { pool.release(&bullets, handle) }
}
```

- `init` takes an initial capacity, a growth policy, an optional `cleanup`
  callback, and an optional allocator. Initialize a zero-valued or destroyed
  pool; a second initialization of a live pool fails.
- `.Fixed` (the default) makes `acquire` return `false` when full. `.Double`
  grows on exhaustion, starting at 16 slots for an empty pool. `reserve` can
  explicitly increase either pool's capacity. Allocation failure leaves
  existing values and handles intact.
- `acquire` accepts an initial value or defaults to a zero value. `get` returns
  a borrowed pointer, or `nil` for an invalid handle. `release` returns `false`
  for stale handles, handles from another pool, and double releases.
- `count` reports live values; `capacity` reports allocated slots. `clear`
  releases all live values and retains capacity. `destroy` also frees storage
  and is safe to call repeatedly. Old handles stay invalid after reinitializing.

Acquire/release reuse free slots in O(1), with no pool allocations until growth
is needed. Iteration scans O(capacity) slots and does not allocate. Handles
survive growth; **borrowed pointers do not**. Fetch a pointer again after any
operation that grows the pool. Release, clear, and destroy also end the lifetime
of pointers to the affected values. Releasing another slot does not move live values.
Do not acquire, reserve, clear, or destroy the same pool during iteration.

The pool shallow-copies values and zeroes them on release. For values owning
strings, slices, maps, or native resources, supply `cleanup = your_cleanup_proc`
with signature `proc(value: ^Your_Type)`, or release those resources yourself
before returning the slot. The callback runs once per live value on release,
clear, or destroy; it must not mutate the same pool and must use the allocator
appropriate to its resources. Failed acquisition leaves ownership with the
caller. Pool backing storage always uses the allocator saved by `init`.

Do not copy an initialized pool or mutate its implementation fields. Stored
values must tolerate relocation when storage grows (avoid pointers into their
own inline fields). Pools require external synchronization if shared between
threads. Pool handles are runtime-only and should not be serialized to JSON.

[`asteroids`](examples/asteroids) uses 32 fixed bullet slots and a particle pool
starting at 256 slots with automatic growth. Restart clears both pools; scene
reload and shutdown destroy them. These demonstrate reusable gameplay storage;
the asteroid entities continue to use the existing ECS lifecycle.

The headless validator checks allocation-free reuse, exhaustion, stale and
foreign handles, growth, release during iteration, cleanup, and allocation
failure. It is also discovered automatically by `.\tools\validate.bat`:

```powershell
odin build tools/pool_validation -linker:msvc -collection:rune=rune -out:build/pool_validation.exe
./build/pool_validation.exe
```

## Project 3D settings

Rune also provides an optional shared CPU worker pool:

```json
"jobs": { "worker_count": 3, "queue_capacity": 256 }
```

The default worker count is `0` (disabled). Counts from 1 through 32 create
that many additional background threads; queue capacity accepts 1 through 4096
and defaults to 256. This pool is independent of Box3D's native workers.
The scene loop uses it for batches of 3D path queries and large 2D particle
updates. Forward
`worker_pool = game.worker_pool` to `r3d_bridge.init` for parallel terrain mesh
preparation, detail scattering, skeletal pose evaluation, and billboard
preparation, or pass it to
`geometry.surface_chunks` for procedural meshes. Each batch joins before the
owning thread applies results;
World writes and GPU uploads retain their existing lifecycle. See
[CPU jobs](docs/jobs.md) for ownership, backpressure, and standalone use.

Configure Box3D workers and R3D shadow map sizes in `project.json`:

```json
"physics_3d": {
  "worker_count": 4
},
"render_3d": {
  "shadows": {
    "directional_resolution": 4096,
    "spot_resolution": 2048,
    "omni_resolution": 2048
  }
}
```

`physics_3d.worker_count` accepts 1 through 32, including the calling thread.
The default is 1; larger values use Box3D's internal worker scheduler. Engine
scene loading, changes, reloads, and save restoration apply it to each new
World. It does not parallelize gameplay systems or Box2D. See
[physics configuration](docs/physics.md).

Shadow resolutions accept integer pixel sizes from 2 through 8192, with the
defaults shown above. Hardware may clamp sizes to its texture limit. Forward
the loaded settings when initializing the separately owned 3D renderer:

```odin
bridge, ok = r3d_bridge.init(game.project_directory,
    rl.GetRenderWidth(), rl.GetRenderHeight(), settings = game.project.render_3d,
    worker_pool = game.worker_pool)
```

The three-argument bridge initializer retains the defaults. These settings take
effect during initialization; restart the game after changing project settings.
See [shadow maps](docs/shadows.md) for global allocation and per-light controls.

## Project display settings

High-DPI rendering is enabled by default. Configure `window.mode` as `windowed`,
`borderless`, or `fullscreen`, and set `window.resizable` to enable resizing.
The engine fits the initial window to the desktop and restores its geometry
after runtime mode changes. See [display settings](docs/display.md) for JSON,
runtime APIs, coordinate conventions, and the `window` console command.

For a game settings menu, use `rune.set_window_display` to choose a monitor
and size at runtime. See [choosing a monitor and size](docs/display.md#choosing-a-monitor-and-size)
for monitor indices, fullscreen resolutions and ownership of the mode list.

Set `window.hidden` to `true` for console-driven runs that stay hidden through
startup and the engine loop. Use `rune.set_window_hidden(&game, hidden)` or
`window hidden` / `window show` at runtime. A hidden window retains its graphics
context and still requires a display backend; see
[persistent hidden windows](docs/display.md#persistent-hidden-windows) for
fullscreen handling, capture requirements, input, and pacing limits.

Set `window.vsync` to `true` to request display-synchronized buffer swaps.
It defaults to `false` and does not impose a 60 FPS cap. `window.target_fps`
sets an independent software cap and defaults to `0` (uncapped). For example,
`"vsync": true, "target_fps": 0` requests V-Sync without a software cap.
Use `rune.set_vsync(&game, enabled)` and `rune.set_target_fps(&game, fps)` during
update or between frames to change these settings without changing the loaded
startup settings. Driver/compositor settings can override synchronization;
a software cap alone does not prevent tearing.

The window title includes a one-second average FPS counter, for example
`My Game | 60 FPS`. Set `window.show_fps` to `false` in `project.json` to disable
it. FPS uses elapsed wall time, including frame limiting and window stalls.
Use `timing_overlays.fps` to enable the separate in-game readout at startup.

Engine-owned loops reset and reuse a frame scratch arena after each frame.
Values allocated with `context.temp_allocator` during update/draw callbacks
(including ECS query results) must be copied to persistent storage if needed
in later frames. Custom loops are responsible for their own scratch lifetime.

`project.json` can set the window clear color as an RGBA byte array. Projects
without this field retain the default white background.

```json
"background_color": [48, 48, 48, 255]
```

Enable raylib's 4× MSAA hint for smoother geometry edges before the window is
created:

```json
"window": {
  "msaa_4x": true
}
```

The default is `false`. MSAA availability is platform and graphics-driver
dependent; raylib falls back when the requested framebuffer cannot be created.

## Input actions

Projects can set `input` to an input mapping JSON file, or omit it or leave it
empty when mapped input is unnecessary. When a path is supplied, the engine loads
and validates it during initialization, then samples its bindings before frame
updates. Actions support one or more keyboard, mouse-button, or
gamepad-button bindings; axes combine two named actions into a signed value
or sample mouse movement and gamepad axes. Action edges follow the combined
held state, so releasing a button on one device while another still holds
the action does not release it. Disconnecting a held controller releases its
actions when no other binding remains held.

```json
{
  "actions": {
    "move_left":  [{ "type": "keyboard", "key": "A" }],
    "move_right": [{ "type": "keyboard", "key": "D" }],
    "jump": [{ "type": "gamepad_button", "button": "A", "gamepad": 0 }]
  },
  "axes": {
    "move_x": { "negative": "move_left", "positive": "move_right" }
  }
}
```

Query the state from an update system. `is_down`, `pressed`, `released`, and
`strength` apply to actions. Action-pair axes return values from `-1` to `1`;
mouse-delta and mouse-wheel axes return movement values and are not normalized.

```odin
import "rune:input"

move_x := input.axis(rune.input_state(game), "move_x")
if input.pressed(rune.input_state(game), "jump") {
    // Start a jump.
}
```

Keyboard names currently include letters, digits, arrows, `SPACE`, `ESCAPE`,
`ENTER`, `TAB`, `BACKSPACE`, shift, and control. Mouse buttons use `LEFT`,
`RIGHT`, or `MIDDLE`. Gamepad buttons use readable names such as `A`, `B`,
`X`, `Y`, `DPAD_UP`, `LEFT_BUMPER`, `LEFT_TRIGGER`, `RIGHT_TRIGGER`, and `START`.
The trigger button names provide discrete actions; trigger axes remain available
for analog values. See [gamepad input](docs/gamepads.md) for mappings, menu
navigation, camera controls, diagnostics, and the default hold-START exit.
Games can opt in to [gamepad cursor auto-hide](docs/gamepads.md#device-activity-and-cursor-visibility)
with `rune.set_gamepad_cursor_auto_hide(&game, true)`: gamepad activity hides a
free pointer, and mouse use reveals it, including in menus and the console.

## Runtime key rebinding

Game code can replace an action's keyboard binding at runtime. This preserves
any mouse or gamepad bindings declared for that action, and axes automatically
use the new action state on the next input update.

```odin
controls := rune.input_state(game)
if input.rebind_keyboard(controls, "move_left", "LEFT") &&
   input.rebind_keyboard(controls, "move_right", "RIGHT") {
    input.save(controls) // Writes the JSON input file loaded by the project.
}
```

Saving retains an existing `$schema` pointer and writes only the fields relevant
to each binding type. Controller bindings survive keyboard rebinding.

The runnable [`runtime_rebinding`](examples/runtime_rebinding) sample starts
with Left/Right arrow movement in the checked-in mapping. Press `R` to switch
between arrows and `A`/`D`; each change is saved to `input/default.input.json`,
and later launches use the saved keys:

```powershell
odin run examples/runtime_rebinding -o:none -linker:msvc -collection:rune=rune "-out:build/runtime_rebinding$exe"
```

Mouse motion can be exposed as an axis using `"type": "mouse_delta"` and
`"axis": "x"` or `"y"`. Its value is the mouse movement sampled for the
current frame; optional `scale` and `invert` fields may be provided. For
example, `{ "type": "mouse_delta", "axis": "y", "invert": true }`
reverses vertical mouse movement.

Analog gamepad axes use `"type": "gamepad_axis"`, an axis name (`LEFT_X`,
`LEFT_Y`, `RIGHT_X`, `RIGHT_Y`, `LEFT_TRIGGER`, or `RIGHT_TRIGGER`), and an
optional `gamepad` slot (default 0). For example:

```json
"pad_move_z": { "type": "gamepad_axis", "axis": "LEFT_Y", "invert": true, "deadzone": 0.18 }
```

Values are signed and bounded to `[-1, 1]` before optional `scale` and `invert`.
`deadzone` defaults to 0 and must be in `[0, 1)`; values inside it become zero
and the remaining range is rescaled to retain full deflection. Trigger axes
retain the platform's signed range. Unavailable devices return zero and are
checked every frame, allowing reconnects. `input.capture` gates these axes
along with ordinary actions. Use separate mouse and stick look axes: mouse
values are frame displacements, while stick look should be multiplied by
degrees per second and frame time in game code.

Mouse-wheel input is available as `{ "type": "mouse_wheel" }`; it returns
the wheel movement sampled for the current frame and also supports `scale` and
`invert`. The third-person example uses it to zoom its follow camera.

`third_party/r3d-odin` is pinned to r3d `v0.11.0`. Rune uses the bundled Odin
raylib binding for windowing, input, audio, 2D rendering, and debug overlays;
3D examples now render scene data through `rune/r3d_bridge`.

R3D 0.11 converts authored light colors from sRGB to linear for lighting, so
colored lights may look different after the upgrade. Rune's public shadow update
`interval_ms` remains in milliseconds; its bridge converts to R3D's seconds.

## Run the example

From the repository root on Windows:

```powershell
odin run examples/hello_world -o:none -linker:msvc -collection:rune=rune "-out:build/hello_world$exe"
```

The example initializes from `project.json`, registers its gameplay component
and draw system, then calls `rune.run(&game)` to load and run the configured
startup scene, `scenes/main.scene.json`.

## Project validation

Use the non-windowed validator before running a project. It follows
the startup scene and its prefabs, checks entity IDs and layers, confirms
referenced input, material, and asset files exist, validates model material-slot
overrides, and rejects texture formats unavailable in the bundled raylib build.
Failures are reported as `file: $.json.path: message`.

```powershell
odin run tools/project_validator -linker:msvc -collection:rune=rune "-out:build/project_validator$exe" -- examples/hello_world/project.json
```

The project path is optional and defaults to the hello-world example. Runtime
project and scene loading use the same structural validation before creating a
window or world.

`rune.init` owns its loaded project and input data and releases both during
`rune.shutdown`. Standalone tools that call `rune.load_project` or `input.load`
directly must pair them with `rune.destroy_project` or `input.destroy`.

## Custom components

`rune.init` automatically creates the component registry and registers the
built-ins. Register gameplay components with an Odin struct before loading a
scene. Rune reflects the struct to validate and deserialize the matching JSON
component, while game code continues to own all behavior.

```odin
Health :: struct {
    current: i32,
    maximum: i32 `json:"max"`,
}

ecs.register_component(
    rune.component_registry(&game),
    "Health",
    Health,
    Health{current = 100, maximum = 100},
    "Hit points for damageable entities",
)
```

An untagged field uses its exact Odin member name; a `json:"..."` tag overrides
that name. Omitted properties retain registered defaults and unknown properties
fail validation. Scene loading also rejects unregistered component names, so a
misspelling cannot silently create a new component. Deliberately untyped data
uses the explicit `ecs.register_data_component` compatibility API.

All built-ins have typed Odin data; see the
[complete component reference](docs/components.md). Single-instance components
support `ecs.get`, `ecs.set`, and `ecs.add`; `AudioPlayer` uses named instances
with `ecs.get_audio_player` and `ecs.set_audio_player`. Cameras use their entity's
`Transform` for their position; only one camera of a given kind should be
active at a time. Custom-component systems can read and modify `Transform` by
entity ID:

```odin
transform, ok := ecs.get(&world, entity, ecs.Transform)
if ok {
    transform.position[0] += speed * dt
    ecs.set(&world, entity, transform)
}
```

Queries resolve serialized names from registration and match component sets
without repeating strings:

```odin
for entity in ecs.query2(world, ecs.Transform, Mover) {
    transform, _ := ecs.get(world, entity, ecs.Transform)
    mover, _ := ecs.get(world, entity, Mover)
}
```

`ecs.destroy_entity` recursively removes an entity, its children, components,
audio instances, and native physics bodies. For bulk cleanup,
`ecs.destroy_entities(world, roots)` removes overlapping subtrees once using one
hierarchy snapshot and returns the total removed; automatic `Lifetime` expiry
uses this batch path. See [entity lifetimes](docs/entity_features.md#lifetime).
`ecs.change_version` and
`ecs.changes_since` expose added, changed, and removed components from scene
reload, runtime creation, setters, simulation, and destruction. The latest
change per entity/component is retained. Both `ecs.set` and named setters such
as `ecs.set_transform` record one change for each successful write. A value-only
reload records one change per changed component, including grouped audio
instances. Invalid writes leave the value and change version untouched.

Custom components containing ordinary numbers, booleans, fixed arrays, and
nested structs update in place without allocations or JSON conversion. Custom
components with strings, collections, or JSON field tags use owned replacement
storage, released on the next successful replacement or removal. Repeated writes
do not accumulate old values until scene shutdown.

`ecs.get` returns a struct copy. Its strings and collections borrow component
storage: treat them as read-only and reacquire them after a successful write,
removal, or reload of that component. To change a collection, provide your own
replacement; `ecs.set` copies it before releasing the previous value. Use
`ecs.runtime_component_json` with an appropriate allocator for a retained snapshot.

JSON is validated before committing a value. Typed setters share the value
constraints for transforms, physics, animation, and audio without converting
gameplay updates to JSON. Motion and supported body settings update existing
native bodies in place; scale, collider, and fast-rotation construction changes
rebuild the affected body. Physics simulation records its resulting changes
without feeding them back through the native update path.

Authored edits preserve character-controller solver state and animation playback
progress. Changing an animator's asset, clip, or autoplay setting resets playback;
changing speed does not. Typed gameplay setters can explicitly change controller
solver state. Use the setters for component writes: direct assignments to World
storage bypass validation, notifications, and cache updates.

Typed World-wide system state can live in `ecs.add_resource` / `ecs.resource`
instead of globals.

## Audio component data

`AudioListener` selects the scene audio reference point and normally belongs on
the active camera entity. `AudioPlayer` belongs on entities that emit sounds.
Rune includes `master`, `music`, `sfx`, `ui`, `dialogue`, and `ambience`. Use
`"bus": "dialogue"` for speech or `"bus": "ambience"` for background sounds.
Players default to `sfx`. To add more buses, include a list such as
`"audio_buses": ["weather", "footsteps"]` in `project.json`.
See [custom buses](docs/audio-mixer.md#custom-buses) for mixer controls.
Sound paths are project-relative; Odin audio systems own playback commands.
Each named player accepts a single `sound` or an arbitrary-length `clips` list.
Lists choose one entry at random per play by default. Set `sequential: true` to
play multiple clips in order. Buffered one-shots load on demand and share the
player's `max_voices` limit. The runtime honors `play_on_start` and `looping`.
Music formats use streamed playback. Audio files are not timestamp-polled for
hot reload; changing a player's sound path or clip list replaces its cache when serviced.
Spatial players use world-space distance attenuation and listener-relative
stereo panning. A camera listener uses its explicit view direction and up;
standalone listeners use their composed Transform orientation. See
[spatial audio](docs/audio-mixer.md) for distance ranges and playback behavior.

```json
"AudioListener": { "active": true }
```

```json
"AudioPlayer": {
  "bell": {
    "sound": "assets/audio/bell.wav",
    "volume": 0.75,
    "pitch": 1.0,
    "random_volume": 0.1,
    "random_pitch": 0.05,
    "max_voices": 4,
    "looping": false,
    "spatial": true,
    "min_distance": 1.0,
    "max_distance": 20.0,
    "play_on_start": false
  }
}
```

`AudioPlayer` is repeatable: every instance requires a unique name such as
`bell`, `shoot`, or `explode`. Pass that name to the playback API.
A nonempty `clips` list overrides `sound`. See the examples and looping behavior
for [random clip players](docs/audio-mixer.md#random-clip-players) and
[sequential clip players](docs/audio-mixer.md#sequential-clip-players).
`random_volume` and `random_pitch` independently sample a variation in the
inclusive range `-amount` to `+amount` whenever playback starts. Final volume
is clamped to zero and final pitch remains positive. Buffered one-shots use up
to `max_voices` simultaneous voices (default 4), preferring an idle voice and
otherwise replacing the oldest. Looping sounds and streamed music use one voice.

Use `ecs.active_audio_listener` and `ecs.set_active_audio_listener` to manage
the selected listener. Scenes should declare one active listener; the ECS does
not require that listener to carry a camera component.

The runnable component-loading example is available at:

```powershell
odin run examples/audio_components -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/audio_components$exe"
```

When using the scene-owning `rune.run`, the engine updates audio automatically. Odin
systems can trigger a configured player explicitly with
`rune.play_audio(game, world, entity, "bell")` and stop it with
`rune.stop_audio(game, entity, "bell")`.

## Entity tags and layers

Entity identity and filtering data are base World metadata, rather than ECS
components. Scene entities may declare an optional `tag` and zero or more named
`layers`. A missing `layers` field puts the entity in the implicit `Default`
layer (bit 0).

```json
{
  "id": "player",
  "name": "Player",
  "tag": "player",
  "layers": ["Gameplay", "Player"],
  "components": {}
}
```

`Default` is built in at bit 0. Projects define only additional names in
`project.json`; their positions must be between 1 and 63:

```json
"layers": {
  "Gameplay": 1,
  "Player": 2
}
```

Normal game code loads through the engine, which supplies the project's layer
table so named layers are validated and resolved into a `u64` mask:

```odin
world, ok := rune.load_scene(&game, scene_path)
```

`scene.load` remains available for standalone tools and resolves the built-in
`Default` layer without project configuration. Tools that load project-named
layers can use `scene.load_with_layers`.

Systems can resolve a scene ID once with `ecs.find_entity_by_id` and cache the
returned runtime handle for that World. IDs are unique when non-empty; names
are display metadata and may be duplicated. Systems can inspect metadata with `ecs.entity_id`, `ecs.entity_name`,
`ecs.entity_tag`, `ecs.has_tag`, `ecs.entity_layer_mask`, and
`ecs.is_in_layer_mask`. Tags are one optional string; layers are a bitmask and
are suitable for later render, camera, and collision filtering.

## Scene-owned rendering

r3d-backed scene rendering walks the entity hierarchy, combines parent and child
`Transform` data, and draws supported 3D render components through
`rune:r3d_bridge`. A normal game system therefore only changes component data;
it does not draw a `MeshRenderer`/`SphereRenderer` itself.

```odin
r3d_bridge.draw_scene_ex(&bridge, &world, rune.asset_manager(game), scene_view)
```

For a single camera, [prop frustum culling](docs/static-geometry.md#prop-culling-and-instancing) can skip
offscreen primitives before material lookup. If only a HUD follows the scene,
the view can also opt into [color-only presentation](docs/post-processing.md#window-presentation).
Keep the default when later draws test against scene depth.

For inspection tools, `r3d_bridge.scene_raycast(&world, origin, translation,
ignore_entity, &bridge)` returns the closest rendered entity, world hit point,
distance, and surface normal along a bounded ray segment. It supports cube,
plane, quad, and sphere primitives plus runtime static meshes, including
render-only decals.
Supplying a bridge also includes imported models already in its cache, using
conservative static bounding boxes rather than mesh triangles or animated poses.
The query never loads models or creates GPU resources; primitive and runtime
static-mesh queries work without GPU initialization. It follows the rendered
hierarchy and enabled state. Terrain, shader displacement, transparency, and
volumes are excluded. See [rendered scene queries](rune/r3d_bridge/scene_query.md)
for cache requirements and the shared CPU picking API.

`MeshRenderer` draws `cube`, horizontal `plane`, and vertical `quad` primitives
through r3d; `SphereRenderer` draws a sphere. `SpriteRenderer` loads a project-relative texture path
through the asset cache and is drawn automatically through the active
`Camera2D`. `SpriteRenderer`, `TilemapRenderer`, and `TextRenderer` accept an integer
`draw_order`; lower values draw first, and equal values use deterministic
entity creation order. Parent transforms are resolved before the global 2D
draw list is sorted. Callback-based loops can still call
`render.draw_scene_2d`.

Missing sprite textures use a shared magenta fallback texture rather than
retrying disk loading every frame.

Validate scene-to-typed-transform loading without starting a game window:

```powershell
odin run tools/component_validation -linker:msvc -collection:rune=rune "-out:build/component_validation$exe"
```

## 3D hello world

The 3D sample loads a JSON scene and shows a rotating cube with a perspective camera:

```powershell
odin run examples/hello_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/hello_3d$exe"
```

## JSON sprite scene

This 2D example loads a stationary `SpriteRenderer` and an active `Camera2D`
from a scene. Its Odin entry point only initializes and runs the engine.
Edit the sprite's position, scale, or texture in `scenes/main.scene.json`
while it runs to see hot reload:

```powershell
odin run examples/sprite_scene_2d -o:none -linker:msvc -collection:rune=rune "-out:build/sprite_scene_2d$exe"
```

## Sprite-sheet animation

`SpriteRenderer` supports a source rectangle, RGBA tint, and horizontal or
vertical flipping. Add `SpriteAnimator` to select a clip from a project-relative
animation JSON asset. Animation assets declare one sprite sheet, its frame
size, and named row-major frame sequences. A clip can optionally set a pixel
`origin`; its frame indices are then local to the grid starting there. This
keeps multiple strips at different sheet positions readable:

```json
{
  "texture": "assets/knight.png",
  "frame_size": [32, 32],
  "clips": {
    "idle": { "origin": [0, 0], "frames": [0, 1, 2, 3], "fps": 6 },
    "run": {
      "origin": [0, 64],
      "frames": [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
      "fps": 12
    }
  }
}
```

Scenes keep only playback intent:

```json
"SpriteAnimator": {
  "animation": "animations/knight.animation.json",
  "clip": "idle",
  "autoplay": true,
  "speed": 1
}
```

Odin systems can call `ecs.play_sprite_animation`,
`ecs.pause_sprite_animation`, `ecs.resume_sprite_animation`, and
`ecs.stop_sprite_animation`. Run the complete example with:

```powershell
odin run examples/sprite_animation_2d -o:none -linker:msvc -collection:rune=rune "-out:build/sprite_animation_2d$exe"
```

The example animates both the coin and knight sheets. Press `Tab` to cycle the
knight through `idle`, `run`, `roll`, `hit`, and `death`; press `Space` to
reverse the coin clip.

## Prefabs

Scenes can instantiate a prefab using a path relative to the scene file. Prefabs
can contain nested prefab references or inherit from a base prefab. `components`
replaces matching component blocks; `component_overrides` merges individual
fields, and `child_overrides` customizes children using local ID paths. Child IDs
become instance-scoped scene IDs such as `player/camera`. `remove_components`
removes inherited components, and `prefab://` asset paths resolve relative to
their authoring JSON file. Nested prefab dependencies participate in hot reload.
See [the prefab guide](docs/prefabs.md) for a controller/camera example, override
rules, stable child lookup, and migration details.

```json
{
  "id": "skeleton_left",
  "prefab": "../prefabs/skeleton.prefab.json",
  "components": {
    "Transform": { "position": [180, 270, 0], "scale": [3, 3, 1] }
  }
}
```

Run the multiple-instance example with:

```powershell
odin run examples/prefabs_2d -o:none -linker:msvc -collection:rune=rune "-out:build/prefabs_2d$exe"
```

Validate prefab scene loading without opening a window:

```powershell
odin run tools/prefab_validation -linker:msvc -collection:rune=rune "-out:build/prefab_validation$exe"
```

## Development hot reload

Configure modified-time polling in `project.json`. These values default to the
following when the block is omitted:

```json
"hot_reload": {
  "enabled": true,
  "poll_interval_ms": 250,
  "scenes": true,
  "prefabs": true,
  "textures": true,
  "models": true,
  "terrains": true,
  "materials": true,
  "animations": true,
  "tilesets": true,
  "navmeshes": true,
  "shadow_profiles": true
}
```

Texture, model, terrain, material, tileset, animation, navmesh, and shadow-profile
reload use their corresponding flags; font reload follows `textures`. Project
settings, input mappings, and audio-file contents are not automatically reloaded.
The normal engine-owned `rune.run(&game)`
workflow watches the active scene automatically. Component-value-only edits
are applied to the existing World; structural edits rebuild it and invoke each
system's `on_scene_reloaded` callback so cached entity handles can be
reacquired. Scene-loaded Worlds track the authored entity IDs, parent relationships,
and component memberships separately from runtime additions. Value-only edits
preserve generated entities, components added by game code, and runtime values
whose authoring data has not changed. Authored entities need non-empty IDs and
must still exist with their authored parents and components. Manually constructed
Worlds without a captured scene baseline use the strict whole-World comparison.

Layer-only edits also preserve entity handles while rebuilding affected native
physics bodies, so the next 2D or 3D query uses the new collision filters.
Queued sprite transitions survive value-only reloads when the animator's asset,
clip, and autoplay settings are unchanged; edits to those settings reset playback.

Advanced callback-based programs that own a World can poll explicitly:

```odin
// Use the same filesystem path passed to scene.load, relative to the working
// directory or absolute; this helper does not prepend the project directory.
if rune.reload_scene_if_changed(game, &world, scene_path) {
    // Reacquire any Entity values cached by this game.
}
```

The helper respects `enabled`, `scenes`, and `prefabs`, and watches the scene
JSON plus transitively referenced prefab files when configured to do so. It returns
`true` only when the World is replaced; successful component-value-only reloads
return `false` and preserve cached handles.

`Entity` values are generation-checked runtime handles. A handle from the old
world is therefore safely rejected after scene reload instead of accidentally
referring to a different entity at the same numeric index. For references that
must survive reload, give the entity a stable JSON `id` and retain an
`ecs.Entity_Ref`:

```odin
// A string literal outlives every World.
player_ref, _ := ecs.entity_ref_from_id("player")

// After a scene reload:
player, found := ecs.resolve_entity_ref(&world, player_ref)
```

`Entity_Ref` borrows its ID string. `ecs.entity_ref` returns an ID owned by the
World, so clone that string into game-owned storage before retaining it across
World replacement, and free the clone when finished. `entity_ref_from_id` also
borrows its argument; the literal above needs no allocation.

Readable IDs such as `"player"` are suitable for hand-authored projects.

## Asset-backed 3D models

`ModelRenderer` loads a model through the project asset cache and renders it
with the entity `Transform` through the active `Camera3D`:

```json
"ModelRenderer": {
  "model": "assets/models/pyramid.obj",
  "material": "assets/materials/pyramid.material.json"
}
```

Material files are project-relative JSON assets. `base_color` tints primitives
and models; `albedo` applies a diffuse texture; `normal` applies a tangent-space
normal map; and scalar `roughness`/`metallic` values map into r3d materials.
Optional [`surface_shader` hooks](docs/surface-shaders.md) animate or customize
these surfaces inside the usual r3d lighting pipeline; `surface_shader_time`
supplies a controllable `u_time` clock in seconds.
The older `texture` field remains an alias for `albedo`:

```json
{
  "base_color": [230, 190, 92, 255],
  "albedo": "assets/textures/stone.png",
  "normal": "assets/textures/stone_normal.png",
  "roughness_texture": "assets/textures/stone_roughness.png",
  "ao_texture": "assets/textures/stone_ao.png",
  "height_texture": "assets/textures/stone_height.png",
  "filter": "anisotropic_8x",
  "mipmaps": true,
  "lod_bias": 0.5
}
```

Material textures default to mipmaps plus `anisotropic_8x` filtering, which is
the normal choice for 3D models viewed at oblique angles. Use `"filter":
"point"` and `"mipmaps": false` only for deliberately pixelated assets. If a
high-frequency texture still shimmers in motion, use a small positive
`lod_bias` value to sample a softer mip level.

Set `"wrap": "repeat"` for seamless textures that tile or scroll outside UV
0..1. `clamp` extends the edge texels; `mirror_repeat` alternates reflected
tiles. The setting applies to albedo, normal, emission, and ORM maps. Omitting
it preserves existing defaults: file maps clamp and procedural maps repeat.

Use PNG, BMP, GIF, QOI, or DDS texture files. The project validator reports
other extensions before the game reaches runtime.

Set `"lighting": true` for normal r3d lighting, or `"lighting": false` for
unlit materials. The r3d bridge maps `albedo`, `normal`, `base_color`,
`roughness`, and `metallic`; separate roughness, metallic, and AO textures are
packed into a runtime ORM texture. Height textures remain authoring metadata
until the renderer gains parallax or displacement support:

```json
{
  "base_color": [230, 190, 92, 255],
  "lighting": true,
  "roughness": 0.42,
  "metallic": 0.08,
  "roughness_texture": "assets/textures/stone_roughness.png",
  "ao_texture": "assets/textures/stone_ao.png",
  "height_texture": "assets/textures/stone_height.png",
  "height_scale": 0.035
}
```

Imported models with UVs and normals render through r3d's material pipeline.

Scenes provide light data with JSON components:

```json
"AmbientLight": { "color": [120, 150, 210, 255], "intensity": 0.18 },
"DirectionalLight": {
  "direction": [-0.45, -1, -0.35],
  "color": [255, 238, 205, 255],
  "intensity": 1.15
},
"PointLight": { "color": [255, 165, 90, 255], "intensity": 2.2, "range": 5 },
"SpotLight": {
  "direction": [0.62, -0.53, -0.59],
  "color": [130, 190, 255, 255],
  "intensity": 3,
  "range": 7,
  "inner_angle": 16,
  "outer_angle": 30
}
```

r3d owns the active light budget and shading path. `PointLight` and `SpotLight`
positions come from the entity's composed world transform, including ancestor
translation, rotation, and scale. `SpotLight.direction` points from the light
toward the center of its cone. The scene bridge currently leaves the rendered
cone angles at R3D's defaults. See [SpotLight](docs/components.md#spotlight)
for the difference between authored angles and the debug gizmo.

Runtime geometry installed with `ecs.set_static_mesh` can use a `MeshRenderer`
with `primitive: "static"` for materials, fallback color, and shadow control.
Supply one `Mesh.uvs` pair per vertex or leave the channel empty for planar
projection. If a separate renderer draws the surface, use
`ecs.set_static_collision_mesh` for collision alone. See
[runtime static geometry](docs/static-geometry.md) for ownership and mesh formats.

`MeshRenderer`, `SphereRenderer`, and `ModelRenderer` can reference materials
with a `material` field. `hot_reload.models` controls modified-time model
refresh, and `hot_reload.materials` controls material JSON refresh. The
built-in `MeshRenderer` and `SphereRenderer` remain useful debug primitives.
For textured camera-facing cards, use `MeshRenderer.primitive: "quad"` and set
the material's `billboard` to `"front"` (full alignment) or `"y_axis"` (preserve
world up). The unit quad lies in local XY, faces +Z, and uses Transform scale X/Y
for width/height. `billboard: "disabled"` is the default for existing materials.
Combine `transparency: "alpha"` with a PNG alpha channel for soft particles,
distant clouds, foliage, or signs. Cards use normal scene occlusion, material
hot reload, and the bridge's shared primitive cache; shadows remain opt-in.
For imported models with multiple material slots, `ModelRenderer.material` acts
as the fallback and `ModelRenderer.materials` can override individual zero-based
r3d material slots:

```json
"ModelRenderer": {
  "model": "assets/models/room.obj",
  "material": "assets/materials/default.material.json",
  "materials": {
    "0": "assets/materials/walls.material.json",
    "1": "assets/materials/floor.material.json"
  }
}
```

An optional `<model path>.materials.json` sidecar supplies shared defaults by
imported slot or mesh for every instance of a model. Component-level `material`
and `materials` settings take priority. Sidecars hot reload along with material
assets. See [ModelRenderer](docs/components.md#modelrenderer).

For live authoring, `assets.set_material_preview` updates all objects using a
material path without writing its JSON file. Previews remain active until
cleared and update existing renderer caches. The authoring tool owns saving;
see [material previews](docs/procedural-materials.md) for lifetime and save order.

The `textured_model_3d` example includes a simple OBJ pyramid and a UV-mapped
crate with a textured, lit material. Press Space to switch scenes and Tab to
inspect the crate's material maps:

```powershell
odin run examples/textured_model_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/textured_model_3d$exe"
```

The bridge is intentionally small for now. Rune scene loading, ECS, input,
orbit camera controls, hot reload, light gizmos, and JSON authoring remain the
engine layer; r3d owns the heavier 3D drawing path.

## Basic 3D collision

`BoxCollider` provides static axis-aligned world collision. `SphereCollider`
provides a conservative sphere-shaped static volume whose radius follows the
largest Transform scale axis. `CharacterController` adds gravity, grounded
state, and jumping while keeping its entity Transform at the camera eye
position. Colliders only interact when their entity layer masks overlap.

```json
"BoxCollider": { "size": [1, 1, 1], "is_static": true }
```

```json
"SphereCollider": { "radius": 0.75, "is_static": true }
```

```json
"CharacterController": {
  "radius": 0.35,
  "height": 1.8,
  "eye_height": 1.6,
  "gravity": 24,
  "jump_speed": 8
}
```

The legacy controller above remains available for existing games. The
[first-person example](examples/first_person_3d/README.md) now uses
[CharacterController3D](docs/character-controller-3d.md), a fixed-step capsule
motor with native Box3D collision, slope/stair handling, and moving supports.

## 2D tilemaps

`TilemapRenderer` draws a JSON grid from a texture atlas. Each non-negative
cell selects a tile ID; `-1` leaves that cell empty. The legacy inline texture
and tile size remain supported, while reusable tilesets keep atlas metadata in
one hot-reloadable file:

```json
{
  "texture": "assets/world_tileset.png",
  "tile_size": [16, 16],
  "tiles": {
    "0": { "name": "grass", "source": [0, 0] },
    "100": {
      "name": "tree_cluster",
      "source": [0, 3],
      "size": [1, 3],
      "collision": {
        "offset": [0, 2],
        "size": [1, 1]
      }
    }
  }
}
```

`source` is the top-left atlas cell. `size` defaults to `[1, 1]` and lets one
sprite span several tile cells. Its map cell is the top-left anchor; leave any
cells underneath the larger artwork empty when it should not overlap another
tile. An optional `collision` rectangle uses the same base-cell units and must
fit inside the visual footprint. Fractional offsets and sizes are supported.

```json
"TilemapRenderer": {
  "tileset": "assets/world.tileset.json",
  "draw_order": -100,
  "grid": [[0, 0, -1], [0, 100, -1]]
}
```

Tilemap layers are ordinary scene entities with separate `TilemapRenderer`
components. This keeps each grid independently editable and lets a scene place
ground at a negative `draw_order`, gameplay sprites at zero, and foreground
tiles at a positive order. A layer may also own its own `TilemapCollider`, so
visual and collision layers can be split without introducing a second map
format.

An active camera can follow a stable scene entity ID declaratively:

```json
"CameraFollow2D": {
  "target": "knight",
  "dead_zone": [180, 120],
  "smoothing": 8,
  "bounds": [0, 0, 1440, 576]
}
```

The dead zone and optional bounds use world units. `smoothing` is exponential
responsiveness per second; zero snaps immediately. Bounds account for the
camera offset, zoom, and viewport size so the view never exposes space beyond
the configured level rectangle. Camera children move with the view, which is
useful for scene-authored HUD text.

<img src="docs/screenshots/tilemap-2d.png" alt="A pixel-art knight exploring a layered tilemap with trees, borders, and a bounded camera" width="720">

Run the example with:

```powershell
odin run examples/tilemap_2d -o:none -linker:msvc -collection:rune=rune "-out:build/tilemap_2d$exe"
```

`TilemapCollider` uses the same grid and blocks IDs in `solid_tiles`. A solid
tile uses its tileset `collision` rectangle when present, or its full visual
`size` otherwise. The map still stores only its top-left anchor. In the example,
only the tree trunk blocks movement, so the knight can move through its canopy
area.
`TopDownController` gives an entity a 2D collision size and movement speed;
game code supplies input deltas to `ecs.move_top_down`, which resolves X and Y
separately for wall sliding. The tilemap example combines these pieces with an
animated knight: use WASD to move, switch between idle and run clips, and
collide with the walls and multi-cell trees.

## Skeletal animation

`ModelAnimator` plays named clips embedded in a `ModelRenderer` asset through
R3D. Each entity owns its playback state while model and clip data are shared.
Call `r3d_bridge.update_animations` from a simulation update callback; the
existing bridge draw functions render the animated pose.
With a borrowed worker pool, the bridge can evaluate independent characters'
CPU poses in parallel and joins before uploading their skin textures. Timelines,
events, resource reloads, and GPU work remain on the owning thread.

See the [animation API and lifetime rules](docs/model-animation.md) and
[skeletal_animation_3d example](examples/skeletal_animation_3d/main.odin) for
pause/resume, seeking, reverse playback, looping, and model hot reload.

## 2D collider offsets and capsules

`BoxCollider2D`, `CircleCollider2D`, and `CapsuleCollider2D` support local `offset`
vectors. Capsules use radius, total height, and a vertical/horizontal axis.
Multiple collider types can share one body with independent sensor settings.
JSON loading, typed setters, runtime edits, queries, events, reload, activation,
and gizmos use the same geometry. See [physics authoring](docs/physics.md) and the
[collider playground](examples/colliders_2d/README.md).

`PolygonCollider2D` adds convex outlines with 3–8 perimeter vertices;
`SegmentCollider2D` adds two-sided edges with local `start`/`end` points.
Both support offsets, sensors, queries, reload, and runtime edits. Try the
[ramps and edges example](examples/ramps_2d/README.md).

`CharacterController2D` adds acceleration, slope limits, capsule ground snapping,
gravity, jumping, coyote time, and jump buffering. Odin supplies movement and
jump requests; JSON stores the settings. Moving platforms carry grounded characters
and transfer velocity on jumps, with support invalidated safely on removal or reload.
Boxes and horizontal segments support JSON `one_way` collision; the controller
can drop through its supporting platform onto lower ground. Crouching preserves
feet, reduces movement speed, and waits for headroom before standing. Optional
`step_height` adds stair/curb traversal with capsule clearance and slope checks.
Jump-release requests support short hops while preserving takeoff platform momentum.
See the [2D controller API](docs/character-controller-2d.md).

`CharacterController2D` also supports opt-in wall sliding and wall jumps, with
independent speeds, moving-wall momentum and an adjustable steering lock.
Opt-in horizontal dashes support queued chains, per-chain cooldowns, direction
changes, ground/air permissions, and configurable gravity. See
[the complete feature controls](docs/character-controller-2d.md#feature-controls)
for tuning and disabling individual movement features.

## Fixed-step 2D physics

Raycasts, exact box/circle/sphere overlaps, sensor colliders, and buffered
contact events are available for both Box2D and Box3D. See
[physics queries and events](docs/physics.md) for the API, ownership rules,
and direct backend access. The [physics_queries_2d example](examples/physics_queries_2d)
demonstrates pickups, interaction rays, proximity queries, and solid contacts.

`RigidBody2D` is an engine-owned JSON component backed by Odin's `vendor:box2d`
package.
The runtime synchronizes its velocity and Transform at a fixed 60 Hz, while
Box2D handles dynamic contacts, friction, and continuous collision. An entity
with a collider but no `RigidBody2D` becomes static collision geometry.

```json
"RigidBody2D": { "gravity_scale": 1.0 },
"BoxCollider2D": { "size": [26, 30] }
```

The scene-owning loop advances physics automatically. Gameplay that controls a
body belongs in a system's `fixed_update`; `grounded` is set after a body lands,
which makes jumping an explicit game-code decision. Callback-based programs may
still call `ecs.physics_2d_update` directly. Run the example and validation:

```powershell
odin run examples/physics_platformer_2d -o:none -linker:msvc -collection:rune=rune "-out:build/physics_platformer_2d$exe"
odin run tools/physics_2d_validation -linker:msvc -collection:rune=rune "-out:build/physics_2d_validation$exe"
```

## Scene text

`TextRenderer` draws font-backed text through an entity `Transform` and the
active `Camera2D`. Fonts are cached with textures and refresh when their file
changes.

```json
"TextRenderer": {
  "text": "WASD: move",
  "font": "assets/fonts/mecha.png",
  "font_size": 18,
  "color": [255, 255, 255, 255]
}
```

## Multiple camera switching

`Camera3D.projection` accepts `"perspective"` (the default) or `"orthographic"`.
For perspective, `fovy` is the vertical field of view in degrees; for
orthographic, it is the visible height in world units. For example:

```json
"Camera3D": { "target": [0, 0.5, 0], "fovy": 6, "projection": "orthographic", "near": 0.1, "far": 120, "active": true }
```

In Odin, set `camera.projection = .orthographic`. Scene rendering and debug
gizmos use the selected projection. Both projections accept `near` and `far`
in world units. An omitted or zero plane inherits its current renderer
default. The resolved range must satisfy `0 < near < far`. See
[Camera3D](docs/components.md#camera3d) for clipping, picking, and culling.

The camera-switching sample has three `Camera3D` entities loaded from JSON.
Press `1`, `2`, or `3` to select the wide, front, or side camera:

```powershell
odin run examples/camera_switching -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/camera_switching$exe"
```

## Orbit camera

`OrbitCamera3D` is a JSON-backed controller for an entity that also has
`Transform` and `Camera3D`. It updates the camera position around a target,
optionally auto-orbits when neither manual orbit nor panning is active, and can
read input axes for yaw, pitch, zoom, and camera-plane panning:

```json
"OrbitCamera3D": {
  "target": [0, 0.75, 0],
  "distance": 8,
  "pitch": 27,
  "auto_yaw_speed": 35,
  "manual_action": "orbit_camera",
  "yaw_axis": "orbit_x",
  "pitch_axis": "orbit_y",
  "zoom_axis": "zoom",
  "pan_action": "pan_camera",
  "pan_x_axis": "pan_x",
  "pan_y_axis": "pan_y",
  "pan_sensitivity": 0.0015
}
```

`pan_action` is the held input action that enables panning; its default empty
string disables panning. Map it to the middle mouse button and map `pan_x` and
`pan_y` to the corresponding mouse-delta axes, as in the
[orbit-camera input mappings](examples/orbit_camera/input/default.input.json).
Panning moves the target in the camera's screen plane and takes priority over
manual and automatic rotation. Its speed scales with target distance and
`pan_sensitivity` (default `0.0015`); the default axis names are `pan_x` and `pan_y`.

Controller orbit uses separate `orbit_x_pad` and `orbit_y_pad` axes while the
same manual action is held. The default speed is 180 degrees/second; `zoom_in`
and `zoom_out` actions zoom at 8 world units/second. Configure their names and
speeds with the fields in the [component reference](docs/components.md#orbitcamera3d).

Projects using the scene-owning `rune.run` update orbit cameras automatically before
registered systems run. Callback-based programs can call
`rune.update_orbit_cameras_3d(game, &world)`. Hold the left mouse button and
drag in the orbit-camera example to control the orbit, middle-drag to pan, and
use the mouse wheel to zoom:

```powershell
odin run examples/orbit_camera -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/orbit_camera$exe"
```

## First-person controller

The [first-person example](examples/first_person_3d/README.md) connects a reusable
`CharacterController3D` motor to game-owned mouse look and a separate camera.
It includes ramps, stairs, a low tunnel, a moving platform, and a pushable crate.
See the [controller guide](docs/character-controller-3d.md) for configuration,
movement requests, runtime state, and local validation.

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/first_person_3d -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/first_person_3d$exe"
```

WASD moves, Shift sprints, Space jumps, and Ctrl crouches. Mouse movement looks
around; Escape releases or recaptures the cursor. F3 shows physics gizmos.

## Solar-system hierarchy

This sample shows nested scene entities and transform inheritance: `Sun > Earth > Moon`.

```powershell
odin run examples/solar_system -o:none -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin "-out:build/solar_system$exe"
```

## Custom component updating a Transform

This example registers the game-defined `Mover` component as an Odin struct:

```odin
Mover :: struct {
    speed: f32,
}

ecs.register_component(
    rune.component_registry(&game),
    "Mover",
    Mover,
    Mover{speed = 120},
    "Horizontal movement speed",
)
```

Untagged fields use their exact Odin member name in JSON, so `speed` maps to
`"speed"`. Use an Odin `json:"..."` struct tag only when the JSON name should
differ. Missing properties retain the registered defaults; unknown properties,
including unknown properties in nested structs, make scene loading fail.

Systems read and update the stored struct without converting through
`json.Value`:

```odin
mover, found := ecs.get(world, entity, Mover)
if found {
    mover.speed = 240
    ecs.set(world, entity, mover)
}
```

When scene hot reload changes a component property, Rune deserializes and
validates a replacement struct, then swaps it into the existing World while
preserving the entity handle.

```powershell
odin run examples/custom_mover -o:none -linker:msvc -collection:rune=rune "-out:build/custom_mover$exe"
```

## Tetris

The `tetris` example is a complete code-driven game using Rune's project,
scene, system, and input APIs. It includes all seven tetrominoes, scoring,
levels, next-piece and ghost previews, pause, and restart:

```powershell
odin run examples/tetris -o:none -linker:msvc -collection:rune=rune "-out:build/tetris$exe"
```

## Skyboxes

Use a `Skybox` component for procedural skies, atmospheric scattering driven by a DirectionalLight, or image/HDR cubemaps through the r3d bridge. Supports rotation, brightness, scene and camera selection, and hot reload. See [skybox authoring](docs/skybox.md) and the [Skybox 3D example](examples/skybox_3d).
