# Game projects, builds, and verification

`RUNE_ROOT` is the Rune checkout; `GAME_ROOT` is the game folder containing
`project.json`. Source/doc paths below are relative to `RUNE_ROOT`. Commands
assume the stated working directory, not the installed skill's directory.
Use the current `toolchain.json` and source as the authority for changing pins.

## Create or identify a game

For a new independent game, use `tools/new_project.bat` or
`tools/new_project.sh`. They copy `templates/blank_project`, local schemas,
scene/input JSON, `publish.json`, `assets.json`, and Windows/Linux build
helpers; they refuse to overwrite an existing destination. The initial scene is
empty, so a window showing only its background is expected. Add an active
Camera2D and drawable entities for Rune's
automatic 2D scene rendering, or explicitly integrate 3D rendering.

Example from `RUNE_ROOT` on Windows, adapting the destination to the request:

```powershell
$runeRoot = (Get-Location).Path
.\tools\new_project.bat --path ../MyGame --name 'My Game'
Push-Location ../MyGame
try {
    .\build.bat --rune-root $runeRoot
} finally {
    Pop-Location
}
```

Equivalent creation/build from `RUNE_ROOT` on Linux:

```sh
rune_root="$PWD"
sh tools/new_project.sh --path ../MyGame --name 'My Game'
cd ../MyGame
sh build.sh --rune-root "$rune_root"
```

For existing games, inspect their own `project.json`, `main.odin`, local schemas,
and build helpers. Check the success flag from `rune.init_project()` before
registering shutdown, initializing a renderer or entering `rune.run(&engine)`.
If window creation returns without a ready window, Rune cleans up startup
resources. Hidden runs still need a graphics context. See `docs/display.md`.
Development binaries in `GAME_ROOT/build/`
find `../project.json` relative to the executable, independently of CWD.
Examples instead commonly initialize `examples/<name>/project.json` from
`RUNE_ROOT` and can import `examples/shared` or neighboring assets. Reuse their
patterns; do not assume copying an example folder produces an independent game.

Ordinary component asset paths are project-relative; the `prefab://` exception
resolves from the authoring JSON file as described in
[gameplay-and-scenes.md](gameplay-and-scenes.md). Keep scenes, textures, sounds,
input mappings, and prefab references within the game's intended layout. Learn
format-specific relative-path rules from its guide and loader. The generator
rewrites `$schema` references to local game schemas; verify those paths when
moving files. `docs/components.md` and `schemas/` describe authorable fields.

For independent audio groups, list custom names in the optional top-level
`audio_buses` array. The project validator checks scene and prefab references
against that list. Existing games with copied schemas need the current
`project.schema.json` and `components.schema.json` for editor support.
See [custom audio buses](rendering-ui-audio.md#custom-audio-buses).

## Build and run the intended source

Install the compiler and native dependencies described in `README.md` and
`docs/linux.md`, matching `toolchain.json`. Initialize the pinned submodules as
documented. Rune's build helpers prepare the recorded R3D compatibility patch;
for manual commands use the appropriate `tools/prepare_r3d.bat` or `.sh` first
when needed. Do not discard expected prepared submodule changes.

For manual compiler commands, use Rune's `tools/odin.bat`, `tools/odin.sh`, or
`tools/odin.ps1` to share the compile lock. On Windows, `-linker:msvc` also selects
a complete installed toolset through `tools/find_msvc.bat`, preserving valid
`VCToolsInstallDir` or developer-shell `PATH` selections and skipping versions
missing the linker or C runtime libraries. No default-toolset metadata is needed;
MSVC and the Windows SDK must still be installed.

Run the game's `build.bat --rune-root <engine>` or
`sh build.sh --rune-root <engine>` from `GAME_ROOT`; `RUNE_ROOT` can also supply
the engine path. Add `--run` to launch after building, `--release` for an
optimized build, and `-- <game arguments>` for runtime arguments when running.
Outputs are `GAME_ROOT/build/game.exe` on Windows and `GAME_ROOT/build/game` on
Linux. Use optimized builds for profiling; optimization does not disable runtime
checks or configured JSON hot reload.

Use `--player` for an optimized Windows/Linux player executable. This adds
`-define:RUNE_PLAYER=true` and `-define:RAYLIB_SHARED=false`; it does not yet
package content. Stage the executable with adjacent `project.json` and the
project's complete content tree, preserving relative paths. Player startup never
falls back to a parent project or CWD. `--player --run` is rejected until staging
is implemented. The profile disables developer console/UI/commands/inbox,
captures, hot reload, engine gizmos, bridge debug grids/collider wireframes, and
FPS title updates, regardless of project settings. Assertions and runtime checks
remain; console diagnostics also reach stderr. Guard command registration
assertions with `when !rune.Player_Build`:
`console.register`, `console.execute`, and `console.enable_remote` return false
in player builds. Runtime console inspection below requires a development build.
See `docs/publishing.md` for the maintained plan and manual staging layout.

## Publish the game

The standalone application lives in `rune_publish/`; `rune_publish/README.md`
documents its direct locked builds, tests, CLI options, and exit codes.
Invoke it through the engine's compatibility launchers:
`tools/publish.bat --project <GAME_ROOT>` or
`sh tools/publish.sh --project <GAME_ROOT>`. Generated games include `publish.json`,
`assets.json`, and their local schemas. The publishing config supplies
ID/title/version/executable, enabled native targets, optional game `licenses`,
and optional build collections, typed defines, and linker flags. Paths are
game-relative. Sibling build-only source collections may use `../`.

The publisher discovers the game files from `project.json`'s startup scene and
input, `assets.json`, and game licenses. Add code-loaded resources and custom data
edges to the catalog. Optional catalog `inputs` hashes detect stale generated
entries. List asset notices under `licenses`. Use `--dry-run` to validate the
planned content before building. See `docs/publishing.md` for catalog and package
manifest semantics. Rune/r3d collections and player/static-raylib flags are reserved and
supplied by the publisher, independently of the game's copied build helpers.
Windows packages also use `-subsystem:windows` and audit the resulting PE GUI
subsystem so launching the player does not create a console window.

The default output is `GAME_ROOT/build/publish/<id>-<version>-<target>/`, plus an
adjacent Windows ZIP or Linux tar.gz. Optional `output_directory` in
`publish.json` sets the parent of both outputs relative to `GAME_ROOT`. Use a
portable path such as `dist` or `build/releases`. `--output` overrides the full
package path. Relative command-line paths resolve from the caller's working
directory. Both outputs must be absent before publishing.
The publisher stages content/notices, validates known references and every
recognized included scene, builds with the cooperative compiler lock, audits
native dependencies, hashes files into `manifest.json`, and creates the archive
before final no-replacement moves. Failed staging remains for inspection.
On Linux the output filesystem must support atomic no-replacement renames;
choose native Linux storage for `--output` if a WSL Windows mount rejects them.
It preserves empty directories and rejects unsafe or missing references, case
conflicts, symlinks, and Windows reparse/junction ancestors.

Engine notices include the private image decoder's license, README, source pins,
and TLS patch under `licenses/rune/third_party/rune-image/`; the manifest records
`third_party/rune-image/sources.json`. Source release exports require both
Windows/Linux AMD64 decoder archives and their rebuild/audit sources. Normal
Odin builds use the checked-in target archive without requiring a native compiler.
See `third_party/rune-image/README.md` and `docs/publishing.md`.

Windows requires MSVC and an official installed AMD64 VC CRT for the bundled
native libraries. The publisher uses `tools/find_msvc.bat` for the game compiler
and finds the CRT in `VCToolsRedistDir` or the installed Visual Studio redist
trees. Use `--windows-runtime-directory` and optional
`--windows-runtime-license` to override CRT discovery. It copies the audited
closure of required, allowlisted CRT DLLs. Linux requires
`flock`, `readelf`, `mktemp`, and `tar`, and defaults to a glibc 2.39 ceiling. Build with a
compatible SDK/sysroot; raising `--glibc-max` records a different requirement and
does not preserve the older baseline. System sonames/C++ symbol requirements
remain target requirements. No extra scripting runtime is required by publishing.

`--odin`/`ODIN` selects the game compiler; the bootstrap launcher needs Odin on
PATH. Both must follow `toolchain.json`. Typed strings use Odin's single-quote
define convention. The tested Windows compiler cannot preserve literal double
quotes inside argument values; the publisher rejects them rather than silently
changing defines/linker flags. Validate custom options on the intended host.

Verify file hashes/archive structure, then move/extract the package and launch
from an unrelated working directory with compiler/checkout paths unavailable.
Exercise scene transitions, prefab/model sidecars, input, writes to user storage,
and the actual rendering path. The manifest's native audit and a successful
build do not qualify older Linux systems, physical hardware, or audible output.
See `docs/publishing.md` for exact commands, config fields, and validation limits.

For Steam achievements, publish the player package normally and stage Valve's
platform redistributable beside the executable in a separate SteamPipe content
directory. Use `build.defines` for any game-owned compile-time App ID. See
`docs/steamworks.md` for the runtime API, launch setup, and Steam verification.

## Declare code-loaded resources

Use `GAME_ROOT/assets.json` to declare bundled resources that the publisher
cannot discover through known authored references. This includes later scene
transitions, prefabs spawned from code, asset-manager calls, `rune.resource_path`,
and direct raylib/OS reads. Update the catalog when those loads change.

To use the same names at runtime, open the catalog explicitly with
`assetcatalog.open(game.project_directory)` and call `load` before passing the
resolved path to an ordinary loader. Keep using paths inside authored JSON.
See `docs/assetcatalog.md` for API and ownership details.

For example, a game that loads a cursor, a later scene, and runtime-selected
enemy textures can declare:

```json
{
  "version": 1,
  "assets": {
    "ui.cursor": "assets/ui/cursor.png",
    "scene.dungeon": "scenes/dungeon.scene.json"
  },
  "directories": {
    "dir.enemies": "assets/enemies"
  }
}
```

Paths are case-correct, portable, and relative to `GAME_ROOT`. Use specific
files for known selections and bounded directories for computed filenames,
since the publisher includes complete directory trees. It follows recognized
scene/prefab/model dependencies recursively and packages the catalog itself.

Use `dependencies` for custom data edges such as a level descriptor referring
to a binary data file. The publisher follows the edge when its source file is
selected. For generated catalogs, update the source declarations and regenerate
the catalog, including any `inputs` hashes. See `docs/publishing.md` for the
catalog format and `rune_publish/catalog.odin` for traversal and hash semantics.

Run the publish launcher with `--dry-run` to check known references and catalog
declarations. Exercise code-driven loading in the packaged game to catch
resources that were never declared.

## Continue development

`rune.init_project(path)` accepts an explicit executable-relative layout;
`rune.init(path)` retains explicit CWD-relative/absolute caller control. Both
retain an absolute `engine.project_directory` after successful initialization.
Pass that root, `settings = engine.project.render_3d`, and
`worker_pool = engine.worker_pool` to `r3d_bridge.init` to apply project shadow
sizes and optional terrain CPU workers. Project `jobs.worker_count` defaults to
zero; `jobs.queue_capacity` defaults to 256. The engine owns and drains the pool
at shutdown, and standalone geometry helpers can borrow it too. See
`docs/jobs.md` for background storage and batch lifetime rules.
Project `physics_3d.worker_count`
defaults to one and is applied by engine scene loading, transitions, reloads,
and save restoration. These settings require game/renderer initialization;
project JSON is not hot reloaded. See `README.md`, Project 3D settings.
Use
`rune.resource_path(&engine, "assets/settings.json")` for game-owned reads and
delete the returned owned path with its allocator. Absolute resource paths and
parent traversal remain supported for tools; this helper is not a package
containment check. Raw relative OS/raylib file reads still depend on CWD.
Configured saves default to OS user-data/game ID/saves; keep custom settings,
rebinding saves, and file logs in writable user storage too. Startup does not
change the process working directory or redirect arbitrary game writes.
The Windows/Linux startup/profile and publishing validation contexts and their
runtime/ABI limits are recorded in `docs/publishing.md`, including extracted
packages and the explicit glibc ceiling used for Ubuntu 26.04 checks.

Use `rune.init_project(defer_window_show = true)` or
`rune.init(path, defer_window_show = true)` to keep asset loading and saved
display preferences hidden. The default is false and reveals before returning.
Built-in scene/callback loops reveal after their first completed `EndDrawing`;
custom loops call `rune.show_window(&engine)` after their first full
`EndDrawing`. It returns success and later calls do nothing, including when the
game deliberately hides the window after startup. During deferred startup,
windowed/borderless changes apply while hidden; exclusive fullscreen waits until reveal because its Win32
transition forces visibility. Query `rune.window_mode(&engine)` for the requested
startup mode, including queued fullscreen; the no-argument query reports native
state. See `docs/display.md` and `rune/core/window.odin`.

For persistent hidden runs, set project `window.hidden` to true (default false).
Both initializers and both engine-owned loops honor it; `show_window` does not
override it. Use `rune.set_window_hidden(&engine, hidden)` or console
`window hidden` / `window show` to change visibility. Mode requests while
persistently hidden are queued; hiding fullscreen leaves native exclusive mode
and remembers the requested mode for reveal. `rune.window_metrics(&engine)` and
the `window` command distinguish native `mode` from `requested_mode` and report
the backend `hidden` flag. This flag is not an independent native visibility
or occlusion measurement.

Hidden runs retain the graphics context and need a working display backend.
The inbox and injected input continue, but physical gamepad input is still
sampled. Hidden/occluded windows may not be V-Sync throttled; use `target_fps`
for a software cap when needed. Fixed paused steps control simulation delta,
not wall time, live input, or frame callbacks. See `docs/display.md`.

For manual Odin commands, use Rune's compiler-lock wrappers
`tools/odin.ps1`, `tools/odin.bat`, or `sh tools/odin.sh`; supply
`-collection:rune=<RUNE_ROOT>/rune` and an output under the game's `build/`.
Manual Windows commands also need `-linker:msvc` with the recorded toolchain;
the wrappers do not add it. Linux omits that flag. Build interactive programs,
then launch the successful output separately to release the compiler lock.

Importing `rune:r3d_bridge` additionally needs
`-collection:r3d=<RUNE_ROOT>/third_party/r3d-odin`. The blank template's current
build helpers supply only the Rune collection. When adding the bridge, update
both game helpers: quote the collection argument using `%engineRoot%` in the
batch helper and `$engine_root` in the shell helper. Follow the current
`examples/hello_3d` build guidance and dependency setup; do not copy its
example-relative asset root into a standalone game.

Generated helpers and schemas are copies. On an engine upgrade, compare the
game's copies with current templates/schemas and deliberately carry over relevant
fixes, including Windows linker changes. Do not assume updating Rune refreshed
files already copied into a game.

## Verify an authored game

Build `tools/project_validator` from `RUNE_ROOT` using the normal compiler wrapper
and flags, then pass the game's `project.json` path to its executable. It follows
startup scene/prefab/asset references without creating a window. Structural
validation cannot prove that registered game-specific component types or
gameplay behavior work: build and run the actual game too. Check registration,
camera selection, missing assets, input mappings, pause, and reload as relevant.

Odin source changes require a rebuild. JSON reload depends on the game's
`hot_reload` settings; invalid reloads must be distinguished from the previously
valid scene remaining visible. With `jobs.worker_count` enabled, the engine
samples asset timestamps on its pool and applies reloads on the owner thread.
Project settings, input mappings, and audio-file
contents are not automatically reloaded: restart or use the supported runtime
API for the specific change. Value-only scene reload preserves runtime values
whose authored data did not change; it does not reset the whole simulation.
See `README.md` (Development hot reload) and `rune/core/core.odin`. Existing
launcher prebuilt binaries may be stale. Record the actual game, source
snapshot, build result, and runtime checks used.

Use focused engine validators only where they help diagnose a game integration
problem; `README.md`, `docs/linux.md`, and `docs/release.md` describe wider engine
checks. Clean up only processes and scratch directories created for the task.
A virtual display is graphics coverage, not proof of physical controller,
desktop GPU, or audible behavior.

In the 2026-10-21 managed Windows sandbox, default temporary directories allowed
test-file creation but denied the atomic rename used by console replies.
Core/console tests passed with process-scoped `TEMP` and `TMP` pointing to a
temporary directory under ignored `build/`. If the same permission error occurs,
verify the failing rename and use that scoped test environment; restore the
variables afterward. Do not treat a sandbox rename denial as a runtime regression.

## Inspect gameplay through the console

Press backtick to open the in-game console. Tab completes case-sensitive command
names and supported arguments; Shift+Tab cycles matches backward. Engine commands
suggest live entity IDs, component names, `set` field paths, input actions and
fixed command options. Matching suggestions appear above the input as you type;
Up/Down moves the highlight without editing the command, and Enter accepts the
highlighted token. Click any visible suggestion to accept that row directly.
Acceptance replaces only the current token and hides the list until an edit or
Tab, so another Enter executes. Ctrl+Up/Down always browses command history;
Up/Down also browses history when suggestions are hidden or unavailable. Completion quotes names
containing spaces when needed.
Each console supports 512 registered commands including built-ins. Check
`console.register` for failure: full capacity, duplicate/invalid definitions,
and overflow allocation failures return `false`. The first 128 commands remain
inline; additional storage uses the current `context.allocator`, which must
outlive the console. Engine shutdown releases it automatically. Standalone
owners call `console.destroy` before closing the graphics context or
reinitializing the console; copied Console values borrow its owned resources.

Custom command names participate automatically; pass an optional
`console.Completion_Proc` to `console.register` for argument suggestions. Its
callback can run during suggestion refreshes and token completion. Keep it a
read-only query of live game state. Request and candidate strings are borrowed for the
current call; do not retain scene pointers or request data across reloads.
Built-in completions do not suggest file paths or arbitrary JSON values. See
`docs/runtime-console.md` and `rune/console/completion.odin` for the controls and
callback contract.

With the console open, left-click a scene object outside the panel to print its
ID, name, hierarchy, and current component values without editing the command
draft or history. Picking uses the attached scene's active cameras and rejects
letterbox bars. A supported 3D hit takes priority over a 2D hit; 2D objects follow
draw order. It remains available while paused, except while a `step`, `profile`,
or local inbox reply (including an entire batch) is pending. Queries use geometry
bounds rather than visible pixels. Amber corner brackets follow the picked
entity's own rendered bounds, independently of F3 gizmos. The native debug overlay draws after game UI and is
excluded from `capture`; it does not change game materials, depth state, or scene
data. Closing the console, clicking empty canvas, replacing the attached scene,
or deleting the entity clears the selection. Disabling the entity or an ancestor
hides its brackets while retaining the selection. See
`docs/runtime-console.md` (Picking scene objects),
`rune/core/debug_picking.odin`, and the picking notes in
[rendering-ui-audio.md](rendering-ui-audio.md#choose-collision-queries-or-rendered-picking)
for supported renderers and custom drawing limits. Callback loops have no
attached scene to pick.

Use `@picked` in entity arguments to `inspect`, `set`, `enable`, `disable`, or
`navmesh on`; it resolves the live selection when the command runs and participates
in entity, component, and field completion. It is reserved before scene IDs.
The alias and completion remain available after `disable @picked`, allowing
`enable @picked` to restore the object's local activation flag. Disabled
ancestors still keep it inactive; brackets return when it is active and visible.
An invalid selection reports an error without changing the scene. Custom engine
commands can query `rune.debug_picked_entity(game)` for a handle plus validity flag.
Do not keep the handle across scene replacement.

Use `stopwatch start` for an elapsed-time readout during gameplay and paused
inspection. `stopwatch stop` freezes the reading, `stopwatch reset` zeros it,
and `stopwatch on` or `stopwatch off` controls visibility independently.
`fps on` and `frametime on` show rendered frame cadence, including frame pacing
and presentation. Use `fps off` and `frametime off` to hide them. Each bare
command reports its current state. These commands apply to the current run.

For development startup defaults, configure the top-level `timing_overlays`
object in `project.json`. The blank project template sets `stopwatch`, `fps`,
and `frame_time` to `false`, which is also the default for omitted fields.
Setting `stopwatch` to `true` also starts elapsed timing during engine
initialization. FPS and frame time appear after their first measurement. Use
`window.show_fps` for the separate title counter. The enabled readouts stay
visible when the console closes and appear in captures from either engine-owned
loop. See `schemas/project.schema.json` for startup settings,
`docs/runtime-console.md` (Timing overlays) for the command reference, and
`rune/core/debug_commands.odin` for the handlers.

The console temporarily shows and releases the mouse, then restores the desired
gameplay cursor mode. After `rune.init`, use `rune.set_cursor_mode(game, .captured)` for first-person
look, `.hidden` for a hidden free cursor, or `.visible` for a visible free cursor.
Mode changes while the console is open update the restore mode; query it with
`rune.cursor_mode(game)`. Opt-in gamepad cursor auto-hide also applies in the
console; mouse use reveals the free pointer again (`docs/gamepads.md`).
Direct raylib hidden/captured modes cannot be distinguished
by its public query, so use Rune's setter for exact restoration. Mapped gameplay
input remains captured through the closing frame and recapture mouse deltas are
discarded. Raw raylib readers must still respect console focus. `rune.begin_frame`
owns this for custom loops; loops calling `console.update` directly use
`rune.sync_console_cursor` before and after it and must handle their own next-sample
mouse-delta suppression. Prefer `rune.begin_frame` for the complete input policy. See
`docs/runtime-console.md` (Cursor ownership) and `rune/core/cursor.odin`.

Use `docs/runtime-console.md` for repeatable runtime inspection without keyboard
focus. Launch the built game from `GAME_ROOT` with an inbox unique to that process:
`build/game.exe --console-dir=build/console/inspection` on Windows, or
`./build/game --console-dir=build/console/inspection` on Linux. Keep the in-game
console closed when testing gameplay input, since its capture suppresses actions.

From a second terminal in `GAME_ROOT`, with `$runeRoot` resolved to `RUNE_ROOT`:

```powershell
$reply = & "$runeRoot/tools/console.bat" --directory build/console/inspection --command 'status' --json | ConvertFrom-Json
$reply.ok
$reply.data
```

On Linux the equivalent helper is `sh "$rune_root/tools/console.sh"` with the
same arguments. Check each reply's `ok` and parse structured `data`; JSON key
order and human-readable log formatting are not contracts. Pass each line below
as a separate `--command` value, or save them as a UTF-8 batch file, adapting
entity IDs and mapped action names:

```text
pause
entities
inspect player Transform
input move_right press
step 5
input move_right release
step 1
capture build/captures/after-step.png
input move_right clear
resume
```

For a saved file such as `build/inspection.txt`, use:

```powershell
$reply = & "$runeRoot/tools/console.bat" --directory build/console/inspection --batch-file build/inspection.txt --json | ConvertFrom-Json
$reply.complete
$reply.ok
$reply.results
```

`--batch-file` and `--command` are mutually exclusive. Batch files accept an
optional UTF-8 BOM, LF or CRLF endings, blank lines, and comment lines starting
with `#` after whitespace. Invalid UTF-8 rejects the whole file.
Each command line is limited to 256 UTF-8 bytes excluding its line ending; its
JSON quotes are literal file content. The file limit is 1 MiB and 4096 physical
lines, including blank/comment lines; a final newline does not add a line.
Overlong or invalid commands fail individually and the queue continues. Files
exceeding the total limits are rejected before execution.

A batch executes at most one command per frame and waits for each command's
final result. The 100 ms idle inbox scan delay does not apply between entries.
Single requests wait for the batch to finish; interactive submission, picking,
and external `console.execute` dispatch are blocked while it runs. The reply
envelope has `ok`, `complete`, `requested`, `completed`, `error`, and `results`;
each entry contains `command`, `ok`, `lines`, and `data`. Check both completion
and success. Failed entries count
as completed; unexecuted commands after an early exit are omitted. An empty
batch succeeds with zero counts and no entries. See `docs/runtime-console.md`
(Batch commands) and `rune/console/remote.odin` for the full protocol.

Use `profile --step [count]` for continuous moving-frame measurements while
paused. It advances one fixed tick per measured frame, preserves frame pacing,
and replies once after the final presentation. The result's `stepped_frames`
confirms the controlled tick count. Release injected movement afterward; use
ordinary `profile` to measure rendering without advancing paused simulation.

Profile results preserve `frame`, `update`, `fixed_update`, and
`render_submission`, and add `physics_3d`, `physics_2d`, `navigation_3d`,
`terrain_sync`, `asset_refresh`, `scene_reload`, and `game_systems`. These are
per-frame elapsed-time summaries with mean, nearest-rank p95, and maximum;
subsystem stages overlap the broad update/fixed/render totals and must not be
added together. Native worker joins remain charged to the calling stage.
Callback-loop custom subsystem calls are only included in their enclosing
`game_systems` callback time. See `docs/runtime-console.md` for exact boundaries.
Use `tools/physics_worker_benchmark/README.md` for an optimized, headless Box3D
comparison with identical initial state, warmup, repeated trials, native-count
and final-pose checks. Keep measured results in ignored `build/`, and distinguish
the fixture's physics-stage speed from a game's total frame time.

`step [--fast] [count]` advances simulation while remaining paused, defaulting to
one tick and accepting 1–600. Normal stepping runs one tick per rendered frame.
`--fast` runs up to eight complete simulation ticks per frame, including fixed
and update systems, animation, particles, and lifetimes; callback loops call
`on_update` per tick. UI, input polling, audio, and rendering remain per frame.
The native software cap is temporarily zero, while `game.window.target_fps`
retains the desired runtime setting. `rune.set_target_fps` during a fast step
updates the cap restored on completion or shutdown, and V-Sync is unchanged.
The tick loop yields early for exit or queued save/load actions. Eight ticks bound
work count, not wall time; absent early yields, N ticks take `ceil(N / 8)`
simulation frames. Normal `step` with runtime cap zero preserves its original
frame cadence while removing software pacing. See `docs/runtime-console.md`
(Fast paused stepping) and the gameplay reference's input timing guidance.

`release` forces an action up; `clear` returns it to physical input. Restore
injected actions and the intended
pause state when done. Open the returned capture path to inspect the completed
frame; its metadata identifies the scene and simulation step. `step`/`profile`
reply after completion. The helper defaults to 10 seconds for single commands
and 300 seconds for batches; `--timeout-seconds` accepts 1–300. A timeout does
not cancel a claimed command or batch. Removing the request before dispatch
prevents repeated polling, not repeated effects from a republished request;
inspect the outcome before retrying.

Console capture requires a non-hidden window. Reveal with `window show` and
allow any queued mode transition to settle before capture; one frame is not a
portable settling guarantee. Capture reads the drawn framebuffer before
presentation and rechecks visibility when the queued request executes. Hidden
requests return `ok: false` with `data.error: "capture_window_hidden"`, write no
PNG, and complete normally for batch ordering. Re-hide after capture if needed.

Batching preserves order and completion boundaries, but changes idle frame
counts. Compare relevant deterministic component values from `inspect` in a
controlled paused simulation. Frame numbers, FPS, profiling, and time-dependent
effects are not byte-identical across transports; `status` is only a summary.
For normal-versus-fast step comparisons, also exclude game logic driven by
frame/UI callbacks, live input, wall time, and other frame services. Injected
edges apply per tick; additional ticks clear cached physical input transients,
but raw raylib frame queries bypass that filtering.

Custom handlers still borrow command arguments for the current call and use
`console.set_result` for frame-scratch results. Deferred handlers set their
result on the completion frame. The batch transport retains its own copy of
each completed entry. Custom loops call `console.update` once per frame,
`console.finish_frame` after game drawing, and, when using engine debug commands,
`rune.stop_debug_console(&game)` before exiting to finalize interrupted commands,
restore a fast-step frame cap, and release batch storage. Engine-owned loops and
shutdown handle this automatically. Standalone consoles use
`console.stop_remote` for transport cleanup; it does not restore engine pacing
state. See `rune/console/results.odin`,
`rune/console/batch.odin`, `rune/console/remote.odin`, and
`rune/core/debug_commands.odin`.

`set` changes runtime fields and `reload` discards runtime scene edits. To persist
an authored edit, change the scene source JSON directly or save it through the
game's level editor. Scene documents remain the source of truth; Rune loads and
instantiates them, and scene export stays outside the engine. Entity inspection
and edits require the scene-owning loop. The low-level callback loop supports
timing overlays, pause and stepping, input, logs, profiling, and captures.
