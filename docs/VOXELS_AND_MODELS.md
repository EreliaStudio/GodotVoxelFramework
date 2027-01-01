# Voxels & 3D models — how the base works

This is the core of the framework: a **data-only content pack** (JSON + PNG) compiled into
native runtime resources, and two runtime paths built on it:

```text
starter_pack/ or user://pack (JSON + PNG, no scripts)
  materials/*.json       atlas PNG + tile grid + render params (+ emission)
  shapes/*.json          render shapes: simple convex/concave polygons in a unit cube (slots + UVs)
  collision_shapes/*.json geometry-only convex polygons (no slots/UVs)
  voxels/*.json          registry id + render shape + optional collision + material +
                         slot tiles/flipbook + tags + optional light profile
  parts/*.json           CSG forms + articulation slots + texture PNG
  models/*.json          hierarchy of part instances attached through slots
  animations/*.json      rigid transform clips (joint rotation, node translation/scale)
  entities/*.json        optional pure visual entities (VoxelVisualKit)
  textures/materials/*.png, textures/parts/*.png
        │
        │ VoxelContentPack.load_dir() / build_snapshot()
        ▼
snapshot = {
  registry:    VoxelRegistry   (C++ MeshSpec: shapes × 8 orientations, material groups,
                                slot tile UVs + flipbook data, collision spec)
  parts:       { id: VoxelModelPart }
  models:      { id: VoxelModel }
  animations:  { id: VoxelAnimation }
  custom:      { entity: {...}, biome: {...}, ... }
}
        │                                  │
        ▼                                  ▼
VoxelWorld (C++ 3D chunks)          VoxelModelInstance (Node3D)
  Volume ids + orientation bits        part hierarchy through slots
  streaming / edits / raycast          shared mesh + material cache
  occlusion mesher / greedy collision  play("walk") / seek() / joints
  VoxelLightManager (GDScript)
```

The pack is the **single source of truth** for visual assets. Games, rendering, Studio, saves
and multiplayer all use the same snapshot/hash.

## 1. Materials — per-voxel atlases and fixed base shader

A **material** (`materials/<id>.json`, Studio page **Matériaux**) owns an atlas PNG, its tile
grid (`columns`/`rows`), shading parameters (`tint`, `roughness`, `metallic`, `alpha_mode`,
`cull_mode`) and `emission` (color/energy, visible glow/bloom). There is no global atlas and
no shader code/id in packs: voxels use the single **fixed base voxel shader** shipped by the
addon (`addons/voxel_framework/shaders/voxel_base.gdshader`). A second fixed base shader for
characters is planned for the character/entity chantier.

- `alpha_mode`: `opaque` (alpha ignored, occludes), `alpha_scissor` (alpha < 0.5 discarded,
  opaque pass, occludes), `alpha_blend` (translucent surface, does not occlude neighbours).
- `cull_mode`: `back` (default) or `disabled` (double-sided, required for crossed quads).
- Each voxel references **exactly one** material. Several voxels can share it, and several
  materials can reference the same PNG. The mesher groups chunk surfaces by **material render
  parameters** (atlas texture + grid + tint + roughness + metallic + alpha_mode + cull_mode +
  emission): identical parameters merge into one surface; different parameters produce
  separate surfaces while the texture stays shared.
- `emission` is material-wide (applies to every slot of voxels using it) and separate from the
  voxel `light` profile. Bloom is provided by the world/preview `Environment` (glow enabled).

## 2. Render shapes, voxels, flipbook slots

A **render shape** (`shapes/<id>.json`, Studio **Forme**) is a set of simple planar polygons
(convex or concave) in the unit cube `[0,1]³`; each polygon has `positions`, `uvs` (normalized
`[0,1]` inside the slot's image rectangle), a `slot` name and an optional per-face `name`.
Concave faces (e.g. a single staircase side with more than 4 vertices) are ear-clipped into
`N-2` triangles for preview/CSG/meshing; their UVs follow the face vertices and the mesher
adds the chosen slot tile/span offset. A shape with a through-hole/tube is represented after CSG by **merged faces with holes**:
`polygons[i]` has the usual outer `positions`/`uvs` plus `holes: [{positions, uvs}, ...]`;
the top and bottom rings become single faces with a hole loop (JSON round-trip and Undo
preserve holes), while the hole walls remain separate inner-shell faces (vertices not all
on a unit-cube boundary plane). Pushing a profile at depth `-1.0` on a full cube carves such
a tube (square tube: 10 logical faces, 32 baked triangles). Hole faces are ear-clipped with
hole bridging for preview/CSG/mesher/collision copy; inner walls and ring triangulation keep
the opening empty. Pousser/Tirer on a hole face uses `push_pull_profile_with_holes`: the
ring region (outer minus holes) is extruded/carved as a ring prism, so pushing the top ring
inward lowers the tube while preserving its hole. The chunk mesher emits inner walls whenever the hole is not fully
enclosed by six full neighbours. The shared SketchUp-style workspace (**Crayon** edge strokes with automatic planar faces + **Rectangle** +
**Cercle** + **Pousser/Tirer**, Undo/Redo, snap, page settings, shortcuts) draws free or parametric profiles on any visible face or on
the y=0 ground plane and extrudes/carves them inside the unit cube (concave profiles are triangulated into convex
polygons; new faces inherit the face slot or the chosen ground slot). Shapes support optional
per-face `name` metadata, face-slot renaming (synced to voxels using the shape) and
per-vertex UVs in [0,1]: the face inspector highlights/selects a face with numbered 3D
vertex labels and provides a 2D 0–1 UV editor (drag numbered points or edit U/V; triangles,
quads and concave N-gons all work, with the same triangulation edges as the mesher; a drag
records one undo step). The mesher adds the selected slot tile/span offsets to these UVs
when baking chunk vertices. Hole faces show outer + hole vertices with sequential numbers
and a 2D UV editor with multiple loops; hole vertices are editable like any other. Picking
excludes hole interiors; inner-wall faces are picked through the opening and vertex
markers/labels are depth-tested (hidden inner faces do not bleed through outer walls). It holds **all** visual geometry, including non-solid
geometry such as crossed quads, grass or vines (no `render_parts`). Shapes stay inside the unit
cell and are compiled into 8 oriented variants (4 horizontal turns × vertical flip; orientation
bits `(turns & 3) | (flip ? 4 : 0)`).

A **voxel** (`voxels/<id>.json`) binds:

```json
{
  "id": "campfire",
  "name": "Feu de camp",
  "registry_id": 100,
  "render": { "shape": "campfire_render" },
  "collision": { "shape": "campfire_collision" },
  "material": "campfire",
  "slots": {
    "base_side": { "tile": 0 },
    "base_top": { "tile": 5 },
    "fire": {
      "tile": 1,
      "tile_span": [1, 1],
      "animation": { "frame_count": 4, "duration_ms": 700, "frame_stride": 1 }
    }
  },
  "tags": ["campfire", "light_source", "decorative"],
  "light": { "type": "omni", "color": [1.0, 0.6, 0.28, 1.0], "energy": 2.2, "range": 7.5, "attenuation": 1.2, "offset": [0.5, 0.55, 0.5], "shadow": true, "flicker": {"amplitude": 0.12, "speed": 5.0} }
}
```

- `registry_id` is the integer stored in world volumes (unique, > 0; 0 = air).
- `render.shape` and `material` are required. `collision` is **optional**: absent = no
  collision mesh = traversable (no solid flag). See [CONTENT_PACK.md](CONTENT_PACK.md) for the
  full schema/validation rules.
- `slots` must cover exactly the render shape's slots. `tile` is the start tile (row-major in
  the material atlas), `tile_span` optional `[w,h]` (default `[1,1]`), `animation` optional:
  `frame_count` total frames including the start tile, `duration_ms` or `duration` seconds,
  `frame_stride` optional (default `tile_span.x`). Frames must fit in the atlas and not overlap.
- **Flipbook only**: no `uv_scroll`, no per-cell phase; all instances of a voxel animate in
  sync (`TIME` in the shader). Per-vertex `ARRAY_CUSTOM0` (`ARRAY_CUSTOM_RGBA_FLOAT`) carries
  `(start_tile, frame_count, frame_stride, duration_seconds)`; static slots carry
  `frame_count = 1, duration = 0`. The shader substitutes the frame UVs directly: no N-frame
  meshes and no CPU mesh rebuild.

At runtime a `VoxelWorld` chunk is a `Volume` of `ids` + per-cell `orientations`:

- `set_voxel(cell, id)` / `set_voxel_oriented(cell, id, turns, flip)` — authoritative edit,
  remeshes the chunk and affected boundary neighbours synchronously;
- `apply_voxel_edits([{cell, id, turns, flip}, ...])` — batched edits;
- `get_voxel(cell)` / `get_voxel_orientation(cell)`, `get_voxel_tags(cell)`,
  `has_voxel_tag(cell, tag)`;
- `raycast_voxel(from, dir, max_distance, filter = Callable())` → `{hit, cell, normal,
  distance, voxel_id, tags}`. The traversal is a DDA over voxels, independent from collision
  (traversable voxels are targetable). When a non-air candidate is met, `filter` (if valid) is
  called as `filter.call(cell, voxel_id, tags) -> bool`; `true` accepts, `false`/non-true skips
  the cell and continues. The starting cell is filtered too.

World cells are chunked (`chunk_size` 8–32, default 16) and streamed around one local observer
plus any number of extra observers (`set_stream_observer`), with priority, hysteresis and
occlusion-aware cross-chunk remeshing. Every `VoxelWorld` streams from an external chunk
source: wanted chunks emit `chunk_requested` and are supplied through `supply_chunk_volume`
(by a `VoxelGenerator` pipeline on the server, by the network client with server chunks, or
directly by game code). The world never generates terrain itself; generation lives in
game-layer `VoxelGenerator` passes ([GENERATION.md](GENERATION.md)).

### 2b. Chunk surfaces and alpha-blend voxels

- The mesher writes sequential triangles per **render group** (material parameters). A chunk
  gets **one `MeshInstance3D`** with one `ArrayMesh` containing one surface per non-empty
  render group, ordered opaque/alpha_scissor first and alpha_blend last; each surface receives
  the cached `ShaderMaterial` built by the addon from the fixed shader. There is no legacy
  opaque/translucent second mesh node.
- Occlusion: opaque and `alpha_scissor` voxels occlude neighbours; `alpha_blend` voxels do not
  hide opaque faces behind them, and adjacent alpha_blend cells cull shared faces.
- `get_chunk_info()` reports `triangles`, `alpha_blend_triangles`, `vertices`, `surfaces`,
  `render_groups`, `has_mesh`, `has_collision`, `collision_boxes`, `collision_shapes`,
  `collision_triangles`, `collision_triangles_naive`, `collision_signature`.
- Crossed quads are inner-shell polygons, emitted whenever the cell is not fully enclosed.
- Tests: `tests/occlusion_test.gd` covers exact clipping, orientations, inner shells, isolated
  fast path, multi-surface grouping and alpha_blend rules; `tests/voxel_slice_test.gd` covers
  materials/validation, grouping by material params, flipbook attributes/UV mapping and the
  campfire example.

## 2c. Collision shapes and greedy collision

- Collision uses **only** `collision_shapes/<id>.json` (geometry-only convex polygons; see
  [CONTENT_PACK.md](CONTENT_PACK.md)). Render shapes, slots, UVs and materials never influence
  physics. A voxel without `collision.shape` has no collider. The Collision editor shares the
  same SketchUp-style workspace as Forme (Crayon, Rectangle, Cercle and Pousser/Tirer profiles on faces or
  y=0 ground, constrained to the unit cube) and explicit render-to-collision copy-import;
  legacy box/prism/hole/extrude helpers are removed.
- `VoxelCollisionShape` (C++ resource) provides `make_box`, `add_box`, `subtract_box`,
  `add_convex_prism(center, sides, radius, height, rotation_y)`, `face_centroid`, `face_normal`,
  `push_pull_profile`, `clear`, `is_full_cube`, `validate`, `build_preview_mesh` and
  geometry-only data get/set. The Studio **Collision** page is a separate editor using this
  kernel; importing from a render shape is an explicit one-shot copy of positions
  (`VoxelContentPack.render_polygons_as_collision_data`), with no runtime link.
- Per chunk, the collision builder produces:
  - merged **`BoxShape3D`** children for full-cube collision cells, 3D greedy boxes keyed by
    `(collision shape geometry hash, orientation)`;
  - one **`ConcavePolygonShape3D`** for partial shapes: convex faces are baked to triangles,
    internal full-unit contact faces are skipped when the neighbour has the opposite full face,
    and coplanar unit faces with the same key are greedily merged into rectangles/triangles.
  - The chunk `StaticBody3D` sits on collision layer 1 (mask 0); mixed child shapes are allowed.
- Chunk collision is cached by signature = per-cell collision geometry hash + orientation +
  voxel size. Changing a voxel to another voxel with identical collision geometry (for example
  stone → dirt) reuses the body (`collision_builds` unchanged, `collision_cache_hits` grows);
  `collision_enabled = false` builds no bodies. Stats are exposed in `get_stats()` and
  `get_chunk_info()`.
- Tests: `tests/voxel_slice_test.gd` checks greedy box reduction, partial-face reduction,
  traversable voxels, cache reuse/rebuild and collision kernel operations; the walk integration
  test (`tests/walk_test.gd`) compares real player physics on the spawn room + course.

## 2d. Voxel tags and dynamic lights

- `tags` are free data-only strings stored in registry definitions; `get_voxel_tags(cell)` and
  `has_voxel_tag(cell, tag)` return/check them. No tag has implicit engine meaning; gameplay
  and raycast callables own their conventions.
- `light` profiles are optional data on voxels. `VoxelLightManager` (GDScript `Node3D`,
  `addons/voxel_framework/runtime/lights/voxel_light_manager.gd`) is a client-side pool of
  `OmniLight3D`/`SpotLight3D` nodes derived from loaded chunks and voxel profiles:
  - configurable `max_lights` (default 32), `max_shadow_lights` (default 4), `max_distance`
    (default 64 m), `camera` / `camera_path`, `world` / `world_path`, `enabled`;
  - candidates within `max_distance` are sorted by `priority` descending, normalized distance
    ascending, then cell coords; the first `max_lights` become active; active lights with
    `shadow = true` get shadows up to `max_shadow_lights`;
  - deterministic per-cell flicker: `energy * clamp(1 + amplitude * sin(speed * time + phase), 0, ...)`
    with a cell-coordinate hash for `phase`; `_process` advances time, `refresh()` and
    `advance_time(seconds)` are public for deterministic tests; no network traffic and no
    gameplay queries;
  - spot profiles use cell-local `direction`/`angle`/`angle_attenuation`, rotated by the cell
    orientation (same turn/flip convention as shapes).

## 3. Model parts — free CSG pieces (arms, legs, heads, weapons...)

A part (`parts/<id>.json`) is a reusable 3D piece:

- `forms`: CSG primitives — `kind: "box"` or `"prism"` (regular polygon, `sides` 3..12),
  `op: "add"` (union) or `"subtract"` (carve), with `position`, `rotation`, `size` — or
  **drawn profiles** `kind: "profile"` with `profile` (3D points on a support plane, 3..64
  points, convex or concave simple polygon), `normal`, `depth` and `op` (negative push/pull
  direction stored as `op: "subtract"` with positive `depth`);
- `slots`: named attachment pivots `{name, position, rotation}` used to articulate children
  (e.g. `head`, `arm_l`, `arm_r`, `leg_l`, `leg_r`, `top` on the golem body);
- `base_color`, optional `pixels_per_unit` (default 64 px/unit), and optional generated
  `textures/parts/<id>.png` (square atlas, 512×512 by default; each face gets a packed rect
  proportional to its physical dimensions, grown above 512 if the requested pixel density
  needs it).

`VoxelModelPart` bakes forms through BSP CSG (followed by a coplanar fragment merge into maximal simple faces so overlapping/stacked forms do not leave sliver fragments; touching coplanar fragments that cannot be merged into one simple face — such as the head front frame around its visor opening — are packed together as one logical atlas group preserving their relative 2D layout) into a mesh with an auto-generated variable-size UV atlas (face rects sized by physical dimensions × `pixels_per_unit`, shelf-packed with gutters)
(concave profiles are ear-clipped into triangle prisms and unioned). Studio **Partie** uses a
SketchUp-style workflow: a floating **Sélection / Crayon / Rectangle / Cercle / Pousser/Tirer**
tool palette, a **Réglages** page settings panel (circle point count 3–64 for future circles,
default 32; ground grid step/overflow/visibility with 2D preview) and a bottom
status/measurement bar. The ground grid is always visible around the model (depth-masked by
opaque preview geometry so it never draws lines across the edited shape/part): thin lines at
the grid step (default 0.05), medium lines every 0.1, bold lines at multiples of 0.5
(0/0.5/1 on the unit cube), overflowing 0.2 outside the modeled space with open ends (no
outer boundary square).
**Crayon** places edge strokes directly on a visible face or on the ground plane y=0 (click
adds a segment from the previous point, vertices/edges snap with priority over the grid —
a point landing on an existing segment splits it in two — and double-click/Enter ends the
chain). After every stroke the persistent sketch layer checks for a closed coplanar loop
and creates a planar sketch face; a stroke cutting a sketch face splits it into two faces and
deleting that stroke merges them back. Selecting a stroke opens the Forme stroke inspector
(editable endpoints constrained to the support plane, lock per endpoint, length moving the
unlocked point along the segment, angle in degrees: +X→+Z basis on the ground/sloped plan,
+Y→+Z fallback on a vertical plane without X; delete/Suppr). **Rectangle (R)** places a first
corner then the opposite corner; **Cercle (C)** places the center then drags/clicks the
diameter (32 points by default, setting changes future circles only). **Pousser/Tirer** works
on solid faces or detected sketch faces, previews the live extruded/carved solid along the
normal (positive = add, negative = carve, numeric depth editable) and commits on
click/Valider. Extruding a sketch face removes its old strokes/face so only the solid volume
remains; a negative extrusion collapsing the volume back to its origin plane clears the solid
and converts the boundary edges back to reversed sketch segments on that plane. Existing CSG
box/prism forms in part data are still baked, but new forms are authored only through
Crayon / Rectangle / Cercle + Pousser/Tirer (legacy form-list controls are removed). The page
also edits slots, previews the baked part and exports/regenerates/reloads the PNG texture. You can
repaint the PNG externally (e.g. in an image editor) and click reload; the part then uses the
new texture.

**New arm type** = a new part with your own forms/slots/texture (for example a `slot: "hand"`
on the forearm), assembled on a parent's shoulder slot in the model page.

## 4. Models — hierarchies through slots

A model (`models/<id>.json`) is a flat list of nodes; each node attaches a part to a parent or
to the root:

```json
{
  "id": "golem",
  "name": "Golem de pierre",
  "nodes": [
    {"name": "body",  "part_id": "body",  "parent": -1, "slot": "",       "position": [0,0,0], "rotation": [0,0,0], "scale": [1,1,1]},
    {"name": "head",  "part_id": "head",  "parent": 0,  "slot": "head",   "position": [0,0,0], "rotation": [0,0,0], "scale": [1,1,1]},
    {"name": "arm_l", "part_id": "arm",   "parent": 0,  "slot": "arm_l",  "position": [0,0,0], "rotation": [0,0,0], "scale": [1,1,1]},
    {"name": "arm_r", "part_id": "arm",   "parent": 0,  "slot": "arm_r",  "position": [0,0,0], "rotation": [0,0,0], "scale": [1,1,1]}
  ]
}
```

- `parent` is an index in the same node list (`-1` = root child).
- `slot` names a slot on the **parent node's part**; its position/rotation is the joint pivot.
  The node's own `position`/`rotation`/`scale` are local offsets added on top.
- Studio **Modèle** is viewport-first: an **Ouvrir un modèle** document-bar menu plus
  icon-only Nouveau/Dupliquer/Suppr./Ouvrir l'éditeur Partie actions (no left model list), a
  full-width 3D preview with the animation bar underneath and a minimal right inspector that
  creates nodes from available parts, picks parent/slot, edits local transforms, previews and
  plays linked animations. Validation reports missing parts, slots or invalid hierarchy.
- All other Studio content pages (Matériaux, Voxel, Animation, schema pages / Biomes / Entités)
  follow the same viewport-first rule: no left list, an icon-only **Ouvrir …** document-bar
  menu with Nouveau/Dupliquer/Suppr., preview in the center and the inspector on the right.

## 5. Animations — rigid transforms, no skinning

An animation (`animations/<id>.json`) targets one model (`"model": "golem"`), has `duration`,
`loop`, and `tracks`:

```json
{
  "id": "walk", "name": "Marche", "model": "golem", "duration": 1.0, "loop": true,
  "tracks": [
    {"target": "rotation", "node": "body", "slot": "arm_l",
     "keys": [{"time": 0.0, "value": [28, 0, 0], "interpolation": "linear"},
              {"time": 0.5, "value": [-28, 0, 0], "interpolation": "linear"},
              {"time": 1.0, "value": [28, 0, 0], "interpolation": "linear"}]},
    {"target": "translation", "node": "head", "keys": [...]},
    {"target": "scale", "node": "crystal", "keys": [...]}
  ]
}
```

- `target = "rotation"` + `node` + `slot` rotates the **joint** of that slot
  (`joint.rotation = base_rotation + value`).
- `target = "translation"` / `"scale"` modify that node's element relative to its base pose.
- Interpolation per key: `step`, `linear`, `quadratic`, `cubic`, `logarithmic`.
- No vertex deformation or remeshing: animation only updates Node3D transforms in
  `VoxelModelInstance._process`.

`VoxelModelInstance` builds the part hierarchy at setup, materialising one shared `Node3D`
joint per `(parent node, slot)`, and plays clips with `play(id)`, `seek(t)`, `stop_animation()`,
`animation_speed`; `animation_finished(id)` fires at the end of non-looping clips. The optional
`mesh_cache` dictionary shares baked part meshes **and** materials (`@material:<part_id>`)
across every instance using that cache. Character parts still use StandardMaterial3D until the
character base-shader chantier.

For gameplay, `VoxelVisualEntity` wraps a model and maps a **free key → animation dictionary**
(`animations`, e.g. `{"idle": "idle", "walk": "walk", "attack": "walk"}`). Call
`play_animation(key, restart)` to play the animation mapped to a key; it emits
`animation_changed(key, animation_id)` and logs a strict engine error + returns false when the
key is undefined (GDScript has no catchable throw) — use `has_animation(key)` /
`get_animation_id(key)` to probe first. `set_move_velocity(velocity)` picks the conventional
`idle` / `walk` / `run` keys **when present** using `walk_threshold`/`run_threshold`; subclass
hook `_on_definition_applied(definition, snapshot)` attaches gameplay.

## 6. Building, loading and validating the pack

```gdscript
var pack := VoxelContentPack.load_or_create()          # user://pack seeded from res://starter_pack
MiniVoxelContent.install(pack)                         # example content (biomes, campfire...)
MiniVoxelVisuals.install(pack)                         # example pure visual entities
var snapshot := pack.build_snapshot(true)               # registry + parts + models + animations + custom
world.set_registry(snapshot["registry"])

var golem := VoxelModelInstance.new()
add_child(golem)
golem.setup_from_snapshot(snapshot, "golem", shared_cache)
golem.play("walk")
```

- `pack.save()` writes canonical JSON + PNG into the working pack directory.
- `pack.content_hash()` / `VoxelContentPack.hash_directory(dir)` is the SHA-256 used by saves
  and the multiplayer handshake.
- `pack.validate()` checks materials (atlas file/grid/params), render shapes, geometry-only
  collision shapes, voxel references (render/material/collision), slot tiles/flipbook frames,
  tags, light profiles, unique voxel registry ids, parts, models, slots, animations and custom
  types; `tools/validate.gd` does the same for the starter pack.
- `load_or_create()` replaces `user://pack` when the bundled starter pack version is newer
  (starter pack is format 2 / version 2.0.0).
- Studio saves trigger the host reload (`pack_saved`), and the mini-game restarts its
  authoritative server so client and server share the new pack hash.

## 7. Creating content: quick paths

| Goal | Studio path | Files written | Runtime |
| --- | --- | --- | --- |
| New material/atlas | **Matériaux** → new / import PNG | `materials/<id>.json`, `textures/materials/...png` | `VoxelMaterial` → fixed-shader `ShaderMaterial` |
| New render geometry | **Forme** → new shape | `shapes/<id>.json` | `MeshSpec` oriented polygons, slots/UVs |
| New collision geometry | **Collision** → new / import copy | `collision_shapes/<id>.json` | `VoxelCollisionShape` → greedy chunk collision |
| New block | **Voxel** → render/collision/material + slot tiles/flipbook + tags/light | `voxels/<id>.json` | `VoxelRegistry`, `VoxelWorld` cell ids, `VoxelLightManager` |
| New arm / limb / weapon / piece | **Partie** → Crayon/Rectangle/Cercle/Pousser-Tirer or CSG forms, slots, texture | `parts/<id>.json`, `textures/parts/<id>.png` | `VoxelModelPart` |
| New creature/machine model | **Modèle** → nodes via parts + slots | `models/<id>.json` | `VoxelModel` → `VoxelModelInstance` |
| New animation | **Animation** → tracks/keys | `animations/<id>.json` | `VoxelAnimation` → `play()` |
| New generic visual entity | **Entités** (visual kit) | `entities/<id>.json` | `VoxelVisualEntity` |
| New game data type (biome, monster, equipment...) | custom schema/creator page | `<folder>/<id>.json` | `snapshot["custom"][type][id]` |

### Common pitfalls

- `registry_id` must be unique and > 0; adding a voxel in Studio does not collide because the
  editor checks existing ids.
- Render shape polygons must stay inside the unit cube and be simple planar polygons (convex
  or concave; concave faces are ear-clipped automatically — collision shapes stay convex);
  every render shape slot must be configured in the voxel's `slots` map, and every frame
  rectangle must fit in the material atlas without overlapping.
- A voxel without `collision.shape` is traversable; collision never comes from render geometry.
- Model `parent` is an integer **index**, not a node name; `slot` must exist on the parent
  part.
- Animation rotation targets use `(node, slot)` of the joint; translation/scale targets use the
  node name. Keep `"model"` matching the intended model id.
- Part/material textures: the generated/imported PNG can be repainted externally; use Studio
  reload/import so the pack hash changes and clients/servers reload the pack.
- In multiplayer, both sides must share the same pack hash; content is data-only, scripts are
  never loaded from the pack.
