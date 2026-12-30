# Changelog

All notable changes to the Godot Voxel Framework are recorded here.

## [0.8.0] — 2026-12-30

Shared Erelia/Vaylora foundation audit: prefab runtime, shared model caches and configurable terrain profile.

### Added

- **Prefab runtime** (`runtime/prefab/prefab_runtime.gd`, `PrefabRuntime`):
  - `transform_cell` / `transform_position` / `transform_block` / `transform_marker` using the
    Sparkle quarter-turn convention (cell `(x,z)->(z,-x)`, continuous `(x,z)->(z,1-x)`), block
    `turns` composed modulo 4 with vertical `flip` preserved;
  - `build_prefab(data, origin, turns)` returns world-space block edits, markers (with `cell`,
    `local_position`, `prefab_position`), world/local `AABB` bounds and counts;
  - `load_prefab(id_or_name, dir)`, `find_markers(markers, tag)`, `find_marker(markers, tag)`;
  - `apply_to_world(world, prefab, origin, turns, dir)` applies blocks through
    `VoxelWorld.apply_voxel_edits`, returns `ok`, `applied`, `missing` (blocks in unloaded
    chunks), markers and bounds.
- **Shared model runtime improvements** (`VoxelModelInstance`):
  - `setup_from_snapshot(snapshot, model_id, mesh_cache)` spawns shared models directly from a
    content pack snapshot and returns `false`/clears for unknown model ids;
  - the optional cache dictionary now also shares materials under `@material:<part_id>` in
    addition to baked part meshes, so instances using the same cache reuse meshes and materials.
- **Configurable terrain profile** (`VoxelWorld.terrain_profile`):
  - data-driven built-in generator: height `base`/`amplitude`/`min`/`max`/`cutoff_y` + octave
    list (`frequency`, `weight`, `offset`, `seed_offset`), `layers` (`surface`, `subsurface`,
    `fill`, `subsurface_depth`), `trees` (`enabled`, `density`, `min_surface_height`,
    `trunk_min`, `trunk_max`, `trunk`, `leaves`), `plateau` (`enabled`, bounds, `top`,
    `tree_margin`);
  - defaults reproduce the previous starter terrain exactly; partial overrides are merged with
    defaults; `get_terrain_profile()` returns the effective profile; changing the profile
    restarts streaming and regenerates chunks; worker threads receive the profile copy.
- **Audit documentation**: new [docs/COMMON_FOUNDATION.md](docs/COMMON_FOUNDATION.md) with the
  Erelia/Vaylora status matrix, how to share packs/models/prefabs between both games, what
  stays game-specific and the remaining common gaps (multiplayer transport, pack distribution,
  generation passes, gameplay data layer); updated README, ARCHITECTURE, STUDIO.
- **Tests**: `tests/shared_foundation_test.gd` (46 checks): identical packs/hashes/models/
  animations across two game directories, snapshot spawning and shared mesh/material caches,
  prefab runtime transforms/placement/markers/bounds/missing-chunk reporting, custom terrain
  profiles (flat/layers/trees/plateau disabled + live profile reload); wired into
  `scripts/test.sh`.

### Changed

- Demo-only terrain constants (plateau, layers, tree shape parameters, default octaves) are
  now defaults of the C++ `TerrainProfile` instead of hardcoded generator branches.
- CMake and `project.godot` versions bumped to 0.8.0.

## [0.7.0] — 2026-12-30

Extensible content framework: game-defined content types and custom Voxel Creator pages.

### Added

- **Generic content types in `VoxelContentPack`**:
  - built-in types (`shape`, `voxel`, `part`, `model`, `animation`) and game-defined custom
    types share one API: `register_content_type(spec)` / `unregister_content_type`,
    `has_content_type`, `get_content_type_ids`, `get_content_type_schema`,
    `get_content_defs`, `get_content_def`, `has_content`, `next_content_id`,
    `create_content`, `set_content_def`, `duplicate_content`, `delete_content`,
    `validate_content_type`, `validate_content_entry`, `build_content`;
  - custom type specs declare `id`, `folder`, `label`, `plural`, optional
    `validate(data, pack, id)` and `build(pack, id, data)` callables; defs persist as
    `<pack>/<folder>/<id>.json`, deleted entries remove stale JSON, registration before or
    after `load_dir` reads existing folders;
  - `pack.validate()` includes custom validators with `"Label id : ..."` prefixes; custom
    definitions appear in `build_snapshot(true)["custom"][type][id]` (builder result or deep
    copy); custom folders are automatically included in `content_hash()` and `export_zip()`;
  - generic pack file helpers `read_json_file`, `write_json_file`, `write_png_file` (safe
    relative paths, snapshot invalidation).
- **Extensible Voxel Creator page registry**:
  - `VoxelCreator.register_page(spec)` / `unregister_page(id)` / `get_page_ids()` /
    `get_page_specs()` / `get_active_page()`, `pages_changed` signal; descriptors support
    `script` or `factory`, `config`, `order`, `tooltip`; pages can be registered before or
    after `setup()`/`_ready()`, invalid/duplicate descriptors and built-in ids are rejected;
  - `VoxelCreatorPage` base class: `configure`, `prepare_pack`, `_build_page`, `refresh`,
    `on_shown`/`on_hidden`, `notify_changed`, `open_page`, `make_standard_layout`
    (3-column themed layout helper) and inherited `VoxelCreatorUi` helpers;
  - `VoxelCreatorSchemaPage`: declarative CRUD page generated from field descriptors
    (`string`, `text`, `int`, `float`, `bool`, `color`, `vec3`, `option`, `content_ref`) with
    auto name field, optional preview callable, auto-registration of its custom content type,
    live per-entry validation, stale content-ref visibility, `selection_changed` /
    `data_changed` signals and programmatic helpers (`select_entry`, `set_field_value`,
    `refresh_preview`, `_on_new`, `_on_duplicate`, `_on_delete`);
  - built-in pages now live in the same registry/order system (tabs unchanged).
- **VoxelStudio custom pages**: `register_content_page(spec)` /
  `unregister_content_page(id)` / `get_custom_content_page_ids()` apply custom pages to the
  embedded content document whether called before `setup()`/`open_studio()` or after; pack
  saving/reloading and prefab documents are unaffected.
- **Demo example**: `game/demo_custom_content.gd` (`DemoCustomContent.install(pack, studio)`
  called from `game/main.gd`) registers a data-only `biome` content type (folder `biomes`,
  validator, builder, 3 seeded biomes) and a declarative `Biomes` page with preview.
- **Docs**: new [docs/EXTENDING_CONTENT.md](docs/EXTENDING_CONTENT.md) (content type schema,
  generic API, custom page lifecycle, schema page field reference, runtime consumption and demo
  example); updated ARCHITECTURE, CONTENT_PACK, README.
- **Tests**: `tests/extensibility_test.gd` (117 checks) + fixture `tests/custom_page_fixture.gd`
  covering custom content types, persistence/hash/zip/reload, page registry/lifecycle, schema
  page fields/CRUD/validation/preview, studio custom pages and demo Biomes; wired into
  `scripts/test.sh`.

### Changed

- `VoxelCreator` builds its header tabs from a page-spec registry instead of a fixed loop;
  built-in pages still open by id and existing APIs are unchanged.
- `VoxelContentPack` snapshots gain a `custom` dictionary (empty when no custom type is
  registered); `load_dir()` / `save()` handle custom type folders.
- CMake and `project.godot` versions bumped to 0.7.0.

## [0.6.0] — 2026-12-30

Sparkle-style occlusion mesher and multiplayer-ready multi-observer world streaming.

### Added

- **Occlusion-aware mesher** (`src/content/voxel_occlusion.*`, `src/content/voxel_mesher.*`,
  reworked `voxel_mesh.*`): Sparkle's occlusion principle ported to the C++ core:
  - per-definition, per-orientation baked shapes (`8` orientations = 4 horizontal turns +
    vertical flip) with atlas UVs/colours pre-applied; polygons split into boundary faces (all
    vertices on a unit-cube plane) and inner shells, matching Sparkle's `boundaryOf` rule;
  - exact 2D polygon subtraction (Sutherland-Hodgman clipping with orientations, UV/normal/colour
    interpolation, tolerance constants matching Sparkle) between source boundary polygons and
    opposite-facing neighbour boundary polygons;
  - neighbour-aware meshing across chunk borders (`NeighbourVolumes` on all 6 faces), inner
    shells hidden only when all six neighbours fully occlude the cell, full-face/full-cube
    shortcuts, `blockerCanOcclude` shortcut, isolated-cell prebuilt fast path;
  - persistent per-worker templates and a two-tier occlusion cache (thread-local results in
    front of a thread-safe world-lifetime `OcclusionCache`);
  - sequential non-indexed interleaved vertices for render + collision from one buffer, UVs
    baked once at spec build, plus `get_chunk_info` and mesh stats (`outer_faces_clipped`,
    `outer_faces_fully_occluded`, `inner_skipped_closed`, `isolated_cells`, cache counters);
  - `VoxelRegistry.debug_mesh_volume(volume, neighbours)` helper for tools/tests.
- **Multiplayer-ready world infrastructure** (`VoxelWorld`):
  - worker pool (`worker_threads`, 1–4, default 2) generating and occlusion-meshing from
    immutable `shared_ptr<const Volume>` snapshots, priority heap ordered by observer cost
    (remesh jobs first), stale-result rejection by mesh revision;
  - **multi-observer streaming**: local observer (id `0`) + extra observers (`id > 0`) for
    networked players, positive/negative priorities (clamped ±1000), per-observer radius,
    union-of-interests wanted set, one-chunk hysteresis, per-observer chunk lists
    (`get_observer_chunks`, `get_wanted_chunks`, `get_loaded_chunks`, `get_stream_observers`),
    cheap per-frame position updates (recompute only when a chunk center changes);
  - cross-chunk occlusion reconciliation: loading/unloading a chunk queues neighbour remeshes
    only when both boundary layers contain solid cells; edits (`set_voxel_oriented` /
    `apply_voxel_edits`) use copy-on-write volume snapshots and synchronously remesh the edited
    chunk plus interacting loaded neighbours, cancelling stale remesh jobs;
  - **remote chunk source** for clients: `set_remote_source(true)` emits `chunk_requested`
    instead of generating; `export_chunk_volume(coord)` returns ids/orientations/size/hash;
    `supply_chunk_volume(coord, ids, orientations)` loads and meshes a server chunk; remote
    observers around other players trigger requests for chunks around them too;
  - new `chunk_requested`, `chunk_remeshed` signals and extended stats/diagnostics.
- **Docs**: new [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md) (implemented streaming primitives,
  server/client flow, chunk subscription protocol, edit replication and ENet roadmap), updated
  ARCHITECTURE, CONTENT_PACK, README.
- **Tests**: `tests/occlusion_test.gd` (26 checks: exact clipping areas/triangles, all 8 slope
  orientations, inner shells/closed cells, isolated fast path, determinism, cross-volume
  consistency) and `tests/world_streaming_test.gd` (58 checks: multi-observer union, observer
  moves/unloads/hysteresis, node targets, remote source request/supply, cross-chunk occlusion
  reconciliation, neighbour remesh on edits, cache reuse); both wired into `scripts/test.sh`.

### Changed

- `VoxelWorld` stats extend the existing keys (`generated_chunks`, `loaded_triangles`, timing,
  view radii) with `remeshed_chunks`, `worker_threads`, `stream_observers`, `wanted_chunks`,
  `queued_chunks`, `pending_remesh`, `remote_source`, `requested_chunks`, occlusion cache
  counters, `last_mesh_stats` and cumulative face/clipping/isolation counters.
- Cube/custom voxel meshes are now built through the unified template path; preview meshes and
  collision shapes are non-indexed triangle lists (same visual winding).
- Chunk edits no longer remesh the whole chunk synchronously without neighbour awareness: only
  edited chunks and loaded neighbours whose boundary planes interact are rebuilt.
- CMake project version 0.6.0; `project.godot` version 0.6.0.

### Compatibility

- Existing GDScript APIs (`VoxelWorld` properties/methods, signals, `VoxelRegistry`
  previews, Voxel Studio, prefabs, content pack format) are unchanged; the default worker count
  is now 2 instead of 1.

## [0.5.0] — 2026-12-30

Physics playground, FPS/TPS camera toggle and reusable in-game Voxel Studio.

### Added

- **Default shapes/voxels**: `wall` (thin 1×1×0.25 panel) and `muret` (0.75-high low wall with
  cap) CSG shapes; starter pack grows to **9 shapes / 25 voxels** (v1.1.0) with `wall_stone`,
  `muret_stone`, `wall_planks`, `muret_planks`, `stairs_stone`, `stairs_bricks`.
  `VoxelContentPack.load_or_create` now replaces `user://pack` when the bundled starter pack
  version is newer.
- **Physics course** (`game/physics_course.gd`) east of the hall, built in the same batch as the
  predefined room: obstacle rows (0.5 slab curb → 0.75 stone muret → 1-block planks step →
  2-high stone wall with 2-wide doorway), a 4-block platform reached by 2-wide stone stairs or a
  2-wide stone slope ramp, stone/wood muret guard rails, an open drop lane, and a 3-high
  thin-wall enclosure with brick/ore corner pillars, doorway lintels and an S-path partition.
- **FPS / TPS toggle** (`V`): third-person `SpringArm3D` camera with sphere probe/wall pull-in,
  mouse-wheel zoom, procedural player avatar visible only in TPS, constant-reach aiming; HUD
  shows grounded/air state, speed and FPS/TPS mode; player jump also accepts `ui_accept`.
- **Reusable in-game Voxel Studio** in the addon (`addons/voxel_framework/runtime/studio/`,
  `runtime/prefab/`): future games instantiate `VoxelStudio`, call `setup(pack, snapshot)` and
  wire its single open call `open_studio()` to a key/menu (signals `opened`, `closed`,
  `pack_saved`, `prefab_saved`). Everything else is provided out of the box:
  - **dedicated HUD with an open-files bar**: tabs for the content pack (`Contenu · <pack>`) and
    any number of prefab documents (`Prefab · <nom>`, `●` dirty marker, `×` close button with
    save/discard/cancel confirmation), **+ Prefab** button, **Fermer (Échap)**; each document
    keeps its own state; closing/reopening restores open tabs and the last active document;
  - **content document**: embedded `VoxelCreator` (Forme, Voxel, Partie, Modèle, Animation pages,
    validation, pack save) with dirty tab marker; saving updates all open prefab documents and
    emits `pack_saved` for the host to reload its world;
  - **prefab documents** (`PrefabEditor`, one per tab): empty stage with only a **1×1 grid at
    y=0** (48×48 cells, batched `MultiMesh` rendering, DDA + grid raycast), creative fly camera
    (ZQSD/WASD, Space/Shift, Ctrl/Alt), UI cursor (`Tab`), creative inventory (`E`) with atlas
    icons and a 9-slot shortcut bar (`1`–`9`, mouse wheel), ghost preview, left-click break,
    right-click place, `R` rotation (0/90/180/270°), `T` vertical inversion, **tagged markers**
    (`M` mode: tag + hidden text note, suggestion chips `anchor`/`connection`/`spawnA`/`ChestA`,
    colored editor gizmos + billboard labels, marker list, edit/delete dialog), **Vider** and
    **Enregistrer** (`Ctrl+S`);
  - **prefab files**: data-only JSON under `user://prefabs/<id>.json` (`PrefabStore`) with
    sorted oriented blocks and markers (tag, hidden text, position); prefab list opens saved
    prefabs into tabs; validation and roundtrip;
  - **isolation**: the studio renders its prefab stages in an offset world with render layer 2
    and its own sun, masks host lights while open, manages mouse capture/cameras and restores
    the previous camera and light masks on close — games only pause/resume their own player via
    `opened`/`closed`;
  - no console: prefabs are edited and saved purely through the studio UI.
- **Demo game** (`game/main.gd`): wires the studio with a single open call (pause menu button,
  F7 = content pack, F8 = new prefab document), pauses/resumes the player through
  `opened`/`closed`, reloads the world on `pack_saved`; 10-slot hotbar palette
  walls/murets/stairs/ramps/slabs, HUD physics readout, updated hints. The earlier experimental
  console and standalone prefab creator were removed in favour of the unified studio.
- **Docs & screenshots**: `docs/STUDIO.md` (integration guide, API, prefab JSON format),
  updated README/ARCHITECTURE/CONTENT_PACK, screenshots for the physics course, TPS view,
  studio prefab document, creative inventory, marker dialog and content document.
- **Tests**: 208 headless assertions (`tests/tests.gd`), 23 physics/camera assertions
  (`tests/walk_test.gd`) and 46 Voxel Studio integration assertions (`tests/studio_test.gd`,
  part of `scripts/test.sh`).

## [0.4.0] — 2026-12-30

First milestone of the clean repository: generic content core, in-game creator and simple
voxel game demo.

### Added

- **C++ GDExtension core** (Godot 4.8, godot-cpp 10.0.1-stable, C++23):
  - shape CSG and shells (`VoxelShape`), voxel definitions and registries with shape-aware
    meshing, atlas UVs and custom-shape polygons;
  - **oriented voxels**: per-cell horizontal turns (0–3) and vertical flip, eight oriented
    shape mesh variants, Sparkle-compatible orientation transform, hashing;
  - **model parts** (`VoxelModelPart`): free boxes/prisms combined with CSG, articulation
    slots, baked mesh with deterministic UV atlas and generated PNG texture;
  - **models** (`VoxelModel`) and **animations** (`VoxelAnimation`): Sparkle-style rotation on
    joints `(node, slot)`, translation and scale on nodes, keyframes and validation;
  - **3D chunked world** (`VoxelWorld`): 16³ chunks, worker-thread deterministic terrain and
    trees, 3D streaming around a target, collision bodies, DDA raycast, edits, oriented voxel
    placement and content reload.
- **Runtime GDScript**:
  - `VoxelContentPack`: JSON + PNG data-only pack, canonical SHA-256 hash, zip export,
    validation and C++ resource snapshots;
  - `VoxelModelInstance`: part hierarchy through articulation slots, cached meshes, animation
    playback without remeshing;
  - `VoxelPreviewStage`: orbit preview with lighting, framing, picking and slot markers.
- **In-game creator (F7)** with five pages: Forme (face picking, extrusion/pockets,
  through-holes, undo, validation), Voxel (ID, shape, sprites per slot, atlas grid, orientation
  preview, atlas import), Partie (free forms, CSG, slots with 3D markers, texture
  generate/export/reload/regenerate), Modèle (hierarchy, slots, transforms, animation preview),
  Animation (tracks, keyframes, timeline scrubbing, playback).
- **Default shapes**: Sparkle-compatible `slab`, `slope` and `stairs` fixtures (plus CSG
  `post`, `window`, `bracket` extras), 19 starter voxels including planks/stone slopes, stairs
  and slabs.
- **Demo game**: streaming world, first-person player, voxel break/place with `R` rotation and
  `F` vertical flip, hotbar 1–9, showcase golems with walk/idle animations, pause menu with
  creator entry.
- **Starter pack** generated by `tools/make_starter_pack.gd`: procedural 4×4 pixel-art atlas,
  7 shapes, 19 voxels, 6 parts with generated textures, 2 models, 2 animations.
- **Predefined spawn room**: flat spawn plateau in the generator, large open-air hall with
  windows, upside-down slab mezzanine with slab curbs/posts reached by a slope ramp, 4-wide
  grand staircase (`stairs_planks`) to a landing/door, covered corridor with windows and a
  smaller raised covered room; showcase models placed inside the rooms; batch voxel edits and
  player step-up for stairs.
- **Tests & tools**: 109 headless assertions (`tests/tests.gd`) + physics walkability test
  (`tests/walk_test.gd`), `tools/validate.gd`,
  `tools/capture.gd`, `scripts/build.sh`, `scripts/test.sh`, documentation and screenshots.

### Not yet implemented

- Multiplayer (authoritative ENet server/client, solo localhost server, dedicated server),
  server mods, pack handshake/HTTP distribution and capability negotiation.
- Entities, interactions, declarative UI, effect primitives, sounds.
- Pluggable generator passes and Erelia-specific content (biomes, prefabs, levels).
