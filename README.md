# Godot Voxel Framework

**v0.8.0 — shared voxel foundation for Erelia & Vaylora: shared data-only models/content, prefab runtime, configurable terrain, custom creator pages, Sparkle-grade occlusion mesher, multiplayer-ready streaming and in-game Voxel Studio.**
A Godot 4.8 addon built on a C++23 GDExtension (`godot-cpp` 10.0.1-stable) plus runtime GDScript.
It ships a small playable voxel demo (first/third person, physics test course, predefined spawn
room) and a **ready-made in-game Voxel Studio**: a dedicated HUD with an **open-files bar** to
edit the content pack (shapes, voxels, free-form model parts, models, Sparkle-style animations)
and **prefab documents** (empty 1×1 grid at `y=0`, creative fly, inventory + shortcut bar,
oriented blocks, tagged markers) — all stored as **data-only files** (JSON + PNG). Future games
only call the studio's open function to get the whole editor.

![Game demo — spawn facing the predefined room](docs/screenshots/game.png)

**Physics playground & TPS view** — walls, murets, stairs, slope ramp, jump and fall course east of the hall, with FPS/TPS toggle:

| Physics course | Third-person view |
| --- | --- |
| ![Physics course](docs/screenshots/physics-course.png) | ![TPS view](docs/screenshots/tps-view.png) |

**Voxel Studio — open-files HUD**: top bar with the content pack tab and prefab tabs, embedded content editor pages and prefab documents (no console, just editors):

| Prefab document in Voxel Studio | Creative inventory |
| --- | --- |
| ![Studio prefab document](docs/screenshots/studio-prefab.png) | ![Creative inventory](docs/screenshots/studio-inventory.png) |

| Marker dialog (tag + hidden text) | Content document (embedded Voxel Creator) |
| --- | --- |
| ![Marker dialog](docs/screenshots/studio-marker.png) | ![Studio content document](docs/screenshots/studio-content.png) |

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

- **ZQSD / WASD** (physical) + mouse — move, look; **Space** jump; **Shift** sprint.
- **Left click / right click** — break / place the selected voxel.
- **1–0** — select a voxel in the 10-slot hotbar.
- **R** — rotate the voxel about to be placed (0°, 90°, 180°, 270°).
- **F** — flip the voxel vertically (stairs, slopes, slabs…).
- **V** — toggle **FPS / TPS** (third person uses a `SpringArm3D` camera with wall collision; mouse wheel zooms).
- **F7** — open the **Voxel Studio** on the content pack (also in the pause menu).
- **F8** — open the **Voxel Studio** directly on a new prefab document (also in the pause menu).
- **Esc** — pause menu (Resume, Open Voxel Studio, New prefab, Quit).

A flat spawn plateau is carved into the generator: the predefined room stands in the middle,
and a **physics test course** sits east of the hall (paved connector at `z=28`): successive rows
of a 0.5 slab curb (stepped over), a 0.75 stone muret (blocks walking, jumpable), a 1-block
planks step (jump required), a 2-high stone wall with a 2-wide doorway, then a 4-block platform
reached by 2-wide stone stairs or a 2-wide stone slope ramp, guarded by murets (and an open drop
lane to test falling/landing); further north a 3-high thin-wall enclosure with brick/ore corner
pillars, two doorways with lintels and an interior partition forms an S-shaped path.

Games extend the content creator without touching the addon: register **custom content types**
in the pack (JSON folder, validator, optional builder, hash/zip/snapshot support) and add
**custom creator pages** — either a declarative `VoxelCreatorSchemaPage` generated from field
descriptors or a full `VoxelCreatorPage` subclass — through `VoxelCreator.register_page()` /
`VoxelStudio.register_content_page()`. The demo registers a data-only **Biomes** page in
[`game/demo_custom_content.gd`](game/demo_custom_content.gd). Full guide:
[docs/EXTENDING_CONTENT.md](docs/EXTENDING_CONTENT.md).

Under the hood the world uses a **Sparkle-style occlusion mesher** (exact partial-face clipping,
orientations, inner shells, neighbour-chunk occlusion, persistent template/cache reuse) and a
**multi-observer streamer** (chunks streamed around the local player *and* networked players,
with priorities and a remote chunk source for clients). See
[docs/MULTIPLAYER.md](docs/MULTIPLAYER.md).

The bundled starter pack (v1.1.0) is copied to `user://pack` on first launch. The content
document edits that copy; saving reloads the world, voxels, textures, showcase models, hotbar and
all open prefab documents. When the bundled starter pack version is newer than the working copy,
it replaces `user://pack` so new default shapes reach existing players. Delete `user://pack` to
restore the bundled starter content.

## What works

### Voxel Studio (F7 / F8)

`VoxelStudio` is the reusable in-game editor suite (`addons/voxel_framework/runtime/studio/`).
Full guide: [docs/STUDIO.md](docs/STUDIO.md).

**Game integration — one open call:**

```gdscript
var studio := VoxelStudio.new()
add_child(studio)
studio.setup(pack, snapshot)                 # working pack + C++ snapshot
studio.pack_saved.connect(_reload_content)   # optional: host reloads world/registry
studio.opened.connect(func(): player.set_playing(false))
studio.closed.connect(func(): _enter_playing())
studio.open_studio()                         # <- wire this function to your key / menu
```

The studio renders its prefab stages in an isolated world offset with its own sun, camera
environment, render layer, mouse capture and camera restore; the host does not need to hide its
world. Helpers: `open_studio(prefab_name)`, `new_prefab_document(name)`,
`open_prefab_document(name)`, `close_studio()`, `on_pack_reloaded(pack, snapshot)`,
`get_pack_editor()`, `get_active_prefab_editor()`, `get_open_documents()`.

- **Open-files bar (dedicated top HUD)** — one tab per open document: the **content pack**
  (`Contenu · <pack>`) and any number of **prefab** tabs (`Prefab · <nom>`, `●` when dirty, `×`
  to close with save/discard/cancel confirmation), **+ Prefab** for a new empty document, and
  **Fermer (Échap)**. Tabs keep their own stage/camera/hotbar/markers; reopening the studio
  restores open tabs and the last active document.
- **Content document** — embedded `VoxelCreator` with the five pages **Forme**, **Voxel**,
  **Partie**, **Modèle**, **Animation**, validation status and pack save (`pack_saved`).
- **Prefab document** (`PrefabEditor`, one per tab):
  - empty stage showing only a dark plane and a **1×1 grid at `y=0`** (48×48 cells, blocks in
    cells `y=0..47`), rendered with batched `MultiMesh`es; no terrain, no streaming, no console;
  - **creative fly camera** — ZQSD/WASD horizontal flight, Space up, Shift down, Ctrl fast, Alt
    slow; `Tab` toggles the UI cursor for panels/buttons;
  - **blocks** — right click places, left click breaks, `R` rotates 0/90/180/270°, `T` flips
    vertically, translucent ghost preview of the oriented shape;
  - **creative inventory + shortcut bar** (`E`) — every pack voxel with atlas icon, name, shape
    and ID; 9-slot shortcut bar (`1`–`9`, mouse wheel) assigned by clicking inventory items,
    clear-slot action;
  - **tagged markers** (`M` mode) — placed on the grid or block faces (right click), edited or
    deleted in a dialog (left click near a marker or in the list): free tag with suggestion
    chips (`anchor`, `connection`, `spawnA`, `ChestA`) and a hidden text note. In the editor
    they are colored gizmos + billboard labels; in game they are pure metadata, never rendered
    to the player;
  - **data-only prefabs** — saved as JSON under `user://prefabs/<id>.json` (blocks sorted with
    orientation + markers with tag/text/position), listed in the left panel; clicking a saved
    prefab opens its tab (or activates it if already open). No console: just editors.

### Content types (data-only pack)

| Type | Description |
| --- | --- |
| **Shape** | Convex polygon shapes edited with CSG (face extrusion/pockets, through-holes, base cube). Ships with Sparkle-compatible default `slab`, `slope` and `stairs` shapes plus CSG extras: `wall` (1×1×0.25 panel), `muret` (0.75-high low wall with cap), `post`, `window`, `bracket`. |
| **Voxel** | `VoxelDefinition` = shape + per-slot atlas sprites + fallback colour, with a unique registry ID. |
| **Part** | Free geometric forms (boxes and regular prisms) combined with CSG, articulation slots, baked mesh with automatic UV atlas and a generated 512×512 PNG texture that can be repainted externally and reloaded. |
| **Model** | Hierarchy of part instances attached through named articulation slots. |
| **Animation** | Sparkle-style clips: rotation at a joint `(parent node, slot)`, translation and scale of nodes, keyframes with linear/quadratic/cubic/logarithmic/step interpolation, duration and loop. No vertex deformation, no remeshing during playback. |

### Extensible content & creator pages

- **Custom content types** (`VoxelContentPack`): `register_content_type({id, folder, label,
  plural, validate, build})`, generic CRUD/validation/build helpers (`create_content`,
  `duplicate_content`, `delete_content`, `set_content_def`, `validate_content_type`,
  `validate_content_entry`, `build_content`), live definition dictionaries, `snapshot["custom"]`,
  automatic inclusion in SHA-256 content hash and zip export, generic `read_json_file` /
  `write_json_file` / `write_png_file` helpers. Built-ins (`shape`, `voxel`, `part`, `model`,
  `animation`) share the same generic API.
- **Custom creator pages** (`VoxelCreator` / `VoxelStudio`): `register_page(spec)` /
  `unregister_page(id)` and `studio.register_content_page(spec)` /
  `unregister_content_page(id)` add script or factory pages as extra tabs in the content
  document (before or after setup), with ordering, config, dirty/validation/save integration
  and lifecycle (`VoxelCreatorPage`: `configure`, `prepare_pack`, `_build_page`, `refresh`,
  `on_shown`/`on_hidden`, `notify_changed`, `make_standard_layout`).
- **Declarative schema page** (`VoxelCreatorSchemaPage`): generate a complete list/CRUD/form
  page from field descriptors (`string`, `text`, `int`, `float`, `bool`, `color`, `vec3`,
  `option`, `content_ref`), validators, auto-registered content type, optional preview
  callable, selection/data signals and live error display.
- **Demo example**: `game/demo_custom_content.gd` registers a data-only `biome` type (3 seeded
  biomes) and its `Biomes` page (fields, validator, preview) in the studio.
- Guide: [docs/EXTENDING_CONTENT.md](docs/EXTENDING_CONTENT.md).

### Shared foundation for Erelia & Vaylora

- **Prefab runtime** (`PrefabRuntime`): load saved prefabs by id/name, rotate blocks and
  markers by quarter turns (same Y-turn convention as voxel shapes, block orientation
  composition including vertical flip), compute world edits/markers/bounds, query markers by
  tag (`find_markers`/`find_marker`) and apply blocks to a loaded `VoxelWorld`
  (`apply_to_world`, with `applied`/`missing` reporting for unloaded chunks).
- **Shared models** (`VoxelModelInstance`): `setup_from_snapshot(snapshot, model_id, cache)`
  spawns models directly from the shared content snapshot; the optional cache now shares both
  baked meshes and materials (`@material:<part_id>`) between every instance using it, so both
  games reuse the same models/materials efficiently.
- **Configurable terrain profile** (`VoxelWorld.terrain_profile`): height noise
  base/amplitude/min/max/cutoff + octaves, layer voxel ids/depths, tree ids/density/trunk
  settings, plateau rectangle/top/margin. Defaults keep the starter terrain; each game sets its
  own profile and changing it reloads chunks. Complex generators can use the remote-source
  `chunk_requested` / `supply_chunk_volume` hook until native generation passes land.
- **Audit guide**: [docs/COMMON_FOUNDATION.md](docs/COMMON_FOUNDATION.md) — status matrix,
  how to share packs/models/prefabs between both games, what stays game-specific and the
  remaining common gaps (multiplayer transport, pack distribution, generation passes, gameplay
  data layer).

![Custom Biomes page in Voxel Studio](docs/screenshots/studio-biomes.png)

### Runtime

- **3D chunked voxel world** (`VoxelWorld`): 16³ chunks (configurable 8–32), deterministic
  terrain + trees generated by a worker pool (1–4 threads, default 2), **occlusion-aware
  meshing** ported from Sparkle's principle — boundary vs inner-shell classification, exact
  2D clipping against neighbour boundary polygons (all 8 orientations: 4 horizontal turns +
  vertical flip), full-face/cube shortcuts, isolated-cell fast path, neighbour-chunk occlusion,
  persistent per-worker templates and a thread-safe occlusion cache — shared render/collision
  triangles, `StaticBody3D` + concave collision, DDA voxel raycast, oriented voxel placement
  (`set_voxel_oriented`), batch edits (`apply_voxel_edits`) remeshing only touched/affected
  neighbour chunks, content reload. A flat spawn plateau is carved into the generator.
- **Multiplayer-ready streaming**: local observer + extra observers around other players
  (`set_stream_observer`, `set_stream_observer_target`, per-observer radius/priority, hysteresis,
  `get_observer_chunks`, `get_wanted_chunks`); remote chunk source for clients
  (`set_remote_source(true)`, `chunk_requested`, `export_chunk_volume`,
  `supply_chunk_volume`) — see [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md).
- **Predefined spawn room** (`game/predefined_room.gd`): built at spawn on the plateau — a
  large open-air hall (no ceiling, brick walls with windows: 6 high on the sides, tall north
  wall for the upper door), a west mezzanine made of upside-down `slab_planks` with low slab
  curbs and support posts, reached by a 2-wide `slope_planks` ramp; a 4-wide grand staircase of
  `stairs_planks` climbing to a landing and door at the top; a covered brick corridor (with side
  windows) leading to a smaller raised, covered room.
- **Physics course** (`game/physics_course.gd`): east of the hall, built in one batch alongside
  the room; showcases collisions on thin walls, 2-high walls with doorway, 0.5 slab step-up,
  0.75 muret blocking/jumping, 1-block step jump, stone stairs and slope ramp to a guarded
  platform and a 4-block drop.
- **Player** (`game/player.gd`): first-person or third-person (`V`) — capsule controller with
  0.5-block stair step-up, 52° slope walkability, jump, sprint, procedural avatar body visible
  in TPS, `SpringArm3D` camera with sphere probe that pulls in against walls, mouse look.
- **Oriented voxels**: each cell stores voxel ID + 3 bits of orientation (4 horizontal turns +
  vertical flip), matching Sparkle's `Shape::Orientation`. Default `slab`, `slope`, `stairs`
  geometry and orientation transforms come from Sparkle's voxel shape fixtures.
- **Model runtime** (`VoxelModelInstance`): builds part hierarchy through slots, caches baked
  part meshes **and materials** in a shared dictionary, plays animations without touching
  geometry, exposes joints/slots, and spawns shared models from a pack snapshot with
  `setup_from_snapshot(snapshot, model_id, cache)`.
- **Content pack** (`VoxelContentPack`): JSON + PNG directory, canonical content hash (SHA-256),
  zip export, format validation, snapshot builder for C++ resources.

### Tests & tools

- `tests/tests.gd` — **208 headless assertions** covering core content, Sparkle shapes, wall/muret
  shapes and orientation meshes, CSG parts and generated textures, model/animation sampling,
  pack hash/zip roundtrip, starter-pack version upgrade, 3D world streaming/orientation/raycast/
  edit determinism, the predefined room and physics course geometry, every creator page,
  prefab store/stage/editor (grid, raycast, R/T orientation, inventory, markers, save/load) and
  Voxel Studio document tabs, switching, dirty-tab confirmation and close/reopen.
- `tests/walk_test.gd` — **23 physics assertions**: room ramp/stairs/corridor, course walls,
  doorways, slab step-up, muret blocking and jump, planks step jump, 2-high wall, stone stairs,
  slope ramp, platform drop/landing, and FPS/TPS camera arm length, wall pull-in and body
  visibility.
- `tests/occlusion_test.gd` — **26 mesher assertions**: exact clipping areas/triangles, cube
  vs slab/custom shapes, orientation-dependent clipping and cross-volume consistency for all 8
  slope orientations, inner shells/closed cells, isolated fast path, determinism, preview meshes.
- `tests/world_streaming_test.gd` — **58 streaming assertions**: multi-observer union/removal/
  movement/hysteresis/node targets, per-observer chunk sets and priorities, remote client
  request/supply flow, cross-chunk occlusion reconciliation, neighbour remesh on edits and
  occlusion cache reuse.
- `tests/extensibility_test.gd` — **117 assertions** on generic custom content types (pack
  storage/CRUD/validation/build/snapshot/hash/zip/reload/file helpers), the creator page
  registry + `VoxelCreatorPage` lifecycle, `VoxelCreatorSchemaPage` (all field types, CRUD,
  signals, preview, validation), studio custom page registration and the demo Biomes example.
- `tests/shared_foundation_test.gd` — **46 assertions** on the shared Erelia/Vaylora base:
  identical two-game packs/models/animations, snapshot spawning + shared mesh/material cache,
  prefab runtime rotation/placement/markers/`apply_to_world`, configurable terrain profile
  (layers, trees, plateau, reload).
- `tests/studio_test.gd` — **46 integration assertions** on the real game scene: F7/F8 and pause
  menu open calls, HUD/player pause/light masks/camera restore, open-files tabs, prefab
  save/load with markers, prefab list opening tabs, dirty-tab save-and-close confirmation, pack
  save reload and studio reopen state.
- `tools/make_starter_pack.gd` — regenerates `starter_pack/` (atlas, shapes, voxels, parts,
  generated part textures, golem/statue models, walk/idle animations).
- `tools/validate.gd` — validates the bundled starter pack and prints a JSON report.
- `tools/capture.gd` — headless/windowed screenshot and smoke helper (`--page`, `--tps`,
  `--prefab --prefab-demo --inventory --marker-dialog`).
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
  src/content/voxel_mesh.*        Volume (ids + orientations), baked MeshSpec shapes, buffers, hashes
  src/content/voxel_occlusion.*   exact 2D clipping, full-face test, thread-safe occlusion cache
  src/content/voxel_mesher.*      occlusion templates, neighbour-aware mesher, isolated fast path
  src/model/voxel_model.*         VoxelModelPart, VoxelModel, VoxelAnimation
  src/world/voxel_world.*         multi-observer chunk streaming, remote source, terrain, edits
  runtime/content_pack.gd         VoxelContentPack (JSON + PNG, hash, zip, resources)
  runtime/model_instance.gd       VoxelModelInstance (snapshot spawn, shared mesh/material cache, animation player)
  runtime/preview_stage.gd        reusable orbit preview viewport
  runtime/creator/                VoxelCreator shell, page registry, VoxelCreatorPage base, VoxelCreatorSchemaPage, 5 built-in pages
  runtime/studio/voxel_studio.gd  VoxelStudio: open-files HUD, tabs, embedded documents, open API
  runtime/prefab/                 PrefabEditor, PrefabStage, PrefabFlyCamera, PrefabStore, PrefabRuntime
game/                             playable demo
  main.gd, player.gd, main.tscn   game loop, FPS/TPS player, hotbar, menus, studio wiring
  demo_custom_content.gd          example custom content type (Biome) + custom Biomes page
  predefined_room.gd              spawn room built on the plateau
  physics_course.gd               collision/physics test course (walls, murets, stairs, ramp)
starter_pack/                     bundled data-only content pack (v1.1.0)
tools/                            starter pack generator, Sparkle shape fixtures, validate, capture
tests/                            tests.gd, occlusion_test.gd, world_streaming_test.gd, extensibility_test.gd, shared_foundation_test.gd, walk_test.gd, studio_test.gd
docs/                             ARCHITECTURE.md, COMMON_FOUNDATION.md, CONTENT_PACK.md, STUDIO.md, MULTIPLAYER.md, EXTENDING_CONTENT.md, screenshots
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/COMMON_FOUNDATION.md](docs/COMMON_FOUNDATION.md),
[docs/CONTENT_PACK.md](docs/CONTENT_PACK.md), [docs/STUDIO.md](docs/STUDIO.md),
[docs/MULTIPLAYER.md](docs/MULTIPLAYER.md) and [docs/EXTENDING_CONTENT.md](docs/EXTENDING_CONTENT.md).

## Not implemented yet (next milestones)

This is the working single-player foundation (content core + ready-made studio + demo game).
The planned platform layer is not built yet:

- **Multiplayer**: the streaming core is in place (multi-observer interest sets around all
  players, remote chunk source for clients, cross-chunk occlusion, edit/remesh hooks — see
  [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md)); still to build: ENet transport/RPCs, entity and
  edit replication, solo local server subprocess on `127.0.0.1`, dedicated headless server and
  server-side GDScript mods.
- **Pack distribution**: server-driven pack handshake (client `client_hash` + capability
  manifest, `required_capabilities`, HTTP zip download, atomic extraction, live updates).
- **Prefab gameplay layer**: `PrefabRuntime` now places prefab blocks into the world and
  returns transformed markers (anchors, spawns, chests…), but game-specific marker behaviours
  (spawns, NPC/model placement, chests, doors, lights/materials) remain to be built per game or
  as a shared schema once Erelia and Vaylora converge.
- **Gameplay data types**: entity definitions, interactions/prompts, declarative UI + data-driven
  renderer, effect primitives, sounds (including animation/effect editors).
- **Generator passes**: the built-in generator is now data-driven through
  `VoxelWorld.terrain_profile` (height octaves, layers, trees, plateau) and games can plug a
  custom generator through the remote-source `chunk_requested`/`supply_chunk_volume` hook;
  Sparkle-style pluggable passes (biome distribution, strata, prefab scattering,
  masks/dependencies, native/server GDScript passes) are still to do.
- Erelia-specific content (biomes, prefab gameplay, levels) will be built on top of this framework.

Packs are strictly data-only (JSON + PNG) and the client never executes code from a pack.
