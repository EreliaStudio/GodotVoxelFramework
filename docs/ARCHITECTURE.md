# Architecture

The framework is one Godot addon (`addons/voxel_framework`) made of a C++23 GDExtension and a
runtime GDScript layer. The example game (`examples/mini_minecraft/`) depends on the addon
only through its public classes and the data-only content pack. Game-specific demo content
(spawn room/course prefab JSON, generator pipeline, player) lives in
`examples/mini_minecraft/` and uses the same core classes and pack data; reusable tools
(Voxel Studio, content creator, prefab editor) ship with the addon runtime.

## Layers

```text
examples/mini_minecraft/main.gd ──► VoxelCreator (runtime GDScript) ──► VoxelContentPack (JSON + PNG)
     │                    │                                  │
     │                    └──► C++ resources (preview/bake)  │
     ▼                                                       ▼
VoxelWorld (C++ 3D chunks) ◄── VoxelRegistry / MeshSpec ◄── build_snapshot()
VoxelModelInstance (GDScript) ◄── VoxelModel / VoxelModelPart / VoxelAnimation

VoxelStudio (runtime/studio) ──► VoxelCreator (content document)
     │
     ├──► PrefabEditor documents (runtime/prefab, one per open prefab tab)
     │         ├──► PrefabStage (grid, MultiMesh, raycast, markers)
     │         ├──► PrefabFlyCamera
     │         └──► VoxelRegistry.build_definition_mesh(id, orientation)
     └──► PrefabStore (user://prefabs/*.json, data-only)
```

### C++ GDExtension (`src/`)

| Class | Role |
| --- | --- |
| `VoxelShape` | Render shape: polygon CSG in the unit cube with slots/UVs; faces may be simple convex or concave coplanar polygons (concave N-gons are ear-clipped via shared `csg_polygon_triangulate_indices`/`csg_triangulate_concave_polygon` helpers in `voxel_csg.*` when baking preview/CSG/mesher triangles, preserving UVs/slot/name). Through-holes/tubes are supported through CSG (a profile pushed at depth -1 carves the full cube): a post-CSG coplanar merge rebuilds maximal planar faces from the split pieces, producing **faces with holes** (`holes: [{positions, uvs}]`, swapping the split ring for one face with an outer loop + hole loops) while the hole walls remain inner-shell faces. Hole faces validate (simple loops, holes inside outer, non-intersecting, max 8 holes), are ear-clipped with hole bridging (`csg_triangulate_face_with_holes` / `csg_face_with_holes_is_valid`), serialized in JSON, editable in the face inspector/UV editor (loops + numbered vertices) and triangulated when copied to collision. `push_pull_profile_with_holes(profile, holes, normal, depth, slot)` builds the ring prism (outer prism minus hole prisms) then unions/subtracts with the shape, so Pousser/Tirer works on hole faces while preserving the opening. Box builder, **free drawn profile push/pull** (`push_pull_profile`: convex/concave simple profiles on any support plane, ear-clipped when concave, unit-cube validation), box add/subtract, validation, shell analysis, preview mesh; legacy `extrude_face`/`extrude_profile` are removed; optional per-face `name` metadata + `get_face_name`/`set_face_name`/`set_face_slot`/`set_face_uv`/`get_face_triangles` (UVs validated in [0,1], preserved through CSG/undo; shape JSON round-trip preserves positions and UVs) for the face inspector/UV editor. |
| `VoxelMaterial` | Material asset: atlas texture + columns/rows grid + tint/roughness/metallic/alpha_mode/cull_mode/emission; `render_group_key()` groups surfaces by material render parameters. |
| `VoxelCollisionShape` | Geometry-only collision resource (no slots/UVs): make_box, add_box, subtract_box, add_convex_prism, **free drawn profile push/pull** (`push_pull_profile`, unit-cube bounds), validation, preview mesh, geometry-only data. Legacy direct face extrusion is removed. |
| `VoxelDefinition` | Registry ID, display name, render `VoxelShape`, optional collision `VoxelCollisionShape`, single material id, slot configs (tile/span/flipbook), free tags, optional light profile. |
| `VoxelRegistry` | Definitions + materials. `make_mesh_spec()` bakes each definition into eight oriented shapes (`orientation = turns | vertical_flip << 2`) with baked tile UVs and per-vertex flipbook data (`start_tile, frame_count, frame_stride, duration_seconds` in `ARRAY_CUSTOM0`), splitting polygons into boundary faces and inner shells; surfaces are grouped by material render parameters (equal params merge, different params split); `make_material_for_group(group)` / `make_fallback_material()` build `ShaderMaterial` instances from the fixed addon shader (`shaders/voxel_base.gdshader`, internal alpha-blend variant); `make_collision_spec()` compiles geometry-only collision faces; `build_definition_mesh(definition, orientation)` builds a preview; `debug_mesh_volume(volume, neighbours)` returns per-surface triangle/flipbook data + stats. |
| `VoxelSketchWorkspace` (GDScript, `runtime/creator/sketch_workspace.gd`) + `icons.gd`/`icons/*.svg` | Shared SketchUp-style modeling UI/UX for the Forme, Collision and Partie editors: 3D preview + floating icon-only **Sélection / Crayon / Rectangle / Cercle / Pousser/Tirer** palette, icon-only Undo/Redo + snap toggle (tooltips keep the labels/shortcuts; snap follows the grid step, 0.05 default), **Réglages** page settings panel (circle points 3–64 for future circles, default 32; ground grid step/overflow/visibility with 2D visual preview), keyboard shortcuts (Espace/L/R/C/P tools, Esc cancel, Enter validate, Ctrl+Z/Ctrl+Shift+Z undo/redo), bottom status/measurement bar (signed depth + Valider/Annuler), always-visible hierarchical ground grid overlays (thin lines every grid step, medium every 0.1, bold at multiples of 0.5 i.e. 0/0.5/1 on the unit cube; default 0.2 overflow around the modeled space; outer boundary square omitted; depth-masked via `shaders/grid_overlay.gdshader` so grid lines never draw across opaque preview geometry even when the grid plane is in front of the model), face/point/outline overlays, plane projection, face picking, live candidate preview and commit/cancel callbacks into the host geometry kernel. **Crayon** now places edge strokes (not closed profiles): chains on a face/y=0 support plane, stroke-first snapping (vertices/edges before grid fallback; a point landing on an existing segment splits it in two), persistent `VoxelSketchLayer` (`runtime/creator/sketch_layer.gd`) stores vertices/strokes/locks and rebuilds planar sketch faces by half-edge planar traversal after every edit (closed loops create faces; a cutting stroke splits faces; deleting it merges them back); strokes are selectable/highlighted, editable in the Forme stroke inspector (XYZ endpoints, per-endpoint lock, length, angle with +X→+Z ground basis or +Y fallback on YZ vertical planes, delete/Suppr), and Pousser/Tirer includes sketch faces in picking: extruding consumes the old sketch face/strokes (keeping shared edges needed by other sketch faces), while a negative extrusion collapsing the whole solid back to its origin plane clears it and restores reversed sketch segments; **Rectangle** places two opposite corners on a face or y=0; **Cercle** places the center then drags/clicks the diameter (click-drag-release or two clicks) using the current circle point count; both reuse the profile push/pull pipeline. Inspectors are reduced to metadata/validation (+ contextual face inspector on Forme; ground slot; slots/texture for parts) and are hidden while a modeling tool (Crayon/Rectangle/Cercle/Pousser/Tirer) is active, so modeling happens directly in the full-width viewport. Select-tool face clicks emit face-selection callbacks and highlight the selected face (depth-tested fill + outline + numbered 3D vertex labels/dots from `selected_vertex_provider`, so inner tube walls do not bleed through outer faces); Escape deselects. `VoxelUvEditor` (`runtime/creator/uv_editor.gd`) is the shared 2D 0–1 UV square (grid, polygon/hole-loop outline, numbered points, point drag/selection, `edit_started`/`edit_finished` for single-step undo) used by the Forme face inspector; it supports any simple N-gon (triangle, quad, concave staircase face) and faces with holes (e.g. tube top ring: outer loop + hole loops), drawing the exact 3D triangulation indices/edges so the UV preview matches the mesher split. Face picking excludes hole regions; Pousser/Tirer carries the face hole loops as a 5th `holes` argument to `build_candidate`/`commit_profile` (defaulting to `[]` on collision/part hosts), previews/renders outer + hole outlines and commits a hole-aware ring prism. Bounds and callbacks are configurable (unit cube for shapes/collision, open part bounds for parts). |
| `VoxelModelPart` | Free geometric forms: CSG `box` / `prism` and drawn `profile` forms (3D polygon on a face or y=0 plane, convex or concave triangulated via the shared C++ csg profile helper, extrude/cut via `normal` + `depth`), add/subtract, position/rotation, baked through CSG with post-CSG **coplanar fragment merge into maximal simple planar faces** (stacked/overlapping boxes produce clean quads/rectangles instead of BSP slivers; hole/ambiguous groups safely fall back), articulation slots, deterministic **variable-size UV-atlas packing proportional to each face’s physical dimensions** driven by `pixels_per_unit` (default 64 px/u; shelf packing with gutters, atlas grows up to 4096 preserve pixel density, UVs mapped from 3D face frames; touching coplanar fragments that stay separate — e.g. the head front frame around the visor opening — are packed as a single logical group block preserving their relative 2D layout), `build_mesh()`, `generate_texture(size)`, `get_baked_faces()` for face picking and `get_bake_info()` (`texture_size`, `pixels_per_unit`, `face_rects`). |
| `VoxelModel` | Editable model description: array of node dictionaries `{name, part_id, parent, slot, position, rotation, scale}` with validation. |
| `VoxelAnimation` | Reusable clip: duration, loop, tracks `{target: rotation|translation|scale, node, slot, keys}` with keyframe validation. |
| `VoxelWorld` | 3D chunk grid (`16³` default, 8–32, negative-Y chunks supported), pure streaming/meshing/edits container with **no built-in chunk generation**; worker pool (`worker_threads`, 1–4) only for occlusion meshing/remeshing from immutable snapshots, multi-observer streaming (local target — can be disabled with `local_observer_enabled` for dedicated servers — + extra networked-player observers with radii/priority/hysteresis), external chunk source (`chunk_requested` / `export_chunk_volume` / `supply_chunk_volume`), one multi-surface `MeshInstance3D` per chunk (one surface per non-empty material render group) + greedy `StaticBody3D` collision (`BoxShape3D` merged boxes + `ConcavePolygonShape3D` partial faces, per-chunk signature cache), DDA voxel raycast with optional callable filter + tags helpers, `set_voxel` / `set_voxel_oriented` / `apply_voxel_edits` with neighbour-aware synchronous remesh plus normalised `edits_applied(edits)` signal, stats and `get_chunk_info`. |
| Native pass interface (`src/world/voxel_generation_pass.hpp`) | Header-only generic C++ contract: `vx::NativeGenerationPass` (chunk `apply`, optional `provides_columns`/`populate_column`), `vx::NativeGenerationColumn`, `vx::NativeGenerationContext`; no concrete implementation in the addon (games implement native passes in their own C++ modules). |
| `VoxelGenerator` + pass interfaces (`runtime/generator/`) | Generic engine + interfaces only (no built-in generation algorithms; concrete passes live in games): ordered pass pipeline on a shared `VoxelGenerationContext` (ids/orientations, deterministic hash/noise, box/world helpers, `column()`, `height_at`, `place_prefab`, per-pass timings): bounded per-column cache (`VoxelGenerationColumn`: height, fields, biome/rule/layer ids, pass decisions computed once per (x,z)), column-pass interface (`provides_columns`/`populate_column`), callable/custom passes, `VoxelPrefabBuffer` (prefabs larger than a chunk split into per-chunk buckets; spilled/lazy buckets + bounded caches) and generated marker registry (`get_generated_markers`, `prefab_markers_generated`). `attach(world)` answers the world's external `chunk_requested` stream synchronously (or asynchronously through Godot's native `WorkerThreadPool` when `worker_threads > 1`, with mutex-protected columns/prefab buffer/markers and main-thread delivery); clients never run it. Server-only `mods/` hold prefabs/generation profiles. Demo pipeline in `examples/mini_minecraft/mini_world_generator.gd`. See [GENERATION.md](GENERATION.md). |
| Multiplayer transport (`runtime/net/`) | **Transport only, no session modes**: `VoxelNetworkChannel` at `/root/VoxelNetworkChannel` (reliable + unreliable-ordered RPC relays), `VoxelServer` (multi-world registry by `world_id` with per-world journals/revisions/game-ready/observers, pack hash handshake, peer table, optional co-located local player, throttled chunk requests, edit intent validation + world-scoped broadcasts, player states/world, optional server-authoritative player states via `server_authoritative_players` + `set_player_state`, world switching, events, save journal export/import), `VoxelClient` (external-chunk client world, chunk requests/supply with world id, buffered edit replay, journal import on `world_changed`, active-world remote observers, own authoritative state via `local_player_state_updated`). Solo/host/join/dedicated modes, menu and process launching are example game-layer orchestration (`MiniServerLauncher`, `MiniRemotePlayerProxy`, `main.gd`). See [MULTIPLAYER.md](MULTIPLAYER.md). |
| Scripting (`runtime/scripting/voxel_script_runner.gd`) | Generic data-only timeline runner, **no concrete actions**: `VoxelScriptRunner` validates JSON scripts (`format: 1`, timed `steps` with `at`, `action`, `params`, optional `duration`/`context`), loads them from files/directories, runs them on the authoritative server clock with game-registered handler callables (`register_action`), emits `script_started`/`script_step`/`script_finished`/`script_error`/`script_message`, supports `stop_script`/`stop_all`, and (when bound to `VoxelServer`) broadcasts lifecycle/step payloads as reliable `voxel_script` custom messages to all clients. Game-layer example actions: `force_move`, `camera` (see [SCRIPTS.md](SCRIPTS.md)). |
| Visual entities (`runtime/visual/`) | `VoxelVisualKit` registers the generic data-only `entity` content type + Studio page **Entités** with a 3D preview and a free `animations` key → animation dictionary edited with the generic schema-page `map` field. `VoxelVisualEntity` builds pure visual entities from shared models, plays any mapped key via strict `play_animation(key)` (engine error + false when missing), picks the conventional idle/walk/run keys via velocity thresholds when present, and exposes `_on_definition_applied` for gameplay subclasses. No gameplay rules and no attached effects. Visual effects are not part of the framework right now; future design notes (static/mobile, child effects, textures/shaders) live in [VISUAL_CONTENT.md](VISUAL_CONTENT.md). |
| Saves (`runtime/save/voxel_save_store.gd`) | JSON slots in `user://saves`: primary world config mirror + `worlds: {id: {config, spawn, edits, revision, game_ready, game_ready_meta, meta}}`, `default_world_id`/`active_world_id`, encoded primary player with `world_id`, metadata, compatibility by format + pack hash; capture/read/list/delete; world selection helpers (`get_world_ids/config/edits/meta/spawn`, `get_world_summaries`, `select_world`, `apply_world_config`, `restore_world_into_server`, `restore_all_worlds_into_server`); legacy single-world saves normalized and legacy `terrain_profile` fields stripped; paired with `VoxelServer.export/import_journal_edits`. Dedicated/host `save_game` messages and `--load-save` hidden server. See [PROJECT_SKELETON.md](PROJECT_SKELETON.md). |

`src/content/voxel_mesh.*` holds `Volume` (voxel IDs + per-cell orientation byte), the baked
shape specification (`MeshSpec`: per-definition 8 `OrientedShape`s with `outer[6]` boundary
groups and `inner` shells, render group id and alpha_blend flag, `render_group_count`),
sequential `MeshVertex` (position/normal/uv + flipbook data) / `SurfaceArrays` /
`MeshArrays` buffers and hashing. `src/content/voxel_collision.*` holds
`VoxelCollisionShape` and the greedy chunk collision builder/signature.
`src/content/voxel_occlusion.*` implements Sparkle's occlusion algorithm: exact 2D polygon
subtraction with orientations between source boundary polygons and opposite-facing blocker
boundary polygons, a full-face coverage test and a thread-safe world-lifetime `OcclusionCache`.
`src/content/voxel_mesher.*` builds per-shape/orientation templates (`outer[6]`, `inner`,
lazy `isolated` surface, full-face / fully-occludes shortcuts), meshes chunks with neighbour
volumes, uses the isolated-cell fast path and keeps a local occlusion-result tier in front of
the shared cache. As in Sparkle, a polygon is boundary/outer only when **all** its vertices
lie on one of the six unit-cube planes; every other polygon is inner-shell. Boundary faces are
culled or clipped against the adjacent cell's opposite boundary polygons in both orientations;
inner shells are skipped only when all six neighbours fully occlude the cell; full cubes and
full-face blockers short-circuit without clipping. Faces are emitted as non-indexed clockwise
Godot triangles per material render group with baked UVs and flipbook data (no vertex colour;
tint/emission come from the material); `alpha_blend` groups do not occlude neighbours.
`VoxelLightManager` (`runtime/lights/voxel_light_manager.gd`) pools `OmniLight3D`/
`SpotLight3D` from loaded chunks with budgets (defaults 32 lights / 4 shadows / 64 m culling)
and deterministic per-cell flicker.

Pass-based world generation is documented in [GENERATION.md](GENERATION.md); per-player
streaming, the authoritative ENet transport classes, handshake, chunk/edit/player/event
protocol and save requests are detailed in [MULTIPLAYER.md](MULTIPLAYER.md); the example game
layer's session modes (hidden solo server, listen host, dedicated program) are composed in
`examples/mini_minecraft/`. The cloneable project skeleton (main menu, CLI flags, save
format, dedicated server contract, how to replace the demo) is in
[PROJECT_SKELETON.md](PROJECT_SKELETON.md). Game-defined content types and custom creator pages
are documented in [EXTENDING_CONTENT.md](EXTENDING_CONTENT.md); the demo example lives in
`examples/mini_minecraft/mini_game_content.gd` (installed by `examples/mini_minecraft/main.gd`). The shared Erelia/Vaylora
foundation matrix and remaining common gaps are tracked in
[COMMON_FOUNDATION.md](COMMON_FOUNDATION.md).

**Orientation** follows Sparkle's voxel shape convention:

- horizontal turns `0..3`: for each turn `(x, z) -> (z, 1 - x)` around the cell center;
- vertical flip: `y -> 1 - y` and polygon winding reversed;
- UVs are preserved through orientation changes;
- cell orientation is packed as `(horizontal_turns & 3) | (vertical_flip ? 4 : 0)`.

The default `slab`, `slope` and `stairs` shapes come from Sparkle's shape fixtures
(`tools/sparkle_shapes/`), including the staircase profile (two half-height steps) and the
slope wedge. `wall` (1×1×0.25 panel) and `muret` (0.75-high panel with a wider cap) are CSG
shapes defined in `tools/make_starter_pack.gd`; both are oriented meshes/colliders like the
Sparkle shapes.

### Runtime GDScript (`runtime/`)

- **`VoxelContentPack`** (`content_pack.gd`) — owner of the data pack: reads/writes JSON + PNG,
  validates, computes canonical SHA-256 content hash, exports zip, builds C++ resource snapshots
  (`registry`, `parts`, `models`, `animations`, `custom`). Part textures are cached per ID and
  stored in `textures/parts/<id>.png`. Built-in content types (`material`, `shape`, `collision_shape`, `voxel`, `part`, `model`,
  `animation`) and **game-defined custom content types** share a generic API
  (`register_content_type`, `get_content_defs`, `create_content`, `duplicate_content`,
  `delete_content`, `validate_content_type`/`validate_content_entry`, `build_content`, generic
  JSON/PNG file helpers); custom types are stored as `<pack>/<folder>/<id>.json`, validated by
  per-type callables, exposed in `snapshot["custom"]` and included in hash/zip.
  `load_or_create()` seeds `user://pack` from `res://starter_pack/` on first launch and
  replaces it when the bundled starter pack version is newer (same-version creator edits are
  preserved).
- **`VoxelModelInstance`** (`model_instance.gd`) — builds a `Node3D` tree from a model: root
  element(s), one shared `Node3D` joint per `(parent node, slot)`, child elements with baked
  part meshes and materials. `setup_from_snapshot(snapshot, model_id, cache)` spawns shared
  models directly from the pack snapshot; the optional mesh cache also stores shared materials
  under `@material:<part_id>`, so all instances using the same cache reuse meshes and
  materials. Animation tracks set joint rotations (base + value), element translations
  (base + value) and scales (base * value) every frame; cached keyframe channels are rebuilt
  only when the clip changes.
- **`VoxelPreviewStage`** (`preview_stage.gd`) — SubViewport with its own `World3D`,
  environment, sun/fill lights, orbit camera (right/middle drag, wheel zoom), click picking
  signal, AABB framing and slot marker helpers.
- **`VoxelCreator`** + `creator/*_page.gd` — runtime UI (Slate & Cyan theme) with seven built-in
  pages and an extensible **page registry**. All pages are viewport-first with no left list:
  `VoxelDocumentBar` (`document_bar.gd`) provides the icon-only « Ouvrir … » menu + Nouveau/
  Dupliquer/Suppr./contextual actions (Matériaux, Voxel, Animation, Modèle and schema pages);
  Forme/Collision/Partie use the same header layout inside `VoxelSketchWorkspace`, and
  `VoxelCreatorPage.make_standard_layout()` builds the 2-column center/right layout for
  custom pages. The built-ins also expose: games register custom pages
  (`register_page(spec)` / `unregister_page(id)`, before or after `setup`) with a script or
  factory, optional config, order and tooltip; pages appear as extra tabs next to the
  built-ins. `VoxelCreatorPage` (base class with lifecycle `configure` / `prepare_pack` /
  `_build_page` / `refresh` / `on_shown` / `on_hidden`, `notify_changed`, and
  `make_standard_layout`) supports fully bespoke UI, while `VoxelCreatorSchemaPage`
  (`schema_page.gd`) generates a declarative list/CRUD/inspector page from field descriptors
  (`string`, `text`, `int`, `float`, `bool`, `color`, `vec3`, `option`, `content_ref`, `map`
  key→value dictionary rows) with validators, optional preview callable, content-ref pickers
  and auto-registration of its
  custom content type. Pages edit dictionaries in the working pack, invalidate the snapshot and
  emit change notifications; the top bar shows live validation and saves the pack; **Modèle** is
  viewport-first with an icon-only **Ouvrir un modèle** document-bar menu and a minimal right
  inspector (no left model list); the 3D preview shows every part slot as a clickable yellow sphere (clicking one opens the **Attacher** menu to add a part anchored on that slot), and clicking a part hides the spheres and shows the translate/rotate/scale gizmo for that node
  (`pack_saved`). It can run standalone or embedded in `VoxelStudio` (`setup(pack, embedded,
  top_inset)` hides its close button, offsets its page bar below the studio open-files bar and
  emits `dirty_changed`).
- **`VoxelStudio`** (`studio/voxel_studio.gd`) — ready-made in-game editor suite: dedicated HUD
  with an open-files tab bar (content pack + prefab documents), embedded content/prefab
  editors, open/close API (`setup`, `open_studio`, `new_prefab_document`,
  `open_prefab_document`, `close_studio`, `on_pack_reloaded`), **custom content page
  registration** (`register_content_page(spec)` / `unregister_content_page(id)`, applied to the
  embedded creator before or after the content document exists) and host-isolation helpers (far
  world offset, render layer 2 + own sun, host light masking/restoration, camera restore,
  dirty-tab close confirmation). See [EXTENDING_CONTENT.md](EXTENDING_CONTENT.md).
- **Prefab runtime** (`prefab/`): `PrefabStore` (data-only JSON prefabs), `PrefabStage` (1×1
  grid at `y=0`, MultiMesh voxel batching, DDA/grid raycast, marker gizmos/labels),
  `PrefabFlyCamera` (creative fly), `PrefabEditor` (per-tab embedded prefab HUD, inventory,
  shortcut bar, R/T placement, marker dialog, save/load) and `PrefabRuntime` (load prefabs by
  id/name, quarter-turn transforms using the Sparkle Y-turn convention, block edit generation,
  world-space marker transform/tag lookup, `apply_to_world` with `applied`/`missing`).

### Demo game (`examples/mini_minecraft/`)

`main.gd` is the cloneable skeleton game: it builds the main menu (Solo/Multiplayer/Save
slots), environment, lights, `VoxelWorld` (seed 2026; pure external chunk source, supplied by
the demo game-layer pass generator on authoritative servers and by the network client on
clients), a `CharacterBody3D` player
(`player.gd`), server-side player simulation (`MiniPlayerMotion` shared step, `MiniServerPlayers` authoritatively simulates every player from input commands, supports scripted forced paths and pushes states at 20 Hz, the local `player.gd` predicts and reconciles against them), server scripts (`MiniServerScripts` wraps `VoxelScriptRunner`, loads `mods/mini_minecraft/scripts/*.json`, registers `force_move`/`camera`; `MiniCutsceneDirector` plays camera shots and locks controls from replicated `voxel_script` payloads), HUD/hotbar (10 slots, keys `1`–`0`), pause menu and the reusable Voxel Studio.
`MiniVoxelWorldGenerator` runs the generic pass pipeline: a Perlin height + climate pass with
a flat spawn plateau, a `MiniBiomePass` that selects pack `biome` definitions per column
(surface voxel + tree density), a prefab placement pass inserting the spawn room + physics
course at world origin, and prefab tree/rock scatter passes (tree chance scaled by biome
`tree_density`). The spawn room and physics course are plain data-only JSON prefabs in
`mods/mini_minecraft/prefabs/` inserted at `Vector3i.ZERO`; the player spawn comes from the
`spawn_room` `spawn` marker, and required streamed chunks are derived from the prefab data.
The generation profile is `mods/mini_minecraft/generation/mini_meadow.json`. The authoritative
server only waits for the spawn-prefab chunks to be resident, then marks the game ready — no
structure edits are applied or journaled. The prefabs lay out:

- **Spawn room prefab** (`mods/mini_minecraft/prefabs/spawn_room.json`, with `spawn` marker): large open-air hall with brick walls/windows,
  inverted-slab mezzanine with slab curbs and posts reached by a slope ramp, 4-wide
  `stairs_planks` grand staircase to a landing and upper door, covered corridor with windows,
  and a smaller raised covered room. Showcase `VoxelModelInstance`s (walking/idle golems,
  statue) stand inside the rooms.
- **Physics course prefab** (`mods/mini_minecraft/prefabs/physics_course.json`, cells `x[10..14]`, `z[4..28]`,
  entirely inside the room chunk range): obstacle rows crossed from the `z=28` connector — `slab_planks` curb
  (0.5, stepped over), `muret_stone` (0.75, blocks walking, jumpable), `planks` block step (1.0,
  jump required), 2-high `wall_stone` row with a 2-wide doorway — then a 4-block platform
  (`top y=15`, cells `z[12..15]`) reached by 2-wide `stairs_stone` (`x[11..12]`) or a 2-wide
  `slope_stone` ramp (`x[13..14]`) climbing north from `z=19..16`; the platform top has
  `muret_stone`/`muret_planks` guard rails and an open drop lane on `x=10` (`y=15`, cells
  `z=14..15`) falling 4 blocks. North of the platform, a 3-high thin `wall_stone` enclosure
  (`x[10..14]`, `z[5..10]`) with brick/ore corner pillars, two doorways with lintels and an
  interior partition (`x=12`, `z[7..9]`) forms an S-shaped path.
- **Player** (`player.gd` + `mini_player_motion.gd` + `mini_server_players.gd`): client-predicted
  capsule controller with 0.5-block step-up (`MiniPlayerMotion.step_up`), 52°
  slope limit, gravity/jump/sprint. `V` toggles FPS/TPS: a `CameraPivot` carries a
  `SpringArm3D` (sphere probe radius 0.22, margin 0.25, player RID excluded) whose length is 0
  in FPS and 4.2 m in TPS (mouse wheel 2–7 m); the arm pulls the camera in against walls and
  hides the procedural avatar below 0.9 m. Aiming always starts at the player's eye along the
  camera forward vector so interaction reach stays constant in both views.
- **Hotbar**: bricks, stone/wood walls and murets, stone/wood stairs, stone/wood slopes, stone
  slab (keys `1`–`0`); placement uses `R` rotation and `F` vertical flip.
- **Voxel Studio** (`F7` content document, `F8` new prefab document, pause menu buttons):
  `main.gd` creates a `VoxelStudio`, calls `setup(pack, snapshot)`, wires `pack_saved`,
  `opened` and `closed`, and only calls `studio.open_studio()` / `studio.new_prefab_document()`
  from its keys/menu. On `opened` main hides its HUD, pauses the player and enters the `studio`
  state; on `closed` it restores the HUD/player/camera. There is no console: prefabs are edited
  and saved through the studio UI only.

Saving from the content document reloads the registry, restarts chunk streaming (the generator
regenerates the prefab world deterministically), refreshes the showcase models/hotbar and updates
every open prefab document's registry/inventory/hotbar; the pack save emits `pack_saved` to the host and updates
the open-files tab titles. `R` / `F` adjust the playful placement orientation; placing uses
`world.set_voxel_oriented`.

### Voxel Studio (addon `runtime/studio/` + `runtime/prefab/`)

`VoxelStudio` is reusable by any game using the addon. It renders its own 3D world under a
`StudioWorld` root shifted to `WORLD_OFFSET = (0, 4000, 0)`, lights prefab geometry on
`PrefabStage.RENDER_LAYER = 2` with its own `DirectionalLight3D` (`light_cull_mask = 2`), masks
bit 2 on every host light while open and restores the saved masks on close. Each prefab document
camera overrides the environment via `Camera3D.environment` (sky/ambient/tonemap), the previous
active camera is captured on `open_studio()` and restored when the content tab is active or the
studio closes. The host never has to hide its world; it only pauses/resumes its own controls
through `opened`/`closed` (the studio handles mouse capture and cameras itself).

- **UI shell** (`CanvasLayer` 12): `_doc_layer` with document UIs full-rect (under the bar),
  opaque top bar with the open-files tabs (`Contenu · <pack>` + `Prefab · <name>` tabs with
  dirty `●`, close `×`, **+ Prefab**, **Fermer (Échap)**), toast label, and a close-confirmation
  modal. Tabs rebuild from `state_changed` signals of editors / `dirty_changed` of the pack
  editor. Closing a dirty prefab tab opens the confirmation modal (save-and-close, discard,
  cancel). `_input` routes Escape: confirm modal → active prefab modal/inventory/cursor
  (`PrefabEditor.handle_escape()`) → close the studio.
- **Documents** (in memory while the studio object lives): the content document is one embedded
  `VoxelCreator`; each prefab document is a `PrefabEditor` Node3D under `_world_root` plus its
  UI Control under `_doc_layer`. Activating a document hides/deactivates the previous one
  (prefab camera `current = false`, fly controls off, UI hidden, focus released) and activates
  the new one (UI shown, fly controls/capture re-evaluated, prefab camera current, host camera
  restored for the content tab). `open_prefab_document(name)` activates an already-open tab
  with that loaded id/name, otherwise loads a saved prefab into a pristine active prefab tab or
  a new tab; `new_prefab_document()` always creates a new tab with a unique name;
  `_unique_new_prefab_name()` avoids open and saved ids.
- **`PrefabStage`** draws a dark 48×48 plane at `y=0` with 1×1 grid lines (`ArrayMesh` lines with
  vertex colours, brighter axes/major lines). Cells are stored in a dictionary
  `Vector3i -> {id, turns, flip}` for `x,z ∈ [-24, 23]`, `y ∈ [0, 47]`. Rendering groups cells by
  `id:orientation`, builds `VoxelRegistry.build_definition_mesh(definition, orientation)` once
  per group (cached) and feeds `MultiMesh` instances. All visual instances use render layer 2.
  Aiming uses a DDA voxel raycast over the dictionary plus a fallback intersection with the
  `y=0` plane (grid placement cell `(floor(x), 0, floor(z))`). Markers are stored separately
  (`id, tag, text, position`) and rendered as editor-only gizmos: a colored sphere plus
  billboard `Label3D`s (tag and hidden text, `no_depth_test`).
- **`PrefabEditor`** builds the per-document UI (doc toolbar with name/dirty/Vider/Enregistrer,
  left controls/placement/prefabs panel, right marker panel, 9-slot shortcut bar, crosshair,
  creative inventory overlay, marker dialog). The editor aims in **local coordinates** (its
  `fly_camera.position`/basis relative to the document root under `_world_root`), converts
  marker positions with `to_global()` for camera projection; its UI top offsets start below the
  studio open-files bar (`_top_inset = 58`). Cursor mode (`Tab`), inventory (`E`), markers
  (`M`), `R`/`T`, Ctrl+S, hotbar keys, wheel and clicks are handled while the document is
  active; `handle_escape()` closes modal/cursor states for the studio. The prefab list emits
  `open_prefab_requested(id)` so the studio opens/activates the matching tab. Saving updates
  `_loaded_id`, refreshes all open documents' prefab lists via the studio and emits `saved`.
- **`PrefabStore`** saves/loads `user://prefabs/<sanitized_name>.json` (or `prefab_dir`):
  `{format: 1, id, name, blocks: [{pos:[x,y,z], id, turns, flip}], markers: [{id, tag, text,
  position:[x,y,z]}]}`. Blocks are sorted by cell; validation checks format, name, block
  positions/ids/turns/duplicates, marker tags/text/positions/ids. Markers are never rendered by
  the game: they are metadata read by the game layer (spawns, anchors, connections, chests).
  The `anchor` tag is the placement anchor (first `anchor` marker if several):
  `PrefabRuntime` aligns its containing cell to the target cell (rotation applied);
  `PrefabRuntime.build_prefab`/`apply_to_world`, `VoxelPrefabBuffer`,
  `MiniPrefabPlacementPass` and `MiniPrefabScatterPass` all resolve anchors automatically.
  Other tags (including `origin`) are plain metadata.

## Threading

`VoxelWorld` runs `worker_threads` (1–4, default 2) C++ workers. Each worker owns a persistent
`Mesher` (template cache + local occlusion cache) sharing the world's thread-safe
`OcclusionCache` and immutable `MeshSpec`. Pending jobs sit in a priority heap ordered by
observer-weighted chunk cost. Each job receives captured shared `shared_ptr<const Volume>`
target/neighbour snapshots under a short mutex, meshes with cross-chunk occlusion, and when
needed also runs greedy collision generation in the worker (`CollisionBuildResult` only — Godot
nodes stay main-thread). When `worker_threads > 1`, `supply_chunk_volume` publishes the volume
immediately (`chunk_loaded`, neighbours, edits see it) and queues its initial mesh+collision
job instead of blocking the main thread; with 1 worker/no pool the path remains synchronous.
The main thread drains completed results, discards stale results by mesh revision, reuses/creates
the chunk `MeshInstance3D` (node preserved across remesh), creates `StaticBody3D` nodes from
worker collision data (cached `BoxShape3D` resources by size) and reconciles border interactions
using cached per-chunk 6-direction boundary masks (queuing an asynchronous neighbour remesh only
when both masks are solid). Edits (`set_voxel_oriented` / `apply_voxel_edits`) run synchronously
on the main thread through a persistent main-thread `Mesher`: edited chunks are copy-on-write
snapshots, only boundary planes actually touched by an edit trigger neighbour remeshes (interior
edits never rescan borders or dirty neighbours), collision stays cached by volume/spec version
and collision-only signature, and pending remesh jobs for dirty chunks are invalidated by
revision. Multi-observer streaming recomputes the wanted union only
when an observer changes chunk center, radius, priority or target configuration; per-frame
position updates (e.g. many networked players) are cheap. Content reload stops and joins the
workers, frees chunk nodes, clears snapshots/cache and restarts with the new registry spec.
Prefab editors remain on the main thread (interactive edits rebuild MultiMeshes
synchronously). `VoxelWorld` always streams from an external chunk source: it emits
`chunk_requested` for wanted chunks and never generates volumes itself. `VoxelGenerator.attach(world)`
connects the pass pipeline as the request handler; the server runs it (synchronously on the main
thread or through `WorkerThreadPool` when configured) and supplies volumes through
`supply_chunk_volume`. A network client supplies volumes received from the server, or game code
can supply arbitrary chunks directly. Prefabs larger than a chunk are expanded once in
`VoxelPrefabBuffer` and split into per-chunk buckets (very large ones are spilled and lazily
cached, evicted deterministically when the cache is full). All worker-pool jobs are
occlusion remeshes. Saves replay authoritative journal edits (player edits) on top of freshly
supplied chunks via `chunk_loaded`; generated prefabs are regenerated deterministically instead
of being journaled.

## Testing

`tests/tests.gd` is a headless `SceneTree` script: core content tests, orientation meshes,
wall/muret shapes, CSG part bakes/textures, animation sampling, pack hash/zip and starter-pack
version upgrade, a live `VoxelWorld` streaming test with room/course geometry,
edit/raycast/orientation/determinism, scripted interactions with every creator page, and the
prefab store/stage/creator (grid, raycast, markers, R/T orientation, inventory, save/load).
`tests/walk_test.gd` runs 23 physics integration checks on the prefab layout: room ramp/stairs/corridor, course
walls, doorways, slab step-up, muret blocking and jump, planks step jump, 2-high wall, stone
stairs, slope ramp, platform drop/landing, and FPS/TPS camera arm length, wall pull-in and body
visibility. `tests/studio_test.gd` drives the real game scene (59 checks: main menu skeleton,
Solo hidden dedicated server + ENet client startup, creative hotbar pagination, Voxel Studio open/close wiring, open-files
tabs, prefab save/load with markers, dirty-tab confirmation, pack-save hidden server restart,
camera/light restoration). `tests/occlusion_test.gd` (32 checks)
covers exact clipping, all 8 slope orientations, inner shells/closed cells, the isolated fast
path, cross-volume consistency, determinism and translucent voxel surfaces/occlusion; `tests/world_streaming_test.gd` (58 checks)
covers multi-observer streaming, observer moves/unloads, node-targeted observers, the remote
chunk source request/supply flow and cross-chunk occlusion reconciliation/edit/cache reuse;
`tests/extensibility_test.gd` (117 checks) covers custom content types (registration, CRUD,
validation, builders, snapshot, hash/zip, reload, file helpers), the VoxelCreator page registry
and `VoxelCreatorPage` lifecycle, `VoxelCreatorSchemaPage` field types/CRUD/signals, studio
custom page registration and the demo "Biomes" page; `tests/shared_foundation_test.gd` (41
checks) covers the Erelia/Vaylora shared base (two-game pack/model/animation sharing, model
cache and snapshot spawning, prefab runtime transforms/placement/markers, game-layer
data-driven terrain supplied through the external generator and removal of legacy VoxelWorld
terrain APIs); `tests/visual_test.gd` (44 checks) covers the generic visual entity catalogue/pages/previews; `tests/generator_test.gd` (101 checks) covers the generic pass pipeline and example game passes (context, passes, column cache/eviction, example game-layer passes (`MiniDataTerrainPass` profiles/rules, `MiniBiomePass` biome selection/surface/tree density, `MiniPrefabPlacementPass`/`MiniPrefabScatterPass` filters/variants/jitter/markers + biome density chance + anchor markers, `MiniCavesPass`/`MiniOreVeinsPass`/`MiniReplacePass`), prefab buffer buckets/spill/eviction, anchor placement (rotation/priority/opt-out/placement pass/scatter reach), negative-Y generation/streaming, attached streaming, demo pipeline using all pack biomes); `tests/script_test.gd` (18 checks) covers the generic `VoxelScriptRunner` (validation,
directory loading, timeline ordering, context merge, registered actions, unknown-action
errors, stop payloads) and the example server scripts on a real host session + remote client
(control/camera lock, replicated `voxel_script` payloads, server-side forced movement of all
players); `tests/multiplayer_test.gd` (61
checks) runs real ENet dedicated/listen-server integration with client subprocesses,
including a multi-world dedicated server (parallel worlds, per-world journals/cells, client
world switch with config/chunks/journal transfer) and server-authoritative player-state
transport (ignored client positions/`player_state`, `set_player_state` push and owner
reconciliation signal);
`tests/save_load_test.gd` (60 checks) covers save slots, multi-world capture/selection/restore, legacy save migration, journal replay, the full demo solo
server-authoritative move/correction → save→load→menu flow and a player-hosted main + client
subprocess (replication, proxies, server-side teleport/reconciliation, host save from the
authoritative player state). `tools/validate.gd` validates the
bundled starter pack; `tools/capture.gd` renders screenshots of the game, content pages and
studio prefab documents (`--page`, `--tps`, `--prefab`, `--inventory`, `--marker-dialog`,
`--prefab-demo`; windowed with Xvfb + software Vulkan in CI-like runs).
