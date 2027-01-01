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
| Data-only content pack (JSON + PNG, no scripts) | **Ready** | `VoxelContentPack` format 2: materials, render shapes, geometry-only collision shapes, voxels, parts, models, animations + custom folders; SHA-256 hash, zip export, reseed by version. |
| Same 3D models/animations in both games | **Ready & tested** | Both games load the same pack (same directory/seed dir or copy): identical content hash, model/part/animation ids and snapshots. `VoxelModelInstance.setup_from_snapshot()` + shared mesh/material cache (`mesh_cache` also caches `@material:<part>`). |
| Model parts (free/parametric profiles via Crayon/Rectangle/Cercle + Pousser/Tirer on faces or y=0 ground, hierarchical ground grid, CSG boxes/prisms, slot articulation, proportional variable-size face texture rects + generated PNG textures) | **Ready** | `VoxelModelPart` / `VoxelModel` / `VoxelAnimation` C++ + model/part/animation creator pages. |
| Rigid transform animations (joint rotation, node translation/scale) | **Ready** | `VoxelModelInstance.play/seek/stop_animation`, 6 easing modes; no skeletal skinning by design. |
| Shapes, voxel orientation (turns + vertical flip), collision | **Ready** | Render shapes (convex CSG polygons, slots/UVs) and separate geometry-only collision shapes, both editable with the shared SketchUp-style workspace (Crayon/Rectangle/Cercle + Pousser/Tirer profiles on faces or y=0 ground, hierarchical ground grid); greedy chunk collision (`BoxShape3D` + `ConcavePolygonShape3D`) with signature cache; `VoxelCollisionShape` kernel; 8 oriented variants, Sparkle convention. |
| Occlusion mesher (Sparkle principle, orientations, partial faces, inner shells, neighbour chunks, cache) | **Ready** | `voxel_occlusion.*`, `voxel_mesher.*`, `OcclusionCache`, one chunk mesh with one surface per material render group, per-vertex flipbook data for the fixed base voxel shader, `alpha_blend` material surfaces; tests `occlusion_test.gd`, `voxel_slice_test.gd`. |
| Voxel materials, flipbook tiles, tags/targeting, pooled realistic lights | **Ready (0.25.0)** | Per-voxel material atlases + fixed base shader, slot flipbook config, `get_voxel_tags`/`has_voxel_tag` + callable `raycast_voxel` filter, `VoxelLightManager` (32 lights / 4 shadows / 64 m defaults, deterministic flicker), Studio Matériaux/Collision/Voxel pages. |
| World streaming around local + other players, external chunk source | **Ready** | `VoxelWorld` multi-observer streamer, negative-Y chunks, `chunk_requested` / `export_chunk_volume` / `supply_chunk_volume`; no built-in terrain generation (the world only asks for and meshes chunks), tests `world_streaming_test.gd`. |
| Pass-based complex generator | **Ready** | **Interfaces + generic engine only**: `VoxelGenerator` / `VoxelGenerationPass` / `VoxelGenerationContext` / `VoxelGenerationColumn` (optional column pass interface), bounded column cache, `VoxelPrefabBuffer`, marker registry, `WorkerThreadPool` threading; header-only C++ pass interface `NativeGenerationPass`. Concrete passes (noise/Perlin, data profiles/rules, caves, ores, replace, prefab placement/scatter) are game layer (`examples/mini_minecraft/generation/`), never in the addon. See [GENERATION.md](GENERATION.md). |
| Custom world generator (game code) | **Ready** | Games implement `VoxelGenerationPass` / column pass in GDScript (threaded on `WorkerThreadPool`) or implement `NativeGenerationPass` in their own C++ module, then attach the pipeline to the authoritative `VoxelWorld` or supply chunks directly; framework provides engine/services and the external chunk stream. |
| Prefab authoring UI + JSON (blocks, orientation, markers tag/text/position) | **Ready** | Voxel Studio prefab tabs, `PrefabStore`. |
| Prefab runtime (place in world, rotation, markers, anchors) | **Ready** | `PrefabRuntime`: quarter-turn transforms matching voxel orientation, block edit generation, marker world-space transform + tag lookup, `anchor` marker cell alignment for placement, `apply_to_world()` with dropped/missing reporting. Generator-placed prefabs and markers stay server-side in `mods/` (never propagated to clients). |
| Custom content types per game (biomes, items, quests, recipes…) | **Ready** | `VoxelContentPack.register_content_type` + CRUD/validation/build/hash/zip/snapshot, example `biome` (consumed by `MiniBiomePass` for generated surfaces and tree density). |
| Generic visual entities | **Ready** | `VoxelVisualKit`: data-only `entity` content type (shared model, scale, free key→animation dictionary; pure visual, no attached effects) + Studio **Entités** page with 3D preview. `VoxelVisualEntity` runtime: strict `play_animation(key)`, velocity mapping via conventional keys when present, shared cache, open `_on_definition_applied` hook. No gameplay stats/AI/loot. Example seeds in `examples/mini_minecraft/mini_game_visuals.gd`. See [VISUAL_CONTENT.md](VISUAL_CONTENT.md). |
| Visual effects (static/mobile, child effects, flipbook textures, shaders) | **Removed / planned redesign** | Removed in 0.12.0 (content type, Studio page, runtime, pre-attached aura) because the design was not generic yet. Future design notes only in [VISUAL_CONTENT.md](VISUAL_CONTENT.md#visual-effects--removed-for-now-future-design-notes). |
| Custom creator pages per game | **Ready** | `VoxelCreator.register_page` / `VoxelStudio.register_content_page`, `VoxelCreatorPage` base, declarative `VoxelCreatorSchemaPage`. |
| Studio HUD / open-files / prefabs / isolation | **Ready** | `VoxelStudio`, one open call for the game. |
| Authoritative multiplayer transport (ENet, RPCs, per-player streaming, edit journal, multi-world, server-authoritative player states) | **Ready** | Framework (`runtime/net/`): `VoxelNetworkChannel`, `VoxelServer`, `VoxelClient` — pack SHA-256 handshake (`pack_hash_mismatch` + `server_hash`), per-player chunk streaming with queues/throttle and client remote-player observers, edit intents/journal/revision broadcasts + replay on chunk load, player states plus optional server-authoritative mode (`server_authoritative_players`, ignores client positions/`player_state`, `set_player_state` push, `local_player_state_updated`), optional co-located local player, events, custom messages, game-ready, **multi-world hosting/switching** (`register_world`, per-world journals/streams/game-ready, `world_switch`/`world_changed`). **Session orchestration and player physics are game layer** (`examples/mini_minecraft/`): `MiniServerLauncher`, listen host, dedicated `--voxel-server`, join menu, `MiniRemotePlayerProxy`, and server-simulated FPS/TPS movement (`MiniPlayerMotion`, `MiniServerPlayer`, `MiniServerPlayers`) with client prediction/reconciliation. See [MULTIPLAYER.md](MULTIPLAYER.md). |
| Save/load of authoritative worlds | **Ready** | `VoxelSaveStore` JSON slots + `VoxelServer.export/import_journal_edits`: per-world config/spawn/edits/revision/game-ready meta, `default_world_id`/`active_world_id`, world summaries/`select_world`, restore helpers; legacy single-world saves normalized and legacy `terrain_profile` fields stripped; primary player; pack hash compatibility; client `save_game` → server write → `save_result`; hidden/dedicated `--load-save`; main menu + pause save/load. See [PROJECT_SKELETON.md](PROJECT_SKELETON.md). |
| Server-side scripts / timelines (cutscenes, forced player movement, scripted events) | **Ready (core)** | Generic framework (`runtime/scripting/voxel_script_runner.gd`): data-only JSON timeline definitions (`format: 1`), `VoxelScriptRunner` execution on the server clock, game-registered actions, start/step/finish/error signals and reliable `voxel_script` replication to all clients (including the host's local player). **No concrete action in the addon**; the example implements `force_move` (server-side authoritative player polylines visible to all via 20 Hz state broadcast, `MiniServerPlayers.force_move`), `camera` shots + control lock (`MiniCutsceneDirector`), data scripts in `mods/mini_minecraft/scripts/` and `MiniServerScripts` (`main.run_server_script`). See [SCRIPTS.md](SCRIPTS.md). Script authoring UI/editor is still missing. |
| Project skeleton cloneable (main menu, Solo/Multi/Custom pages/saves) | **Ready (new)** | Demo `game/` starts on a main menu (Solo, Host, Join, load saves, Quit), CLI `--solo/--host/--join/--load-save/--voxel-server`, pause host/join/save/load/main-menu controls; dedicated server contract documented for games cloned from this repo. |
| Content distribution handshake (capabilities, `client_hash`, HTTP download/update) | **Partial / planned** | SHA-256 directory hash (`VoxelContentPack.hash_directory`, read-only) and zip export exist; handshake rejects mismatches and returns `server_hash`; HTTP requirement/download/update and capability manifest are still planned. |
| Server-side GDScript mods outside packs | **Planned** | Dedicated/host servers run the project's main scene code; a trust/capability mod loader is still to design. |
| Gameplay data layer (entities, interactions, prompts, UI, effects, sounds) | **Planned** | Not implemented yet; game-specific or future generic data types. |
| Sparkle-style generation passes | **Ready (core)** | Framework pass/column-pass interfaces + engine (columns cache, prefab buffer/markers, threading), example game passes in `examples/mini_minecraft/generation/` (including pack-biome-driven terrain/tree density), data profiles/plain prefabs in mods, external chunk stream on `VoxelWorld`, negative-Y chunks, multi-world hosting/saves/switching. Next: public C++ pass plugin loader, generator descriptors in saves. |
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
- Terrain identity: each game implements its own `VoxelGenerator` passes (noise, data
  profiles/rules, caves, structures, prefabs) in the game layer and attaches that pipeline to
  the authoritative `VoxelWorld` as its external chunk source; `VoxelWorld` itself has no
  built-in terrain profile or generator.
- Gameplay rules: prefab marker semantics (spawns, chests, doors, connections), entities,
  items, UI, effects, sounds, progression.
- Style/tuning: lighting, sky, rendering/performance settings, HUD.

## Remaining common gaps before production

These are the pieces still missing for Erelia and Vaylora to run as full shared-framework
games (in suggested priority order):

1. **Pack distribution & live update** — capability manifest, HTTP pack requirement/download
   after `pack_hash_mismatch`, zip transfer, atomic extraction/live reload, optional pack
   layering (shared base pack + per-game packs). Hash handshake/rejection already exists.
2. **Server-side mods** — trust/capability model to load game GDScript mods outside data-only
   packs on dedicated/host servers. Current dedicated programs execute the project main scene.
3. **Multiplayer refinements** — movement prediction/reconciliation exists in the example
   (server-authoritative simulation); client-side edit prediction/rejection and periodic chunk
   hash resync, delta compression/batched interest push, bandwidth budgets, party/spectator
   observer controls, chat/voice remain to do.
4. **Generator refinements** — native/threaded pass ABI, dependency/mask graph, biome
   distribution helpers, generator descriptors in saves. Core pass pipeline is ready.
5. **Gameplay data layer** — data-driven entities (partial: player table + events/messages),
   interactions/prompts, declarative UI, effect primitives and sounds, plus their creator
   pages (creator page extension API ready).
6. **Prefab gameplay helpers** — optional high-level helpers on top of `PrefabRuntime` markers
   for common conventions (model markers, light/material markers); marker semantics stay in
   the game layer until both games converge on a shared schema.

Tests covering this audit live in `tests/shared_foundation_test.gd` (41 checks: shared
packs/models/animations/caches, prefab runtime transforms/placement/markers, game-layer
data-driven terrain supplied through the external generator + generator swap/reload, absence
of legacy `VoxelWorld` terrain APIs), `tests/visual_test.gd` (44), `tests/generator_test.gd`
(101), `tests/script_test.gd` (18), `tests/multiplayer_test.gd` (61) and
`tests/save_load_test.gd` (60). See
[PROJECT_SKELETON.md](PROJECT_SKELETON.md) for the cloneable skeleton and
[MULTIPLAYER.md](MULTIPLAYER.md) for session/save details.
