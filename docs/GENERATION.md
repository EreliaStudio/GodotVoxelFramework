# Pass-based world generation

World generation is **generic infrastructure**: the framework provides interfaces, pipeline
execution, column caching, prefab placement buffering and markers, while **every concrete
generation pass lives in the game layer**. Perlin/noise fields, height profiles, biome/surface
rules, caves, ores, trees/rocks scatter and prefab placement policies are game business logic
and are not implemented in `addons/voxel_framework/`.

The example implementations live in `examples/mini_minecraft/generation/`; Erelia/Vaylora or
another game provide their own passes (C++ native or GDScript) against the same interfaces.

## What the framework provides

- **World streaming/meshing** — `VoxelWorld` (C++): chunk grid (including negative-Y chunks),
  occlusion meshing/remesh workers, collision, DDA raycast, edits and an **external chunk
  source** (`chunk_requested` / `supply_chunk_volume`). It never generates chunks itself (no
  built-in terrain profile/noise/trees/plateau).
- **View range around every player** — multi-observer streaming: the local observer plus one
  observer per networked player (`set_stream_observer`, radius/vertical radius/priority,
  hysteresis, `chunk_requested` / `supply_chunk_volume`). The server streams each player's
  wanted chunks; clients also observe remote players (`VoxelClient.auto_remote_observers`).
- **Generic script pass interface** — `VoxelGenerationPass`:
  `apply(context)`/`generate(context)`, optional `provides_height` + `sample_height`,
  optional **column pass** interface `provides_columns` + `populate_column(column, seed)`,
  `prepare_generation(seed)`, `enabled`, `pass_name`, `describe()`.
- **Generic pipeline engine** — `VoxelGenerator`: ordered passes, `VoxelGenerationContext`
  (working volume, world/local helpers, deterministic hashes/noise, `column()`,
  `height_at()`, `place_prefab()`), bounded per-column cache (`VoxelGenerationColumn`),
  `VoxelPrefabBuffer` (prefabs larger than a chunk split into per-chunk buckets, spill/lazy
  buckets, bounded caches), generated prefab marker registry, `WorkerThreadPool` parallel
  execution (`worker_threads > 1`). It contains **no generation algorithm**.
- **Native C++ pass interface** — header-only contract
  `src/world/voxel_generation_pass.hpp`: `vx::NativeGenerationPass`,
  `vx::NativeGenerationColumn`, `vx::NativeGenerationContext` (pure virtual interfaces, no
  implementation). Native game modules implement passes in C++ against this contract; the
  framework does not compile built-in terrain/noise/cave/prefab passes.

> Boundary rule: if a class decides *what the world looks like* (noise, Perlin, layers,
> biome/surface rules, flat regions, caves, ores, trees, rocks, ruins, prefab selection), it
> belongs to the game layer (usually under `mods/<game>/generation` + game scripts/C++
> modules), never to the addon. The addon only knows about passes, columns, chunks and generic
> prefab placement data.

### Native C++ pass interface (`src/world/voxel_generation_pass.hpp`)

```cpp
namespace vx {
  struct NativeGenerationColumn { int x, z, height; bool has_height; /* opaque fields */ };
  class NativeGenerationContext {
  public:
    virtual godot::Vector3i coord() const noexcept = 0;
    virtual int size() const noexcept = 0;
    virtual int seed() const noexcept = 0;
    virtual godot::Vector3i origin() const noexcept = 0;
    virtual int get_voxel(int lx, int ly, int lz) const noexcept = 0;
    virtual void set_voxel(int lx, int ly, int lz, int id, int turns = 0, bool flip = false) noexcept = 0;
    virtual void fill_box(godot::Vector3i from, godot::Vector3i to, int id, int turns = 0, bool flip = false) noexcept = 0;
    virtual NativeGenerationColumn &column(int world_x, int world_z, int seed) = 0;
    virtual Volume &volume() noexcept = 0;
  };
  class NativeGenerationPass {
  public:
    virtual const char *pass_name() const noexcept { return "pass"; }
    virtual void prepare_generation(int seed) {}
    virtual bool provides_columns() const noexcept { return false; }
    virtual void populate_column(NativeGenerationColumn &column, int seed) {}
    virtual void apply(NativeGenerationContext &context) = 0;
  };
}
```

## Script pass pipeline (`VoxelGenerator`)

A game implements passes as `VoxelGenerationPass` subclasses (or callables) and registers
them; the framework engine runs them in order:

```gdscript
# Game-layer pass (defined by the game, not by the addon)
class_name MyHeightColumnPass
extends VoxelGenerationPass

func _init() -> void:
    pass_name = "my_height"
    provides_height = true
    provides_columns = true

func sample_height(wx: int, wz: int, seed: int) -> int:
    return my_height_function(wx, wz, seed)   # game code

func populate_column(column: VoxelGenerationColumn, seed: int) -> void:
    column.height = sample_height(column.x, column.z, seed)
    column.has_height = true
    column.set_field("biome_temp", my_climate_function(column.x, column.z, seed))

func apply(ctx: VoxelGenerationContext) -> void:
    for lz in range(ctx.size):
        for lx in range(ctx.size):
            var col := ctx.column(ctx.origin.x + lx, ctx.origin.z + lz)
            for ly in range(ctx.size):
                var wy := ctx.origin.y + ly
                if wy >= 0 and wy <= col.height:
                    ctx.set_voxel(lx, ly, lz, my_layer_id(wy, col))

# Framework engine
var generator := VoxelGenerator.new()
generator.add_pass(MyHeightColumnPass.new())
generator.add_pass(MyPrefabPass.new())   # uses ctx.place_prefab() / ctx.column()
generator.worker_threads = 4             # optional WorkerThreadPool execution
generator.attach(world)                  # answers the world's external chunk requests
add_child(world)
```

## How it runs

1. `VoxelWorld` owns streaming (local + networked-player observers, priorities, hysteresis,
   occlusion meshing and remesh workers). It has no built-in generation: it emits
   `chunk_requested(coord)` whenever a wanted chunk needs data. `VoxelGenerator.attach(world)`
   connects the pass pipeline as the handler for those requests.
2. `VoxelGenerator` answers each request: allocates a `VoxelGenerationContext`, runs enabled
   passes in order, hashes the volume and calls
   `world.supply_chunk_volume(coord, ids, orientations)`. The world publishes the volume and
   emits `chunk_loaded`; with `worker_threads > 1` the initial occlusion mesh and greedy
   collision are built asynchronously on the worker pool (synchronously with one worker), then
   `chunk_remeshed` fires when the mesh is installed.
3. Passes read/write **columns** (`context.column(x, z)`): the first query creates a cached
   `VoxelGenerationColumn` by running every enabled pass with `provides_columns` in order;
   all other passes/chunks reuse it.
4. The generator runs on the **authoritative server process** (the game decides whether that
   process is headless, a listen host or a hidden local server);
   clients never execute passes, they receive chunk volumes over ENet. Server-only `mods/`
   prefabs and generation data never need to be sent to players.
5. Player edits use the authoritative journal and replay on top of generated chunks when a
   chunk reloads. Generated terrain/prefabs are not journaled.
6. Prefab placements register their **markers** once in the generator's marker registry for
   the server/game layer (`get_generated_markers(tag)` / `prefab_markers_generated`).

`worker_threads = 1` (default) runs GDScript passes synchronously on the main thread;
`worker_threads > 1` runs chunk jobs on Godot's native `WorkerThreadPool`, up to
`worker_threads` jobs in flight, and supplies finished volumes on the main thread. Passes are
prepared on the main thread through `prepare_generation(seed)`; built-in framework services
(column cache, prefab buffer, marker registry) are mutex-protected. Custom passes used with
`worker_threads > 1` must be thread-safe and use `context.column()/height_at()/place_prefab()`
instead of mutating shared state.

## Columns — the optional per-column pass interface

`VoxelGenerationColumn` is a generic data bag computed once per world column `(x, z)`:

| Member | Purpose |
| --- | --- |
| `x`, `z`, `seed` | World column coordinates + effective seed. |
| `height`, `has_height` | Highest solid cell Y (may be negative). |
| `fields: Dictionary` | Free-form numeric fields set by column passes (game chooses names). |
| `data: Dictionary` | Free-form resolved data (biome id, rule, block ids, ...). |
| `state: Dictionary` | Per-pass memoization (e.g. anchor decisions). |
| `get_field/set_field`, `get_data/set_data`, `summary()` | Helpers. |

A pass opts in with `provides_columns = true` and overrides
`populate_column(column, seed)`. The framework owns the bounded FIFO cache
(`column_cache_limit`, `clear_column_cache()`, `column_stats()`, generator `get_column(wx, wz)`
and context `column(wx, wz)`), so the same column is computed once and reused across chunks
and passes; evicted columns are recomputed deterministically.

`context.height_at(world_x, world_z)` uses the cached column height, populated by column passes
or falling back to the last enabled pass with `provides_height` (0 when no pass provides a
height). A height pass may also be a column pass so heights are cached once per column.

## Generation context API

| Member | Purpose |
| --- | --- |
| `coord`, `size`, `seed`, `origin`, `world`, `generator` | Chunk coordinates, chunk size, effective seed, first world cell. |
| `ids`, `orientations` | Working volume (`size³` cells; orientation `turns 0..3 | flip 4`). |
| `get_voxel/set_voxel`, `get_orientation`, `get_world_voxel/set_world_voxel` | Local/world cell access. |
| `fill_box` / `fill_world_box`, `column_top`, `voxel_count`, `count_id` | Buffer helpers. |
| `column(world_x, world_z)` | Cached `VoxelGenerationColumn` (computed once). |
| `height_at(world_x, world_z)` | Surface height from cached column / height-providing pass (0 without one). |
| `place_prefab(prefab, origin, turns, options)` | Generic prefab placement via `VoxelPrefabBuffer`; writes only this chunk's cells; markers registered once. Options: `key`, `skip_existing`. |
| `unit2/unit3/value_noise2/fbm2/value_noise3/fbm3` | Deterministic hash/noise helpers (math utilities only; not terrain logic). |
| `state: Dictionary` | Per-chunk metadata shared between passes. |

**Cross-chunk rule:** passes must be deterministic functions of world coordinates + seed so
structures spanning chunk borders match. Use `context.column()`, world-space hash/noise or
iterate anchors on a world grid (see the example scatter pass).

## Generator API

- `passes: Array[VoxelGenerationPass]`, `add_pass(pass, at = -1)`, `add_callable(name, fn, at)`,
  `remove_pass`, `move_pass`, `clear_passes`, `get_pass(name)`, `get_pass_index`, `has_pass`,
  `count_passes`, `get_pass_names`, `set_pass_enabled`.
- `worker_threads` (`1` sync main thread, `>1` `WorkerThreadPool` parallel with main-thread
  delivery).
- Columns: `get_column(world_x, world_z, seed = NO_SEED)`, `sample_height`,
  `column_cache_limit`, `clear_column_cache()`, `column_stats()`.
- Prefabs: `prefab_buffer`, `clear_prefab_buffer()`, `stamp_prefab(context, ...)`,
  `get_generated_markers(tag = "")`, `clear_generated_markers()`; signal
  `prefab_markers_generated(markers)`.
- `generate_chunk(coord)` returns `{coord, size, seed, ids, orientations, hash, voxel_count,
  pass_timings, pass_count, generation_ms}` without needing an attached world (uses generator
  `chunk_size`/`seed` or attached world values).
- `generate_chunk_with_context(coord)`, `attach(world)`, `detach()`, `is_attached()`;
  signals `chunk_generated(coord)`, `passes_changed`; `generated_chunks`, `last_stats`,
  `total_generation_ms`, `describe()`.

## Prefab services (generic, no generation policy)

- **`VoxelPrefabBuffer`** (`generator.prefab_buffer`): a pass calls `context.place_prefab()`
  with its own prefab data/origin/turns; `origin` is the target cell for the prefab's
  `anchor` marker when present (otherwise its local block origin). The prefab is
  expanded once and split into per-chunk buckets. Prefabs larger than a chunk are generated across borders seamlessly; very large
  prefabs (`spill_chunk_threshold`/`spill_block_threshold`) spill to lazy buckets; bucket and
  placement caches are bounded (`max_cached_buckets`/`max_placements`) and evicted entries are
  recomputed deterministically. `stats()` reports placements/buckets/overflow/spill/evictions.
- **Markers**: `PrefabRuntime` converts prefab markers to world space; the generator records
  them once per placement (`get_generated_markers(tag)`, `prefab_markers_generated`) with a
  `placement_key`. Markers stay server-side with the prefabs. A marker tagged `anchor` is the
  placement anchor (first one if several): its containing cell is aligned to the placement
  target cell (rotation applied); `PrefabRuntime.build_prefab`,
  `apply_to_world`, `VoxelPrefabBuffer`, `MiniPrefabPlacementPass` and
  `MiniPrefabScatterPass` all use this rule (scatter reach accounts for the anchor offset;
  `options.anchor_tags` / empty array disables or customizes tags).
- **Distribution convention**: player pack (`starter_pack/` → `user://pack`, hashed) vs
  server-only `mods/` (prefabs, generation data, server gameplay data; not hashed, never sent
  to clients).

The framework does **not** ship placement/scatter/filter/variant pass implementations; the
example implements them in `examples/mini_minecraft/generation/mini_prefab_placement_pass.gd`
and `mini_prefab_scatter_pass.gd` using these services.

## Example game passes (`examples/mini_minecraft/generation/`)

These are **game-layer** implementations, not part of the addon:

| Class | Role |
| --- | --- |
| `MiniGenerationData` | Data-only JSON generation profile loader/validator used by the example (fields, height, flat regions, rules; game-specific). |
| `MiniDataTerrainPass` | Column + terrain pass driven by `MiniGenerationData` (the mini game `height` pass: height + climate fields, rules, flat regions). |
| `MiniBiomePass` | Column pass reading the pack's data-only `biome` definitions: selects the closest biome from sampled temperature/humidity fields and writes `biome_id`, `surface_id` (biome `surface_voxel`) and `biome_tree_density`. |
| `MiniNoiseTerrainPass` | Simple code-configured noise height pass example. |
| `MiniEmptyChunkPass` | Air-reset pass example for generators built from scratch. |
| `MiniCavesPass`, `MiniOreVeinsPass`, `MiniReplacePass` | Example cave/ore/replace pass implementations. |
| `MiniPrefabPlacementPass` | Explicit prefab placement pass (uses `context.place_prefab`, snap-to-surface). |
| `MiniPrefabScatterPass` | Grid scatter pass with filters (biome/surface/height/slope), weighted variants, jitter, exclusions, per-column decisions and optional `chance_column_key`/`chance_column_max` scaling (used for biome `tree_density`). |

`MiniVoxelWorldGenerator` (`examples/mini_minecraft/mini_world_generator.gd`) extends the
generic `VoxelGenerator` and only registers those game passes with data from server-only
`mods/`:

1. `height` — `MiniDataTerrainPass` reading `mods/mini_minecraft/generation/mini_meadow.json`
   (data-only profile: height + temperature/humidity noise fields, flat spawn plateau
   `x[-18..20], z[-22..36], top 10, blend 8`).
2. `biomes` — `MiniBiomePass` reading pack `biome` definitions (Studio **Biomes** page) and
   selecting each column's closest biome from climate fields; its `surface_voxel` replaces
   the terrain surface and `tree_density` is exposed to scatter passes.
3. `spawn_prefabs` — `MiniPrefabPlacementPass` inserting the plain prefabs `spawn_room.json`
   (whose `spawn` marker defines player spawn) and `physics_course.json` at world origin.
4. `trees` — `MiniPrefabScatterPass` scattering `tree_oak.json` (spacing 9, chance scaled by
   `biome_tree_density`: `0.9 * tree_density / 64`).
5. `rocks` — `MiniPrefabScatterPass` scattering `rock.json` (spacing 11, chance 0.32).

## Negative-Y chunks and alpha_blend voxels

`VoxelWorld` streams and meshes chunks with negative Y coordinates like any other chunk.
Generator contexts, prefab buckets, edits/journal and saves use floor-division chunk
coordinates; game passes can fill negative layers (for example `MiniDataTerrainPass.min_y` /
profile `min_y`).

Voxel transparency is declared on the **material** (`alpha_mode: "alpha_blend"`): the mesher
emits these cells on flagged translucent surfaces (ordered after opaque/alpha_scissor surfaces
within the chunk's single multi-surface mesh). Alpha-blend neighbours do not hide opaque faces
behind them; opaque neighbours still hide the touching alpha-blend face; adjacent alpha-blend
cells cull shared faces. Collision still comes only from the voxel's optional collision shape.
See [VOXELS_AND_MODELS.md](VOXELS_AND_MODELS.md#2b-chunk-surfaces-and-alpha-blend-voxels).

## Tests and limitations

`tests/generator_test.gd` (101 checks) covers the generic script pass interface and engine
(context buffers/hashes/noise, pass ordering/callables/alias, column cache hits/eviction,
prefab buffer buckets/spill/eviction, generated markers, negative-Y, `WorkerThreadPool`
threaded generation) and exercises the example game passes (`MiniGenerationData`,
`MiniDataTerrainPass`, `MiniBiomePass`, `MiniNoiseTerrainPass`, `MiniCavesPass`,
`MiniOreVeinsPass`, `MiniReplacePass`, `MiniPrefabPlacementPass`, `MiniPrefabScatterPass`)
through the same generic engine and demo pipeline (pack biomes select surfaces and tree
density; editing a biome changes generated output; anchored prefabs resolve their
`anchor` marker cell).

The native C++ contract is header-only (`voxel_generation_pass.hpp`); there is no built-in
native pass implementation in the addon. A public native plugin ABI/loader for third-party C++
passes and generator descriptors in saves are future work.
