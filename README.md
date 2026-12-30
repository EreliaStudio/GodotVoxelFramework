# Godot Voxel Framework

**v0.4.0 — generic voxel game skeleton with an in-game content creator.**
A Godot 4.8 addon built on a C++23 GDExtension (`godot-cpp` 10.0.1-stable) plus runtime GDScript.
It ships a small playable voxel demo and a full **in-game creator** (F7) to author shapes,
voxels, free-form model parts, models and Sparkle-style animations — all stored in a
**data-only content pack** (JSON + PNG).

![Game demo — spawn facing the predefined room](docs/screenshots/game.png)

**Predefined spawn room** — open-air hall, inverted-slab mezzanine + slope ramp, grand staircase, covered corridor and raised small room:

![Predefined room overview](docs/screenshots/room-overview.png)

| Creator — Modèle | Creator — Partie |
| --- | --- |
| ![Model page](docs/screenshots/creator-model.png) | ![Part page](docs/screenshots/creator-part.png) |

| Creator — Forme | Creator — Voxel |
| --- | --- |
| ![Shape page](docs/screenshots/creator-shape.png) | ![Voxel page](docs/screenshots/creator-voxel.png) |

![Animation page](docs/screenshots/creator-animation.png)

## Run the demo

Requirements: Godot **4.8** (Forward+). The compiled Linux editor library is checked in under
`addons/voxel_framework/bin/`; rebuild it with `scripts/build.sh` after touching C++.

```bash
godot --path .            # or run game/main.tscn from the editor
```

- **WASD / mouse** — move, look; **Space** jump; **Shift** sprint.
- **Left click / right click** — break / place the selected voxel.
- **1–9** — select a voxel in the hotbar.
- **R** — rotate the voxel about to be placed (0°, 90°, 180°, 270°).
- **F** — flip the voxel vertically (stairs, slopes, slabs…).
- **F7** — open/close the in-game **Voxel Creator**.
- **Esc** — pause menu (Resume, Open Creator, Quit).

The bundled starter pack is copied to `user://pack` on first launch. The creator edits that
copy; saving reloads the world, voxels, textures, showcase models and hotbar. Delete
`user://pack` to restore the bundled starter content.

## What works

### Content types (data-only pack)

| Type | Description |
| --- | --- |
| **Shape** | Convex polygon shapes edited with CSG (face extrusion/pockets, through-holes, base cube). Ships with Sparkle-compatible default `slab`, `slope` and `stairs` shapes plus CSG extras. |
| **Voxel** | `VoxelDefinition` = shape + per-slot atlas sprites + fallback colour, with a unique registry ID. |
| **Part** | Free geometric forms (boxes and regular prisms) combined with CSG, articulation slots, baked mesh with automatic UV atlas and a generated 512×512 PNG texture that can be repainted externally and reloaded. |
| **Model** | Hierarchy of part instances attached through named articulation slots. |
| **Animation** | Sparkle-style clips: rotation at a joint `(parent node, slot)`, translation and scale of nodes, keyframes with linear/quadratic/cubic/logarithmic/step interpolation, duration and loop. No vertex deformation, no remeshing during playback. |

### In-game creator (F7)

- **Forme** — shape list, 3D preview with click face picking, extrude/carve with depth, X/Y/Z
  through-holes, base cube, undo, live validation and volume/shell info.
- **Voxel** — definition list, registry ID, shape binding, fallback colour, atlas grid sprite
  picker per slot, textured preview with orientation preview (rotation + vertical flip), PNG
  atlas import.
- **Partie** — free-form modeling (add box/prism, subtractive forms), transforms, slot editor
  with 3D markers, CSG bake info, generated texture preview, export path, copy path, reload
  after external repaint, regenerate texture.
- **Modèle** — node hierarchy, add/remove nodes, choose part/parent/slot, transforms, preview
  animation selector/play/stop.
- **Animation** — clips, model binding, duration/loop, track list (rotation joints,
  translation, scale), keyframes, timeline scrubbing, playback preview.
- All pages edit the working pack in `user://pack`; **Enregistrer** saves JSON + PNG, validates
  the pack and emits `pack_saved` so the game reloads.

### Runtime

- **3D chunked voxel world** (`VoxelWorld`): 16³ chunks, deterministic terrain + trees generated
  on a worker thread, 3D streaming around a target, shape-aware meshing (full cubes fast path
  and real polygons for custom shapes), `StaticBody3D` + concave collision, voxel DDA raycast,
  oriented voxel placement (`set_voxel_oriented`), batch edits (`apply_voxel_edits`), voxel
  edits with chunk remesh, content reload. A flat spawn plateau is carved into the generator.
- **Predefined spawn room** (`game/predefined_room.gd`): built at spawn on the plateau — a
  large open-air hall (no ceiling, brick walls with windows: 6 high on the sides, tall north wall for the upper door), a west mezzanine made of
  upside-down `slab_planks` with low slab curbs and support posts, reached by a 2-wide
  `slope_planks` ramp; a 4-wide grand staircase of `stairs_planks` climbing to a landing and
  door at the top; a covered brick corridor (with side windows) leading to a smaller raised,
  covered room. The player has step-up movement for the 0.5-block stair steps and walks the
  45° slope ramp; 109 headless assertions + a physics walkability test verify it.
- **Oriented voxels**: each cell stores voxel ID + 3 bits of orientation (4 horizontal turns +
  vertical flip), matching Sparkle's `Shape::Orientation`. Default `slab`, `slope`, `stairs`
  geometry and orientation transforms come from Sparkle's voxel shape fixtures.
- **Model runtime** (`VoxelModelInstance`): builds part hierarchy through slots, caches baked
  part meshes, plays animations without touching geometry, exposes joints/slots.
- **Content pack** (`VoxelContentPack`): JSON + PNG directory, canonical content hash (SHA-256),
  zip export, format validation, snapshot builder for C++ resources.

### Tests & tools

- `tests/tests.gd` — **109 headless assertions** covering core content, Sparkle shapes and
  orientation meshes, CSG parts and generated textures, model/animation sampling, pack hash/zip
  roundtrip, 3D world streaming/orientation/raycast/edit determinism, the predefined room
  geometry and every creator page. `tests/walk_test.gd` simulates the player walking up the
  slope ramp to the mezzanine and through the grand staircase + corridor to the small room.
- `tools/make_starter_pack.gd` — regenerates `starter_pack/` (atlas, shapes, voxels, parts,
  generated part textures, golem/statue models, walk/idle animations).
- `tools/validate.gd` — validates the bundled starter pack and prints a JSON report.
- `tools/capture.gd` — headless/windowed screenshot and smoke helper.
- `scripts/build.sh` / `scripts/test.sh` — build and full headless validation.

```bash
scripts/build.sh
GODOT=/path/to/godot scripts/test.sh
```

## Repository layout

```text
addons/voxel_framework/
  src/geometry/voxel_csg.*        BSP CSG, prism/box builders, shell analysis
  src/content/voxel_content.*     VoxelShape, VoxelDefinition, VoxelRegistry, orientation meshes
  src/content/voxel_mesh.*        Volume (ids + orientations), shape-aware mesher, hashes
  src/model/voxel_model.*         VoxelModelPart, VoxelModel, VoxelAnimation
  src/world/voxel_world.*         3D chunk streaming world, terrain generator, physics queries
  runtime/content_pack.gd         VoxelContentPack (JSON + PNG, hash, zip, resources)
  runtime/model_instance.gd       VoxelModelInstance (hierarchy + animation player)
  runtime/preview_stage.gd        reusable orbit preview viewport
  runtime/creator/                VoxelCreator shell + 5 editor pages
game/                             playable demo (main.gd, player.gd, main.tscn)
starter_pack/                     bundled data-only content pack
tools/                            starter pack generator, Sparkle shape fixtures, validate, capture
tests/tests.gd                    headless test suite
docs/                             ARCHITECTURE.md, CONTENT_PACK.md, screenshots
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/CONTENT_PACK.md](docs/CONTENT_PACK.md).

## Not implemented yet (next milestones)

This is the working foundation (content core + creator + single-player world). The planned
platform layer is not built yet:

- **Multiplayer**: authoritative server/client over ENet, solo = local server process on
  `127.0.0.1`, dedicated headless server, server-side GDScript mods.
- **Pack distribution**: server-driven pack handshake (client `client_hash` + capability
  manifest, `required_capabilities`, HTTP zip download, atomic extraction, live updates).
- **Gameplay data types**: entity definitions, interactions/prompts, declarative UI + data-driven
  renderer, effect primitives, sounds (including animation/effect editors).
- **Generator passes**: the current world uses a built-in deterministic terrain generator;
  Sparkle-style pluggable passes (masks/dependencies, C++ data-driven + server GDScript passes)
  are still to do.
- Erelia-specific content (biomes, prefabs, levels) will be built on top of this framework.

Packs are strictly data-only (JSON + PNG) and the client never executes code from a pack.
