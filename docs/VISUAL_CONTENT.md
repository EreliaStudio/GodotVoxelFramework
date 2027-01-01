# How the framework works — visual definitions, open classes and game modules

The repository contains **two distinct layers**:

```text
addons/voxel_framework/        THE FRAMEWORK (library, no game rules)
    ├─ C++ GDExtension          mesher/occlusion, volumes, models, animations, streaming world
    ├─ runtime/content_pack.gd data-only pack (JSON + PNG), SHA-256 hash, zip, custom types
    ├─ runtime/creator/         VoxelCreator + pages + open VoxelCreatorPage/SchemaPage API
    ├─ runtime/studio/          VoxelStudio (open-files HUD, prefabs, content document)
    ├─ runtime/prefab/          PrefabStore/Editor/Stage/Runtime (blocks + tagged markers)
    ├─ runtime/generator/       VoxelGenerator + VoxelGenerationPass (open pass pipeline)
    ├─ runtime/visual/          VISUAL ENTITY CATALOGUE (entity type + VoxelVisualEntity)
    ├─ runtime/net/             ENet authoritative server/client/launcher/proxy
    └─ runtime/save/            JSON save slots + journal capture/restore

examples/mini_minecraft/       EXAMPLE GAME (consumer of the framework)
    ├─ main.gd/menu/session     solo/host/join/dedicated, HUD, pause, saves
    ├─ mini_world_generator.gd  game pass pipeline (height + pack biomes + prefabs + density scatter)
    ├─ mini_game_visuals.gd     game's seeded visual entities (pure visuals)
    ├─ mini_game_content.gd     game's custom `biome` type + Biomes page (used by MiniBiomePass)
    ├─ (mods/ holds server-only plain prefabs at origin + generation profiles; see mods/README.md)
    └─ player.gd                game player controller (prefabs are data-only mods/ JSON)

starter_pack/                   seed data-only content shared by the example / template
docs/ tests/ tools/ scripts/    documentation, validation suites, helpers
```

The framework never imports `examples/` or `starter_pack/`. A real game (Erelia, Vaylora, or
your own) copies `addons/voxel_framework/` (and the C++ `.so`/`.dll` binaries) into its
project, supplies its own data-only content pack, and adds its gameplay; the example game is
the working reference to copy for menus, network session boot and saves.

## The visual catalogue: declare visuals once as data

Everything visual is declared **before gameplay**, in the pack (JSON + PNG, no scripts),
edited in Voxel Studio or written by tools. The framework provides schemas and runtimes:

| Declared item | Where in Studio | What it is | Runtime / usage |
| --- | --- | --- | --- |
| **Shape** | Forme | Convex block geometry edited with the shared SketchUp-style workspace (Crayon places edge strokes on faces or y=0 ground with automatic planar faces and an editable stroke inspector, Pousser/Tirer live extrude/carve in the unit cube, Undo/Redo, shortcuts, contextual face inspector with face name/slot editing, inspector hidden while modeling) (defaults: cube, slab, slope, stairs, wall, muret, post, window, bracket). Add a new block form by creating/editing a shape (polygons/CSG, 8 orientations). | Compiled into C++ `MeshSpec`; meshed/collided/occluded automatically. |
| **Voxel** | Voxel | A block: render shape + optional geometry-only collision shape + one material (atlas grid + render params + emission) + per-slot tile/flipbook config + tags + optional light profile + stable registry id. New block = material + render/collision shapes + voxel. | Placed with `set_voxel_oriented`, streamed, replicated, saved; `VoxelLightManager` pools dynamic lights. |
| **Part** | Partie | A reusable 3D piece: SketchUp-style Crayon / Rectangle / Cercle + Pousser/Tirer (drawn or parametric profiles on faces or y=0 ground, live extrude/carve, hierarchical ground grid), articulation **slots**, baked mesh + variable-size proportional UV atlas (pixels-per-unit setting) and generated PNG texture. Existing CSG box/prism forms in data remain supported. Arms, legs, heads, weapons, armour pieces, machine parts are all parts; a "new arm type" is a part with its own slots/texture. | `VoxelModelPart` in snapshot. |
| **Model** | Modèle | Hierarchy of parts attached through slots (rigid articulation tree). | `VoxelModelInstance.setup_from_snapshot(snapshot, model_id, cache)`. |
| **Animation** | Animation | Sparkle-style rigid transform clips: joint rotations `(parent node, slot)`, node translation/scale, easing, loop, editable frame/step grid, auto duration and infinite timeline. | `VoxelModelInstance.play/seek`, shared by all entities using the model. |
| **Entity visuelle** | Entités | Pure visual entity definition: `model`, `scale`, free key→animation dictionary (`animations`, e.g. `{"idle":"idle","walk":"walk","attack":"walk"}`), `walk_threshold`/`run_threshold`. **No gameplay, no pre-attached effect.** | `VoxelVisualEntity`: `setup_from_snapshot`, strict `play_animation(key)` (engine error + false when missing), `has_animation(key)`, `get_animation_id(key)`, `set_move_velocity` (uses conventional `idle`/`walk`/`run` keys when present), signal `animation_changed(key, animation_id)`, open subclass hook. |
| **Custom types** | Game pages | Game-specific data: `biome` (example), future `monster`, `feat`, `equipment`, `recipe`... registered by the game via `VoxelContentPack.register_content_type` + `VoxelStudio.register_content_page`. | Snapshot `custom`, generic CRUD/validation/build, hash/zip/save. |

The visual entity catalogue is installed on demand (games choose whether they want it):

```gdscript
# Before building the snapshot (type + optional game seeds):
VoxelVisualKit.install(pack)          # registers `entity` (entities/)
MiniVoxelVisuals.install(pack)        # example game seeds golem/statue visual entities
var snapshot := pack.build_snapshot(true)

# After creating VoxelStudio (adds the Entités page with a 3D preview):
VoxelVisualKit.install(pack, studio)
```

`VoxelVisualKit` is game-agnostic and ships **no definitions**: Erelia, Vaylora or a small game
decides which entities to seed or lets authors create them in Studio. Definitions can be saved
into the pack (`entities/*.json`) and then travel with the shared pack hash, zip export,
network handshake and saves.

![Studio — Entités](screenshots/studio-entities.png)

### Examples: adding a new visual

**New block form** — open Studio → *Forme* → new shape (CSG polygons), save; open *Voxel* →
new voxel using that render shape, optional collision shape, one material, slot tiles/flipbook,
tags and light, save. It is immediately placeable, oriented,
meshed with occlusion, replicated and saved — no code.

**New arm type** — Studio → *Partie* → new part, draw/extrude a profile with Crayon / Rectangle / Cercle + Pousser/Tirer, add joints/slots
(e.g. `hand`, `shoulder`), texture it (generated PNG, repaint externally if desired); assemble
it in *Modèle* on a parent's shoulder slot; animate joints in *Animation*. Declare an entity
using the model.

**New enemy / ally type** — declare an `entity` definition (`model` = shared model, `scale`,
`animations` dictionary of free keys → animations) in *Entités*; add a game-specific content
type (e.g. Vaylora's `monster` with HP/feats/AI parameters) that references the visual entity
id. Spawn `VoxelVisualEntity` from the visual def and drive gameplay/animation keys in your
own script or subclass:

```gdscript
var monster := VoxelVisualEntity.new()
add_child(monster)
monster.setup_from_snapshot(snapshot, "golem_sentinel", shared_cache)
monster.set_move_velocity(velocity)      # uses idle/walk/run keys when defined
monster.play_animation("attack")         # free key from the animations dictionary
# Missing keys log an engine error and return false; probe with has_animation(key).
```

**New animation** — Studio → *Animation*: pick a model, add rotation tracks on joints or
translation/scale tracks, keyframes and easing; add a free key → animation entry in the
entity's `animations` dictionary.

## Visual effects — removed for now, future design notes

The visual-effects feature (`effect` content type, Studio Effets page, `VoxelVisualEffect`,
pre-attached "aura") was **removed from the framework and example** in 0.12.0. It is not
present in the snapshots, tests or Studio pages; entities are pure visuals.

The intended future system (to design/implement later) is sketched here so the entity/visual
layer stays compatible with it:

### Static vs mobile effects

- **Static effect** — played at a fixed pose (position/rotation/scale), with a duration and
  optional looping/continuous emission. Examples: impact spark, muzzle flash, explosion,
  glowing rune, smoke column.
- **Mobile effect** — has explicit start and end poses `(P, R, S) → (P2, R2, S2)` over `N`
  seconds, with easing, and optionally curved paths/velocity/physics. Examples: arrow with a
  fire trail, firework rocket, magic projectile, expanding shockwave, drifting cloud.
- Both could share one definition format: the difference is a *motion/playback* configuration
  on the instance, not a different asset. `VoxelWorld`/server stays authoritative; games ask the
  client (or replicate events) to play effects at the right poses.

### Effects spawning smaller child effects

A data-driven effect should be composable, e.g.:

- `firework`: mobile rocket (glow/model + trail child every 0.05 s) → at the end explodes into
  a burst child + secondary sparkle bursts + light flash.
- `arrow_fire`: mobile arrow model/shader → emits a small fire/smoke child every X meters or
  seconds, with child lifetime/scale/rotation relative to the parent or in world space.
- `impact`: static burst + ring child + sparks child after a short delay.

The generic building blocks would be: **emitter/playback rules** (`on_start`, `at_end`,
`every N seconds`, `every N meters`, `on_hit`), **child effect id**, **spawn pose**
(parent-relative or world), **count/spread/randomness**, **lifetime/scale overrides**,
**max recursion depth** and pooling limits. This keeps composition data-only and avoids code
per effect.

### Textures and shaders for effect animation

Two complementary visual sources for richer effects (and both can mix with models/particles):

1. **Textures (2D / flipbooks / UV)** — PNG sprite sheets in the data-only pack:
   - billboard/camera-facing quads with flipbook frames (fire, smoke, explosions, magic);
   - mesh quads with UV scroll (energy trails, portals, shields, waterfalls);
   - particle textures (flipbook particles via `GPUParticles3D`/`ParticleProcessMaterial`),
     decals/ground rings, trails (ribbon textures).
   Animation comes from frame grids, frame rate, loop mode, UV scroll speed and blend — all
   data fields editable in Studio with a 2D preview.
2. **Shaders** — Godot `ShaderMaterial` with parameters exposed as data fields (not shader
   code in the pack, because packs stay data-only): e.g. UV scroll, flipbook atlas, noise
   dissolve, fresnel rim/glow, pulse/alpha erosion, color ramp, vertex displacement, scrolling
   trail, hit flash. The framework could ship reusable built-in shaders (`effect_flipbook`,
   `effect_dissolve`, `effect_uv_scroll`, `effect_glow_rim`, ...) configured by JSON parameters;
   games could register their own shader resources and reference them by id in effect
   definitions. Custom Shader code stays in game/framework code, never inside the data-only
   pack; the pack only stores texture PNGs and parameter values.
3. **3D models/animations** — existing `model` + `animation` assets, scaled/spun/moved by the
   effect playback rules (arrow, projectile, orbiting crystals...).
4. **Lights/particles** — dynamic `OmniLight3D`, `GPUParticles3D` bursts/streams, trails;
   composited under the same effect definition.

Open questions for later: bake/flipbook editor in Studio, shader parameter UI, effect preview
scene timeline, network replication/prediction of effect events, pooling/budget for many
simultaneous effects, collision/trigger hooks. None of this is implemented today.

## Open classes: keep the framework generic, put business logic in game modules

The framework exposes extension points instead of hard-coding anyone's gameplay:

| Framework base / hook | What a game module does |
| --- | --- |
| `VoxelGenerationPass` (+ built-ins) / `VoxelGenerator` | Add world passes: override `apply(ctx)` (or `generate(ctx)`, or `VoxelCallablePass`) and insert them in the pipeline. A Vaylora pass can place monster spawn prefabs; an Erelia pass can carve roads/dungeons. Passes remain deterministic and server-side. |
| `VoxelVisualEntity` | Subclass and override `_on_definition_applied` to attach a gameplay controller (stats, AI, inventory, equipment slots, feat triggers). Visual definition still comes from data. |
| `VoxelCreatorSchemaPage` / `VoxelCreatorPage` | Add data-only content types with CRUD/validation/previews: biome, recipe, `monster`, `feat`, `equipment`... `VoxelContentPack.register_content_type` handles folders/hash/zip/snapshot. |
| `VoxelServer` hooks | `edit_validator`, `event_policy`, signals `event_received`, `message_received`, `peer_joined/left`, `player_state_updated`; custom `event`/`message` payloads for interactions, inventory or feat-board actions. Client mirrors `send_event`/`send_message` + signals. |
| `VoxelSaveStore` + `save_game` message | Save authoritative world/journal plus game metadata (`meta`). Game services persist their own state in their content/event layer or additional save files. |
| Game-layer main scene (`examples/mini_minecraft/main.gd`) | Owns the HUD/menu, selects which content types/pages/passes to install, implements `--voxel-server` for solo/dedicated, and glues gameplay. |

### Concrete future integration sketches

**Vaylora (monsters + feat board)**
- Content types `monster` (references `entity_id`, HP, speed, feat ids) and `feat` (name,
  description, effects) — registered by Vaylora scripts/pages.
- A `VoxelVisualEntity` subclass or wrapper adds AI/health; `set_move_velocity` drives
  idle/walk/run when those keys exist, `play_animation("attack")` triggers attack animations; feat board state is game data/events.
- `MonsterSpawnPass extends VoxelGenerationPass` uses prefab/prefab markers to place spawns.

**Erelia (equipment)**
- Content types `equipment` / `armor_set` referencing model/part ids (e.g. a new arm piece)
  and slots. Equipment visuals are parts/models declared in the shared pack; attaching an arm
  or weapon to a character uses the existing model slots / `VoxelModelInstance.get_joint_node`.
- Equipment logic and inventory are Erelia scripts; network actions use generic events or
  custom messages validated by `VoxelServer`.

Both games keep sharing the same pack foundation (shapes, voxels, shared parts/models/
animations, visual entities) and only carry their own extra JSON folders, creator pages and
gameplay modules. When the effect system returns, its definitions should live beside these
(folder `effects/`, Studio page) and be played explicitly by game code — never auto-attached
to entities.

## Example game layer (`examples/mini_minecraft/`)

`examples/mini_minecraft/` is the small Minecraft-like game built **from** the framework:
solo via hidden local dedicated server, host/join multiplayer, data-only saves, pure visual
entities (stone sentinel using the shared golem model, statue guardian), the pass generator
(data-only Perlin profile + prefab spawn room/course + prefab trees/rocks, server-only in
`mods/`), the Biomes example page, the prefab spawn room/course and the FPS/TPS controller. It is intentionally a demo: copy it as a template, strip what you do not
need, and keep `addons/voxel_framework/` untouched.

See [PROJECT_SKELETON.md](PROJECT_SKELETON.md), [GENERATION.md](GENERATION.md),
[MULTIPLAYER.md](MULTIPLAYER.md), [STUDIO.md](STUDIO.md) and
[EXTENDING_CONTENT.md](EXTENDING_CONTENT.md).
