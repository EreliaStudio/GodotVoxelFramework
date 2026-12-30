# Examples

Examples are **game layers** built on `addons/voxel_framework/`. They may import the addon and
`starter_pack/`; the framework never imports them.

- `mini_minecraft/` — small Minecraft-like example game: main menu (Solo = hidden local
  dedicated server + ENet client, host/join multiplayer, save slots), data-only saves, FPS/TPS
  player, predefined room + physics course, example pass generator (caves, ores, waystone ruin
  prefabs), example Biomes page, and example visual entities/effects seeded through the generic
  visual catalogue (`MiniVoxelVisuals`: pure golem/statue entities, one-shot pulse, particle
  burst, moving continuous particle trail played explicitly from P/R/S to P2/R2/S2).

Run the root project (`godot --path .`) to play it, or use its `main.gd` session/dedicated
branch as a template for your own game. See `docs/PROJECT_SKELETON.md` and
`docs/VISUAL_CONTENT.md`.
