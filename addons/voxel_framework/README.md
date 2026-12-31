# Godot Voxel Framework (addon)

This folder is the **framework library**. It must stay game-agnostic: no imports from
`examples/`, no Vaylora/Erelia/mini-game rules, no demo content.

It provides:

- data-only content packs (`VoxelContentPack`: JSON + PNG, SHA-256 hash, zip, custom content types);
- shapes, voxels, model parts, models, rigid animations and the occlusion mesher (C++ GDExtension);
- shared model/material caches (`VoxelModelInstance`);
- generic visual entity catalogue (`runtime/visual/`): `VoxelVisualKit` (`entity` content type
  + Studio **Entités** page), `VoxelVisualEntity` (pure visual model/scale/roles, open subclass
  hook, no auto-attached effects) and `VoxelVisualPreview`; visual effects are not part of the
  framework for now (future design notes in `docs/VISUAL_CONTENT.md`);
- generic world-generation interfaces and engine only: `VoxelGenerationPass` (chunk pass +
  optional column pass), `VoxelGenerationContext`, `VoxelGenerationColumn`, `VoxelGenerator`
  pipeline/column cache/prefab buffer/markers/threading, and header-only native C++ pass
  interface (`src/world/voxel_generation_pass.hpp`). No concrete generation pass (noise,
  profiles, rules, caves, prefabs) is implemented in the addon; games implement them.
- `VoxelWorld` streaming/meshing container (per-player observers, external chunk source `chunk_requested` / `supply_chunk_volume`, edits signals; no built-in chunk generation);
- authoritative ENet transport (`VoxelNetworkChannel`, `VoxelServer`, `VoxelClient`) with
  multi-world hosting/switching, per-player chunk streaming, edit journals and player states,
  including optional server-authoritative player state transport (`server_authoritative_players`,
  `set_player_state`, `local_player_state_updated`). Player physics/simulation remains game-layer.
  Session orchestration (solo launch, listen host, dedicated menu, join, process launching,
  remote avatar proxies) is **game-layer code**, demonstrated in `examples/mini_minecraft/`;
- generic data-only script/timeline runner (`runtime/scripting/voxel_script_runner.gd`):
  `VoxelScriptRunner` validates JSON script definitions, executes timed steps with
  game-registered actions on the authoritative server and replicates lifecycle/step payloads
  to all clients as `voxel_script` messages. **No concrete action is built in** (cutscenes,
  forced movement, spawns... are game-layer handlers);
- data-only save slots + journal export/import (`VoxelSaveStore`);
- Voxel Studio, creator pages (`VoxelCreatorPage`, `VoxelCreatorSchemaPage`), prefab editor/runtime.

Design analyses for upcoming generic capabilities (voxel materials/glow/lighting, animated
textures and render groups, entities/extension points, animation sound cues and rigs, visual
effects/particles, fluids/water) live in [`docs/analysis/`](docs/analysis/README.md). They
are proposals, not implemented features.

To use it in a game: copy this directory into your Godot project's `addons/` folder (keep the
compiled binaries in `bin/`), then follow `docs/PROJECT_SKELETON.md` and
`docs/VISUAL_CONTENT.md` in the repository root. The runnable example game lives in
`examples/mini_minecraft/` and is **not** part of the framework.
