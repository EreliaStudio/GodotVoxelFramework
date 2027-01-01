# Voxel vertical slice — implementation spec

Status: **validated and implemented in 0.25.0** (Q49); the example demo was replaced by a
campfire in **0.25.1**. Stack: Godot 4.8, C++23 GDExtension + GDScript. Clean break allowed
(Q3): no legacy formats or code paths are kept.

This spec covers **only the approved voxel chantier** (Q1): per-voxel materials/atlases,
slot flipbook tiles, separate render/collision shapes, greedy collision, tags/targeting,
realistic dynamic lights, Studio pages and the campfire example. Entities runtime, animation/
audio, VFX, fluids, pack sync and environment profiles remain out of scope.

## 0. Decisions locked for this spec

In addition to Q1–Q49 (with Q2/Q40/Q40b amended below):

1. **Render grouping by material** — surfaces are keyed by material render parameters
   (atlas + render params). Materials sharing the same atlas **and identical parameters**
   merge into one surface; different parameters give separate surfaces (the PNG texture is
   still shared/loaded once). "One mesh per atlas" becomes "one surface per material render
   group".
2. **Two fixed base shaders (amends Q40b)** — the addon owns two non-modifiable base render
   shaders: one for **voxels**, one for **characters**. This chantier ships and uses only the
   voxel base shader; character parts keep their current StandardMaterial3D until the
   character/entity chantier. Games never provide or replace voxel/character shaders.
3. **Dynamic light defaults** — `max_lights = 32`, `max_shadow_lights = 4`,
   `max_distance = 64.0`; all configurable on the light manager node.
4. **Collision editor** — shared SketchUp-style workspace (Crayon, Rectangle, Cercle and
   Pousser/Tirer profiles on faces or y=0 ground, hierarchical ground grid, page settings), explicit import-copy from a render shape, 3D collision preview,
   undo/delete, validation. Legacy box/prism/hole/extrude helpers are removed. Collision files
   store final convex polygons only.
5. Q9b is narrowed by Q11/Q12: the **material owns the atlas grid and render parameters**;
   a material does not declare named tiles or animations. The **voxel slot** chooses its
   tile(s) and flipbook parameters. Render shape polygons carry slots and local UVs.

## 1. Content pack format v2

`pack.json`:

```json
{"format": 2, "id": "starter", "name": "Starter Pack", "version": "2.0.0", "description": "..."}
```

The global `atlas` block is removed. Pack folders:

```text
pack/
  pack.json
  materials/<id>.json
  shapes/<id>.json              render shapes (slots + UVs)
  collision_shapes/<id>.json    geometry-only collision shapes
  voxels/<id>.json
  parts/, models/, animations/
  textures/materials/<file>.png
  textures/parts/<id>.png
```

`format` must be 2; `load_or_create()` replaces older working copies when the bundled
starter pack version is newer (existing rule, starter becomes 2.0.0).

### 1.1 Material (`materials/<id>.json`)

```json
{
  "id": "campfire",
  "name": "Feu de camp",
  "atlas": {
    "texture": "textures/materials/campfire.png",
    "columns": 4,
    "rows": 2
  },
  "tint": [1.0, 1.0, 1.0, 1.0],
  "roughness": 0.85,
  "metallic": 0.0,
  "alpha_mode": "alpha_scissor",
  "cull_mode": "disabled",
  "emission": {"color": [1.0, 0.5, 0.16, 1.0], "energy": 0.32}
}
```

- Defaults: `tint` white, `roughness` 0.85, `metallic` 0.0, `alpha_mode` `opaque`,
  `cull_mode` `back`, `emission` black / energy 0.
- `alpha_mode`: `opaque` (PNG alpha ignored, occludes), `alpha_scissor` (alpha < 0.5
  discarded, opaque pass, occludes), `alpha_blend` (translucent surface, does not occlude
  neighbours).
- `cull_mode`: `back` or `disabled` (double-sided, needed for crossed quads).
- `atlas`: `columns, rows >= 1`; PNG must exist inside the pack and its width/height must
  be divisible by columns/rows (equally sized tiles). Tile index is row-major
  (`row * columns + col`).
- `emission` is a material property and applies to all slots of voxels using it (campfire
  wooden slab included; see §7 demo note). It is separate from the voxel `light` profile.
- Render group key = texture path + columns/rows + tint + roughness + metallic +
  alpha_mode + cull_mode + emission color/energy. Equal keys share one runtime surface;
  different keys produce separate surfaces even with the same PNG.

### 1.2 Render shape (`shapes/<id>.json`)

Existing schema and editor stay: `data.slots` + `data.polygons[{slot, positions, uvs}]`.
All visual geometry of a cell lives here, including non-solid geometry (crossed flame
quads, grass, vines); there is no `render_parts`. `positions` are in the unit cube;
polygons are simple planar polygons (convex or concave) and consistently wound; concave
faces are ear-clipped for preview/CSG/meshing. `uvs` are normalized `[0,1]` **within the
slot's image rectangle** (one tile or a `tile_span` rectangle) and can be edited per vertex in
the Forme face inspector. Through-hole/tube shapes carve with a depth `-1` profile push;
a post-CSG coplanar merge turns the ring pieces into single faces with `holes` (outer loop +
hole loops, continuous UVs), stores inner walls as inner-shell faces (emitted by the chunk
mesher unless the hole is fully enclosed), and validates/triangulates holes with shared
hole-bridging helpers for preview, CSG, mesher and collision copy. Hole faces are editable
as one face in the inspector/UV editor (outer + hole vertices) and Pousser/Tirer handles
their holes through `push_pull_profile_with_holes` (ring prism, opening preserved).

### 1.3 Collision shape (`collision_shapes/<id>.json`)

Dedicated geometry-only format (no slots, UVs, materials or textures):

```json
{
  "id": "campfire_collision",
  "name": "Feu de camp · dalle",
  "data": {"polygons": [{"positions": [[0.04, 0.25, 0.04], [0.96, 0.25, 0.04], [0.96, 0.25, 0.96], [0.04, 0.25, 0.96]]}]}
}
```

(The campfire collision is a box `[0.04, 0, 0.04]..[0.96, 0.25, 0.96]` baked into its six
convex faces; only the slab collides, never the flame quads.)

- Every collision polygon is convex, coplanar, 3+ vertices, inside `[0,1]^3`, non-degenerate
  and consistently wound. The collision editor bakes box/prism/CSG operations into final
  convex polygons. (Render shapes also accept concave simple faces, which are ear-clipped.)
- C++ resource `VoxelCollisionShape` (geometry-only, independent from `VoxelShape`).

### 1.4 Voxel (`voxels/<id>.json`)

```json
{
  "id": "campfire",
  "name": "Feu de camp",
  "registry_id": 100,
  "render": {"shape": "campfire_render"},
  "collision": {"shape": "campfire_collision"},
  "material": "campfire",
  "slots": {
    "base_side": {"tile": 0},
    "base_top": {"tile": 5},
    "fire": {
      "tile": 1,
      "tile_span": [1, 1],
      "animation": {"frame_count": 4, "duration_ms": 700, "frame_stride": 1}
    }
  },
  "tags": ["campfire", "light_source", "decorative"],
  "light": {
    "type": "omni", "color": [1.0, 0.6, 0.28, 1.0], "energy": 2.2, "range": 7.5,
    "attenuation": 1.2, "offset": [0.5, 0.55, 0.5], "shadow": true, "priority": 0,
    "flicker": {"amplitude": 0.12, "speed": 5.0}
  }
}
```

- Removed from voxels: `shape`, `slot_sprites`, `fallback_color`, `translucent`.
- `render.shape` and `material` are required; `collision` is optional (absent or no
  `collision.shape` = no collision mesh = traversable; no solid flag).
- `registry_id` is an integer > 0, unique across voxels (0 = air).
- `slots` must contain exactly the render shape's slot list. Each entry has:
  - `tile`: start tile index (frame 0) in the material atlas, >= 0;
  - `tile_span`: optional `[w, h]`, default `[1, 1]`, the w×h tile rectangle covered by
    one frame/image; all frames of the slot have the same span;
  - `animation`: optional. `frame_count` is the **total number of frames including the
    start tile** (integer >= 2). Duration is `duration_ms` (> 0) or `duration` (seconds,
    > 0), exactly one, canonicalized to seconds in runtime data. `frame_stride` optional
    integer >= 1, default `tile_span.x` (horizontal consecutive frames; e.g. `columns` for
    a vertical stack). Frame `f` starts at linear tile `tile + f * frame_stride`; its
    rectangle is derived row-major and must fit inside the grid; frames must not overlap.
  - No `uv_scroll`, no per-cell phase; all instances animate in sync.
- `tags`: optional array of unique non-empty trimmed strings, default `[]`; no reserved
  tags and no implicit engine semantics.
- `light`: optional profile. Defaults: `type` `omni`, color white, `energy` 1.0, `range`
  8.0, `attenuation` 1.0, `offset` `[0.5, 0.5, 0.5]`, `shadow` true, `priority` 0,
  `flicker` amplitude 0 / speed 0. Spot-only fields: `direction` cell-local vector
  (default `[0,-1,0]`, non-zero), `angle` degrees (1..180, default 45),
  `angle_attenuation` (default 1.0). `energy >= 0`, `range > 0`, `attenuation >= 0`,
  `flicker.amplitude >= 0`, `flicker.speed >= 0`.

### 1.5 Validation and pack API

`VoxelContentPack` gains `material_defs` and `collision_shape_defs` (plus CRUD/resource
helpers analogous to shapes/voxels, per-material PNG helpers), and `validate()` checks all
new rules above (references, atlas file/divisibility, slot coverage, tile/frame bounds and
overlaps, tags, light ranges, collision shape validity) plus existing parts/models/
animations. `build_registry()` compiles materials/textures/shapes/definitions into the C++
`VoxelRegistry`; `build_snapshot()` returns the same top-level keys (`registry`, `parts`,
`models`, `animations`, `custom`). Hash/zip include the new folders automatically.

## 2. C++ runtime: materials, multi-surface meshing and flipbook

### 2.1 Classes

- `VoxelMaterial` (Resource): id, display name, atlas texture, columns/rows, tint,
  roughness, metallic, alpha_mode, cull_mode, emission; computes/equals the render group
  key. `VoxelRegistry` owns materials (`set_materials/get_materials/get_material(id)`),
  caches texture/render-group/ShaderMaterial per group.
- `VoxelDefinition`: registry id, display name, `VoxelShape` render shape, optional
  `VoxelCollisionShape`, material id, slot configs dictionary, tags, light dictionary.
  Getters usable from GDScript: `get_render_shape()`, `get_collision_shape()`,
  `get_material_id()`, `get_slots()`, `get_tags()`, `get_light()`.
- `VoxelRegistry.make_mesh_spec()` bakes per-voxel oriented render templates with:
  base UVs mapped into frame 0 rectangle (using tile, grid and span), and flipbook vertex
  data. `make_material_for_group(group)` returns the addon-internal `ShaderMaterial`.
  `build_definition_mesh(definition, orientation)` returns a single-voxel preview mesh
  with its material applied.

### 2.2 Fixed base voxel shader

- One fixed addon shader resource (`addons/voxel_framework/shaders/voxel_base.gdshader`)
  loaded internally by the registry; no shader path/id/params in packs, no game override.
- Uniforms fed from `VoxelMaterial`: atlas texture, columns, rows, tint, roughness,
  metallic, alpha_mode, cull_back, emission color/energy.
- Per-vertex flipbook data in `ARRAY_CUSTOM0` (`ARRAY_CUSTOM_RGBA_FLOAT`):
  `(start_tile, frame_count, frame_stride, duration_seconds)`; static slots use
  `frame_count = 1, duration_seconds = 0` and keep base UVs.
- Frame selection: `f = floor(mod(TIME * frame_count / duration_seconds, frame_count))`
  when animated (frame 0 at t=0); UV delta = tile origin of `start_tile + f *
  frame_stride` minus tile origin of `start_tile` divided by columns/rows. No CPU mesh
  rebuild, no N meshes, no phase.
- Renders opaque/alpha_scissor/alpha_blend and back/disabled culling via those uniforms
  (Godot-internal material variants are allowed if needed, but the addon source is the
  single fixed voxel base shader). `TIME` is global so all instances are synchronized.
  Atlas sampling is nearest, non-repeating and clamped half a texel inside the atlas so
  edge-on quads never wrap; authors inset full-tile UVs by one texel when tile borders touch
  opaque neighbours (0.25.1).
- No vertex colour channel anymore: tint/emission come from the material.

### 2.3 Mesher and chunk surfaces

- `MeshArrays` becomes an ordered set of `SurfaceArrays` keyed by render group (clean
  break: remove `vertices`/`translucent_vertices` buckets). Each surface has a group id,
  opaque/alpha_blend flag and sequential vertices `{position, normal, uv, flipbook}`.
- Occlusion: opaque and alpha_scissor voxels occlude neighbours; alpha_blend voxels do not
  occlude opaque neighbours and adjacent alpha_blend cells cull their shared faces.
  Crossed quads are inner-shell polygons: emitted like any inner geometry (not only when
  the cell has six solid neighbours).
- Templates/caches are keyed by `(render shape, orientation, render group, slot config)`
  so two voxels with different slot/flipbook configs never share a stale template.
- `VoxelWorld` creates **one `MeshInstance3D` per chunk** with one `ArrayMesh` containing
  one surface per non-empty render group, deterministic group order (opaque/scissor first,
  alpha_blend last within the mesh), each surface using the cached group material. Remove
  `ChunkTranslucent`.
- `get_chunk_info()` / stats: `triangles`, `alpha_blend_triangles`, `surfaces`,
  `render_groups`, `triangles_per_group`, `has_mesh`; remove legacy
  `translucent_triangles`/`has_translucent_mesh`. `debug_mesh_volume()` returns
  `{surfaces: [{group, triangle_count, positions, normals, uvs, flipbook}], stats}`.
- Render/material/texture changes never rebuild collision (see §3.3).

## 3. Collision

### 3.1 Collision shape kernel (`VoxelCollisionShape`)

Geometry-only C++ resource exposing to GDScript: data get/set, `validate()`,
`polygon_count()`, `get_polygon(i)`, `build_preview_mesh()`, and editing operations used by
the Studio page: `make_box(min, max)` / unit base cube, `add_box(min, max)`,
`subtract_box(min, max)`, `add_convex_prism(center, sides, radius, height, rotation_y)`
(sides 3..12, prism along Y), `face_centroid(i)`, `face_normal(i)`,
`push_pull_profile(profile, normal, depth)` (free drawn profile add/carve), `clear()`,
`is_full_cube()`. Legacy `extrude_face` is removed. It uses convex-polygon/CSG utilities without slots/UVs.

### 3.2 Chunk collision builder

- Reads **only** voxel collision shapes + cell orientations + coords + `voxel_size`; never
  render shapes, materials, slots or UVs. No collision shape = no collider.
- Full-cube cells: 3D greedy box merge per chunk keyed by `(collision shape geometry
  hash, orientation)` (planar greedy rectangles per y layer, then vertical extrusion), emitted
  as `BoxShape3D` children on the chunk `StaticBody3D` (layer 1, mask 0).
- Partial shapes: bake oriented convex polygons to triangles; drop internal contact faces
  where adjacent cells share an identical opposite face with the same merge key; group
  coplanar faces by `(plane, normal, merge key)` and greedily merge adjacent faces; emit
  merged triangles into one `ConcavePolygonShape3D` per chunk. (Mixed representation is
  allowed; `ConvexPolygonShape3D` may be added later only if benchmarks justify it.)
- Merging is chunk-local. Deterministic output order. `collision_enabled = false` builds
  no bodies.
- Stats: `collision_boxes`, `collision_shapes`, `collision_triangles`,
  `collision_triangles_naive`, `collision_builds`, `collision_cache_hits`,
  `collision_build_ms` exposed in `get_stats()` and per chunk in `get_chunk_info()`.

### 3.3 Cache

Each loaded chunk stores a collision signature (per-cell collision geometry hash + orientation
+ voxel size). Collision is built/rebuilt only when the signature changes (chunk load or voxel
edit/orientation change or collision shape edit via `reload_content`).
Render shape/material/texture changes reuse the existing body (`collision_builds` does not
increase). `reload_content()` invalidates collision shape versions.

### 3.4 Comparative tests

Tests compare greedy output against a naive per-cell collision builder: equal walkability
(raycasts/physics queries and the walk integration course), no holes/overlaps on slopes,
stairs, corners; assert box/triangle reduction on merged cube regions; assert traversable
voxels have no colliders; assert cache reuse on material-only reload.

## 4. Tags and targeting

- `VoxelDefinition.get_tags()` / `VoxelRegistry` snapshot carry tags.
- `VoxelWorld.get_voxel_tags(cell: Vector3i) -> PackedStringArray` (empty for air/outside/
  unloaded chunk) and `VoxelWorld.has_voxel_tag(cell: Vector3i, tag: String) -> bool`.
- `VoxelWorld.raycast_voxel(from, direction, max_distance, filter: Callable = Callable())`:
  - Existing DDA traversal over voxel cells (independent from collision; traversable
    voxels are targetable).
  - When a non-air candidate is encountered, call `filter.call(cell: Vector3i,
    voxel_id: int, tags: PackedStringArray)`. `true` accepts the hit; `false` (or any
    non-true result) skips the cell and continues traversal. An omitted/invalid callable
    accepts every non-air voxel. The starting cell is filtered too.
  - Result keeps `{hit, cell, normal, distance}` and adds `voxel_id` and `tags` (of the
    hit voxel).

## 5. Dynamic lights (`VoxelLightManager`)

- GDScript `Node3D` in `addons/voxel_framework/runtime/lights/voxel_light_manager.gd`.
  Properties: `world` (VoxelWorld) or `world_path`, `camera` / `camera_path` (optional;
  fallback active viewport camera, then world stream center), `enabled`, `max_lights = 32`,
  `max_shadow_lights = 4`, `max_distance = 64.0`.
- Watches world chunk load/unload/remesh signals (and reload) and keeps the luminous cells
  of loaded chunks with their voxel light profile, orientation and world position = cell
  origin + oriented `offset` × `voxel_size` (same turn/flip convention as shapes).
- Selection each refresh: candidates within `max_distance` of the camera; sort by
  `priority` descending, then normalized distance ascending, then cell coords ascending.
  First `max_lights` become active nodes; active lights with `shadow == true` get shadows
  on the first `max_shadow_lights` only, the others are unshadowed.
- Pooled `OmniLight3D`/`SpotLight3D` child nodes, reused; spot direction/angle/
  angle_attenuation rotated by cell orientation; hidden/free beyond budgets. No network
  traffic; purely client visual, no gameplay queries.
- Deterministic flicker: per-cell phase from a deterministic hash of global cell coords;
  energy multiplier = `1 + amplitude * sin(speed * time + phase)` (clamped >= 0).
  `_process(delta)` advances `time`; public `refresh()` and `advance_time(seconds)` allow
  deterministic tests. Stats: `get_active_light_count()`, `get_shadow_light_count()`,
  `get_debug_lights()`.

## 6. Studio / authoring

`VoxelCreator` built-in pages become: **Matériaux** (`material`), **Forme** (`shape`,
render shape editor), **Collision** (`collision_shape`), **Voxel** (`voxel`), **Partie**,
**Modèle**, **Animation**. `BUILTIN_PAGE_IDS` and custom-page protection updated.

- **Matériaux**: list/CRUD for `materials/`; atlas PNG import/copy, grid columns/rows with
  tile overlay; tint, roughness, metallic, alpha_mode, cull_mode, emission color/energy;
  validation; live 3D preview using the fixed voxel shader with editor-only preview
  environment toggle (day / neutral / dark, glow enabled) so emission and PBR look
  realistic. No environment data is written to the pack.
- **Forme**: existing render shape editor (slots/UVs/CSG), unchanged except label.
- **Collision**: separate editor for `collision_shapes/` using `VoxelCollisionShape`:
  list/CRUD, shared SketchUp workspace (Crayon, Rectangle, Cercle and Pousser/Tirer profiles on faces or y=0
  ground), **Import from render shape** action (choose render shape, copy positions only into
  the collision shape after confirmation when non-empty; no link; explicit re-import
  replaces), undo/delete, validation, 3D solid preview.
- **Voxel**: name, registry id, render shape, optional collision shape ("none —
  traversable"), single material picker; per slot: tile picker over the material atlas,
  tile span, static/flipbook toggle with frame_count / duration (ms or s) / frame_stride
  and live animation preview; tags chips (free text add/remove); optional light profile
  fields (all §1.4 fields, spot fields shown for spot); orientation preview uses the
  material and flipbook data.
- Previews (`VoxelPreviewStage`, part/model previews) use fixed-shader materials; prefab
  editor inventory icons use the voxel's material atlas tile (prefer slot `top`, then
  `side`, then first slot) and show the voxel render mesh. Remove `atlas_texture`/
  `atlas_grid` uses from `VoxelContentPack` and prefab UI.
- Creator/Studio saves write material/collision files + textures and emit `pack_saved` as
  before.

## 7. Starter pack, example campfire, tests and docs

- `tools/make_starter_pack.gd` rewritten to format 2: material `starter` using the old
  4×4 atlas moved to `textures/materials/starter.png`; all existing 25 voxels keep their
  registry ids and tile mapping via `slots` + `render.shape`; nine geometry-only
  `collision_shapes/<shape>_collision.json` copied from the render shapes. No
  `textures/atlas.png` special case.
- Example layer `MiniVoxelCampfire` (in `examples/mini_minecraft/`, seeded by the game on
  client and dedicated server through `MiniVoxelContent.install(pack)`) adds:
  - material `campfire` (4×2 atlas, 32 px tiles: tile 0 wooden slab side planks, tile 5
    charred/ember slab top, tiles 1–4 four flame flipbook frames; texture generated
    deterministically as PNG; `alpha_scissor`, `cull_mode disabled`, warm emission at low
    energy — emission applies to the whole material, so the wooden slab is warm-lit too as
    a consequence of Q9b/Q13);
  - render shape `campfire_render` (wooden slab faces `base_side`/`base_top` + two crossed
    flame quads `fire` on top; tile UVs inset by one texel against neighbour bleed),
    collision shape `campfire_collision` (slab box only, no flame), voxel `campfire`
    (registry id 100, slots base_side tile 0 / base_top tile 5 / fire tile 1 with
    `frame_count 4`, `duration_ms 700`, `frame_stride 1`, tags `campfire`, `light_source`,
    `decorative`, warm omni light profile with shadow and deterministic flicker);
  - demo: `spawn_room` prefab updated with four campfires, example world environment glow
    enabled, `VoxelLightManager` bound to the world/camera; campfire appears automatically
    in the creative inventory/Studio. 0.25.1 also removes leftover 0.25.0 `torch` content
    from existing working packs.
- Tests (headless + Studio):
  - new `tests/voxel_slice_test.gd`: materials/defaults/validation/shared-atlas grouping,
    pack format 2, slot tiles/UVs/flipbook custom data, tags helpers, callable raycast
    (args, skip/accept, start cell, default), collision shapes/kernel (box, prism, CSG,
    import copy data), greedy vs naive collision + cache reuse + traversable + stats,
    lights (budget 32/4, distance culling, shadow assignment, spot/omni, deterministic
    flicker, unload cleanup), fixed shader resource loaded, campfire example definitions;
  - rewrite `tests/occlusion_test.gd` for per-render-group surfaces and add flipbook/
    multi-material/alpha_blend tests;
  - update `tests/tests.gd` (counts/validation/build_definition_mesh/mesh debug format),
    `tools/validate.gd`, `tests/studio_test.gd` (new pages, material CRUD/preview,
    collision import copy + workspace push/pull/save, voxel material/slots/flipbook/tags/
    light) and any suite broken by the clean break (`visual_test`, `generator_test`,
    `shared_foundation_test`, `walk_test`, `save_load_test`, `multiplayer_test`,
    `script_test`, `extensibility_test`); full suite green, assertion count recorded.
- Docs/version: new spec stays in `docs/`; update `CONTENT_PACK.md`,
  `VOXELS_AND_MODELS.md`, `STUDIO.md`, `ARCHITECTURE.md`, `MINI_MINECRAFT.md`,
  `VISUAL_CONTENT.md` if touched, root/addon READMEs, analysis docs + questionnaire
  (Q40b amendment, new locked decisions), `CHANGELOG.md` [0.25.0], project/CMake version
  0.25.0. Follow-up 0.25.1 replaces the example torch with the campfire and updates the
  Studio top bar/material preview, shader atlas clamping, screenshots and docs.

## 8. Acceptance checklist (all satisfied in 0.25.0; 13 suites / 935 assertions)

- [x] Pack format 2 only; no legacy atlas/slot_sprites/translucent/fallback/shape fields.
- [x] One material per voxel; shared atlases work; render groups by material params.
- [x] One `MeshInstance3D`/`ArrayMesh` per chunk, surfaces per non-empty render group.
- [x] Fixed voxel base shader with per-vertex flipbook attributes; no CPU mesh rebuild;
      multi-tile frames/stride validated and rendered.
- [x] Optional collision shape only; no collision derived from render geometry; traversable
      voxels have no colliders; greedy boxes + coplanar faces, cache, mixed shapes/stats,
      comparative tests green.
- [x] Tags + callable raycast helpers from GDScript.
- [x] Pooled lights with 32/4/64 defaults, shadows, culling, deterministic flicker.
- [x] Separate render and collision editors, geometry-only collision files, copy import.
- [x] Campfire demo in the example layer (wooden slab + crossed flame flipbook quads);
      addon has zero example references/content.
- [x] Studio pages and prefab previews updated; headless + Studio tests green; docs and
      version 0.25.1 updated.
