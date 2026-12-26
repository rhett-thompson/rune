# Runtime static geometry

`rune:geometry` provides finite voxel surface extraction. A `Volume` contains
X-contiguous `[]u8` cells, dimensions, spacing, and origin. Zero is air; other
values index a caller-provided RGBA palette. `fill_box` fills half-open bounds.
`surface` emits outward triangles and greedily merges coplanar faces of the
same color index. Solid/solid boundaries are omitted. The caller owns the
returned `Mesh`. Release it with `geometry.destroy_mesh`, including any UVs.

## Texture coordinates and binary storage

To supply texture coordinates, fill `Mesh.uvs` with one `[2]f32` pair per
vertex, in vertex order. Split vertices at texture seams and where mirrored
UV islands meet so each vertex has a single tangent frame. Coordinates can
tile beyond 0 to 1. Each component must be finite and within -65504 to 65504
because R3D packs the GPU coordinates into half floats. Leave the channel
empty for planar projection. A full channel of zero pairs samples a single
point.

`geometry.encode_mesh(mesh)` returns owned `[]u8` and an error string;
`geometry.decode_mesh(bytes)` returns an owned `Mesh` and an error string.
An empty error means success. Meshes without UVs preserve the RGMS v1 binary
stream with explicit little-endian 32-bit position/normal components, RGBA
colors, and triangle indices. Meshes with UVs use RGMS v2, which inserts two
little-endian 32-bit floats per vertex between the vertex and index blocks.
The decoder accepts both versions. A checksum catches payload corruption. Decoding
checks version, exact length, count limits, finite coordinates, normals,
indices, and degenerate triangles before returning data. Empty meshes are
supported for optional collision or decoration channels. Delete encoded bytes
with `delete` and decoded meshes with `destroy_mesh`. Games can embed the
streams in their own baked-level containers; source fingerprints, materials,
chunk layout, placement, and other game metadata belong to that container.

## Tubes and voxel chunks

`append_tube(&mesh, points, radius, sides=8, color={255,255,255,255})` adds a
capped circular tube along a caller-sampled `[][3]f32` path. Side rings follow
averaged path tangents and retain smooth normals; endpoint caps have separate
flat normals. Callers choose curves, spacing, layout, materials, and collision.
Multiple calls append independent paths to one mesh. The function returns false
without changing existing buffers for invalid/nonfinite inputs, consecutive
duplicate points, reversals, collapsed or folded triangles, or mesh limits.
It also rejects a destination with authored UVs. Append tubes before assigning
UVs so every vertex has a coordinate.
It accepts 2–65,536 points and 3–64 sides. Choose a radius small enough for the
path's bends; open paths and gentle sampled curves work best.

`surface_chunks(volume, colors, chunk_size)` emits independent meshes in
deterministic Z/Y/X order. Chunk sizes are positive voxel counts, anchored at
volume index zero. Each `Mesh_Chunk` carries its coordinate and half-open voxel
bounds; mesh positions retain the volume origin and spacing. Extraction scans
only the occupied bounds of each chunk and omits chunks without exposed faces.
Exposed faces merge within each chunk, with neighbor samples from the whole
volume. Cuts through solid cells produce no internal faces or overlapping caps.
Release the owned array and meshes with `destroy_mesh_chunks(&chunks)`.
The full volume is validated once. The rectangular envelope of occupied chunks
can cover at most 65,536 logical chunks.
Games choose chunk dimensions, material partitions, metadata, and activation.
Each result can use the existing static-mesh API independently.

Pass an optional fourth argument, `pool: ^jobs.Pool`, to extract four or more
logical chunks through `rune:jobs`:

```odin
chunks, ok := geometry.surface_chunks(volume, colors, {16,16,16}, game.worker_pool)
```

The call remains synchronous: workers read the volume/palette and build
independent meshes, then results are gathered in the same Z/Y/X order. Keep
input arrays unchanged until the call returns. Vertices, indices, chunk bounds,
and empty-chunk omission match serial extraction exactly. A nil pool or fewer
than four logical chunks uses the original serial path. Returned dynamic arrays
retain their allocation sources and remain owned until `destroy_mesh_chunks`.
Install meshes into the World afterward on its owning thread. The engine owns
`game.worker_pool`; standalone callers can create and destroy their own pool.
See [CPU worker jobs](jobs.md) for configuration, queue fallback, and lifetimes.

## Render and collision meshes

| Goal | Installation call |
| --- | --- |
| Draw and collide with the same triangles | `ecs.set_static_mesh(world, entity, mesh)` |
| Draw the full mesh and collide with a simpler one | `ecs.set_static_mesh(world, entity, mesh, &collision_mesh)` |
| Draw without a physics body | `ecs.set_static_mesh(world, entity, mesh, collidable=false)` |
| Provide physics for a separately drawn surface | `ecs.set_static_collision_mesh(world, entity, mesh)` |

Rendered sphere sweeps lazily build a CPU BVH of the visible triangles through
`ecs.static_mesh_query_acceleration`. This borrowed data is independent of any
simplified collision mesh and creates no physics body. Repeated queries reuse
it; mesh replacement, removal, entity destruction, and World teardown release
it. Use the setters to replace geometry rather than editing installed buffers.

`ecs.set_static_mesh(world, entity, mesh)` copies validated vertex, index and UV data
and installs static triangle collision. An entity needs a `Transform` with
positive scale and cannot also own Terrain, a native 3D collider/body, or a
character controller. Positions are welded for Box3D edge identification;
render normals/colors remain split. Physics rays and overlaps report component
`StaticMesh`, and CharacterController3D collides with the surface. Effective
activation, positive transform scaling, rotation, parent transforms, and layer
filters follow the terrain transform rules. Queries synchronize these edits
without advancing simulation. Invalid mesh replacements retain the old data.

Pass an optional fourth argument, `&collision_mesh`, to install simplified
collision while retaining the original render mesh. Both meshes are validated
before replacement. Render vertices, indices and UVs use the World allocator.
Box3D copies the collision geometry into its native mesh. The caller may edit or
destroy either input after installation. Rays, overlaps, and character movement
use the supplied collision surface, while the bridge draws the original mesh.
Omitting this argument preserves the shared render/collision behavior.

Use `ecs.set_static_collision_mesh(world, entity, mesh)` when another renderer
already draws the surface. Box3D copies the collision geometry. The caller
can release the input immediately. The static mesh retains no CPU render
buffers, produces no GPU upload or draw, and contributes no triangles to
rendered picks or occlusion. Physics queries and character movement still
use the collider. A replacement releases the previous visible mesh from
the GPU cache on the next scene draw. Use `ecs.set_static_mesh` to restore
visible geometry or `ecs.remove_static_mesh` to remove the collider.

Use `ecs.set_static_mesh(world, entity, mesh, collidable=false)` for render-only
surfaces. This copies and uploads the same mesh data but creates no Box3D mesh
or body, so rays, overlaps, and character movement ignore it. Render-only
mesh edits reuse the current native physics state. Replacing a
collidable mesh with render-only data removes the previous body; replacing it
again with the default options restores collision. A collision mesh cannot be
supplied together with `collidable=false`. Transform and component ownership
restrictions still apply.

The R3D bridge uploads meshes automatically when drawing a World. It owns GPU
copies keyed by entity and revision; deletion, replacement, World changes,
and bridge shutdown release them. World/entity destruction releases CPU and
Box3D mesh resources. `ecs.remove_static_mesh` releases just the runtime mesh.

For temporary generated meshes, `ecs.set_static_mesh_owned(world, entity,
&mesh)` transfers the CPU vertex, index and UV allocations into the World. Success
zeros `mesh`; failure preserves it and the installed mesh. Optional collision
and `collidable` arguments have the same behavior as the copying API. Supply
independently owned, persistent buffers, and relinquish all aliases on success.
See [memory maintenance](memory.md) for ownership and diagnostics details.

## Materials and opacity

Add a `MeshRenderer` with `primitive: "static"` to style installed runtime
geometry. Its `material`, RGBA fallback `color`, and `shadows` switch use the same
material cache and hot reload as primitive meshes. Vertex colors multiply the
material color. Without this component, runtime meshes retain the default
material and cast shadows. The `static` primitive draws no extra geometry.
On upload, R3D derives tangents and handedness for normal maps from authored
UVs. Without them the bridge supplies dominant-axis planar UVs (one repeat
per four local units) and tangents, including vertical projection on walls.

For an existing entity with a Transform and a caller-owned `geometry.Mesh`,
install the material component and runtime geometry through the usual APIs:

```odin
assert(ecs.add(&world, &registry, entity, ecs.MeshRenderer{
    primitive = "static",
    material = "assets/materials/concrete.material.json",
    color = {255,255,255,255},
    shadows = true,
}))
assert(ecs.set_static_mesh(&world, entity, mesh))
```

By default, the renderer uses `color` when no material loads. Set
`override_material_color = true` to apply `color` to the material's albedo and
emission for this mesh. Material edits reuse the installed mesh and collision
body. Scenes can serialize `MeshRenderer` with `primitive: "static"`. The game
installs the runtime geometry after loading the scene.

Use `ecs.set_static_mesh_opacity(world, entity, opacity)` for transient fades.
It rejects collision-only meshes and accepts finite values from zero to one
on installed render geometry. The draw multiplies the material alpha while
leaving shared materials, mesh buffers, GPU upload revisions and collision
unchanged. Opacity zero skips drawing and
partially transparent meshes cannot occlude geometry or local lights. An
otherwise opaque material switches to alpha blending while fading (without
shadow/depth writes); authored alpha/prepass modes remain intact. Installing
or replacing runtime geometry resets opacity to one. Opacity is runtime-only;
games own fade timing, pause behavior, and removal after a fade completes.

These meshes are runtime data, not serialized scene components. Recreate them
from game-owned data after scene reload. This API does not generate gameplay
meaning, navigation graphs, or scene JSON.

## Visibility and occlusion

The bridge caches world transforms, draw matrices, and transformed bounds.
Shared ancestors are checked once per draw; transform, parenting, activation,
mesh replacement, and World changes update the cache automatically. Static
meshes sharing an immediate parent form a render cluster, so a game can group
material meshes under one chunk entity. Unparented meshes form individual
clusters. Bounds include only enabled meshes with valid positive scales.

R3D tests cluster bounds against both the camera and shadow frustums. The bridge
also skips camera-hidden clusters before submission when they cannot cast
shadows (or `Context.shadows_disabled` is set). Off-camera casters remain
submitted to preserve shadows on visible surfaces. This is frustum culling;
walls hiding an in-frustum object do not suppress it unless occlusion is enabled.

Set `Context.occlusion_enabled=true` to enable conservative CPU occlusion for
runtime static meshes. Actual opaque mesh triangles and exactly adjacent convex
planar triangle pairs provide the blockers. Their filled bounding boxes never
act as blockers, so doors and gaps remain open. Up to 32 large faces per mesh
and 128 large projected blockers bound the work. A mesh is hidden only when its
entire projected bounds fit strictly inside one blocker and its nearest depth
is behind the blocker's farthest depth, with extra depth and pixel margins.
This intentionally retains meshes when several surfaces jointly hide them.

Pass `occlusion=false` to `ecs.set_static_mesh` or `ecs.set_static_mesh_owned`
for frequently moving render details such as decals. These meshes bypass CPU
blocker extraction, target tests, warmup, and occlusion cache invalidation from
their own movement. Frustum culling, shadows, collision, and rendered scene
queries use their usual settings. Omit the argument to participate in CPU
occlusion when the bridge enables it.

Preparation skips material checks and blocker-face extraction for meshes whose
cached world bounds lie wholly outside the camera frustum. Invalid bounds or
frustum data retain the conservative path, and meshes becoming visible are
checked again. A bounded heap selects the 128 largest projected blockers before
sorting that small set; equal-area faces retain their original encounter order.
These internal work limits preserve the same coverage and depth tests.

World-space face vertices and normals are cached until the mesh transform or
geometry changes. A stable camera projection/orientation also caches the linear
part of each vertex's clip coordinates; camera translation supplies the current
translation term. Changing camera bases, moving meshes, and nonfinite matrices
use the full projection path. Coverage and depth proofs always use the current
view. The bridge owns and releases local, world, and clip face arrays together;
`memory_stats().occlusion_face_bytes` includes all three.

Staged loaders can call `r3d_bridge.warm_static_mesh_occlusion` on the graphics
owner after the bridge uploads each destination mesh. The call can prepare
local faces for an opaque mesh while its entity is disabled. World-space faces
and visibility proofs still use the current transforms and camera at draw time.
Budget these calls across frames for large destinations.

`Context.occlusion_adaptive_enabled=true` additionally budgets unproductive
camera-motion checks. After two completed probes hide no meshes or local lights,
up to three changed views render fully before another probe. Skipped views clear
hidden-mesh decisions and supply no light blockers. Useful mesh or light proofs
keep checks active. Scene, material, resolution, or policy changes force a probe;
stopping after a skipped view also refreshes once before normal cache reuse.
This option defaults to false.

Transparent/alpha-textured surfaces, billboards, and custom surface shaders do
not supply blockers. Billboards and custom shaders also remain in the scene.
Near-plane intersections and uncertain coverage fail open. Hidden shadow
casters use R3D's shadow-only mode; hidden non-casters skip submission.
Occlusion affects rendering, not activation, collision, or gameplay queries.
Cache decisions are refreshed when the view, resolution, transforms, hierarchy,
activation, mesh geometry, or material eligibility changes. Rune leaves this
feature off by default. Games performing independent probe captures should
disable camera-specific occlusion during those captures.

The same switch occlusion-culls point and spot lights only when their entire
range sphere's bounding box is hidden. Hiding the source alone never disables
lighting: it may still illuminate a visible surface. Spotlights conservatively
use the full range sphere rather than their narrower cone. Directional lights
remain active. Rejected local lights skip R3D lighting and shadow-map work for
that view; manual/interval shadow maps refresh when the light returns.
Positions and ranges are tested every draw, even when static visibility is
cached. R3D also independently frustum-culls local light influence volumes.

## Frame statistics and render caches

`Context.frame_stats` reports the last draw's CPU wall timings, static uploads,
matrix/bounds rebuilds, cluster tests, skipped meshes, and submitted meshes and
triangles. Submission counts precede R3D's per-camera/per-shadow culling; they
are not actual GPU draw counts. `scene_cpu_ms` includes all bridge scene work,
`static_cpu_ms` covers static grouping/submission, and `backend_cpu_ms` covers
`R3D_End`. These timings do not measure GPU execution or presentation.
Set `Context.static_optimizations_disabled=true` to compare against per-mesh
hierarchy resolution and submission without clusters or early rejection.
Occlusion adds `occlusion_cpu_ms`, `occlusion_tests`, `occlusion_occluders`,
`occlusion_cache_reused`, `occlusion_probe_skipped`, `static_meshes_occluded`, `static_shadow_only`, and
`static_scene_triangles_avoided`. Shadow-only triangles remain included in the
submitted triangle count; the avoided counter describes main-scene work.
`local_lights` counts synchronized active local lights before backend frustum
culling. `local_lights_occluded` and `local_shadow_lights_occluded` report
rejected lights and the subset with enabled shadow maps. `light_occlusion_tests`
and `light_occlusion_cpu_ms` report the light-volume test work.

The bridge also caches primitive/model render lists in hierarchy order, keeping
planes before other objects. Only renderable entities and their ancestors need
transform snapshots on stable frames; unchanged matrices are reused. Renderer
membership/primitive edits, activation, reparenting, and world replacement are
observed automatically. Authored materials use the asset manager's revision to
reuse resolved R3D materials without hashing the full settings on every draw;
inline material data still receives a signature check. Material and texture hot
reloads invalidate the shortcut.

Light properties are sent to R3D only when their authored values change.
Stationary lights retain activation, allowing manual and interval shadow modes
to work as configured. Continuous maps still update each frame. Games using
manual shadows must request a refresh after moving a light or its casters.

`Context.render_optimizations_disabled=true` restores the original two hierarchy
walks, per-draw material signatures, and light synchronization/activation for
profiling. It is independent of the static mesh/occlusion switches. Additional
counters report `render_entities`, `render_list_rebuilds`,
`render_transform_nodes`, `render_matrices_rebuilt`, `material_requests`,
`material_hashes`, `material_cache_hits`, and `light_properties_updated`.
The light property count excludes activation and shadow-profile synchronization.

## Prop culling and instancing

Set `Context.prop_frustum_culling_enabled=true` for single-camera draws to
reject offscreen stock cubes, planes and quads before material submission.
The cached render path reuses padded oriented bounds from the filtered depth
pass. Poses, local bounds and the active frustum control reuse. A rejection
also checks the current renderer, material and retained GPU material.
Billboards, custom shaders, multi-renderer entities and unknown bounds keep
their normal submissions. The check leaves simulation and hierarchy
transforms untouched.

If `Context.frame_stats.props_outside_view` stays at zero, check
`MeshRenderer.shadows`. It defaults to `true` in JSON. Unless
`Context.shadows_disabled` is set, the main view keeps these potential
casters even when no light currently casts shadows. Set `"shadows": false`
only on props that should never cast a shadow. The counter measures
submissions skipped by the bridge, before R3D performs its own culling.

Leave this option off for native reflection probes that capture geometry
outside the camera view. Enabling instancing uses batch culling instead, and
disabling render optimizations bypasses both paths.

Set `Context.instancing_enabled=true` to batch compatible repeated primitives
and static models. Batches share the native mesh, resolved material, scale,
render pass, and a 32-meter spatial cell. Each batch supplies a world bounds
cluster for camera and shadow frustum culling, including off-camera casters.
Common scale remains in the mesh transform so nonuniform normal transforms
retain their lighting behavior. Position/rotation streams upload only when a
batch changes. Stable frames also reuse resolved batch membership; authored
renderer edits, poses, activation, model/material revisions, and manager or
world replacement invalidate it. Transparent materials, billboards, custom
shaders, animated or skinned models, nonstandard depth/stencil settings, invalid/negative scales,
and oversized meshes retain individual submissions. Singleton batches also
draw individually. `render_optimizations_disabled` bypasses instancing.

Instance buffers are pooled across membership/material changes and scene
replacement, grown in place, and released at bridge shutdown. This also avoids
R3D's stale cached VAO bindings when OpenGL reuses a deleted buffer ID. Pool
storage retains its high-water mark. CPU batch arrays are released when no
longer used. Counters include `prop_draws`, `instanced_batches`,
`prop_instances`, `prop_draws_avoided`, and `instance_uploads` (changed batches,
each uploading position and rotation). These count bridge mesh submissions,
including model submeshes, before backend culling and passes.
`prop_batches_reused` reports reuse of resolved membership on that frame.

## GPU timing

Set `Context.gpu_timing_enabled=true` to collect asynchronous OpenGL timestamps.
`gpu_backend_ms` starts before any [filtered depth pass](filtered-depth.md)
and ends after the main scene output. It includes auxiliary depth and its
copy when used, shadows, clouds, post processing and the final scene draw
or blit. The interval can include GPU idle time during CPU submission.
Earlier overlay views, game UI and the window buffer swap fall outside it.
Compare feature toggles at the same camera to estimate their contribution.
The eight-slot query ring never reads unavailable results or waits for the GPU;
it skips samples when full. `gpu_supported` reports query availability,
`gpu_ready` reports whether a result has arrived, and `gpu_sample_frame`,
`gpu_sample_age_frames`, and `gpu_samples` describe the delayed result. Query
objects are released at bridge shutdown. Both instancing and GPU timing are
opt-in in Rune. `Context.cloud_volumes_disabled` skips cloud preparation and
drawing. The render cache also skips membership contributed by `CloudVolume`.
Entities with other renderers still contribute to their render lists, and
cloud entities still supply transforms to any rendered descendants.

## Validation and limits

Run the headless ownership/collision validator (also discovered by
`.\tools\validate.bat`) from the Rune root:

```powershell
.\tools\odin.bat run tools/static_mesh_validation -linker:msvc -collection:rune=rune -out:build/static_mesh_validation.exe -keep-executable
.\tools\odin.bat test rune/geometry -collection:rune=rune -linker:msvc -out:build/geometry-tests.exe
```

The geometry tests compare exposed unit faces across chunks, check winding,
bounds, sparse/partial chunks, repeatability, invalid input and RGMS v1/v2
round trips. The collision validator checks capsule grounding on collision-only
geometry and walks a capsule in both directions over independent chunk seams.
The parallel extraction test compares every vertex, triangle index, metadata
field, and output position against serial results across multiple chunk sizes
and repeated runs with a one-slot worker queue.
For a reproducible optimized CPU comparison, use
[`tools/geometry_worker_benchmark`](../tools/geometry_worker_benchmark/README.md).
It reports serial and worker medians for 144 chunks, excluding cleanup, World
installation, and rendering; it does not measure whole-frame improvement.

The GPU validator checks materials, fallback color, hot reload and cleanup.
It also checks a mirrored UV frame in a surface shader, eviction on a
collision-only replacement and restoration with all-zero UVs.

```powershell
.\tools\odin.bat run tools/static_mesh_material_validation -collection:rune=rune -linker:msvc -collection:r3d=third_party/r3d-odin -out:build/static_mesh_material_validation.exe -keep-executable -- --runtime
```

Surface extraction rejects invalid dimensions, palettes, and spacing. It is
limited to 1024 voxels per axis and 268,435,456 cells (`geometry.MAX_VOLUME_CELLS`,
256 MiB of voxel storage). Installed meshes are
limited to one million vertices and six million indices. Windows and Linux
use the same source; Linux runtime verification must be performed separately.
