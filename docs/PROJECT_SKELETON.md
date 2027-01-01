# Project skeleton — clone and build directly inside

This repository is meant to be **cloned**: `addons/voxel_framework/` is the generic framework
library, and `examples/mini_minecraft/` is a **separate example game layer** (a small
Minecraft-like game) built from it with a main menu, Solo/Multiplayer sessions, Save/Load and
the in-game Voxel Studio. The framework never imports the example; copy the addon into any
Godot project and use the example as a session/menu template.

Start with **[VOXELS_AND_MODELS.md](VOXELS_AND_MODELS.md)** for the base voxel/model pipeline,
then **[MINI_MINECRAFT.md](MINI_MINECRAFT.md)** for how the example game is built and what to
build next.

![Project-skeleton main menu](screenshots/main-menu.png)

## What you get when cloning

| Path | Role |
| --- | --- |
| `addons/voxel_framework/` | Generic native voxel framework (C++ GDExtension + GDScript runtime): content packs, shapes/voxels/models/animations, generic visual entity catalogue (`runtime/visual/`: entity type, Studio page, `VoxelVisualEntity`, preview), occlusion mesher, streaming `VoxelWorld`, pass generator, ENet server/client/launcher, save store, prefab runtime/editor, Voxel Studio, creator pages. Nothing here imports example files. Visual effects are not included for now (design notes in [VISUAL_CONTENT.md](VISUAL_CONTENT.md)). |
| `examples/mini_minecraft/main.gd`, `examples/mini_minecraft/main.tscn` | Example game entry scene: main menu, session modes, player, HUD, proxies, pause menu, save requests, Studio wiring. Copy/replace it for your game. |
| `examples/mini_minecraft/mini_world_generator.gd` | Example pass pipeline: data-only height/climate profile + pack-biome pass (`MiniBiomePass`) + plain spawn prefabs inserted at origin + biome-density tree/rock scatter. Replace with your own `VoxelGenerator` pipeline and attach it to the authoritative `VoxelWorld` as its external chunk source. |
| `mods/` | **Server-only** data/resources (never distributed to players, not in pack hash): `mods/mini_minecraft/prefabs/` (`spawn_room.json` with `spawn` marker, `physics_course.json`, `tree_oak.json`, `rock.json`) and `mods/mini_minecraft/generation/mini_meadow.json` generation profile. |
| `examples/mini_minecraft/mini_game_content.gd` | Example custom content type (`biome`) and custom creator page (`Biomes`) installed in Studio; biomes drive generated surfaces and tree density through `MiniBiomePass`. |
| `examples/mini_minecraft/mini_game_visuals.gd` | Example visual seeds using the framework entity catalogue: pure entities `golem_sentinel` and `statue_guardian` (shared models + free key → animation dictionary, no effects). |
| `examples/mini_minecraft/player.gd` | Demo FPS/TPS controller. Spawn room and physics course are plain data prefabs in `mods/mini_minecraft/prefabs/`, inserted at world origin by `MiniPrefabPlacementPass` (spawn comes from the `spawn` marker). |
| `starter_pack/` | Seed data-only content pack (JSON + PNG). Copied into `user://pack` on first launch. |
| `tests/`, `tools/`, `scripts/` | Headless test suites, validators, screenshot capture helper and build/test scripts. |
| `docs/` | Architecture, generation, multiplayer, Studio, content pack, extension and save references. |

## Declaring visuals before gameplay

Everything visual lives in the data-only pack and is edited in Voxel Studio:

- **Forme** / **Voxel**: block shapes (CSG) and voxels (shape + atlas/fallback colours).
- **Forme** / **Collision** / **Partie** share the same SketchUp-style modeling workspace (Crayon places edge strokes on faces or y=0 ground with automatic planar-face detection, Pousser/Tirer extrudes/carves live). **Partie** / **Modèle** / **Animation**: free part modeling (arms, legs, heads, weapons...),
  models assembled through articulation slots, rigid transform animation clips.
- **Entités visuelles** (generic visual kit): `VoxelVisualKit.install(pack, studio)` registers
  the `entity` content type + Studio **Entités** page with a 3D preview. An entity definition
  is a pure visual: shared model, scale, free `animations` key → animation dictionary,
  walk/run thresholds — **no gameplay and no attached effects**. Runtime `VoxelVisualEntity`
  plays keys strictly (`play_animation(key)`, engine error + false when missing;
  `has_animation(key)` to probe), `set_move_velocity` uses conventional idle/walk/run keys
  when present, and `_on_definition_applied` is the gameplay subclass hook.
- **Effets visuels** : retirés du framework pour l'instant. Les notes de conception pour plus
  tard (effets statiques/mobiles, effets enfants, textures flipbook, shaders paramétrés) sont
  dans [VISUAL_CONTENT.md](VISUAL_CONTENT.md#visual-effects--removed-for-now-future-design-notes).
- **Game content types/pages**: `biome` in the example (consumed by `MiniBiomePass`); future `monster`, `feat`, `equipment`,
  `recipe`... registered by your game scripts with `VoxelContentPack.register_content_type`
  and `VoxelStudio.register_content_page`.

The example installs the visual catalogue early (so its snapshot/hash and dedicated server see
the same types/definitions) and seeds the example visuals in `mini_game_visuals.gd`. See
[VISUAL_CONTENT.md](VISUAL_CONTENT.md) for the catalogue, runtime usage and open extension
classes (including Erelia/Vaylora gameplay sketches). The full framework-vs-example layout is in
the root [README](../README.md#framework-vs-example-game).

## Main menu and modes

Launching the project normally (`godot --path .` or the exported build) opens the skeleton
main menu:

- **Solo** — starts a **real hidden dedicated server subprocess** on a free loopback UDP port
  and joins it as a normal ENet client (`--voxel-server`). Solo is literally multiplayer with
  a private local server: same authoritative world, streaming, edit journal and save path.
- **Héberger la partie** — starts a **player-hosted (listen) server** in this process on the
  port from the address field (default `127.0.0.1:7777`); friends connect to your address.
- **Rejoindre** — joins a player-hosted game or dedicated server at `host:port`. Pack SHA-256
  must match or the server rejects the handshake (`pack_hash_mismatch`).
- **Charger une partie** — lists save slots (`user://saves/*.json`) compatible with the
  current content pack; clicking one launches a new hidden local server with
  `--load-save <slot>`, then joins it at the saved player position.
- **Quitter**.

CLI shortcuts (user args after `--`):

| Command | Effect |
| --- | --- |
| `godot --path . -- --solo` | Skip the menu, directly start hidden solo mode. |
| `godot --path . -- --host 7777` or `--host=7777` | Skip the menu, host on that UDP port. |
| `godot --path . -- --join 192.168.1.20:7777` | Skip the menu, join that server. |
| `godot --path . -- --load-save slot1` | Solo + load the save slot. |
| `godot --headless --path . -- --voxel-server --port 7777` | Run the dedicated program only (print/keep listening; no UI). |
| `... -- --voxel-server --port 7777 --load-save slot1` | Dedicated program loading a save. |

Inside the game, **Échap** opens the pause menu: Studio, host/join controls, save/load fields
(`user://saves`), *Menu principal* and *Quitter*. Remote players are shown with lightweight
`MiniRemotePlayerProxy` avatars (example game layer) and streaming follows every player.

**Server-side scripts** are wired in the skeleton too: `MiniServerScripts` wraps the generic
`VoxelScriptRunner`, loads `mods/mini_minecraft/scripts/*.json`, registers `force_move`
(authoritative player paths) and `camera` (cutscene shots), and is triggered by server code
via `main.run_server_script(script_id, {"invoker": peer_id})`; payloads are replicated to all
clients as `voxel_script` messages and `MiniCutsceneDirector` applies camera/lock locally.
Copy the pattern and register your own actions; the addon only provides the runner and the
replication bridge (see [SCRIPTS.md](SCRIPTS.md)).

**Player movement is server-authoritative** in the skeleton: clients send sanitized input
commands (`player_input`, unreliable custom message), `MiniServerPlayers` runs one
`CharacterBody3D` per player on the authoritative world with the shared `MiniPlayerMotion` step
and pushes states at 20 Hz via `VoxelServer.set_player_state`; the local `player.gd` predicts
and reconciles (`apply_server_state`: snap above 2.5 m, smooth correction otherwise). Host
sessions feed the local input directly to the in-process simulation. Copy this pattern for
your own controller: the addon enables `server_authoritative_players` by default and gives
`set_player_state` and `VoxelClient.local_player_state_updated`, while physics/gameplay stay
in your game layer.

## Save/load

- Saves are data-only JSON: primary world settings mirror, a **`worlds` map**
  keyed by `world_id` (`config`, `spawn`, `edits`, `revision`, `game_ready`,
  `game_ready_meta`, custom `meta`), `default_world_id`, `active_world_id`, primary player
  state (with `world_id`), top-level game metadata (`format`, `pack_hash`, `saved_at`,
  `structure_built`, custom meta). Legacy single-world slots are normalized on read as one
  `default` world.
- Saving is authoritative: host writes locally; a client sends the `save_game` message and the
  server writes the slot on its filesystem and broadcasts `save_result`. The server captures
  every registered world's journal/config/meta.
- Loading validates the save `format` and `pack_hash`, starts a fresh hidden server with
  `--load-save`, restores the edit journals silently and replays player edits whenever chunks
  load. The generator regenerates the same prefabs/trees/rocks; the saved player position
  becomes the welcome spawn. For multi-world games, register the worlds from
  `VoxelSaveStore.get_world_config(data, id)` (or `apply_world_config(world, config)`), then
  call `restore_all_worlds_into_server(server, data)` (or `restore_world_into_server` for one
  world); `game_ready`/meta/spawn/revision are restored per world.
- World selection: `VoxelSaveStore.get_world_ids/get_world_entry/get_world_summaries/
  get_active_world_id/select_world(data, world_id)`; `list_slots()` reports `worlds`,
  `world_ids`, `active_world_id`, `default_world_id`; server/client expose `get_world_infos()`
  / `get_world_info(id)` and join/switch via `world_id` (client CLI `--world <id>` in the
  example). `select_world` returns a copy with active world/player world id and target spawn.
- API: `VoxelSaveStore.capture(server, player, extra)`, `write_slot`, `read_slot`,
  `list_slots`, `delete_slot`, `is_compatible`, `encode_player/decode_player`,
  `world_config_from`/`apply_world_config`, `get_world_ids/config/edits/meta/spawn/entry`,
  `get_world_summaries`, `select_world`, `restore_world_into_server`,
  `restore_all_worlds_into_server`; `VoxelServer.export_journal_edits(world_id)` /
  `import_journal_edits(edits, revision, world_id)`.

## Dedicated server contract for your own game

The example's `MiniServerLauncher` (`examples/mini_minecraft/mini_server_launcher.gd`, game
layer) launches the current project's main scene with user args:

```
--headless [--path <project>] [scene] -- --voxel-server --port <port> --ready-file <path> --parent-pid <pid> [extra...]
```

Your game's main scene must handle `--voxel-server` like `examples/mini_minecraft/main.gd` does:

1. Parse args (`MiniServerLauncher.get_arg(OS.get_cmdline_user_args(), "--port", "7777")`,
   `--ready-file`, `--parent-pid`, optional `--load-save`).
2. Load the content pack, build the authoritative `VoxelWorld` (pure streaming/meshing
   container with no built-in generation), create your game-layer `VoxelGenerator` pipeline
   and call `generator.attach(world)` (or supply chunks externally through `supply_chunk_volume`),
   set `world.local_observer_enabled = false`, add a persistent anchor observer for your
   lobby/spawn area, and build/load the game state.
3. Create a `VoxelServer`, assign `world`, `pack_hash` (SHA-256 of the pack directory),
   `default_spawn`, connect your game callbacks, call `start(port, {pack_hash, ...})`.
4. Build the game-ready state (spawn structures, or load a save), call
   `server.mark_game_ready(meta)`, write the ready-file, and quit when the parent pid is no
   longer alive (`MiniServerLauncher.is_parent_alive(parent_pid)`) or on shutdown.

Copy the dedicated/session parts of `examples/mini_minecraft/main.gd` as a template; the addon
classes do the rest. The example installs `MiniVoxelContent`/`MiniVoxelVisuals` before building
its snapshot in both client and dedicated branches so the pack hash and `snapshot["custom"]`
stay identical on both sides.

## Turning the demo into your game

1. Clone/copy this repository; keep `addons/voxel_framework/` untouched (or improve it
   generically).
2. Replace the content seed pack in `starter_pack/` and bump its manifest version so existing
   `user://pack` copies reseed; or change `VoxelContentPack` directory/seed arguments.
3. Set your terrain identity: implement game-layer `VoxelGenerationPass` classes (or C++
   passes against the header-only contract) in your `VoxelGenerator` pipeline and attach it to
   the authoritative `VoxelWorld`; the addon ships no built-in generation passes (see
   [GENERATION.md](GENERATION.md)).
4. Add game-specific content types and creator pages with
   `VoxelContentPack.register_content_type` / `VoxelStudio.register_content_page` (see
   [EXTENDING_CONTENT.md](EXTENDING_CONTENT.md)).
5. Replace/reuse `examples/mini_minecraft/` UI, player, structures and game events; install
   the generic visual catalogue (`VoxelVisualKit.install(pack, studio)`) before building the
   snapshot and before opening Studio, keep `studio.open_studio()` and keep the main scene
   handling `--voxel-server` so Solo/dedicated keep working.
6. Run `GODOT=/path/to/godot scripts/test.sh` and keep `tools/validate.gd` green.

## What is generic vs game layer

- **Generic addon**: packs/hash, pass/column-pass interfaces + generic pipeline engine (column
  cache, `VoxelPrefabBuffer`, generated markers, threaded execution; no concrete generation
  pass or Perlin/profile/rules), header-only native C++ pass interface, per-voxel materials/flipbook/tags/lights, alpha_blend materials,
  negative-Y chunks, streaming per observer, authoritative server/client transport, edit
  journal, save store, prefab runtime/editor,
  generic visual entity catalogue (`VoxelVisualKit`, `VoxelVisualEntity`, `VoxelVisualPreview`),
  occlusion mesher, shared model/material cache, Studio and custom creator pages.
- **Game layer**: main menu layout, concrete generation passes (`examples/mini_minecraft/generation/`),
  server-only prefab/generation JSON content in `mods/`, which passes/prefabs are configured, player controller, which visual entities are seeded,
  gameplay events, save metadata (e.g. `structure_built`), proxies' look. Visual effects will return later as an explicit,
  non-pre-attached system (see design notes).
- **Still planned platform pieces**: HTTP pack distribution/auto-update (handshake already
  rejects hash mismatches and reports `server_hash`), server-side GDScript mod loading/sandbox,
  client-side edit prediction/reconciliation + chunk divergence resync (movement
  prediction/reconciliation is implemented in the example), data-driven gameplay layer
  (entities/interactions/UI/effects).
