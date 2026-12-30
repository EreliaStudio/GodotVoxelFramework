# Examples

Examples are **game layers** built on `addons/voxel_framework/`. They may import the addon and
`starter_pack/`; the framework never imports them.

- `mini_minecraft/` — small Minecraft-like example game: main menu (Solo = hidden local
  dedicated server + ENet client, host/join multiplayer, save slots), data-only saves, FPS/TPS
  player, example pass generator (data-only Perlin height profile + prefab spawn room/course +
  prefab trees/rocks; server-only data lives in `mods/mini_minecraft/`), example Biomes page, and example
  pure visual entities seeded through the generic entity catalogue (`MiniVoxelVisuals`:
  `golem_sentinel` and `statue_guardian`; no automatic effects).

Run the root project (`godot --path .`) to play it, or use its `main.gd` session/dedicated
branch as a template for your own game. See `docs/PROJECT_SKELETON.md` and
`docs/VISUAL_CONTENT.md`.
