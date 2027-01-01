# Godot Voxel Framework

**v0.51.0 — generic voxel framework (addon) + separate example game layer: voxel vertical slice (per-voxel material atlases + fixed base voxel shader, slot flipbook tiles, one chunk mesh with one surface per material render group, render/collision shape split with geometry-only collision shapes + greedy collision cache, free voxel tags + callable raycast filter, pooled realistic lights), generic visual catalogue (shapes, voxels, parts/models/animations, pure visual entities with a 3D Studio page, alpha_blend materials), pure streaming/meshing `VoxelWorld` with an external chunk source (no built-in terrain generator), example biomes driving generated terrain surfaces and tree density, generic pass/column-pass interfaces + pipeline engine (column cache, prefab buffer/markers, threaded execution) with **no built-in generation algorithm** (Perlin, data profiles, terrain rules, caves/ores/scatter live in the example/game layer) + native C++ pass interface header, server-only `mods/` data (prefabs/generation) vs distributed player pack, authoritative ENet transport (`VoxelServer`/`VoxelClient`, multi-world hosting/switching, per-player streaming, optional server-authoritative player states; solo/host/dedicated/menu orchestration stays in the example game layer), server-simulated FPS/TPS movement with client prediction/reconciliation in the example, generic data-only server script/timeline runner (`VoxelScriptRunner`, replicated to all clients; concrete actions like forced movement/cutscene camera live in the example), multi-world data-only saves + world selection, shared prefab runtime, occlusion mesher and in-game Voxel Studio. Visual effects were removed pending a dedicated redesign (see docs/VISUAL_CONTENT.md).**
This repository separates **the framework from the game**:

- **`addons/voxel_framework/`** — the reusable framework: data-only content packs, visual
  catalogue, mesher/world/streaming, pass generator, authoritative network transport
  (`VoxelServer`/`VoxelClient`), saves, Voxel Studio and open base classes for game modules. It
  does not define session modes (solo/host/dedicated/join), menus or process launchers and
  imports nothing from the example game.
- **`examples/mini_minecraft/`** — a small Minecraft-like **example game built from the
  framework** (menu, solo/host/join, saves, FPS/TPS player, prefab spawn room/course, prefab
  trees/rocks via a Perlin + prefab generator pipeline, example pure visual entities). Copy it
  as a template; Erelia/Vaylora will be separate projects using the same addon and shared
  data-only packs.

A Godot 4.8 addon built on a C++23 GDExtension (`godot-cpp` 10.0.1-stable) plus runtime GDScript.
Visual content is declared **before gameplay**, as data-only JSON + PNG in the pack: materials
(atlas PNG + tile grid + render params), render shapes, geometry-only collision shapes, voxels
(one material, slot tile/flipbook config, free tags, optional light profile), free-form parts
(arms, legs, weapons...), models assembled through slots, rigid animations and pure visual
entities (shared model + scale + free key → animation dictionary; no gameplay, no attached effects). The **ready-made in-game Voxel Studio** edits all of it with an open-files
bar, 3D previews and prefab documents (empty 1×1 grid at `y=0`, creative fly, inventory +
shortcut bar, oriented blocks, tagged markers). Visual effects are **not part of the framework
right now**; the intended future design (static/mobile effects, child effects, texture
flipbooks, shaders) is documented in **[docs/VISUAL_CONTENT.md](docs/VISUAL_CONTENT.md)** for
when we revisit them. The same guide covers adding shapes, arms, enemies and animations, and
where Erelia/Vaylora gameplay plugs in.

**Project-skeleton main menu** — Solo (hidden local dedicated server + ENet client), player-hosted / join multiplayer, and data-only save slots. All 20 validated screens plus the generic-framework vs custom-example ownership table are in **[docs/MINI_MINECRAFT_SCREENS.md](docs/MINI_MINECRAFT_SCREENS.md)**:

![Project-skeleton main menu](docs/screenshots/main-menu.png)

![All validated Mini Minecraft screens](docs/screenshots/screens-overview.png)

**Pause menu** — Studio, host/join, authoritative save/load, main menu:

![Pause menu](docs/screenshots/pause-menu.png)

**Generic visual entity catalogue in Voxel Studio** — data-only pure visual entities (shared model + scale + key → animation dictionary), with a live 3D preview:

![Studio visual entities](docs/screenshots/studio-entities.png)

![Game demo — spawn facing the spawn-room prefab](docs/screenshots/game.png)

**Campfire voxel demo** — example-layer `MiniVoxelCampfire` (wooden slab + crossed animated flame quads + slab-only collision + pooled omni light):

| Daylight | Dimmed lighting (pooled fire light) |
| --- | --- |
| ![Campfire in game — day](docs/screenshots/game-campfire.png) | ![Campfire in game — night](docs/screenshots/game-campfire-night.png) |

**Physics playground & TPS view** — walls, murets, stairs, slope ramp, jump and fall course east of the hall, with FPS/TPS toggle:

| Physics course | Third-person view |
| --- | --- |
| ![Physics course](docs/screenshots/physics-course.png) | ![TPS view](docs/screenshots/tps-view.png) |

**Voxel Studio — open-files HUD**: top bar with the content pack tab and prefab tabs, embedded content editor pages and prefab documents (no console, just editors):

| Prefab document in Voxel Studio | Creative inventory |
| --- | --- |
| ![Studio prefab document](docs/screenshots/studio-prefab.png) | ![Creative inventory](docs/screenshots/studio-inventory.png) |

| Marker dialog (tag + hidden text) | Content document (embedded Voxel Creator) |
| --- | --- |
| ![Marker dialog](docs/screenshots/studio-marker.png) | ![Studio content document](docs/screenshots/studio-content.png) |

**Spawn room prefab** — open-air hall, inverted-slab mezzanine + slope ramp, grand staircase, covered corridor and raised small room:

![Predefined room overview](docs/screenshots/room-overview.png)

| Creator — Modèle | Creator — Partie |
| --- | --- |
| ![Model page](docs/screenshots/creator-model.png) | ![Part page](docs/screenshots/creator-part.png) |

| Creator — Matériaux | Creator — Collision |
| --- | --- |
| ![Materials page](docs/screenshots/creator-material.png) | ![Collision page](docs/screenshots/creator-collision.png) |

| Creator — Forme | Creator — Voxel |
| --- | --- |
| ![Shape page](docs/screenshots/creator-shape.png) | ![Voxel page](docs/screenshots/creator-voxel.png) |

![Animation page](docs/screenshots/creator-animation.png)

## Run the example game

Requirements: Godot **4.8** (Forward+). The compiled Linux editor library is checked in under
`addons/voxel_framework/bin/`; rebuild it with `scripts/build.sh` after touching C++.
`project.godot` at the repo root runs the example game (`examples/mini_minecraft/`), while the
framework lives entirely in `addons/voxel_framework/`. To integrate the framework into your own
Godot project, copy `addons/voxel_framework/` into its `addons/` folder (and keep
`examples/mini_minecraft/` as the session/menu template).

```bash
godot --path .            # opens the example game's main menu (Solo / Multiplayer / Save slots)
godot --path . -- --solo  # skip menu: hidden local dedicated server + ENet client
godot --path . -- --host 7777   # player-hosted (listen) server
godot --path . -- --join 127.0.0.1:7777
godot --headless --path . -- --voxel-server --port 7777   # dedicated program
```

The repository is designed to be **cloned**: keep the generic `addons/voxel_framework/`,
replace/extend `examples/mini_minecraft/`, `starter_pack/` and your content. See
[docs/PROJECT_SKELETON.md](docs/PROJECT_SKELETON.md) and
[docs/VISUAL_CONTENT.md](docs/VISUAL_CONTENT.md).

- **ZQSD / WASD** (physical) + mouse — move, look; **Space** jump; **Shift** sprint.
- **Left click / right click** — break / place the selected voxel.
- **1–0** — select a voxel in the 10-slot hotbar.
- **R** — rotate the voxel about to be placed (0°, 90°, 180°, 270°).
- **F** — flip the voxel vertically (stairs, slopes, slabs…).
- **V** — toggle **FPS / TPS** (third person uses a `SpringArm3D` camera with wall collision; mouse wheel zooms).
- **F7** — open the **Voxel Studio** on the content pack (also in the pause menu).
- **F8** — open the **Voxel Studio** directly on a new prefab document (also in the pause menu).
- **Esc** — pause menu (Resume, Studio, host/join, save/load slot, main menu, quit).

A flat spawn plateau is sculpted by the Perlin height pass (`flat_regions`): the spawn room prefab stands in the middle,
and the **physics test course** prefab sits east of the hall (paved connector at `z=28`): successive rows
of a 0.5 slab curb (stepped over), a 0.75 stone muret (blocks walking, jumpable), a 1-block
planks step (jump required), a 2-high stone wall with a 2-wide doorway, then a 4-block platform
reached by 2-wide stone stairs or a 2-wide stone slope ramp, guarded by murets (and an open drop
lane to test falling/landing); further north a 3-high thin-wall enclosure with brick/ore corner
pillars, two doorways with lintels and an interior partition forms an S-shaped path.

Games extend the content creator without touching the addon: register **custom content types**
in the pack (JSON folder, validator, optional builder, hash/zip/snapshot support) and add
**custom creator pages** — either a declarative `VoxelCreatorSchemaPage` generated from field
descriptors or a full `VoxelCreatorPage` subclass — through `VoxelCreator.register_page()` /
`VoxelStudio.register_content_page()`. The demo registers a data-only **Biomes** page in
[`examples/mini_minecraft/mini_game_content.gd`](examples/mini_minecraft/mini_game_content.gd). Full guide:
[docs/EXTENDING_CONTENT.md](docs/EXTENDING_CONTENT.md).

**Server-side scripts** run data-only timelines on the authoritative server with game-registered
actions and replicate their steps to every client through `VoxelScriptRunner` (`voxel_script`
payloads): the example ships `mods/mini_minecraft/scripts/` (`spawn_cutscene.json`,
`forced_walk.json`), `MiniServerScripts` (`force_move`, `camera`), server-side forced player
paths in `MiniServerPlayers` and the client/host `MiniCutsceneDirector` (camera shots +
control lock). See [docs/SCRIPTS.md](docs/SCRIPTS.md).

Under the hood the world uses a **Sparkle-style occlusion mesher** (exact partial-face clipping,
orientations, inner shells, neighbour-chunk occlusion, persistent template/cache reuse, one
mesh per chunk with one surface per material render group, per-vertex flipbook data consumed
by the fixed base voxel shader), **greedy per-chunk collision** (`BoxShape3D` merged boxes +
`ConcavePolygonShape3D` coplanar faces with a signature cache) and a **multi-observer streamer**
(chunks streamed around the local player *and* networked players, with priorities and a remote
chunk source for clients). `VoxelLightManager` pools voxel `light` profiles into
`OmniLight3D`/`SpotLight3D` nodes (defaults 32 lights / 4 shadows / 64 m culling, deterministic
flicker). See [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md) and
[docs/VOXELS_AND_MODELS.md](docs/VOXELS_AND_MODELS.md).

The bundled starter pack (format 2, v2.0.0) is copied to `user://pack` on first launch. The content
document edits that copy; saving reloads the content **and restarts the authoritative server**
(fresh hidden local server for Solo, or rebuilds the generated world in a player-hosted session)
before the client reconnects. When the bundled starter pack version is newer than the working
copy, it replaces `user://pack` so new default shapes reach existing players. Delete
`user://pack` (and incompatible saves) to restore the bundled starter content.

## Framework vs example game

```text
addons/voxel_framework/        THE FRAMEWORK (library, zero game rules, no imports from examples/)
  src/                         C++ GDExtension: CSG render/collision shapes, materials, occlusion mesher, greedy collision, volumes, models, animations, streaming world
  shaders/voxel_base.gdshader  fixed addon base voxel shader (atlas, flipbook UV substitution, alpha, emission)
  shaders/grid_overlay.gdshader depth-masked editor ground-grid overlay (never draws across opaque model geometry)
  runtime/content_pack.gd      data-only pack (JSON + PNG), deterministic SHA-256, zip, custom content types
  runtime/creator/             VoxelCreator (seven built-in pages: Matériaux, Forme, Collision, Voxel, Partie, Modèle, Animation) + open VoxelCreatorPage / VoxelCreatorSchemaPage API
  runtime/lights/              VoxelLightManager: pooled OmniLight3D/SpotLight3D from voxel light profiles
  runtime/studio/              VoxelStudio open-files HUD: content document + prefab tabs
  runtime/prefab/              PrefabStore/Editor/Stage/FlyCamera + PrefabRuntime (blocks + markers)
  runtime/visual/              generic visual entity catalogue: entity content type/page, VoxelVisualEntity, VoxelVisualPreview
  runtime/generator/           generic VoxelGenerator engine + pass/column interfaces + VoxelPrefabBuffer (no concrete passes)
  runtime/scripting/           VoxelScriptRunner: data-only server timelines, game-registered actions, voxel_script replication
  runtime/net/                 VoxelNetworkChannel, VoxelServer, VoxelClient (transport only, no session modes)
  runtime/save/                VoxelSaveStore JSON slots + journal capture/restore

examples/mini_minecraft/       EXAMPLE GAME LAYER (consumer, template to copy)
  main.gd / main.tscn          menu, solo/host/join/dedicated session orchestration, HUD, pause, saves
  mini_server_launcher.gd      example session helper: hidden `--voxel-server` subprocess launcher for solo
  mini_remote_player_proxy.gd  example remote-player avatar driven by replicated player state
  mini_player_motion.gd        shared input -> CharacterBody3D movement step (prediction + server bodies)
  mini_server_players.gd       example server-side player simulation (input validation, 20 Hz state push, forced paths)
  mini_server_scripts.gd       example server script wrapper: loads mods scripts, registers force_move/camera
  mini_cutscene_director.gd    example client/host visual handler: camera shots + control lock from voxel_script payloads
  mini_world_generator.gd      game pass pipeline (height + pack biomes + spawn prefabs at origin + biome-density trees/rocks)
  generation/                  game-layer passes (MiniGenerationData, MiniDataTerrainPass, MiniBiomePass, prefab/cave/ore/replace passes)
  mini_game_visuals.gd         game-seeded pure visual entities (golem sentinel, statue guardian)
  mini_game_content.gd         game custom content type + page example (`biome` / Biomes, used by generation)
  player.gd                    demo FPS/TPS controller (prefabs live in server-only mods/mini_minecraft/prefabs/)
mods/mini_minecraft/          SERVER-ONLY data (never sent to clients, outside pack hash): prefabs/ + generation/ + scripts/
```

### Generic visual entity catalogue (declared once, reused by every game)

`VoxelVisualKit.install(pack, studio)` adds a game-agnostic content type and its Studio page
with a live 3D preview:

- **`entity`** (`entities/*.json`) — a pure visual entity: shared model, scale, free
  key → animation dictionary (`animations`, e.g. `{"idle": "idle", "attack": "walk"}`), and
  walk/run thresholds. **No gameplay stats/AI/loot and no attached effect.** Runtime:
  `VoxelVisualEntity` (`setup_from_snapshot`, `play_animation(key)`, `has_animation(key)`,
  `get_animation_id(key)`, `set_move_velocity`, `animation_changed`, `_on_definition_applied`
  hook for gameplay subclasses). Missing keys log a strict engine error and return false.

Example game seeds (`examples/mini_minecraft/mini_game_visuals.gd`): `golem_sentinel` and
`statue_guardian` — pure visuals using the shared golem/statue models. The framework ships no
visual definitions itself: Erelia/Vaylora/your game decides what to declare/seed.

**Visual effects are removed for now.** The previous `effect` type/Studio page/runtime and the
pre-attached "aura" are gone from the framework, example, snapshots and tests; entities are
pure visuals. [docs/VISUAL_CONTENT.md](docs/VISUAL_CONTENT.md#visual-effects--removed-for-now-future-design-notes)
keeps design notes for a future dedicated effects system: static vs mobile effects, effects
spawning smaller child effects (fireworks, arrow fire trails), texture flipbooks/UV animation
and data-configured shaders (packs stay data-only). Effects will be played explicitly by game
code when they return — never auto-attached to entities.

### Open classes for game business logic

| Framework base / hook | Game module use |
| --- | --- |
| `VoxelGenerationPass` / `VoxelCallablePass` / `VoxelGenerator` | Add deterministic world passes (spawns, roads, strata, dungeons...) without touching the framework. |
| `VoxelVisualEntity` subclass | Attach gameplay (AI, health, feat board, equipment) around a data-defined visual entity. |
| Future effect system (design notes) | Explicitly play static/mobile effects, child effects, texture/shader-driven effects from game code; see [VISUAL_CONTENT.md](VISUAL_CONTENT.md#visual-effects--removed-for-now-future-design-notes). Not implemented today. |
| `VoxelContentPack.register_content_type` + `VoxelCreatorSchemaPage` / `VoxelCreatorPage` | Declare game data types (`monster`, `feat`, `equipment`, `biome`...) with Studio CRUD/validation/previews. |
| `VoxelServer` hooks (`edit_validator`, `event_policy`, `message_received`, peer/state signals) + client events/messages | Replicate game actions (feat board, equipment, interactions) over the generic authoritative session. |
| `VoxelSaveStore` + save `meta` | Save the authoritative world/journal; game modules persist their own business state. |
| Example `main.gd` dedicated branch | Copy the `--voxel-server` contract so solo/dedicated keep working in your project. |

Full guide with Erelia (equipment) and Vaylora (monsters + feat board) integration sketches:
**[docs/VISUAL_CONTENT.md](docs/VISUAL_CONTENT.md)**.

## New in 0.9.0 — generic worlds, multiplayer, saves, skeleton

- **Generic pass-based generator** (`VoxelGenerator`, `VoxelGenerationPass`, `VoxelGenerationContext`, `VoxelGenerationColumn`): interfaces + engine only — ordered passes, optional per-column pass interface (`provides_columns`/`populate_column`), bounded column cache, `VoxelPrefabBuffer`, marker registry, callable passes and `WorkerThreadPool` threading (`worker_threads`). Header-only native C++ pass contract `src/world/voxel_generation_pass.hpp`. Everything concrete (Perlin/noise, data-only profiles/rules, caves, ores, replace, prefab placement/scatter policies) lives in the game layer: the example implements them under `examples/mini_minecraft/generation/` (`MiniGenerationData`, `MiniDataTerrainPass`, `MiniPrefabPlacementPass`, `MiniPrefabScatterPass`, ...). `attach(world)` answers the world's external `chunk_requested` / `supply_chunk_volume` stream. Guide: [docs/GENERATION.md](docs/GENERATION.md).
- **Authoritative ENet transport** (`runtime/net/`): `VoxelNetworkChannel` fixed-path RPC
  relay, `VoxelServer`, `VoxelClient`. Session modes are composed by the example game layer
  (`examples/mini_minecraft/`): `MiniServerLauncher` + `main.gd` implement Solo as a hidden
  `--voxel-server` child process on `127.0.0.1`, player-hosted listen server (`--host` / menu
  *Héberger*), dedicated headless program (`--voxel-server --port`) and remote client
  (`--join`). Pack SHA-256 handshake
  (mismatch rejected with `server_hash`), per-player chunk request queues/throttle, streaming
  around own + remote players, edit intents/journal/revision broadcast with replay on chunk
  reload, player states, events, custom messages, game-ready. Guide:
  [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md).
- **Saves** (`VoxelSaveStore`, `user://saves/*.json`): authoritative JSON slots (world config,
  primary player, edit journal, structure flag/meta); client save requests via
  dedicated/host server, `--load-save slot` loads before world creation and replays edits on
  chunk load; main menu and pause menu save/load controls.
- **Cloneable skeleton**: main menu with Solo, Host, Join, Load save slots and Quit; CLI flags
  `--solo`, `--host`, `--join`, `--load-save`, `--voxel-server`; pause menu returns to main
  menu. Guide: [docs/PROJECT_SKELETON.md](docs/PROJECT_SKELETON.md).

## What works

### Voxel Studio (F7 / F8)

`VoxelStudio` is the reusable in-game editor suite (`addons/voxel_framework/runtime/studio/`).
Full guide: [docs/STUDIO.md](docs/STUDIO.md).

**Game integration — one open call:**

```gdscript
var studio := VoxelStudio.new()
add_child(studio)
studio.setup(pack, snapshot)                 # working pack + C++ snapshot
studio.pack_saved.connect(_reload_content)   # optional: host reloads world/registry
studio.opened.connect(func(): player.set_playing(false))
studio.closed.connect(func(): _enter_playing())
studio.open_studio()                         # <- wire this function to your key / menu
```

The studio renders its prefab stages in an isolated world offset with its own sun, camera
environment, render layer, mouse capture and camera restore; the host does not need to hide its
world. Helpers: `open_studio(prefab_name)`, `new_prefab_document(name)`,
`open_prefab_document(name)`, `close_studio()`, `on_pack_reloaded(pack, snapshot)`,
`get_pack_editor()`, `get_active_prefab_editor()`, `get_open_documents()`.

- **Open-files bar (dedicated top HUD)** — one tab per open document: the **content pack**
  (`Contenu · <pack>`) and any number of **prefab** tabs (`Prefab · <nom>`, `●` when dirty, `×`
  to close with save/discard/cancel confirmation), **+ Prefab** for a new empty document, and
  **Fermer (Échap)**. Tabs keep their own stage/camera/hotbar/markers; reopening the studio
  restores open tabs and the last active document.
- **Content document** — embedded `VoxelCreator` with the seven pages **Matériaux**, **Forme**
  (render shape), **Collision** (separate geometry-only editor), **Voxel**, **Partie**,
  **Modèle**, **Animation**, validation status and pack save (`pack_saved`).
- **Prefab document** (`PrefabEditor`, one per tab):
  - empty stage showing only a dark plane and a **1×1 grid at `y=0`** (48×48 cells, blocks in
    cells `y=0..47`), rendered with batched `MultiMesh`es; no terrain, no streaming, no console;
  - **creative fly camera** — ZQSD/WASD horizontal flight, Space up, Shift down, Ctrl fast, Alt
    slow; `Tab` toggles the UI cursor for panels/buttons;
  - **blocks** — right click places, left click breaks, `R` rotates 0/90/180/270°, `T` flips
    vertically, translucent ghost preview of the oriented shape (voxel meshes use their
    material's fixed-shader material);
  - **creative inventory + shortcut bar** (`E`) — every pack voxel with material atlas icon
    (slot `top`/`side` preferred), name, render shape, material and ID; 9-slot shortcut bar
    (`1`–`9`, mouse wheel) assigned by clicking inventory items,
    clear-slot action;
  - **tagged ghost markers** (`M` mode) — placed on the grid or block faces (right click),
    edited or deleted in a dialog (left click near a marker or in the list): free tag with
    suggestion chips (`anchor`, `connection`, `spawnA`, `ChestA`) and a hidden text note. In
    the editor they are colored gizmos + billboard labels; in game they are pure metadata,
    never rendered to the player. A marker tagged `anchor` is the **placement anchor**: its
    containing cell (`floor(position)`) is aligned to the target cell when the prefab is
    inserted (`PrefabRuntime`, `VoxelPrefabBuffer`, `MiniPrefabPlacementPass`,
    `MiniPrefabScatterPass`), with rotation applied;
  - **data-only prefabs** — saved as JSON under `user://prefabs/<id>.json` (blocks sorted with
    orientation + markers with tag/text/position), listed in the left panel; clicking a saved
    prefab opens its tab (or activates it if already open). No console: just editors.

### Content types (data-only pack)

| Type | Description |
| --- | --- |
| **Shape** | Planar simple polygon shapes (convex or concave faces, concave N-gons ear-clipped for preview/CSG/meshing) edited with the shared SketchUp-style workspace (**Crayon** places edge strokes on any face or y=0 ground (click-by-click chain; each added stroke checks for a new closed coplanar face, strokes cutting an existing sketch face split it in two, endpoint/edge snapping, double-click/Enter ends the chain; click a stroke in Sélection to open the **stroke inspector** with editable endpoints, per-point locks, length and angle — +X→+Z on ground or +Y→+Z fallback on a vertical YZ plane — plus delete/Suppr), **Rectangle (R)** draws two opposite corners, **Cercle (C)** places a center then drags/clicks the diameter — 32 points by default, configurable 3–64 for future circles in the page settings panel — **Pousser/Tirer** extrudes/carves live inside the unit cube (on a sketch face it extrudes the face and removes the old strokes to keep only the solid volume; a negative extrusion collapsing the volume back to its origin plane restores sketch segments in reverse direction), grid snap) with an always-visible hierarchical ground grid (thin step lines, medium 0.1 lines, bold 0/0.5/1 lines, default 0.05 step, 0.2 overflow outside the 1×1×1 cube, adjustable step/overflow/visibility in the settings panel with a 2D visual preview) plus click a face in Sélection mode to highlight/select it (outline + numbered 3D vertex labels) and open a **face inspector** (name + slot + 2D 0–1 UV editor with draggable numbered points, triangulation edges matching the mesher and U/V fields per vertex; slot renames sync referencing voxels; a drag is one undo step; through-holes/tubes via Pousser/Tirer depth -1 merge the top/bottom rings into single **faces with holes** (outer loop + hole loops, numbered vertices, 2D UV editor with hole loops and ear-clipped triangulation, mesher hole support) plus editable inner walls, with depth-tested 3D labels so hidden inner faces do not bleed through outer walls; Pousser/Tirer itself is hole-aware (pushing a hole face previews/commits a ring prism via `push_pull_profile_with_holes`, preserving the opening), Escape deselects and shows general shape info with a clickable face list; the inspector hides while Crayon/Pousser/Tirer are active; direct keyboard shortcuts (Espace/L/P, Échap, Ctrl+Z/Ctrl+Shift+Z); legacy face extrude/profile, hole/box/prism helpers and hidden legacy form controls are removed from both UI and API. Ships with Sparkle-compatible default `slab`, `slope` and `stairs` shapes plus CSG extras: `wall` (1×1×0.25 panel), `muret` (0.75-high low wall with cap), `post`, `window`, `bracket`. |
| **Voxel** | `VoxelDefinition` = shape + per-slot atlas sprites + fallback colour, with a unique registry ID. |
| **Part** | Free modeling with the same shared SketchUp-style workspace as Forme/Collision: **Crayon** places edge strokes on any visible face or on the y=0 ground plane (edge chains, automatic planar-face detection, face splitting by cutting strokes, consumed strokes after extrusion, Delete/Suppr removes strokes; no form required), **Rectangle**/**Cercle** draw parametric profiles on faces or y=0 (circle point count configurable in the page settings), then **Pousser/Tirer** extrudes live along the face normal (positive = add, negative = carve) with click-to-commit and numeric depth (always-visible hierarchical ground grid with adjustable step/overflow/visibility); plus shared Undo/Redo toolbar buttons + shortcuts, articulation slots, baked mesh with automatic variable-size UV atlas (each face receives a texture rect proportional to its physical dimensions; **Pixels / unité** setting, default 64 px/u, in the Partie page) and a generated PNG texture (512×512 by default, growing if needed to preserve the requested pixel density) that can be repainted externally and reloaded. |
| **Model** | Hierarchy of part instances attached through named articulation slots. |
| **Animation** | Sparkle-style clips: rotation at a joint `(parent node, slot)`, translation and scale of nodes, keyframes with linear/quadratic/cubic/logarithmic/step interpolation, duration and loop. No vertex deformation, no remeshing during playback. |

### Extensible content & creator pages

- **Custom content types** (`VoxelContentPack`): `register_content_type({id, folder, label,
  plural, validate, build})`, generic CRUD/validation/build helpers (`create_content`,
  `duplicate_content`, `delete_content`, `set_content_def`, `validate_content_type`,
  `validate_content_entry`, `build_content`), live definition dictionaries, `snapshot["custom"]`,
  automatic inclusion in SHA-256 content hash and zip export, generic `read_json_file` /
  `write_json_file` / `write_png_file` helpers. Built-ins (`shape`, `voxel`, `part`, `model`,
  `animation`) share the same generic API.
- **Custom creator pages** (`VoxelCreator` / `VoxelStudio`): `register_page(spec)` /
  `unregister_page(id)` and `studio.register_content_page(spec)` /
  `unregister_content_page(id)` add script or factory pages to the content document (before
  or after setup), with ordering, `group`/`group_title`/`group_order` metadata, config,
  dirty/validation/save integration and lifecycle (`VoxelCreatorPage`: `configure`,
  `prepare_pack`, `_build_page`, `refresh`, `on_shown`/`on_hidden`, `notify_changed`,
  `make_standard_layout`). Pages are shown in a compact **grouped navigation bar**
  (single-page group = direct button, multi-page group = radio-checked menu, active page
  title next to it); built-ins + visual entities share the **Visuels** group, custom pages
  default to **Jeu**.
- **Declarative schema page** (`VoxelCreatorSchemaPage`): generate a complete list/CRUD/form
  page from field descriptors (`string`, `text`, `int`, `float`, `bool`, `color`, `vec3`,
  `option`, `content_ref`), validators, auto-registered content type, optional preview
  callable, selection/data signals and live error display.
- **Demo example**: `examples/mini_minecraft/mini_game_content.gd` registers a data-only `biome` type (3 seeded
  biomes) and its `Biomes` page (fields, validator, preview) in the studio. The example
  generator consumes these biomes through `MiniBiomePass` (climate selection -> surface voxel
  and tree density), so editing a biome and saving the pack changes the generated world.
- Guide: [docs/EXTENDING_CONTENT.md](docs/EXTENDING_CONTENT.md).

### Shared foundation for Erelia & Vaylora

- **Prefab runtime** (`PrefabRuntime`): load saved prefabs by id/name, rotate blocks and
  markers by quarter turns (same Y-turn convention as voxel shapes, block orientation
  composition including vertical flip), compute world edits/markers/bounds, query markers by
  tag (`find_markers`/`find_marker`) and apply blocks to a loaded `VoxelWorld`
  (`apply_to_world`, with `applied`/`missing` reporting for unloaded chunks).
- **Shared models** (`VoxelModelInstance`): `setup_from_snapshot(snapshot, model_id, cache)`
  spawns models directly from the shared content snapshot; the optional cache now shares both
  baked meshes and materials (`@material:<part_id>`) between every instance using it, so both
  games reuse the same models/materials efficiently.
- **External chunk source only** (`VoxelWorld`): the C++ world no longer embeds a terrain
  generator or `terrain_profile`; it streams, meshes, collides and edits volumes. Wanted chunks
  are requested through `chunk_requested(coord)` and supplied by a `VoxelGenerator` pass
  pipeline, a network server/client or game code via `supply_chunk_volume(coord, ids,
  orientations)`. All terrain/noise/rules/prefabs live in the game layer
  ([docs/GENERATION.md](docs/GENERATION.md)).
- **Audit guide**: [docs/COMMON_FOUNDATION.md](docs/COMMON_FOUNDATION.md) — status matrix,
  how to share packs/models/prefabs between both games, what stays game-specific and the
  remaining common gaps (pack distribution/update, gameplay data layer, public C++ pass plugin ABI).

![Custom Biomes page in Voxel Studio](docs/screenshots/studio-biomes.png)

### Runtime

- **3D chunked voxel world** (`VoxelWorld`): 16³ chunks (configurable 8–32, negative-Y
  chunks supported), pure streaming/meshing/edits container with **no built-in terrain
  generation** (chunks come from the external `chunk_requested` / `supply_chunk_volume`
  source), meshing/remesh worker pool (1–4 threads, default 2), **occlusion-aware meshing**
  ported from Sparkle's principle — boundary vs inner-shell classification, exact 2D clipping
  against neighbour boundary polygons (all 8 orientations: 4 horizontal turns + vertical flip),
  full-face/cube shortcuts, isolated-cell fast path, neighbour-chunk occlusion, alpha_blend
  surfaces and occlusion rules, per-vertex flipbook data, persistent per-worker templates and a
  thread-safe occlusion cache; one multi-surface `MeshInstance3D` per chunk (node reused on
  remesh) with surfaces grouped by material render parameters, fixed base voxel shader;
  supplied chunks are meshed and collision-built asynchronously on the worker pool when
  `worker_threads > 1`; collision built only from geometry-only collision shapes with greedy
  `BoxShape3D` (shared size-cached resources) + `ConcavePolygonShape3D` merging, fast
  collision-only signature cache and cached per-chunk boundary masks; DDA voxel raycast with optional callable filter and
  `get_voxel_tags`/`has_voxel_tag`; oriented voxel placement (`set_voxel_oriented`), batch edits
  (`apply_voxel_edits`) remeshing only touched/affected neighbour chunks, content reload.
- **Per-player streaming + real multiplayer**: local observer (can be disabled on dedicated
  servers with `local_observer_enabled`) + extra observers around every networked player
  (`set_stream_observer`, node targets, per-observer radius/priority, hysteresis,
  `get_observer_chunks`, `get_wanted_chunks`); every world streams from an external chunk
  source (`chunk_requested`, `export_chunk_volume`, `supply_chunk_volume`) and emits
  `edits_applied(edits)`; ENet server/client/launcher and save journal — see
  [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md).
- **Pass-based generator** (`runtime/generator/`): framework interfaces/engine only —
  `VoxelGenerator`, `VoxelGenerationContext`, `VoxelGenerationPass` (with
  `provides_height`/`sample_height` and optional column pass), `VoxelCallablePass`,
  `VoxelPrefabBuffer` (prefabs larger than a chunk split into chunk buckets; spilled/lazy
  buckets + bounded caches for very large prefabs), generated markers and
  `WorkerThreadPool` threaded chunk generation (`worker_threads`, mutex-protected
  column/prefab/marker state), attached as the external chunk source of the server world.
  All concrete passes live in the game layer: `examples/mini_minecraft/generation/`
  (`MiniDataTerrainPass`, `MiniBiomePass`, `MiniNoiseTerrainPass`, prefab placement/scatter,
  caves/ore/replace) and the demo `examples/mini_minecraft/mini_world_generator.gd` (data-only
  height/climate profile + pack `biome` selection + plain prefabs at origin + biome-density
  prefab trees/rocks, loaded from server-only `mods/`). See [docs/GENERATION.md](docs/GENERATION.md).
- **Save slots** (`runtime/save/voxel_save_store.gd`): JSON capture/read/list/delete of
  authoritative worlds (config, player, journal, metadata), compatible with `VoxelServer`
  journal export/import and hidden-server `--load-save`. Multi-world saves capture every
  registered world (`worlds: {world_id: {config, spawn, edits, revision, game_ready,
  game_ready_meta, meta}}`), `default_world_id`/`active_world_id`; helpers
  `get_world_ids/config/edits/meta/spawn`, `get_world_summaries`, `select_world`,
  `restore_world_into_server`, `restore_all_worlds_into_server`; legacy single-world saves
  normalize transparently.
- **Spawn room prefab** (`mods/mini_minecraft/prefabs/spawn_room.json`, inserted at world origin by the generator's `spawn_prefabs` pass; its `spawn` marker defines player spawn): laid out near spawn on the plateau — a
  large open-air hall (no ceiling, brick walls with windows: 6 high on the sides, tall north
  wall for the upper door), a west mezzanine made of upside-down `slab_planks` with low slab
  curbs and support posts, reached by a 2-wide `slope_planks` ramp; a 4-wide grand staircase of
  `stairs_planks` climbing to a landing and door at the top; a covered brick corridor (with side
  windows) leading to a smaller raised, covered room.
- **Physics course** (`mods/mini_minecraft/prefabs/physics_course.json`, placed by the same
  prefab placement pass): east of the hall; showcases collisions on thin walls, 2-high walls with doorway, 0.5 slab step-up,
  0.75 muret blocking/jumping, 1-block step jump, stone stairs and slope ramp to a guarded
  platform and a 4-block drop.
- **Player** (`examples/mini_minecraft/player.gd`): first-person or third-person (`V`) — capsule controller with
  0.5-block stair step-up, 52° slope walkability, jump, sprint, procedural avatar body visible
  in TPS, `SpringArm3D` camera with sphere probe that pulls in against walls, mouse look.
- **Oriented voxels**: each cell stores voxel ID + 3 bits of orientation (4 horizontal turns +
  vertical flip), matching Sparkle's `Shape::Orientation`. Default `slab`, `slope`, `stairs`
  geometry and orientation transforms come from Sparkle's voxel shape fixtures.
- **Model runtime** (`VoxelModelInstance`): builds part hierarchy through slots, caches baked
  part meshes **and materials** in a shared dictionary, plays animations without touching
  geometry, exposes joints/slots, and spawns shared models from a pack snapshot with
  `setup_from_snapshot(snapshot, model_id, cache)`.
- **Content pack** (`VoxelContentPack`): JSON + PNG directory, canonical content hash (SHA-256),
  zip export, format validation, snapshot builder for C++ resources.

### Tests & tools

- `tests/tests.gd` — **207 headless assertions** covering core content, Sparkle shapes, wall/muret
  shapes and orientation meshes, CSG parts and generated textures, model/animation sampling,
  pack hash/zip roundtrip, starter-pack version upgrade, 3D world streaming/orientation/raycast/
  edit determinism, the spawn-room and physics-course prefab geometry, every creator page,
  prefab store/stage/editor (grid, raycast, R/T orientation, inventory, markers, save/load) and
  Voxel Studio document tabs, switching, dirty-tab confirmation and close/reopen.
- `tests/walk_test.gd` — **23 physics assertions**: room ramp/stairs/corridor, course walls,
  doorways, slab step-up, muret blocking and jump, planks step jump, 2-high wall, stone stairs,
  slope ramp, platform drop/landing, and FPS/TPS camera arm length, wall pull-in and body
  visibility.
- `tests/occlusion_test.gd` — **34 mesher assertions**: exact clipping areas/triangles, cube
  vs slab/custom shapes, orientation-dependent clipping and cross-volume consistency for all 8
  slope orientations, inner shells/closed cells, isolated fast path, determinism, preview meshes.
- `tests/world_streaming_test.gd` — **60 streaming assertions**: multi-observer union/removal/
  movement/hysteresis/node targets, per-observer chunk sets and priorities, external chunk
  request/supply flow (client and edge cases), cross-chunk occlusion reconciliation, neighbour
  remesh on edits, interior-edit boundary cache, worker-pool async initial meshing/collision
  and occlusion cache reuse.
- `tests/extensibility_test.gd` — **117 assertions** on generic custom content types (pack
  storage/CRUD/validation/build/snapshot/hash/zip/reload/file helpers), the creator page
  registry + `VoxelCreatorPage` lifecycle, `VoxelCreatorSchemaPage` (all field types, CRUD,
  signals, preview, validation), studio custom page registration and the demo Biomes example.
- `tests/shared_foundation_test.gd` — **41 assertions** on the shared Erelia/Vaylora base:
  identical two-game packs/models/animations, snapshot spawning + shared mesh/material cache,
  prefab runtime rotation/placement/markers/`apply_to_world`, and game-layer data-driven
  terrain supplied through the external generator (layers, generator swap + reload, no legacy
  `VoxelWorld` terrain API).
- `tests/visual_test.gd` — **54 assertions** on the generic visual entity catalogue:
  `VoxelVisualKit` entity type/validator/builder/page (no effect type or runtime exists),
  data-only save/reload/hash, generic key → animation dictionary validation/UI,
  pure `VoxelVisualEntity` (free keys, strict missing-key error, velocity mapping/fallbacks,
  shared cache, subclass hook, no attached effect nodes/fields), 3D preview, Studio page CRUD
  and the example entities.
- `tests/generator_test.gd` — **101 assertions** on the framework pass interface/engine and the example game-layer passes: context buffers/hashes/noise, pass ordering/callables/alias, column cache hits/bounded eviction, prefab buffer buckets/spill/eviction and markers, anchor marker placement (rotation, `origin` ignored, opt-out, placement pass, scatter reach), runtime `WorkerThreadPool` threaded generation, negative-Y generation/streaming, demo pipeline, and the example passes (`MiniDataTerrainPass` layers/flat regions/rules, `MiniBiomePass` biome selection/surface/tree-density scaling, `MiniPrefabPlacementPass`/`MiniPrefabScatterPass` filters/variants/jitter/markers, `MiniCavesPass`/`MiniOreVeinsPass`/`MiniReplacePass`).
- `tests/script_test.gd` — **18 assertions**: generic `VoxelScriptRunner` (script validation,
  JSON directory loading, sorted timeline steps, immediate `at = 0` steps, context override,
  registered actions, unknown-action errors, stop/finished payloads) and example
  server-side scripts on a real host session + real client subprocess (controls lock, host
  camera override, remote `voxel_script` lifecycle/camera/force_move payloads, server-side
  forced movement of all players visible in both authoritative and client states).
- `tests/multiplayer_test.gd` — **61 real ENet assertions**: dedicated server subprocess +
  two client subprocesses at different areas (handshake/game_ready, 30-chunk per-player
  streaming union + remote-player auto observers, bidirectional edits, events, player table,
  live server stats/journal, pack hash mismatch, launcher kill); in-process server + local player
  (listen) server with remote client (host edits, client edits, host state, events, per-peer
  observers, journal), a multi-world dedicated server (parallel default/dungeon worlds,
  isolated journals/cells, client world switch with target config/chunks/journal transfer and
  post-switch authoritative edit, world_infos catalogue), and server-authoritative player-state
  transport (client hello position/player_state ignored, `set_player_state` broadcast, owner
  reconciliation signal).
- `tests/save_load_test.gd` — **60 assertions**: save store capture/JSON/list/delete/corrupt
  handling/compatibility, multi-world capture (per-world config/spawn/edits/revision/ready
  meta/custom meta, active/default ids), world summaries/`select_world`, slot listing world
  ids, legacy single-world normalization (including legacy `terrain_profile` stripping),
  `restore_all_worlds_into_server` /
  `restore_world_into_server` with config-driven restored worlds, journal export/import into
  loaded chunks and replay-on-load, full demo solo flow (edit + input-driven server-simulated
  move + client-side teleport corrected by the server → client-requested server save →
  `--load-save` fresh hidden server → restored edits/player + regenerated spawn-room prefab
  blocks → return to main menu with listed slot), and real player-hosted main + client
  subprocess (remote edit/geometry replication, proxies, server-side teleport/reconciliation,
  host local save from the authoritative player state with player/client edit journal).
- `tests/studio_test.gd` — **59 integration assertions** on the real game scene: main menu
  skeleton, Solo hidden local server + real ENet client startup, creative hotbar pagination
  over every pack voxel (Page↑/Page↓), F7/F8 and pause menu open calls, HUD/player pause/light
  masks/camera restore, open-files tabs, prefab save/load with markers, prefab list opening
  tabs, dirty-tab save-and-close confirmation, pack save restart of the hidden server, and
  studio reopen state.
- `tools/make_starter_pack.gd` — regenerates `starter_pack/` (atlas, shapes, voxels, parts,
  generated part textures, golem/statue models, walk/idle animations).
- `tools/validate.gd` — validates the bundled starter pack and prints a JSON report.
- `tools/capture.gd` — headless/windowed screenshot and smoke helper (`--page`, `--tps`,
  `--prefab --prefab-demo --inventory --marker-dialog`).
- `scripts/build.sh` / `scripts/test.sh` — build and full headless validation.

```bash
scripts/build.sh
GODOT=/path/to/godot scripts/test.sh
```

The full suite currently runs **1088 headless assertions** (371 contract + 86 voxel slice +
34 occlusion + 60 streaming + 117 extensibility + 41 shared foundation + 54 visual entities +
101 generator + 18 script runtime + 61 real ENet multiplayer + 60 save/load + 23 walkability +
62 studio integration).

## Repository layout

```text
addons/voxel_framework/
  src/geometry/voxel_csg.*        BSP CSG, prism/box builders, shell analysis
  src/content/voxel_content.*     VoxelShape, VoxelMaterial, VoxelDefinition, VoxelRegistry, orientation meshes
  src/content/voxel_collision.*   VoxelCollisionShape + greedy chunk collision builder/cache
  shaders/voxel_base.gdshader     fixed addon base voxel shader (atlas/flipbook/alpha/emission)
  shaders/grid_overlay.gdshader   depth-masked editor ground-grid overlay shader
  src/content/voxel_mesh.*        Volume (ids + orientations), baked MeshSpec shapes, buffers, hashes
  src/content/voxel_occlusion.*   exact 2D clipping, full-face test, thread-safe occlusion cache
  src/content/voxel_mesher.*      occlusion templates, neighbour-aware mesher, isolated fast path
  src/model/voxel_model.*         VoxelModelPart, VoxelModel, VoxelAnimation
  src/world/voxel_world.*         multi-observer chunk streaming, external chunk source, meshing, edits
  runtime/content_pack.gd         VoxelContentPack (JSON + PNG, hash, zip, resources)
  runtime/model_instance.gd       VoxelModelInstance (snapshot spawn, shared mesh/material cache, animation player)
  runtime/preview_stage.gd        reusable orbit preview viewport
  runtime/creator/                VoxelCreator shell, page registry, VoxelCreatorPage base, VoxelCreatorSchemaPage, 5 built-in pages
  runtime/studio/voxel_studio.gd  VoxelStudio: open-files HUD, tabs, embedded documents, open API
  runtime/prefab/                 PrefabEditor, PrefabStage, PrefabFlyCamera, PrefabStore, PrefabRuntime
  src/world/voxel_generation_pass.hpp generic native C++ pass/column-pass interface (header only, no implementations)
  runtime/generator/              generic VoxelGenerator engine, pass/column interfaces, VoxelPrefabBuffer (no concrete passes)
  runtime/scripting/              VoxelScriptRunner: data-only server timeline scripts, game actions, replication payloads
  runtime/net/                    VoxelNetworkChannel, VoxelServer, VoxelClient (transport only)
  runtime/save/voxel_save_store.gd JSON save slots + journal capture/restore helpers
  runtime/visual/                 VoxelVisualKit, VoxelVisualEntity, VoxelVisualPreview (pure visual entities catalogue)
examples/mini_minecraft/          separate example game layer built from the framework
  main.gd, main.tscn, player.gd   main menu, solo/host/join/dedicated sessions, saves, FPS/TPS player, studio wiring
  mini_server_launcher.gd         solo/dedicated subprocess launcher + CLI/arg/ready-file helpers (game layer)
  mini_remote_player_proxy.gd     example remote-player proxy avatar (game layer)
  mini_server_scripts.gd          example server script wrapper + force_move/camera actions
  mini_cutscene_director.gd       example camera/controls client handler for voxel_script payloads
  mini_world_generator.gd         example pipeline registering game-layer passes (no chunk algorithm in addon)
  generation/                     game-layer passes + data/profile loader (MiniGenerationData, MiniDataTerrainPass, MiniBiomePass, MiniPrefab*Pass, ...)
  mini_game_visuals.gd            example seeded pure visual entities
  mini_voxel_campfire.gd          example campfire content (atlas PNG, material, render/collision shapes, voxel with flipbook + light)
  mini_game_content.gd            example custom content type (Biome, consumed by MiniBiomePass) + campfire seeding + custom Biomes page
mods/mini_minecraft/              server-only mods data: prefabs/ (spawn_room with campfires, physics_course, tree_oak, rock) + generation/mini_meadow.json
starter_pack/                     bundled data-only content pack (format 2, v2.0.0)
tools/                            starter pack generator, Sparkle shape fixtures, validate, capture
tests/                            tests.gd, voxel_slice_test.gd, occlusion_test.gd, world_streaming_test.gd, extensibility_test.gd, shared_foundation_test.gd, visual_test.gd, generator_test.gd, multiplayer_test.gd, save_load_test.gd, walk_test.gd, studio_test.gd, fixtures/
docs/                             ARCHITECTURE.md, VOXELS_AND_MODELS.md, VOXEL_VERTICAL_SLICE.md, MINI_MINECRAFT.md, MINI_MINECRAFT_SCREENS.md, COMMON_FOUNDATION.md, CONTENT_PACK.md, STUDIO.md, MULTIPLAYER.md, GENERATION.md, SCRIPTS.md, PROJECT_SKELETON.md, VISUAL_CONTENT.md, EXTENDING_CONTENT.md, screenshots
```

Start with **[docs/VOXELS_AND_MODELS.md](docs/VOXELS_AND_MODELS.md)** (base voxel/model
pipeline) and **[docs/MINI_MINECRAFT.md](docs/MINI_MINECRAFT.md)** (how the example game is
built and what to build next). Then see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
[docs/PROJECT_SKELETON.md](docs/PROJECT_SKELETON.md),
[docs/COMMON_FOUNDATION.md](docs/COMMON_FOUNDATION.md), [docs/CONTENT_PACK.md](docs/CONTENT_PACK.md),
[docs/GENERATION.md](docs/GENERATION.md), [docs/VISUAL_CONTENT.md](docs/VISUAL_CONTENT.md),
[docs/STUDIO.md](docs/STUDIO.md), [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md),
[docs/SCRIPTS.md](docs/SCRIPTS.md) and [docs/EXTENDING_CONTENT.md](docs/EXTENDING_CONTENT.md).

## Not implemented yet (next milestones)

The generic world/multiplayer/save foundation is implemented and tested. Remaining platform
work:

- **Pack distribution**: HTTP pack requirement/download/update after `pack_hash_mismatch`
  (capability manifest, client hash, zip transfer, atomic extraction, live update, optional
  multi-pack layering). Handshake and rejection with `server_hash` exist; packs stay data-only.
- **Server-side mods**: loading game GDScript mods on dedicated/host servers outside packs with
  a trust/capability model. Dedicated servers currently run the project's own main scene.
- **Multiplayer refinements**: client-side edit prediction/reconciliation, periodic chunk hash
  resync, delta compression/batched interest push, bandwidth budgets, party/spectator observers
  UI, chat/voice.
- **Generator extension ABI**: the addon ships only the generic pass/column-pass interfaces
  (`VoxelGenerationPass` in GDScript, header-only `NativeGenerationPass` in C++) and the
  pipeline engine/services; all concrete passes (noise, profiles, rules, caves, ores,
  prefabs, scatter) live in the game layer. A public C++ plugin loader for third-party native
  passes and generator descriptors in saves remain future work.
- **World-selection UX in games**: save/world APIs, `world_infos` catalogues and
  `select_world`/`join_data.world_id`/`world_switch` are ready; Erelia will provide its own
  world-selection/host-switching UI and generator descriptors/presets per world.
- **Prefab gameplay layer**: `PrefabRuntime` places blocks and returns transformed markers;
  game-specific marker behaviours (spawns, NPC/model placement, chests, doors, lights) remain
  per game or a shared schema.
- **Gameplay systems**: pure visual entities exist, but health/damage/AI/loot, feat boards,
  equipment logic, interactions/prompts, declarative gameplay UI, sounds and their creator
  pages remain game modules or future shared layers.
- **Visual effects**: removed pending redesign (static/mobile, child-effect composition,
  texture flipbooks, shader parameters); design notes in [docs/VISUAL_CONTENT.md](docs/VISUAL_CONTENT.md).
- Erelia/Vaylora-specific content and gameplay will be built on top of this framework in their
  own projects (see [docs/VISUAL_CONTENT.md](docs/VISUAL_CONTENT.md)).

Packs are strictly data-only (JSON + PNG) and the client never executes code from a pack.
