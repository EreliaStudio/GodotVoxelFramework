# Common foundation audit — Erelia & Vaylora

Both games are voxel games built on the same addon and share the same 3D models, parts,
animations, voxels, shapes and prefabs. This document verifies what is already **generic and
shared** in the framework, what was added to complete the common base, and what still belongs
to the game layer or the planned platform layer.

The demo game (`game/`) is only a thin consumer of the addon: nothing in
`addons/voxel_framework/` imports demo scripts, room/course content, or Erelia/Vaylora content.

## Status matrix

| Area | Status | Where / notes |
| --- | --- | --- |
| Data-only content pack (JSON + PNG, no scripts) | **Ready** | `VoxelContentPack`: shapes, voxels, parts, models, animations + custom folders; SHA-256 hash, zip export, reseed by version. |
| Same 3D models/animations in both games | **Ready & tested** | Both games load the same pack (same directory/seed dir or copy): identical content hash, model/part/animation ids and snapshots. `VoxelModelInstance.setup_from_snapshot()` + shared mesh/material cache (`mesh_cache` also caches `@material:<part>`). |
| Model parts (free CSG boxes/prisms, slot articulation, 512 PNG textures) | **Ready** | `VoxelModelPart` / `VoxelModel` / `VoxelAnimation` C++ + model/part/animation creator pages. |
| Rigid transform animations (joint rotation, node translation/scale) | **Ready** | `VoxelModelInstance.play/seek/stop_animation`, 6 easing modes; no skeletal skinning by design. |
| Shapes, voxel orientation (turns + vertical flip), collision | **Ready** | CSG shapes, 8 oriented variants, Sparkle convention, previews. |
| Occlusion mesher (Sparkle principle, orientations, partial faces, inner shells, neighbour chunks, cache) | **Ready** | `voxel_occlusion.*`, `voxel_mesher.*`, `OcclusionCache`, tests `occlusion_test.gd`. |
| World streaming around local + other players, remote chunk source | **Ready** | `VoxelWorld` multi-observer streamer, `chunk_requested` / `export_chunk_volume` / `supply_chunk_volume`, tests `world_streaming_test.gd`. |
| Configurable terrain generation | **Ready (profile)** | `VoxelWorld.terrain_profile` controls height noise octaves/base/amplitude/bounds, layer voxel ids + depth, tree generation ids/density/trunk/surface threshold, and plateau rectangle/top/margin. Defaults reproduce the starter terrain; games override per world. Changing it reloads chunks. |
| Custom world generator (game code) | **Hook available** | Run the world with `set_remote_source(true)` and connect `chunk_requested(coord)` to the game generator, which builds ids/orientations and calls `supply_chunk_volume(coord, ids, orientations)`. (Main-thread hook; native pass pipeline still planned.) |
| Prefab authoring UI + JSON (blocks, orientation, markers tag/text/position) | **Ready** | Voxel Studio prefab tabs, `PrefabStore`. |
| Prefab runtime (place in world, rotation, markers) | **Ready (new)** | `PrefabRuntime`: quarter-turn transforms matching voxel orientation, block edit generation, marker world-space transform + tag lookup, `apply_to_world()` with dropped/missing reporting. |
| Custom content types per game (biomes, items, quests, recipes…) | **Ready** | `VoxelContentPack.register_content_type` + CRUD/validation/build/hash/zip/snapshot, demo `biome` example. |
| Custom creator pages per game | **Ready** | `VoxelCreator.register_page` / `VoxelStudio.register_content_page`, `VoxelCreatorPage` base, declarative `VoxelCreatorSchemaPage`. |
| Studio HUD / open-files / prefabs / isolation | **Ready** | `VoxelStudio`, one open call for the game. |
| Content distribution handshake (capabilities, `client_hash`, HTTP) | **Planned** | SHA-256 content hash + zip export already available; handshake/requirements/download not built yet. |
| Authoritative multiplayer transport (ENet, RPCs, solo subprocess, server mods) | **Planned** | Streaming/edits/occlusion core is ready; network transport, entity replication and edit replication messages remain. See [MULTIPLAYER.md](MULTIPLAYER.md). |
| Gameplay data layer (entities, interactions, prompts, UI, effects, sounds) | **Planned** | Not implemented yet; game-specific or future generic data types. |
| Sparkle-style generation passes (biomes, strata, prefab scattering, persistence) | **Planned** | Current world = configurable noise/layers/trees/plateau profile + edits/remote-source hook. Pass pipeline with dependencies/masks still to build. |
| Multi-pack overlays (shared base pack + per-game pack merged at runtime) | **Not built** | Both games can share one pack directory/seed or identical copies (verified); layering/override semantics belong with the future pack distribution layer. |

## Sharing the same content between two games

Recommended layout for Erelia and Vaylora:

1. **One shared data-only pack** (models, parts, animations, common shapes/voxels, prefabs)
   lives in a shared folder/submodule copied or exposed as each game's `seed_dir`; each game
   can add its own content types/folders and pages on top (see
   [EXTENDING_CONTENT.md](EXTENDING_CONTENT.md)).
2. Both games load the pack with `VoxelContentPack.load_or_create(dir, seed_dir)` and build the
   snapshot (`build_snapshot()`). The content hash is deterministic and identical for identical
   data; game-specific folders/custom types are included in the hash.
3. Each game spawns shared models from the same snapshot:

```gdscript
var model_cache: Dictionary = {}          # shared across all instances of a game scene
var golem := VoxelModelInstance.new()
add_child(golem)
golem.setup_from_snapshot(snapshot, "golem", model_cache)   # model + parts + animations
golem.play("walk")
```

The cache dictionary stores baked part meshes under the part id and shared materials under
`@material:<part_id>`, so dozens of instances of the same shared models reuse GPU meshes and
materials. Clear the cache when the content pack is reloaded.

4. Shared prefabs are placed with `PrefabRuntime`:

```gdscript
var placed := PrefabRuntime.apply_to_world(world, "maison_partagee", Vector3i(10, 12, 22), 1)
# placed.edits, placed.markers (world-space, with cell), placed.applied, placed.missing
var spawns := PrefabRuntime.find_markers(placed.markers, "spawnA")
```

`PrefabRuntime` uses the same quarter-turn convention as voxel shapes: a prefab placed with
`turns = 1` maps cell `(x, z)` to `(z, -x)`, composes each block's `turns` modulo 4 and keeps
its vertical `flip`; markers are rotated continuously and translated by the origin cell. Blocks
in chunks that are not loaded are returned in `missing` (nothing is silently lost). For a
prefab preview or game entity, the game layer can combine prefab markers with shared models:
e.g. a marker tagged `npc` whose hidden text is a model id, spawned with
`VoxelModelInstance.setup_from_snapshot(...)` at `marker.position`.

## What stays game-specific

- Content data: each game's voxels/shapes/models/prefabs/custom content folders and pages.
- Terrain identity: each game sets its own `VoxelWorld.terrain_profile` (and, for complex
  biomes/structures, its own generator using the remote-source hook until native passes land).
- Gameplay rules: prefab marker semantics (spawns, chests, doors, connections), entities,
  items, UI, effects, sounds, progression.
- Style/tuning: lighting, sky, rendering/performance settings, HUD.

## Remaining common gaps before production

These are the pieces still missing for Erelia and Vaylora to run as full shared-framework
games (in suggested priority order):

1. **Multiplayer transport & session layer** — ENet authoritative server, solo local server
   subprocess, RPC messages for `chunk_requested`/`export_chunk_volume`/`supply_chunk_volume`
   and edit replication, entity/player replication (streaming core exists).
2. **Pack distribution** — `client_hash` + capability manifest handshake, HTTP zip download,
   atomic update/live reload, and optionally multi-pack layering (shared base pack + game
   packs).
3. **Generation pass pipeline** — pluggable passes (biome distribution, height combination,
   strata, prefab scattering, dependencies/masks), native or server-side GDScript; the current
   `terrain_profile` + remote-source hook covers simple worlds and prototypes.
4. **Gameplay data layer** — data-driven entities, interactions/prompts, declarative UI,
   effect primitives and sounds, plus their creator pages (the creator page extension API is
   already ready for those pages).
5. **Prefab gameplay helpers** — optional high-level helpers on top of `PrefabRuntime` markers
   for common conventions (model markers, light/material markers); marker semantics stay in
   the game layer until both games converge on a shared schema.

Tests covering this audit live in `tests/shared_foundation_test.gd` (46 checks: shared
packs/models/animations/caches, prefab runtime transforms/placement/markers, configurable
terrain profile + reload).
