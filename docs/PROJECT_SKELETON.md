# Project skeleton — clone and build directly inside

This repository is meant to be **cloned**: `addons/voxel_framework/` is the generic framework
library, and `examples/mini_minecraft/` is a **separate example game layer** (a small
Minecraft-like game) built from it with a main menu, Solo/Multiplayer sessions, Save/Load and
the in-game Voxel Studio. The framework never imports the example; copy the addon into any
Godot project and use the example as a session/menu template.

![Project-skeleton main menu](screenshots/main-menu.png)

## What you get when cloning

| Path | Role |
| --- | --- |
| `addons/voxel_framework/` | Generic native voxel framework (C++ GDExtension + GDScript runtime): content packs, shapes/voxels/models/animations, generic visual catalogue (`runtime/visual/`: entity/effect types, pages, runtime), occlusion mesher, streaming `VoxelWorld`, pass generator, ENet server/client/launcher, save store, prefab runtime/editor, Voxel Studio, creator pages. Nothing here imports example files. |
| `examples/mini_minecraft/main.gd`, `examples/mini_minecraft/main.tscn` | Example game entry scene: main menu, session modes, room/course build, player, HUD, proxies, pause menu, save requests, Studio wiring. Copy/replace it for your game. |
| `examples/mini_minecraft/mini_world_generator.gd` | Example pass pipeline (native terrain + caves + ores + prefab ruins). Replace with your own `VoxelGenerator` subclass or use `terrain_profile`. |
| `examples/mini_minecraft/mini_game_content.gd` | Example custom content type (`biome`) and custom creator page (`Biomes`) installed in Studio. |
| `examples/mini_minecraft/mini_game_visuals.gd` | Example visual seeds using the framework catalogue: pure entities `golem_sentinel`/`statue_guardian`, effects `arcane_pulse` (pulse), `hit_spark` (particle burst) and `arcane_trail` (continuous particles played from P/R/S to P2/R2/S2). |
| `examples/mini_minecraft/player.gd`, `predefined_room.gd`, `physics_course.gd` | Demo FPS/TPS controller and demo structures. |
| `starter_pack/` | Seed data-only content pack (JSON + PNG). Copied into `user://pack` on first launch. |
| `tests/`, `tools/`, `scripts/` | Headless test suites, validators, screenshot capture helper and build/test scripts. |
| `docs/` | Architecture, generation, multiplayer, Studio, content pack, extension and save references. |

## Declaring visuals before gameplay

Everything visual lives in the data-only pack and is edited in Voxel Studio:

- **Forme** / **Voxel**: block shapes (CSG) and voxels (shape + atlas/fallback colours).
- **Partie** / **Modèle** / **Animation**: free CSG parts (arms, legs, heads, weapons...),
  models assembled through articulation slots, rigid transform animation clips.
- **Entités visuelles** / **Effets visuels** (generic visual kit): `VoxelVisualKit.install(pack,
  studio)` registers `entity` and `effect` content types + Studio pages with 3D previews. An
  entity definition is a pure visual: shared model, scale, animation roles (`idle`, `walk`,
  `run`, `attack`, `hurt`, `death`), walk/run thresholds — **no attached effects, no gameplay**.
  An effect definition is a `pulse`, `particles` (burst or continuous) or `model` recipe with
  colours, particles, light and default duration. Effects are **only played explicitly** by
  game code, e.g. `VoxelVisualEffect.play(parent, snapshot, id, P, R, S, P2, R2, S2, N)` for a
  projectile/trail moving from one pose to another over N seconds, or
  `VoxelVisualEffect.spawn(parent, snapshot, id, position)` for a fixed pose.
- **Game content types/pages**: `biome` in the example; future `monster`, `feat`, `equipment`,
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
`VoxelRemotePlayerProxy` avatars and streaming follows every player.

## Save/load

- Saves are data-only JSON: world settings + terrain profile, primary player state, the
  authoritative edit journal (room/course + player edits) and game metadata (`format`,
  `pack_hash`, `saved_at`, `structure_built`, custom meta).
- Saving is authoritative: host writes locally; a client sends the `save_game` message and the
  server writes the slot on its filesystem and broadcasts `save_result`.
- Loading validates the save `format` and `pack_hash`, starts a fresh hidden server with
  `--load-save`, restores the edit journal silently and replays it whenever chunks load. If
  `structure_built` is true the demo does not rebuild room/course; the saved journal restores
  them. The saved player position becomes the welcome spawn.
- API: `VoxelSaveStore.capture(server, player, extra)`, `write_slot`, `read_slot`,
  `list_slots`, `delete_slot`, `is_compatible`, `encode_player/decode_player`;
  `VoxelServer.export_journal_edits()` / `import_journal_edits(edits, revision)`.

## Dedicated server contract for your own game

`VoxelServerLauncher` launches the current project's main scene with user args:

```
--headless [--path <project>] [scene] -- --voxel-server --port <port> --ready-file <path> --parent-pid <pid> [extra...]
```

Your game's main scene must handle `--voxel-server` like `examples/mini_minecraft/main.gd` does:

1. Parse args (`VoxelServerLauncher.get_arg(OS.get_cmdline_user_args(), "--port", "7777")`,
   `--ready-file`, `--parent-pid`, optional `--load-save`).
2. Load the content pack, build the authoritative `VoxelWorld` (terrain profile and/or
   `VoxelGenerator.attach(world)`), set `world.local_observer_enabled = false`, add a
   persistent anchor observer for your lobby/spawn area, and build/load the game state.
3. Create a `VoxelServer`, assign `world`, `pack_hash` (SHA-256 of the pack directory),
   `default_spawn`, connect your game callbacks, call `start(port, {pack_hash, ...})`.
4. Build the game-ready state (spawn structures, or load a save), call
   `server.mark_game_ready(meta)`, write the ready-file, and quit when the parent pid is no
   longer alive (`VoxelServerLauncher.is_parent_alive(parent_pid)`) or on shutdown.

Copy the dedicated/session parts of `examples/mini_minecraft/main.gd` as a template; the addon
classes do the rest. The example installs `MiniVoxelContent`/`MiniVoxelVisuals` before building
its snapshot in both client and dedicated branches so the pack hash and `snapshot["custom"]`
stay identical on both sides.

## Turning the demo into your game

1. Clone/copy this repository; keep `addons/voxel_framework/` untouched (or improve it
   generically).
2. Replace the content seed pack in `starter_pack/` and bump its manifest version so existing
   `user://pack` copies reseed; or change `VoxelContentPack` directory/seed arguments.
3. Set your terrain identity: `world.set_terrain_profile({...})` and/or create your
   `VoxelGenerator` pipeline with built-in/custom passes (see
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

- **Generic addon**: packs/hash, generation passes/base terrain, streaming per observer,
  authoritative server/client transport, edit journal, save store, prefab runtime/editor,
  generic visual catalogue (`VoxelVisualKit`, `VoxelVisualEntity`, `VoxelVisualEffect`),
  occlusion mesher, shared model/material cache, Studio and custom creator pages.
- **Game layer**: main menu layout, room/course content, player controller, which prefabs are
  scattered, which visual entities/effects are seeded, gameplay events, save metadata (e.g.
  `structure_built`), proxies' look.
- **Still planned platform pieces**: HTTP pack distribution/auto-update (handshake already
  rejects hash mismatches and reports `server_hash`), server-side GDScript mod loading/sandbox,
  prediction/reconciliation, data-driven gameplay layer (entities/interactions/UI/effects).
