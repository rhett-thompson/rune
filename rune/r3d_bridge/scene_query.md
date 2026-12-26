# Rendered scene queries

These queries use the bounds or segment you supply. The console limits its
pick segment to the active [camera's clip planes](../../docs/components.md#camera3d).
Direct calls have no implicit camera range. A render-only mesh participates
in these queries, while [collision-only geometry](../../docs/static-geometry.md)
installed with `ecs.set_static_collision_mesh` is available through
[physics queries](../../docs/physics.md). A separate renderer on the same
entity can still supply visible geometry.

`scene_raycast(world, origin, translation, ignore=0, bridge=nil, ignored_subtrees=nil, included_subtrees=nil)` picks the nearest enabled rendered cube, plane, quad, sphere, or runtime static mesh along a bounded world-space segment. Passing a bridge also includes imported `ModelRenderer` assets already present in its model cache. It works without creating GPU resources and includes render-only geometry. `ignore` excludes one exact entity; `ignored_subtrees` excludes each supplied root and every descendant. A nonempty `included_subtrees` restricts hits to those roots and their descendants; exclusion and disabled ancestry still win. An empty inclusion list queries the full scene. Supply all assembly roots when an object contains sibling parts. `render.scene_raycast_3d` exposes the same optional inclusion filter.

The hit includes its entity, world point, distance, and a unit world-space normal oriented toward the ray origin. Normals use the inverse-transpose transform, including nonuniform scale; either side of a triangle can be used for placement.

`scene_sphere_cast(world, origin, translation, radius, ignore=0, bridge=nil, ignored_subtrees=nil)` sweeps a finite-width sphere against enabled rendered geometry without creating physics bodies or GPU resources. `distance` measures travel of the sphere's centre, while `point` is on the contacted surface. Initial overlaps return distance zero. Cubes, planes, quads, and CPU static-mesh triangles use Box3D convex casts in the composed world frame; triangle edges and either face block the sweep. Mesh bounds are broad phase only, so open space within a mesh remains open. Imported models use already cached local AABBs, and scaled spheres use conservative local boxes. Terrain, shader displacement, transparency, and animated deformation are excluded; combine with `ecs.physics_3d_sphere_cast` when native-only surfaces must also block. Radius zero uses ordinary ray picking. Invalid inputs return no hit. `render.scene_sphere_cast_3d` exposes the CPU query and the same read-only bounds callbacks as `scene_raycast_3d`.

Static triangle sweeps lazily cache a World-owned BVH of the visible CPU mesh,
separately from its optional collision mesh. Replacement/removal frees that
cache. Queries remain on the World owner thread and do not advance simulation.

For related sweeps, use `scene_sphere_cast_batch(world, requests, results,
bridge=nil, ignored_subtrees=nil)`. Supply equally sized borrowed slices of
`Scene_Sphere_Cast` (`origin`, `translation`, `radius`, `ignore`) and caller-owned
`Scene_Sphere_Cast_Result` (`hit`, `found`). Positive-radius sweeps share a
hierarchy traversal, composed transforms, and local bounds. Conservative world
bounds reject misses before matrix inversion and triangle traversal. Zero-radius
requests use ordinary ray picking. Results are cleared on every call and retain
scalar-query semantics, including initial overlaps, mirrored scale, and finite
segments. Keep the World stable during each call. Later calls observe edits and
activation changes.
The CPU equivalents are `render.Scene_Sphere_Cast_3D`,
`render.Scene_Sphere_Cast_Result_3D` and `render.scene_sphere_cast_batch_3d`.

Callers that retain query results can use `World.activation_version` to detect
local enable/disable changes, `World.query_geometry_version` for ECS component
edits that can change query geometry, and `Context.model_bounds_version` for
first imports and changed bounds on model reload. Track World and bridge
replacement, hierarchy, runtime mesh changes, and native simulation separately.

`scene_projected_bounds(world, root, origin, direction, include_disabled=false, bridge=nil)` returns minimum and maximum world-unit projections relative to `origin` over the enabled rendered root and its descendants. Authoring tools can pass `include_disabled=true` to measure hidden source geometry, including disabled descendants and ancestors. It normalizes `direction`, uses transformed primitive corners and CPU static-mesh vertices, and calculates exact ellipsoid support for scaled spheres. The result is unpadded, including zero-thickness planes. Missing roots, invalid vectors, zero directions, and subtrees without supported rendered geometry return `found=false`.

Imported models use their cached local bounding boxes for both ray hits and projected bounds. These are conservative static bounds, so recesses and animated poses are not tested. Queries do not load missing model assets; render the scene first or supply a populated bridge cache.

`render.scene_pick_3d(world, origin, translation, asset_manager=nil)` provides the same CPU ray intersection through `rune:render` without requiring the R3D collection or a renderer context. Its hit also includes entity, point, distance, and normal. A successful bridge model load publishes its local bounds to the supplied asset manager; this query reads that metadata for imported models. A pending or failed reload retains the bounds of the visual model still held by the bridge, and a successful replacement updates them. Merely watching a model file does not supply geometry. The built-in console uses this query for scene clicks. `render.scene_raycast_3d` is the shared implementation; specialized renderers can supply read-only cached model and static-mesh bounds callbacks. The bridge retains its own model-cache lookup and revision-checked static-mesh acceleration through those callbacks.

Ray picking also follows an inherited pose when the renderer has no local `Transform`, and handles nonzero mirrored scales. A zero scale has no inverse and is excluded. Projected bounds continue to require a local `Transform` and positive composed scale.

Both queries follow Rune's composed TRS hierarchy. Terrain, shader displacement, transparency, volumes, and unsupported primitives are excluded. Callers own object assembly selection, input, placement policy, and persistence.
