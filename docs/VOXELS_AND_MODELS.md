# Voxels & 3D models — how the base works

This is the core of the framework: a **data-only content pack** (JSON + PNG) compiled into
native runtime resources, and two runtime paths built on it:

```text
starter_pack/ or user://pack (JSON + PNG, no scripts)
  shapes/*.json        convex polygons in a unit cube (block geometry)
  voxels/*.json        registry id + shape id + atlas sprites / fallback colour
  parts/*.json         CSG forms + articulation slots + texture PNG
  models/*.json        hierarchy of part instances attached through slots
  animations/*.json    rigid transform clips (joint rotation, node translation/scale)
  entities/*.json      optional pure visual entities (VoxelVisualKit)
  textures/atlas.png   block atlas
  textures/parts/*.png generated 512×512 part textures
        │
        │ VoxelContentPack.load_dir() / build_snapshot()
        ▼
snapshot = {
  registry:    VoxelRegistry   (C++ MeshSpec: shapes × 8 orientations, UV slots, atlas/material)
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
  occlusion mesher / collision         play("walk") / seek() / joints
```

The pack is the **single source of truth** for visual assets. Games, rendering, Studio, saves
and multiplayer all use the same snapshot/hash.

## 1. Shapes — block geometry

A shape is a set of convex polygons in the unit cube `[0,1]³`. Each polygon has:

- `positions`: 3+ points inside the unit cube;
- `slot`: material slot name (`top`, `bottom`, `side`, `cut`, `profile`, ...), mapped to an
  atlas sprite by the voxel definition;
- `uvs`: UV coordinates inside the unit-cube face, mapped into the slot's atlas cell.

Shapes are edited in Studio **Forme** as CSG-style polygons (extrude/pocket/add/cut faces), and
validated (convexity, bounds, orientations). The starter pack ships a cube plus Sparkle-style
`slab`, `slope`, `stairs` and CSG extras `wall`, `muret`, `post`, `window`, `bracket`.

Each shape is compiled in C++ into 8 oriented variants:

- horizontal turns `turns = 0..3`: `(x, z) → (z, 1 - x)` repeated;
- vertical flip (`y → 1 - y`, winding reversed);
- packed orientation = `(turns & 3) | (flip ? 4 : 0)`.

The occlusion mesher uses these oriented polygons, full-cube/face shortcuts, exact 2D clipping
against neighbour boundary polygons, inner-shell culling and a thread-safe cache. Rendering and
collision shapes come from the same clipped triangles. See
[ARCHITECTURE.md](ARCHITECTURE.md) for the mesher internals.

**Add a new block form**: Studio → *Forme* → new shape → edit polygons/faces → save; then
Studio → *Voxel* → new voxel using that shape, choose the atlas sprite for each slot, give it
a stable registry id > 0. No C++ rebuild needed.

## 2. Voxels — blocks placed in the world

A voxel definition (`voxels/<id>.json`) binds:

```json
{
  "id": "bricks",
  "name": "Briques",
  "registry_id": 8,
  "shape": "cube",
  "slot_sprites": {"top": 9, "side": 9, "bottom": 9, "cut": 9},
  "fallback_color": [0.6, 0.62, 0.66, 1.0]
}
```

- `registry_id` is the integer stored in world volumes (must be unique and > 0; 0 = air).
- `shape` references `shapes/`; missing shapes fall back to a full cube at runtime but fail
  pack validation.
- `slot_sprites` maps each shape slot to an atlas sprite index (row-major in `atlas.grid`).
- `fallback_color` is used when no atlas texture is present or a slot has no sprite.

`build_registry()` creates `VoxelRegistry`; its C++ `MeshSpec` sorts definitions by id and
bakes UVs/colours, so meshing never resolves atlas slots at runtime.

At runtime a `VoxelWorld` chunk is a `Volume` of `ids` + per-cell `orientations`:

- `set_voxel(cell, id)` / `set_voxel_oriented(cell, id, turns, flip)` — authoritative edit,
  remeshes the chunk and affected boundary neighbours synchronously;
- `apply_voxel_edits([{cell, id, turns, flip}, ...])` — batched edits (rooms, prefabs, network
  edits);
- `get_voxel(cell)` / `get_voxel_orientation(cell)`, `raycast_voxel(from, dir, max_distance)`
  → `{hit, cell, normal, ...}` used for break/place;
- `Volume` snapshots are shared immutably with worker threads; edits use copy-on-write.

World cells are chunked (`chunk_size` 8–32, default 16) and streamed around one local observer
plus any number of extra observers (`set_stream_observer`), with priority, hysteresis and
occlusion-aware cross-chunk remeshing. Every `VoxelWorld` streams from an external chunk
source: wanted chunks emit `chunk_requested` and are supplied through `supply_chunk_volume`
(by a `VoxelGenerator` pipeline on the server, by the network client with server chunks, or
directly by game code). The world never generates terrain itself; generation lives in
game-layer `VoxelGenerator` passes ([GENERATION.md](GENERATION.md)).

## 2b. Translucent voxels (water, glass)

Add `"translucent": true` to a voxel definition (`voxels/water.json`, `voxels/glass.json`, ...).
The C++ `VoxelDefinition` exposes `translucent`; `VoxelContentPack.build_registry()` forwards
it from the pack JSON, and `VoxelRegistry.build_definition_mesh()` uses a translucent material
for previews.

- The mesher emits translucent cells into a separate surface (`MeshArrays.translucent_vertices`);
  `VoxelWorld` builds a second `ChunkTranslucent` mesh with `make_material(true)`
  (`TRANSPARENCY_ALPHA`, double-sided) next to the opaque chunk mesh. `get_chunk_info()` reports
  `translucent_triangles` and `has_translucent_mesh`; chunk statistics count both surfaces.
- Occlusion rules: translucent neighbours do **not** hide opaque faces behind them; opaque
  neighbours still hide the touching translucent face; adjacent translucent cells cull their
  shared face (no internal water/glass faces).
- Transparency comes from the atlas sprite alpha (or the fallback colour alpha when no atlas
  is present). Collision currently includes translucent geometry (glass is solid; water is
  solid until swimming/fluid gameplay is added).
- Tests: `tests/occlusion_test.gd` covers translucent cube surfaces, adjacent culling,
  stone-behind-glass visibility and a live `VoxelWorld` translucent chunk mesh.

## 3. Model parts — free CSG pieces (arms, legs, heads, weapons...)

A part (`parts/<id>.json`) is a reusable 3D piece:

- `forms`: CSG primitives — `kind: "box"` or `"prism"` (regular polygon, `sides` 3..12),
  `op: "add"` (union) or `"subtract"` (carve), with `position`, `rotation`, `size`;
- `slots`: named attachment pivots `{name, position, rotation}` used to articulate children
  (e.g. `head`, `arm_l`, `arm_r`, `leg_l`, `leg_r`, `top` on the golem body);
- `base_color` and optional generated `textures/parts/<id>.png` (512×512).

`VoxelModelPart` bakes forms through BSP CSG into a mesh with auto-generated UV atlas. Studio
**Partie** edits forms/slots, previews the baked part, exports/regenerates/reloads the PNG
texture. You can repaint the PNG externally (e.g. in an image editor) and click reload; the
part then uses the new texture.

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
- Studio **Modèle** creates nodes from available parts, picks parent/slot, edits local
  transforms, previews and plays linked animations. Validation reports missing parts, slots or
  invalid hierarchy.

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
across every instance using that cache.

For gameplay, `VoxelVisualEntity` wraps a model and maps roles to animations:
`animation_idle/walk/run/attack/hurt/death`; `set_move_velocity(velocity)` picks idle/walk/run
using `walk_threshold`/`run_threshold`; `play_attack()` etc.; `role_changed` signal; subclass
hook `_on_definition_applied(definition, snapshot)` to attach gameplay.

## 6. Building, loading and validating the pack

```gdscript
var pack := VoxelContentPack.load_or_create()          # user://pack seeded from res://starter_pack
DemoCustomContent.install(pack)                         # game custom type(s), e.g. biome
MiniVoxelContent.install(pack)                          # example mini-game extensions (this repo)
MiniVoxelVisuals.install(pack)                          # example pure visual entities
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
- `pack.validate()` checks shapes, unique voxel registry ids, shapes references, parts,
  models, slots, animations and custom types; `tools/validate.gd` does the same for the
  starter pack.
- `load_or_create()` replaces `user://pack` when the bundled starter pack version is newer.
- Studio saves trigger the host reload (`pack_saved`), and the mini-game restarts its
  authoritative server so client and server share the new pack hash.

## 7. Creating content: quick paths

| Goal | Studio path | Files written | Runtime |
| --- | --- | --- | --- |
| New block geometry | **Forme** → new shape | `shapes/<id>.json` | `MeshSpec` oriented polygons |
| New block | **Voxel** → shape + atlas slots + id | `voxels/<id>.json` | `VoxelRegistry`, `VoxelWorld` cell ids |
| New arm / limb / weapon / piece | **Partie** → CSG forms, slots, texture | `parts/<id>.json`, `textures/parts/<id>.png` | `VoxelModelPart` |
| New creature/machine model | **Modèle** → nodes via parts + slots | `models/<id>.json` | `VoxelModel` → `VoxelModelInstance` |
| New animation | **Animation** → tracks/keys | `animations/<id>.json` | `VoxelAnimation` → `play()` |
| New generic visual entity | **Entités** (visual kit) | `entities/<id>.json` | `VoxelVisualEntity` |
| New game data type (biome, monster, equipment...) | custom schema/creator page | `<folder>/<id>.json` | `snapshot["custom"][type][id]` |

### Common pitfalls

- `registry_id` must be unique and > 0; adding a voxel in Studio does not collide because the
  editor checks existing ids.
- Shape polygons must stay inside the unit cube and remain convex; slot names must match the
  `slot_sprites` keys of the voxel.
- Model `parent` is an integer **index**, not a node name; `slot` must exist on the parent
  part.
- Animation rotation targets use `(node, slot)` of the joint; translation/scale targets use the
  node name. Keep `"model"` matching the intended model id.
- Part textures: the generated PNG can be repainted externally; use Studio reload so the pack
  hash changes and clients/servers reload the pack.
- In multiplayer, both sides must share the same pack hash; content is data-only, scripts are
  never loaded from the pack.
