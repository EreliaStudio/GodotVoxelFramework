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
| Data-only content pack | **Done** | `starter_pack/` seeded to `user://pack` (9 shapes, 25 voxels, 6 parts, 2 models, 2 animations). Studio edits shapes/voxels/parts/models/animations. |
| Block world | **Done** | `VoxelWorld`: 16³ chunks, C++ occlusion mesher, exact partial-face clipping, neighbour-aware remesh, collision, DDA raycast, oriented edits, streaming 1–4 worker threads. |
| Terrain & structures | **Done** | `VoxelWorld.terrain_profile` + `MiniVoxelWorldGenerator` pass pipeline (base terrain, caves, ore veins, waystone ruin prefabs). Predefined spawn room (`predefined_room.gd`) and physics course (`physics_course.gd`) built on the authoritative server. |
| Player & camera | **Done** | `player.gd`: FPS/TPS toggle `V`, WASD/ZQSD, jump, sprint, step-up, slope limit, `SpringArm3D` TPS camera with wall pull-in. |
| Break / place blocks | **Done (creative)** | Left click breaks, right click places the selected voxel, `R` rotates, `F` flips. Client sends edit intents; server validates/applies/journal/broadcasts. |
| Creative hotbar | **Done (new)** | All pack voxels are paginated in the hotbar (10 per page, preferred blocks first); `1–0` selects, `Page↑/Page↓` cycles pages. A block added in Studio is placeable after pack reload without editing `main.gd`. |
| Voxel Studio integration | **Done** | `F7` content pack document, `F8` new prefab document, pause menu link; pack save restarts the hidden local server (solo) or rebuilds host world. |
| 3D models & animations | **Done** | `VoxelModelPart` CSG + slots + 512 PNG textures, `VoxelModel` hierarchy, rigid animations, `VoxelModelInstance` shared mesh/material cache. Showcase golem/statue use shared models and `VoxelVisualEntity` (pure visuals). |
| Generic visual entities | **Done** | `VoxelVisualKit`: data-only `entity` content type + Studio **Entités** page with 3D preview; example seeds `golem_sentinel`/`statue_guardian`. No effect attachment. |
| Custom content example | **Done** | `biome` data type + **Biomes** page (`mini_game_content.gd`). Not yet wired into the generator. |
| Multiplayer | **Done** | Solo = hidden `--voxel-server` subprocess + real ENet client; host/join; dedicated `--voxel-server --port`; pack SHA-256 handshake; per-player streaming; player proxies; events/messages. |
| Save / load | **Done** | Authoritative JSON slots (`user://saves`), world/journal/player/structure meta, hidden `--load-save` server, menu + pause controls. |
| Visual effects | **Not included (deferred)** | Removed pending redesign (see [VISUAL_CONTENT.md](VISUAL_CONTENT.md#visual-effects--removed-for-now-future-design-notes)). |

## Files of the game layer

| File | Responsibility |
| --- | --- |
| `examples/mini_minecraft/main.gd` | Main menu, session modes (solo/host/join/dedicated), HUD/hotbar, pause menu, save requests, remote proxies, Studio wiring, showcase entities. |
| `examples/mini_minecraft/player.gd` | CharacterBody3D controller, step-up, FPS/TPS camera. |
| `examples/mini_minecraft/mini_world_generator.gd` | `VoxelGenerator` pipeline: base terrain + caves + ore veins + waystone ruin scatter. |
| `examples/mini_minecraft/mini_game_content.gd` | Custom `biome` content type + Biomes page. |
| `examples/mini_minecraft/mini_game_visuals.gd` | Seeds pure visual entities for the pack. |
| `examples/mini_minecraft/predefined_room.gd` | Spawn room built as server-side voxel edits. |
| `examples/mini_minecraft/physics_course.gd` | Collision/ramp/stairs/jump course. |
| `examples/mini_minecraft/main.tscn` | Root scene. |

## Boot flow

```text
main menu / CLI
  ├─ Solo: VoxelServerLauncher starts `--headless -- --voxel-server --port P`
  │        (same main.gd dedicated branch) → VoxelClient ENet loopback
  ├─ Host: main process runs VoxelServer + local observer 0 + host player 1
  ├─ Join: VoxelClient connects to host:port
  └─ Load: Solo + `--load-save slot` → server imports save before streaming

server (host/dedicated):
  VoxelContentPack.load_or_create() + game content installs (biomes, entities)
  snapshot = pack.build_snapshot() + pack hash (SHA-256 of pack directory)
  VoxelWorld + MiniVoxelWorldGenerator.attach(world) (remote-source sink)
  local_observer_enabled=false, stream anchor at spawn (dedicated)
  VoxelServer.start(port, pack_hash) → stream per-player observers
  room + course applied once required chunks are resident → mark_game_ready(meta)

client:
  load same pack + installs → snapshot (models/entities available locally)
  VoxelWorld remote_source=true → VoxelClient.start → hello/welcome
  welcome sets world config/spawn; client auto-observes remote players
  requested chunks → supply_chunk_volume → occlusion mesh/collision
  room/course ready + game_ready → teleport spawn → enable controls
  edit intents → server journal/revision → chunk_edits broadcast → apply on client
```

## Base pipeline used by the mini game

- **Blocks**: `shapes` → `voxels` → `VoxelRegistry` (C++ `MeshSpec`) → `VoxelWorld` volumes
  (`registry_id` + 3-bit orientation). See [VOXELS_AND_MODELS.md](VOXELS_AND_MODELS.md).
- **3D models**: `parts` (CSG forms, slots, 512 PNG) → `models` (node hierarchy through slots)
  → `animations` (rigid joint/node transforms) → `VoxelModelInstance` / `VoxelVisualEntity`.
- **Pack**: all content is data-only JSON + PNG; snapshot is rebuilt on save and shared
  between server/client; pack hash gates multiplayer and saves.

### Add a block to the mini game today

1. Open Studio (`F7`) → *Forme* → create/select a block shape, save.
2. *Voxel* → new voxel: registry id automatic/unique, pick the shape, pick atlas sprites per
   slot, save.
3. Pack save reloads snapshot and restarts the local server. The new voxel is immediately in
   the creative hotbar (last page) and placeable. Use *Prefab* documents to build structures
   from it.

### Add a 3D entity/model to the mini game today

1. *Partie* → create/edit CSG parts (arms, head, pieces) + slots; paint/repaint the 512 PNG
   externally and reload if needed.
2. *Modèle* → assemble parts through slots; add animations in *Animation*.
3. *Entités* → create a visual entity referencing the model, scale and animation roles.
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
   server events/custom messages and replicated proxies; use animation roles
   (idle/walk/run/attack).
4. **World creation from content** — wire the `biome` custom content into generator passes
   (surface blocks, tints, tree density) and use prefab markers for structures/spawns;
   expose seed/world options in the menu.
5. **Gameplay data layer** — block definitions with hardness/drops, simple inventory/crafting,
   health, survival vs creative, sounds/UI prompts; these are game modules/content types, not
   framework code.
6. **Effects later** — fireworks, particles, textured/shader effects when designed properly
   (static/mobile, child effects, texture flipbooks, data-configured shaders); not now.

## Current validation

`scripts/test.sh` runs the full suite — **719 assertions** after the dynamic hotbar tests:
208 contract + 26 occlusion + 58 streaming + 117 extensibility + 46 shared foundation +
44 visual entities + 49 generator + 44 real ENet multiplayer + 45 save/load + 23 walkability +
59 studio integration. Tests drive the real example scene for the menu, hidden-solo startup,
Studio, pack-save server restart and creative hotbar paging.
