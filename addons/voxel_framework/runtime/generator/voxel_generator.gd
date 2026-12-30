class_name VoxelGenerator
extends RefCounted
## Ordered, extensible chunk generator built from `VoxelGenerationPass` objects. Attach it to
## a `VoxelWorld` with `attach(world)`: the world switches to the remote-source mode (no native
## generation jobs), emits `chunk_requested(coord)` when a chunk enters any observer's stream,
## and the generator runs all passes and supplies the finished volume (`supply_chunk_volume`).
## On a dedicated/host server the generator therefore produces authoritative chunks; clients
## never run it (they receive chunks from the server). `BaseTerrainPass` reuses the native C++
## terrain profile as the base layer, then custom passes (caves, ores, prefabs, biomes...) add
## complexity on top.

signal chunk_generated(coord: Vector3i)
signal passes_changed
## Emitted once per newly registered prefab placement that carries markers (server-side
## marker registry: spawns, chests, NPC points, portals, ...).
signal prefab_markers_generated(markers: Array)

var passes: Array[VoxelGenerationPass] = []
var world: VoxelWorld
var chunk_size: int = 16
var seed: int = 1337
## When true, a pass may implement `generate(context)` instead of `apply(context)`.
var prefer_generate_alias: bool = false
var generated_chunks: int = 0
var last_stats: Dictionary = {}
var total_generation_ms: float = 0.0
## Shared prefab placement cache: passes call `context.place_prefab()`; placements larger
## than a chunk are split into chunk buckets and very large ones are spilled/lazy-cached.
var prefab_buffer: VoxelPrefabBuffer = VoxelPrefabBuffer.new()
## Maximum number of cached world columns (FIFO eviction; recomputed deterministically).
var column_cache_limit: int = 32768

var _attached: bool = false
var _columns: Dictionary = {}
var _column_order: Array = []
var _column_seed: int = -2147483648
var _column_cache_hits: int = 0
var _column_cache_misses: int = 0
var _generated_markers: Array = []
var _marker_keys: Dictionary = {}


func add_pass(generation_pass: VoxelGenerationPass, at: int = -1) -> VoxelGenerationPass:
	if generation_pass == null:
		return null
	if at < 0 or at >= passes.size():
		passes.append(generation_pass)
	else:
		passes.insert(at, generation_pass)
	clear_column_cache()
	passes_changed.emit()
	return generation_pass


func add_callable(pass_name: String, callable: Callable, at: int = -1) -> VoxelCallablePass:
	var generation_pass := VoxelCallablePass.new(pass_name, callable)
	add_pass(generation_pass, at)
	return generation_pass


func remove_pass(pass_or_name) -> bool:
	var index := get_pass_index(pass_or_name)
	if index < 0:
		return false
	passes.remove_at(index)
	clear_column_cache()
	passes_changed.emit()
	return true


func get_pass_index(pass_or_name) -> int:
	if pass_or_name is VoxelGenerationPass:
		return passes.find(pass_or_name)
	if pass_or_name is String:
		for i in passes.size():
			if passes[i].pass_name == str(pass_or_name):
				return i
	return -1


func get_pass(pass_name: String) -> VoxelGenerationPass:
	var index := get_pass_index(pass_name)
	return passes[index] if index >= 0 else null


func has_pass(pass_or_name) -> bool:
	return get_pass_index(pass_or_name) >= 0


func move_pass(from: int, to: int) -> bool:
	if from < 0 or from >= passes.size() or to < 0 or to >= passes.size():
		return false
	var generation_pass := passes[from]
	passes.remove_at(from)
	passes.insert(to, generation_pass)
	clear_column_cache()
	passes_changed.emit()
	return true


func clear_passes() -> void:
	passes.clear()
	clear_column_cache()
	passes_changed.emit()


func clear_prefab_buffer() -> void:
	prefab_buffer.clear()


## Clears cached columns (height, fields, biome/rule data, pass decisions). Call this after
## mutating pass parameters on a live generator; attached/seed changes clear it automatically.
func clear_column_cache() -> void:
	_columns.clear()
	_column_order.clear()
	_column_seed = -2147483648
	_column_cache_hits = 0
	_column_cache_misses = 0


func clear_generated_markers() -> void:
	_generated_markers.clear()
	_marker_keys.clear()


func column_stats() -> Dictionary:
	return {
		"cached_columns": _columns.size(),
		"column_cache_hits": _column_cache_hits,
		"column_cache_misses": _column_cache_misses,
		"column_cache_limit": column_cache_limit,
	}


func _ensure_column_seed() -> void:
	var effective_seed := _effective_seed()
	if effective_seed != _column_seed:
		_column_seed = effective_seed
		_columns.clear()
		_column_order.clear()


## Returns the cached column for a world (x, z), computing it once on first access. Enabled
## passes with `provides_columns` populate it in pipeline order; if no pass set a height, the
## last `provides_height` pass (or the world native terrain profile) provides the fallback.
func get_column(world_x: int, world_z: int) -> VoxelGenerationColumn:
	_ensure_column_seed()
	var key := Vector2i(world_x, world_z)
	if _columns.has(key):
		_column_cache_hits += 1
		return _columns[key]
	_column_cache_misses += 1
	var column := VoxelGenerationColumn.new(world_x, world_z, _column_seed)
	for generation_pass in passes:
		if generation_pass == null or not generation_pass.enabled or not generation_pass.provides_columns:
			continue
		generation_pass.populate_column(column, _column_seed)
	if not column.has_height:
		column.height = _sample_height_legacy(world_x, world_z, _column_seed)
		column.has_height = true
	_columns[key] = column
	_column_order.append(key)
	while _columns.size() > maxi(1, column_cache_limit) and not _column_order.is_empty():
		var oldest = _column_order.pop_front()
		_columns.erase(oldest)
	return column


func count_passes() -> int:
	return passes.size()


func _sample_height_legacy(world_x: int, world_z: int, effective_seed: int) -> int:
	for i in range(passes.size() - 1, -1, -1):
		var generation_pass := passes[i]
		if generation_pass != null and generation_pass.enabled and generation_pass.provides_height:
			return generation_pass.sample_height(world_x, world_z, effective_seed)
	if world != null:
		return world.get_terrain_height_at(world_x, world_z)
	return 0


## Highest terrain surface from the cached column (computed once per column, shared by all
## passes/chunks), with legacy `sample_height` pass / native world fallback.
func sample_height(world_x: int, world_z: int) -> int:
	return get_column(world_x, world_z).height


## Registers a prefab placement in the shared buffer and applies its bucket for `context`'s
## chunk. Passes normally call `context.place_prefab(...)` instead.
func stamp_prefab(context: VoxelGenerationContext, prefab: Dictionary, origin: Vector3i = Vector3i.ZERO, turns: int = 0, options: Dictionary = {}) -> int:
	if context == null or prefab.is_empty():
		return 0
	if prefab_buffer.chunk_size != context.size:
		prefab_buffer.clear()
		prefab_buffer.chunk_size = context.size
	var key := prefab_buffer.place(prefab, origin, turns, options)
	if key == "":
		return 0
	if not _marker_keys.has(key):
		_marker_keys[key] = true
		var markers := prefab_buffer.get_placement_markers(key)
		if not markers.is_empty():
			for marker_variant in markers:
				if marker_variant is Dictionary:
					var marker: Dictionary = (marker_variant as Dictionary).duplicate(true)
					marker["placement_key"] = key
					_generated_markers.append(marker)
			prefab_markers_generated.emit(markers.duplicate(true))
	return prefab_buffer.apply_chunk(context, key, context.coord, options)


## Server-side prefab markers registered by generation (all markers, or only `tag`).
func get_generated_markers(tag: String = "") -> Array:
	if tag == "":
		return _generated_markers.duplicate(true)
	var result: Array = []
	for marker_variant in _generated_markers:
		if marker_variant is Dictionary and str((marker_variant as Dictionary).get("tag", "")) == tag:
			result.append((marker_variant as Dictionary).duplicate(true))
	return result


func get_pass_names() -> Array:
	var names: Array = []
	for generation_pass in passes:
		names.append(generation_pass.pass_name)
	return names


func set_pass_enabled(pass_name: String, enabled: bool) -> bool:
	var generation_pass := get_pass(pass_name)
	if generation_pass == null:
		return false
	generation_pass.enabled = enabled
	clear_column_cache()
	passes_changed.emit()
	return true


func _effective_chunk_size() -> int:
	if world != null:
		return world.get_chunk_size()
	return chunk_size


func _effective_seed() -> int:
	if world != null:
		return world.get_seed()
	return seed


## Runs all enabled passes for `coord` and returns `{size, coord, seed, ids, orientations, hash,
## voxel_count, pass_timings, pass_count}`. Does not require an attached world.
func generate_chunk(coord: Vector3i) -> Dictionary:
	var size := maxi(8, _effective_chunk_size())
	_ensure_column_seed()
	if prefab_buffer.chunk_size != size:
		prefab_buffer.clear()
		prefab_buffer.chunk_size = size
	var context := VoxelGenerationContext.new(coord, size, _effective_seed(), world, self)
	var started := Time.get_ticks_usec()
	var timings: Array = []
	var executed := 0
	for generation_pass in passes:
		if generation_pass == null or not generation_pass.enabled:
			continue
		var pass_start := Time.get_ticks_usec()
		if prefer_generate_alias:
			generation_pass.generate(context)
		else:
			generation_pass.apply(context)
		timings.append({"name": generation_pass.pass_name, "ms": float(Time.get_ticks_usec() - pass_start) / 1000.0})
		executed += 1
	var elapsed_ms := float(Time.get_ticks_usec() - started) / 1000.0
	total_generation_ms += elapsed_ms
	last_stats = {"coord": coord, "size": size, "seed": context.seed, "pass_count": executed, "pass_timings": timings, "generation_ms": elapsed_ms, "prefab_stats": prefab_buffer.stats(), "column_stats": column_stats()}
	var result := {
		"coord": coord,
		"size": Vector3i(size, size, size),
		"seed": context.seed,
		"ids": context.ids,
		"orientations": context.orientations,
		"hash": _volume_hash(context.ids, context.orientations),
		"voxel_count": context.voxel_count(),
		"pass_timings": timings,
		"pass_count": executed,
		"generation_ms": elapsed_ms,
	}
	return result


func generate_chunk_with_context(coord: Vector3i) -> VoxelGenerationContext:
	var size := maxi(8, _effective_chunk_size())
	return VoxelGenerationContext.new(coord, size, _effective_seed(), world, self)


static func _volume_hash(ids: PackedInt32Array, orientations: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(ids.to_byte_array())
	ctx.update(orientations)
	return ctx.finish().hex_encode()


## Hooks the generator to `world`: switches the world to remote-source chunking and answers
## every `chunk_requested(coord)` synchronously with `supply_chunk_volume`.
func attach(p_world: VoxelWorld) -> void:
	if p_world == null:
		return
	if _attached and world != null and world.chunk_requested.is_connected(_on_chunk_requested):
		world.chunk_requested.disconnect(_on_chunk_requested)
	world = p_world
	world.set_remote_source(true)
	prefab_buffer.clear()
	clear_column_cache()
	clear_generated_markers()
	if not world.chunk_requested.is_connected(_on_chunk_requested):
		world.chunk_requested.connect(_on_chunk_requested)
	_attached = true


func detach() -> void:
	if world != null and world.chunk_requested.is_connected(_on_chunk_requested):
		world.chunk_requested.disconnect(_on_chunk_requested)
	_attached = false
	world = null


func is_attached() -> bool:
	return _attached and world != null


func _on_chunk_requested(coord: Vector3i) -> void:
	if world == null or not _attached:
		return
	var packet := generate_chunk(coord)
	if world.supply_chunk_volume(coord, packet.ids, packet.orientations):
		generated_chunks += 1
		chunk_generated.emit(coord)


## Convenience descriptor for debug UI / docs.
func describe() -> Dictionary:
	var pass_descriptions: Array = []
	for generation_pass in passes:
		if generation_pass != null:
			pass_descriptions.append(generation_pass.describe())
	return {"passes": pass_descriptions, "attached": is_attached(), "generated_chunks": generated_chunks, "last_stats": last_stats, "prefab_buffer": prefab_buffer.stats(), "columns": column_stats(), "generated_markers": _generated_markers.size()}
