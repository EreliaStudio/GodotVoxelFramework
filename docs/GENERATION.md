# Pass-based world generation

World generation is **generic framework infrastructure**; a game only supplies data (prefabs)
and configures a short pass pipeline. The framework owns:

- **World streaming** — `VoxelWorld` (C++): chunk grid, worker generation/meshing, occlusion
  mesher, collision, DDA raycast, edits, remote chunk sink.
- **View range around every player** — multi-observer streaming: the local observer plus one
  observer per networked player (`set_stream_observer`, radius/vertical radius/priority,
  hysteresis, `chunk_requested` / `supply_chunk_volume`). The server streams each player's
  wanted chunks; clients also observe remote players (`VoxelClient.auto_remote_observers`).
- **Pass pipeline** — `VoxelGenerator` runs ordered `VoxelGenerationPass` objects on a shared
  `VoxelGenerationContext` for each requested chunk, then supplies the finished volume to the
  world. Passes are deterministic functions of world coordinates + seed.
- **Generic pass interface** — `VoxelGenerationPass` (`apply`/`generate`, `provides_height`
  + `sample_height`, `describe`, `enabled`, `pass_name`), `VoxelGenerationContext` buffers,
  world/local helpers, hashes/noise, `height_at()` and `place_prefab()`.
- **Prefab buffer** — `VoxelPrefabBuffer`: expanded prefab placements are split into
  per-chunk buckets so a prefab larger than a chunk (or much larger) is written only where
  each generated chunk overlaps it. Very large prefabs are spilled/lazy-cached with bounded
  memory and deterministic recomputation.

The example game (`examples/mini_minecraft/`) therefore only declares Perlin height passes,
the data-only prefabs it ships (spawn room, physics course, tree, rock) and scatter passes.

```gdscript
var world := VoxelWorld.new()
world.set_seed(2026)
world.set_chunk_size(16)
world.set_registry(snapshot["registry"])

var generator := VoxelGenerator.new()
var height := VoxelNoiseTerrainPass.new("height")     # Perlin heights + layers + flat spawn pad
height.noise_type = FastNoiseLite.TYPE_PERLIN
height.base_height = 8.0
height.amplitude = 6.0
height.surface_id = 3; height.subsurface_id = 2; height.fill_id = 1
height.flat_regions = [{"min_x": -18, "max_x": 20, "min_z": -22, "max_z": 36, "top": 10, "blend": 8}]
generator.add_pass(height)

var spawn_prefabs := VoxelPrefabPlacementPass.new("spawn_prefabs")
spawn_prefabs.prefab_dir = "res://examples/mini_minecraft/prefabs"
spawn_prefabs.placements = [
    {"prefab_id": "spawn_room", "origin": Vector3i.ZERO, "turns": 0},
    {"prefab_id": "physics_course", "origin": Vector3i.ZERO, "turns": 0},
]
generator.add_pass(spawn_prefabs)

var trees := VoxelPrefabScatterPass.new("trees")
trees.prefab_id = "tree_oak"; trees.prefab_dir = spawn_prefabs.prefab_dir
trees.spacing = 9; trees.chance = 0.55
trees.exclusion_regions = [{"min_x": -20, "max_x": 22, "min_z": -24, "max_z": 38}]
generator.add_pass(trees)

generator.attach(world)     # world becomes a remote-source sink fed by the generator
add_child(world)            # streaming -> chunk_requested -> passes -> supply_chunk_volume
```

## How it runs

1. `VoxelWorld` still owns streaming (local + networked-player observers, priorities,
   hysteresis, occlusion meshing and remesh workers). `VoxelGenerator.attach(world)` switches
   the world to remote-source mode: the native worker generator does not run; the world emits
   `chunk_requested(coord)` whenever a wanted chunk needs data.
2. `VoxelGenerator` answers synchronously: it allocates a `VoxelGenerationContext`, runs every
   enabled pass in order, hashes the volume and calls
   `world.supply_chunk_volume(coord, ids, orientations)`. The world meshes/collides the chunk
   and emits `chunk_loaded` as usual.
3. The generator runs on the **authoritative server** (dedicated process or listen host);
   clients never execute passes, they receive chunk volumes over ENet.
4. Authored game edits use the normal authoritative journal: player edits replay on top of
   generated chunks whenever a chunk reloads. Prefabs placed by generator passes (spawn room,
   course, trees, rocks) are **generated**, not journaled: saves only store actual player
   edits, and reloading a save regenerates the same prefabs deterministically.

Chunk remesh workers (1–4 threads) remain active for boundary remeshes. GDScript passes run
on the main thread so they can use the full engine API safely; `VoxelBaseTerrainPass`
delegates the native legacy terrain to C++ if a game prefers `world.terrain_profile`.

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
| `state: Dictionary` | Free-form per-chunk metadata shared between passes (biome id, surface height…). |
| `height_at(world_x, world_z)` | Surface height (highest solid cell Y) from the last height-providing pass, or the world native profile fallback. Works without a world for standalone generation. |
| `place_prefab(prefab, origin, turns, options)` | Places a prefab via the generator's `VoxelPrefabBuffer`; writes only cells belonging to this chunk. Options: `key` (cache key), `skip_existing`. Returns cells written. |
| `unit2(x,z,salt)`, `unit3(x,y,z,salt)` | Deterministic uniform hashes in `[0,1]`. |
| `value_noise2`, `fbm2`, `value_noise3`, `fbm3` | Deterministic value noise/FBM on world coordinates + salt. |
| `local_to_world(lx,ly,lz)`, `is_inside`, `index`, `cell_count` | Coordinate helpers. |

**Cross-chunk rule:** passes must be deterministic functions of world coordinates + seed so
structures spanning chunk borders match on both sides. Use world coordinates with
`unit2/unit3/value_noise/fbm`, a height-providing pass (`context.height_at`), or iterate
anchors on a world grid like `VoxelPrefabScatterPass`.

## Pass interface

`VoxelGenerationPass` base fields: `pass_name`, `enabled`, `provides_height`.
Override `apply(context)` (or `generate(context)` with `generator.prefer_generate_alias =
true`). Passes that define terrain height set `provides_height = true` and override
`sample_height(world_x, world_z, p_seed) -> int`; `context.height_at()` and
`generator.sample_height()` then use the last enabled height-providing pass. `describe()`
returns debug info (name/class + pass-specific fields).

## Generator API

- `passes: Array[VoxelGenerationPass]`, `add_pass(pass, at = -1)`, `add_callable(name, fn, at)`,
  `remove_pass(pass_or_name)`, `move_pass(from, to)`, `clear_passes()`, `get_pass(name)`,
  `get_pass_index(pass_or_name)`, `has_pass`, `count_passes`, `get_pass_names`,
  `set_pass_enabled(name, enabled)`.
- `prefab_buffer: VoxelPrefabBuffer`, `clear_prefab_buffer()`, `stamp_prefab(context, ...)`.
- `sample_height(world_x, world_z)` — effective height from the pipeline / world fallback.
- `generate_chunk(coord)` returns `{coord, size, seed, ids, orientations, hash, voxel_count,
  pass_timings, pass_count, generation_ms}` without needing an attached world (uses the
  generator's `chunk_size` / `seed` when no world is attached; worlds' values when attached).
  `last_stats` also carries `prefab_stats`.
- `generate_chunk_with_context(coord)` returns a fresh context (tests/tools).
- `attach(world)` / `detach()` / `is_attached()`; signals `chunk_generated(coord)`,
  `passes_changed`; `generated_chunks`, `last_stats`, `total_generation_ms`.
- `last_stats.pass_timings` lists `{name, ms}` per executed pass; `describe()` returns pass
  names/classes + prefab-buffer stats for debug UIs.

A custom pass:

```gdscript
class_name RoadPass
extends VoxelGenerationPass

func _init() -> void:
    pass_name = "roads"

func apply(ctx: VoxelGenerationContext) -> void:
    for lz in range(ctx.size):
        for lx in range(ctx.size):
            var wx := ctx.origin.x + lx
            var wz := ctx.origin.z + lz
            if absf(float(wz) - 12.0 - sin(float(wx) * 0.05) * 8.0) < 1.5:
                for ly in range(ctx.size):
                    if ctx.get_voxel(lx, ly, lz) == 1:
                        ctx.set_voxel(lx, ly, lz, 2)   # dirt road
```

## Built-in passes

| Class / name | What it does | Key parameters |
| --- | --- | --- |
| `VoxelNoiseTerrainPass` (`height`) | 2D noise terrain (Perlin by default, any `FastNoiseLite` type) filling columns from Y=0 with surface/subsurface/fill layers; optional flattened rectangles with smooth blend; exposes the height field to later passes. | `noise_type`, `seed_salt`, `frequency`, `octaves`, `gain`, `lacunarity`, `base_height`, `amplitude`, `min_height`, `max_height`, `surface_id`, `subsurface_id`, `fill_id`, `subsurface_depth`, `flat_regions` |
| `VoxelBaseTerrainPass` (`base_terrain`) | Legacy native C++ terrain profile (`world.generate_chunk_volume`: noise octaves, layers, trees, plateau). | — (uses world seed/profile/chunk size) |
| `VoxelEmptyChunkPass` (`empty_chunk`) | Resets ids/orientations to air for fully custom worlds. | — |
| `VoxelCavesPass` (`caves`) | Carves deterministic 3D FBM caves below the local surface, keeping `surface_margin` top layers intact. | `threshold`, `frequency`, `min_y`, `max_y`, `surface_margin`, `octaves`, `gain`, `seed_salt`, `carve_ids` |
| `VoxelOreVeinsPass` (`ore_veins`) | Replaces host voxels with ore where a 3D noise field exceeds threshold in a Y range. | `threshold`, `frequency`, `min_y`, `max_y`, `octaves`, `seed_salt`, `with_id`, `replace_ids` |
| `VoxelReplacePass` (`replace`) | Generic id replacement/surface patch over a Y range, optionally on a deterministic fraction (`chance`). | `from_ids`, `to_id`, `min_y`, `max_y`, `chance`, `seed_salt`, `output_turns`, `output_flip` |
| `VoxelPrefabPlacementPass` (`prefab_placement`) | Places an explicit list of data-only prefabs (blocks + markers) at fixed origins/turns, with optional `snap_to_surface` (uses `context.height_at`). Prefabs can be larger than a chunk. | `prefab_dir`, `placements` (`prefab_id`/`prefab_data`/`prefab_dir`, `origin`, `turns`, `snap_to_surface`, `surface_offset`, `skip_existing`) |
| `VoxelPrefabScatterPass` (`prefab_scatter`) | Scatters a data-only prefab on a world-aligned grid (unbounded by default or limited by `region_min`/`region_max`), with exclusion zones, on the height-provider surface, seam-free across chunk borders. | `prefab_id`/`prefab_data`/`prefab_dir`, `region_min`/`region_max`, `exclusion_regions`, `spacing`, `chance`, `fixed_y` (`-1` = height surface + `surface_offset`), `surface_offset`, `base_turns`, `random_turns`, `skip_existing`, `seed_salt` |

`VoxelWorld.generate_chunk_volume(coord)` exposes the native base volume
(`{size, ids, orientations, hash, voxel_count}`) for tools/tests/custom passes.
`debug_generate_chunk(coord)` returns the native hash/count summary. Generator packets use
their own deterministic 64-hex SHA-256 (`hash`), while native volumes use the framework's
16-hex FNV hash; compare volumes by ids/orientations across the two APIs.

### Height pass details

`VoxelNoiseTerrainPass` samples `FastNoiseLite.get_noise_2d(world_x, world_z)` with
`seed = world_seed + seed_salt`, then:
`height = clamp(round(base_height + noise * amplitude), min_height, max_height)`.
`flat_regions` entries `{min_x, max_x, min_z, max_z, top, blend?}` replace the height inside
the rectangle with `top`; outside, a blend distance (cells) smoothly interpolates back to the
noise height. `sample_height(wx, wz, seed)` uses the same formula, so any chunk or later pass
can query the exact terrain surface. Layers: `wy == height` → `surface_id`, next
`subsurface_depth` cells → `subsurface_id`, below → `fill_id`.

### Prefab placement details

`VoxelPrefabPlacementPass.placements` is an ordered list; each entry resolves its prefab
(`prefab_data` inline, otherwise `prefab_id` loaded from `prefab_dir`), computes the origin
(with `snap_to_surface` → `height_at(x,z) + 1 + surface_offset`), and calls
`context.place_prefab(data, origin, turns, ...)`. Placements are evaluated for every chunk in
the same order, so overlapping structures always resolve deterministically. Markers stay in
the prefab JSON for gameplay/tools (`PrefabRuntime.build_prefab(data, origin, turns).markers`).

### Prefab scatter details

- Anchors lie on the lattice `(gx * spacing, gz * spacing)`, filtered by
  `region_min <= anchor <= region_max`, skipped by `exclusion_regions` (`Rect2i` end-exclusive
  or `{min_x,max_x,min_z,max_z}` inclusive dictionaries), and chosen by deterministic
  `chance`/turn hashes (world seed + grid index + `seed_salt`).
- The pass computes the prefab's rotated horizontal reach and, for every chunk, evaluates
  every anchor whose bounds could intersect it. Blocks crossing a chunk boundary are therefore
  generated identically by both chunks.
- With `fixed_y < 0`, origin Y is `context.height_at(ax, az) + 1 + surface_offset` (first air
  cell above the surface); with `fixed_y >= 0` it is used directly.

## Prefab buffer — prefabs larger than a chunk

`VoxelPrefabBuffer` is the generic bridge between a prefab and chunked generation. It is
shared by every pass of a `VoxelGenerator` (`generator.prefab_buffer`), configured to the
world's chunk size, and cleared when the generator is attached or the chunk size changes.

- `place(prefab, origin, turns, {key})` expands the prefab **once** with
  `PrefabRuntime.build_prefab` and records the placement (`key` can be supplied by the pass;
  otherwise prefab hash + origin + turns identify it). Repeated calls for the same anchor/key
  reuse the cached placement.
- **Chunk buckets**: each placement's edits are grouped by the chunk they belong to. For a
  normal placement, all overlapping buckets are built once (a room spanning 12 chunks gets 12
  buckets). `apply_chunk(context, key, coord, {skip_existing})` writes only the bucket of the
  current chunk — a chunk generated later or earlier always receives exactly its overlapping
  cells, with the prefab's composed `turns`/`flip`.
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
  `multi_chunk_placements`, `overflow_chunks` (extra chunks beyond the first per multi-chunk
  placement), `spilled_placements`, `registered_placements`, `bucket_hits`, `bucket_misses`,
  `lazy_bucket_builds`, `cache_evictions`, `placement_evictions`, `cells_written`.
- The buffer is a cache only: output always equals `build_prefab(prefab, origin, turns)`
  clipped to the chunk, independent of chunk generation order.

## Demo pipeline (`examples/mini_minecraft/mini_world_generator.gd`)

`MiniVoxelWorldGenerator` is only configuration + data; it uses the generic passes above:

1. `height` — `VoxelNoiseTerrainPass` with Perlin noise (seed salt `101`, frequency `0.011`,
   3 octaves, base `8`, amplitude `6`, Y `3..22`), layers grass/dirt/stone (depth 2), and a
   flat spawn plateau (`x[-18..20], z[-22..36], top 10, blend 8`).
2. `spawn_prefabs` — `VoxelPrefabPlacementPass` loading `examples/mini_minecraft/prefabs/`:
   `spawn_room.json` (spawn room + markers `spawn`) and `physics_course.json` (collision /
   movement course), both at world origin around the spawn plateau.
3. `trees` — `VoxelPrefabScatterPass` scattering the data-only `tree_oak.json` prefab
   (spacing 9, chance 0.55, salt 1101), height surface placement, excluding the spawn clearing.
4. `rocks` — `VoxelPrefabScatterPass` scattering the data-only `rock.json` prefab
   (spacing 11, chance 0.32, salt 2202), same exclusion.

`predefined_room.gd` / `physics_course.gd` are thin helpers around those JSON prefabs
(layout constants, required chunks, direct apply for tests/tools). The server no longer applies
room/course edits: they are baked into chunks by `spawn_prefabs`, so the save journal contains
only player edits.

## Tests and limitations

`tests/generator_test.gd` (69 checks) covers context buffers/hashes/noise, pass ordering and
management, callable/alias passes, native base fidelity, caves/ores/replace passes, cross-chunk
prefab scatter, the prefab buffer (multi-chunk buckets, cache hits, `skip_existing`, spill/lazy
buckets, eviction boundaries, placement eviction), `VoxelPrefabPlacementPass`, the Perlin
`VoxelNoiseTerrainPass` (layers, flat regions, seam consistency, height provider), scatter on
the height provider + exclusion zones, attached world streaming, edit compatibility and the
demo pipeline (prefab room/course in spawn chunks, prefab trees/rocks outside spawn, buffer
stats).

Current limits: passes execute synchronously on the main thread in GDScript (a 16³ chunk with
the height pass + prefabs runs in a few ms); a native C++ pass ABI and off-thread GDScript
passes are future work. Generator descriptors are not yet serialized into saves: reload saved
worlds with the same generator/pipeline code (the example rebuilds `MiniVoxelWorldGenerator`
deterministically in every server process).
