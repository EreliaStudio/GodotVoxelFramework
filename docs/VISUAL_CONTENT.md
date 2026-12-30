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
    ├─ runtime/visual/          GENERIC VISUAL CATALOGUE: entity + effect types/runtime/pages
    ├─ runtime/net/             ENet authoritative server/client/launcher/proxy
    └─ runtime/save/            JSON save slots + journal capture/restore

examples/mini_minecraft/       EXAMPLE GAME (consumer of the framework)
    ├─ main.gd/menu/session     solo/host/join/dedicated, HUD, pause, saves
    ├─ mini_world_generator.gd  game pass pipeline (base + caves + ores + ruins)
    ├─ mini_game_visuals.gd     game's seeded visual entities/effects
    ├─ mini_game_content.gd     game's custom `biome` type + Biomes page
    └─ player/room/course       game mechanics and level content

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
| **Shape** | Forme | Convex block geometry edited with CSG (defaults: cube, slab, slope, stairs, wall, muret, post, window, bracket). Add a new block form by creating/editing a shape (polygons/CSG, 8 orientations). | Compiled into C++ `MeshSpec`; meshed/collided/occluded automatically. |
| **Voxel** | Voxel | A block: shape reference + atlas sprites / fallback colours + stable registry id. New block = new shape (or existing) + voxel. | Placed with `set_voxel_oriented`, streamed, replicated, saved. |
| **Part** | Partie | A reusable 3D piece: CSG boxes/prisms, articulation **slots**, baked mesh + generated 512×512 PNG texture. Arms, legs, heads, weapons, armour pieces, machine parts are all parts; a "new arm type" is a part with its own slots/texture. | `VoxelModelPart` in snapshot. |
| **Model** | Modèle | Hierarchy of parts attached through slots (rigid articulation tree). | `VoxelModelInstance.setup_from_snapshot(snapshot, model_id, cache)`. |
| **Animation** | Animation | Sparkle-style rigid transform clips: joint rotations `(parent node, slot)`, node translation/scale, easing, duration/loop. | `VoxelModelInstance.play/seek`, shared by all entities using the model. |
| **Entity visuelle** | Entités | Pure visual entity definition: `model`, `scale`, role→animation map (`animation_idle/walk/run/attack/hurt/death`), `walk_threshold`/`run_threshold`. **No gameplay and no pre-attached effect.** | `VoxelVisualEntity`: `setup_from_snapshot`, `set_move_velocity`, `play_idle/walk/run/attack/hurt/death`, signal `role_changed`, open subclass hook. |
| **Effet visuel** | Effets | Data-only effect recipe, never auto-attached: `kind` (`pulse` additive sphere, `particles` GPUParticles3D burst or continuous with `continuous=true`, `model` animated shared model), colours, `size`→`end_size`, default `duration`, `emissive_energy`, particle fields (`particle_count`, `explosiveness`, `speed`, `gravity`, `spread`), dynamic light (`light_enabled/energy/range`), `model_id`/`animation_id`/`spin`. | Played explicitly by game code: `VoxelVisualEffect.spawn(...)`, `play_between(parent, snapshot, id, from_t, to_t, N, options)`, `play(parent, snapshot, id, P, R, S, P2, R2, S2, N, options)`; `effect_finished`, `restart`, `stop`, `advance`. |
| **Custom types** | Game pages | Game-specific data: `biome` (example), future `monster`, `feat`, `equipment`, `recipe`... registered by the game via `VoxelContentPack.register_content_type` + `VoxelStudio.register_content_page`. | Snapshot `custom`, generic CRUD/validation/build, hash/zip/save. |

Studio pages added by the visual kit (live 3D previews + data-only editing):

| Entités visuelles | Effets visuels |
| --- | --- |
| ![Studio — Entités](screenshots/studio-entities.png) | ![Studio — Effets](screenshots/studio-effects.png) |

The generic visual catalogue is installed on demand (games choose whether they want it):

```gdscript
# Before building the snapshot (types + optional game seeds):
VoxelVisualKit.install(pack)          # registers `entity` (entities/) + `effect` (effects/)
MiniVoxelVisuals.install(pack)        # example game seeds golem/statue entities + 3 effects
var snapshot := pack.build_snapshot(true)

# After creating VoxelStudio (adds the Entités / Effets pages with 3D previews):
VoxelVisualKit.install(pack, studio)
```

`VoxelVisualKit` is game-agnostic and ships **no definitions**: Erelia, Vaylora or a small game
decides which entities/effects to seed or lets authors create them in Studio. Definitions can
be saved into the pack (`entities/*.json`, `effects/*.json`) and then travel with the shared
pack hash, zip export, network handshake and saves.

### Explicit effect playback (no hidden attachment)

An effect exists only when game code plays it. The generic playback API covers projectiles,
moving trails, impacts and particle emitters:

```gdscript
# 1) Sequential transform playback: from (P, R, S) to (P2, R2, S2) over N seconds.
#    Rotation is Euler radians; position is lerped, rotation slerped, scale component-lerped.
VoxelVisualEffect.play(parent, snapshot, "arcane_trail",
    Vector3(6.0, 12.0, 12.6), Vector3.ZERO, Vector3.ONE,
    Vector3(3.8, 12.5, 7.0), Vector3(0.0, deg_to_rad(180.0), 0.0), Vector3.ONE * 1.2,
    2.2)

# 2) Transform3D endpoints (useful for bones, markers, prefab markers...) + easing.
VoxelVisualEffect.play_between(parent, snapshot, "fireball", from_t, to_t, 1.5,
    {"easing": "smoothstep"})   # linear | smoothstep | ease_in | ease_out

# 3) Fixed pose for the definition duration (or options.duration override).
VoxelVisualEffect.spawn(parent, snapshot, "hit_spark", hit_position)

# 4) Just play a particle effect: one-shot burst (continuous=false) or continuous emitter.
VoxelVisualEffect.spawn(parent, snapshot, "hit_spark", hit_position)
VoxelVisualEffect.play_between(parent, snapshot, "smoke_stream", from_t, to_t, 3.0)
```

The playback duration `N` drives the motion interpolation **and** the effect's lifetime
(pulse expansion/fade, particle emission duration, light fade, model effect scale/spin). A
`duration` of `0`/omitted falls back to the definition's default `duration`. Options:
`easing`, `loop` (replay the motion/effect cycle), `free_on_finish` (default true), `duration`.
Per-instance control: `advance(delta)`, `restart()`, `stop(remove)`, `finished`,
`effect_finished` signal, `has_motion`, `motion_from`, `motion_to`.

Definitions remain data-only: an `effect` describes *what* is seen (particles burst/stream,
pulse, model, light), while *when/where/how it moves* belongs to the game code that calls the
playback API. This is why entities do not reference effects at all: a sword swing, projectile
or spell can spawn any effect from any pose without the framework assuming an "aura".

### Examples: adding a new visual

**New block form** — open Studio → *Forme* → new shape (CSG polygons), save; open *Voxel* →
new voxel using that shape, pick atlas sprites, save. It is immediately placeable, oriented,
meshed with occlusion, replicated and saved — no code.

**New arm type** — Studio → *Partie* → new part made of CSG boxes/prisms, add joints/slots
(e.g. `hand`, `shoulder`), texture it (generated PNG, repaint externally if desired); assemble
it in *Modèle* on a parent's shoulder slot; animate joints in *Animation*. Declare an entity
using the model (and optionally attach effect definitions).

**New enemy / ally type** — declare an `entity` definition (`model` = shared model,
`scale`, animation roles) in *Entités*; add a game-specific content type (e.g. Vaylora's
`monster` with HP/feats/AI parameters) that references the visual entity id. Spawn
`VoxelVisualEntity` from the visual def and drive gameplay in your own script or subclass.

**New visual effect** — declare an `effect` in *Effets* (`pulse`, `particles` burst/continuous,
or `model`), test it in the live 3D preview, then play it from code. For a projectile or
moving trail, pass the start pose `(P, R, S)`, end pose `(P2, R2, S2)` and duration `N`:
`VoxelVisualEffect.play(parent, snapshot, id, P, R, S, P2, R2, S2, N)`.

**New animation** — Studio → *Animation*: pick a model, add rotation tracks on joints or
translation/scale tracks, keyframes and easing; map it to an entity role.

## Open classes: keep the framework generic, put business logic in game modules

The framework exposes extension points instead of hard-coding anyone's gameplay:

| Framework base / hook | What a game module does |
| --- | --- |
| `VoxelGenerationPass` (+ built-ins) / `VoxelGenerator` | Add world passes: override `apply(ctx)` (or `generate(ctx)`, or `VoxelCallablePass`) and insert them in the pipeline. A Vaylora pass can place monster spawn prefabs; an Erelia pass can carve roads/dungeons. Passes remain deterministic and server-side. |
| `VoxelVisualEntity` | Subclass and override `_on_definition_applied` to attach a gameplay controller (stats, AI, inventory, equipment slots, feat triggers). Visual definition still comes from data. |
| `VoxelVisualEffect` | Explicitly play data recipes at a fixed pose or along a `(P,R,S) -> (P2,R2,S2)` motion over N seconds; subclass/instantiate for custom motion; gameplay decides triggers/damage while visuals stay in the pack. |
| `VoxelCreatorSchemaPage` / `VoxelCreatorPage` | Add data-only content types with CRUD/validation/previews: biome, recipe, `monster`, `feat`, `equipment`... `VoxelContentPack.register_content_type` handles folders/hash/zip/snapshot. |
| `VoxelServer` hooks | `edit_validator`, `event_policy`, signals `event_received`, `message_received`, `peer_joined/left`, `player_state_updated`; custom `event`/`message` payloads for interactions, inventory or feat-board actions. Client mirrors `send_event`/`send_message` + signals. |
| `VoxelSaveStore` + `save_game` message | Save authoritative world/journal plus game metadata (`meta`). Game services persist their own state in their content/event layer or additional save files. |
| Game-layer main scene (`examples/mini_minecraft/main.gd`) | Owns the HUD/menu, selects which content types/pages/passes to install, implements `--voxel-server` for solo/dedicated, and glues gameplay. |

### Concrete future integration sketches

**Vaylora (monsters + feat board)**
- Content types `monster` (references `entity_id`, `effect_hit`, `effect_death`, HP, speed,
  feat ids) and `feat` (name, description, effects) — registered by Vaylora scripts/pages.
- A `VoxelVisualEntity` subclass or wrapper adds AI/health; `set_move_velocity` drives
  idle/walk/run, `play_attack` triggers attack animations, `VoxelVisualEffect.spawn` plays hit
  effects; feat board state is game data/events.
- `MonsterSpawnPass extends VoxelGenerationPass` uses prefab/prefab markers to place spawns.

**Erelia (equipment)**
- Content types `equipment` / `armor_set` referencing model/part ids (e.g. a new arm piece)
  and slots. Equipment visuals are parts/models declared in the shared pack; attaching an arm
  or weapon to a character uses the existing model slots / `VoxelModelInstance.get_joint_node`.
- Equipment logic and inventory are Erelia scripts; network actions use generic events or
  custom messages validated by `VoxelServer`.

Both games keep sharing the same pack foundation (shapes, voxels, shared parts/models/
animations, generic visual entities/effects) and only carry their own extra JSON folders,
creator pages and gameplay modules.

## Example game layer (`examples/mini_minecraft/`)

`examples/mini_minecraft/` is the small Minecraft-like game built **from** the framework:
solo via hidden local dedicated server, host/join multiplayer, data-only saves, pure visual
entities (stone sentinel using the shared golem model, statue guardian), explicitly played
effects (one-shot arcane pulse, impact particle burst, a continuous particle trail moved from
P/R/S to P2/R2/S2), the pass generator (caves, ores, waystone ruins), the Biomes example page,
the predefined room/course and the FPS/TPS controller. It is intentionally a demo: copy it as a
template, strip what you do not need, and keep `addons/voxel_framework/` untouched.

See [PROJECT_SKELETON.md](PROJECT_SKELETON.md), [GENERATION.md](GENERATION.md),
[MULTIPLAYER.md](MULTIPLAYER.md), [STUDIO.md](STUDIO.md) and
[EXTENDING_CONTENT.md](EXTENDING_CONTENT.md).
