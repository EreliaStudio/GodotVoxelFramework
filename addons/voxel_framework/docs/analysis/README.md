# Framework analysis — representing EreliaStudio worlds

These documents are **design analyses and proposals**, not implemented features. They cover
the generic capabilities the framework should eventually provide so EreliaStudio can build
arbitrary worlds (any art direction, atmosphere, entities, effects, audio and fluids) while
games keep their own rules, content and gameplay modules.

The framework stays game-agnostic: it provides data schemas, generic runtimes, services and
editor pages; concrete biomes, spells, monsters, projectiles, damage rules, etc. stay in the
game layer (`examples/`, Erelia, Vaylora, future projects).

## Documents

1. [Voxel visuals](voxel-visuals.md) — material profiles, glowing voxels/torches,
   realistic voxel lights (no Minecraft light propagation), multi-frame/animated materials +
   voxel render parts (cross-plane flames), per-slot materials, mesh/render grouping by
   material, C++ mesher impact and authoring.
2. [Entities](entities.md) — generic entity runtime, definitions vs instances, world objects,
   open component/feature extension for games, authoritative replication, persistence and
   projectiles/props boundaries.
3. [Animation & audio](animation-audio.md) — Godot audio integration, sound catalogue and
   runtime kit, sound cues/events inside animations, model-independent articulation/rig
   names so animations are reusable across models.
4. [Visual effects & particles](visual-effects.md) — data-only VFX system, layers, shaders,
   timeline, child effects, runtime/pooling/replication, studio preview, concrete examples
   (small explosion, protection dome, projectile flames, Dragon Ball aura, sword slash…) and
   a research plan.
5. [Projectiles & effect triggering](projectiles-and-effect-triggering.md) — why the four
   projectile moments (cast windup, action, projectile, impact) are game-layer composition
   and how the generic effect/audio/entity APIs stay unaware of them.
6. [Fluids — water](fluids.md) — Minecraft-like water: data model, chunk/network/save impact,
   server-side flow simulation, meshing/rendering, swimming/collision hooks, phases.

## Open questions / decision checklist

Before implementing any of this, fill the scope questionnaire in [`questions/`](questions/README.md):
Q1–Q49 covering generic boundary, voxel materials/shapes/collision/tags, entities,
animations/audio, VFX, fluids, out-of-scope areas and workflow. Unanswered questions are not
approved for implementation.

## Current baseline (what already exists)

- Voxel world: CSG shapes, oriented voxels, single-atlas sprites/fallback colours,
  `translucent` flag, occlusion mesher with two surface buckets (opaque/translucent),
  streaming, edits/journal, saves.
- Data-only pack (`VoxelContentPack`): JSON + PNG, built-in shapes/voxels/parts/models/
  animations + custom content types, SHA-256 hash, zip export.
- Visuals: rigid parts/models/animations, pure `VoxelVisualEntity` catalogue (model, scale,
  role animations), Studio pages with previews.
- Prefabs: block grids + markers (`tag`, `text`, `position`, `anchor` placement).
- Generation: generic pass/column pipeline engine; concrete passes in games.
- Multiplayer: authoritative ENet server/client, external chunk stream, edit journal,
  server-authoritative players with prediction, multi-world.
- Saves: JSON slots, per-world config/spawn/journal/meta.
- Scripts: `VoxelScriptRunner` data-only timelines + replicated `voxel_script` payloads;
  concrete actions (forced moves, camera) in the example.
- UI/Studio: Slate & Cyan theme, creator pages, schema pages, prefab editor; Godot `Control`
  widgets used directly.

## Main gaps this analysis addresses

| Need | Current state | Proposal |
| --- | --- | --- |
| Rich voxel look (glow, torches, many materials/textures) | One `StandardMaterial3D` opaque + one translucent for the whole registry; single atlas | Material profiles (material-owned textures) + per-material render groups + per-slot materials + render parts + emissive/glow |
| Voxel obstacles/collision decoupled from visuals | Collision derived from all rendered triangles; every non-air voxel is solid | Two independent shape assets per voxel: `render.shape` (slots/UV/materials/non-solid polygons/cross planes) and optional `collision.shape` (geometry only, no slots/UV/materials, imported from render then simplified); **no collision shape = no collision mesh = traversable**; greedy collision meshing/box merging reduces chunk collision complexity |
| Voxel targeting/interaction metadata | None | Generic data-only voxel `tags` (Studio editor, C++ registry) + raycast ignore-tag option/query helpers; tags are decoupled from collision (traversable vines can be targetable or tagged `non_targetable`) |
| Realistic voxel lighting | Sun/ambient hardcoded; no light emission | Emissive materials + data-driven pooled `OmniLight3D`/`SpotLight3D` with shadows/budget/culling derived from luminous voxels; Godot PBR/environment lighting; no voxel light propagation |
| Animated voxel frames (torches, flames, panels) | None | First-class material flipbook/UV-scroll frames + voxel render parts (`cross_planes`, `quad`, `box`) with per-part materials and per-voxel phase; models/effects for moving geometry |
| Generic entities/world objects | Pure visual entities only; placed by game code | Entity definitions/instances, components, streaming placement, replication, persistence |
| Open game features on entities | Subclass `VoxelVisualEntity` | Registered component factories + server/client hooks + content types/pages |
| Audio | None | Pack audio assets, sound definitions, playback kit, zones, material sounds |
| Sound slots in animations | Animations only transform tracks, model-specific node/slot names | Generic animation event/cue tracks + sound bindings; articulation-name rigs |
| Visual effects/particles | Removed/design notes | Full data-only VFX runtime/editor with research spikes and concrete examples |
| Projectile effects | Game-specific | Projectile is game-layer; effects are reusable assets triggered at game-chosen anchors/moments |
| Water/fluids | Translucent static voxels only; no fluid data/simulation | Fluid profiles, optional per-cell fluid metadata, server flow tick, fluid meshing/rendering |
| World packaging/atmosphere | Environment hardcoded in example; single pack; no world descriptor | World descriptor, environment/lighting profiles, layered packs and distribution (planned separately) |

## Cross-cutting design principles

1. **Data-only packs**: JSON + binary assets (PNG; later OGG/WAV) contain no scripts. Custom
   shader code lives in framework/game GDScript/C++ resources, referenced by registered id;
   packs only store parameter values/textures.
2. **Explicit runtime**: effects, sounds, lights and scripts are played/triggered by game
   code; nothing is auto-attached to entities or voxels except intrinsic voxel properties
   (emission, light, collision, fluid).
3. **Server authority where it matters**: voxels, fluids, entities, gameplay state, effect
   triggers are decided by the authoritative server; clients render and predict only what is
   safe (player movement, local cosmetics).
4. **Generic engine + game semantics**: framework knows concepts (visual entity, material,
   effect instance, fluid cell, sound cue), never rules ("torch burns", "water drowns",
   "fireball deals damage"). Games plug behavior via registered components, custom content
   types, pass callables and script actions.
5. **Clean break allowed (no backward compatibility)**: no legacy atlas special cases, no
   node/slot animation fallback, no deprecated formats kept working; schemas are versioned
   and existing packs/demo content are migrated or rewritten when needed.
6. **Authoring first**: every new asset type gets pack validation, Studio page/fields, 2D/3D
   preview and tests; EreliaStudio should never need to hand-edit opaque IDs.

## Suggested implementation order

1. **Voxel visual foundations**: material profiles, render-group meshing, emission/glow,
   pooled voxel lights, material Studio page. (Unblocks atmosphere/art direction cheaply.)
2. **Audio core + animation cues/rigs**: pack audio support, sound definitions/kit, generic
   animation event tracks, articulation-name animation rigs. (Low risk, high reuse.)
3. **Entities foundation**: world object/entity instances + visual placement + streaming;
   then authoritative replication, then component extension and persistence.
4. **Visual effects**: offline design spikes then V1 runtime (particles/meshes/light/timeline,
   Studio preview, replicated events), then composition/children, ribbons/trails and shaders.
5. **Fluids**: static fluid voxels/material/collision flags first, then generic fluid layer +
   server flow tick + fluid mesher + saves/network.
6. **Later**: world/environment descriptors, layered packs/distribution, generic camera/cutscene
   assets, gameplay data layer.

## Open decisions for the team

- Material textures: material-owned standalone textures/sheets (recommended, no global
  atlas). Optional per-material atlas only if later needed.
- Realistic voxel lights: budget/shadow policy for pooled dynamic lights (no voxel light
  propagation); which lights cast shadows, how many, fallback when over budget.
- Animated frames: flipbook sheets + rows/cols/fps/loop/phase as material data; decide how
  many render-part primitives in V1 (`quad`, `cross_planes`, `box`) and whether Studio needs
  sheet authoring/import tooling later.
- Collision shapes: reuse the same shape geometry editor/kernel in collision mode (no
  slots/UV/materials), import-from-render copy workflow, validation of simplified polygons,
  greedy box/face merging and chunk collision build/cache strategy (`BoxShape3D`/convex
  pieces vs compact greedy trimesh).
- Voxel tags: which tags (if any) should be standard conventions vs game-defined; raycast
  filter API shape (ignore-tag list vs predicate).
- Animation rigs: add an optional `articulation` name on model nodes (recommended), or a
  separate `rig` content type?
- Entity extension: component composition (recommended) vs subclass-only, or both?
- Fluids: add per-cell fluid metadata to voxel chunks (recommended) vs separate fluid volume
  layer?
- Effects: native Godot nodes (`GPUParticles3D`/`MeshInstance3D`/lights) wrapped by a data
  runtime (recommended first) vs a custom C++ particle engine.
- Fluid simulation tick location: framework generic fluid service (recommended) vs
  game-layer implementation using generic cell/update helpers.
