# Godot Voxel Framework (addon)

This folder is the **framework library**. It must stay game-agnostic: no imports from
`examples/`, no Vaylora/Erelia/mini-game rules, no demo content.

It provides:

- data-only content packs (`VoxelContentPack`: JSON + PNG, SHA-256 hash, zip, custom content types);
- shapes, voxels, model parts, models, rigid animations and the occlusion mesher (C++ GDExtension);
- shared model/material caches (`VoxelModelInstance`);
- generic visual catalogue (`runtime/visual/`): `VoxelVisualKit` (`entity` / `effect` content
  types + Studio pages), `VoxelVisualEntity` (pure visual model/scale/roles, open subclass hook,
  no auto-attached effects) and `VoxelVisualEffect` (explicit playback: `spawn`, `play_between`,
  `play(parent, snapshot, id, P, R, S, P2, R2, S2, N, options)` for pulse/particles/model
  recipes with light and easing);
- pass-based world generator (`VoxelGenerator`, `VoxelGenerationPass`, built-in passes, callables);
- `VoxelWorld` streaming (per-player observers, remote-source client chunks, native/edits signals);
- authoritative ENet multiplayer (`VoxelServer`, `VoxelClient`, `VoxelNetworkChannel`,
  `VoxelServerLauncher`, `VoxelRemotePlayerProxy`);
- data-only save slots + journal export/import (`VoxelSaveStore`);
- Voxel Studio, creator pages (`VoxelCreatorPage`, `VoxelCreatorSchemaPage`), prefab editor/runtime.

To use it in a game: copy this directory into your Godot project's `addons/` folder (keep the
compiled binaries in `bin/`), then follow `docs/PROJECT_SKELETON.md` and
`docs/VISUAL_CONTENT.md` in the repository root. The runnable example game lives in
`examples/mini_minecraft/` and is **not** part of the framework.
