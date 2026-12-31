class_name MiniPrefabScatterPass
extends VoxelGenerationPass
## Scatters data-only prefabs (loaded by id via `PrefabRuntime` / `PrefabStore`, or supplied
## inline through `prefab_data`) on a deterministic world-aligned grid. Anchors, turn, variant
## and chance only depend on world coordinates + seed, and every chunk evaluates all anchors
## whose rotated prefab bounds can intersect it, so blocks that cross chunk borders are
## generated identically by neighbouring chunks (no missing half-structures). Placements go
## through the generator's `VoxelPrefabBuffer`, so large prefabs are split into per-chunk
## buckets once; a placement's markers are registered once by the generator.
##
## Column data (height, fields, biome/rule ids) is computed once per column through
## `context.column(ax, az)`; per-anchor decisions (chance, variant, turns, jitter) are memoized
## in the cached column's `state` and reused by every chunk covering that anchor.
##
## `region_min` / `region_max` (world X/Z cells, inclusive) restrict scatter; by default the
## scatter is unbounded. `exclusion_regions` removes rectangular X/Z zones (Rect2i or
## `{min_x, max_x, min_z, max_z}` dictionaries, inclusive). With `fixed_y < 0` the prefab
## origin is placed on the surface from earlier column/height passes
## (`context.height_at(px, pz) + 1 + surface_offset`), otherwise at `fixed_y`.
##
## Filters: `biome_ids` (column biome id), `surface_ids` (resolved column surface voxel id),
## `min_height` / `max_height`, `max_slope` (height variation per cell, <0 disables),
## `prefab_variants` (weighted pool: `{prefab_id|prefab_data, prefab_dir?, weight?}`) and
## `jitter` (deterministic horizontal anchor offset in cells). `chance_column_key` /
## `chance_column_max` optionally scale `chance` by a per-column numeric value from
## `column.data` (for example `"biome_tree_density"` with max `64`).

var prefab_id: String = ""
var prefab_data: Dictionary = {}
var prefab_dir: String = PrefabStore.DEFAULT_DIR
## Optional weighted variants; when non-empty, overrides the single prefab above.
var prefab_variants: Array = []
var region_min: Vector2i = Vector2i(-1000000, -1000000)
var region_max: Vector2i = Vector2i(1000000, 1000000)
## Rectangular X/Z zones where nothing is scattered: Rect2i (end exclusive) or
## `{min_x, max_x, min_z, max_z}` dictionaries (inclusive).
var exclusion_regions: Array = []
## Column filters (empty/unbounded = no filter).
var biome_ids: Array = []
var surface_ids: Array[int] = []
var min_height: int = -2147483647
var max_height: int = 2147483647
## Maximum absolute height difference between neighbouring columns; < 0 disables.
var max_slope: float = -1.0
var spacing: int = 10
var chance: float = 0.5
## Optional numeric key in `column.data` scaling `chance` (0..chance_column_max).
var chance_column_key: String = ""
var chance_column_max: float = 1.0
var fixed_y: int = -1
var surface_offset: int = 0
var base_turns: int = 0
var random_turns: bool = true
var skip_existing: bool = false
var seed_salt: int = 4242
## Deterministic horizontal offset in [-jitter, jitter] cells.
var jitter: int = 0

var _resolved_variants: Array = []
var _variants_signature: String = ""
var _reach: int = 0


func _init(p_name: String = "prefab_scatter") -> void:
	pass_name = p_name


static func _data_for_item(item: Dictionary, default_dir: String) -> Dictionary:
	if item.get("prefab_data") is Dictionary and not (item["prefab_data"] as Dictionary).is_empty():
		return item["prefab_data"]
	var item_id := str(item.get("prefab_id", item.get("id", "")))
	if item_id == "":
		return {}
	var dir := str(item.get("prefab_dir", default_dir))
	var loaded := PrefabRuntime.load_prefab(item_id, dir)
	if bool(loaded.get("ok", false)):
		return loaded.get("data", {})
	return {}


func _load_variants() -> Array:
	var signature := "single:%s:%d:%s" % [prefab_id, prefab_data.hash(), prefab_dir]
	if not prefab_variants.is_empty():
		signature = "variants:%d:%s" % [prefab_variants.hash(), prefab_dir]
	if signature == _variants_signature:
		return _resolved_variants
	_variants_signature = signature
	_resolved_variants = []
	_reach = 0
	if not prefab_variants.is_empty():
		for variant in prefab_variants:
			if not (variant is Dictionary):
				continue
			var item: Dictionary = variant
			var data := _data_for_item(item, prefab_dir)
			if data.is_empty():
				continue
			var weight := maxf(0.0001, float(item.get("weight", 1.0)))
			var reach := _compute_reach(data)
			_resolved_variants.append({"data": data, "weight": weight, "reach": reach})
			_reach = maxi(_reach, reach)
	else:
		var data := _data_for_item({"prefab_id": prefab_id, "prefab_data": prefab_data}, prefab_dir)
		if not data.is_empty():
			_reach = _compute_reach(data)
			_resolved_variants.append({"data": data, "weight": 1.0, "reach": _reach})
	return _resolved_variants


func _load_data() -> Dictionary:
	var variants := _load_variants()
	if variants.is_empty():
		return {}
	return variants[0].get("data", {})


func prepare_generation(_p_seed: int) -> void:
	_load_variants()


## Maximum horizontal reach of the prefab over all four quarter turns (plus 1 cell margin),
## relative to its placement target cell (including any origin/anchor marker offset).
static func _compute_reach(data: Dictionary) -> int:
	var blocks_variant = data.get("blocks", [])
	if not (blocks_variant is Array):
		return 1
	var reach := 1
	for turns in 4:
		var placement := PrefabRuntime.resolve_placement_origin(data, Vector3i.ZERO, turns)
		var base_origin: Vector3i = placement.get("origin", Vector3i.ZERO)
		for block_variant in blocks_variant:
			if not (block_variant is Dictionary):
				continue
			var block: Dictionary = block_variant
			var pos = block.get("pos", block.get("cell", [0, 0, 0]))
			if not (pos is Array) or pos.size() < 3:
				continue
			var cell := Vector3i(int(pos[0]), int(pos[1]), int(pos[2]))
			var rotated := PrefabRuntime.transform_cell(cell, turns) + base_origin
			reach = maxi(reach, maxi(absi(rotated.x), absi(rotated.z)) + 1)
	return reach


func _is_excluded(ax: int, az: int) -> bool:
	for region_variant in exclusion_regions:
		if region_variant is Rect2i:
			var rect: Rect2i = region_variant
			if ax >= rect.position.x and ax < rect.position.x + rect.size.x and az >= rect.position.y and az < rect.position.y + rect.size.y:
				return true
		elif region_variant is Dictionary:
			var region: Dictionary = region_variant
			var min_x := mini(int(region.get("min_x", 0)), int(region.get("max_x", 0)))
			var max_x := maxi(int(region.get("min_x", 0)), int(region.get("max_x", 0)))
			var min_z := mini(int(region.get("min_z", 0)), int(region.get("max_z", 0)))
			var max_z := maxi(int(region.get("min_z", 0)), int(region.get("max_z", 0)))
			if ax >= min_x and ax <= max_x and az >= min_z and az <= max_z:
				return true
	return false


func _pick_variant(context: VoxelGenerationContext, gx: int, gz: int, variants: Array) -> int:
	if variants.size() <= 1:
		return 0
	var total := 0.0
	for variant in variants:
		total += float(variant.get("weight", 1.0))
	var pick := context.unit2(gx, gz, seed_salt + 211) * total
	var accumulated := 0.0
	for index in range(variants.size()):
		accumulated += float(variants[index].get("weight", 1.0))
		if pick < accumulated:
			return index
	return variants.size() - 1


func _decision_key() -> String:
	return "scatter:%s:%d:%.5f:%d:%d,%d:%.4f:%d:%d:%d:%s:%s:%s:%.4f:%d" % [
		pass_name, seed_salt, chance, spacing, min_height, max_height, max_slope,
		jitter, base_turns, 1 if random_turns else 0, str(biome_ids), str(surface_ids),
		chance_column_key, chance_column_max, hash(_variants_signature),
	]


func _column_decision(context: VoxelGenerationContext, gx: int, gz: int, column: VoxelGenerationColumn, variants: Array, decision_key: String) -> Dictionary:
	if column.state.has(decision_key):
		return column.state[decision_key]
	var ax := gx * spacing
	var az := gz * spacing
	var valid := true
	var h := column.height
	if h < min_height or h > max_height:
		valid = false
	if valid and not biome_ids.is_empty():
		if not biome_ids.has(column.biome_id()):
			valid = false
	if valid and not surface_ids.is_empty():
		var sid := column.surface_id()
		if sid < 0 or not surface_ids.has(sid):
			valid = false
	if valid and max_slope >= 0.0:
		var h_px := context.height_at(ax + 1, az)
		var h_nx := context.height_at(ax - 1, az)
		var h_pz := context.height_at(ax, az + 1)
		var h_nz := context.height_at(ax, az - 1)
		var slope := maxf(absf(float(h_px - h_nx)) * 0.5, absf(float(h_pz - h_nz)) * 0.5)
		if slope > max_slope:
			valid = false
	var effective_chance := chance
	if chance_column_key != "":
		var density := float(column.data.get(chance_column_key, 0.0))
		effective_chance = clampf(chance * density / maxf(0.0001, chance_column_max), 0.0, 1.0)
	if valid and effective_chance <= 0.0:
		valid = false
	elif valid and effective_chance < 1.0 and context.unit2(gx, gz, seed_salt) > effective_chance:
		valid = false
	var decision: Dictionary = {"valid": false}
	if valid:
		var variant_index := _pick_variant(context, gx, gz, variants)
		var turns := base_turns
		if random_turns:
			turns = posmod(base_turns + (VoxelGenerationContext.hash_cell(gx, 0, gz, seed_salt + 17, context.seed) % 4), 4)
		var jx := 0
		var jz := 0
		if jitter > 0:
			var span := jitter * 2 + 1
			jx = (VoxelGenerationContext.hash_cell(gx, 0, gz, seed_salt + 307, context.seed) % span) - jitter
			jz = (VoxelGenerationContext.hash_cell(gx, 0, gz, seed_salt + 409, context.seed) % span) - jitter
		decision = {"valid": true, "variant": variant_index, "turns": turns, "jx": jx, "jz": jz}
	column.state[decision_key] = decision
	return decision


func apply(context: VoxelGenerationContext) -> void:
	var variants := _load_variants()
	if variants.is_empty() or _reach <= 0:
		return
	if spacing <= 0:
		return
	var origin := context.origin
	var pad := _reach + maxi(0, jitter)
	var gx_min := floori(float(origin.x - pad) / float(spacing)) - 1
	var gx_max := floori(float(origin.x + context.size - 1 + pad) / float(spacing)) + 1
	var gz_min := floori(float(origin.z - pad) / float(spacing)) - 1
	var gz_max := floori(float(origin.z + context.size - 1 + pad) / float(spacing)) + 1
	var decision_key := _decision_key()
	for gz in range(gz_min, gz_max + 1):
		var az := gz * spacing
		if az < region_min.y or az > region_max.y:
			continue
		for gx in range(gx_min, gx_max + 1):
			var ax := gx * spacing
			if ax < region_min.x or ax > region_max.x:
				continue
			if _is_excluded(ax, az):
				continue
			var column := context.column(ax, az)
			var decision := _column_decision(context, gx, gz, column, variants, decision_key)
			if not bool(decision.get("valid", false)):
				continue
			var px := ax + int(decision.get("jx", 0))
			var pz := az + int(decision.get("jz", 0))
			var turns := int(decision.get("turns", base_turns))
			var variant_index := clampi(int(decision.get("variant", 0)), 0, variants.size() - 1)
			var variant: Dictionary = variants[variant_index]
			var ay := fixed_y
			if ay < 0:
				ay = context.height_at(px, pz) + 1 + surface_offset
			var prefab_key := "scatter:%s:%d:%d:%d:%d:%d,%d,%d" % [pass_name, seed_salt, gx, gz, variant_index, px, ay, pz]
			context.place_prefab(variant.get("data", {}) as Dictionary, Vector3i(px, ay, pz), turns, {
				"key": prefab_key,
				"skip_existing": skip_existing,
			})


func describe() -> Dictionary:
	var info := super.describe()
	info["prefab_id"] = prefab_id
	info["variants"] = _resolved_variants.size() if not _resolved_variants.is_empty() else prefab_variants.size()
	info["biome_ids"] = biome_ids
	info["surface_ids"] = surface_ids
	info["jitter"] = jitter
	info["max_slope"] = max_slope
	info["chance_column_key"] = chance_column_key
	info["chance_column_max"] = chance_column_max
	return info
