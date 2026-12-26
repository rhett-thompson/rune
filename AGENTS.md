# Rune agent guidance

For building or modifying games with Rune, use the repository's
[Rune game development skill](.agents/skills/rune-game-development/SKILL.md)
and the reference notes relevant to the task. For Rune tester reports,
regressions, and dependency issues, use the
[Rune bug triage skill](.agents/skills/rune-bug-triage/SKILL.md).
Repository skill copies are canonical; personal installations are not required
to work on Rune.

Use `tools/odin.bat`, `tools/odin.sh`, or `tools/odin.ps1` for manual compiler
invocations to share the compile lock. On Windows, `-linker:msvc` also discovers
a complete installed toolset through `tools/find_msvc.bat`; keep this discovery
in Rune rather than copying it into games.

For native shader changes, follow the pinned patch and rebuild order in
[r3d-shadows](third_party/r3d-shadows/README.md). Relink validators and games
against the rebuilt objects and check driver logs for every requested pass.
The post-processing runtime validator compares tiled distortion and color-only
window presentation against reference pixels at two render scales. It also
exercises forward light list changes and compares direct native FXAA with
intermediate output, including the FINAL effect fallback. Check the geometric
normal write masks against the pinned target lists when changing attachments.
For changes to material defaults or deferred light grouping, run the same
validator's map, alpha-cutout and linear diffuse/specular checks. Keep native
fallback texels and light uniform capacities aligned with the pinned shaders.

Scene documents are the source of truth for authored levels. Game level editors
own creating and saving them; Rune owns validating, loading, and instantiating
them. Keep scene export APIs and console commands out of the engine. Component
serialization, inspection, and checkpoint saves support their documented runtime
uses without making a World the authoring source. See the
[scene authoring boundary](README.md#scene-authoring-boundary).

Standalone tools that load project scenes should pass `project.audio_buses`
to `ecs.init_registry` and `project.layers` to `scene.load_with_layers`.
Keep the bus order consistent with the mixer. See
[custom audio buses](docs/audio-mixer.md#custom-buses).

Keep [navigation state](docs/navigation-3d.md) and
[asset caches](docs/assets.md) on their owners' persistent allocators. On
the pinned Odin toolchain a map created without a capacity can compare nil
before its first insertion even though it has an allocator. Test ownership
across a caller allocator change, frame reset, replacement, and teardown.

Keep startup failure paths independent of a working graphics context. For
per-view camera changes, use the same clip range for culling, depth decoding
and picking. See [display](docs/display.md) and [filtered depth](docs/filtered-depth.md).

For [static geometry](docs/static-geometry.md), preserve optional UVs through
ownership transfers and serialization. Test replacements between visible and
collision-only meshes for stale render and query data.

For terrain layer changes, keep CPU weights, shader sampling and the terrain
schema aligned. Compare CPU queries against base-level weights and check
minified control maps for tile bleed. The renderer packs up to 16 layers into
four custom samplers.
Use the [terrain checks](docs/terrain.md#example-and-checks) to compare painted
and automatic weights with rendered pixels.

Keep this guidance, the relevant skills, and affected reference notes current in
the same change when relevant code or API contracts, ownership or coordinate
conventions, dependency pins or native artifacts, or build/test workflows change.
Also update them when a verified reusable finding adds knowledge or invalidates existing
advice. Retire stale claims, cite current source/documentation paths, and record
the actual validation context and limits. Do not add unverified claims or task
logs.

When gameplay APIs, component/schema defaults, lifecycle/input timing, resource
ownership, project creation/builds, or the recommended examples change, update
the game-development skill and affected notes in that same change. Read only
the references needed for the task rather than every skill or guide.

After updating either repository skill or its notes, synchronize its
corresponding installed personal copy when present. Keep repository guidance
portable and independent of machine-specific paths.
