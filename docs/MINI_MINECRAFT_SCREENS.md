# Mini Minecraft — validated screens & framework/game boundary

Status: **v0.50.0** — 13 test suites / **1088 assertions** green. All screenshots below are
real 1280×800 Forward+ captures of the example game and Voxel Studio, generated with
`tools/capture.gd`.

![All validated screens](screenshots/screens-overview.png)

**Boundary in one sentence:** everything reusable (data formats, C++ mesher/collision/registry,
fixed shaders, streaming world, lights, Studio pages, prefab editor/runtime, light/save/net/
script/gen engines) lives in `addons/voxel_framework/`; the menu, session orchestration,
player/gameplay, HUD, concrete content (campfire, blocks, models, biomes, prefabs, generation
profile) lives in `examples/mini_minecraft/`, `starter_pack/` and `mods/mini_minecraft/`. The
addon imports nothing from the example and embeds no concrete content or gameplay rule.

## 1. Game & session screens

| Screen | Generic (framework addon) | Custom (example game layer / data) |
| --- | --- | --- |
| **Main menu** — `main-menu.png` | `VoxelContentPack.load_or_create()` (seed/copy/hash), `VoxelServer`/`VoxelClient` transport used by solo/host/join, `VoxelSaveStore.list_slots/is_compatible`, `ThemeBuilder`/`Ui` widgets. | `main.gd` `_build_main_menu()` layout and buttons (Solo/Host/Join/Save slots/Quit); `MiniServerLauncher` hidden local dedicated server; solo/host/join orchestration and save selection. |
| **In-game HUD — spawn room** — `game.png` | `VoxelWorld` streaming + occlusion meshing, `VoxelRegistry`/`VoxelDefinition` built from pack format 2, C++ mesher/material groups/collision, `VoxelDefinition` tags/raycast helpers. | `starter_pack/` content data (materials, shapes, voxels, parts, models, animations); `mods/mini_minecraft/prefabs/spawn_room.json`; `MiniVoxelWorldGenerator` + generation passes (`examples/mini_minecraft/generation/`); HUD, hotbar and block placement in `main.gd`; `player.gd` controller. |
| **Third-person view (TPS)** — `tps-view.png` | The same `VoxelWorld` mesher/collision; authoritative state transport and prediction helpers through `VoxelServer`/`VoxelClient` (player states, input commands, `set_player_state`). | `player.gd` FPS/TPS controller and `SpringArm3D` camera (wall pull-in, zoom), avatar mesh; `MiniPlayerMotion` shared step; `MiniServerPlayer`/`MiniServerPlayers` 20 Hz server-authoritative simulation and `main.gd` reconciliation. |
| **Pause menu** — `pause-menu.png` | `VoxelStudio.open_studio()`, `VoxelStudio.new_prefab_document()`; `VoxelServer` host / `VoxelClient` join APIs; `VoxelSaveStore` authoritative save/load; `Ui`/theme widgets. | `main.gd` pause panel layout/actions (resume, Studio, new prefab, host/join fields, save/load, main menu, quit), session description, `MiniServerLauncher` restart-solo-on-load flow, help text. |
| **Campfire voxel — day** — `game-campfire.png` | Per-voxel material/atlas + fixed `voxel_base.gdshader`, slot flipbook via `ARRAY_CUSTOM0`, render/collision shape split, one chunk mesh with one surface per material render group, slab-only collision, `VoxelLightManager` profile loading. | `examples/mini_minecraft/mini_voxel_campfire.gd` (`MiniVoxelCampfire`): procedural generated 4×2 atlas PNG, `campfire` material/render/collision/voxel definitions, flipbook 4 frames/700 ms, light profile; four placements in `spawn_room.json`; example world glow settings. |
| **Campfire voxel — dimmed light** — `game-campfire-night.png` | `VoxelLightManager`: pooled `OmniLight3D`/`SpotLight3D`, 32 lights / 4 shadows / 64 m defaults, shadow budget, distance/priority sorting, deterministic hash flicker; shader emission; world environment glow. | Campfire light values (energy 2.2, range 7.5, offset `[0.5, 0.55, 0.5]`, shadow, flicker 0.12 @ 5), placement and example glow tuning. Capture-only light dimming lives in `tools/capture.gd` (`--dim-light`). |
| **Spawn-room prefab overview** — `room-overview.png` | `VoxelWorld` streaming/meshing, occlusion clipping, chunk collision, `PrefabRuntime`/`Prefab` handling for server-side prefabs. | `mods/mini_minecraft/prefabs/spawn_room.json` (open-air hall, mezzanine + slope, staircase, corridor, raised room, campfires); `MiniPrefabPlacementPass` insertion at origin; `mini_meadow.json` flat plateau; capture camera in `tools/capture.gd`. |
| **Physics course prefab** — `physics-course.png` | `VoxelCollisionShape` geometry-only kernel; greedy chunk collision (`BoxShape3D` merged full cubes + coplanar-merged `ConcavePolygonShape3D`) with per-chunk signature cache; `VoxelWorld` streaming/meshing. | `mods/mini_minecraft/prefabs/physics_course.json` (curb, murets, stairs, slopes, walls, platform, enclosure); `MiniPrefabPlacementPass`; player movement tuning in `player.gd`/`MiniPlayerMotion`. |

## 2. Voxel Studio — prefab documents

| Screen | Generic (framework addon) | Custom (example game layer / data) |
| --- | --- | --- |
| **Prefab document + markers** — `studio-prefab.png` | `VoxelStudio` open-files HUD/multi-document shell; `PrefabEditor`, `PrefabStage` (1×1 grid at y=0, creative fly camera, placement/rotation R/T, orientation, markers with hidden text), `PrefabStore` JSON persistence to `user://prefabs`, `PrefabRuntime` placement/rotation/markers/anchor alignment. | The prefab shown in the capture (`maison_demo`) is a temporary demo document built by `tools/capture.gd` (`_populate_prefab_demo`) for a reproducible screenshot. Actual example prefab data lives in `mods/mini_minecraft/prefabs/` (`spawn_room`, `physics_course`, `tree_oak`, `rock`); game-layer passes place/scatter them. |
| **Creative inventory** — `studio-inventory.png` | Generic prefab-editor inventory: block list generated from pack voxels, material atlas tile icons, shortcut-bar slot assignment, pagination, modal dialog. | Blocks shown are the example pack definitions (starter voxels + `campfire`); the background demo prefab comes from the capture helper; save/apply semantics belong to `PrefabStore`/`PrefabRuntime`. |
| **Marker dialog** — `studio-marker.png` | Generic marker editor: dialog, tag field + suggestions, hidden internal text, markers list in `PrefabStage`/`PrefabEditor`, marker serialization in prefab JSON. | Marker tags/semantics are game-defined: `spawn` (player spawn resolved in `main.gd`), `anchor` (prefab placement anchor), `connection`/`ChestA` demo tags in the capture; no reserved marker tag exists in the addon. |

## 3. Voxel Studio — content editor pages

All pages are embedded in the same generic `VoxelStudio` content document shell (`Contenu ·
Starter Pack` tab + dedicated editor pages). The active pack content shown in the captures is
the example data seeded into `user://pack`.

| Screen | Generic (framework addon) | Custom (example game layer / data) |
| --- | --- | --- |
| **Matériaux** — `creator-material.png` | `material_page.gd`: viewport-first document bar (**Ouvrir un matériau**, Nouveau, Dupliquer, Suppr., Importer un atlas PNG — no left list), atlas PNG import, columns/rows grid + tile overlay, tint/roughness/metallic/alpha/cull/emission fields, validation, live 3D preview using the fixed voxel shader with editor-only day/neutral/dark environment toggle, `VoxelPreviewStage`. | Material definitions in the pack: `campfire` (atlas PNG + values generated by `MiniVoxelCampfire`) and `starter` (bundled `starter_pack`). |
| **Forme** — `creator-shape.png` | `shape_page.gd` + C++ `VoxelShape` + shared `VoxelSketchWorkspace`: viewport-first editor with icon-only document bar tooltips (**Ouvrir une forme**, Nouvelle, Dupliquer, Suppr., Vider, Éditeur Voxel), SketchUp-style Crayon edge strokes with automatic planar faces + cutting-stroke face split + stroke inspector (endpoints/locks/length/angle/delete), Rectangle / Cercle + Pousser/Tirer profiles on faces or y=0 ground (ground slot picker, always-visible hierarchical ground grid depth-masked behind opaque geometry, page settings panel with circle point count and grid step/overflow/visibility + 2D preview), live extrude/carve in the unit cube (sketch face extrusion consumes old strokes; collapse restores reversed segments), Undo/Redo + shortcuts, contextual face inspector with numbered 3D face points and 2D 0–1 UV editor (face name/slot/geometry, draggable UV points + per-vertex U/V fields, triangle/quad/concave N-gon faces sharing the mesher triangulation, merged faces-with-holes for tube top/bottom rings with outer+hole loops in the UV editor, hole-aware Pousser/Tirer ring-prism push/pull preserving the opening, depth-tested labels for tube inner walls; Escape → general shape info with clickable face list; slot renames sync voxels), inspector hidden while Crayon/Pousser/Tirer are active, slot/UV handling, 3D preview. | Shape definitions in the pack: `campfire_render` (example generator) and the nine starter shapes in `starter_pack/shapes/`. |
| **Collision** — `creator-collision.png` | `collision_shape_page.gd` + C++ `VoxelCollisionShape` + shared `VoxelSketchWorkspace`: viewport-first geometry-only editor with icon-only document bar tooltips (**Ouvrir une collision**, Nouvelle, Dupliquer, Suppr., Vider, **Importer rendu** menu), same SketchUp-style Crayon edge strokes with automatic planar faces + Rectangle / Cercle + Pousser/Tirer profiles on faces or y=0 ground in the unit cube (stroke delete via Suppr), always-visible hierarchical ground grid, page settings panel (circle points 3–64 default 32 for future circles, grid step/overflow/visibility with 2D preview), Undo/Redo + shortcuts, minimal inspector (hidden while modeling), explicit import-copy from a render shape, solid 3D preview (no legacy box/prism/extrude helpers). | Collision-shape data in the pack: `campfire_collision` (slab box only) and starter `*_collision` definitions. |
| **Voxel** — `creator-voxel.png` | `voxel_page.gd`: viewport-first document bar (**Ouvrir un voxel**, Nouveau, Dupliquer, Suppr. — no left list), registry id, render/collision shape pickers with an icon-only open-editor button beside each selector opening the referenced file directly or creating a new blank file when empty (Forme/Collision/Matériaux), single material picker, per-slot tile/tile-span/flipbook controls with live preview, free tag chips, optional omni/spot light profile fields, validation. | Voxel definitions in the pack: `campfire` (registry id 100, slots, tags, omni light) and the 25 starter voxels. |
| **Partie** — `creator-part.png` | `part_page.gd` + C++ `VoxelModelPart` + **the same shared `VoxelSketchWorkspace`** as Forme/Collision (identical icon-only document bar with tooltips (**Ouvrir une partie**, Nouvelle/Dupliquer/Suppr./Éditeur Modèle actions), toolbar, Undo/Redo, shortcuts, status/measurement bar, snap, overlays and Crayon/Rectangle/Cercle/Pousser/Tirer UX): free and parametric profiles on any face or y=0 ground with live push/pull preview, minimal inspector (hidden while modeling) with articulation anchors as a row list (name, relative position, icon trash per row, wide « Ajouter un ancrage » button below), Pixels / unité setting, variable-size proportional face texture rects (shelf-packed atlas, grows if needed; touching coplanar fragments such as the head front frame around the visor are grouped together in the atlas preserving their 2D layout) + generated PNG texture generation/import, validation, 3D preview. | Part definitions in `starter_pack/parts/` (arm, body, head, leg, anvil, crystal) and their generated textures. |
| **Modèle** — `creator-model.png` | `model_page.gd` + `VoxelModel`: viewport-first editor with no left model list; an icon-only **Ouvrir un modèle** menu plus Nouveau/Dupliquer/Suppr./Ouvrir l'éditeur Partie actions in the document bar above the preview, minimal right inspector for properties/hierarchy/add-node, hierarchical model assembly through part slots, node transforms, preview, animation playback hook, validation; runtime `VoxelModelInstance` + shared mesh/material cache. | Models `golem` and `statue` in `starter_pack/models/`. |
| **Animation** — `creator-animation.png` | `animation_page.gd` + `VoxelAnimation`: viewport-first document bar (**Ouvrir une animation**, Nouvelle, Dupliquer, Suppr., Ouvrir l'éditeur Modèle — no left list), rigid transform clip editing (joint rotation, node translation/scale), keyframes/easing modes, timeline scrubbing/playback, articulation dope sheet under the timeline (one lane per articulation with a dot per keyframe, clickable key dots selecting the track/key, lane click scrubbing, model displayed at the selected key time with a 3D transform gizmo on the articulation/node — rotation rings, translation arrows, scale handles — whose drag edits the selected key live, editable Frame/Step grid durations, auto-computed duration, infinite scrollable timeline with horizontal key-time dragging, click-a-lane-to-create-key and full-pose snapshot action), preview, validation. | Clips `idle` and `walk` in `starter_pack/animations/`; example showcase plays them through `VoxelVisualEntity` in `main.gd`. |
| **Biomes** — `studio-biomes.png` | `VoxelCreatorSchemaPage` declarative viewport-first page (document bar **Ouvrir un biome**, no left list; generic `map` field support) registered with `VoxelStudio.register_content_page()`; `VoxelContentPack.register_content_type()` custom folder/schema/validation/build/hash/snapshot support; generic CRUD/list/preview page machinery. | `examples/mini_minecraft/mini_game_content.gd`: `biome` type schema/validation, `biome_page_spec()`, custom preview `build_biome_preview()`, seeded `meadow`/`forest`/`desert` entries, consumed by `MiniBiomePass` for generated surface voxel and tree density. |
| **Entités** — `studio-entities.png` | `VoxelVisualKit` (in the addon `runtime/visual/`): generic `entity` content type + viewport-first Studio **Entités** page (document bar **Ouvrir une entité**, no left list) + preview, pure visual entity definition (shared model, scale, free `animations` key → animation dictionary edited with the schema page `map` field), `VoxelVisualEntity` runtime (strict `play_animation(key)`, `has_animation`, `set_move_velocity` via conventional keys when present, shared cache, `_on_definition_applied` hook); no gameplay/effects in the addon. | `examples/mini_minecraft/mini_game_visuals.gd`: seeds `golem_sentinel` (stone sentinel using the golem model) and `statue_guardian`; `main.gd` spawns showcase `VoxelVisualEntity` instances in the game world. |

![Forme — face inspector and UV editor](screenshots/creator-shape-face.png)

*Forme face inspector: selected face highlighted with numbered 3D vertices (selected vertex 2 in yellow) and the 2D 0–1 UV editor with per-vertex U/V fields.*

![Forme — tube top face with hole](screenshots/creator-shape-hole.png)

*Forme hole face: the tube top ring is one face with 4 outer + 4 hole vertices (numbered 1–4 outer, 5–8 hole), 8 ear-clipped ring triangles, and a 2D UV square showing the outer and hole loops.*

`docs/screenshots/studio-content.png` is kept as the canonical "embedded content document"
alias used in the README; it currently mirrors `creator-shape.png` (same embedded layout).

## 4. Ownership summary

### Generic — `addons/voxel_framework/` (reusable, game-agnostic)

- **Data/formats**: `VoxelContentPack` format 2 (materials, shapes, collision shapes, voxels,
  parts, models, animations, custom content types), validation, hash/zip export, PNG helpers,
  reseed by version; `tools/make_starter_pack.gd` is a generator tool for the example seed
  pack, not runtime content.
- **Native rendering/collision**: C++ `VoxelShape`, `VoxelMaterial`, `VoxelCollisionShape`,
  `VoxelDefinition`, `VoxelRegistry`, occlusion mesher, material render groups, flipbook
  vertex data, greedy collision builder/cache; fixed `shaders/voxel_base.gdshader`.
- **Runtime**: `VoxelWorld` streaming/meshing/collision/tags/`raycast_voxel`,
  `VoxelLightManager`, `VoxelModel`/`VoxelModelPart`/`VoxelAnimation`/`VoxelModelInstance`,
  `VoxelVisualKit`/`VoxelVisualEntity`/`VoxelVisualPreview`, `PrefabRuntime`.
- **Authoring**: `VoxelStudio` open-files HUD, `VoxelCreator` + built-in pages (Matériaux,
  Forme, Collision, Voxel, Partie, Modèle, Animation), shared `VoxelSketchWorkspace` modeling UI, `VoxelCreatorSchemaPage`,
  `VoxelCreatorPage`, `VoxelPreviewStage`, `PrefabEditor`/`PrefabStage`/`PrefabStore`/
  `PrefabFlyCamera`, `ui_helpers.gd`/`theme.gd`.
- **Services**: `VoxelServer`/`VoxelClient`/`VoxelNetworkChannel` ENet transport + multi-world
  streaming/saves hooks, `VoxelSaveStore`, `VoxelScriptRunner`, generic `VoxelGenerator`
  pass/column interfaces + engine (no terrain algorithm), `MiniVoxelWorldGenerator` stays in
  the example.

### Custom — `examples/mini_minecraft/`, `starter_pack/`, `mods/mini_minecraft/`

- **Game shell/UI**: `main.gd`. Main menu, pause menu, HUD/hotbar/hints, session mode
  selection, Studio wiring, showcase prop placement, pack-save restart flow.
- **Sessions/network orchestration**: `MiniServerLauncher`, `main.gd` solo/host/join flows,
  `MiniRemotePlayerProxy`, `MiniServerScripts`, `MiniCutsceneDirector` (concrete
  `force_move`/`camera` actions).
- **Player/gameplay**: `player.gd` (FPS/TPS, camera, prediction/reconciliation), shared
  `MiniPlayerMotion` step, `MiniServerPlayer`/`MiniServerPlayers` authoritative bodies and
  input sanitization. No gameplay rules live in the addon.
- **World identity**: `MiniVoxelWorldGenerator` + `examples/mini_minecraft/generation/` passes
  (height rules, biomes, prefab placement, tree/rock scatter), data profile
  `mods/mini_minecraft/generation/mini_meadow.json`.
- **Content/data**: `starter_pack/` definitions (25 voxels, shapes, collision shapes, parts,
  models, animations, `starter` material) and `mods/mini_minecraft/prefabs/*`,
  `mods/mini_minecraft/scripts/*`; `MiniVoxelCampfire` (campfire atlas/definitions);
  `MiniGameContent` (biome type + page); `MiniGameVisuals` (visual entity seeds).
- **Note on content vs framework**: JSON/PNG definitions in `starter_pack/` are data owned by
  the example, but the schema, validation, editors, meshing and runtime that consume them are
  generic addon code. Replacing `starter_pack`, `mods/`, `MiniGameContent`,
  `MiniGameVisuals` and `MiniVoxelCampfire` gives another game without touching the addon.

## 5. Regenerating these screenshots

`tools/capture.gd` supports editor pages (`--page`/`--item`/`--preview-env`), game views
(`--menu`, `--player`/`--yaw`/`--pitch`/`--tps`, `--pause`, `--no-toast`, free
`--camera`/`--look` + `--no-hud`, `--dim-light`) and prefab Studio documents (`--prefab`,
`--prefab-demo`, `--inventory`, `--marker-dialog`). Run with a windowed Forward+ display
(Xvfb works headless):

```bash
# Editor pages
godot --path . -s tools/capture.gd -- --out docs/screenshots/creator-material.png --page material --item campfire --preview-env neutral
godot --path . -s tools/capture.gd -- --out docs/screenshots/creator-shape.png --page shape --item campfire_render
godot --path . -s tools/capture.gd -- --out docs/screenshots/creator-collision.png --page collision_shape --item campfire_collision
godot --path . -s tools/capture.gd -- --out docs/screenshots/creator-voxel.png --page voxel --item campfire
godot --path . -s tools/capture.gd -- --out docs/screenshots/creator-part.png --page part --item arm
godot --path . -s tools/capture.gd -- --out docs/screenshots/creator-model.png --page model --item golem
godot --path . -s tools/capture.gd -- --out docs/screenshots/creator-animation.png --page animation --item walk
godot --path . -s tools/capture.gd -- --out docs/screenshots/studio-biomes.png --page biomes --item desert
godot --path . -s tools/capture.gd -- --out docs/screenshots/studio-entities.png --page entities --item golem_sentinel

# Studio prefab documents
godot --path . -s tools/capture.gd -- --out docs/screenshots/studio-prefab.png --prefab --prefab-demo
godot --path . -s tools/capture.gd -- --out docs/screenshots/studio-inventory.png --prefab --prefab-demo --inventory
godot --path . -s tools/capture.gd -- --out docs/screenshots/studio-marker.png --prefab --prefab-demo --marker-dialog

# Game & menus
godot --path . -s tools/capture.gd -- --out docs/screenshots/main-menu.png --menu
godot --path . -s tools/capture.gd -- --out docs/screenshots/game.png --no-toast
godot --path . -s tools/capture.gd -- --out docs/screenshots/tps-view.png --tps
godot --path . -s tools/capture.gd -- --out docs/screenshots/pause-menu.png --pause
godot --path . -s tools/capture.gd -- --out docs/screenshots/room-overview.png --camera 15,25.05,26 --look 0,12,8 --no-hud
godot --path . -s tools/capture.gd -- --out docs/screenshots/physics-course.png --camera 17.5,21.05,26 --look 8,11,18 --no-hud
godot --path . -s tools/capture.gd -- --out docs/screenshots/game-campfire.png --camera "-5.6,12.7,12.3" --look "-4.5,11.45,15.5" --no-hud
godot --path . -s tools/capture.gd -- --out docs/screenshots/game-campfire-night.png --camera "-5.6,12.7,12.3" --look "-4.5,11.45,15.5" --no-hud --dim-light
```
