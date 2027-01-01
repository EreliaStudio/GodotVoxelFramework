# Content pack format (v2)

A content pack is a directory of **data only**: JSON definitions and PNG textures. It never
contains scripts or executable content. At runtime the game copies `res://starter_pack/` to
`user://pack/` on first launch; the in-game creator edits that copy. When the bundled starter
pack has a newer `version` than the working copy, `VoxelContentPack.load_or_create()` replaces
`user://pack/` with the new starter pack.

```text
pack/
  pack.json
  materials/<id>.json
  shapes/<id>.json              render shapes (slots + UVs)
  collision_shapes/<id>.json    geometry-only collision shapes
  voxels/<id>.json
  parts/<id>.json
  models/<id>.json
  animations/<id>.json
  textures/materials/<file>.png
  textures/parts/<part_id>.png
```

## `pack.json`

```json
{
  "format": 2,
  "id": "starter",
  "name": "Starter Pack",
  "version": "2.0.0",
  "description": "..."
}
```

There is **no global atlas** in v2: every material owns its atlas PNG and tile grid.

## Custom content types

Besides the built-in folders (`materials`, `shapes`, `collision_shapes`, `voxels`, `parts`,
`models`, `animations`), a pack can store game-defined content types in additional folders
(e.g. `biomes/`, `quests/`, `recipes/`). Each definition is a data-only JSON file
`<pack>/<folder>/<id>.json`; the game registers the type schema in code (folder, validation,
optional builder). All pack files participate in the content hash and zip export. See
[EXTENDING_CONTENT.md](EXTENDING_CONTENT.md) for the `VoxelContentPack` generic API and custom
creator pages.

## Material (`materials/<id>.json`)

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
  "emission": { "color": [1.0, 0.5, 0.16, 1.0], "energy": 0.32 }
}
```

- `atlas.texture` is a relative PNG path inside the pack; `columns` / `rows` define an equally
  sized tile grid (texture width/height must be divisible by columns/rows).
- Tile index is row-major: `row * columns + col`.
- Defaults: `tint` white, `roughness` 0.85, `metallic` 0.0, `alpha_mode` `opaque`,
  `cull_mode` `back`, `emission` black / energy 0.
- `alpha_mode`: `opaque` (texture alpha ignored, occludes neighbours), `alpha_scissor`
  (alpha < 0.5 discarded, opaque pass, occludes), `alpha_blend` (translucent surface, does
  not occlude neighbours).
- `cull_mode`: `back` or `disabled` (double-sided, needed for crossed quads).
- `emission` is a material property (bloom/glow) applied to every slot using the material;
  it is separate from the voxel `light` profile (dynamic lighting).
- Packs contain no shader code or shader ids: voxels use the addon's fixed base shader.
- Several voxels may reference the same material, and several materials may reference the same
  PNG. Render surfaces are grouped by **material render parameters** (texture + grid + tint +
  roughness + metallic + alpha_mode + cull_mode + emission): equal parameters share one
  surface, different parameters produce separate surfaces while the PNG stays shared.

## Render shape (`shapes/<id>.json`)

Unit-cube simple planar polygons (convex or concave) with a declared slot list and normalized UVs:

```json
{
  "id": "slope",
  "name": "Pente (slope)",
  "data": {
    "slots": ["side", "top", "bottom", "profile"],
    "polygons": [
      {
        "slot": "top",
        "positions": [[0, 0, 1], [1, 1, 1], [1, 1, 0], [0, 0, 0]],
        "uvs": [[1, 0], [1, 1], [0, 1], [0, 0]]
      }
    ]
  }
}
```

- Positions are in `[0, 1]³`; polygons must be simple (non-self-intersecting), coplanar and
  consistently wound. Concave faces (for example a staircase side with more than 4 vertices)
  are supported: they are ear-clipped into `N-2` triangles for preview/CSG/meshing while the
  stored polygon keeps its original vertices/UVs and optional `name`. A face may also
  contain holes: `"holes": [{"positions": [[x,y,z], ...], "uvs": [[u,v], ...]}, ...]`.
  Hole loops are simple coplanar loops strictly inside the outer loop, non-intersecting,
  3–32 vertices each (max 8 holes), with UVs in `[0,1]` matching their positions. After CSG,
  coplanar pieces sharing plane/slot/name are merged back into maximal faces: a square tube
  top face is one face with 4 outer + 4 hole vertices (10 logical faces total: 2 hole faces,
  4 outer walls, 4 inner walls), triangulated with hole bridging (8 ring triangles). Faces
  whose shared vertices carry conflicting UVs stay split. Pousser/Tirer on a hole face
  creates/subtracts a matching ring prism (hole preserved). Copying a hole-face render shape
  to collision triangulates the holes so the opening stays empty.
- The render shape holds **all** visual geometry of the cell, including non-solid geometry
  such as crossed flame quads, grass or vines (there is no `render_parts`).
- `uvs` are normalized `[0,1]` inside the slot's image rectangle (one tile, or a multi-tile
  `tile_span`). They can be edited per vertex (outer loop then hole loops, sequential
  numbering) in the Forme face inspector (2D 0–1 UV editor with loop outlines); values
  outside `[0,1]` are rejected. Slots are just named regions mapped by the voxel. Inset full-tile UVs by
  about one texel (`1 / tile_size`) when the tile touches opaque neighbour tiles so nearest
  sampling on edge-on quads never bleeds across the atlas grid.
- Default shapes: `cube`, `slab`, `slope`, `stairs` and CSG shapes `wall`, `muret`, `post`,
  `window`, `bracket`.
- At runtime a render shape has 8 oriented mesh variants (4 horizontal turns × vertical
  flip), used for voxel cells carrying orientation bits (`orientation = turns | flip << 2`).
- Occlusion follows Sparkle: boundary polygons lie on the six unit-cube planes and are
  clipped exactly against neighbours; inner-shell polygons are hidden only when all six
  neighbours fully occlude the cell.

## Collision shape (`collision_shapes/<id>.json`)

Dedicated geometry-only format (no slots, UVs, materials or textures):

```json
{
  "id": "campfire_collision",
  "name": "Feu de camp · dalle",
  "data": {
    "polygons": [
      {"positions": [[0.04, 0.25, 0.04], [0.96, 0.25, 0.04], [0.96, 0.25, 0.96], [0.04, 0.25, 0.96]]}
    ]
  }
}
```

- Every polygon is convex, coplanar, 3+ vertices, inside `[0,1]³`, non-degenerate and
  consistently wound.
- The Studio **Collision** editor uses the shared SketchUp workspace (Crayon, Rectangle, Cercle
  and Pousser/Tirer profiles on faces or y=0 ground, hierarchical ground grid, page settings)
  plus explicit import-copy from a render shape; legacy
  box/prism/hole/extrude helpers are removed. Operations bake into final convex polygons.
- Importing a render shape copies polygon positions only (slots/UVs stripped). There is no
  runtime link: editing the render shape never changes collision.

## Voxel (`voxels/<id>.json`)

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
  "light": {
    "type": "omni",
    "color": [1.0, 0.6, 0.28, 1.0],
    "energy": 2.2,
    "range": 7.5,
    "attenuation": 1.2,
    "offset": [0.5, 0.55, 0.5],
    "shadow": true,
    "priority": 0,
    "flicker": { "amplitude": 0.12, "speed": 5.0 }
  }
}
```

- `registry_id` is the numeric ID stored in the world (0 = air), unique and > 0.
- `render.shape` and `material` are required. `collision` is optional: **absent = no
  collision mesh = traversable** (no separate solid flag).
- `slots` must map exactly every slot of the render shape:
  - `tile`: start tile index (frame 0) in the material atlas.
  - `tile_span`: optional `[w, h]` (default `[1, 1]`) rectangle covered by one frame.
  - `animation` (optional flipbook): `frame_count` is the total number of frames
    **including** the start tile (integer >= 2); duration is `duration_ms` (> 0) or
    `duration` in seconds (> 0), exactly one; `frame_stride` is optional (default
    `tile_span.x`, e.g. `columns` for a vertical sheet). Frame `f` starts at linear tile
    `tile + f * frame_stride`; every frame rectangle must fit in the grid and frames must
    not overlap. No `uv_scroll` and no per-cell phase: all instances animate in sync. UVs
    are substituted in the fixed base shader from per-vertex `ARRAY_CUSTOM0` data
    `(start_tile, frame_count, frame_stride, duration_seconds)`.
- `tags`: optional list of unique non-empty strings. Free game-defined metadata, no reserved
  tags and no implicit engine semantics. Runtime helpers: `VoxelWorld.get_voxel_tags(cell)` /
  `has_voxel_tag(cell, tag)` and the `filter` callable of `raycast_voxel(from, direction,
  max_distance, filter)` called as `filter.call(cell, voxel_id, tags) -> bool` (true accepts,
  false/non-true skips and continues).
- `light`: optional dynamic light profile. Defaults: `type` `omni`, color white, `energy`
  1.0, `range` 8.0, `attenuation` 1.0, `offset` `[0.5, 0.5, 0.5]`, `shadow` true, `priority` 0,
  `flicker` amplitude 0 / speed 0. Spot fields: `direction` cell-local vector (default
  `[0,-1,0]`), `angle` degrees 1..180 (default 45), `angle_attenuation` (default 1.0).
  A client-side `VoxelLightManager` pools `OmniLight3D`/`SpotLight3D` nodes with configurable
  budgets (defaults: 32 active lights, 4 shadowed lights, 64 m distance culling) and
  deterministic cell-hash flicker.

## Part

```json
{
  "id": "body",
  "name": "Torse",
  "forms": [
    { "op": "add", "kind": "box", "position": [0, 2, 0], "rotation": [0, 0, 0], "size": [2, 2, 1.1], "sides": 6 },
    { "op": "subtract", "kind": "box", "position": [0, 0.5, 0.5], "rotation": [0, 0, 0], "size": [0.8, 0.8, 0.8], "sides": 6 }
  ],
  "slots": [
    { "name": "head", "position": [0, 3, 0], "rotation": [0, 0, 0] }
  ],
  "base_color": [0.34, 0.5, 0.7, 1],
  "texture": "textures/parts/body.png"
}
```

- Forms are combined in order with CSG (`add` = union, `subtract` = difference).
- `position` is the form center; `rotation` is in degrees; `size` is the full extents.
- Prisms are regular `sides`-gons (3–12) extruded along Y.
- Slots are named articulation anchors (position and rotation in part space).
- The baked mesh maps every resulting polygon into a deterministic UV atlas; `texture` is a
  variable-size face rect atlas (pixel size proportional to face dimensions × `pixels_per_unit`, 512×512 by default) generated from the part's base colour and face shading. Repaint it externally and
  press **Recharger** in the Part page, or **Régénérer** to recreate it from geometry.

## Model

```json
{
  "id": "golem",
  "name": "Golem de pierre",
  "nodes": [
    { "name": "body", "part_id": "body", "parent": -1, "slot": "", "position": [0, 0, 0], "rotation": [0, 0, 0], "scale": [1, 1, 1] },
    { "name": "head", "part_id": "head", "parent": 0, "slot": "head", "position": [0, 0, 0], "rotation": [0, 0, 0], "scale": [1, 1, 1] }
  ]
}
```

Exactly one root (`parent: -1`); every other node attaches to a `slot` of its parent node and
must have a unique `name`.

## Animation

```json
{
  "id": "walk",
  "name": "Marche",
  "model": "golem",
  "duration": 1.0,
  "loop": true,
  "tracks": [
    {
      "target": "rotation",
      "node": "body",
      "slot": "arm_l",
      "keys": [
        { "time": 0.0, "value": [28, 0, 0], "interpolation": "linear" },
        { "time": 0.5, "value": [-28, 0, 0], "interpolation": "linear" },
        { "time": 1.0, "value": [28, 0, 0], "interpolation": "linear" }
      ]
    }
  ]
}
```

- `rotation` targets a joint `(parent node, slot)`; `value` is Euler degrees.
- `translation` and `scale` target a node name; translation is additive and scale multiplies
  the node's base scale.
- Interpolations: `linear`, `quadratic`, `cubic`, `logarithmic`, `step`.
- Keyframes are evaluated independently per channel; no vertex deformation or remeshing.

## Hashing and zip export

`VoxelContentPack.content_hash()` saves the pack and hashes every non-import file (sorted
relative path + bytes) with SHA-256. `export_zip(path)` writes the pack directory into a zip
using Godot's `ZIPPacker` (readable with `ZIPReader`). Hashing/export do not include editor or
`.import`/`.uid` files.

## External texture workflow

1. Select a material in **Matériaux** (or a part in **Partie**).
2. Copy the texture path (PNG under `user://pack/textures/materials/` or
   `user://pack/textures/parts/`) or export it to `user://exports`.
3. Repaint the PNG in an external editor.
4. Press **Recharger** in the page (or re-import the material atlas); the preview and runtime
   models/worlds pick up the new texture. Saving/exporting the pack includes the updated PNG.
