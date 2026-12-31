# Voxel visuals — materials, glow, torches, animated frames and render groups

Status: **analysis / proposal — not implemented**. This is a clean design: **no backward
compatibility is required**; existing packs/animations/prefabs can be migrated or rewritten.

## 1. Current state

- `VoxelDefinition` carries: registry id, display name, `VoxelShape`, `slot_sprites`
  (`slot -> index in the pack atlas`), `fallback_color`, and a single `translucent` boolean.
- `VoxelRegistry` owns **one** atlas texture/grid and builds **two** `StandardMaterial3D`
  instances for the whole registry: one opaque (albedo atlas or vertex colour) and one
  translucent (alpha, cull disabled).
- The mesher (`voxel_mesher.cpp`) classifies each cell as opaque or translucent and writes
  vertices into `MeshArrays::vertices` or `MeshArrays::translucent_vertices`. A chunk gets at
  most two `MeshInstance3D` nodes (`Chunk`, `ChunkTranslucent`), each with a single
  `ArrayMesh` surface. Collision is built from all faces of both buckets (one shape serves
  both rendering and physics).
- No emission/glow, no per-voxel/per-face tint/roughness/metalness, no per-voxel material or
  shader, no animated frame support, no non-solid render parts (cross-plane flames/plants),
  no voxel light emission.

This works for a single-atlas block game but limits art direction: every block shares one
material, cannot glow differently, cannot use its own texture/shader, cannot animate frames,
and cannot carry extra non-solid geometry.

## 2. Goals (generic, EreliaStudio-oriented)

1. Let voxels/faces/render parts reference **data-only material profiles** (texture,
   tint, roughness, metalness, alpha mode, culling, emission/glow, shader preset params,
   animated texture frames).
2. Support **glowing voxels, torches and luminous blocks** with a clean separation between
   *emissive surface* (bloom) and *realistic world illumination* (Godot lights/shadows,
   environment, PBR), without a Minecraft-style voxel light-propagation system.
3. Support **animated voxel rendering**: multi-frame/flipbook materials that work on faces
   or extra render geometry, including **cross-plane flame parts** attached to a torch voxel.
4. Support **multiple render materials/parts per voxel**: e.g. torch body (wood) + animated
   cross planes (flame); a single voxel can own non-solid render-only geometry in addition to
   its main shape/collision.
5. Bake voxel geometry into **render groups by material** (not raw texture file), so a chunk
   can contain multiple materials/textures/shaders cheaply.
6. Keep pack data-only: JSON + PNG; shader code lives in addon/game resources, never in the
   pack. The pack stores shader preset ids, frame parameters and parameter values.
7. Authoring first: material and voxel Studio pages edit/validate the above with live 3D
   previews.

## 3. Material profiles

### 3.1 Where they live

Add a built-in data type **`material`** (`materials/<id>.json`) in the pack, editable in a
new Studio **Matériaux** page. Every voxel (or shape slot / render part) references a
material id explicitly; there is no implicit global-atlas material.

Why profiles rather than fields on each voxel:

- many voxels (stone variants, ores, flames…) share a texture/shader configuration;
- material profiles are reusable by voxels, faces, render parts, fluids and later models;
- changing one profile updates every voxel using it after pack reload;
- it gives the renderer a natural grouping key.

### 3.2 Proposed fields

```json
{
  "id": "torch_flame",
  "name": "Flamme de torche",
  "texture": "textures/materials/flame_sheet.png",
  "texture_filter": "nearest",
  "tint": [1.0, 1.0, 1.0, 1.0],
  "roughness": 0.9,
  "metallic": 0.0,
  "alpha_mode": "alpha_scissor",        // opaque | alpha | alpha_scissor
  "cull_mode": "disabled",              // back | front | disabled
  "unshaded": false,
  "shading_mode": "lit",                // lit | unshaded | emission_only
  "emission": {
    "color": [1.0, 0.65, 0.2, 1.0],
    "energy": 2.5,
    "texture": null
  },
  "animation": {
    "type": "flipbook",
    "rows": 4,
    "cols": 4,
    "fps": 12.0,
    "loop": true,
    "phase_mode": "global",             // global | per_voxel_hash | fixed
    "start_frame": 0
  },
  "shader": {
    "preset": "flipbook",               // preset id (registry); params below
    "params": {}
  },
  "surface": "translucent"              // opaque | translucent
}
```

- **Texture ownership**: a material owns its texture (standalone PNG, or optionally its own
  atlas with grid + tile references). There is no shared “pack atlas” special case. Static
  textures and animated sheets are ordinary material textures.
- **Animated frames** are a first-class material feature (`animation`), not only a raw shader
  detail; shader presets implement the frame selection/sampling:
  - `type: "flipbook"`: `rows x cols` sheet, `fps`, `loop`, start frame, optional
    ping-pong; frame selected from world time or material phase;
  - `type: "uv_scroll"`: direction/speed (for water/wind/panels) optionally combined with
    `pulse`/`noise`;
  - non-loop animation holds the last frame or hides/fades per material flags if needed.
- **Per-voxel/per-face phase**: default global time (`TIME`); optional
  `phase_mode: per_voxel_hash` offsets frame per cell (e.g. flames staggered naturally).
  Implementation feeds phase via vertex attribute/UV2/custom data or shader hash of world
  position (world position can be passed in shader; data stays simple).
- **Shared shader presets**: the addon ships built-in `.gdshader`/material builders for
  common presets (flipbook, UV scroll, pulsing emission, fresnel/rim, dissolve, unshaded,
  depth fade). A game can register additional named presets
  (`VoxelMaterialKit.register_shader_preset(id, callable)`), so custom shader code stays in
  game code while packs reference the id + params. Unknown preset = Studio validation error.
- **Colours/tint**: with material-owned textures, vertex colours are no longer needed as a
  fallback; explicit `tint` (and optional biome/game tint hook later) controls colour.
- **Surface**: `opaque` / `translucent`; culling, alpha mode, shadow casting, render layer
  optional fields for render groups.

### 3.3 Studio / authoring

- New **Matériaux** page: CRUD, texture/sheet picker (pack PNG), tint/roughness/metalness,
  alpha/cull/emission, animation frame grid/fps/loop/phase with an animated sheet preview
  (play/pause/scrub), shader preset picker with generated parameter fields, live 3D preview
  on a block/cross-plane sample with dark/light background and glow enabled.
- Voxel page: main shape, per-slot material assignment, render parts list (see §4) with
  material pickers and 3D preview.

## 4. Voxel render parts and per-slot materials

### 4.1 Multiple materials per voxel

A voxel can have:

- a **default material** for the main shape unless overridden;
- **per-slot materials**: `slot_materials: {slot_name: material_id}` mapping shape polygon
  slots to materials (e.g. `post`, `top`, `flame`);
- **render parts**: extra explicit geometry attached to the cell with their own material.

Why: the torch body and its flame do not share a material; per-slot materials also let a
single shape use different textures/shaders on top/side/bottom without splitting voxels.
Render groups are selected per face/piece, not only per voxel.

### 4.2 Render parts (non-solid voxel geometry)

Some voxel visuals need geometry that is not the collision shape and not a CSG volume:

- **cross-plane flames/plants/flowers** (`cross_planes`: two perpendicular quads, double
  sided, alpha-tested/flipbook);
- flat **billboards/quads** (signs, decals inside a cell, flames facing fixed directions);
- simple attached boxes/prisms for overhanging decorations;
- later small parametric shapes.

Proposed voxel definition fields:

```json
{
  "id": "torch",
  "name": "Torche",
  "render": {
    "shape": "torch_render",            // wood handle + two crossed flame quads above
    "default_material": "torch_wood",
    "slot_materials": {"post": "torch_wood", "flame": "torch_flame"}
  },
  "collision": {
    "shape": "torch_collision"          // simplified wood handle only; omit collision = no collision mesh
  },
  "light": { "...": "..." },
  "render_parts": [
    {
      "id": "flame",
      "primitive": "cross_planes",
      "size": [0.55, 0.55, 0.55],
      "offset": [0.5, 0.72, 0.5],
      "anchor": "cell_center",          // local cell coordinates [0,1]^3
      "material": "torch_flame",
      "double_sided": true,
      "cast_shadow": false,
      "collision": false,
      "render_layer": 0
    }
  ]
}
```

- **Primitive types V1**: `quad` (plane orientation/size), `cross_planes` (two crossed
  quads centered on vertical axis), maybe `box`; geometry generated in `MeshSpec` baking
  from data (no external model file needed). Later: custom mesh/model reference.
- **Coordinates/orientation**: offset/size expressed in cell space (`[0,1]^3` at voxel scale,
  relative to cell origin); `turns`/`flip` orientation of the voxel rotates the whole cell
  including render parts unless a part opts out (e.g. `billboard`/no rotation).
- **Bounds**: V1 keeps render parts inside the unit cell so chunk ownership/remeshing stays
  simple. Larger flames/plants use a model/entity or a dedicated cell voxel; later allow
  explicit cell bounds overflow if needed.
- **Collision**: render parts **never** contribute to physics collision. Collision is a
  completely separate `collision.shape` asset (see §4.3); a voxel **without a collision
  shape has no collision mesh** and is traversable (simplest model — no special flag).
  Render parts may be generated helpers that live in the render shape; they are purely
  visual and never feed physics.
- **Occlusion/culling**:
  - render parts are non-boundary/inner-like geometry; they must not occlude neighbouring
    voxel faces (a flame doesn't hide blocks) and should be emitted even when the main
    shape's boundary faces are clipped; if the cell is fully enclosed/wrapped by full
    occluders, inner geometry can be skipped as today (or keep configurable).
  - translucent/flame parts use their material group's blend/cull; depth write off for
    alpha-blended flames, alpha scissor/dither for most particle-like flames.
- **Meshing**: `MeshSpec` bakes render parts per shape/orientation into templates with their
  material group. They are copied into chunk surfaces like other geometry, but not into
  collision arrays.
- **Multiple animated parts**: each part has its own material (can use different flipbook
  sheets/fps/phase), so a voxel can combine several frames/animations (e.g. flame cross +
  glowing embers plane).

### 4.3 Two shapes: render shape and collision shape

Rendering and collision are two independent **shape** assets referenced by the voxel
definition; they can be identical in concept but are modeled/edited separately:

- **`render.shape`**: full visual geometry with slots, UVs, materials — can include
  non-solid/decorative polygons (e.g. two crossed quads for a flame above a torch handle),
  or optional `render_parts` helpers. Purely visual: affects meshing, materials, occlusion,
  animation, lighting previews. Never feeds physics.
- **`collision.shape`**: geometry used only for player/entity physics. It is a shape asset
  authored with the same cell-space CSG polygon geometry model and orientation conventions
  but **without slots/UVs/materials** (the collision editor hides/disables those; files need
  only polygons). It can be much simpler than the render shape, or absent.
  - `"collision": {"shape": "torch_collision"}` → obstacle using that collision shape;
  - **`collision` omitted / null** → the voxel simply has **no collision mesh** → traversable
    (vines, grass, flowers, flames, fluids, decorative props). No `"none"` id or special
    flag needed; absence of a collision shape is the whole rule.
- **No runtime link, no automatic derivation**: the collision shape is an independent asset.
  Voxel definitions reference `render.shape`, and optionally `collision.shape`; the
  collision builder only reads collision shapes (and skips voxels without one).

#### Importing a render shape into a collision shape (authoring workflow)

- Studio shape editor includes **“Importer depuis un render shape”** on a collision shape:
  it copies the render shape's polygons into the collision shape (discarding/ignoring
  slots/UV/materials), then the author simplifies it with the same shape tools (delete
  flame quads/cutouts, merge/replace with simple boxes/polygons, simplify details).
- The import is a **copy** (not a live link): editing the render shape later does not
  silently change physics; the author can re-import/replace explicitly. This guarantees
  visual iteration never breaks collision.
- Example: import `torch_render` (handle + 2 crossed flame quads) into `torch_collision`,
  delete the two flame quads and keep/simplify the wooden post only.
- Studio shows collision wireframe overlay on the voxel preview; validation warns if a
  collision shape is empty/non-convex pieces invalid or extends outside the unit cell.

#### Geometry primitives for collision shapes

- Collision shapes share the convex-polygon CSG geometry kernel (`box`, extruded profiles,
  add/subtract, etc.) but no UV/slot requirement; simplified boxes/convex pieces/prisms are
  cheap and avoid high-poly collision.
- The voxel cell's `turns`/`flip` orientation applies to both shapes with the same
  convention: a rotated stairs/slopes voxel collides as it looks, while a traversable vine
  has no collision at all.
- V1 bounds keep shapes within `[0,1]^3`; collision shape polygons/convex pieces are baked
  per orientation.

#### Runtime chunk collision

- `VoxelWorld` builds chunk collision directly from `collision.shape` definitions + cell
  orientations + positions (`StaticBody3D`/`CollisionShape3D` per chunk as today). The
  collision builder never sees render geometry, meshes, render parts, materials or flowers;
  render-only visuals are excluded by construction.
- Render mesher no longer feeds `collision_from_arrays`; collision shapes are independent
  geometry.
- `VoxelWorld.collision_enabled=false` still disables physics; voxel edits/remesh update
  collider geometry when voxel ids/orientations change.
- Collision templates/cache per `(collision_shape, orientation)` can be assembled per chunk
  (boxes/convex polygons -> trimesh or convex pieces); optimize after benchmarks.
- **Targeting/interaction**: physics obstacle and block selection/breaking are separate. DDA
  `raycast_voxel` still returns non-air cells (vines can be targeted/broken); games can
  filter selection by voxel tags/flags if some traversable voxels should be ignored by
  aiming.
- **Gameplay effects of traversable voxels** are game-layer: vines can slow/climb via code
  querying voxel id/tags; physics uses `collision.shape` only.
- **Fluids/vegetation**: water/flames/vines simply omit `collision` (no collision mesh); no
  collision derived from translucency/render geometry.

### 4.4 Greedy collision meshing

Because collision is built **only** from collision shapes — no slots/UVs/materials,
render parts or decorative polygons — the chunk collision builder can optimize aggressively
with greedy merging, drastically reducing chunk collision complexity:

- **Full-cube / box collider cells**: merge into larger axis-aligned boxes per chunk (3D
  greedy box merging: greedy rectangles per Y layer, then vertical extrusion; or slab/greedy
  face merging). This turns large solid regions into a handful of `BoxShape3D` or a compact
  merged mesh instead of one voxel per cell.
- **Partial/general collision shapes** (slopes, stairs, custom convex pieces): bake oriented
  collision polygons per cell, then greedy-merge coplanar touching faces/quads sharing the
  same plane/normal and compatible collision key; skip internal/hidden contact faces where
  solid collision volumes touch. Non-mergeable pieces fall back to convex polygons/trimesh.
- **Merge key** includes collision shape id/orientation and any future collision layer/flags
  so geometry with different physics semantics is never merged. Merging is chunk-local
  (chunks stream independently); cross-chunk merging can be considered later.
- **Physics representation per chunk**: `StaticBody3D` with a list of merged
  `BoxShape3D`/`ConvexPolygonShape3D` shapes or a compact `ConcavePolygonShape3D` built from
  greedy faces; choose per collider type after benchmarks. Deterministic output order for
  tests.
- **Updates**: collision is rebuilt/cached per chunk when voxel ids/orientations change or
  chunk loads; render remesh/material/texture changes do not touch collision at all.
- **Benefits**: far fewer triangles/shapes for collision, faster physics broadphase/character
  movement, lower memory; collision optimization is free to diverge from render geometry.
- **Validation**: automated tests compare greedy collision against naive per-cell collision
  (walkability, raycasts, slopes/stairs/corners, no holes/overlaps/leaks) on sample worlds;
  debug stats expose collider shape/triangle counts before/after greedy.

### 4.5 Voxel tags and targeting

Voxel definitions get generic data-only **tags** (`"tags": ["plant", "decorative",
"non_targetable"]`) to handle targeting/interaction independently from physics:

- Tags are stored on `VoxelDefinition`/registry snapshot (validated strings, Studio tag
  chips in the Voxel page). They have **no implicit engine rule** in the addon; games choose
  their tags/conventions (`non_targetable`, `decorative`, `breakable`, `interactable`,
  `fluid`, `plant`, etc.).
- **Targeting**: `VoxelWorld.raycast_voxel(from, direction, max_distance, options)` can
  accept an ignore-tag list (or `raycast_voxel_filtered` helper) and skip cells whose voxel
  definition carries an ignored tag (e.g. ignore `non_targetable` so crosshair passes
  through vines/grass/flame decor while they remain visible and non-solid). C++ keeps tags
  per definition for fast per-cell lookup; result includes voxel id/tags as needed.
- **Decoupled from collision**: a traversable vine (no collision shape) can still be
  targeted/breakable by default; add `non_targetable` if aiming should pass through. A solid
  block can also be tagged non-targetable if a game wants; targeting never changes physics.
- **Query helpers**: `VoxelWorld.get_voxel_tags(cell)` / `has_voxel_tag(cell, tag)` (or
  registry lookup) let game code drive vines slow/climb, material sounds, interaction
  prompts, effect triggers, etc. Later systems (material sounds, entity interactions) can
  reuse tags rather than hardcoding voxel ids.

### 4.6 Torch example (two shapes, cross-plane flame)

- **Render shape `torch_render`**: small wooden handle/post in the lower cell + **two
  crossed quads above the handle** (cross planes) included as render polygons (or generated
  by the optional `cross_planes` render-part helper); slots map the handle to `torch_wood`
  and the crossed quads to `torch_flame` (animated flipbook sheet, 4×4, ~10–12 fps, alpha
  scissor/additive, unshaded/slight emission, double-sided, per-voxel phase). Both quads
  are visible from all directions in the baked chunk mesh.
- **Collision shape `torch_collision`**: copied/imported from `torch_render` in Studio and
  simplified to the wooden handle/post only (or a small box around it); the two flame quads
  are removed. Physics never collides with the flame.
- **Light**: `light` profile (warm color/energy/range/flicker, optional shadow) on the voxel
  or a torch-specific offset near the top of the handle; see §5.
- Optional torch smoke/flame particles can still be added as an effect/entity for extra
  richness, but the base animated flame is pure data-only voxel rendering (multi-frame
  material on crossed quads) with no node per torch.
- Optional traversable variant: grass/flower/flame-only voxels simply omit `collision`
  (no collision mesh) and can carry a `non_targetable` tag if aiming should skip them.

## 5. Glowing voxels and realistic lighting

No Minecraft-style light propagation (no skylight/blocklight flood fill, no per-cell light
levels, no remeshing on light changes). Lighting should rely on Godot’s realistic rendering
features plus data-driven light emitters.

### 5.1 Emissive surfaces (what you see)

- `emission.color` / `emission.energy` / optional emission texture/shader on material
  profiles.
- Enabled bloom/glow comes from the environment profile (`Environment.glow_enabled`,
  HDR/tonemap/exposure), configured for game/preview; not a voxel property.
- Works on any voxel face/slot/render part using that material: torches, glowing runes, lava,
  neon, crystals, screens.
- Emissive surfaces don’t automatically illuminate neighbours; that is handled by lights.

### 5.2 Realistic voxel light emitters

Data-driven `light` emission attached to a voxel/material/render part:

```json
"light": {
  "type": "omni",                       // omni | spot
  "color": [1.0, 0.72, 0.35, 1.0],
  "energy": 1.6,
  "range": 9.0,
  "attenuation": 1.2,
  "offset": [0.5, 0.65, 0.5],
  "shadow": true,                       // limited by budget
  "flicker": {"amplitude": 0.08, "speed": 6.0}
}
```

- A client-side `VoxelLightManager` watches loaded chunks and edits, collects luminous cells
  per profile, and manages pooled Godot `OmniLight3D`/`SpotLight3D` instances.
- **Realistic rendering**: PBR materials, directional sun/moon shadows, sky/environment
  lighting, ambient/fog/SSAO/glow from environment profiles; dynamic lights use physically
  plausible attenuation/range/energy, soft shadows when enabled. No voxel light grid.
- **Budget/culling**: max active dynamic lights (global and per-cell radius), distance
  culling from camera/local observer, prioritise near/visible lights, shadow budget only for
  closest/highest-priority; far lights can fall back to emissive-only/cheap fake glow.
  Multiple luminous voxels can be clustered or deduplicated if needed.
- **Deterministic flicker**: hash of cell coordinate/seed drives phase; no network traffic
  (all clients derive lights from voxel data + registry material definitions).
- **No gameplay light queries** from this system; gameplay rules remain game-side.

### 5.3 Environment / realistic lighting note

Realistic look also depends on the future **environment profiles** (sky, sun/moon, ambient,
fog, glow, SSAO/GI/tonemap, exposure). Voxel/light docs assume those profiles exist; the
Studio material preview should approximate them with a selectable preview environment so
emission/bloom/roughness are judged realistically.

## 6. Render groups & chunk mesh grouping

### 6.1 What changes in C++

Current structures assume one opaque + one translucent bucket:

- `ShapeDefinition` has only `bool translucent`.
- `OrientedShape`/`ShapePolygon` bake final UVs/colours at `make_mesh_spec()`.
- `MeshArrays` has two vectors (`vertices`, `translucent_vertices`).
- `VoxelWorld::_apply_mesh` builds at most two `MeshInstance3D`.

Proposed clean model (no legacy buckets):

1. **Render group id** resolved at `MeshSpec` build from material profile id + surface
   flags; every face/polygon/render part knows its group.
2. `ShapeDefinition`/`VoxelStyle`/`ShapePolygon` store the face/part material group, tint,
   etc. Room is made for render parts baked into the same shape definition.
3. `MeshSpec` owns a `groups` table (`{id, material_id, key, translucent, render_layer,
   cast_shadow, sort_priority, ...}`) and templates keyed by `(shape, orientation, group)`
   as needed.
4. `MeshArrays` becomes `std::vector<SurfaceArrays>`:
   `SurfaceArrays = {group_id, vertices}`. The mesher selects the output surface from the
   cell/face/part group instead of a single cell translucency bool. Occlusion uses the
   group's `translucent`/`occludes` flags.
5. `VoxelWorld::_apply_mesh` builds **one `ArrayMesh` with one surface per non-empty group**
   and assigns each cached material via `surface_set_material(i, mat)`.
   - One `MeshInstance3D` per chunk is the default; if a group needs a different render
     layer/shadow-casting, split only that group into an extra `MeshInstance3D` or use
     per-surface/instance settings as supported.
   - Collision: built independently from `collision.shape` shapes (see §4.3), never from
     render surfaces/groups/render parts; deterministic ordering for tests.
6. Material cache keyed by material id/group in `VoxelRegistry`/`VoxelWorld`; rebuilt on
   `set_registry`/content reload.
7. Stats expose `surfaces`, `groups`, per-group triangles/materials so tests/tools can
   assert grouping.

### 6.2 Why “by material” and not raw “by texture”

Two materials can share a texture but differ in shader/emission/alpha/blend (e.g. glowing
version of the same texture). Grouping by material profile guarantees one material/surface
per group and usually aligns with distinct textures. If two materials resolve to the same
Godot material they may share the cached resource, but surfaces remain per material profile
for deterministic sorting/parameters.

### 6.3 Performance considerations

- More surfaces mean more draw calls per chunk, but grouping avoids one draw call per voxel
  or per face. Typical packs use a handful of materials; fine.
- Template cache memory grows by `(shape, orientation, group)` combinations actually used.
- Transparent groups need correct sorting/depth settings; keep them separate from opaque
  groups and possibly as separate objects if per-object sorting matters.
- Render parts add triangles (e.g. 4 triangles for cross planes) in chunk meshes; cheap and
  no per-torch nodes. Cross-plane flames can be numerous; use alpha-scissor/dither or
  efficient additive shader to limit overdraw.
- Existing occlusion tests must be updated to the new multi-surface model (no legacy
  two-bucket assertions).

## 7. Animated voxel rendering (multi-frame materials)

Confirmed requirement: torches need animated flame cross planes; therefore multi-frame
rendering is a **first-class feature**, not an optional afterthought.

### 7.1 Scope

- Material `animation` flipbook/UV-scroll/pulse applies to:
  - regular voxel faces and per-slot faces,
  - render parts (cross planes, quads, boxes),
  - fluids later.
- Animated materials own their texture sheet; per-voxel phase optional; frame timing is
  shader-side (no CPU mesh rebuild per frame).
- Multiple animated materials/parts per voxel supported.
- **Geometry animation** (moving flames, swinging doors, rotating gears) still belongs to
  models/props/effects; voxel frames animate texture/UV/emission on baked geometry.

### 7.2 Implementation approach

1. **Material flipbook sampling**: shader preset `flipbook` computes current frame
   `floor(TIME*fps + phase)`, maps UV into the frame rect with padding/bleed handling
   (sheet authoring padding or `alpha_scissor`), wraps/clamps/loops, optional ping-pong.
   Emissive variant multiplies emission; unshaded/alpha modes supported.
2. **UV source**: since materials own standalone textures/sheets, mesh UVs are local
   `0..1` per face/part; no atlas-tile UV conflict. Static materials can still use a
   material atlas if desired, but animated materials use their own sheet (simplest and
   recommended).
3. **Render parts** provide geometry reusing the animated sheet (cross planes for flame).
4. **Phase**: global time by default; per-voxel hash/phase via shader/world position or
   per-vertex data when wanted (staggered flames). Provide deterministic seed option for
   authored variation.
5. **Validation/preview**: Studio material page shows sheet grid/frame animation; voxel page
   preview shows animated torch cross plane on a 3D sample; frame grid padding/cropping
   warnings; frame count/rows/cols validation.
6. **No texture animation timeline required initially**: sheet + rows/cols/fps/loop/phase is
   enough; a later flipbook editor can help create sheets, not required for runtime.

### 7.3 Examples

- Torch flame: `cross_planes` + 4×4 flipbook flame sheet, alpha scissor/additive, emission,
  per-voxel phase; torch light profile.
- Campfire/lantern/flower sway: animated cross planes; bigger flames as effects/models.
- Water/portal/energy block faces: UV scroll/flipbook material on shape faces/slots.
- Glowing runes/screens: flipbook or pulse emission material on a face.

## 8. Proposed rollout

**Phase V1 — Materials + render groups + per-slot/parts + two shapes + tags**
- Clean break: all voxels reference material(s) and declare `render.shape`; optional
  `collision.shape` (omitted = no collision mesh/traversable); no global legacy atlas/special
  buckets.
- C++ render groups/surfaces per material, per-slot materials, render shapes may contain
  non-solid polygons/cross planes (`render_parts` optional helpers), updated stats/tests.
- Separate collision shape assets (no slots/UV/materials) + Studio “import render shape into
  collision shape” copy workflow; chunk collision built from collision shapes only, with
  greedy box/face merging for cubes/partial shapes; render geometry no longer drives
  collision.
- Voxel definition `tags` + Studio tag editor + `raycast_voxel` ignore-tag option/query
  helpers.
- Material content type + Studio Matériaux page + Shape page render/collision modes + voxel
  page updates; emission/glow fields.

**Phase V2 — Animated frames + torch**
- Material `animation` flipbook/UV scroll/pulse presets; per-voxel phase; flipbook shader
  with padding; Studio animated preview.
- Torch demo: `torch_render` handle + animated crossed quads, `torch_collision` handle only,
  light profile.

**Phase V3 — Realistic voxel lights**
- `light` profiles on voxel/material/render parts; client `VoxelLightManager` pooling/culling/
  shadows/budget/flicker; chunk load/unload/edit updates; headless count tests + visual
  checks; preview environment with glow.

**Later — realistic rendering extras**
- Environment profiles (sky/sun/fog/glow/SSAO/GI/tonemap) in Studio/game; optional advanced
  light clustering if many lights; no voxel light propagation planned.

## 9. Risks / open questions

- **Per-slot/per-part material complexity**: mesher/template cache grows; keep group
  selection simple and deterministic.
- **Render parts bounds/culling**: keep inside unit cell V1; decide whether flames/plants
  need to overflow cells later (models/effects alternative).
- **Transparency sorting / overdraw** with many alpha flames and multiple translucent groups.
- **Dynamic light budget/shadows**: realistic lights with shadows are expensive; define
  budget policy, priority, fallback glow/fake light, and global settings.
- **Flipbook frame bleeding**: sheet padding/filtering; Studio validation.
- **Material texture strategy**: standalone material textures (recommended) vs optional
  per-material atlas; no global atlas special case.
- **Collision shape representation & greedy**: same convex-polygon geometry kernel used by
  render shapes, stripped of slots/UVs/materials; decide merged `BoxShape3D`/convex pieces vs
  compact greedy `ConcavePolygonShape3D`, per-chunk cache key and update strategy, and how to
  validate simplified collision shapes (closed/outward/winding). Import copy workflow
  ergonomics in Studio.
- **Voxel tags**: tag naming conventions (`non_targetable`, `decorative`, etc.) are
  game-defined; decide if any reserved generic tags are worth standardizing and how tag
  filters are exposed on raycast (ignore list vs predicate).
- **Animation texture timeline vs sheet**: runtime needs sheet+grid params; decide if Studio
  needs a sheet authoring/cropping tool later.
