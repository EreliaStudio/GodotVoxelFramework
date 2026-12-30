# Architecture

The framework is one Godot addon (`addons/voxel_framework`) made of a C++23 GDExtension and a
runtime GDScript layer. The demo game (`game/`) depends on the addon only through its public
classes and the data-only content pack.

## Layers

```text
game/main.gd ──► VoxelCreator (runtime GDScript) ──► VoxelContentPack (JSON + PNG)
     │                    │                                  │
     │                    └──► C++ resources (preview/bake)  │
     ▼                                                       ▼
VoxelWorld (C++ 3D chunks) ◄── VoxelRegistry / MeshSpec ◄── build_snapshot()
VoxelModelInstance (GDScript) ◄── VoxelModel / VoxelModelPart / VoxelAnimation
```

### C++ GDExtension (`src/`)

| Class | Role |
| --- | --- |
| `VoxelShape` | Convex polygon CSG shape in the unit cube: box builder, face extrusion/pockets, profile extrusion, box add/subtract, validation, shell analysis, preview mesh. Ported from the validated CSG spike. |
| `VoxelDefinition` | Registry ID, display name, `VoxelShape`, per-slot atlas sprite index, fallback colour. |
| `VoxelRegistry` | List of definitions + atlas texture/grid. `make_mesh_spec()` builds cube styles and eight oriented polygon variants per custom shape (`orientation = turns | vertical_flip << 2`); `build_definition_mesh(definition, orientation)` produces a textured single-voxel preview. |
| `VoxelModelPart` | Free geometric forms (`box` / `prism`, add/subtract, position/rotation/size) baked through CSG, articulation slots, deterministic UV-atlas unwrap, `build_mesh()`, `generate_texture(size)`. |
| `VoxelModel` | Editable model description: array of node dictionaries `{name, part_id, parent, slot, position, rotation, scale}` with validation. |
| `VoxelAnimation` | Reusable clip: duration, loop, tracks `{target: rotation|translation|scale, node, slot, keys}` with keyframe validation. |
| `VoxelWorld` | 3D chunk grid (`16³` default), worker-thread terrain generation (`seed`, trees), mesh + `StaticBody3D` per chunk, streaming around a target, DDA voxel raycast, `set_voxel` / `set_voxel_oriented`, `get_voxel_orientation`, `reload_content`, stats. |

`src/content/voxel_mesh.*` holds `Volume` (voxel IDs + per-cell orientation byte), meshing
(full-cube fast path, custom-shape faces, inner shells, atlas UVs) and hashing.

**Orientation** follows Sparkle's voxel shape convention:

- horizontal turns `0..3`: for each turn `(x, z) -> (z, 1 - x)` around the cell center;
- vertical flip: `y -> 1 - y` and polygon winding reversed;
- UVs are preserved through orientation changes;
- cell orientation is packed as `(horizontal_turns & 3) | (vertical_flip ? 4 : 0)`.

The default `slab`, `slope` and `stairs` shapes come from Sparkle's shape fixtures
(`tools/sparkle_shapes/`), including the staircase profile (two half-height steps) and the
slope wedge.

### Runtime GDScript (`runtime/`)

- **`VoxelContentPack`** (`content_pack.gd`) — owner of the data pack: reads/writes JSON + PNG,
  validates, computes canonical SHA-256 content hash, exports zip, builds C++ resource snapshots
  (`registry`, `parts`, `models`, `animations`). Part textures are cached per ID and stored in
  `textures/parts/<id>.png`.
- **`VoxelModelInstance`** (`model_instance.gd`) — builds a `Node3D` tree from a model: root
  element(s), one shared `Node3D` joint per `(parent node, slot)`, child elements with baked
  part meshes and materials. Animation tracks set joint rotations (base + value), element
  translations (base + value) and scales (base * value) every frame; cached keyframe channels
  are rebuilt only when the clip changes.
- **`VoxelPreviewStage`** (`preview_stage.gd`) — SubViewport with its own `World3D`,
  environment, sun/fill lights, orbit camera (right/middle drag, wheel zoom), click picking
  signal, AABB framing and slot marker helpers.
- **`VoxelCreator`** + `creator/*_page.gd` — runtime UI (Slate & Cyan theme) with five pages.
  Pages edit dictionaries in the working pack, invalidate the snapshot and emit change
  notifications; the top bar shows live validation and saves the pack (`pack_saved`).

### Demo game (`game/`)

`main.gd` builds the environment, lights, `VoxelWorld` (seed 2026), a first-person
`CharacterBody3D` player (`player.gd`), HUD/hotbar, pause menu and the creator overlay. The
generator flattens a spawn plateau (`world.cpp` constants, kept in sync with
`game/predefined_room.gd`). Once the chunks covering the structure are streamed, `main.gd`
builds the predefined room in one batch (`PredefinedRoom.build` → `VoxelWorld.apply_voxel_edits`):
large open-air hall with brick walls/windows, inverted-slab mezzanine with slab curbs and
posts reached by a slope ramp, 4-wide `stairs_planks` grand staircase to a landing and upper
door, covered corridor with windows, and a smaller raised covered room. Showcase
`VoxelModelInstance`s (walking/idle golems, statue) stand inside the rooms. The player
controller has 0.5-block step-up logic for the stair steps and walks the 45° slope ramp
(`tests/walk_test.gd` validates both paths with physics).

Saving from the creator reloads the registry, restarts chunk streaming, rebuilds the room and
showcase models and refreshes the hotbar. `R` / `F` adjust the placement orientation; placing
uses `world.set_voxel_oriented`.

## Threading

Chunk generation and meshing run on a single C++ worker thread fed by a priority queue. The
main thread drains completed chunks, creates `MeshInstance3D` / `StaticBody3D` nodes, handles
streaming/unloading, and performs edits by rebuilding only the touched chunk. Content reload
stops the worker, frees chunk nodes and restarts generation with the new registry spec.

## Testing

`tests/tests.gd` is a headless `SceneTree` script: core content tests, orientation meshes,
CSG part bakes/textures, animation sampling, pack hash/zip, a live `VoxelWorld` streaming test
with edit/raycast/orientation/determinism, and scripted interactions with every creator page.
`tools/validate.gd` validates the bundled starter pack; `tools/capture.gd` renders screenshots
of the game and each creator page (windowed with Xvfb + software Vulkan in CI-like runs).
