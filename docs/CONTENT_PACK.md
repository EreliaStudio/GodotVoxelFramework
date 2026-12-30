# Content pack format (v1)

A content pack is a directory of **data only**: JSON definitions and PNG textures. It never
contains scripts or executable content. At runtime the game copies `res://starter_pack/` to
`user://pack/` on first launch; the in-game creator edits that copy. When the bundled starter
pack has a newer `version` than the working copy, `VoxelContentPack.load_or_create()` replaces
`user://pack/` with the new starter pack (v1.1.0 adds `wall`/`muret` shapes, six voxels and an
updated atlas); same-version edits are kept.

```text
pack/
  pack.json
  shapes/<id>.json
  voxels/<id>.json
  parts/<id>.json
  models/<id>.json
  animations/<id>.json
  textures/atlas.png
  textures/parts/<part_id>.png
```

## `pack.json`

```json
{
  "format": 1,
  "id": "starter",
  "name": "Starter Pack",
  "version": "1.1.0",
  "description": "...",
  "atlas": { "texture": "textures/atlas.png", "grid": [4, 4] }
}
```

## Custom content types

Besides the built-in folders (`shapes`, `voxels`, `parts`, `models`, `animations`), a pack can
store game-defined content types in additional folders (e.g. `biomes/`, `quests/`, `recipes/`).
Each definition is a data-only JSON file `<pack>/<folder>/<id>.json`; the game registers the
type schema in code (folder, validation, optional builder). All pack files participate in the
content hash and zip export. See [EXTENDING_CONTENT.md](EXTENDING_CONTENT.md) for the
`VoxelContentPack` generic API and custom creator pages.

## Shape

Unit-cube convex polygons with a declared slot list:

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

- Positions are in `[0, 1]³`; polygons must be convex, coplanar and consistently wound.
- Default shapes `slab` (half-height slab), `slope` (wedge rising toward +X) and `stairs`
  (two-step staircase along +X) use sparkle's fixture geometry and orientation convention.
- CSG default shapes: `wall` (1×1×0.25 panel running along X, centered on Z), `muret` (0.75-high
  low wall, 0.25 thick, with a 0.34-deep top cap), plus `post`, `window` and `bracket`.
- At runtime a shape has 8 oriented mesh variants (4 horizontal turns × vertical flip), used
  for voxel cells carrying orientation bits. For `wall`/`muret`, `turns=0` runs along X and
  `turns=1` runs along Z, so they form continuous walls when placed side by side.
- Occlusion classification follows Sparkle: a polygon is a **boundary face** when all its
  vertices lie on one of the six unit-cube planes (0 or 1 on X/Y/Z); every other polygon
  (sloped tops, cavity walls, stepped inner faces…) is an **inner-shell** polygon. Boundary
  faces are clipped exactly against opposite-facing boundary faces of neighbouring voxels in
  both orientations; inner shells are hidden only when all six neighbours fully occlude the
  cell, so shapes stay watertight from every visible side.
- The prefab editor (Voxel Studio) saves block orientations as `turns` (0..3) and `flip` (bool) using the same
  convention (`orientation = turns | (flip ? 4 : 0)`).

## Voxel

```json
{
  "id": "stairs_planks",
  "name": "Escalier en bois",
  "registry_id": 15,
  "shape": "stairs",
  "slot_sprites": { "side": 8, "top": 8, "bottom": 8, "profile": 8 },
  "fallback_color": [0.62, 0.45, 0.27, 1.0]
}
```

`registry_id` is the numeric ID stored in the world (0 = air), unique and > 0.
`slot_sprites` maps each shape slot to an atlas tile index (`row * grid.x + col`).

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
  512×512 PNG generated from the part's base colour and face shading. Repaint it externally and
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

1. Select a part in **Partie**.
2. Copy the texture path (PNG under `user://pack/textures/parts/<id>.png`) or export it to
   `user://exports`.
3. Repaint the PNG in an external editor.
4. Press **Recharger** in the Part page — the preview and runtime models pick up the new
   texture. Saving/exporting the pack includes the updated PNG.
