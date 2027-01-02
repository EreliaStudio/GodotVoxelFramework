# Changelog

All notable changes to the Godot Voxel Framework are recorded here.

## [0.52.6] — 2027-01-02

- **Model creator page**:
  - The slot sphere selected in the 3D preview (while the **Attacher** menu is open) is
    highlighted in light blue (`#7DD3FC`) with its label tinted accordingly; closing the
    menu restores it to yellow.
  - The **Attacher** menu also lists the parts already attached to the selected slot at the
    end, each with a trash icon to remove that node (and its descendants).
  - The part transform gizmo stays centered on the slot anchor (root parts use the model
    anchor); rotation orbits the part around that slot anchor and the gizmo remains on the
    slot after translating the part. Keyboard shortcuts: **R** = Pivoter, **T** = Déplacer,
    **E** = Échelle.
- Tests: full suite **1135 assertions** green; version 0.52.6.

## [0.52.5] — 2027-01-02

- **Model creator page**:
  - Every part slot is displayed in the 3D preview as a clickable yellow sphere (drawn
    through parts) with its slot name. Clicking a slot opens the **Attacher** context menu;
    choosing a part adds a child node on that slot with its anchor aligned on the slot
    (zero local position/rotation, unit scale).
  - Clicking a part mesh in the preview selects its node, hides the slot spheres and shows a
    transform gizmo with **Déplacer / Pivoter / Échelle** mode buttons; dragging axes/rings/
    handles edits the node position, rotation and scale live. Clicking empty space
    deselects and restores the spheres.
  - Removed the per-model counter line, the hierarchy placeholder messages and the bottom
    descriptive paragraph from the inspector.
- Tests: full suite **1129 assertions** green; version 0.52.5.

## [0.52.4] — 2027-01-02

- **Voxel slot animation**: removed the **Animation flipbook** checkbox — every slot is
  always animated and simply exposes **Frames** (default 1), **Pas** and **Durée (ms)**.
  Single-frame slots are stored as a 1-frame animation; validation now accepts
  `frame_count >= 1`. Frames/Pas/Durée reject zero or negative input (minimum 1, clamped on
  typing and on commit).
- Tests: full suite **1120 assertions** green; version 0.52.4.

## [0.52.3] — 2027-01-02

- **Voxel creator page**:
  - Removed the two descriptive helper paragraphs from the right inspector
    (« Un voxel = … » and « Frames consécutives… ») to keep the creator free of onboarding
    text.
  - Removed the **Étendue** (tile span) row: slots are edited as single-tile sprites
    (`tile_span` remaining runtime data stays backward compatible).
  - **Tags** now render as editable rows (one tag field + danger trash button per row) with
    a centered light-blue **Ajouter un tag** primary button below the list.
- Tests: full suite **1115 assertions** green; version 0.52.3.

## [0.52.2] — 2027-01-02

- **Configurable studio header**: `VoxelStudio.studio_title` / `studio_subtitle` and
  `set_studio_header(title, subtitle)` let host games customise the top-left header.
- **Cleaner creator header**: the « + Prefab » button is now labelled « Nouveau prefab »,
  and the active page title is hidden when it duplicates the active group title (e.g.
  Accueil) along with its separator.
- Tests: full suite **1111 assertions** green; version 0.52.2.

## [0.52.1] — 2027-01-02

- **Creator display resolution + key-mode consistency**:
  - Added `VoxelContentPack.content_display_name`, `make_content_display_key`,
    `make_content_display_name` and `ensure_display_name_key`. Schema-page `content_ref`
    and `map` reference dropdowns now show resolved names with ids (custom `name_key` and
    built-in `name` keys), and document-bar « Ouvrir » menus resolve display names.
  - Built-in pages (Matériaux, Forme, Collision, Voxel, Partie, Modèle, Animation) and the
    visual entity page resolve translation keys in their entry menus, reference selectors
    and previews; in key mode the name label reads « Clé du nom ».
  - In key mode, new and duplicated built-in/schema entries auto-generate
    `content.<type>.<id>.name` (and `.description` for entities) keys, ensure them in every
    locale file and copy translations from the source key on duplicate. Edited name keys
    are ensured on commit.
  - French UI polish: Partie page labels now use « ancrage » / « EMPLACEMENTS
    D'ARTICULATION » (data ids remain `anchor_N`), the part info line wraps cleanly, and
    the Voxel selector is labelled « Forme de rendu ».
- Docs: `docs/EXTENDING_CONTENT.md`, `docs/STUDIO.md`, `docs/MINI_MINECRAFT_SCREENS.md`.
  Tests: extensibility **139** (+2), full suite **1110 assertions** green. Version 0.52.1.

## [0.52.0] — 2027-01-02

- **Generic translation catalogs (`VoxelTranslations`, key mode)**:
  - New data-only locale catalogs under `<pack>/locales/<locale>.json` (`fr.json`, `en.json`
    by default) exposed as `VoxelContentPack.translations`; loaded on `load_dir`, saved on
    `save()` (empty catalogs do not create files unless keys were added).
  - APIs: `ensure_key`/`ensure_keys` (auto-add missing keys with empty values to every
    locale), `set_translation`, `get_text`, `resolve` (fallback to key), `format_key` /
    `format_template` with std::format-style positional placeholders `{0}`, `{1}` and
    escaped `{{`/`}}`, `seed_from_dir`, `locale_ids`, `keys`.
  - `VoxelTranslations.key_mode` (disabled by default for the sample game, enabled by game
    layers such as Vaylora): `VoxelContentPack.save()` collects referenced display keys
    (built-in top-level `name`, custom top-level `name`/`description`, recursive `*_key`
    fields) and auto-adds them to every locale file.
  - Docs: `docs/EXTENDING_CONTENT.md` translation section. Tests: extensibility **137**
    (+6). Version 0.52.0.

## [0.51.0] — 2027-01-01

- **Grouped creator page navigation** (no more truncated tab strip): `VoxelCreator.register_page()`
  accepts optional `group`, `group_title` and `group_order` metadata. The creator header
  renders one compact button per group — a direct button for single-page groups, a
  radio-checked menu for multi-page groups — followed by the active page title. Built-in
  pages and the visual entity catalogue page share the **Visuels** (`assets`) group (order
  40); custom pages without `group` default to the **Jeu** (`game`) group. New
  `get_page_groups()` returns the ordered groups with their pages; `get_page_specs()` now
  exposes the group metadata. Active group buttons get a clear accent style.
- **Studio API**: new `VoxelStudio.open_content_document()` opens the studio directly on the
  content pack document (even when a prefab tab was active) and returns the `VoxelCreator`;
  `open_studio()` behaviour is unchanged.
- Docs: `docs/EXTENDING_CONTENT.md` (page descriptor groups + grouped navigation),
  `docs/STUDIO.md` (content tab navigation), `README.md`.
- Tests: extensibility **131** (+13), full suite **1102 assertions** green; version 0.51.0.

## [0.50.1] — 2027-01-01

- **Voxel Creator scrollable tab bar**: the creator header now hosts its page tabs in a
  horizontal `ScrollContainer` and scrolls the active tab into view. Games with many custom
  pages no longer force the creator shell wider than the viewport, keeping the inspector panel
  and action buttons fully visible. Extensibility tests: **118** (+1), full suite **1089
  assertions** green; version 0.50.1.

## [0.50.0] — 2027-01-01

- **Chunk mesh/collision pipeline performance pass** (no API break):
  - **Worker-pool initial chunk meshing + collision**: with `worker_threads > 1`,
    `supply_chunk_volume` now publishes the volume immediately (chunk is loaded, streaming,
    neighbours and edits see it) and queues its initial occlusion-mesh + greedy-collision job on
    the worker pool instead of meshing synchronously on the main thread. Workers return
    `CollisionBuildResult` data; Godot nodes/resources are still created on the main thread.
    With 1 worker or no active pool the path stays synchronous. Benchmark on a dense 16³ mixed
    chunk: main-thread `supply_chunk_volume` call 2.66 ms → 0.02 ms with 2 workers (mesh/collision
    work moves off-thread).
  - **Collision cache**: dense voxel→shape lookup table, fast collision-only signature over
    non-empty cells, volume/spec version fast path (neighbour-only remeshes skip signature
    scanning), collision data passed straight from workers, and shared `BoxShape3D` resources
    cached by box size.
  - **Boundary masks + targeted edits**: each chunk caches 6 boundary solid flags; streaming
    reconciliation/unload uses them instead of rescanning layers; edits only recompute touched
    boundary planes and no longer dirty solid-boundary neighbours for interior edits.
  - **Mesher/mesh application**: cached `has_geometry` per cell template, reusable cell-template
    scratch buffer per mesher thread, single-pass chunk surface stats, raw-pointer packing for
    mesh/collision/volume arrays, and reusable `MeshInstance3D` nodes on remesh.
  - **Registry/lights**: cached material render groups in `VoxelRegistry`; `VoxelLightManager`
    skips chunk export/rescan when `volume_version` is unchanged and caches normalized light
    profiles per voxel id.
  - Tests: voxel slice **86** (+1), streaming **60** (+2), full suite **1088 assertions** green;
    version 0.50.0.

## [0.49.0] — 2027-01-01

- **Animation timing settings + infinite scrollable timeline**: each animation now exposes a
  **Frame** duration (finest grid unit, Shift snap) and a **Step** duration (timeline column
  and default snap) in its settings; existing clips default to 0.05 s / 0.25 s. The fixed
  manual duration field is replaced by an **auto-computed duration** derived from the
  furthest key (runtime `duration` stays in sync), removing the old 20 s cap.
- **Click and drag directly on articulation lanes**: the dope sheet is now a scrollable
  timeline (mouse wheel or horizontal scrollbar, auto-extending to the right as far as
  needed) with major step columns and fine frame grid lines. Clicking a lane at an instant
  creates or selects a key at that instant (sampling the current pose), shows the whole-body
  pose and the transform gizmo; dragging a key dot horizontally moves its time with step
  snapping (Shift = frame snapping); a new **Clé de pose complète** button snapshots every
  articulation at the current instant.
- Contract suite **371 assertions** (+4), full suite **1085 assertions** green; version
  0.49.0.

## [0.48.0] — 2027-01-01

- **Animation keyframe 3D transform gizmo**: clicking a timeline key dot (or a key row in
  the inspector) now immediately shows the model posed at that key time and displays a
  viewport gizmo on the corresponding articulation/node. Rotation tracks show X/Y/Z
  rotation rings, translation tracks show axis arrows and scale tracks show scale handles;
  hover and drag highlight the active axis. Dragging edits the selected key value live
  (translation, rotation degrees or scale multiplier) while keeping the preview pose, the
  timeline playhead and the inspector value fields synchronized; the playhead snaps to the
  key time when a drag starts. Added contract tests for scale/rotation gizmo visibility and
  translation drag editing: contract suite **367 assertions** (+3), full suite **1081
  assertions** green; version 0.48.0.

## [0.47.0] — 2027-01-01

- **Animation dope sheet under the timeline**: the playback bar is unchanged, and directly
  below it a new **ARTICULATIONS** panel lists one lane per articulation/track with a
  colored dot at each keyframe time (rotation cyan, translation amber, scale green) plus a
  time ruler and cursor synced with playback/scrubbing. Clicking a dot selects the matching
  track and key in the right inspector (and jumps the playhead to that key time); clicking
  anywhere else on a lane scrubs the playhead time; hover shows key time/value/interpolation
  in a tooltip. Selected lane and dot are highlighted. Contract suite **364 assertions**
  (+3), full suite **1078 assertions** green; version 0.47.0.

## [0.46.1] — 2027-01-01

- **Contextual Voxel editor shortcuts**: the icon-only open buttons beside the render shape,
  collision and material selectors now resolve the current selector value at press time.
  Existing entries open directly in the corresponding editor (`ShapePage`, 
  `CollisionShapePage` or `MaterialPage` selected to that exact id); empty or missing
  entries create and open a new file in that editor instead. Added `open_entry_or_new(id)`
  helpers on those pages; contract suite **361 assertions** (+1), full suite **1075
  assertions** green; version 0.46.1.

## [0.46.0] — 2027-01-01

- **Partie anchor list redesign**: articulation slots/anchors are listed as rows showing the
  anchor name + its position relative to the part, each with an icon-only trash button
  (tooltip « Retirer l'anchor ») removing that specific row. The old side-by-side text
  buttons are replaced by one full-width primary **Ajouter anchor** button below the list;
  new anchors are named `anchor_1`, `anchor_2`, … and the selected anchor still exposes
  name/position/rotation fields below.
- **Voxel editor shortcuts are icon-only buttons beside the rows**: the render shape,
  collision and material selectors each get a compact icon-only « open » button on the same
  line (tooltips Ouvrir l'éditeur Forme / Collision / Matériaux), replacing the three
  full-width text buttons underneath.
- Contract suite **360 assertions** (+2), full suite **1074 assertions** green; version
  0.46.0.

## [0.45.1] — 2027-01-01

- **Map field row remove buttons are icon-only trash buttons** (tooltip « Retirer ») instead
  of text buttons, matching the icon-only document-bar/action style and keeping entity
  animation rows compact. Visual test assertion updated to check the icon-only trash button;
  counts unchanged (**358 contract / 54 visual / 1072 total**), version 0.45.1.

## [0.45.0] — 2027-01-01

No left panel in creator pages; entity animations become a free key → animation dictionary.

### Changed

- **No left list/inspector panel anywhere in the Voxel Creator**: added the shared
  `VoxelDocumentBar` (`runtime/creator/document_bar.gd`) — an icon-only **« Ouvrir … »** menu
  with radio-checked current entry plus icon-only Nouveau/Dupliquer/Suppr./contextual actions
  and tooltips. `Matériaux`, `Voxel`, `Animation` and all `VoxelCreatorSchemaPage` pages
  (Biomes, Entités, custom types) now use it above a full-width preview with the minimal
  inspector on the right, like Forme/Collision/Partie/Modèle. `VoxelCreatorPage.make_standard_layout()`
  is now a 2-column center/right layout (no `left`/`left_panel`).
- **Entity animations are no longer hardcoded roles**: entity data now stores a free
  `animations` dictionary `{ "key": "animation_id" }`. The Entités inspector no longer lists
  six fixed role dropdowns; the generic `VoxelCreatorSchemaPage` gains a **`map`** field type
  (dynamic string key → content reference rows with add/remove buttons) used for entity
  animations. Validation rejects non-dictionary maps, empty/duplicate keys, missing animation
  values and unknown animation ids; the builder strips the legacy `animation_*` fields.
- **`VoxelVisualEntity` key API (breaking)**: `play_animation(key, restart)` plays the
  animation mapped to any free key and emits `animation_changed(key, animation_id)`;
  missing/unknown keys log a strict engine error (`push_error`; GDScript has no catchable
  throw) and return false. `has_animation(key)` / `get_animation_id(key)` probe safely;
  `set_move_velocity` uses the conventional `idle`/`walk`/`run` keys only when present.
  Removed `ROLE_FIELDS`, `play_role`, `get_role_animation`, `play_idle/walk/run/attack/hurt/death`,
  `current_role` and `role_changed`; example seeds (`golem_sentinel`, `statue_guardian`) and
  showcase calls migrated to the `animations` dictionary.
- Docs updated (`STUDIO.md`, `VOXELS_AND_MODELS.md`, `VISUAL_CONTENT.md`, `ARCHITECTURE.md`,
  `EXTENDING_CONTENT.md`, `COMMON_FOUNDATION.md`, `PROJECT_SKELETON.md`, README, screens),
  version **0.45.0**.

### Tests

- Contract suite **358 assertions** (+3): Matériaux, Voxel and Animation pages have no left
  list and expose icon-only document bars with their « Ouvrir … » menus. Extensibility suite
  checks the schema page document bar (no left list) and the **Entités** visual suite now
  covers the free animation map validation/UI/add-row, strict missing-key error, legacy field
  removal and example seeds (**54 assertions**, +10). Full suite **1072 assertions** green.

## [0.44.0] — 2027-01-01

Grid occlusion behind edited parts, viewport-first Modèle page, grouped part atlas faces.

### Fixed

- **Ground grid no longer draws across the edited part/shape**: the shared sketch workspace
  (`VoxelSketchWorkspace`) now renders the ground grid with the new depth-masked overlay shader
  `shaders/grid_overlay.gdshader` (samples the Forward+ opaque depth texture and discards any
  grid pixel covered by preview geometry). Grid lines stay visible around the model but never
  pass in front of parts/shapes/slots, even when the grid plane is geometrically closer to the
  camera (e.g. the arm in Partie).
- **Coplanar part fragments grouped in the texture atlas**: touching coplanar faces that remain
  separate fragments (such as the four rectangles of the head front around the recessed visor
  opening) are packed together as one logical group block preserving their relative 2D layout,
  instead of being scattered across the sheet. The head front now occupies one 80×80 block at
  64 px/u (left/right strips, top/bottom panels and the visor gap in place), making external
  repainting coherent; shelf packing still packs groups and single faces with gutters and grows
  the atlas when needed. Starter part textures regenerated (`head`, `anvil`, `leg` changed).

### Changed

- **Modèle page is viewport-first**: removed the left « Modèles 3D » list panel. A compact
  document bar above the full-width 3D preview exposes an icon-only **Ouvrir un modèle** menu
  plus icon-only actions (Nouveau, Dupliquer, Suppr., Ouvrir l'éditeur Partie); the minimal
  right inspector keeps properties, node hierarchy and add-node controls, with the animation
  preview bar below the viewport.

### Tests

- Contract suite **355 assertions** (+3): grid overlay shader is a depth-masked ShaderMaterial,
  Modèle page has no left list and exposes the « Ouvrir un modèle » document bar, and the head
  front four fragments form one 80×80 atlas group preserving their relative layout without
  overlapping other face rects. Full suite **1059 assertions** green; docs/version 0.44.0.

## [0.43.0] — 2027-01-01

Merge coplanar CSG fragments into clean part faces.

### Fixed

- **Part baking face cleanup**: `VoxelModelPart::_bake_polygons()` now merges coplanar connected
  CSG fragments (same plane/slot) back into maximal simple planar faces using a 2D boundary
  graph with T-junction splitting, opposite-edge cancellation, collinear vertex simplification
  and ear-clipping validation; groups with holes or ambiguous boundaries safely fall back to
  their original fragments. Two stacked 1×0.5×1 boxes now bake as one clean 6-quad cube
  instead of split fragments; the starter **anvil** drops from 73 to 38 polygons, **arm** from
  24 to 12, **head/leg** from 22 to 14 — the remaining non-square faces are real rectangular
  faces (sized proportionally in the new texture atlas), not deformation.
- **Mesh triangulation** for part faces now uses `csg_polygon_triangulate_indices` (ear
  clipping for merged concave L-shapes) instead of a convex fan.
- Starter part PNG textures regenerated for the merged faces; contract test added for
  coplanar face merging (352 contract assertions, full suite **1056 assertions** green);
  docs/version 0.43.0.

## [0.42.0] — 2027-01-01

Variable-size part texture rects driven by pixels per unit.

### Added

- **`VoxelModelPart.pixels_per_unit`** (default 64 px/unit, clamped 4–512, persisted in part
  JSON as `pixels_per_unit`). Each baked face now gets a texture rectangle whose pixel size is
  computed from the face's real 3D width/height (orthonormal in-plane frame) multiplied by
  the density — smaller/larger and non-square faces get correspondingly smaller/larger or
  non-square rects instead of uniform square cells, removing texture deformation. Rects are
  shelf-packed with gutters into a square atlas; the atlas grows (power-of-two up to 4096)
  when needed to preserve the requested density, and scales down only if it cannot fit the
  maximum canvas. Mesh UVs are generated from the same face frames and packed rects, and
  `get_bake_info()` now reports `texture_size`, `pixels_per_unit`, `requested_pixels_per_unit`
  and `face_rects` (Rect2i list) instead of uniform `sheet_cols/sheet_rows`.
- **Partie editor setting**: **Pixels / unité** spin box (4–512, step 4, default 64) in the
  generated-texture section; changing it persists to the part JSON, regenerates the PNG
  automatically and updates the info line (`atlas 512×512 · 64 px/u`). New parts default to
  64; starter parts include `pixels_per_unit: 64` and their bundled PNG textures were
  regenerated with the variable-size packing.
- **Tests**: contract suite 351 assertions (+5) covering variable non-square face rect
  sizes, proportional mesh UV spans, pixels-per-unit scaling, new-part default 64 and the
  Partie setting persistence/reporting; full suite **1055 assertions** green.
- Docs/version 0.42.0.

## [0.41.0] — 2027-01-01

Text-labelled inspector action buttons.

### Changed

- **Forme stroke inspector**: the delete action is now a full-width text button
  **« Supprimer le trait »** (danger style, tooltip keeps the Suppr shortcut) instead of an
  icon-only trash button; the face inspector's deselect action is likewise a text button
  **« Désélectionner »** (Échap tooltip).
- **Partie inspector**: slot actions are text buttons **« Ajouter un slot »** /
  **« Supprimer le slot »**; texture actions are a 2×2 grid of text buttons
  **« Copier le chemin »**, **« Régénérer »**, **« Recharger »**, **« Exporter »** (tooltips
  preserved) instead of icon-only buttons.
- **Drawing interface unchanged**: Sélection/Crayon/Rectangle/Cercle/Pousser-Tirer,
  Annuler/Rétablir, aimant, Réglages, document bar actions and Pousser/Tirer Valider/Annuler
  remain icon-only with tooltips/shortcuts.
- **Tests**: contract suite 346 assertions (+1), full suite **1050 assertions** green;
  docs/version 0.41.0.

## [0.40.0] — 2027-01-01

Sketch-only validity and cleaner stroke inspector fields.

### Changed

- **Sketch-only validation**: shapes/collision shapes that contain only sketch strokes/faces
  are no longer reported as errors by `VoxelContentPack.validate()` (the kernel's "aucune
  face" error is ignored while the `sketch` layer has content). The Forme/Collision inspector
  displays a green **« Esquisse valide. »** instead of the red error until a face is extruded;
  the top-right pack status stays valid during sketching.
- **Stroke inspector fields**: removed the visible `X` / `Y` / `Z` prefixes inside the three
  endpoint text fields (order remains X, Y, Z; tooltips keep the axis name), keeping the point
  label, fields and lock on one line.
- **Tests**: contract suite 345 assertions (+1), full suite **1049 assertions** green;
  docs/version 0.40.0.

## [0.39.0] — 2027-01-01

Stroke-first snapping and segment splitting on point placement.

### Changed

- **Snap priority**: pencil hover/placement now tries existing sketch vertices first, then
  existing strokes (projected closest point on the segment), and only falls back to the grid
  snap when no stroke is nearby (grid snapping still follows the magnet toggle). Stroke
  snapping works both with the magnet on and off.
- **Segment splitting**: placing a new point on an existing segment splits that old segment
  into two strokes at the snapped point (the new stroke then attaches to the new shared
  vertex); if the new stroke is rejected (too short/duplicate), the split is rolled back so
  the sketch layer stays unchanged.
- **Stroke inspector layout**: each point row keeps the point label (`Point 1` / `Point 2`),
  the three `X`/`Y`/`Z` fields and the lock button on the same line.
- **Tests**: contract suite 344 assertions (+3) covering stroke-over-grid snap priority,
  exact segment splitting on point placement and grid fallback; full suite **1048
  assertions** green. Docs/version 0.39.0.

## [0.38.0] — 2027-01-01

Pencil edge strokes with automatic planar faces, stroke inspector and sketch-face extrusion.

### Added

- **`VoxelSketchLayer`** (`runtime/creator/sketch_layer.gd`): persistent sketch topology
  (vertices with per-point locks, strokes with a support plane/slot, planar faces) serialized
  as a top-level `sketch` key in shape/collision/part data. After every stroke it rebuilds
  planar faces with a half-edge planar traversal: closed coplanar loops create faces, a
  stroke cutting an existing sketch face splits it into two faces, deleting the cutting stroke
  merges them back, and deleting a stroke removes its dependent faces. Add-stroke splits an
  existing edge when an endpoint lands on it. Supports endpoint/edge snapping, XYZ endpoint
  edits constrained to the support plane, per-endpoint locks, length (moves the unlocked point
  along the segment), angle in the support plane (+X→+Z on the ground/sloped plan, +Y→+Z
  fallback on a vertical YZ plane without X), and collapse-to-segments.
- **Crayon = edge tool** in the shared workspace (Forme, Collision, Partie): click-by-click
  stroke chains, double-click/Enter ends the chain, Escape cancels, no automatic header switch
  to Pousser/Tirer. Sketch faces are drawn filled/outlined; strokes are drawn and highlighted
  when selected; Delete/Suppr removes the selected stroke. Clicking a stroke in Sélection
  opens the **Forme stroke inspector** (Point 1 / Point 2 XYZ + lock buttons, Longueur, Angle,
  angle reference, plane label, delete button).
- **Pousser/Tirer on sketch faces**: combined solid + sketch face picking in Forme, Collision
  and Partie. Extruding a sketch face removes the old sketch face and its non-shared strokes
  so only the solid volume remains (shared edges needed by adjacent sketch faces are kept).
  A negative extrusion that would collapse the entire volume back onto its origin plane
  clears the solid and converts the boundary edges into sketch segments in reverse order on
  that plane. Sketch faces work from an empty solid (positive prism) and on existing solids.
- **Tests**: contract suite 341 assertions (+19 from 0.37.0), covering open stroke chains,
  automatic faces, JSON persistence, undo/redo, stroke inspector values/locks/length/angle,
  X→Z and YZ angle references, cutting-stroke split/merge, edge-midpoint split, sketch-face
  extrusion consuming strokes, collapse restoring reversed segments on the origin plane,
  and updated Collision/Partie stroke flows; full suite **1045 assertions** green.
- Docs/version 0.38.0.

## [0.37.0] — 2027-01-01

Rectangle and Circle drawing tools + page settings with hierarchical ground grid.

### Added

- **Shared SketchUp workspace — Rectangle (R) and Circle (C) tools** (`VoxelSketchWorkspace`):
  - **Rectangle**: place a first corner then the opposite corner on any visible face or on the
    y=0 ground plane; live rectangle preview/fill with dimensions in the status bar; closes
    into the existing **Pousser/Tirer** profile pipeline.
  - **Circle**: place the center then drag/release (or click twice) to set the diameter on a
    face or y=0; live N-gon preview/fill, radius line and diameter readout; default **32
    points**, configurable 3–64 in the page settings; the setting applies to future circles
    only (existing geometry is never modified).
  - New icon-only toolbar buttons (`rectangle.svg`, `circle.svg`) with tooltips and R/C
    shortcuts; `VoxelPreviewStage` now emits `pointer_released` for click-drag-release.
- **Page settings panel** (gear button, stays available while modeling): circle point count
  (3–64, default 32) and ground grid controls — visibility, thin-line step (0.01–0.10,
  default 0.05, also drives the magnet snap step and its tooltip), overflow around the
  modeled space (default 0.20) — plus a 2D `GridPreview` visual showing the same line
  hierarchy and overflow.
- **Always-visible hierarchical ground grid**: thin lines at the grid step, medium lines
  every 0.1, bold lines at multiples of 0.5 (0 / 0.5 / 1 on the unit cube), default 0.7 half
  extent (0.5 cube + 0.2 overflow) on Forme/Collision and open-ended grid lines with no
  outer boundary square; Partie keeps a coarser grid (0.25 thin / 0.5 medium / 1.0 bold over
  3.0 + 0.2 overflow). Grid is visible in every tool (Sélection, Crayon, Rectangle, Cercle,
  Pousser/Tirer) and depth-tested under the model.
- **Tests**: contract suite now 322 assertions (+23) covering grid hierarchy/overflow/
  visibility, settings panel, circle point count affecting future circles only, rectangle on
  y=0 and on a face, circle drag-release and click-click flows; full suite **1026
  assertions** green. Docs/version 0.37.0.

## [0.36.0] — 2027-01-01

Remove all legacy modeling APIs, wrappers and hidden controls.

### Removed

- **C++ legacy extrusion kernels**: `VoxelShape.extrude_face(index, depth)`,
  `VoxelShape.extrude_profile(face_index, profile, depth)` and
  `VoxelCollisionShape.extrude_face(index, depth)` (bindings, declarations, implementations)
  and the now-dead `point_in_convex_polygon` helper in `voxel_mesh.*`. Geometry editing uses
  `push_pull_profile` / `push_pull_profile_with_holes` through Crayon + Pousser/Tirer.
- **Shape page**: `_apply_extrude`, `_apply_hole`, `_on_reset_cube` legacy wrappers.
- **Collision page**: hidden `LegacyInputs` control (`_init_legacy_inputs`, `_hidden_vec3`,
  `_vec_from_spins` and hidden box/prism spin fields), `_apply_add_box`, `_apply_subtract_box`,
  `_apply_add_prism`, `_apply_extrude`, `_apply_hole`, `_on_reset_cube`, plus the dead
  `_import_select` option and `_refresh_import_options` / `_on_import_pressed` helpers.
- **Part page**: hidden `LegacyFormControls` container, form list/property/summary widgets and
  methods (`_rebuild_forms_list`, `_form_changed`, `_rebuild_form_props`,
  `_update_form_summary`, `_labeled`, `add_form`, `_on_delete_form`, `_selected_form`).
  Parts are authored only with Crayon + Pousser/Tirer; existing CSG box/prism forms in part
  data still bake.
- **Tests**: contract tests rewritten for the workspace-only creator and now assert the
  legacy methods/nodes/kernels are absent (`299 contract assertions; full suite 1003
  assertions`); collision kernel tests use `add_box` / `subtract_box` instead of
  `extrude_face` (same 85 voxel-slice assertions).
- Docs updated to remove legacy helper mentions (README, ARCHITECTURE, STUDIO,
  VOXELS_AND_MODELS, CONTENT_PACK, VOXEL_VERTICAL_SLICE, VISUAL_CONTENT,
  PROJECT_SKELETON, MINI_MINECRAFT, MINI_MINECRAFT_SCREENS, addon README); version 0.36.0.

## [0.35.0] — 2026-12-31

Hole-aware Pousser/Tirer: pushing a face with holes no longer needs a guard.

### Changed

- **`VoxelShape.push_pull_profile_with_holes(profile, holes, normal, depth, slot)`** (bound
  to GDScript): validates the outer profile and each hole loop (coplanar, simple, inside
  outer, non-intersecting), builds the ring prism as `outer prism - hole prisms`, then
  unions/subtracts it with the shape; coplanar merge restores top/bottom hole faces. A
  negative push on a tube top ring by `-0.2` lowers the ring (y=1 → 0.8), preserves the
  opening and volume drops 0.84 → 0.672 (10 faces, top hole face kept); positive depth on a
  free profile (y=0.5, +0.2) extrudes a closed ring prism (10 faces, volume 0.168).
- **Pousser/Tirer on hole faces** now works instead of showing the 0.34.0 guard: workspace
  stores `_push_holes` from the picked face, draws outer + hole outlines in the push preview,
  and passes hole loops as a 5th `holes` argument to `build_candidate`/`commit_profile`
  (optional/default `[]` on Collision/Partie hosts). Shape page previews/commits via
  `push_pull_profile_with_holes`; `extrude_face`/`extrude_profile` legacy direct extrusion
  on a hole face remains rejected with an explicit message.
- Removed the temporary "face à trou : dessinez un profil avec le Crayon" guard; Crayon
  profiling remains available and unchanged.
- Tests: `tests/tests.gd` +2 net checks (**303 contract assertions; full suite 1007
  assertions**) replacing the guard check with workspace push start/candidate preview on a
  hole face, hole-preserving lowered tube commit (volume/y/hole checks) and ring-prism
  kernel extrusion.
- Docs updated (README, ARCHITECTURE, STUDIO, VOXELS_AND_MODELS, CONTENT_PACK,
  VOXEL_VERTICAL_SLICE, MINI_MINECRAFT, MINI_MINECRAFT_SCREENS, addon README); version
  0.35.0.

## [0.34.0] — 2026-12-31

Faces with holes: the tube top/bottom rings become single hole faces with hole-loop UV editing.

### Added

- **Faces with holes** (`VoxelShape` polygon dict `holes: [{positions, uvs}]`): validation
  (simple loops 3–32 vertices, coplanar, holes strictly inside the outer loop,
  non-intersecting, max 8 holes, UVs in `[0,1]`), `get_polygon()` returns `holes`,
  `set_face_uv()` addresses outer + hole vertices sequentially, `get_face_triangles()`
  ear-clips outer minus holes (square ring: 8 triangles), `build_preview_mesh()`/CSG/
  registry/mesher bake hole faces as triangles with UVs preserved, and `shape_to_dict`/
  `shape_from_dict`/`set_shape_data` (Undo) preserve holes.
- **Coplanar CSG merge**: after CSG operations, coplanar pieces sharing plane/slot/name are
  merged back into maximal planar faces via boundary-graph reconstruction (T-junction edge
  splitting, opposite-edge cancellation, loop tracing, collinear+linear-UV simplification,
  hole containment). A tube (profile pushed through at depth `-1` or `subtract_box`) now
  yields 10 logical faces: 2 faces with holes (top/bottom ring), 4 outer walls, 4 inner
  walls (32 triangles, 8 per ring face). Conflicting-UV groups safely stay split.
- **Shared C++ hole triangulation helpers** in `voxel_csg.*`:
  `csg_triangulate_face_with_holes` (visible bridge insertion + ear clipping + area check)
  and `csg_face_with_holes_is_valid`.
- **Forme inspector / UV editor / 3D overlay**: `VoxelUvEditor` supports `loop_sizes`
  (outer + hole loop outlines, 8 hole-aware triangles, numbered hole points); `_collect_faces`
  exposes `holes`, `all_positions`, `loop_sizes`; info line shows `8 sommets · 1 trou · 8
  triangles · aire 0.8400`; hole vertices are editable via drag or U/V fields and persist in
  shape JSON; face picking excludes hole interiors (ring click selects the hole face, opening
  click does not); hole-hole and outer-loop outlines/numbering are rendered (outer 1–4, hole
  5–8, hole labels placed on the hole side); Pousser/Tirer on a hole face is blocked with a
  hint so the opening is not filled.
- **Collision copy** triangulates hole faces when copying render geometry to collision
  (opening stays empty).
- **Tests**: `tests/tests.gd` +11 checks (**301 contract assertions; full suite 1005
  assertions**) covering merged tube faces (10 faces, 2 hole faces), hole validation/reject
  outside hole, JSON/Undo hole round-trip, 8-triangle ring triangulation, hole UV edit +
  tile offset bake, collision copy triangulation, 38-triangle covered tube mesh, 8-point hole
  face inspector + UV loops, ring/opening picking, hole vertex persistence and the
  Pousser/Tirer hole guard.
- New screenshot `docs/screenshots/creator-shape-hole.png`; refreshed `screens-overview.png`;
  docs updated (README, ARCHITECTURE, STUDIO, VOXELS_AND_MODELS, CONTENT_PACK,
  VOXEL_VERTICAL_SLICE, MINI_MINECRAFT, MINI_MINECRAFT_SCREENS, addon README); version
  0.34.0.

## [0.33.0] — 2026-12-31

Through-hole / tube shapes validated end to end (CSG, UV editor, chunk mesher, overlay).

### Changed

- **Tube / through-hole shapes**: pushing a profile through the full cube (`depth = -1.0`)
  carves a valid closed tube (square hole: 20 convex faces, 4 inner-wall faces, volume
  0.84, hole center outside material). Ring faces on top/bottom are split into convex quads
  with continuous UVs; the 4 hole walls are classified as inner-shell faces (vertices not
  all on a unit-cube plane) and rendered with the chosen slot tile (e.g. `side`).
- **Chunk mesher inner-shell validation**: an isolated tube emits 40 triangles (outer shell
  + 4 inner walls); under a covering neighbour the inner walls stay emitted and the
  neighbour bottom keeps the opening cap (44 triangles); with six full neighbours the hole
  is fully enclosed and its inner walls are skipped.
- **Face inspector / overlay for tubes**: all 20 tube faces are listed and editable; a
  visible inner wall can be clicked through the opening (top-down orbit) and opens its
  4-point UV inspector. Vertex dots/labels are now **depth-tested** (`no_depth_test =
  false`), so selecting a hidden inner wall no longer draws its numbers/dots through the
  outer solid. Refreshed `docs/screenshots/creator-shape-face.png`.
- Tests: `tests/tests.gd` +8 checks (**290 contract assertions; full suite 994
  assertions**) covering full-depth profile push tube validation, inner-wall UV slot offset
  with edited UVs, isolated/covered/enclosed tube meshing, 20-face tube UI, clicking a
  visible inner wall through the opening and depth-tested labels.
- Docs updated (README, ARCHITECTURE, STUDIO, VOXELS_AND_MODELS, CONTENT_PACK,
  VOXEL_VERTICAL_SLICE, MINI_MINECRAFT, MINI_MINECRAFT_SCREENS, addon README); version
  0.33.0.

## [0.32.0] — 2026-12-31

Arbitrary N-gon faces (convex or concave) in the UV editor + UV-edit undo/round-trip fixes.

### Added

- **Concave N-gon face support** in render shapes: `VoxelShape.validate()` now accepts simple
  coplanar convex or concave polygons (self-intersecting bowties are still rejected); shared
  C++ helpers `csg_polygon_triangulate_indices` / `csg_triangulate_concave_polygon` ear-clip
  non-convex faces into triangles for preview, CSG and registry baking (preserving UVs, slot
  and face name). Exposed **`VoxelShape.get_face_triangles(index)`** (fan for convex faces,
  ear-clipped for concave staircase faces). `VoxelShape.extrude_face` now uses the
  concave-aware profile prism. Collision shapes keep their convex-only contract.
- **`VoxelUvEditor` for any simple polygon**: the 2D 0–1 square fills the face using the
  exact 3D triangulation indices (fallback `Geometry2D.triangulate_polygon`) and draws the
  internal triangle edges, so triangles (3 points), quads and 8+ vertex concave faces show
  the same split as the mesher. `edit_started`/`edit_finished` signals drive one undo step per
  full drag.
- **Face info** now shows `N sommets · M triangles · aire` computed from the ear-clipped
  triangles (correct concave area); the selected-face 3D overlay uses the same triangles.
- **UV-edit undo**: dragging a point records a single undo snapshot; U/V SpinBox edits snapshot
  per change; Undo restores the previous UVs.

### Fixed

- Shape data JSON round-trip: C++ `extract_positions`/`extract_uvs` now parse nested arrays
  (`[[x,y,z]]`, `[[u,v]]`) as produced by `shape_to_dict`, so `VoxelShape.set_shape_data()`
  / Undo restores actual positions and UVs instead of zeroed vectors (previously undo after
  UV edits reset all UVs to 0,0 and corrupted geometry).
- Face/slot/UV edits preserve face names and UVs through undo and CSG operations.

### Tests & docs

- `tests/tests.gd` +10 checks (**282 contract assertions; full suite 986 assertions**) covering
  shape data round-trip, concave 8-vertex staircase face validation/triangulation, bowtie
  rejection, mesher cap ear-clipping + slot tile UV offset, 8-point UV editor drag persistence,
  single-step drag undo, undo UV restore and the 3-point triangular face UI.
- Docs updated (README, ARCHITECTURE, STUDIO, VOXELS_AND_MODELS, CONTENT_PACK,
  VOXEL_VERTICAL_SLICE, MINI_MINECRAFT, MINI_MINECRAFT_SCREENS, addon README); version 0.32.0.

## [0.31.0] — 2026-12-31

Selected face visual with numbered vertices and per-face 2D UV editing.

### Added

- **Selected face overlay**: in Sélection, the selected face now shows a translucent fill,
  bright outline, colored vertex dots and **numbered 3D labels** (billboard Label3D, no depth
  test) at each polygon vertex; the selected vertex is highlighted yellow from the face UV
  editor. Workspace gained `selected_vertex_provider`.
- **`VoxelShape.set_face_uv(index, vertex_index, uv)`** + validation: face UVs are clamped /
  validated in `[0,1]`, persisted in the shape JSON `uvs` and preserved through CSG/undo; the
  mesher continues to add the slot tile/span offsets to these UVs when baking vertices.
- **`VoxelUvEditor`** (`runtime/creator/uv_editor.gd`): reusable 2D 0–1 UV square with grid,
  polygon outline (triangulated translucent fill when possible), numbered draggable points
  (clamped 0..1), point selection highlight and signals `uv_changed`/`point_selected`.
- **Forme face inspector — UV DU SLOT**: embedded 2D UV editor + scrollable per-vertex rows
  (numbered toggle buttons matching the 3D labels + U/V SpinBoxes 0..1 step 0.01). Dragging a
  point or editing U/V updates the selected face UVs in place, highlights the selected vertex
  in 3D, persists to the shape data and marks the pack dirty; selecting a row/point selects
  the numbered vertex in the 3D overlay.
- Tests: `tests/tests.gd` +4 checks (272 contract assertions; full suite **976 assertions**)
  covering UV spin persistence, 2D editor drag + spin sync, vertex selection highlight and
  out-of-range UV rejection.
- New screenshot `docs/screenshots/creator-shape-face.png`; refreshed `screens-overview.png`;
  docs updated (README, ARCHITECTURE, STUDIO, VOXELS_AND_MODELS, MINI_MINECRAFT,
  MINI_MINECRAFT_SCREENS, addon README); version 0.31.0.

## [0.30.0] — 2026-12-31

Icon-only modeling UI (toolbar, document bar and inspector actions).

### Changed

- Added generic line-icon assets (`addons/voxel_framework/icons/*.svg`, 22 icons) and
  `runtime/creator/icons.gd` (loader + `apply_icon` / `apply_menu_icon`), with
  Button/MenuButton icon theme colors wired in `theme.gd` (normal/hover/pressed/danger/disabled).
- `VoxelSketchWorkspace`: tool palette (Sélection, Crayon, Pousser/Tirer), Annuler/Rétablir,
  snap toggle (now an icon toggle instead of a checkbox), bottom Valider/Annuler and the
  document-bar Open menu / actions / import menu are all icon-only buttons with tooltips and
  existing keyboard shortcuts; active tool/snap keep the cyan PrimaryButton state.
- Forme, Collision and Partie page bars use icon-only actions (new, duplicate, delete, clear,
  voxel editor, model editor, import render) with tooltips; Forme face-inspector deselect and
  Partie slot add/remove + texture copy/regenerate/reload/export buttons are icon-only too.
- Refreshed `creator-shape.png`, `creator-collision.png`, `creator-part.png`,
  `screens-overview.png`; docs updated; version 0.30.0. No test count change (13 suites /
  972 assertions green).

## [0.29.0] — 2026-12-31

Contextual face inspector for Forme and lighter modeling interface.

### Added / Changed

- **Per-face metadata in `VoxelShape`**: optional polygon `name` preserved through CSG
  (CsgPolygon carries it, shape JSON save/load keeps it) + `get_face_name` /
  `set_face_name` / `set_face_slot` bindings; `set_face_slot` updates the slot list
  (replacing an unused old slot in place, keeping shared slots and adding new ones).
- **Forme contextual inspector**: in Sélection mode, clicking a face highlights/selects it
  and opens the **Inspecteur de face** (only current face: name LineEdit, slot LineEdit,
  vertex count/area/normal, Désélectionner button). Clicking another face updates it;
  clicking the selected face again does nothing; **Échap** (or clicking empty space)
  deselects and shows **Infos de la forme** (properties, validation, ground slot picker and a
  clickable face list). Renaming a face persists its `name`; renaming its slot updates the
  shape slots and synchronizes the slot maps of every voxel referencing the shape (copying
  tile/flipbook config from the previous slot, dropping removed slots). Face list and face
  fields stay in sync; undo snapshots include face names/slots.
- **Lighter modeling viewport**: the right inspector is hidden while a modeling tool
  (Crayon / Pousser/Tirer) is active on Forme, Collision and Partie, giving a full-width 3D
  viewport; returning to Sélection restores the inspector. `VoxelSketchWorkspace` gained
  face-selection callbacks/overlay highlight, `selected_face_provider`, `tool_changed`
  callback and `handle_escape()` (cancel active tool, else deselect face).
- Tests: `tests/tests.gd` +8 checks (268 contract assertions; full suite **972 assertions**)
  covering contextual face selection, click-again no-op, face rename persistence, slot rename
  + voxel slot sync, face list, Escape deselect and inspector hidden/visible transitions.
- Refreshed `creator-shape.png`, `screens-overview.png`; docs updated (README, ARCHITECTURE,
  STUDIO, VOXELS_AND_MODELS, VISUAL_CONTENT, MINI_MINECRAFT, MINI_MINECRAFT_SCREENS, addon
  README); version bumped to 0.29.0.

## [0.28.0] — 2026-12-31

Ergonomic cleanup: viewport-first modeling, document bar with open menus, minimal inspectors,
Undo/Redo and shortcuts.

### Changed

- **Viewport-first modeling pages**: removed the left list/inspector panel from Forme,
  Collision and Partie. `VoxelSketchWorkspace` now renders a compact **document bar** above
  the 3D preview: **« Ouvrir une forme / collision / partie »** menu (radio-checked current
  item), direct actions (Nouvelle, Dupliquer, Suppr., Vider, Éditeur Voxel/Modèle; Collision
  also gets an **Importer rendu** menu) and leaves the viewport much wider.
- **Minimal inspectors**: right panel keeps only metadata/validation (+ compact ground slot
  picker for Forme; articulation slots and texture generation/export/reload for Partie).
  Legacy Percer X/Y/Z, Cube de base, BOÎTE / PRISME CONVEXE / BASE and quick part primitive
  buttons are removed from the UI (methods stay for scripts/tests; hidden defaults preserved).
- **`VoxelSketchWorkspace` ergonomics**: **Annuler / Rétablir** toolbar buttons + callbacks
  (`undo`, `redo`, `can_undo`, `can_redo`), keyboard shortcuts (**Espace** = Sélection,
  **L** = Crayon, **P** = Pousser/Tirer, **Échap** = annuler, **Entrée** = valider,
  **Ctrl+Z** = annuler, **Ctrl+Shift+Z / Ctrl+Y** = rétablir), tool tooltips updated.
  Forme/Collision gained a redo stack; Partie gained forms-snapshot undo/redo.
- Refreshed `creator-shape.png`, `creator-collision.png`, `creator-part.png`,
  `creator-voxel.png`, `screens-overview.png`; docs updated (README, ARCHITECTURE, STUDIO,
  VOXELS_AND_MODELS, VISUAL_CONTENT, MINI_MINECRAFT, MINI_MINECRAFT_SCREENS, addon README).
- Tests: `tests/tests.gd` +1 check (260 contract assertions; full suite **964 assertions**)
  covering shared workspace Undo/Redo form snapshots.

## [0.27.0] — 2026-12-31

Shared SketchUp-style modeling workspace for voxel shapes, collision shapes and model parts.

### Added

- **`VoxelSketchWorkspace`** (`addons/voxel_framework/runtime/creator/sketch_workspace.gd`):
  one reusable modeling UI/UX used by **Forme**, **Collision** and **Partie** — 3D preview with
  floating **Sélection / Crayon / Pousser/Tirer** palette, 0.05 snap toggle, bottom
  status/measurement bar (signed numeric depth + Valider/Annuler), ground grid / face / point
  / outline overlays, plane projection, face picking, live candidate preview and commit/cancel
  callbacks. Bounds/depth clamping configurable (unit cube `[0,1]³` for shapes/collision, open
  bounds for parts); `VoxelPreviewStage` gained `pointer_moved` and `screen_to_plane`.
- **Free profile push/pull in voxel kernels**: shared C++ profile triangulation/validation
  helper in `voxel_csg.*` (convex prism or ear-clipped triangle prisms, unit-cube validation);
  `VoxelShape.push_pull_profile(profile, normal, depth, slot)` (slots/UVs preserved, new faces
  inherit face slot or chosen ground slot) and `VoxelCollisionShape.push_pull_profile(profile,
  normal, depth)` (geometry-only, bounds enforced). `VoxelModelPart` now uses the same shared
  C++ profile helper.
- **Forme editor**: shared workspace (Crayon on faces or y=0 ground, Pousser/Tirer live
  add/carve inside the unit cube), ground slot picker, holes/base cube/**Vider la forme**/undo;
  removed face/depth/extrude sidebar block.
- **Collision editor**: shared workspace (same UX, unit cube), holes/base cube/**Vider la
  collision**/undo, quick box/prism and explicit render→collision import kept.
- **Partie editor**: refactored to the shared workspace (same palette/status bar/snap/overlays
  as Forme/Collision); preview frames from above; quick primitives/forms/slots/texture kept.
- Tests: `tests/tests.gd` +11 checks (259 contract assertions; full suite **963 assertions**)
  covering empty-ground pencil camera, Crayon clicks on y=0, auto push/pull switch, live
  preview/commit, face push and inward cut on both Forme and Collision; Partie tests updated
  to the shared workspace API.
- Docs/screenshots: README, ARCHITECTURE, STUDIO, VOXELS_AND_MODELS, VISUAL_CONTENT,
  COMMON_FOUNDATION, MINI_MINECRAFT, PROJECT_SKELETON, MINI_MINECRAFT_SCREENS; refreshed
  `creator-shape.png`, `creator-collision.png`, `creator-part.png`, `creator-voxel.png`,
  `screens-overview.png`; version bumped to 0.27.0.

## [0.26.0] — 2026-12-31

Free SketchUp-style part modeling: draw profiles on faces or on the y=0 ground plane, then
push/pull them with live preview (add or carve).

### Added

- **Drawn profile forms in `VoxelModelPart`**: new `kind: "profile"` part form (`profile` 3D
  points on a support plane, `normal`, `depth`, `op` add/subtract). Convex profiles extrude
  directly with `csg_make_prism`; concave simple polygons are ear-clipped into triangle prisms
  and unioned. Validation rejects non-coplanar, self-intersecting, degenerate or out-of-range
  profiles; `forms_to_runtime()` in `VoxelContentPack` converts JSON forms (including
  `PackedVector3Array` profiles); `VoxelModelPart.get_baked_faces()` exposes faces for picking.
- **SketchUp-style Partie editor UI** (`part_page.gd` + `VoxelPreviewStage` pointer/plane
  helpers): floating **Sélection / Crayon / Pousser/Tirer** tool palette, bottom status and
  measurement bar with signed numeric depth + Valider/Annuler, 0.05 grid-snap toggle, ground
  grid and face/point/outline overlays. **Crayon** draws a closed profile directly on a
  visible face or on the y=0 ground plane (no form required; click first point or double-click
  to close), then automatically switches to **Pousser/Tirer** with live extruded/carved solid
  preview; **Pousser/Tirer** also works on any baked face, positive depth adds material,
  negative depth carves a pocket. Quick CSG boxes/prisms/subtract remain in the part form list.
  Part preview now frames from above; `_frame_camera` positive pitch, temporary preview mesh
  rebuilt from candidate forms during push/pull.
- Tests: `tests/tests.gd` +17 checks (248 contract assertions; full suite **952 assertions**)
  covering convex/concave/subtract/invalid drawn profiles, baked face exposure, empty-part
  ground camera, pencil clicks on y=0, auto push/pull switch, live preview/commit, outward
  face push, inward face cut and cancel restore.
- Docs/screenshots: README, ARCHITECTURE, VOXELS_AND_MODELS, STUDIO, VISUAL_CONTENT,
  COMMON_FOUNDATION, MINI_MINECRAFT, PROJECT_SKELETON, MINI_MINECRAFT_SCREENS and refreshed
  `creator-part.png` / `screens-overview.png`; version bumped to 0.26.0.

## [0.25.1] — 2026-12-31

Example campfire voxel replaces the torch demo (render fix), Studio layout/material preview
fixes and refreshed editor/game screenshots.

### Changed

- **Example layer** (addon stays generic): `MiniVoxelTorch` is replaced by
  `MiniVoxelCampfire` (registry id 100 kept). Generated 4×2 atlas (32 px tiles, 128×64):
  wooden slab side planks (tile 0), four flame flipbook frames (tiles 1–4), charred ember slab
  top (tile 5). Render shape `campfire_render`: wooden slab base + two crossed flame quads on
  top, quad UVs inset by one texel. Collision shape `campfire_collision`: slab box
  `[0.04,0,0.04]..[0.96,0.25,0.96]` only (no flame geometry). Material `campfire`:
  `alpha_scissor`, `cull_mode disabled`, emission `[1.0, 0.5, 0.16]` energy 0.32. Voxel
  `campfire`: slots `base_side` tile 0 / `base_top` tile 5 / `fire` tile 1 flipbook 4 frames /
  700 ms / stride 1, tags `campfire`, `light_source`, `decorative`, omni light energy 2.2 /
  range 7.5 / offset `[0.5,0.55,0.5]` / shadow / flicker 0.12 @ 5. `spawn_room.json` places
  four campfires; `MiniVoxelCampfire.install` cleans leftover 0.25.0 torch definitions/PNG
  from existing working packs.
- **Voxel base shader**: nearest atlas sampler is non-repeating (`repeat_disable`) and the
  fragment lookup is clamped half a texel inside the atlas so edge-on quads never wrap/sample
  outside the atlas.
- **Studio**: embedded content editor top bar no longer clips title/subtitle (`Éditeur de
  contenu`, pack name/version) and tabs are tighter; Material page live preview now shows the
  first voxel using the selected material (campfire instead of an empty tile-0 cube) with a
  compact layout and editor-only environment selector (day / neutral / dark); layout fixes so
  the page fits 1280×800.
- **Docs/screenshots**: refreshed all 20 validated Mini Minecraft screens (menus, HUD, campfire
  day/night, room overview, physics course, TPS, pause menu, prefab editor/inventory/markers,
  content pages Matériaux/Forme/Collision/Voxel/Partie/Modèle/Animation/Biomes/Entités;
  `studio-content.png` alias), added the labelled contact sheet
  `docs/screenshots/screens-overview.png` and the new
  **[docs/MINI_MINECRAFT_SCREENS.md](docs/MINI_MINECRAFT_SCREENS.md)** guide with per-screen
  generic-framework vs custom-example ownership tables; README, MINI_MINECRAFT,
  VOXEL_VERTICAL_SLICE, CONTENT_PACK, VOXELS_AND_MODELS and analysis docs updated from torch to
  campfire; version bumped to 0.25.1.
- **Tests/tools**: `tests/voxel_slice_test.gd` updated for the campfire (85 checks);
  `tests/generator_test.gd` installs content on a `user://` pack copy instead of writing into
  `res://starter_pack`, and `MiniVoxelWorldGenerator`'s default pack uses
  `load_or_create()`; capture helper gained `--preview-env`, `--look`, `--no-hud`,
  `--dim-light`, `--player`, `--tps`, `--pause`, `--no-toast` and schema-page
  `select_entry` item selection.

## [0.25.0] — 2026-12-31

Voxel vertical slice: per-voxel materials/atlases, flipbook tiles, render/collision shape split,
greedy collision, tags/targeting, pooled realistic lights, Studio pages and torch example.

### Added

- **Content pack format 2** (`VoxelContentPack`, starter pack 2.0.0): `materials/<id>.json`
  (atlas PNG + columns/rows grid + tint/roughness/metallic/alpha_mode/cull_mode/emission),
  geometry-only `collision_shapes/<id>.json`, voxel schema with `render`/optional `collision`/
  single `material`/per-slot `tile`, `tile_span`, flipbook `animation` (`frame_count`,
  `duration_ms` or `duration`, `frame_stride`), free `tags` and optional `light`; removed global
  atlas, `slot_sprites`, `fallback_color`, `translucent` and voxel `shape`; validation +
  material/collision CRUD/resource helpers and PNG import/save helpers.
- C++ `VoxelMaterial` (render group key) and `VoxelCollisionShape` (geometry-only kernel:
  boxes, subtract, convex prism, face extrude/cut, validation, preview); `VoxelDefinition` now
  exposes render/collision shapes, material id, slots, tags and light; `VoxelRegistry` compiles
  render groups, fixed-shader materials, collision specs, flipbook vertex data and debug surface
  output.
- Fixed addon voxel base shader (`addons/voxel_framework/shaders/voxel_base.gdshader`, internal
  alpha-blend variant): atlas sampling, frame UV substitution from per-vertex `ARRAY_CUSTOM0`
  `(start_tile, frame_count, frame_stride, duration_seconds)`, tint/PBR, alpha modes, culling
  via shader decision, emission. Q40b amended: two fixed base shaders overall (voxel + future
  character shader; character migration deferred).
- Multi-surface meshing: `MeshArrays` grouped by material render parameters (equal atlas +
  identical params merge; different params split while sharing the PNG texture); one
  `MeshInstance3D`/multi-surface `ArrayMesh` per chunk, no legacy translucent node; per-chunk
  stats (`surfaces`, `render_groups`, `alpha_blend_triangles`).
- Greedy collision: full-cube cells merged into `BoxShape3D` boxes keyed by
  `(collision geometry hash, orientation)`; partial shapes baked/culled/coplanar-merged into
  one `ConcavePolygonShape3D`; per-chunk geometry signature cache (render/material changes and
  same-geometry voxel swaps reuse the body); collision stats in `get_stats()`/`get_chunk_info()`.
- Tags + targeting: `VoxelWorld.get_voxel_tags(cell)`, `has_voxel_tag(cell, tag)`,
  `raycast_voxel(from, direction, max_distance, filter = Callable())` calling
  `filter(cell, voxel_id, tags) -> bool`, result adds `voxel_id`/`tags`.
- `VoxelLightManager` GDScript node: pooled `OmniLight3D`/`SpotLight3D` from loaded chunk light
  profiles; defaults 32 lights / 4 shadows / 64 m culling (configurable), priority ordering,
  deterministic cell-hash flicker, spot profiles, `refresh()`/`advance_time()` test API.
- Studio: new **Matériaux** page (atlas import, grid overlay, PBR/alpha/cull/emission, live
  preview with fixed shader + editor environment toggle) and separate **Collision** editor
  (base cube, boxes ±, convex prism, face extrude/cut, explicit render→collision copy-import,
  undo/reset/delete, preview, validation); **Voxel** page rewritten for single material,
  render/collision shape pickers, slot tile/tile-span/flipbook controls, free tag chips,
  optional light profile fields; prefab inventory icons read material atlas tiles; built-in
  pages become Matériaux, Forme, Collision, Voxel, Partie, Modèle, Animation.
- Example layer: `MiniVoxelTorch` seeds `torch` material (3×3 generated atlas: handle + 8 flame
  frames, alpha_scissor, double-sided, warm emission), `torch_render` (post + crossed flame
  quads), `torch_collision` (post only) and voxel `torch` (registry 100, flipbook 8 frames/
  800 ms, tags, omni shadow/flicker light); `spawn_room` prefab gets four torches; example
  environment enables glow and wires `VoxelLightManager` (paused while Studio is open) to the
  player camera. Starter pack regenerated (shared `starter` material, nine render shapes, nine
  geometry-only collision shapes, same 25 voxel registry ids).

### Tests / docs

- New `tests/voxel_slice_test.gd` (85 checks): pack format 2/material/slot/flipbook/tag/light
  validation, material grouping + blend shader variant, flipbook CUSTOM0 attributes and
  multi-tile UVs, collision kernel + copy-import, greedy box/face reduction, cache reuse/rebuild,
  traversable voxels, tags + callable raycast, light budgets/shadows/culling/priority/flicker/
  unload, torch example content.
- Rewritten `tests/occlusion_test.gd` (34 checks) for per-render-group surfaces + alpha_blend
  rules; updated `tests/tests.gd` (231 checks) for material/collision/voxel Studio pages;
  updated `tests/studio_test.gd` (62 checks) for seven pages + light manager wiring; updated
  unrelated suite expectations (13 suites total).
- Full suite 821 -> **935 assertions**; version 0.25.0; new `docs/VOXEL_VERTICAL_SLICE.md`
  spec, updated CONTENT_PACK, VOXELS_AND_MODELS, STUDIO, ARCHITECTURE, MINI_MINECRAFT,
  GENERATION, EXTENDING_CONTENT, PROJECT_SKELETON, root/addon READMEs and analysis/questionnaire
  decisions (Q40b amendment, locked spec decisions).

## [0.24.0] — 2026-12-31

Generic server-side script timelines + example cutscenes and forced player movement.

### Added

- Framework `VoxelScriptRunner` (`addons/voxel_framework/runtime/scripting/
  voxel_script_runner.gd`): data-only JSON scripts (`format: 1`, timed `steps` at/action/params,
  optional duration/context), validation + file/directory loading, game-registered action
  handlers, server-clock timeline execution (at=0 steps synchronous, sorted `at`, ties keep
  order), `script_started`/`script_step`/`script_finished`/`script_error`/`script_message`
  signals, `stop_script`/`stop_all`, and reliable `voxel_script` replication through a bound
  `VoxelServer.broadcast_message` (same payloads locally via `script_message` for the host).
- Example game layer: `MiniServerScripts` (loads `mods/mini_minecraft/scripts/*.json`,
  registers `force_move` and `camera`, target resolution, exposed by
  `main.run_server_script`); `MiniServerPlayers.force_move` (server-side constant-speed
  polyline path over duration, ignoring input/collisions, broadcast via 20 Hz
  `set_player_state`, visible to every client); `MiniCutsceneDirector` (host/client
  `voxel_script` handler: `lock_controls` input lock, scripted `CutsceneCamera` shots with
  interpolation and player-camera restore); `player.input_locked`.
- Data scripts `mods/mini_minecraft/scripts/spawn_cutscene.json` (camera fly-through, controls
  locked) and `forced_walk.json` (all players moved server-side + tracking camera).
- Docs: new [SCRIPTS.md](docs/SCRIPTS.md); README, ARCHITECTURE, MULTIPLAYER,
  COMMON_FOUNDATION, MINI_MINECRAFT, PROJECT_SKELETON, addon README and mods/README updated.

### Tests

- New `tests/script_test.gd` suite (18 checks): runner validation/loading/timeline/context/
  actions/errors/stop payloads + real host session + real client subprocess verifying control
  lock, host camera override, remote `voxel_script` payloads and server-forced movement of
  all players.
- Full suite 803 -> **821 assertions** (12 suites); version 0.24.0.

## [0.23.0] — 2026-12-31

Server-authoritative player movement with client-side prediction and reconciliation.

### Added

- Framework transport hooks: `VoxelServer.server_authoritative_players` (default **true**;
  ignores client `hello.position` hints and client `player_state` packets; `false` opts into
  legacy client-authoritative transport), `VoxelServer.set_player_state`
  (merges server-owned state, updates the peer observer, broadcasts `player_state` to every
  client including the owner, emits `player_state_updated`; `broadcast()` gained an optional
  `reliable` flag), `VoxelClient.local_player_state_updated` / `get_local_player_state()` and
  `VoxelClient.send_message(kind, data, reliable)` for unreliable input commands.
- Example game-layer server simulation: `MiniPlayerMotion` (shared sanitized input ->
  `CharacterBody3D` step), `MiniServerPlayer` (server body on dedicated actor layer 2,
  world mask 1), `MiniServerPlayers` (one body per player, `player_input` validation, chunk
  readiness guard, authoritative world collisions, 20 Hz `set_player_state` pushes,
  server-side `teleport_player`). Solo/dedicated and host sessions enable
  `server_authoritative_players = true`; host input feeds the in-process simulation directly.
- `player.gd` keeps responsive local prediction and gains `get_input_state()` /
  `apply_server_state()`: large divergence (> 2.5 m) snaps to the authoritative state, small
  errors are smoothly corrected (12/s). Saves and host saves now read the server player record;
  client save requests no longer send a trusted player snapshot and client join no longer
  sends a position hint.

### Tests / docs

- `tests/multiplayer_test.gd`: 56 -> 61 checks (authoritative mode ignores client join
  position/`player_state`, `set_player_state` updates table/observer, owner receives its
  state via `local_player_state_updated`, not duplicated as remote).
- `tests/save_load_test.gd`: 57 -> 60 checks (client teleport corrected by the server,
  input-driven server-simulated movement, authoritative save/load, server-side host teleport
  converging the predicted player).
- Full suite 795 -> 803 assertions. Version 0.23.0; docs updated (README, ARCHITECTURE,
  MULTIPLAYER, COMMON_FOUNDATION, MINI_MINECRAFT, PROJECT_SKELETON, addon README, CHANGELOG).

## [0.22.0] — 2026-12-31

Keep only network transport in the framework; session orchestration belongs to the game layer.

### Changed

- Moved `VoxelServerLauncher` out of the addon to the example game as `MiniServerLauncher`
  (`examples/mini_minecraft/mini_server_launcher.gd`): hidden `--voxel-server` subprocess
  launching, free loopback port, ready-file, parent liveness and CLI helpers are now
  game-layer session code, not framework API.
- Moved `VoxelRemotePlayerProxy` to the example game as `MiniRemotePlayerProxy`
  (`examples/mini_minecraft/mini_remote_player_proxy.gd`): the avatar presentation helper is
  not part of the framework.
- `VoxelServer` no longer knows about listen-host sessions: replaced `register_host`,
  `get_host_world_id` and host-named internals with the generic optional co-located local
  player API (`LOCAL_PLAYER_ID = 1`, `register_local_player(state)`,
  `set_local_player_state(state)`, `get_local_player_world_id()`). The server itself only
  hosts worlds and serves network peers; the game decides how and where it runs.
- Docs/example/tests updated: solo, host, join, dedicated modes, menus, process launching and
  remote proxies are documented as example-game (`examples/mini_minecraft/`) composition over
  `VoxelServer` / `VoxelClient` / `VoxelNetworkChannel`; the addon README, ARCHITECTURE,
  MULTIPLAYER, COMMON_FOUNDATION, PROJECT_SKELETON, MINI_MINECRAFT and README state the
  transport-only boundary.

### Tests

- Full suite **795 assertions** green (multiplayer 56, save/load 57, studio 59, ...): the
  real ENet fixture/tests now use `MiniServerLauncher`; the in-process server test uses
  `register_local_player`. Version 0.22.0.

## [0.21.1] — 2026-12-31

Use only the `anchor` marker tag for prefab placement.

### Changed

- Removed the temporary `origin` anchor alias: `PrefabRuntime.DEFAULT_ANCHOR_TAGS` /
  `ANCHOR_TAG` now resolve only `anchor` (first `anchor` marker wins). A marker tagged
  `origin` is plain metadata and no longer affects placement.
- Prefab editor suggestions/colors/dialog hint only advertise `anchor`; example prefabs
  (`spawn_room`, `physics_course`, `tree_oak`, `rock`) use an `anchor` marker at
  `[0.5, 0.0, 0.5]` (cell `(0, 0, 0)`).
- Tests: `tests/generator_test.gd` (101 checks) now verifies `anchor` alignment, ignores an
  `origin`-tagged marker, supports `anchor_tags = []` opt-out, placement-pass anchoring and
  scatter reach. Full suite 795 assertions.
- Docs updated (STUDIO, GENERATION, ARCHITECTURE, COMMON_FOUNDATION, MINI_MINECRAFT,
  README); version 0.21.1.

## [0.21.0] — 2026-12-31

Tagged prefab markers become placement anchors (`origin` / `anchor`).

### Added

- `PrefabRuntime.DEFAULT_ANCHOR_TAGS = ["origin", "anchor"]`, `find_anchor_marker`,
  `anchor_cell` and `resolve_placement_origin`: the anchor marker's containing cell
  (`floor(position)`) is aligned to the requested placement target cell, with quarter-turn
  rotation applied and `origin` preferred over `anchor`. Prefabs without an anchor marker keep
  the legacy local-origin placement.
- `PrefabRuntime.build_prefab` / `apply_to_world` accept `anchor_tags` (empty array disables
  anchor alignment) and return effective `origin`, `target_origin`, `anchor_found`,
  `anchor_tag`, `anchor_cell`, `anchor_rotated_cell`, `anchor_marker`, `anchor_world_cell`.
- `VoxelPrefabBuffer.place` (and therefore `context.place_prefab`, `MiniPrefabPlacementPass`,
  `MiniPrefabScatterPass`) resolves anchors automatically (`options.anchor_tags` override),
  stores the effective origin/anchor metadata in placements, and scatter reach accounts for
  the anchor offset so anchored prefabs remain seamless across chunk borders.
- Prefab editor: `origin` suggestion chip/color and marker-dialog hint explaining that
  `origin`/`anchor` markers define the placement cell; existing example prefabs
  (`spawn_room`, `physics_course`, `tree_oak`, `rock`) carry an `origin` marker at
  `[0.5, 0.0, 0.5]` (cell `(0, 0, 0)`).

### Tests / docs

- `tests/generator_test.gd`: 97 → 101 checks (anchor alignment with rotation and `origin`
  priority, `anchor` fallback, explicit opt-out, `MiniPrefabPlacementPass` anchoring,
  scatter reach with anchor offset).
- Full suite 791 → 795 assertions (101 generator).
- Docs updated (STUDIO, GENERATION, ARCHITECTURE, COMMON_FOUNDATION, MINI_MINECRAFT,
  README); version 0.21.0.

## [0.20.0] — 2026-12-30

Plain prefabs at world origin and pack biomes wired into world generation.

### Changed

- Removed the per-prefab helper wrappers `examples/mini_minecraft/predefined_room.gd`
  (`PredefinedRoom`) and `physics_course.gd` (`PhysicsCourse`). `spawn_room.json` and
  `physics_course.json` are now used simply as data-only prefabs inserted at world origin by
  `MiniPrefabPlacementPass`.
- `main.gd` resolves the player spawn from the `spawn_room` prefab's `spawn` marker and
  derives the streamed prefab chunks from the prefab data itself (no duplicated bounds or
  direct-apply helpers). Showcase floor heights are local demo constants.
- Added game-layer `MiniBiomePass`: it reads the pack's custom `biome` definitions (Studio
  **Biomes** page), compares their target `temperature`/`humidity` with the column climate
  fields sampled from `mods/mini_minecraft/generation/mini_meadow.json`, and writes
  `biome_id`, `surface_id` (from `surface_voxel`) and `biome_tree_density` into the cached
  column. `mini_meadow.json` now defines `temperature` and `humidity` noise fields.
- `MiniPrefabScatterPass` gains optional `chance_column_key` / `chance_column_max` to scale
  scatter `chance` from per-column data; the demo tree pass uses `biome_tree_density` and
  `max 64` (dense forest, sparse meadow, none in desert).
- `MiniVoxelWorldGenerator` now registers `height → biomes → spawn_prefabs → trees → rocks`,
  installs/seeds the game biome content if missing, and the host clears the generator column
  cache when the pack is saved so biome edits regenerate the world.

### Tests / docs

- `tests/generator_test.gd`: 92 → 97 checks (biome selection from climate fields, live biome
  edits changing surface/tree density, scatter chance scaling by biome density, demo world
  generating all three pack biomes with matching surfaces and biome-driven tree scatter).
- Full suite 786 → 791 assertions (207 contract + 32 occlusion + 58 streaming + 117
  extensibility + 41 shared foundation + 44 visual + 97 generator + 56 multiplayer + 57
  save/load + 23 walkability + 59 studio).
- Docs updated (README, MINI_MINECRAFT, ARCHITECTURE, GENERATION, COMMON_FOUNDATION,
  PROJECT_SKELETON, EXTENDING_CONTENT); version 0.20.0.

## [0.19.0] — 2026-12-30

Remove the legacy native terrain generator from `VoxelWorld`; streaming/meshing only.

### Removed

- Removed the built-in `VoxelWorld` terrain generator entirely: `NoiseOctave` /
  `TerrainProfile` structs, value-noise height/octaves, surface/subsurface/fill layers,
  procedural tree placement, spawn plateau, worker `generate` jobs, the `terrain_profile`
  property (`set_terrain_profile` / `get_terrain_profile`), `get_terrain_height_at`,
  `debug_generate_chunk`, `generate_chunk_volume` and the obsolete `remote_source` toggle
  (`set_remote_source` / `get_remote_source` and its property).
- Removed `MiniBaseTerrainPass` from the example game generation folder (it only called the
  removed native `generate_chunk_volume` helper).
- Removed `terrain_profile` from `VoxelSaveStore` world config capture/apply; old saves that
  still contain it are normalized by dropping the field. Removed legacy world-height fallbacks
  from `VoxelGenerator` / `VoxelGenerationContext` (fallback height is 0 when no pass provides
  one).

### Changed

- `VoxelWorld` is now purely a streaming/meshing/collision/edits container with an external
  chunk source: wanted chunks emit `chunk_requested(coord)` and are supplied through
  `supply_chunk_volume(coord, ids, orientations)` by a `VoxelGenerator` pipeline, the network
  client or game code. Worker threads only mesh/remesh snapshots. Stats expose
  `requested_chunks` / `pending_remesh` and no longer report `generated_chunks`,
  `last_generation_ms`, `queued_chunks` or `remote_source`.
- `VoxelGenerator.attach(world)` connects the pass pipeline as the external chunk request
  handler without toggling any world mode; `VoxelClient` binds directly to the world.
- Tests and example worlds use game-layer `MiniDataTerrainPass` flat profiles through
  `tests/fixtures/test_terrain.gd`; added checks that legacy `VoxelWorld` terrain APIs are
  absent and that old save `terrain_profile` fields are dropped. Test counts: contract 207,
  shared foundation 41, generator 92, save/load 57; full suite 786 assertions.
- Docs updated (README, GENERATION, ARCHITECTURE, COMMON_FOUNDATION, MINI_MINECRAFT,
  PROJECT_SKELETON, MULTIPLAYER, VOXELS_AND_MODELS, addon README); version 0.19.0.

## [0.18.0] — 2026-12-30

Restore the framework/game boundary: framework provides generation interfaces only.

### Changed

- Removed all concrete generation implementations from the addon: Perlin/noise passes,
  data-only generation profiles/rules, caves, ores, replace, base/empty and prefab
  placement/scatter passes (`VoxelNoiseTerrainPass`, `VoxelDataTerrainPass`,
  `VoxelGenerationData`, `VoxelCavesPass`, `VoxelOreVeinsPass`, `VoxelReplacePass`,
  `VoxelPrefabPlacementPass`, `VoxelPrefabScatterPass`, `VoxelBaseTerrainPass`,
  `VoxelEmptyChunkPass`) and the native C++ `VoxelNativeGenerator` concrete engine were moved
  out of `addons/voxel_framework/`.
- All of them now live in the example game layer under
  `examples/mini_minecraft/generation/` with `Mini*` class names (`MiniGenerationData`,
  `MiniDataTerrainPass`, `MiniNoiseTerrainPass`, `MiniCavesPass`, `MiniOreVeinsPass`,
  `MiniReplacePass`, `MiniBaseTerrainPass`, `MiniEmptyChunkPass`,
  `MiniPrefabPlacementPass`, `MiniPrefabScatterPass`). `MiniVoxelWorldGenerator` extends the
  generic `VoxelGenerator` again and registers those game passes.
- Framework keeps only: `VoxelGenerationPass` (chunk + optional per-column pass interface),
  `VoxelGenerationContext`, `VoxelGenerationColumn` column cache, generic `VoxelGenerator`
  pipeline/engine (ordering, columns, prefab buffer, marker registry, `WorkerThreadPool`
  threading), `VoxelPrefabBuffer`, `VoxelCallablePass`, and a header-only native C++ pass
  interface `src/world/voxel_generation_pass.hpp` (`NativeGenerationPass`,
  `NativeGenerationColumn`, `NativeGenerationContext`) with no implementation.
- Tests: generator_test 104 → 94 (native engine section removed; demo assertions check
  game-layer passes); full suite 803 → 793 assertions.
- Docs updated: `GENERATION.md` documents interfaces/engine and the example game passes;
  README, MINI_MINECRAFT, ARCHITECTURE, COMMON_FOUNDATION, addon README; versions 0.18.0.
- Next steps: gameplay data layer and a public C++ plugin loader for native game pass modules.

## [0.17.0] — 2026-12-30

Native C++ world-generation engine (`VoxelNativeGenerator`).

### Added

- **`VoxelNativeGenerator`** (`src/world/voxel_generator_native.*`, registered GDExtension
  `Node`): production world-generation engine implemented in C++:
  - data-only generation profiles parsed natively (noise/constant fields, height field, flat
    regions with blend, min/max Y, ordered rules with range/min/max/equal conditions, voxel
    name -> registry id resolution);
  - bounded per-column cache with native deterministic noise (perlin/simplex/value/cellular)
    and per-column scatter anchor decisions;
  - native prefab definitions (`register_prefab`) + placement/scatter passes (filters
    biome/surface/height/slope, weighted variants, jitter, exclusion regions, turns,
    fixed_y/surface snapping), shared prefab chunk-bucket buffer (spill/lazy buckets, bounded
    placement/bucket caches) and marker registry;
  - native empty/data/caves/ore_veins/replace passes (3D fbm value noise);
  - native `std::thread` worker pool for attached streaming: `chunk_requested` -> parallel
    generation -> `_process` main-thread `supply_chunk_volume`, `chunk_generated` and
    `prefab_markers_generated` signals on the main thread; sync `generate_chunk(coord)` API;
  - inspection APIs: `get_pass_names`, `describe`, `get_generated_markers`,
    `clear_generated_markers`, `prefab_buffer_stats`, `clear_prefab_buffer`, `column_stats`,
    `clear_column_cache`, `sample_height`, `get_column_info`, `get_stats`,
    `generated_chunks`, `total_generation_ms`, `worker_threads`, `column_cache_limit`.
- **Mini Minecraft** `MiniVoxelWorldGenerator` now extends `VoxelNativeGenerator` and only
  loads mods JSON data + registers native passes (native worker threads enabled by default).
  The GDScript `VoxelGenerator` pass pipeline remains available for custom/script passes.
- Tests: `generator_test.gd` 94 → 104 (native data pass/layers/columns/cache eviction,
  placement/scatter/prefab buffer/markers/filters, negative-Y, native caves/ores/replace,
  deterministic sync output, native demo pipeline/threaded streaming). Full suite: 803
  assertions.

### Changed

- Docs updated: `GENERATION.md` (native C++ engine first + script pass pipeline), README,
  MINI_MINECRAFT, ARCHITECTURE, COMMON_FOUNDATION, addon README; versions 0.17.0.
- Next steps: public C++ plugin ABI for third-party native pass classes, generator descriptors
  in saves, gameplay data layer.

## [0.16.0] — 2026-12-30

Multi-world saves, world selection helpers and world catalogues.

### Added

- **Multi-world `VoxelSaveStore` schema** (format 1 additive, backward compatible):
  - `worlds: {world_id: {id, config, spawn, edits, revision, game_ready, game_ready_meta,
    meta}}` for every registered server world; top-level `world`/`edits` remain the
    primary/default world mirror so old readers/tests keep working;
  - `default_world_id`, `active_world_id`, `world_order`; player encoding/decoding carries
    `world_id`; per-world custom meta via `capture(..., {"world_meta": {id: {...}}})`;
  - `read_slot` normalizes legacy single-world saves as one `default` world; `list_slots`
    reports `worlds`, `world_ids`, `active_world_id`, `default_world_id`, `player_world_id`.
- **World selection/restore helpers** on `VoxelSaveStore`: `normalize`, `get_world_ids`,
  `get_default_world_id`, `get_active_world_id`, `get_world_entry`, `get_world_config`,
  `get_world_edits`, `get_world_meta`, `get_world_spawn`, `get_world_summaries` (rows for
  selection UIs), `select_world(data, id)` (returns copy with active/player world and spawn),
  `world_config_from` / `apply_world_config`, `restore_world_into_server`,
  `restore_all_worlds_into_server` (imports journals/revisions/spawns/game-ready meta into
  registered worlds, reports missing worlds).
- **World catalogue APIs**: `VoxelServer.get_world_spawn/get_world_info/get_world_infos`;
  `welcome` and `world_changed` carry `world_infos`; `VoxelClient.get_world_infos()` /
  `get_world_info(id)`. `set_world_spawn` auto-registers the primary world before start.
  Example CLI `--world <id>` joins a specific server world.
- Tests: `save_load_test` 45 → 56 (multi-world capture fields per-world config/spawn/edit/
  revision/ready meta/custom meta, world selection to target spawn + unknown id, slot/list
  round-trip, summaries, legacy save normalization, config-driven restore + journal replay);
  `multiplayer_test` 55 → 56 (client world_infos catalogue). Full suite: 793 assertions.

### Changed

- Save/load integration in `examples/mini_minecraft/main.gd` still works with the extended
  schema (single world mirrored as default). Docs updated: `PROJECT_SKELETON.md` (save schema,
  world selection/restore API), `MULTIPLAYER.md` (world catalogue + multi-world saves),
  `ARCHITECTURE.md`, `COMMON_FOUNDATION.md`, `MINI_MINECRAFT.md`, README; versions 0.16.0.
- Next framework steps: dedicated C++ pass ABI and gameplay data layer (health, inventory,
  drops, interactions).

## [0.15.0] — 2026-12-30

Native multithreaded chunk generation and multi-world hosting/switching.

### Added

- **Threaded chunk generation** (`VoxelGenerator.worker_threads`): `worker_threads > 1`
  dispatches `chunk_requested` jobs to Godot's native `WorkerThreadPool`, runs passes in
  parallel (up to `worker_threads` in flight, queued requests), and supplies finished volumes
  / emits `chunk_generated` and `prefab_markers_generated` on the main thread via a
  `SceneTree.process_frame` poll. `worker_threads = 1` keeps synchronous main-thread behavior.
- Thread-safety for shared generation state: `VoxelPrefabBuffer` mutex + `prepare_chunk_size()`,
  `VoxelGenerator` column/state/prefab mutexes, lazy double-checked column cache, prefab marker
  queue flushed on the main thread. New pass hook `prepare_generation(seed)` called on the main
  thread before generation (wired for noise/data terrain, prefab placement/scatter) so workers
  only read prewarmed noise/data/variant caches. `context.column()` passes the chunk seed to
  `get_column()` so workers never query the `VoxelWorld` node. `MiniVoxelWorldGenerator` enables
  `worker_threads = clamp(cpu_count, 2, 4)` by default.
- **Multi-world `VoxelServer`**: world registry (`register_world`, `unregister_world`,
  `get_world`, `get_world_ids`, `has_world`, `set_world_spawn`, `default_world_id`,
  `default_spawns`); per-world state (journal, revision, replaying, game_ready/meta, edit
  broadcasts) with optional trailing `world_id` on journal/revision/game-ready/apply helpers;
  peers have an active world (`world_id` in hello/player state/players/welcome, default world
  when absent, `unknown_world` rejection); chunk/edits/game_ready messages are world-scoped;
  `world_switch` handling with `world_switch_validator`, `switch_peer_world(peer, world_id,
  position)`, `peer_world_changed`, `get_peer_world_id`, `get_host_world_id`.
- **Multi-world `VoxelClient`**: `world_changed(info)` / `world_switch_rejected(reason, data)`
  signals, `request_world_switch(world_id, position)`, `get_active_world_id()`,
  `get_known_worlds()`; world_changed reconfigures and reloads its `VoxelWorld`, imports the
  target world journal into the edit buffer, updates players/observers, and resumes streaming;
  remote observers are filtered to the active world; chunk/chunk_edits handlers ignore stale
  worlds; `welcome` carries `world_id`/`worlds`.
- Tests: `generator_test` 91 → 94 (threaded generation deterministic output/streaming,
  main-thread marker signals); `multiplayer_test` 44 → 55 (multi-world dedicated server with
  default + dungeon worlds in parallel, per-world journals/cells isolation, Bob in dungeon,
  Alice in default, Bob switches to default: config/chunks/journal/edits transfer). Full suite:
  781 assertions.

### Changed

- `docs/GENERATION.md` (threaded generation, `prepare_generation`, worker limits),
  `docs/MULTIPLAYER.md` (multi-world hosting/switching protocol and API), `ARCHITECTURE.md`,
  `COMMON_FOUNDATION.md`, `MINI_MINECRAFT.md`, README updated; versions 0.15.0.
- Next framework steps: dedicated C++ pass ABI, multi-world save descriptors/selection,
  gameplay data layer.

## [0.14.0] — 2026-12-30

Data-only world generation profiles, generation columns, server-only mods, negative-Y chunks
and translucent voxels.

### Added

- **Generation columns** (`VoxelGenerationColumn` + generator column cache): height, sampled
  fields, biome/rule/layer data and pass decisions are computed once per world column (x, z)
  and reused by every chunk/pass; bounded FIFO cache (`column_cache_limit`, default 32768),
  `get_column()`, `clear_column_cache()`, `column_stats()`, `context.column()`. Passes can
  expose `provides_columns` + `populate_column(column, seed)`.
- **Data-only generation profiles** (`VoxelGenerationData`): JSON fields (`noise2d` with
  Perlin/simplex/cellular/value + `constant`), `height_field`/min/max, `flat_regions` with
  blend, `min_y`, ordered biome/surface `rules` (`when` range conditions, default rule) using
  voxel content names resolved through the pack/voxel map; validation + reusable file loading.
- **`VoxelDataTerrainPass`**: column-providing terrain pass driven by a profile (JSON file,
  dictionary or loaded object), filling layers from `min_y` to column height.
- **Prefab scatter filters/variants**: `prefab_variants` (weighted pool), `biome_ids`,
  `surface_ids`, `min_height`/`max_height`, `max_slope`, `jitter`; anchor decisions memoized
  per column with a configuration-aware key.
- **Generated prefab markers**: `VoxelPrefabBuffer.get_placement_markers()`,
  `VoxelGenerator.get_generated_markers(tag)`, `clear_generated_markers()`, signal
  `prefab_markers_generated(markers)`; markers are registered once per placement with a
  `placement_key` (server-side).
- **Server-only `mods/` convention**: `mods/` holds prefabs and generation data for the
  authoritative server (never sent to clients, outside the pack hash), opposite the distributed
  player pack (`starter_pack/` / `user://pack`). Example prefabs moved to
  `mods/mini_minecraft/prefabs/`, example profile at
  `mods/mini_minecraft/generation/mini_meadow.json`; `mods/README.md` added.
- **Negative-Y chunks**: `VoxelWorld` now streams/meshes chunks below y=0; generator contexts,
  prefab placement, data terrain `min_y`, edits/journal and saves handle negative Y. Example
  data profile and tests cover negative-Y prefab/data generation and streaming.
- **Translucent voxels** (water/glass): `VoxelDefinition.translucent` / voxel JSON
  `"translucent": true`; mesher splits faces into opaque and translucent surfaces
  (`MeshArrays.translucent_vertices`), translucent neighbours do not occlude opaque faces,
  opaque neighbours still occlude translucent faces, adjacent translucent cells cull shared
  faces; `VoxelWorld` builds a separate `ChunkTranslucent` mesh with alpha/double-sided
  material; `get_chunk_info()` reports `translucent_triangles`/`has_translucent_mesh`;
  collision includes translucent geometry.
- Tests: `generator_test.gd` 69 → 91 (columns/cache eviction, generation data/rules/file
  loading, data terrain pass, scatter filters/variants/jitter, generated markers, negative-Y
  generation/streaming, spawn marker); `occlusion_test.gd` 26 → 32 (translucent surfaces,
  occlusion rules, live world translucent mesh). Full suite: 767 assertions.

### Changed

- `MiniVoxelWorldGenerator` now loads its height/layers from the data-only mods profile via
  `VoxelDataTerrainPass` and its prefabs from `mods/mini_minecraft/prefabs/`; it takes the
  content pack for voxel-name resolution. `PredefinedRoom` / `PhysicsCourse` point at the
  mods prefab files.
- Docs rewritten/updated: `GENERATION.md` (columns, generation data, filters/variants/markers,
  pack vs mods, negative Y, translucent), `VOXELS_AND_MODELS.md` (translucent voxels),
  `MINI_MINECRAFT.md`, `ARCHITECTURE.md`, `COMMON_FOUNDATION.md`, `MULTIPLAYER.md`,
  `PROJECT_SKELETON.md`, `VISUAL_CONTENT.md` and README; versions 0.14.0.
- Next framework milestones (not in this release): native multithreaded pass execution and
  multi-world/dimension hosting on one server.

## [0.13.0] — 2026-12-30

Generic world generation: prefab buffer for prefabs larger than a chunk, Perlin height pass,
prefab placement, and a data-only prefab mini-game pipeline.

### Added

- `VoxelPrefabBuffer` (`runtime/generator/voxel_prefab_buffer.gd`): shared per-generator
  prefab placement cache. A prefab is expanded once with `PrefabRuntime.build_prefab` and split
  into per-chunk buckets; `apply_chunk()` writes only the cells overlapping the requested chunk,
  so prefabs larger than a chunk stay seam-free. Very large prefabs (`spill_chunk_threshold` /
  `spill_block_threshold`) are marked spilled and build buckets lazily; bucket and placement
  FIFO caches are bounded (`max_cached_buckets`, `max_placements`) and evicted buckets are
  recomputed deterministically. `stats()` exposes placements/buckets/overflow/spill/evictions.
- `VoxelGenerationPass.provides_height` + `sample_height()`, `VoxelGenerator.sample_height()`,
  `VoxelGenerationContext.height_at(wx, wz)` and `context.place_prefab(...)`: generic height
  provider and prefab placement hooks for passes (world fallback supported).
- `VoxelNoiseTerrainPass`: generic 2D `FastNoiseLite` terrain pass (Perlin by default) with
  surface/subsurface/fill layers, height bounds and `flat_regions` (rectangles with smooth
  `blend`) exposing its height field to later passes.
- `VoxelPrefabPlacementPass`: explicit ordered prefab placements (inline data or prefab files,
  origin/turns, optional `snap_to_surface`, `skip_existing`), using the shared prefab buffer.
- `VoxelPrefabScatterPass`: unbounded default scatter region, `exclusion_regions`, placement on
  `context.height_at()` from height-providing passes, shared prefab buffer caching.
- Example data-only prefabs `examples/mini_minecraft/prefabs/`: `spawn_room.json` (with `spawn`
  marker), `physics_course.json`, `tree_oak.json`, `rock.json`.
- `tests/generator_test.gd`: +20 assertions (69 total) covering prefab buffer buckets/cache/
  skip_existing/spill/eviction, placement pass, Perlin height pass/flat regions/seams/height
  provider, scatter height + exclusion and the new demo pipeline.

### Changed

- `MiniVoxelWorldGenerator` is now only configuration + data: `height` (Perlin + flat spawn
  plateau) → `spawn_prefabs` (spawn room + physics course prefabs) → `trees` / `rocks` prefab
  scatter passes. Caves/ores/base terrain passes remain available as generic built-ins.
- `PredefinedRoom` / `PhysicsCourse` are thin helpers around the data-only prefab JSON files;
  `main.gd` no longer applies/journals room/course edits server-side. Spawn prefab chunks just
  trigger `mark_game_ready`; saves now journal only player edits (generated prefabs are
  regenerated deterministically). Save tests updated accordingly.
- Docs: `docs/GENERATION.md` rewritten for the generic streaming/view/pass interface/prefab
  buffer model; MINI_MINECRAFT, ARCHITECTURE, COMMON_FOUNDATION, MULTIPLAYER, PROJECT_SKELETON,
  VISUAL_CONTENT and README updated; versions 0.13.0.
- Full suite: 739 assertions (208+26+58+117+46+44+69+44+45+23+59).

## [0.12.1] — 2026-12-30

Back to the base: voxel/model documentation, mini Minecraft roadmap and dynamic creative hotbar.

### Added

- `docs/VOXELS_AND_MODELS.md`: end-to-end reference for the base — data-only pack layout,
  shapes (unit-cube polygons, 8 orientations), voxels/registry ids/atlas, `VoxelWorld` volumes
  and edits, CSG model parts + slots + 512 PNG textures, model hierarchy, rigid animations,
  snapshot building, caching and pitfalls.
- `docs/MINI_MINECRAFT.md`: current state of the example game, file responsibilities, boot
  flow, how to add blocks/models/entities, and the roadmap for building the mini Minecraft
  (creative palette UX, entity gameplay, biomes in generator, gameplay data layer).
- Creative hotbar in `examples/mini_minecraft/main.gd` now paginates **every voxel of the
  pack** (preferred blocks first on page 1, remaining sorted by registry id on extra pages;
  `1–0` selects, `Page↑/Page↓` changes page). A block authored in Studio becomes immediately
  placeable after pack reload without editing the script.
- `tests/studio_test.gd`: 3 new assertions (59 total) covering full-pack hotbar pagination and
  Page↑/Page↓ navigation.

### Changed

- README/doc index puts voxel/model base and mini Minecraft guides first; versions 0.12.1.
- Full suite: 719 assertions (208+26+58+117+46+44+49+44+45+23+59).

## [0.12.0] — 2026-12-30

Remove visual effects feature pending redesign; keep pure visual entities.

### Removed

- **Visual effects feature** removed from framework and example:
  - deleted `runtime/visual/voxel_visual_effect.gd` (`VoxelVisualEffect`) and its Studio
    **Effets** page / content type registration (`effect` folder no longer created);
  - `VoxelVisualKit` now registers only the pure `entity` content type + **Entités** page;
  - `VoxelVisualPreview` is entity-only;
  - example effects (`arcane_pulse`, `hit_spark`, `arcane_trail`) and all effect playback calls
    removed; `MiniVoxelVisuals` now seeds only pure entities `golem_sentinel`/`statue_guardian`;
  - removed `docs/screenshots/studio-effects.png` and effect references from README/docs;
  - visual entities remain pure visuals (shared model + scale + role animations, no automatic
    attachment, no effect fields).
- Design notes for the future effects system are kept in
  [docs/VISUAL_CONTENT.md](docs/VISUAL_CONTENT.md#visual-effects--removed-for-now-future-design-notes):
  static vs mobile effects, effects spawning smaller child effects (fireworks, arrows with fire
  trails), texture flipbooks/UV animation and data-configured shaders (packs stay data-only).
  Nothing of that is implemented yet.

### Tests

- `tests/visual_test.gd` reduced to **44 assertions** focused on the visual entity catalogue:
  kit installs only `entity` (no `effect` type, no `VoxelVisualEffect` file/class), entity
  validator/builder/CRUD/Studio page, data-only save/reload/hash (entities only, no effects
  folder), pure `VoxelVisualEntity` roles/velocity/fallbacks/cache/subclass hook/no attached
  effects, 3D preview, example seeds.
- Full suite: 716 assertions green (208+26+58+117+46+44+49+44+45+23+56).

### Changed

- Versions bumped to 0.12.0.

## [0.11.0] — 2026-12-30

Explicit visual effect playback replaces the non-generic pre-attached "aura"; pure visual entities + moving/particle effects.

### Removed

- **Pre-attached effect/aura on visual entities**: removed `effect_id` / `effect_offset` from the
  `entity` content type, its validator, builder, Studio Entités page, 3D preview, snapshot output
  and `VoxelVisualEntity` runtime (`aura_effect` no longer exists; an entity only owns its
  shared model). Removed the example `blue_aura` effect. Aura was not part of either target
  game's design and therefore was not a generic framework feature.

### Added

- **Explicit effect playback API** (`VoxelVisualEffect`):
  - `play(parent, snapshot, effect_id, from_position, from_rotation, from_scale,
    to_position, to_rotation, to_scale, duration = 0.0, options = {})`: plays an effect while
    moving/interpolating from `(P, R, S)` to `(P2, R2, S2)` over N seconds (position lerp,
    quaternion rotation slerp, scale component lerp; Euler rotation in radians for the pose
    variant; transform local to `parent`).
  - `play_between(parent, snapshot, effect_id, from_transform, to_transform, duration = 0.0,
    options = {})` for Transform3D endpoints and `transform_from_pose(position, rotation, scale)`.
  - `spawn(parent, snapshot, effect_id, position, options = {})` for a static pose.
  - Duration `0`/omitted falls back to the definition's default `duration`; options:
    `easing` (`linear`/`smoothstep`/`ease_in`/`ease_out`), `loop`, `free_on_finish`, `duration`.
  - `restart()`, `stop(remove)`, `advance(delta)`, `has_motion`, `motion_from/motion_to`,
    `effect_finished`; motion duration drives pulse expansion/fade, particle emission, light
    fade and model-effect scale/spin, then the node frees itself by default.
- **Particle effects**: effect kind `particles` (replaces `burst`, kept as legacy alias) with
  `continuous` emission mode (one-shot burst vs stream) and `explosiveness`; particle system
  lifetime follows the playback duration. Pulse sphere and animated-model effects remain
  generic recipes; definitions now use default `duration` (no `loop` field — looping is a
  playback option).
- **Example updates**: `MiniVoxelVisuals` now seeds pure entities (`golem_sentinel`,
  `statue_guardian`) and effects `arcane_pulse`, `hit_spark` (particle burst) and `arcane_trail`
  (continuous particle stream); showcase plays `arcane_trail` explicitly from
  `(P,R,S)` to `(P2,R2,S2)` over 2.2 s next to the statue, plus one-shot pulse/burst. No effect
  is attached to an entity.
- **Docs**: VISUAL_CONTENT/README/PROJECT_SKELETON/COMMON_FOUNDATION/ARCHITECTURE updated to
  describe pure visual entities and explicit effect playback (projectile/trail/particle use
  cases); Studio screenshots recaptured.

### Tests

- `tests/visual_test.gd` expanded to **85 assertions**: pure entities (no effect/aura fields or
  child nodes, validators unaffected by effects), pulse, particle burst, continuous particles,
  model effect, loop option, restart/stop, duration override, `play` P/R/S→P2/R2/S2 motion
  (start/mid/end position, quaternion slerp, scale lerp, internal model scale, finish/free),
  `play_between` with Transform3D + smoothstep easing and exact end transform, fallback to
  definition duration, static spawn, previews and Studio pages (`duration`/`continuous`, no
  `loop`/effect fields).
- Full suite: 757 assertions green (208+26+58+117+46+85+49+44+45+23+56).

### Changed

- Versions bumped to 0.11.0.

## [0.10.0] — 2026-12-30

Framework/example separation and generic visual catalogue (data-only visual entities, effects, 3D Studio previews, open runtime classes).

### Added

- **Generic visual catalogue (`addons/voxel_framework/runtime/visual/`)**:
  - `VoxelVisualKit.install(pack, studio=null)`: registers game-agnostic data-only content
    types `entity` (`entities/*.json`) and `effect` (`effects/*.json`) plus declarative Studio
    pages **Entités** / **Effets** (`entities`, `effects`) using `VoxelCreatorSchemaPage`.
  - `entity` definition: shared `model`, `scale`, role→animation map (`animation_idle`,
    `animation_walk`, `animation_run`, `animation_attack`, `animation_hurt`,
    `animation_death`), `walk_threshold`/`run_threshold`, optional looping `effect_id` +
    `effect_offset`, description. Validator checks name/model/scale/animation/effect refs.
    No gameplay stats/AI/loot.
  - `effect` definition: `kind` (`pulse` additive sphere, `burst` GPUParticles3D, `model`
    animated shared model), `color`/`secondary_color`, `size`/`end_size`, `lifetime`, `loop`,
    `emissive_energy`, particle fields (`particle_count`, `speed`, `gravity`, `spread`),
    dynamic `OmniLight3D` (`light_enabled`, `light_energy`, `light_range`), `model_id`,
    `animation_id`, `spin`; validators + builders.
  - `VoxelVisualEntity`: builds shared `VoxelModelInstance` from snapshot entity definitions
    (shared mesh/material cache), applies scale, auto-plays idle, role playback with graceful
    fallbacks (`play_idle/walk/run/attack/hurt/death`, `play_role`), velocity-driven
    `set_move_velocity` with stable role changes, `role_changed`/`animation_finished` signals,
    attaches looping aura `VoxelVisualEffect`, virtual `_on_definition_applied` hook for
    gameplay subclasses.
  - `VoxelVisualEffect`: `spawn(parent, snapshot, effect_id, position, options)`,
    `setup_definition`, `play/restart/stop/advance`, `effect_finished`, looping cycles,
    lifetime-driven size/alpha/light interpolation, model effect animation/scale/spin, burst
    particles.
  - `VoxelVisualPreview`: reusable 3D preview pane (`VoxelPreviewStage`) used by both visual
    Studio pages (entity model+aura or looping effect + info label).
- **Example game visual seeds** (`examples/mini_minecraft/mini_game_visuals.gd`,
  `MiniVoxelVisuals`): `golem_sentinel` (golem model + blue aura), `statue_guardian` (statue +
  arcane pulse), effects `arcane_pulse`, `blue_aura`, `hit_spark`; example showcase now uses
  `VoxelVisualEntity`/`VoxelVisualEffect` with fallback to raw models. Dedicated/client example
  branches install game content types/visuals before building the snapshot/hash.
- **Separate example game layer**: demo moved from `game/` to `examples/mini_minecraft/` with
  renamed `mini_game_content.gd` (`MiniVoxelContent`) and `mini_world_generator.gd`
  (`MiniVoxelWorldGenerator`); root `project.godot` now describes the example workspace and
  points its main scene to `examples/mini_minecraft/main.tscn`; main menu title updated to
  *Mini Minecraft* (example on top of the framework). Framework addon imports nothing from
  the example.
- **Docs**: new `docs/VISUAL_CONTENT.md` (how the framework works, visual catalogue, adding
  block shapes/arms/entities/effects/animations, open classes and Erelia/Vaylora module
  integration sketches); updated README (framework vs example game, visual catalogue, open
  extension table, layout), PROJECT_SKELETON, COMMON_FOUNDATION, STUDIO, paths across docs.
- **Tests**: `tests/visual_test.gd` (63 assertions): kit installation/idempotence, example
  seeds, validators, snapshot custom types, data-only save/reload + hash, pulse/loop/burst/
  model effect runtime (size/alpha/light/particles/scale/spin/finish/queue_free), entity
  roles/velocity/threshold/fallbacks/aura/cache/subclass hook/static fallback, previews, Studio
  entity/effect pages CRUD/field edits/validation; wired into `scripts/test.sh`.

### Changed

- Repository layout: framework remains only in `addons/voxel_framework/`; game layer moved to
  `examples/mini_minecraft/`; tests/tools/scripts/docs updated to the new paths.
- CMake/project versions bumped to 0.10.0.
- Full suite now 735 assertions: 208+26+58+117+46+63+49+44+45+23+56.

## [0.9.0] — 2026-12-30

Generic voxel worlds: pass-based generator, authoritative ENet multiplayer (player-hosted or dedicated, solo hidden local server), per-player streaming, data-only save slots and cloneable project skeleton with main menu.

### Added

- **Pass-based world generator** (`runtime/generator/`):
  - `VoxelGenerator`: ordered pass list (`add_pass`, `add_callable`, `remove_pass`, `move_pass`,
    `clear_passes`, `get_pass`, `set_pass_enabled`, per-pass timings), standalone
    `generate_chunk(coord)` packet, `attach(world)`/`detach()` feeding remote-source streaming
    (`chunk_requested` → passes → `supply_chunk_volume`), `chunk_generated(coord)` signal.
  - `VoxelGenerationContext`: per-chunk ids/orientations buffer, local/world get/set/fill helpers,
    `column_top`, counts, shared `state`, deterministic `unit2/unit3`, `value_noise2/3`,
    `fbm2/3` on world coordinates, orientation packing (turns + vertical flip).
  - `VoxelGenerationPass` base (apply or generate alias) and `VoxelCallablePass`.
  - Built-in passes: `VoxelBaseTerrainPass` (native C++ `generate_chunk_volume` using world
    seed/profile/size), `VoxelEmptyChunkPass`, `VoxelCavesPass` (3D FBM caves below the surface
    with surface margin), `VoxelOreVeinsPass`, `VoxelReplacePass` (range/chance/id swaps) and
    `VoxelPrefabScatterPass` (deterministic world-grid scatter of data-only prefabs, rotated
    block edits, region/spacing/chance/surface placement, horizontal reach over all four turns
    so structures crossing chunk borders generate identically on both sides).
  - Demo pipeline `game/demo_world_generator.gd` (base terrain + caves + ore veins + waystone
    ruin prefabs east of spawn), used by the demo's authoritative server.
- **World additions (C++)**: `VoxelWorld.local_observer_enabled` property (dedicated servers
  with no local player observer), `edits_applied(edits)` signal with normalised changed cells
  `{cell, id, turns, flip}` emitted by `set_voxel_oriented`/`apply_voxel_edits` (while
  `voxel_changed`/`voxels_changed` keep legacy semantics), `generate_chunk_volume(coord)`
  exposing native terrain ids/orientations/hash/voxel count.
- **Authoritative multiplayer (`runtime/net/`)**:
  - `VoxelNetworkChannel` fixed at `/root/VoxelNetworkChannel`: reliable `_c2s`/`_s2c` and
    unreliable-ordered `_c2s_fast`/`_s2c_fast` RPC relay with sender id.
  - `VoxelServer`: ENet listen/dedicated session, protocol + pack SHA-256 handshake with
    `reject` payloads (`pack_hash_mismatch` + `server_hash`, `protocol_mismatch`, `server_full`),
    auth timeout and delayed disconnect, host registration (`register_host`,
    `set_local_player_state`), peer table, per-player world observers from states, per-peer
    chunk request queues with dedupe/wait/drop and `chunks_per_tick` throttle, strict own
    observer option or shared wanted-union interest, edit intent validation/filter hook, edit
    journal per chunk + monotonic revision + batched `chunk_edits` broadcasts, silent journal
    replay on server `chunk_loaded`, player join/leave/state broadcasts, event relay with
    policy hook, custom messages, `mark_game_ready`/late-join metadata, `export_journal_edits`/
    `import_journal_edits`/`reset_journal`.
  - `VoxelClient`: real ENet client for remote-source `VoxelWorld`, queue of wanted chunks
    (including ones pending before attach), chunk request sending, welcome config/spawn/
    player snapshot application, `supply_chunk_volume`, edit buffer for unloaded chunks replayed
    on `chunk_loaded`, automatic remote-player observers (id = peer id) by default, player
    table/signals, events/messages, `request_edits`/`request_voxel_edit`,
    `send_player_state(state, reliable=false)`, save message helper.
  - `VoxelServerLauncher`: hidden local dedicated server subprocess launcher on a free loopback
    UDP port with ready-file handshake, parent-pid monitoring helper (`/proc` on Linux),
    process stop/kill, arg parsing helpers; `pick_free_udp_port`.
  - `VoxelRemotePlayerProxy`: optional proxy avatar (capsule/head/visor/name label) driven by
    replicated player dicts with interpolation.
- **Save/load (`runtime/save/voxel_save_store.gd`)**: JSON slots in `user://saves`
  (`capture/server world config + terrain profile + player + journal edits + meta`,
  `write_slot`, `read_slot`, `list_slots`, `delete_slot`, `encode/decode_player`,
  `is_compatible` by format + pack hash, slot sanitization). Client save requests (`save_game`)
  merge the requester's state snapshot on the authoritative server, write the save and
  broadcast `save_result`; host saves locally. Hidden/dedicated servers load with
  `--load-save slot` before world creation (world settings, player spawn, imported journal,
  skip room rebuild when `structure_built`), replaying edits as chunks load.
- **Cloneable project skeleton / demo integration**:
  - Main menu on launch: Solo (hidden local dedicated server + ENet client), Héberger/Rejoindre
    (`host:port`), Charger une partie list of compatible saves, Quitter; CLI `--solo`,
    `--host`, `--join`, `--load-save`, `--voxel-server`.
  - Demo main branches: deferred dedicated server runner (`--voxel-server`, `--port`,
    `--ready-file`, `--parent-pid`, `--load-save`), hidden solo launch, listen host (demo pass
    generator, room/course built once chunks are resident, host player id 1), remote client
    (remote source, saved spawn, room/course ready from `game_ready`, no local generation),
    pause menu host/join/save/load/main-menu controls, remote proxies, player replication,
    client edit intents, pack-save hidden server restart (solo) or host rebuild.
  - `VoxelContentPack.hash_directory` read-only SHA-256 helper; `content_hash(save_first=false)`
    option.
- **Docs**: new `GENERATION.md`, `PROJECT_SKELETON.md`; rewritten `MULTIPLAYER.md`; updated
  `ARCHITECTURE.md`, `COMMON_FOUNDATION.md`, `README.md`.
- **Tests**: `tests/generator_test.gd` (49), `tests/multiplayer_test.gd` (44, real ENet
  dedicated subprocess + two real client subprocesses + in-process listen host + pack mismatch
  rejection), `tests/save_load_test.gd` (45, addon save store/journal + full demo solo
  save→load→menu flow + player-hosted main with real client subprocess/proxies/host save), fixture `tests/fixtures/net_fixture.{gd,tscn}`; `studio_test.gd` expanded
  to 56 checks (main menu, hidden local server solo startup, pack-save server restart); all
  wired into `scripts/test.sh`. Full suite: 208+26+58+117+46+49+44+45+23+56 = 672 assertions
  green.

### Changed

- Default launch now opens the skeleton main menu; `--solo` preserves direct hidden-multiplayer
  startup for tools/tests. `tools/capture.gd` and `tests/studio_test.gd` start Solo explicitly
  and wait with wall-clock timeouts for the real ENet/server startup.
- Player state packets are unreliable-ordered by default with reliable option for critical
  transitions; save requests include a current player-state snapshot to avoid ordering races.
- CMake and `project.godot` versions bumped to 0.9.0.

## [0.8.0] — 2026-12-30

Shared Erelia/Vaylora foundation audit: prefab runtime, shared model caches and configurable terrain profile.

### Added

- **Prefab runtime** (`runtime/prefab/prefab_runtime.gd`, `PrefabRuntime`):
  - `transform_cell` / `transform_position` / `transform_block` / `transform_marker` using the
    Sparkle quarter-turn convention (cell `(x,z)->(z,-x)`, continuous `(x,z)->(z,1-x)`), block
    `turns` composed modulo 4 with vertical `flip` preserved;
  - `build_prefab(data, origin, turns)` returns world-space block edits, markers (with `cell`,
    `local_position`, `prefab_position`), world/local `AABB` bounds and counts;
  - `load_prefab(id_or_name, dir)`, `find_markers(markers, tag)`, `find_marker(markers, tag)`;
  - `apply_to_world(world, prefab, origin, turns, dir)` applies blocks through
    `VoxelWorld.apply_voxel_edits`, returns `ok`, `applied`, `missing` (blocks in unloaded
    chunks), markers and bounds.
- **Shared model runtime improvements** (`VoxelModelInstance`):
  - `setup_from_snapshot(snapshot, model_id, mesh_cache)` spawns shared models directly from a
    content pack snapshot and returns `false`/clears for unknown model ids;
  - the optional cache dictionary now also shares materials under `@material:<part_id>` in
    addition to baked part meshes, so instances using the same cache reuse meshes and materials.
- **Configurable terrain profile** (`VoxelWorld.terrain_profile`):
  - data-driven built-in generator: height `base`/`amplitude`/`min`/`max`/`cutoff_y` + octave
    list (`frequency`, `weight`, `offset`, `seed_offset`), `layers` (`surface`, `subsurface`,
    `fill`, `subsurface_depth`), `trees` (`enabled`, `density`, `min_surface_height`,
    `trunk_min`, `trunk_max`, `trunk`, `leaves`), `plateau` (`enabled`, bounds, `top`,
    `tree_margin`);
  - defaults reproduce the previous starter terrain exactly; partial overrides are merged with
    defaults; `get_terrain_profile()` returns the effective profile; changing the profile
    restarts streaming and regenerates chunks; worker threads receive the profile copy.
- **Audit documentation**: new [docs/COMMON_FOUNDATION.md](docs/COMMON_FOUNDATION.md) with the
  Erelia/Vaylora status matrix, how to share packs/models/prefabs between both games, what
  stays game-specific and the remaining common gaps (multiplayer transport, pack distribution,
  generation passes, gameplay data layer); updated README, ARCHITECTURE, STUDIO.
- **Tests**: `tests/shared_foundation_test.gd` (46 checks): identical packs/hashes/models/
  animations across two game directories, snapshot spawning and shared mesh/material caches,
  prefab runtime transforms/placement/markers/bounds/missing-chunk reporting, custom terrain
  profiles (flat/layers/trees/plateau disabled + live profile reload); wired into
  `scripts/test.sh`.

### Changed

- Demo-only terrain constants (plateau, layers, tree shape parameters, default octaves) are
  now defaults of the C++ `TerrainProfile` instead of hardcoded generator branches.
- CMake and `project.godot` versions bumped to 0.8.0.

## [0.7.0] — 2026-12-30

Extensible content framework: game-defined content types and custom Voxel Creator pages.

### Added

- **Generic content types in `VoxelContentPack`**:
  - built-in types (`shape`, `voxel`, `part`, `model`, `animation`) and game-defined custom
    types share one API: `register_content_type(spec)` / `unregister_content_type`,
    `has_content_type`, `get_content_type_ids`, `get_content_type_schema`,
    `get_content_defs`, `get_content_def`, `has_content`, `next_content_id`,
    `create_content`, `set_content_def`, `duplicate_content`, `delete_content`,
    `validate_content_type`, `validate_content_entry`, `build_content`;
  - custom type specs declare `id`, `folder`, `label`, `plural`, optional
    `validate(data, pack, id)` and `build(pack, id, data)` callables; defs persist as
    `<pack>/<folder>/<id>.json`, deleted entries remove stale JSON, registration before or
    after `load_dir` reads existing folders;
  - `pack.validate()` includes custom validators with `"Label id : ..."` prefixes; custom
    definitions appear in `build_snapshot(true)["custom"][type][id]` (builder result or deep
    copy); custom folders are automatically included in `content_hash()` and `export_zip()`;
  - generic pack file helpers `read_json_file`, `write_json_file`, `write_png_file` (safe
    relative paths, snapshot invalidation).
- **Extensible Voxel Creator page registry**:
  - `VoxelCreator.register_page(spec)` / `unregister_page(id)` / `get_page_ids()` /
    `get_page_specs()` / `get_active_page()`, `pages_changed` signal; descriptors support
    `script` or `factory`, `config`, `order`, `tooltip`; pages can be registered before or
    after `setup()`/`_ready()`, invalid/duplicate descriptors and built-in ids are rejected;
  - `VoxelCreatorPage` base class: `configure`, `prepare_pack`, `_build_page`, `refresh`,
    `on_shown`/`on_hidden`, `notify_changed`, `open_page`, `make_standard_layout`
    (3-column themed layout helper) and inherited `VoxelCreatorUi` helpers;
  - `VoxelCreatorSchemaPage`: declarative CRUD page generated from field descriptors
    (`string`, `text`, `int`, `float`, `bool`, `color`, `vec3`, `option`, `content_ref`) with
    auto name field, optional preview callable, auto-registration of its custom content type,
    live per-entry validation, stale content-ref visibility, `selection_changed` /
    `data_changed` signals and programmatic helpers (`select_entry`, `set_field_value`,
    `refresh_preview`, `_on_new`, `_on_duplicate`, `_on_delete`);
  - built-in pages now live in the same registry/order system (tabs unchanged).
- **VoxelStudio custom pages**: `register_content_page(spec)` /
  `unregister_content_page(id)` / `get_custom_content_page_ids()` apply custom pages to the
  embedded content document whether called before `setup()`/`open_studio()` or after; pack
  saving/reloading and prefab documents are unaffected.
- **Demo example**: `game/demo_custom_content.gd` (`DemoCustomContent.install(pack, studio)`
  called from `game/main.gd`) registers a data-only `biome` content type (folder `biomes`,
  validator, builder, 3 seeded biomes) and a declarative `Biomes` page with preview.
- **Docs**: new [docs/EXTENDING_CONTENT.md](docs/EXTENDING_CONTENT.md) (content type schema,
  generic API, custom page lifecycle, schema page field reference, runtime consumption and demo
  example); updated ARCHITECTURE, CONTENT_PACK, README.
- **Tests**: `tests/extensibility_test.gd` (117 checks) + fixture `tests/custom_page_fixture.gd`
  covering custom content types, persistence/hash/zip/reload, page registry/lifecycle, schema
  page fields/CRUD/validation/preview, studio custom pages and demo Biomes; wired into
  `scripts/test.sh`.

### Changed

- `VoxelCreator` builds its header tabs from a page-spec registry instead of a fixed loop;
  built-in pages still open by id and existing APIs are unchanged.
- `VoxelContentPack` snapshots gain a `custom` dictionary (empty when no custom type is
  registered); `load_dir()` / `save()` handle custom type folders.
- CMake and `project.godot` versions bumped to 0.7.0.

## [0.6.0] — 2026-12-30

Sparkle-style occlusion mesher and multiplayer-ready multi-observer world streaming.

### Added

- **Occlusion-aware mesher** (`src/content/voxel_occlusion.*`, `src/content/voxel_mesher.*`,
  reworked `voxel_mesh.*`): Sparkle's occlusion principle ported to the C++ core:
  - per-definition, per-orientation baked shapes (`8` orientations = 4 horizontal turns +
    vertical flip) with atlas UVs/colours pre-applied; polygons split into boundary faces (all
    vertices on a unit-cube plane) and inner shells, matching Sparkle's `boundaryOf` rule;
  - exact 2D polygon subtraction (Sutherland-Hodgman clipping with orientations, UV/normal/colour
    interpolation, tolerance constants matching Sparkle) between source boundary polygons and
    opposite-facing neighbour boundary polygons;
  - neighbour-aware meshing across chunk borders (`NeighbourVolumes` on all 6 faces), inner
    shells hidden only when all six neighbours fully occlude the cell, full-face/full-cube
    shortcuts, `blockerCanOcclude` shortcut, isolated-cell prebuilt fast path;
  - persistent per-worker templates and a two-tier occlusion cache (thread-local results in
    front of a thread-safe world-lifetime `OcclusionCache`);
  - sequential non-indexed interleaved vertices for render + collision from one buffer, UVs
    baked once at spec build, plus `get_chunk_info` and mesh stats (`outer_faces_clipped`,
    `outer_faces_fully_occluded`, `inner_skipped_closed`, `isolated_cells`, cache counters);
  - `VoxelRegistry.debug_mesh_volume(volume, neighbours)` helper for tools/tests.
- **Multiplayer-ready world infrastructure** (`VoxelWorld`):
  - worker pool (`worker_threads`, 1–4, default 2) generating and occlusion-meshing from
    immutable `shared_ptr<const Volume>` snapshots, priority heap ordered by observer cost
    (remesh jobs first), stale-result rejection by mesh revision;
  - **multi-observer streaming**: local observer (id `0`) + extra observers (`id > 0`) for
    networked players, positive/negative priorities (clamped ±1000), per-observer radius,
    union-of-interests wanted set, one-chunk hysteresis, per-observer chunk lists
    (`get_observer_chunks`, `get_wanted_chunks`, `get_loaded_chunks`, `get_stream_observers`),
    cheap per-frame position updates (recompute only when a chunk center changes);
  - cross-chunk occlusion reconciliation: loading/unloading a chunk queues neighbour remeshes
    only when both boundary layers contain solid cells; edits (`set_voxel_oriented` /
    `apply_voxel_edits`) use copy-on-write volume snapshots and synchronously remesh the edited
    chunk plus interacting loaded neighbours, cancelling stale remesh jobs;
  - **remote chunk source** for clients: `set_remote_source(true)` emits `chunk_requested`
    instead of generating; `export_chunk_volume(coord)` returns ids/orientations/size/hash;
    `supply_chunk_volume(coord, ids, orientations)` loads and meshes a server chunk; remote
    observers around other players trigger requests for chunks around them too;
  - new `chunk_requested`, `chunk_remeshed` signals and extended stats/diagnostics.
- **Docs**: new [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md) (implemented streaming primitives,
  server/client flow, chunk subscription protocol, edit replication and ENet roadmap), updated
  ARCHITECTURE, CONTENT_PACK, README.
- **Tests**: `tests/occlusion_test.gd` (26 checks: exact clipping areas/triangles, all 8 slope
  orientations, inner shells/closed cells, isolated fast path, determinism, cross-volume
  consistency) and `tests/world_streaming_test.gd` (58 checks: multi-observer union, observer
  moves/unloads/hysteresis, node targets, remote source request/supply, cross-chunk occlusion
  reconciliation, neighbour remesh on edits, cache reuse); both wired into `scripts/test.sh`.

### Changed

- `VoxelWorld` stats extend the existing keys (`generated_chunks`, `loaded_triangles`, timing,
  view radii) with `remeshed_chunks`, `worker_threads`, `stream_observers`, `wanted_chunks`,
  `queued_chunks`, `pending_remesh`, `remote_source`, `requested_chunks`, occlusion cache
  counters, `last_mesh_stats` and cumulative face/clipping/isolation counters.
- Cube/custom voxel meshes are now built through the unified template path; preview meshes and
  collision shapes are non-indexed triangle lists (same visual winding).
- Chunk edits no longer remesh the whole chunk synchronously without neighbour awareness: only
  edited chunks and loaded neighbours whose boundary planes interact are rebuilt.
- CMake project version 0.6.0; `project.godot` version 0.6.0.

### Compatibility

- Existing GDScript APIs (`VoxelWorld` properties/methods, signals, `VoxelRegistry`
  previews, Voxel Studio, prefabs, content pack format) are unchanged; the default worker count
  is now 2 instead of 1.

## [0.5.0] — 2026-12-30

Physics playground, FPS/TPS camera toggle and reusable in-game Voxel Studio.

### Added

- **Default shapes/voxels**: `wall` (thin 1×1×0.25 panel) and `muret` (0.75-high low wall with
  cap) CSG shapes; starter pack grows to **9 shapes / 25 voxels** (v1.1.0) with `wall_stone`,
  `muret_stone`, `wall_planks`, `muret_planks`, `stairs_stone`, `stairs_bricks`.
  `VoxelContentPack.load_or_create` now replaces `user://pack` when the bundled starter pack
  version is newer.
- **Physics course** (`game/physics_course.gd`) east of the hall, built in the same batch as the
  predefined room: obstacle rows (0.5 slab curb → 0.75 stone muret → 1-block planks step →
  2-high stone wall with 2-wide doorway), a 4-block platform reached by 2-wide stone stairs or a
  2-wide stone slope ramp, stone/wood muret guard rails, an open drop lane, and a 3-high
  thin-wall enclosure with brick/ore corner pillars, doorway lintels and an S-path partition.
- **FPS / TPS toggle** (`V`): third-person `SpringArm3D` camera with sphere probe/wall pull-in,
  mouse-wheel zoom, procedural player avatar visible only in TPS, constant-reach aiming; HUD
  shows grounded/air state, speed and FPS/TPS mode; player jump also accepts `ui_accept`.
- **Reusable in-game Voxel Studio** in the addon (`addons/voxel_framework/runtime/studio/`,
  `runtime/prefab/`): future games instantiate `VoxelStudio`, call `setup(pack, snapshot)` and
  wire its single open call `open_studio()` to a key/menu (signals `opened`, `closed`,
  `pack_saved`, `prefab_saved`). Everything else is provided out of the box:
  - **dedicated HUD with an open-files bar**: tabs for the content pack (`Contenu · <pack>`) and
    any number of prefab documents (`Prefab · <nom>`, `●` dirty marker, `×` close button with
    save/discard/cancel confirmation), **+ Prefab** button, **Fermer (Échap)**; each document
    keeps its own state; closing/reopening restores open tabs and the last active document;
  - **content document**: embedded `VoxelCreator` (Forme, Voxel, Partie, Modèle, Animation pages,
    validation, pack save) with dirty tab marker; saving updates all open prefab documents and
    emits `pack_saved` for the host to reload its world;
  - **prefab documents** (`PrefabEditor`, one per tab): empty stage with only a **1×1 grid at
    y=0** (48×48 cells, batched `MultiMesh` rendering, DDA + grid raycast), creative fly camera
    (ZQSD/WASD, Space/Shift, Ctrl/Alt), UI cursor (`Tab`), creative inventory (`E`) with atlas
    icons and a 9-slot shortcut bar (`1`–`9`, mouse wheel), ghost preview, left-click break,
    right-click place, `R` rotation (0/90/180/270°), `T` vertical inversion, **tagged markers**
    (`M` mode: tag + hidden text note, suggestion chips `anchor`/`connection`/`spawnA`/`ChestA`,
    colored editor gizmos + billboard labels, marker list, edit/delete dialog), **Vider** and
    **Enregistrer** (`Ctrl+S`);
  - **prefab files**: data-only JSON under `user://prefabs/<id>.json` (`PrefabStore`) with
    sorted oriented blocks and markers (tag, hidden text, position); prefab list opens saved
    prefabs into tabs; validation and roundtrip;
  - **isolation**: the studio renders its prefab stages in an offset world with render layer 2
    and its own sun, masks host lights while open, manages mouse capture/cameras and restores
    the previous camera and light masks on close — games only pause/resume their own player via
    `opened`/`closed`;
  - no console: prefabs are edited and saved purely through the studio UI.
- **Demo game** (`game/main.gd`): wires the studio with a single open call (pause menu button,
  F7 = content pack, F8 = new prefab document), pauses/resumes the player through
  `opened`/`closed`, reloads the world on `pack_saved`; 10-slot hotbar palette
  walls/murets/stairs/ramps/slabs, HUD physics readout, updated hints. The earlier experimental
  console and standalone prefab creator were removed in favour of the unified studio.
- **Docs & screenshots**: `docs/STUDIO.md` (integration guide, API, prefab JSON format),
  updated README/ARCHITECTURE/CONTENT_PACK, screenshots for the physics course, TPS view,
  studio prefab document, creative inventory, marker dialog and content document.
- **Tests**: 208 headless assertions (`tests/tests.gd`), 23 physics/camera assertions
  (`tests/walk_test.gd`) and 46 Voxel Studio integration assertions (`tests/studio_test.gd`,
  part of `scripts/test.sh`).

## [0.4.0] — 2026-12-30

First milestone of the clean repository: generic content core, in-game creator and simple
voxel game demo.

### Added

- **C++ GDExtension core** (Godot 4.8, godot-cpp 10.0.1-stable, C++23):
  - shape CSG and shells (`VoxelShape`), voxel definitions and registries with shape-aware
    meshing, atlas UVs and custom-shape polygons;
  - **oriented voxels**: per-cell horizontal turns (0–3) and vertical flip, eight oriented
    shape mesh variants, Sparkle-compatible orientation transform, hashing;
  - **model parts** (`VoxelModelPart`): free boxes/prisms combined with CSG, articulation
    slots, baked mesh with deterministic UV atlas and generated PNG texture;
  - **models** (`VoxelModel`) and **animations** (`VoxelAnimation`): Sparkle-style rotation on
    joints `(node, slot)`, translation and scale on nodes, keyframes and validation;
  - **3D chunked world** (`VoxelWorld`): 16³ chunks, worker-thread deterministic terrain and
    trees, 3D streaming around a target, collision bodies, DDA raycast, edits, oriented voxel
    placement and content reload.
- **Runtime GDScript**:
  - `VoxelContentPack`: JSON + PNG data-only pack, canonical SHA-256 hash, zip export,
    validation and C++ resource snapshots;
  - `VoxelModelInstance`: part hierarchy through articulation slots, cached meshes, animation
    playback without remeshing;
  - `VoxelPreviewStage`: orbit preview with lighting, framing, picking and slot markers.
- **In-game creator (F7)** with five pages: Forme (face picking, extrusion/pockets,
  through-holes, undo, validation), Voxel (ID, shape, sprites per slot, atlas grid, orientation
  preview, atlas import), Partie (free forms, CSG, slots with 3D markers, texture
  generate/export/reload/regenerate), Modèle (hierarchy, slots, transforms, animation preview),
  Animation (tracks, keyframes, timeline scrubbing, playback).
- **Default shapes**: Sparkle-compatible `slab`, `slope` and `stairs` fixtures (plus CSG
  `post`, `window`, `bracket` extras), 19 starter voxels including planks/stone slopes, stairs
  and slabs.
- **Demo game**: streaming world, first-person player, voxel break/place with `R` rotation and
  `F` vertical flip, hotbar 1–9, showcase golems with walk/idle animations, pause menu with
  creator entry.
- **Starter pack** generated by `tools/make_starter_pack.gd`: procedural 4×4 pixel-art atlas,
  7 shapes, 19 voxels, 6 parts with generated textures, 2 models, 2 animations.
- **Predefined spawn room**: flat spawn plateau in the generator, large open-air hall with
  windows, upside-down slab mezzanine with slab curbs/posts reached by a slope ramp, 4-wide
  grand staircase (`stairs_planks`) to a landing/door, covered corridor with windows and a
  smaller raised covered room; showcase models placed inside the rooms; batch voxel edits and
  player step-up for stairs.
- **Tests & tools**: 109 headless assertions (`tests/tests.gd`) + physics walkability test
  (`tests/walk_test.gd`), `tools/validate.gd`,
  `tools/capture.gd`, `scripts/build.sh`, `scripts/test.sh`, documentation and screenshots.

### Not yet implemented

- Multiplayer (authoritative ENet server/client, solo localhost server, dedicated server),
  server mods, pack handshake/HTTP distribution and capability negotiation.
- Entities, interactions, declarative UI, effect primitives, sounds.
- Pluggable generator passes and Erelia-specific content (biomes, prefabs, levels).
