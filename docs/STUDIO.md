# Voxel Studio — ready-made in-game editor

`VoxelStudio` is the out-of-the-box editing suite shipped with the addon
(`addons/voxel_framework/runtime/studio/voxel_studio.gd`). Future games built on the framework
do not have to rebuild authoring tools: they add one node and wire **one open call**. The studio
provides a dedicated HUD with an **open-files bar** at the top (one tab per open document), the
full content editor and embedded prefab editors. Prefabs are plain editor documents — there is
no console involved.

## Game integration

```gdscript
# In your game scene/script:
var studio: VoxelStudio

func _ready() -> void:
    studio = VoxelStudio.new()
    add_child(studio)
    studio.setup(pack, snapshot)                 # VoxelContentPack + C++ snapshot
    studio.pack_saved.connect(_reload_content)   # optional: rebuild world/registry on save
    # optional: register game-defined content pages (see docs/EXTENDING_CONTENT.md)
    studio.register_content_page(my_custom_page_spec)
    studio.opened.connect(func(): player.set_playing(false))
    studio.closed.connect(func(): _enter_playing())

# Wire this single "open" function to a key or a pause-menu button:
func _on_open_editor_pressed() -> void:
    studio.open_studio()
```

That is the whole integration. `VoxelStudio` owns its 3D stage (isolated at a far world offset,
render layer 2, its own sun and camera environment), its cameras, mouse capture and UI input.
It does **not** need the host to hide its world; it masks the host lights while open and
restores the previous camera and light masks when closed. The host only pauses/resumes its own
player through `opened` / `closed` (in the demo, `main.gd` does exactly that).

### API summary

| Member | Purpose |
| --- | --- |
| `setup(pack, snapshot := {})` | Bind the working `VoxelContentPack` and C++ snapshot (built from the pack if omitted). |
| `open_studio(prefab_name := "")` | **Main open call.** Opens the studio on the last active document (or the content pack); with a name, opens/activates that prefab document. |
| `open_content_document() -> VoxelCreator` | Opens the studio directly on the content pack document (creator pages), even when a prefab tab was active, and returns the pack editor. |
| `new_prefab_document(prefab_name := "")` | Opens the studio and creates a new empty prefab tab (unique name if omitted). |
| `open_prefab_document(prefab_name)` | Opens the studio and loads a saved prefab into a tab, or activates its existing tab; returns `{ok, doc_id, name, id, blocks, markers, marker_list, ...}`. Pristine active prefab tabs are reused. |
| `close_studio()` | Hides the studio, restores the previous camera/mouse/lights and emits `closed`. |
| `close_document(doc_id)` | Closes a prefab tab (asks confirmation when dirty). |
| `on_pack_reloaded(pack, snapshot := {})` | Sync the studio after the host reloaded the pack/registry. |
| `get_pack_editor() -> VoxelCreator` | Embedded content editor (pages, validation, `save_pack()`). |
| `register_content_page(spec) -> bool` | Register a game-defined creator page (schema page or `VoxelCreatorPage` script/factory) in the embedded content document, before or after setup. |
| `unregister_content_page(id) -> bool` | Remove a custom content page (built-in pages are protected). |
| `get_custom_content_page_ids() -> Array` | Ids of the custom pages registered on the studio. |
| `get_active_prefab_editor() -> PrefabEditor` | Active prefab document (or `null` when the content tab is active). |
| `get_open_documents() -> Array` | Snapshot of open tabs: `{id, kind, title, active, dirty, name, ...}`. |
| `prefab_dir` | Directory for saved prefabs (default `user://prefabs`). |
| Signals | `opened()`, `closed()`, `pack_saved(pack)`, `prefab_saved(path, prefab_name)`, `active_document_changed(doc_id)`. |

Host pack reload flow: when the content document saves, `VoxelStudio` rebuilds its snapshot,
updates every open prefab editor's registry/inventory/hotbar and emits `pack_saved(pack)`. The
host then reloads its world/registry and may call `studio.on_pack_reloaded(pack, snapshot)` to
share the rebuilt snapshot (optional, the studio already updated itself). In a multiplayer
default game the authoritative world lives on the server: the demo's `examples/mini_minecraft/main.gd` handles
`pack_saved` by stopping/reconnecting the client, restarting a fresh hidden local dedicated
server for Solo (so it loads the updated pack and pack hash), or rebuilding the world/room in a
player-hosted session; remote clients must reload the same pack.

## Open-files bar (top HUD)

- **Content tab** — `Contenu · <pack name>` (with `●` when the pack has unsaved edits). It hosts
  the seven Voxel Creator pages (**Matériaux**, **Forme**, **Collision**, **Voxel**,
  **Partie**, **Modèle**, **Animation**), the visual entity page and any **custom game
  pages** registered with `register_content_page()`, with validation status and
  **Enregistrer**. Pages are grouped in a compact **grouped navigation bar**: single-page
  groups are direct buttons, multi-page groups open a radio-checked menu (pages sharing a
  `group` id are listed together, e.g. built-ins + Entités under **Visuels**). The active
  page title is shown next to the groups; the header never uses a horizontally scrolling tab
  strip.
- **Prefab tabs** — `Prefab · <name>` (with `●` when dirty), each with a `×` close button. Any
  number of prefabs can stay open simultaneously; each tab keeps its own stage, camera, hotbar,
  markers and modal state. Clicking a tab activates its editor/camera/UI.
- **`+ Prefab`** — creates a new empty prefab document (auto name `nouveau_prefab`,
  `nouveau_prefab_2`, … avoiding open and saved names) and switches to it.
- **`Fermer (Échap)`** — closes the studio. Reopening restores all still-open tabs and the last
  active document. Closing a dirty prefab tab opens a confirmation modal: **Enregistrer et
  fermer**, **Fermer sans enregistrer** or **Annuler**.
- The content tab is permanent (it is never closed; closing the studio just returns to the game).

## Content document (pack editor)

The embedded `VoxelCreator` hosts the voxel chantier pages:
- **Matériaux**: material CRUD, atlas PNG import, tile grid columns/rows with overlay, tint,
  roughness, metallic, alpha_mode/cull_mode, emission color/energy and a live 3D preview with
  the fixed base voxel shader + editor-only environment toggle (day/neutral/dark with glow).
- **Every content page is viewport-first with no left list/inspector panel.** Each page puts
  its entries behind an icon-only document-bar **« Ouvrir un matériau / voxel / forme /
  collision / partie / modèle / animation / biome / entité »** menu (radio-checked current
  entry, `VoxelDocumentBar`) above the viewport, plus direct icon-only actions with tooltips
  (Nouveau, Dupliquer, Suppr., contextual actions such as Vider, Éditeur Voxel/Modèle/Partie,
  Importer un atlas PNG, Importer rendu). The minimal right inspector stays visible (hidden
  while a modeling tool is active on Forme/Collision/Partie).
- **Forme / Collision / Partie** share the same **viewport-first SketchUp-style workspace**
  (`VoxelSketchWorkspace`). All modeling/toolbar/action buttons are icon-only
  (`addons/voxel_framework/icons/*.svg`) with tooltips and keyboard shortcuts. Modeling itself happens directly in the 3D preview: floating
  **Sélection / Crayon / Rectangle / Cercle / Pousser/Tirer** palette, **Annuler / Rétablir**
  buttons (Ctrl+Z / Ctrl+Shift+Z), snap toggle (follows the grid step, 0.05 by default),
  **Réglages** button opening a compact page settings panel, bottom status/measurement bar
  (signed numeric depth + Valider / Annuler), keyboard shortcuts (Espace = Sélection, L =
  Crayon, R = Rectangle, C = Cercle, P = Pousser/Tirer, Échap = annuler, Entrée = valider),
  ground grid / face / point / outline overlays and live candidate preview. The ground grid uses a depth-masked overlay shader: it stays visible around the model but never draws across the part/shape/slots silhouette. **Crayon** places edge strokes on a visible face or on the y=0 ground plane: click after
  click adds segments to the chain, endpoints/edges snap to existing sketch geometry with
  **stroke-first priority over the grid** (a new point dropped on an existing segment splits
  that segment in two at the snapped location; grid snapping is the fallback), and
  after **every** added stroke the sketch layer checks whether a closed coplanar loop now
  exists — if so it creates a planar sketch face (fill + outline), and a stroke cutting an
  existing sketch face splits it into two faces (deleting the cutting stroke merges them
  back); double-click/Enter ends the chain, Escape cancels it. Clicking a stroke in
  Sélection opens the Forme **stroke inspector**: both endpoints XYZ (constrained to the
  stroke support plane), a lock button per endpoint, length (moves the unlocked point along
  the segment), angle in degrees within the plane (reference +X projected, falling back to
  +Y on a vertical YZ plane without X; +90° toward +Z on ground) and a text button
  **Supprimer le trait** (also Suppr). Inspector action buttons (stroke delete, face
  deselect, Partie slot/texture actions) are text-labelled; icon-only buttons are kept for
  the drawing toolbar/document bar.
  **Rectangle** places a first corner then the opposite corner on a face or y=0; **Cercle**
  places the center then drags (or clicks) the diameter on a face or y=0 — circles use 32
  points by default and the settings panel sets the point count (3–64) for future circles
  only, leaving existing geometry untouched. **Pousser/Tirer** acts on solid faces or detected
  sketch faces (click or Valider commits; positive adds, negative carves). Extruding a sketch
  face removes the old sketch face and its non-shared strokes so only the solid volume
  remains; a negative extrusion that would collapse the volume back onto its origin plane
  clears the solid and converts the face boundary back into sketch segments in reverse
  order. Sketch strokes/faces are stored separately in the shape/collision/part JSON
  (`sketch`), with Undo/Redo and persistence. A shape/collision containing only sketch
  geometry is shown as valid (`Esquisse valide.`) and does not add a pack validation error
  until it is extruded into a solid. While a modeling tool is active the right
  inspector is hidden (full-width viewport) for lighter modeling; the settings panel stays
  available from the toolbar. Collision and Partie share the same stroke pencil, sketch
  faces, extrusion consumption and Delete/Suppr stroke removal; the full stroke inspector
  fields live in the Forme page. The **page settings** panel also controls the always-visible
  hierarchical ground grid: thin lines at the grid step (default 0.05), medium lines every
  0.1, bold lines for 0 / 0.5 / 1 (multiples of 0.5), overflowing 0.2 outside the 1×1×1 cube
  (step, overflow and visibility are editable, with a 2D visual grid preview); the grid snaps
  together with the magnet and is visible in every modeling tool. The right inspector is
  intentionally minimal: metadata/validation only (+ contextual face inspector and ground slot
  for Forme; articulation slots/texture for Partie); legacy hole/box/prism buttons, face
  extrude/profile helpers and hidden form editor controls are removed from the UI and the API
  (modeling uses only Crayon / Rectangle / Cercle + Pousser/Tirer).
- **Forme — contextual face inspector + UV editor**: in Sélection, clicking a face
  highlights/selects it (translucent fill, bright outline and **numbered 3D markers/labels**
  at each polygon vertex) and opens the **Inspecteur de face** (current face only: name, slot,
  vertex/triangle count, area, normal, and **UV DU SLOT**). Clicking another face updates it without
  reopening; clicking the already selected face does nothing. **Échap** (or clicking empty
  space) deselects the face and shows **Infos de la forme** with a clickable face list,
  ground slot picker and validation. Renaming a face stores optional `name` metadata on the
  polygon; editing the slot renames the shape slot (splitting/merging as needed) and syncs the
  slot maps of every voxel using that shape (existing tile/flipbook config preserved/copied).
  The **UV DU SLOT** section embeds a 2D 0–1 UV square (`VoxelUvEditor`): any simple face polygon
  is supported — triangle (3 points), quad or convex/concave N-gon (e.g. an 8-vertex staircase
  side); concave faces are ear-clipped and the UV square draws the same triangle split as the
  mesher/preview. Points can be dragged inside [0,1], and a scrollable per-vertex row list
  allows selecting a numbered vertex (highlighted yellow in the 3D face overlay) and editing
  U/V SpinBoxes (0..1, step 0.01). UV edits persist to the shape JSON `uvs`; a full drag is
  one undo step (Ctrl+Z restores previous UVs) and the mesher adds each slot's tile/span
  offset when baking chunk vertices. **Through-holes/tubes**: pushing a profile on a face
  inward by the full depth (`-1.00`) carves a hole through the shape; after CSG, coplanar
  pieces merge so the top and bottom rings become **single faces with holes** (outer loop +
  hole loop) and the inner walls stay separate editable inner-shell faces (closed square
  tube: 10 faces = 2 hole faces + 4 outer walls + 4 inner walls). A hole face shows all its
  points numbered outer loop first then hole loop (e.g. 1–4 outer, 5–8 hole), the UV square
  draws the outer and hole outlines with 8 triangles connecting them, the per-vertex rows
  edit outer and hole UVs alike, and the info line reports `8 sommets · 1 trou · 8 triangles
  · aire 0.8400`. Clicking the ring selects the hole face; clicking inside the opening does
  not. Visible inner walls can be clicked through the opening; vertex labels/dots are
  depth-tested so hidden inner faces do not bleed through outer walls. **Pousser/Tirer works
  on a hole face too**: the push profile carries its hole loops; pushing the tube top ring
  inward by `-0.2` keeps the opening and lowers the ring to `y = 0.8` (volume 0.84 → 0.672,
  still 10 faces with the top hole face), and positive depth extruding inside the unit cube
  adds a closed ring prism with top/bottom hole faces.
- **Forme**: shared workspace constrained to the unit cube, contextual face inspector +
  numbered 3D face points + 2D UV editor (including faces with holes for tube rings), general
  shape info (clickable face list), slot picker for y=0 profiles, clear via the document
  bar, Undo/Redo.
- **Collision**: geometry-only shared workspace constrained to the unit cube, clear via the
  document bar, Undo/Redo, explicit **Importer rendu → collision** copy menu with confirmation
  (no link).
- **Matériaux**: document bar (**Ouvrir un matériau**, Nouveau, Dupliquer, Suppr., Importer un
  atlas PNG) above the 3D preview; the right inspector edits names, atlas grid, tint/PBR,
  alpha/cull and emission.
- **Voxel**: document bar (**Ouvrir un voxel**, Nouveau, Dupliquer, Suppr.) above the 3D
  preview; right inspector keeps the single material picker, render shape, optional collision
  shape ("none — traversable"), per-slot tile picker + tile span + flipbook fields (start
  tile, frame count, duration ms, frame stride) with animated preview, free tag chips,
  optional light profile fields (omni/spot, color/energy/range/attenuation/offset/shadow/
  priority/flicker/spot direction/angle), orientation preview. The render shape, collision
  and material rows each have an icon-only **open editor** button beside their selector
  (tooltips Ouvrir l'éditeur Forme / Collision / Matériaux) instead of separate full-width
  text buttons underneath. Each open button resolves the selector at press time: when the
  row references an existing pack entry it opens that exact file in the matching editor;
  when the selector is empty/missing it opens a new blank file (new shape/collision entry
  or a new material with its placeholder atlas).
- **Partie** reuses the same **VoxelSketchWorkspace** modeling UI/UX (document bar with
  « Ouvrir une partie », toolbar, shortcuts, status bar, snap, overlays, live preview) with
  open part bounds instead of the unit cube. The inspector exposes a **Pixels / unité**
  setting (default 64 px/u): each baked face is packed into a texture rectangle whose pixel
  size is proportional to the face’s real dimensions and scaled by that density, instead of
  uniform square cells (auto-regenerates the PNG; atlas may grow above 512 to preserve the
  requested density). Touching coplanar face fragments (e.g. the head front frame around its
  visor opening) are packed together as one logical group block preserving their relative 2D
  layout, so repainting a face region in the atlas stays coherent. Articulation anchors are
  shown as a compact list where each row displays the anchor name, its position relative to
  the part and an icon-only trash button to remove that row; a full-width **Ajouter un ancrage**
  button sits directly below the list (selecting a row opens its name/position/rotation
  fields). Undo/Redo works on form snapshots; the inspector keeps only metadata/validation,
  articulation slots and texture generation/export/reload. (A future part collision mode will
  reuse the same workspace and document bar.)
- **Modèle**: document bar above the 3D preview (**Ouvrir un modèle**, Nouveau, Dupliquer,
  Suppr., Ouvrir l'éditeur Partie); minimal right inspector for properties, node hierarchy
  and add-node controls, animation preview bar under the viewport.
- **Animation**: document bar (**Ouvrir une animation**, Nouvelle, Dupliquer, Suppr., Ouvrir
  l'éditeur Modèle) above the 3D preview; timeline/play bar under the viewport followed by an
  **articulation dope sheet**: one lane per articulation/track with a colored dot at each
  keyframe time and a time cursor synchronized with playback/scrubbing; clicking a dot
  selects the matching track/key in the inspector (and moves the playhead to that key time),
  clicking a lane scrubs time. Selecting a keyframe also displays the model at that exact
  instant and shows a **3D transform gizmo** on the corresponding articulation/node:
  rotation rings for rotation tracks, axis arrows for translation tracks and scale handles
  for scale tracks (colored X/Y/Z, highlighted on hover/drag). Dragging a handle edits the
  selected key value live (pose, timeline and inspector fields stay in sync).
  **Timing settings** edit the duration of a **frame** (finest grid unit / Shift snap) and
  a **step** (column grid / default snap); the animation **duration is computed
  automatically** from the last key and no longer caps the timeline. The lane canvas is an
  **infinite scrollable timeline** (mouse wheel or the scrollbar below the sheet) where
  clicking a lane at an instant creates or selects a key at that instant and shows the
  whole-body pose; key dots can be dragged horizontally to change their time (Shift = frame
  step) and a **Clé de pose complète** action snapshots every articulation at the current
  instant. Right inspector edits the clip, model, loop, tracks, keys and easing.
- **Schema pages (Biomes, Entités, custom types)**: no left list either; the document bar
  opens entries (**Ouvrir un biome / une entité / …**), with icon-only Nouveau/Dupliquer/
  Suppr., the preview below and the inspector form on the right. The generic form field type
  **`map`** edits string → value dictionaries as dynamic key/value rows with icon-only trash
  remove buttons (used by Entités for the free `animations` key → animation dictionary).
- **Entités**: the right inspector no longer hardcodes animation roles; it edits a free
  `animations` dictionary (string key → animation reference rows, add button and icon-only
  trash remove buttons per row). Runtime
  `VoxelVisualEntity.play_animation(key)` plays the mapped animation and logs a strict engine
  error + returns false when the key does not exist (`has_animation(key)` probes safely).
Each game can add its own content types and pages (declarative `VoxelCreatorSchemaPage` or
bespoke `VoxelCreatorPage`) without modifying the addon — see
[EXTENDING_CONTENT.md](EXTENDING_CONTENT.md) and the demo `examples/mini_minecraft/mini_game_content.gd`.
**Enregistrer** saves JSON + PNG to the working pack (`user://pack` by default) and emits
`pack_saved` so the host reloads the world and every open prefab document picks up the new
voxel registry.

## Prefab documents (embedded editor)

Each prefab document is an embedded `PrefabEditor` (`runtime/prefab/prefab_editor.gd`) with its
own `PrefabStage` and `PrefabFlyCamera` under the studio's isolated world root:

- **Empty stage** — only a dark plane and a **1×1 grid at `y=0`** (48×48 cells, blocks in cells
  `y=0..47`), rendered with batched `MultiMesh`es; no terrain, no streaming, no collision.
- **Creative fly camera** — `ZQSD`/`WASD` horizontal flight, `Espace` up, `Maj` down, `Ctrl` fast
  (22 m/s), `Alt` slow (3 m/s), mouse look; `Tab` toggles a UI cursor for panels/buttons.
- **Blocks** — right click places, left click breaks; `R` rotates 0/90/180/270°, `T` flips
  vertically; a translucent ghost previews the oriented shape at the aimed cell; invalid
  placement cells show a red highlight (voxel meshes use their material's fixed-shader
  material).
- **Creative inventory + shortcut bar** — `E` opens the inventory listing every pack voxel with
  its material atlas icon (preferring slot `top`, then `side`, else the first slot), name,
  render shape, material and ID; the 9-slot shortcut bar (`1`–`9`, mouse wheel) receives
  items by clicking them in the inventory; **Vider l'emplacement** clears a slot.
- **Tagged ghost markers** — `M` toggles markers mode: right click creates a ghost marker on the
  aimed grid cell or block face (top face = standing surface); left click near a marker or a
  click in the right-hand marker list edits it. The dialog requires a tag, offers suggestion
  chips (`anchor`, `connection`, `spawnA`, `ChestA`), and stores a free **text note** that is
  never shown to the player in game. In the editor markers are colored gizmos with billboard
  tag/text labels. A marker tagged `anchor` is the prefab's **placement anchor**: its
  containing cell (`floor(position)`; e.g. grid marker `[0.5, 0.0, 0.5]` -> cell
  `(0, 0, 0)`, top-face marker on block `(0, 0, 0)` at `[0.5, 1.0, 0.5]` -> cell
  `(0, 1, 0)`) is what gets aligned to the target cell on insertion.
- **Prefab list** (left panel) — clicking a saved prefab emits `open_prefab_requested`; the
  studio loads it into a pristine tab or creates/activates its tab.
- **Toolbar** — name field, dirty indicator (`● non enregistré` / `✓ enregistré`), **Vider**
  (clears blocks + markers of the current document, keeping it dirty) and **Enregistrer**
  (`Ctrl+S` also works). Saving writes JSON including markers; the tab title and the prefab lists
  of all open documents update immediately.

### Prefab file format

Saved as `user://prefabs/<id>.json` (or `prefab_dir`); `id` is the sanitized lower-case name
(spaces/dashes/dots become `_`, other non-alphanumeric characters dropped).

```json
{
  "format": 1,
  "id": "maison_demo",
  "name": "maison_demo",
  "blocks": [
    {"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false},
    {"pos": [0, 1, 3], "id": 20, "turns": 1, "flip": false}
  ],
  "markers": [
    {"id": 1, "tag": "spawnA", "text": "Spawn du joueur", "position": [0.5, 1.0, 0.5]},
    {"id": 2, "tag": "ChestA", "text": "Coffre de départ", "position": [2.5, 1.0, -2.5]},
    {"id": 3, "tag": "anchor", "text": "Ancre de placement", "position": [0.5, 0.0, 0.5]}
  ]
}
```

- `blocks` are sorted by cell; `pos` is the voxel cell, `id` the voxel registry ID, `turns`
  ∈ 0..3 and `flip` the vertical inversion (same convention as `VoxelWorld`:
  `orientation = turns | (flip ? 4 : 0)`).
- `markers` keep their creation IDs; `position` is a prefab-space point (face centre / grid
  centre), `tag` is the lookup key used by the game layer and `text` is the hidden note.
  Markers are authoring metadata: the game layer reads them (spawns, anchors, connections,
  chests, triggers…) and nothing renders them to the player. The `anchor` tag has a
  framework-level meaning: it drives prefab placement (first `anchor` marker in the list if
  there are several; pass an empty `anchor_tags` array to
  `PrefabRuntime.build_prefab`/`apply_to_world` or `options.anchor_tags` to
  `VoxelPrefabBuffer`/`context.place_prefab` to disable). Other tags, including `origin`, are
  plain metadata and do not affect placement.

### Placing prefabs at runtime (`PrefabRuntime`)

`PrefabRuntime` (addon `runtime/prefab/prefab_runtime.gd`) turns a saved prefab into live
world data:

```gdscript
var placed := PrefabRuntime.apply_to_world(world, "maison_demo", Vector3i(10, 12, 22), 1)
# placed.ok, placed.applied, placed.missing, placed.edits, placed.markers, placed.bounds
# placed.origin = effective block origin, placed.target_origin = requested cell,
# placed.anchor_found / anchor_tag / anchor_cell / anchor_world_cell
var spawn_points := PrefabRuntime.find_markers(placed.markers, "spawnA")
var chest := PrefabRuntime.find_marker(placed.markers, "ChestA")   # {} if absent

# Or build without applying (to batch several prefabs or inspect markers/cells):
var built := PrefabRuntime.build_prefab(prefab_data, Vector3i(4, 8, -2), turns)
# No anchor marker: blocks start at (4, 8, -2) (legacy local-origin placement).
# With an `anchor` marker: the marker's containing cell lands on (4, 8, -2)
# (rotation applied), so `built.origin` is shifted by -rotated(anchor_cell).
```

- `turns` rotates the prefab around its local origin using the same quarter-turn convention as
  voxel shapes: cell `(x, z) -> (z, -x)`, continuous `(x, z) -> (z, 1 - x)`; block `turns` add
  modulo 4 and vertical `flip` is preserved.
- `apply_to_world` writes the blocks through `world.apply_voxel_edits` (synchronous remesh /
  collision update) and returns world-space markers (`position`, `cell`, `tag`, `text`, `id`)
  for the game layer (spawns, anchors, connections, chests, triggers, model/lighting points…).
  Blocks located in chunks that are not currently loaded are counted in `missing` so the game
  can decide to load the area first or retry.
- `load_prefab(id_or_name, prefab_dir)` finds a prefab by sanitized id, filename or name.
- Anchor helpers: `PrefabRuntime.find_anchor_marker(markers, anchor_tags)`,
  `anchor_cell(marker)` and `resolve_placement_origin(data, target_origin, turns, anchor_tags)`
  return `{origin, target_origin, anchor_found, anchor_tag, anchor_cell,
  anchor_rotated_cell, anchor_marker}`. `MiniPrefabPlacementPass`'s `origin` and
  `MiniPrefabScatterPass`'s anchor cell are the **target cell** for this anchor; the example
  prefabs (`spawn_room`, `physics_course`, `tree_oak`, `rock`) carry an `anchor` marker at
  cell `(0, 0, 0)` (JSON `[0.5, 0.0, 0.5]`).

## Implementation files

| File | Role |
| --- | --- |
| `addons/voxel_framework/runtime/studio/voxel_studio.gd` | `VoxelStudio`: open-files HUD, document tabs, embedded content + prefab documents, isolated 3D world/sun, light masking, close confirmation, open/close API. |
| `addons/voxel_framework/runtime/prefab/prefab_editor.gd` | `PrefabEditor`: embedded prefab HUD, fly camera controls, inventory/shortcut bar, R/T placement, marker dialog, save/load of the document. |
| `addons/voxel_framework/runtime/prefab/prefab_stage.gd` | `PrefabStage`: grid plane + lines, `MultiMesh` batching, DDA + grid raycast, marker gizmos/labels, serialization, render layer 2. |
| `addons/voxel_framework/runtime/prefab/prefab_fly_camera.gd` | `PrefabFlyCamera`: creative free-fly camera. |
| `addons/voxel_framework/runtime/prefab/prefab_store.gd` | `PrefabStore`: sanitization, validation, JSON save/load/list/delete. |
| `addons/voxel_framework/runtime/prefab/prefab_runtime.gd` | `PrefabRuntime`: prefab loading, quarter-turn transforms, block edits/markers/bounds, `apply_to_world`. |

`tests/tests.gd` covers store/stage/editor basics and `VoxelStudio` tabs, switching, dirty
confirmation and close/reopen; `tests/studio_test.gd` drives the real game scene through the
main menu, hidden solo multiplayer startup, F7/F8, the pause menu, prefab save/load with
markers, tab close confirmation and pack-save hidden-server restart.
