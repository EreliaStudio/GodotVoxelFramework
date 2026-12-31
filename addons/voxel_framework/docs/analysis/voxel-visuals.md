# Voxel visuals — materials, glow, torches, animated textures, render groups

Status: **analysis / proposal — not implemented**.

## 1. Current state

- `VoxelDefinition` carries: registry id, display name, `VoxelShape`, `slot_sprites`
  (`slot -> index in the pack atlas`), `fallback_color`, and a single `translucent` boolean.
- `VoxelRegistry` own **one** atlas texture/grid and builds **two** `StandardMaterial3D`
  instances for the whole registry: one opaque (albedo atlas or vertex colour) and one
  translucent (alpha, cull disabled).
- The mesher (`voxel_mesher.cpp`) classifies each cell as opaque or translucent and writes
  vertices into `MeshArrays::vertices` or `MeshArrays::translucent_vertices`. A chunk gets at
  most two `MeshInstance3D` nodes (`Chunk`, `ChunkTranslucent`), each with a single
  `ArrayMesh` surface. Collision is built from all faces of both buckets.
- No emission/glow, no per-voxel tint/roughness/metalness, no per-voxel material/shader, no
  animated texture support, no voxel light emission.

This works for a single-atlas block game but limits art direction: every block shares one
material, cannot glow differently, cannot use its own texture/shader, and cannot act as a
light source.

## 2. Goals (generic, EreliaStudio-oriented)

1. Let a voxel reference a **data-only material profile** (texture/atlas, tint, roughness,
   metalness, emission/glow, alpha mode, culling, shader preset params).
2. Support **glowing voxels, torches and luminous blocks** with a clear separation between
   *emissive surface* (bloom) and *world illumination* (lights).
3. Bake voxel geometry into **render groups** (by material/render profile rather than by raw
   file) so a chunk can contain multiple textures/shaders cheaply.
4. Stay backward compatible: existing packs using the pack atlas + `translucent` flag keep
   working untouched.
5. Keep pack data-only: JSON + PNG; shader code lives in addon/game resources, never in the
   pack. The pack stores shader preset ids and parameter values.

## 3. Material profiles

### 3.1 Where they live

Add a built-in data type **`material`** (`materials/<id>.json`) in the pack, editable in a
new Studio **Matériaux** page. `VoxelDefinition` gets an optional `material` id; when absent,
the legacy behaviour (pack atlas + `fallback_color` + `translucent`) is used.

Why profiles rather than more fields on each voxel:

- many voxels (stone variants, ores…) share a shader/texture configuration;
- material profiles are reusable by models? (later) and effects/fluids;
- changing one profile updates every voxel using it after pack reload;
- it gives the renderer a natural grouping key.

### 3.2 Proposed fields

```json
{
  "id": "torch_flame",
  "name": "Flamme de torche",
  "texture": "textures/materials/torch_flame.png",
  "texture_filter": "nearest",
  "atlas": null,
  "tint": [1.0, 1.0, 1.0, 1.0],
  "roughness": 0.9,
  "metallic": 0.0,
  "alpha_mode": "opaque",              // opaque | alpha | alpha_scissor
  "cull_mode": "back",                 // back | front | disabled
  "emission": {
    "color": [1.0, 0.65, 0.2, 1.0],
    "energy": 2.5,
    "texture": null                    // optional emission mask texture
  },
  "shader": {
    "preset": "uv_scroll",             // none | uv_scroll | flipbook | pulse | dissolve | rim_glow ...
    "params": { "speed": [0.0, 0.3] }
  },
  "surface": "opaque"                  // opaque | translucent (replaces VoxelDefinition.translucent)
}
```

- **Per-voxel sprites**: a material can either:
  - use its own **single texture** (all faces sample it via local UVs), or
  - own a small **atlas** (`atlas: {texture, grid}`) and the voxel's `slot_sprites` indexes that
    material's atlas instead of the pack atlas.
  This cleanly answers “group meshes by texture”: the texture belongs to the material/render
  group.
- **Legacy voxels** (`material` absent) are mapped internally to two implicit material groups:
  `__legacy_atlas_opaque` and `__legacy_atlas_translucent`.
- **Tint/vertex colour**: current fallback colour is baked into vertex colours and used when
  there is no atlas; with per-material textures, vertex colour can still multiply for
  variation (e.g. biome tint hooks later). Decide whether `albedo_from_vertex_color` is
  explicit in the material profile (recommended: `vertex_color_mode: ignore|multiply|replace`).
- **Shared shader presets**: the addon ships built-in `.gdshader`/material builders for common
  presets (UV scroll, flipbook, pulsing emission, fresnel/rim, dissolve). A game can register
  additional named builders (`VoxelMaterialKit.register_shader_preset(id, callable)`), so
  custom shader code stays in game code while packs reference the id + params.
  Unknown preset validation error in Studio.

### 3.3 Studio / authoring

- New **Matériaux** page: asset CRUD, texture picker (pack PNG), tint/roughness/metalness,
  alpha/cull/emission controls, shader preset picker with generated parameter fields,
  live 3D voxel/sphere preview (with optional glow environment).
- Voxel page: material picker (content ref) and per-slot sprite mapping according to the
  selected material atlas/texture; legacy mode clearly shown when no material is selected.
- Material preview must show **emission/bloom** and alpha, including a small dark/light
  background toggle.

## 4. Render groups & chunk mesh grouping

### 4.1 What changes in C++

Current structures assume one opaque + one translucent bucket:

- `ShapeDefinition` has only `bool translucent`.
- `OrientedShape`/`ShapePolygon` bake final UVs/colours at `make_mesh_spec()`.
- `MeshArrays` has two vectors (`vertices`, `translucent_vertices`).
- `VoxelWorld::_apply_mesh` builds at most two `MeshInstance3D`.

Proposed model:

1. **Render group id** (`uint16_t`/int) resolved at `MeshSpec` build:
   `group = material profile` (plus fallback groups), with flags: `translucent`,
   `render_layer`, `cast_shadow`, `sort_priority`.
2. `ShapeDefinition` stores `group_id` (and shape slot -> optional group override later).
3. `MeshSpec` owns a `groups` table (`{id, key, translucent, render_layer, material_id, ...}`)
   and each `OrientedShape` template is baked per group (templates/caches keyed by
   `(shape, orientation, group)`).
4. `MeshArrays` becomes `std::vector<SurfaceArrays>` (preserving legacy helper views if
   needed) where `SurfaceArrays = {group_id, vertices}`. The mesher selects
   `cell.group_id` instead of `cell.translucent` when choosing the output surface. Occlusion
   logic keeps using the `translucent` flag from the group definition.
5. `VoxelWorld::_apply_mesh` builds **one `ArrayMesh` with one surface per non-empty group**
   and attaches the cached material for each group via `surface_set_material(i, mat)`.
   - One `MeshInstance3D` per chunk is the default (fewer draw calls / simpler transform).
   - If a group needs different render layer/shadow-casting, either set it per surface via
     `ArrayMesh.surface_set_*` (not all properties are per-surface in Godot) or split into
     a second `MeshInstance3D` only for groups requiring different instance flags.
   Collision remains built from all surfaces’ vertices into one `ConcavePolygonShape3D`
   (order must stay stable for tests).
6. `VoxelRegistry`/`VoxelWorld` keep a material cache keyed by group/material id (similar to
   `VoxelModelInstance` material cache) rebuilt on `set_registry`/content reload.
7. Stats expose `surfaces`, `groups`, per-group triangles/materials so tests/tools can assert
   grouping.

### 4.2 Why “by material/render profile” and not only “by texture”

Two materials can share a texture but differ in shader/emission/alpha/blend (e.g. glowing
version of the same atlas). Grouping by material profile guarantees one material/surface per
group and usually aligns with distinct textures. If two profiles resolve to the same
Godot material instance they can share a cached material but remain separate surfaces unless
we canonicalize; simplest is one surface per material profile id.

### 4.3 Performance considerations

- More surfaces mean more draw calls per chunk, but grouping avoids one draw call per voxel
  or per face. Typical packs use a handful of materials; fine.
- Template cache memory grows by `groups per shape`; only groups actually referenced by
  voxels are built.
- Transparent groups need correct sorting and depth settings; keep them separate from opaque
  groups and possibly as separate `MeshInstance3D` if per-object transparency sorting matters.
- Sorting surfaces: opaque first, then translucent by `sort_priority`; deterministic order
  for tests.
- Existing tests asserting two surfaces/translucent counts need updating/extensions; legacy
  behavior must still produce equivalent geometry/collision.

## 5. Glowing voxels, torches and luminous blocks

Two separate concerns must not be conflated:

### 5.1 Emissive surface (what you see)

- `emission.color` / `emission.energy` (and optional emission texture) on the material
  profile.
- Godot needs environment glow enabled (`Environment.glow_enabled`) to bloom; that is part
  of the future environment profile or can be enabled in the game/Studio preview.
- Works on any voxel face using that material: glowing runes, lava, neon, crystals, torch
  head, glowing moss, screens with shader presets.
- Emissive materials do **not** light neighbouring blocks by themselves.

### 5.2 World illumination (lighting other surfaces)

Options:

1. **Pooled dynamic lights per luminous voxel** (recommended first):
   - Add generic `light` data to voxel/material definition:
     ```json
     "light": {
       "color": [1.0, 0.72, 0.35, 1.0],
       "energy": 1.6,
       "range": 9.0,
       "attenuation": 1.2,
       "offset": [0.5, 0.6, 0.5],
       "flicker": { "amplitude": 0.08, "speed": 6.0 },
       "shadows": false
     }
     ```
   - A client-side `VoxelLightManager` watches loaded chunks/edits and spawns pooled
     `OmniLight3D`s for luminous cells, culled by distance to camera/local observers and a
     global budget (nearest N, prioritize non-shadowed). It updates on chunk load/unload and
     voxel edits, no network traffic (all clients derive the same visual from voxel data).
   - Flicker is deterministic per cell (hash of cell coords) so clients agree.
   - No occlusion initially (lights don't cast shadows unless `shadows=true` and budget
     allows); acceptable for torches/crystals.
2. **Voxel light propagation** (skylight/blocklight) later:
   - Per-cell light levels propagated in C++ (BFS), stored per chunk/volume, baked into
     vertex lighting/AO, remeshed on light changes, replicated/saved like voxel data.
   - Much heavier: mesher/volume/network/save/edits changes, but gives Minecraft-like
     indoor lighting and reliable light through caves.
   - Can be a later optional renderer feature; design volumes/materials so it can be added
     without changing pack data (light emission fields are already there).

### 5.3 Torches

A torch is not a special engine case; it is composed from generic pieces:

- A voxel `torch` with a thin shape (`post`/custom CSG) and a material profile with
  emission + light.
- Optional flame/smoke animation: better as a **model/prop/effect** anchored to the block
  (e.g. world object / effect emitter placed via prefab marker or voxel light hook), not a
  texture flipbook on the block face. This keeps block geometry static in chunk meshes while
  the flame can flicker/particle.
- Gameplay (placing, breaking drops, extinguishing) stays game-layer.

### 5.4 Voxel light toggle/params at runtime

- Voxel data only stores numeric/type ids, not light parameters; lights are derived from
  material/voxel definitions in the synced registry. Changing a material profile in the pack
  and reloading updates lights everywhere.
- Optional per-cell toggle (e.g. a lantern on/off) would be a game-layer voxel swap or an
  entity; not a generic light state unless we later store light metadata.

## 6. Animated textures — useful or not?

Short answer: **use them sparingly, at the material/world-surface level; for animated objects,
prefer models/props/effects.** They are worth having in a limited form because they are
cheap and solve specific cases, but a full flipbook authoring pipeline is not a priority.

### 6.1 Cases where an animated voxel/surface texture makes sense

- **Water / fluids**: UV scroll and/or normal/noise shimmer on the fluid surface (see
  `fluids.md`).
- **Portals, energy barriers, force fields**: scrolling/flipbook/quasi-noise shader on block
  faces or a flat surface.
- **Screens / monitors / rune tablets**: a small flipbook or UV-scrolling panel; genuinely
  flat by nature.
- **Glowing blocks pulsing** (crystal, magma, reactor core): shader-driven emission
  pulse/noise rather than frame-by-frame texture.
- **Vegetation sway / grass tint**: better handled by vertex shader/tint, not texture frames.

### 6.2 Cases where a model/prop/effect is better

- **Torch flame, campfire, banner, chest lid, door, rotating gear, machinery, mushrooms
  bobbing, crystals rotating, animated blocks with geometry changes**: use a model/entity
  or effect emitter; geometry can move, scale, light, emit particles and be interacted with.
- A baked chunk mesh cannot animate geometry per cell; animating a whole chunk surface just
  to move one flame would be wasteful.
- Objects also get proper anchors/audio/effects via entities; a textured block face does not.

### 6.3 How we would implement it (if/when added)

- **Material-level shader presets**, not per-frame mesh rebuild:
  - `uv_scroll`: `UV + TIME * speed` (wrapped within tile bounds when using atlas).
  - `flipbook`: texture/virtual atlas with `rows x cols` frames, `fps`, `loop`, random
    start frame seed (hash of position or per-vertex) optional.
- **Atlas issue**: current mesher bakes absolute atlas UVs into vertices. To animate inside
  atlas tiles without bleeding, the shader needs local UV + tile rect; options:
  1. **Material-owned standalone texture** for animated materials (recommended): UVs can be
     0..1 within the material texture; flipbook/scroll straightforward.
  2. Extend the baked vertex data with a second UV channel / tile metadata (`has_uv2`,
     `CUSTOM0`) for atlas-tiled animation; more C++ work and template changes.
  3. Keep atlas animation global (scroll whole atlas) — not useful because tiles wrap into
     neighbours; rejected.
- **No code in pack**: animation params are fields in the material profile; the shader
  itself is an addon/game resource.
- **Texture sheets** are ordinary PNGs in the pack (`textures/materials/...`); a flipbook
  editor (grid preview, frame timing) can come later. For V1, authors can supply a sheet PNG
  and set `rows/cols/fps/loop` and preview it in the material page.
- **Time source**: Godot `TIME` shader global is fine for ambient/looping; for effects that
  need explicit start/stop/phase, use effect runtime (not voxel material) or a material
  uniform driven by world time. Determinism for gameplay is never derived from visuals.

### 6.4 Recommendation

- Add material shader preset support early because it also serves emission pulses and
  effects; include `uv_scroll` and `flipbook` presets, but treat visual textures animation
  as optional/secondary.
- For EreliaStudio authoring, expect: flat panels/water/portals/runes → material animation;
  anything with moving geometry or light/particles → model/prop/effect.
- Do not build a full texture animation timeline in Studio initially; a simple sheet
  preview + parameters is enough.

## 7. Proposed rollout

**Phase V1 — Material profiles + render groups**
- Data type `material`, validation, Studio Matériaux page, voxel `material` reference.
- C++ render groups, surfaces per material, cached materials, updated stats/tests.
- Backward-compatible legacy groups.
- Emission/glow fields + environment glow support in preview/game.

**Phase V2 — Voxel lights**
- `light` fields on voxel/material definitions; client `VoxelLightManager` pooled
  `OmniLight3D`s with culling/budget/flicker; chunk load/unload/edit tracking; tests with
  headless counts and visual checks.
- Torch example in demo: voxel shape + material + light + optional flame effect.

**Phase V3 — Material shader presets & animated textures**
- `uv_scroll`, `flipbook`, `pulse`, `rim_glow`, `dissolve` presets; parameter fields and
  validation; material preview animation; standalone material textures.
- Fluid/portal/energy example materials.

**Later — Light propagation / AO**
- Optional voxel light data layer and mesher lighting if the games need Minecraft-like
  indoor light fidelity; evaluate cost after V1/V2 feedback.

## 8. Risks / open questions

- **Atlas vs standalone textures**: moving fully to material-owned textures simplifies
  grouping/animation but costs one texture per material and more material switches; legacy
  atlas can stay as a special material. Recommend material-owned textures with legacy
  fallback; decide whether shared atlas groups remain a first-class option.
- **Transparency sorting** with multiple material groups needs explicit per-group settings.
- **Dynamic light count**: many torches/lava blocks can explode light counts; budget/culling
  policy and how to render fake glow fallback matter.
- **Light propagation**: if EreliaStudio worlds rely on dark caves lit only by torches, pooled
  omni lights won't produce Minecraft-style light occlusion; decide early if that is
  acceptable for the first vertical slice or if propagation is required sooner.
- **Cross-chunk/group stats** and chunk mesh rebuild cost with many groups; benchmark with
  representative packs.
- **Vertex colour semantics** with tinted/atlas/emissive materials must be explicit to avoid
  mismatches between preview and runtime.
