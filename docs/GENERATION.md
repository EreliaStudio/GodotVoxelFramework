# Pass-based world generation

World generation is **generic framework infrastructure**; a game only supplies data (prefabs,
generation profiles) and configures a short pipeline. The framework owns:

- **World streaming** — `VoxelWorld` (C++): chunk grid (including negative-Y chunks), worker
  meshing, occlusion mesher, collision, DDA raycast, edits, remote chunk sink.
- **View range around every player** — multi-observer streaming: the local observer plus one
  observer per networked player (`set_stream_observer`, radius/vertical radius/priority,
  hysteresis, `chunk_requested` / `supply_chunk_volume`). The server streams each player's
  wanted chunks; clients also observe remote players (`VoxelClient.auto_remote_observers`).
- **Native C++ generation engine** — `VoxelNativeGenerator` (`src/world/voxel_generator_native.*`):
  data profiles, columns, prefabs, placement/scatter, caves/ores/replace and native worker
  threads all run in C++; `mini_minecraft` uses it. This is the production path.
- **Script pass pipeline** — `VoxelGenerator` + `VoxelGenerationPass`/`VoxelGenerationContext`:
  the same concepts as GDScript passes/callables (custom game logic, prototyping, tests),
  running on `WorkerThreadPool` when threaded. Both layers feed the same `VoxelWorld` remote
  source sink and share the data-only pack/mods conventions.
- **Column cache** — computed **once per world column (x, z)** (height, fields, biome/rules,
  anchor decisions), bounded FIFO and deterministically recomputed when evicted (in both engines).
- **Data-only generation profiles** — `VoxelGenerationData` JSON (fields, height derivation,
  flat regions, rules) loaded from pack or server-only `mods/`, reusable across generations.
- **Prefab buffer** — prefabs larger than a chunk are split into per-chunk buckets; very large
  prefabs spill to lazy buckets with bounded caches.
- **Generated marker registry** — prefab markers (spawns, chests, NPC points, portals, ...)
  are registered once per placement server-side (`get_generated_markers(tag)`).

### Native C++ engine (`VoxelNativeGenerator`)

The example game configures it only with data from `mods/`:

```gdscript
var generator := VoxelNativeGenerator.new()
generator.set_seed(2026)
generator.set_chunk_size(16)
generator.set_worker_threads(clampi(OS.get_processor_count(), 2, 4))
var profile := VoxelGenerationData.load_file("res://mods/erelia/generation/overworld.json")
generator.add_data_pass(profile.raw, VoxelGenerationData.voxel_map_from_pack(pack), "height")
generator.register_prefab("spawn_room", PrefabRuntime.load_prefab("spawn_room", "res://mods/erelia/prefabs").data)
generator.add_placement({"name": "spawn_prefabs", "placements": [
    {"prefab_id": "spawn_room", "origin": Vector3i.ZERO, "turns": 0},
]})
generator.add_caves({"name": "caves", "threshold": 0.66, "frequency": 0.072, "min_y": 2, "max_y": 24})
generator.add_scatter({"name": "trees", "prefab_id": "tree_oak", "spacing": 9, "chance": 0.55,
    "biome_ids": ["meadow", "forest"], "max_slope": 1.25,
    "exclusion_regions": [{"min_x": -20, "max_x": 22, "min_z": -24, "max_z": 38}]})
generator.attach(world)     # switches world to remote-source, listens to chunk_requested
add_child(world)
```

`VoxelNativeGenerator` is a C++ `Node`: `attach(world)` adds it under the world if needed,
switches the world to remote source, connects `chunk_requested`; `generate_chunk(coord)` is
the synchronous API (same packet shape: `ids/orientations/hash/voxel_count/pass_count/
pass_timings/generation_ms`), and when attached with `worker_threads > 1` chunk requests are
generated on a native `std::thread` pool and supplied on the main thread in `_process`
(`chunk_generated`, `prefab_markers_generated` signals emitted on the main thread).
Configuration methods: `register_prefab(id, prefab_dict)`, `add_empty_pass(name)`,
`add_data_pass(profile_dict, voxel_map, name)`, `add_caves(config)`, `add_ore_veins(config)`,
`add_replace(config)`, `add_placement(config)`, `add_scatter(config)`; inspection:
`get_pass_names()`, `describe()`, `get_generated_markers(tag)`, `clear_generated_markers()`,
`prefab_buffer_stats()`, `clear_prefab_buffer()`, `column_stats()`, `clear_column_cache()`,
`sample_height(x, z)`, `get_column_info(x, z)`, `get_stats()`, `get_generated_chunks()`,
properties `seed`, `chunk_size`, `worker_threads`, `column_cache_limit`.
Native pass config dictionaries use the same keys as the GDScript passes below (`name`,
`prefab_variants`, `biome_ids`, `surface_ids`, `min_height/max_height`, `max_slope`, `jitter`,
`region_min/max`, `exclusion_regions`, `fixed_y`, `surface_offset`, `base_turns`,
`random_turns`, `skip_existing`, `seed_salt`, `threshold`, `frequency`, `carve_ids`,
`replace_ids`, `with_id`, etc.). Native noise types: `perlin` (gradient noise), `simplex` /
`simplex_smooth` (mapped to native gradient noise), `value` / `value_cubic`, `cellular`,
`constant` fields. Native chunk `hash` is the framework's 16-hex FNV volume hash (script
pipeline uses SHA-256). Configure the native pipeline once before streaming; a public
third-party C++ pass plugin ABI (loading new native pass classes from another library) is
still future work.

### Script pass pipeline (`VoxelGenerator`)

The GDScript pipeline remains fully supported for custom passes, callables and tests:

```gdscript
var world := VoxelWorld.new()
world.set_seed(2026)
world.set_chunk_size(16)
world.set_registry(snapshot["registry"])

var generator := VoxelGenerator.new()
var height := VoxelDataTerrainPass.new("height")       # data-only Perlin/fields/rules profile
height.data_path = "res://mods/erelia/generation/overworld.json"
height.pack = pack
generator.add_pass(height)
var spawn_prefabs := VoxelPrefabPlacementPass.new("spawn_prefabs")
spawn_prefabs.prefab_dir = "res://mods/erelia/prefabs"
spawn_prefabs.placements = [{"prefab_id": "spawn_room", "origin": Vector3i.ZERO, "turns": 0}]
generator.add_pass(spawn_prefabs)
var trees := VoxelPrefabScatterPass.new("trees")
trees.prefab_id = "tree_oak"; trees.prefab_dir = spawn_prefabs.prefab_dir
trees.spacing = 9; trees.chance = 0.55; trees.biome_ids = ["meadow", "forest"]
generator.add_pass(trees)
generator.worker_threads = 4   # WorkerThreadPool parallel GDScript passes
generator.attach(world)
add_child(world)
```

## How it runs

1. `VoxelWorld` owns streaming (local + networked-player observers, priorities, hysteresis,
   occlusion meshing and remesh workers). `VoxelGenerator.attach(world)` switches the world to
   remote-source mode: the native worker generator does not run; the world emits
   `chunk_requested(coord)` whenever a wanted chunk needs data.
2. `VoxelGenerator` answers synchronously: it allocates a `VoxelGenerationContext`, runs every
   enabled pass in order, hashes the volume and calls
   `world.supply_chunk_volume(coord, ids, orientations)`. The world meshes/collides the chunk
   and emits `chunk_loaded` as usual.
3. Passes read/write **columns** (`context.column(x, z)`): the first query computes height,
   fields, biome/rule data and pass decisions once; all other passes/chunks reuse the same
   cached `VoxelGenerationColumn`.
4. The generator runs on the **authoritative server** (dedicated process or listen host);
   clients never execute passes, they receive chunk volumes over ENet. Server-only `mods/`
   prefabs and generation profiles never need to be sent to players.
5. Authored game edits use the normal authoritative journal: player edits replay on top of
   generated chunks whenever a chunk reloads. Prefabs placed by generator passes and terrain
   are **generated**, not journaled: saves only store actual player edits, and reloading a
   save regenerates the same world deterministically.
6. Prefab placements register their **markers** once in the generator's marker registry for
   the server/game layer (spawns, POIs, entities, loot, ...).

Chunk remesh workers (1–4 threads) remain active for boundary remeshes. With
`worker_threads = 1` (default) GDScript passes run synchronously on the main thread;
`worker_threads > 1` runs chunk generation jobs on Godot's native `WorkerThreadPool` (up to
`worker_threads` jobs in flight), queues requests when all workers are busy and supplies
finished volumes on the main thread (`chunk_generated` / `prefab_markers_generated` are emitted
on the main thread). Before a threaded batch starts, passes are prepared on the main thread via
`prepare_generation(seed)` (data/noise profiles prewarmed, prefab variants/placements loaded).
Built-in passes and shared caches are thread-safe; custom passes used with `worker_threads >
1` must be thread-safe and must use `context.column()` / `context.height_at()` /
`context.place_prefab()` rather than mutating shared state. `VoxelBaseTerrainPass` delegates
the native legacy terrain to C++ if a game prefers `world.terrain_profile`.

## Columns and generation data

A `VoxelGenerationColumn` stores everything known about one world column `(x, z)`:

| Member | Purpose |
| --- | --- |
| `x`, `z`, `seed` | World column coordinates + effective world seed. |
| `height`, `has_height` | Highest solid cell Y (can be negative in negative-Y worlds). |
| `fields: Dictionary` | Numeric sampled fields (`height`, `temperature`, `humidity`, ...). |
| `data: Dictionary` | Resolved data: `biome_id`, `rule` (surface/subsurface/fill/depth), `surface_id`, ... |
| `state: Dictionary` | Per-pass memoization (scatter anchor decisions, ...). |
| `get_field/set_field`, `get_data/set_data`, `biome_id()`, `surface_id()`, `summary()` | Helpers. |

**Rule:** column-level computation (height noise, climate fields, biome lookup, whether an
anchor is chosen and which variant/turn it gets) happens once per column, not once per chunk
or per pass. Chunks simply read the cached column. `VoxelGenerator.column_cache_limit` bounds
the cache (default 32768 columns, FIFO); `clear_column_cache()` resets it after live pass
changes; world seed changes reset it automatically. `column_stats()` reports
`cached_columns`, `column_cache_hits`, `column_cache_misses`.

### Data-only profiles (`VoxelGenerationData`)

A generation profile is JSON usable by `VoxelDataTerrainPass` (or any pass reading
`context.column()`); it can live in the distributed pack or in a server-only mod folder and
be reused for every new world generation:

```json
{
  "format": 1,
  "id": "erelia_overworld",
  "name": "Erelia — Overworld",
  "fields": {
    "height": {"type": "noise2d", "noise": "perlin", "frequency": 0.011, "octaves": 3,
               "gain": 0.5, "lacunarity": 2.0, "seed_salt": 101, "base": 8.0, "amplitude": 6.0},
    "temperature": {"type": "noise2d", "noise": "simplex", "frequency": 0.004,
                    "seed_salt": 41, "base": 0.5, "amplitude": 0.5},
    "humidity": {"type": "noise2d", "noise": "perlin", "frequency": 0.006,
                 "seed_salt": 73, "base": 0.5, "amplitude": 0.5}
  },
  "height_field": "height",
  "min_height": 3,
  "max_height": 40,
  "min_y": -32,
  "flat_regions": [
    {"min_x": -20, "max_x": 22, "min_z": -24, "max_z": 38, "top": 10, "blend": 8}
  ],
  "rules": [
    {"id": "desert", "when": {"temperature": [0.65, 1.0], "humidity": {"max": 0.35}},
     "surface": "sand", "subsurface": "sand", "fill": "stone", "subsurface_depth": 2},
    {"id": "highlands", "when": {"height_min": 24},
     "surface": "moss_stone", "subsurface": "stone", "fill": "stone", "subsurface_depth": 1},
    {"id": "meadow", "surface": "grass", "subsurface": "dirt", "fill": "stone",
     "subsurface_depth": 2}
  ]
}
```

- `fields`: each field has `type: "noise2d"` (`noise`: `perlin` default, `simplex`,
  `simplex_smooth`, `cellular`, `value`, `value_cubic`; `frequency`, `octaves`, `gain`,
  `lacunarity`, `seed_salt`; output `base + noise * amplitude`) or `type: "constant"`
  (`value`). Noise seed = world seed + `seed_salt`; values are deterministic.
- `height_field`, `min_height`, `max_height`: height = `round(field)` clamped, then
  `flat_regions` (`{min_x, max_x, min_z, max_z, top, blend?}`) flatten rectangles and blend
  back to the noise height.
- `min_y`: lowest Y filled by `VoxelDataTerrainPass` (default 0; supports negative worlds).
- `rules`: ordered list; the first matching rule wins. `when` is a dictionary of field
  conditions: `[min, max]`, `{min, max}`, or `<field>_min` / `<field>_max` shorthand. The
  final rule without `when` (or `default_rule`) is the fallback. Rule `id` becomes the column
  `biome_id`; `surface`, `subsurface` and `fill` are **voxel content ids** resolved through the
  pass's `pack` / `voxel_map` (`VoxelGenerationData.voxel_map_from_pack(pack)`), so registry
  ids can change without rewriting data profiles.
- `VoxelGenerationData.load_file(path)` / `load_dict(data)` produce a reusable profile;
  `validate_data`/`errors` report missing fields, bad height field, invalid conditions or
  missing default rule. `VoxelDataTerrainPass` exposes `ensure_loaded()`, `generation_data`,
  `data_path`, `data`, `pack`, `voxel_map`, `min_y`.

`VoxelNoiseTerrainPass` remains available for simple code-configured height passes; it also
publishes height + default layers through the column cache.

## Generation context API

Each pass receives a `VoxelGenerationContext`:

| Member | Purpose |
| --- | --- |
| `coord`, `size`, `seed`, `origin`, `world`, `generator` | Chunk coordinates, chunk size, effective world seed, first world cell of the chunk. |
| `ids: PackedInt32Array`, `orientations: PackedByteArray` | Working volume (`size³` cells; orientation bits `turns 0..3 | flip 4`). |
| `get_voxel/set_voxel(x,y,z[,id,turns,flip])` | Local chunk cell read/write (out-of-bounds ignored). |
| `get_orientation(x,y,z)` | Packed orientation at a local cell. |
| `get_world_voxel/set_world_voxel(wx,wy,wz,...)` | World-cell helpers; only cells inside this chunk are written. |
| `fill_box(from,to,id[,turns,flip])` / `fill_world_box(from,to,...)` | Clamped box fill in local/world coordinates. |
| `column_top(lx,lz)` | Highest non-empty local cell in a column (`-1` if empty). |
| `voxel_count()`, `count_id(id)` | Buffer stats. |
| `state: Dictionary` | Free-form per-chunk metadata shared between passes. |
| `column(world_x, world_z)` | Cached `VoxelGenerationColumn` (height, fields, data, state), computed once. |
| `height_at(world_x, world_z)` | Surface height from the cached column (or legacy/world fallback). |
| `place_prefab(prefab, origin, turns, options)` | Places a prefab via the generator's `VoxelPrefabBuffer`; writes only cells belonging to this chunk; registers markers once. Options: `key`, `skip_existing`. |
| `unit2(x,z,salt)`, `unit3(x,y,z,salt)` | Deterministic uniform hashes in `[0,1]`. |
| `value_noise2`, `fbm2`, `value_noise3`, `fbm3` | Deterministic value noise/FBM on world coordinates + salt. |
| `local_to_world(lx,ly,lz)`, `is_inside`, `index`, `cell_count` | Coordinate helpers. |

**Cross-chunk rule:** passes must be deterministic functions of world coordinates + seed so
structures spanning chunk borders match on both sides. Use `context.column(x, z)`,
world coordinates with `unit2/unit3/value_noise/fbm`, or iterate anchors on a world grid like
`VoxelPrefabScatterPass`.

## Pass interface

`VoxelGenerationPass` base fields: `pass_name`, `enabled`, `provides_height`,
`provides_columns`. Override `apply(context)` (or `generate(context)` with
`generator.prefer_generate_alias = true`).

- **Preparation**: `prepare_generation(seed)` is called on the main thread before generation;
  built-in passes prewarm noise/data/prefab caches there so worker calls are read-only.
- **Height provider**: `provides_height = true` + `sample_height(world_x, world_z, seed)`.
- **Column provider**: `provides_columns = true` + `populate_column(column, seed)`; the
  generator calls it once when creating a cached column (in pipeline order). Typical uses:
  fill `column.height`, `column.fields`, `column.data` (biome/rule/layer ids). A pass may both
  provide columns and fill chunks (`VoxelDataTerrainPass`, `VoxelNoiseTerrainPass`).
- `describe()` returns debug info (name/class + pass-specific fields).

## Generator API

- `passes: Array[VoxelGenerationPass]`, `add_pass(pass, at = -1)`, `add_callable(name, fn, at)`,
  `remove_pass(pass_or_name)`, `move_pass(from, to)`, `clear_passes()`, `get_pass(name)`,
  `get_pass_index(pass_or_name)`, `has_pass`, `count_passes`, `get_pass_names`,
  `set_pass_enabled(name, enabled)`.
- **Threading**: `worker_threads` (1 = synchronous main thread, >1 = native
  `WorkerThreadPool` parallel chunk generation with main-thread delivery).
- **Columns**: `get_column(world_x, world_z, seed = NO_SEED)`, `sample_height(world_x, world_z)`,
  `column_cache_limit`, `clear_column_cache()`, `column_stats()`.
- **Prefabs**: `prefab_buffer`, `clear_prefab_buffer()`, `stamp_prefab(context, ...)`,
  `get_generated_markers(tag = "")`, `clear_generated_markers()`; signal
  `prefab_markers_generated(markers)`.
- `generate_chunk(coord)` returns `{coord, size, seed, ids, orientations, hash, voxel_count,
  pass_timings, pass_count, generation_ms}` without needing an attached world (uses the
  generator's `chunk_size` / `seed` when no world is attached; worlds' values when attached).
  `last_stats` carries `prefab_stats` and `column_stats`.
- `generate_chunk_with_context(coord)` returns a fresh context (tests/tools).
- `attach(world)` / `detach()` / `is_attached()`; signals `chunk_generated(coord)`,
  `passes_changed`, `prefab_markers_generated`; `generated_chunks`, `last_stats`,
  `total_generation_ms`.
- `describe()` returns pass names/classes + prefab buffer/column/marker stats for debug UIs.

## Built-in passes

| Class / name | What it does | Key parameters |
| --- | --- | --- |
| `VoxelDataTerrainPass` (`data_terrain`) | Data-only terrain pass driven by `VoxelGenerationData`: column fields, height, flat regions, rule-selected surface/subsurface/fill layers, voxel-name resolution. Populates cached columns and fills chunks. | `generation_data`, `data_path`, `data`, `pack`, `voxel_map`, `min_y` |
| `VoxelNoiseTerrainPass` (`height`) | Code-configured 2D noise terrain (Perlin by default) with layers + flat regions; publishes height/layers through the column cache. | `noise_type`, `seed_salt`, `frequency`, `octaves`, `gain`, `lacunarity`, `base_height`, `amplitude`, `min_height`, `max_height`, `surface_id`, `subsurface_id`, `fill_id`, `subsurface_depth`, `flat_regions` |
| `VoxelBaseTerrainPass` (`base_terrain`) | Legacy native C++ terrain profile (`world.generate_chunk_volume`: noise octaves, layers, trees, plateau). | — (uses world seed/profile/chunk size) |
| `VoxelEmptyChunkPass` (`empty_chunk`) | Resets ids/orientations to air for fully custom worlds. | — |
| `VoxelCavesPass` (`caves`) | Carves deterministic 3D FBM caves below the local surface, keeping `surface_margin` top layers intact. | `threshold`, `frequency`, `min_y`, `max_y`, `surface_margin`, `octaves`, `gain`, `seed_salt`, `carve_ids` |
| `VoxelOreVeinsPass` (`ore_veins`) | Replaces host voxels with ore where a 3D noise field exceeds threshold in a Y range. | `threshold`, `frequency`, `min_y`, `max_y`, `octaves`, `seed_salt`, `with_id`, `replace_ids` |
| `VoxelReplacePass` (`replace`) | Generic id replacement/surface patch over a Y range, optionally on a deterministic fraction (`chance`). | `from_ids`, `to_id`, `min_y`, `max_y`, `chance`, `seed_salt`, `output_turns`, `output_flip` |
| `VoxelPrefabPlacementPass` (`prefab_placement`) | Places an explicit ordered list of data-only prefabs at fixed origins/turns (or `snap_to_surface`). Prefabs can be larger than a chunk; markers are registered once. | `prefab_dir`, `placements` (`prefab_id`/`prefab_data`/`prefab_dir`, `origin`, `turns`, `snap_to_surface`, `surface_offset`, `skip_existing`) |
| `VoxelPrefabScatterPass` (`prefab_scatter`) | Scatters a single prefab or weighted `prefab_variants` on a world grid, with column filters (biome, surface, height, slope), exclusion zones, jitter and per-column memoized decisions. | `prefab_id`/`prefab_data`/`prefab_variants`/`prefab_dir`, `region_min`/`region_max`, `exclusion_regions`, `biome_ids`, `surface_ids`, `min_height`/`max_height`, `max_slope`, `jitter`, `spacing`, `chance`, `fixed_y` (`-1` = height surface + `surface_offset`), `base_turns`, `random_turns`, `skip_existing`, `seed_salt` |

### Prefab placement details

`VoxelPrefabPlacementPass.placements` is an ordered list; each entry resolves its prefab
(`prefab_data` inline, otherwise `prefab_id` loaded from `prefab_dir`), computes the origin
(with `snap_to_surface` → `height_at(x,z) + 1 + surface_offset`), and calls
`context.place_prefab(data, origin, turns, ...)`. Placements are evaluated for every chunk in
the same order, so overlapping structures always resolve deterministically.

### Prefab scatter details

- Anchors lie on the lattice `(gx * spacing, gz * spacing)`, filtered by
  `region_min <= anchor <= region_max`, skipped by `exclusion_regions` (`Rect2i` end-exclusive
  or `{min_x,max_x,min_z,max_z}` inclusive dictionaries), and evaluated through the cached
  column at `(anchor.x, anchor.z)`.
- **Per-column decision**: anchor validity, chance, weighted variant choice, turns and jitter
  are computed once and stored in `column.state` under a configuration-aware key. Every chunk
  covering that anchor reuses the same decision (no repeated hashing/field work).
- **Filters**: `biome_ids` matches `column.biome_id()` (from data rules or custom column
  passes); `surface_ids` matches `column.surface_id()`; `min_height`/`max_height` compare
  `column.height`; `max_slope` rejects anchors whose neighbouring column heights vary more
  than the threshold (per cell, `< 0` disables).
- **Variants**: `prefab_variants = [{prefab_id|prefab_data, prefab_dir?, weight?}]` picks one
  prefab per anchor from deterministic weighted hashing; the reach used for chunk coverage is
  the maximum over all variants.
- **Jitter**: deterministic horizontal offset in `[-jitter, jitter]` cells; origin height is
  sampled at the jittered column.
- With `fixed_y < 0`, origin Y is `context.height_at(px, pz) + 1 + surface_offset`; with
  `fixed_y >= 0` it is used directly.
- Each placement is registered in `VoxelPrefabBuffer` and its markers in the generator's
  marker registry (once per placement key).

### Generated markers

`PrefabRuntime.build_prefab()` already returns world-space markers (`id`, `tag`, `text`,
`position`, `cell`, ...). When a prefab is placed through `context.place_prefab()`:

- the buffer keeps the markers with the placement (`get_placement_markers(key)`);
- the generator records them once per new placement (`get_generated_markers(tag = "")`), adds
  a `placement_key`, and emits `prefab_markers_generated(markers)`;
- `clear_generated_markers()` drops the registry (called on `attach`).

Markers stay **server-side** with the prefabs: the server/game layer uses them to spawn
entities, chests, portals, NPCs or points of interest without parsing prefab JSON itself.

## Prefab buffer — prefabs larger than a chunk

`VoxelPrefabBuffer` is the generic bridge between a prefab and chunked generation. It is
shared by every pass of a `VoxelGenerator` (`generator.prefab_buffer`), configured to the
world's chunk size, and cleared when the generator is attached or the chunk size changes.

- `place(prefab, origin, turns, {key})` expands the prefab **once** with
  `PrefabRuntime.build_prefab` and records the placement (`key` can be supplied by the pass;
  otherwise prefab hash + origin + turns identify it). Repeated calls for the same anchor/key
  reuse the cached placement.
- **Chunk buckets**: each placement's edits are grouped by the chunk they belong to. For a
  normal placement, all overlapping buckets are built once. `apply_chunk(context, key, coord,
  {skip_existing})` writes only the bucket of the current chunk.
- **Spill / too large**: a placement touching more than `spill_chunk_threshold` chunks
  (default 64) or containing more than `spill_block_threshold` blocks (default 16384) is
  flagged `spilled`: its buckets are **not** prebuilt. They are built on demand for each
  requested chunk (`lazy_bucket_builds`) and stored in the same cache.
- **Bounded memory**: `max_cached_buckets` (FIFO eviction of oldest buckets) and
  `max_placements` (FIFO eviction of oldest placements + their buckets) bound the buffer. An
  evicted bucket is recomputed deterministically from the stored placement edits the next time
  that chunk is requested; an evicted placement is re-registered on the next pass call.
  Empty chunks (conservative scatter reach) are not cached.
- `stats()` reports `placements`, `cached_buckets`, `cached_cells`,
  `multi_chunk_placements`, `overflow_chunks`, `spilled_placements`, `registered_placements`,
  `bucket_hits`, `bucket_misses`, `lazy_bucket_builds`, `cache_evictions`,
  `placement_evictions`, `cells_written`; `get_placement(key)` / `get_placement_markers(key)`
  inspect a resident placement.

## Distribution: player pack vs server-only `mods/`

- **Pack** (`starter_pack/` seeded to `user://pack`): data-only content distributed to players
  and hashed into the multiplayer handshake/saves — shapes, voxels, parts, models,
  animations, visual entities, client-visible custom content.
- **`mods/`** (repository `mods/`, e.g. `mods/<game>/prefabs/` and
  `mods/<game>/generation/`): **server-only** resources loaded only by the authoritative
  host/dedicated process — prefabs, generation data profiles, server gameplay data. They are
  **not** included in the pack hash and never need to be propagated to clients. The example
  loads `mods/mini_minecraft/prefabs/*.json` and
  `mods/mini_minecraft/generation/mini_meadow.json`.

## Demo pipeline (`examples/mini_minecraft/mini_world_generator.gd`)

`MiniVoxelWorldGenerator` extends the **native C++ `VoxelNativeGenerator`** and only registers
data from the server-only `mods/` folder:

1. `height` — native data pass reading `mods/mini_minecraft/generation/mini_meadow.json`
   (noise height field, seed salt 101, frequency 0.011, 3 octaves, base 8, amplitude 6,
   Y 3..22; grass/dirt/stone rule; flat spawn plateau `x[-18..20], z[-22..36], top 10,
   blend 8`). Voxel names resolve via the current content pack.
2. `spawn_prefabs` — native placement pass with `spawn_room.json` (with a `spawn` marker) and
   `physics_course.json`, both at world origin.
3. `trees` — native scatter pass with `tree_oak.json` (spacing 9, chance 0.55, salt 1101),
   height surface placement, spawn clearing excluded.
4. `rocks` — native scatter pass with `rock.json` (spacing 11, chance 0.32, salt 2202), same
   exclusion.

`predefined_room.gd` / `physics_course.gd` are thin helpers around those JSON prefabs
(layout constants, required chunks, direct apply for tests/tools). Spawn room/course, trees and
rocks are baked into chunks; the save journal contains only player edits. The `spawn` marker is
available through `generator.get_generated_markers("spawn")`.

## Negative-Y chunks

`VoxelWorld` streams and meshes chunks with negative Y coordinates like any other chunk
(`_recompute_streaming` no longer skips `world_y < 0`). Generator contexts, prefab buckets,
edits/journal and saves use floor-division chunk coordinates and work with negative Y.
`VoxelDataTerrainPass` fills from its `min_y` (JSON or pass property) up to the column height,
so negative terrain layers can be generated by data profiles; `VoxelNoiseTerrainPass` still
fills from Y=0 unless a custom column pass writes below.

## Translucent voxels (water, glass)

Voxel definitions accept `"translucent": true` (pack voxel JSON; `VoxelDefinition.translucent`
in C++/GDScript). The mesher emits translucent cells into a separate `MeshArrays.translucent_vertices`
surface and `VoxelWorld` renders it with a translucent material (`TRANSPARENCY_ALPHA`,
double-sided). Occlusion rules:

- translucent neighbours (glass/water) do **not** hide opaque faces behind them;
- opaque neighbours still hide/clip touching translucent faces;
- adjacent translucent cells (same layer) cull their shared face like opaque cells.

See [VOXELS_AND_MODELS.md](VOXELS_AND_MODELS.md#2b-translucent-voxels-water-glass).

## Tests and limitations

`tests/generator_test.gd` (104 checks) covers the GDScript pass pipeline (context
buffers/hashes/noise, pass ordering/management/callables/alias, native base fidelity,
caves/ores/replace, prefab scatter/buffer buckets/spill/eviction, column cache,
`VoxelGenerationData` validation/rules/file loading, `VoxelDataTerrainPass`, scatter
filters/variants/jitter/markers, negative-Y generation/streaming, `WorkerThreadPool` threaded
generation, demo pipeline) **and the native C++ `VoxelNativeGenerator`** (data profiles,
columns/cache eviction, native placement/scatter + prefab buffer + markers, filters,
negative-Y, native caves/ores/replace, deterministic sync/async output, demo pipeline).

Current limits: the native C++ engine covers data/empty/caves/ores/replace/prefab passes and
native threaded execution; custom passes with arbitrary game logic use the GDScript
`VoxelGenerator` pipeline (prepared on the main thread, shared caches mutex-protected). A
public C++ extension ABI for third-party native pass classes and generator descriptors in
saves are future work: reload saved worlds with the same pipeline/config and `mods/` generation
data.
