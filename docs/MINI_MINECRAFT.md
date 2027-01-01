# Building the mini Minecraft example

`examples/mini_minecraft/` is a small Minecraft-like game built **only** from the framework
addon and its data-only pack. It is the reference "game layer" for Erelia/Vaylora: copy it as a
starting point, keep `addons/voxel_framework/` untouched, and replace its content and gameplay.

Run it from the repository root:

```bash
godot --path .                 # main menu (Solo / Host / Join / Load save / Quit)
godot --path . -- --solo       # direct hidden-solo session
```

## What exists today

| Area | State | Where / notes |
| --- | --- | --- |
| Data-only content pack | **Done** | `starter_pack/` seeded to `user://pack` (format 2: 1 shared material, 9 render shapes, 9 collision shapes, 25 voxels, 6 parts, 2 models, 2 animations); the example seeds a `campfire` material/render shape/collision shape/voxel. Studio edits materials, render shapes, collision shapes, voxels, parts, models and animations. |
| Block world | **Done** | `VoxelWorld`: pure streaming/meshing/edits container (no built-in generation; chunks come from the attached `VoxelGenerator` via `chunk_requested` / `supply_chunk_volume`), 16³ chunks, C++ occlusion mesher, exact partial-face clipping, neighbour-aware remesh, collision, DDA raycast, oriented edits, meshing/remesh worker threads 1–4. |
| Terrain & prefabs | **Done** | `MiniVoxelWorldGenerator extends VoxelGenerator` (generic framework engine); all concrete passes live in `examples/mini_minecraft/generation/` (game layer): `MiniDataTerrainPass` reading the data-only profile from `mods/mini_minecraft/generation/mini_meadow.json` (height + climate fields), `MiniBiomePass` selecting pack `biome` definitions per column (surface voxel + tree density), `MiniPrefabPlacementPass` inserting the plain `spawn_room`/`physics_course` prefabs at world origin, `MiniPrefabScatterPass` scattering trees (chance scaled by biome `tree_density`) and rocks. Framework provides only pass/column interfaces, column cache, prefab buffer/markers and WorkerThreadPool threading. |
| Player & camera | **Done** | `player.gd`: FPS/TPS toggle `V`, WASD/ZQSD, jump, sprint, step-up, slope limit, `SpringArm3D` TPS camera with wall pull-in, local prediction + smooth server reconciliation. Movement is **server-authoritative**: `MiniPlayerMotion` shared step, `MiniServerPlayers` simulates every player body on the authoritative world from sanitized inputs and pushes state at 20 Hz; clients send inputs only. |
| Break / place blocks | **Done (creative)** | Left click breaks, right click places the selected voxel, `R` rotates, `F` flips. Client sends edit intents; server validates/applies/journal/broadcasts. |
| Creative hotbar | **Done (new)** | All pack voxels are paginated in the hotbar (10 per page, preferred blocks first); `1–0` selects, `Page↑/Page↓` cycles pages. A block added in Studio is placeable after pack reload without editing `main.gd`. |
| Voxel Studio integration | **Done** | `F7` content pack document, `F8` new prefab document, pause menu link; pack save restarts the hidden local server (solo) or rebuilds host world. |
| Voxel visuals, collision, tags & lights | **Done (v0.25.0, campfire demo v0.25.1, face inspector v0.29.0, UV editor v0.31.0, N-gon faces v0.32.0, tube/hole v0.33.0, face-with-holes v0.34.0, hole push/pull v0.35.0, legacy cleanup v0.36.0, rectangle/circle tools + hierarchical grid v0.37.0, sketch strokes/faces v0.38.0, stroke-first snap v0.39.0, sketch validation v0.40.0, text inspector buttons v0.41.0, variable part texture rects v0.42.0, coplanar part merge v0.43.0, depth-masked grid + grouped atlas + viewport-first model page v0.44.0, no-left-panel editor + free entity animation map v0.45.0, anchor row list + voxel open-editor buttons v0.46.0, contextual open-or-new editor shortcuts v0.46.1, animation dope sheet v0.47.0, keyframe transform gizmo v0.48.0, frame/step settings + infinite timeline v0.49.0, chunk mesh/collision pipeline pass v0.50.0)** | Per-voxel material atlases + fixed base voxel shader + slot flipbook tiles, one chunk mesh with one surface per material render group, render/collision shape split, greedy collision (`BoxShape3D` + `ConcavePolygonShape3D`) with per-chunk cache, free voxel tags + callable `raycast_voxel` filter. Example `MiniVoxelCampfire` seeds `campfire` (wooden slab + crossed flame flipbook quads + slab-only collision + omni light profile); four campfires are placed in `spawn_room`, the environment has glow enabled and a client `VoxelLightManager` pools lights (32 lights / 4 shadows / 64 m defaults, paused while Studio is open). |
| 3D models & animations | **Done (free part tools v0.26.0, shared workspace v0.27.0, viewport-first UI v0.28.0)** | `VoxelModelPart` with SketchUp-style part modeling (Crayon draws profiles on faces or y=0 ground, Pousser/Tirer live extrudes/carves), CSG boxes/prisms, slots, variable-size proportional face texture rects (pixels-per-unit setting) + generated PNG textures, `VoxelModel` hierarchy, rigid animations, `VoxelModelInstance` shared mesh/material cache. Showcase golem/statue use shared models and `VoxelVisualEntity` (pure visuals). |
| Generic visual entities | **Done** | `VoxelVisualKit`: data-only `entity` content type + Studio **Entités** page with 3D preview; example seeds `golem_sentinel`/`statue_guardian`. No effect attachment. |
| Custom content example | **Done** | `biome` data type + **Biomes** page (`mini_game_content.gd`), consumed by `MiniBiomePass`: `temperature`/`humidity` select the biome, `surface_voxel` sets the generated surface, `tree_density` scales tree scatter. Editing and saving a biome changes the generated world. |
| Scripts / cutscenes | **Done (core)** | Data-only server scripts in `mods/mini_minecraft/scripts/`: `spawn_cutscene.json` (camera fly-through, controls locked) and `forced_walk.json` (server-side forced path for all players + tracking camera). Generic `VoxelScriptRunner` (addon); game layer: `MiniServerScripts` (`force_move`/`camera` actions, `main.run_server_script`), `MiniServerPlayers.force_move` (polyline path over time, broadcast via 20 Hz states), `MiniCutsceneDirector` (host/client camera + input lock from replicated `voxel_script` payloads). Server-side only; script authoring UI not built yet. See [SCRIPTS.md](SCRIPTS.md). |
| Multiplayer | **Done** | Game-layer session orchestration: Solo = hidden `--voxel-server` subprocess (`MiniServerLauncher`) + real ENet client; host/join; dedicated `--voxel-server --port`; pack SHA-256 handshake; per-player streaming; `MiniRemotePlayerProxy` avatars; events/messages; server-authoritative player simulation (`server_authoritative_players`, input commands, 20 Hz states, prediction/reconciliation). |
| Save / load | **Done** | Authoritative JSON slots (`user://saves`), multi-world schema (`worlds` per world id with config/spawn/journal/revision/game-ready meta, active/default ids, world summaries/selection, legacy normalization), world/journal/player/structure meta, hidden `--load-save` server, menu + pause controls. Saves journal only player edits: spawn prefabs, trees and rocks are regenerated deterministically. CLI `--world <id>` joins a specific world id on a multi-world server. |
| Visual effects | **Not included (deferred)** | Removed pending redesign (see [VISUAL_CONTENT.md](VISUAL_CONTENT.md#visual-effects--removed-for-now-future-design-notes)). |

## Files of the game layer

| File | Responsibility |
| --- | --- |
| `examples/mini_minecraft/main.gd` | Main menu, session modes (solo/host/join/dedicated), HUD/hotbar, pause menu, save requests, Studio wiring, showcase entities. |
| `examples/mini_minecraft/mini_server_launcher.gd` | Game-layer session helper: hidden dedicated server subprocess, free loopback port, ready-file wait, parent liveness, CLI arg helpers (`MiniServerLauncher`). |
| `examples/mini_minecraft/mini_remote_player_proxy.gd` | Game-layer avatar proxy for networked players (`MiniRemotePlayerProxy`). |
| `examples/mini_minecraft/player.gd` | Client-side predicted CharacterBody3D controller, step-up, FPS/TPS camera, `apply_server_state` reconciliation. |
| `examples/mini_minecraft/mini_player_motion.gd` | Shared sanitized input -> CharacterBody3D movement step (`MiniPlayerMotion`) used by prediction and server bodies. |
| `examples/mini_minecraft/mini_server_player.gd` / `mini_server_players.gd` | Server-side authoritative player bodies and simulation manager (`MiniServerPlayers`): input validation, authoritative world collisions, 20 Hz `set_player_state` pushes, `force_move` scripted paths and `teleport_player`. |
| `examples/mini_minecraft/mini_server_scripts.gd` | Server-side script wrapper (`MiniServerScripts`): loads `mods/mini_minecraft/scripts/*.json`, registers `force_move` and `camera`, exposed by `main.run_server_script`. |
| `examples/mini_minecraft/mini_cutscene_director.gd` | Host/client visual handler (`MiniCutsceneDirector`) for replicated `voxel_script` payloads: camera shots override/restore and local player input lock. |
| `examples/mini_minecraft/mini_world_generator.gd` | `VoxelGenerator` pipeline registering game-layer passes from `generation/` (`height`, `biomes`, `spawn_prefabs`, `trees`, `rocks`). |
| `examples/mini_minecraft/generation/` | Game-layer generation implementations (business logic): `MiniGenerationData`, `MiniDataTerrainPass`, `MiniBiomePass`, `MiniNoiseTerrainPass`, `MiniCavesPass`, `MiniOreVeinsPass`, `MiniReplacePass`, `MiniEmptyChunkPass`, `MiniPrefabPlacementPass`, `MiniPrefabScatterPass`. Nothing here is in the addon. |
| `examples/mini_minecraft/mini_game_content.gd` | Custom `biome` content type + Biomes page, used by `MiniBiomePass` for generated surfaces and tree density. |
| `examples/mini_minecraft/mini_game_visuals.gd` | Seeds pure visual entities for the pack. |
| `examples/mini_minecraft/mini_voxel_campfire.gd` | Example voxel toolchain content (`MiniVoxelCampfire`): generates the campfire atlas PNG and seeds material `campfire`, render shape `campfire_render`, collision shape `campfire_collision`, voxel `campfire` (registry 100) into the pack from `MiniVoxelContent.install`; also cleans up legacy 0.25.0 torch content. |
| `mods/mini_minecraft/prefabs/` | Server-only data prefabs (never sent to clients): `spawn_room.json` (with `spawn` marker), `physics_course.json`, `tree_oak.json`, `rock.json`. All carry an `anchor` marker at cell `(0, 0, 0)` (`[0.5, 0.0, 0.5]`) as their placement anchor; `spawn_room` and `physics_course` are inserted at the target origin `(0, 0, 0)` and the player spawn comes from the `spawn` marker. |
| `mods/mini_minecraft/generation/` | Server-only data-only generation profile `mini_meadow.json` (height + temperature/humidity climate fields, layers, flat spawn plateau). |
| `mods/mini_minecraft/scripts/` | Server-only data-only script timelines: `spawn_cutscene.json` and `forced_walk.json`, replicated to clients as `voxel_script` payloads. |
| `examples/mini_minecraft/main.tscn` | Root scene. |

## Boot flow

```text
main menu / CLI
  ├─ Solo: MiniServerLauncher starts `--headless -- --voxel-server --port P`
  │        (same main.gd dedicated branch) → VoxelClient ENet loopback
  ├─ Host: main process runs VoxelServer + local observer 0 + register_local_player (id 1)
  ├─ Join: VoxelClient connects to host:port
  └─ Load: Solo + `--load-save slot` → server imports save before streaming

server (host/dedicated):
  VoxelContentPack.load_or_create() + game content installs (biomes, entities, campfire)
  snapshot = pack.build_snapshot() + pack hash (SHA-256 of pack directory)
  VoxelWorld + MiniVoxelWorldGenerator.attach(world) (external chunk source, worker_threads 2-4)
    height (data profile in mods/) → biomes (pack biome defs) → spawn_prefabs (plain prefabs at origin) → trees (biome density) / rocks prefab scatter
  local_observer_enabled=false, stream anchor at spawn (dedicated)
  VoxelServer.start(port, pack_hash, server_authoritative_players=true) → stream per-player observers
  MiniServerPlayers: bodies from server spawn, player_input → sanitized input → MiniPlayerMotion step on world collisions → set_player_state (20 Hz)
  MiniServerScripts (VoxelScriptRunner): mods scripts → actions force_move (server polyline) / camera (replicated step)
  spawn prefab chunks resident → mark_game_ready(meta) (no structure edits/journal)

client:
  load same pack + installs → snapshot (models/entities available locally)
  VoxelWorld (external chunk source) → VoxelClient.start → hello/welcome
  welcome sets world config/spawn; client auto-observes remote players
  requested chunks → supply_chunk_volume → occlusion mesh/collision → VoxelLightManager pools voxel lights
  spawn prefab chunks loaded + game_ready → teleport spawn → enable controls
  local prediction (player.gd + MiniPlayerMotion) + player_input command every 0.05 s
  authoritative player_state (20 Hz) → apply_server_state (snap > 2.5 m, smooth correction otherwise)
  voxel_script payloads → MiniCutsceneDirector: control lock, CutsceneCamera shots/restore
  edit intents → server journal/revision → chunk_edits broadcast → apply on client
```

## World generation pipeline

`MiniVoxelWorldGenerator` extends the generic `VoxelGenerator` (framework) and registers
game-layer passes from `examples/mini_minecraft/generation/` (see
[GENERATION.md](GENERATION.md)):

| Pass | Game-layer class | Role in the mini game |
| --- | --- | --- |
| `height` | `MiniDataTerrainPass` | Loads `mods/mini_minecraft/generation/mini_meadow.json`: height noise, temperature/humidity climate noise fields, grass/dirt/stone rule, flat spawn plateau (`flat_regions`, top 10), columns cached once by the framework column cache. |
| `biomes` | `MiniBiomePass` | Reads the pack's data-only `biome` definitions, picks the closest biome for each column from its temperature/humidity fields and writes `biome_id`, `surface_voxel` (used as the terrain surface) and `biome_tree_density`. Editing biomes in Studio changes generated surfaces and tree density after pack reload. |
| `spawn_prefabs` | `MiniPrefabPlacementPass` | Inserts the plain data prefabs `spawn_room.json` + `physics_course.json` at world origin; the `spawn` marker of `spawn_room` defines the player spawn. No per-prefab wrapper/helper code. |
| `trees` | `MiniPrefabScatterPass` | Scatters `tree_oak.json` on the height surface (spacing 9) with chance scaled by the column's biome `tree_density` (`chance = 0.9 * tree_density / 64`: dense forest, sparse meadow, none in desert), excluding the spawn clearing. |
| `rocks` | `MiniPrefabScatterPass` | Scatters `rock.json` on the height surface (spacing 11, chance 0.32), same exclusion. |

The framework only provides generic pass/column-pass interfaces, pipeline engine, column
cache, prefab chunk buckets + markers and `WorkerThreadPool` threading; all terrain/noise/
rules/prefab policies are game code (`generation/`) or game data (`mods/`). Editing those
files changes the generated world on the next server start (server-only, not part of the
player pack hash); the spawn room prefab carries a `spawn` marker exposed via
`generator.get_generated_markers("spawn")`.

Voxel transparency comes from materials (`alpha_mode: "alpha_blend"`: separate render surface
that does not occlude neighbours; `alpha_scissor` for cutout tiles), and negative-Y chunks are
streamed and generated like any other chunk.

### Campfire example (voxel chantier, campfire demo v0.25.1)

`MiniVoxelCampfire.install(pack)` (called from `MiniVoxelContent.install` on client and
dedicated server) removes any leftover 0.25.0 torch definitions/PNG from existing working
packs, writes `textures/materials/campfire.png` (128×64, 4×2 atlas of 32 px tiles: tile 0
wooden slab side, tiles 1–4 four flame flipbook frames, tile 5 wooden slab top with charred
embers) and seeds:
- material `campfire` (`alpha_scissor`, `cull_mode disabled`, warm emission color
  `[1.0, 0.5, 0.16]` energy 0.32 — emission is material-wide so the wooden slab is also
  warm-lit);
- render shape `campfire_render` (wooden slab faces slots `base_side`/`base_top` + two
  crossed flame quads slot `fire`, tile UVs inset by one texel);
- collision shape `campfire_collision` (wooden slab box `[0.04,0,0.04]..[0.96,0.25,0.96]`:
  physics never hits the flames);
- voxel `campfire` registry id 100: slots base_side tile 0, base_top tile 5, fire tile 1
  `frame_count 4`, `duration_ms 700`, `frame_stride 1`; tags `campfire`, `light_source`,
  `decorative`; omni light profile energy 2.2 / range 7.5 / offset `[0.5,0.55,0.5]` / shadow
  true / deterministic flicker 0.12 @ 5.
`spawn_room.json` places four campfires; the example environment enables glow and the
`VoxelLightManager` follows the player camera.

Screenshots: all 20 validated screens (menus, HUD, campfire day/night, room, physics course,
TPS, pause, prefab editor/inventory/markers, content pages), the contact-sheet overview
`docs/screenshots/screens-overview.png`, and the per-screen generic-vs-custom ownership table
are in **[MINI_MINECRAFT_SCREENS.md](MINI_MINECRAFT_SCREENS.md)**.

## Base pipeline used by the mini game

- **Blocks**: `shapes` → `voxels` → `VoxelRegistry` (C++ `MeshSpec`) → `VoxelWorld` volumes
  (`registry_id` + 3-bit orientation). See [VOXELS_AND_MODELS.md](VOXELS_AND_MODELS.md).
- **3D models**: `parts` (CSG forms, slots, pixels-per-unit variable atlas + generated PNG) → `models` (node hierarchy through slots)
  → `animations` (rigid joint/node transforms) → `VoxelModelInstance` / `VoxelVisualEntity`.
- **Pack**: all content is data-only JSON + PNG; snapshot is rebuilt on save and shared
  between server/client; pack hash gates multiplayer and saves.

### Add a block to the mini game today

1. Open Studio (`F7`) → *Forme* → create/select a render shape (Crayon edge strokes on faces or y=0 ground with automatic planar faces, stroke inspector, Rectangle/Cercle, Pousser/Tirer, slots/UVs), save; *Collision*
   → create a geometry-only collision shape or use **Importer depuis la forme de rendu**;
   *Matériaux* → create/import an atlas material.
2. *Voxel* → new voxel: registry id automatic/unique, pick render shape, optional collision
   shape (none = traversable), one material, configure each slot tile/flipbook, tags and
   optional light profile, save.
3. Pack save reloads snapshot and restarts the local server. The new voxel is immediately in
   the creative hotbar (last page) and placeable. Use *Prefab* documents to build structures
   from it.

### Add a 3D entity/model to the mini game today

1. *Partie* → create/edit parts with Crayon / Rectangle / Cercle + Pousser/Tirer (profiles drawn on faces or y=0 ground, hierarchical ground grid) + slots + pixels-per-unit texture density; paint/repaint the generated PNG
   externally and reload if needed.
2. *Modèle* → assemble parts through slots; add animations in *Animation*.
3. *Entités* → create a visual entity referencing the model, scale and a free key → animation dictionary (`animations`).
4. Seed it in `mini_game_visuals.gd` or create it in Studio; spawn `VoxelVisualEntity` in the
   game layer (the showcase does this for `golem_sentinel`/`statue_guardian`).

## What remains to make it a fuller mini Minecraft

Suggested order (nothing here is implemented yet unless marked):

1. **Creative block picking / palette UX** — clickable block palette or inventory grid in game,
   middle-click pick block, recent blocks; current hotbar paging covers basic access.
2. **World interaction polish** — break/place rules per game mode, reach validation server-side
   (`VoxelServer.edit_validator`), block selection outline, optional break timing; rejected
   edits feedback.
3. **Game entities driven by 3D models** — simple golem/monster entity using
   `VoxelVisualEntity` + gameplay subclass (wander/chase/attack), authoritative state via
   server events/custom messages and replicated proxies; play animations with
   `play_animation(key)` using your arbitrary keys (e.g. idle, walk, attack).
4. **World creation from content** — height/climate data + pack biomes + prefabs are wired
   (biome `surface_voxel` and `tree_density` drive terrain and trees); still to do: use
   `grass_tint`/`weather`/`hostile` for visuals or gameplay, drive more gameplay from prefab
   markers (points of interest, NPCs), and expose seed/world options in the menu.
5. **Gameplay data layer** — block definitions with hardness/drops, simple inventory/crafting,
   health, survival vs creative, sounds/UI prompts; these are game modules/content types, not
   framework code.
6. **Effects later** — fireworks, particles, textured/shader effects when designed properly
   (static/mobile, child effects, texture flipbooks, data-configured shaders); not now.

## Current validation

`scripts/test.sh` runs the full suite — **1088 assertions**:
371 contract + 86 voxel slice + 34 occlusion + 60 streaming + 117 extensibility + 41 shared
foundation + 54 visual entities + 101 generator + 18 script runtime + 61 real ENet multiplayer +
60 save/load + 23 walkability + 62 studio integration. Tests drive the real example scene for
the menu, hidden-solo startup, Studio (seven content pages, materials/collision/voxel editing),
pack-save server restart, creative hotbar paging, voxel materials/flipbook/collision/tags/
raycast/lights, campfire content and the data/column/biome/prefab generator pipeline (server mods
profile + prefabs, biome selection/surface/tree density, columns, scatter filters/variants/
markers, negative-Y chunks, alpha_blend voxels, prefab buffer spill and eviction, threaded
generation, multi-world ENet switching/save catalogue/selection/restore).
