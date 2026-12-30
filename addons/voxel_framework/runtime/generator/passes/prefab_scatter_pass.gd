class_name VoxelPrefabScatterPass
extends VoxelGenerationPass
## Scatters data-only prefabs (loaded by id via `PrefabRuntime` / `PrefabStore`, or supplied
## inline through `prefab_data`) on a deterministic world-aligned grid. Anchors, turn and
## chance only depend on world coordinates + seed, and every chunk evaluates all anchors whose
## rotated prefab bounds can intersect it, so blocks that cross chunk borders are generated
## identically by neighbouring chunks (no missing half-structures). Placements go through the
## generator's `VoxelPrefabBuffer`, so large prefabs are split into per-chunk buckets once.
##
## `region_min` / `region_max` (world X/Z cells, inclusive) restrict scatter; by default the
## scatter is unbounded. `exclusion_regions` removes rectangular X/Z zones (Rect2i or
## `{min_x, max_x, min_z, max_z}` dictionaries, inclusive). With `fixed_y < 0` the prefab
## origin is placed on the surface from earlier height-providing passes
## (`context.height_at(ax, az) + 1 + surface_offset`, falling back to the world native
## terrain profile), otherwise at `fixed_y`.

var prefab_id: String = ""
var prefab_data: Dictionary = {}
var prefab_dir: String = PrefabStore.DEFAULT_DIR
var region_min: Vector2i = Vector2i(-1000000, -1000000)
var region_max: Vector2i = Vector2i(1000000, 1000000)
## Rectangular X/Z zones where nothing is scattered: Rect2i (end exclusive) or
## `{min_x, max_x, min_z, max_z}` dictionaries (inclusive).
var exclusion_regions: Array = []
var spacing: int = 10
var chance: float = 0.5
var fixed_y: int = -1
var surface_offset: int = 0
var base_turns: int = 0
var random_turns: bool = true
var skip_existing: bool = false
var seed_salt: int = 4242

var _resolved_data: Dictionary = {}
var _resolved_key: String = ""
var _reach: int = 0


func _init(p_name: String = "prefab_scatter") -> void:
	pass_name = p_name


func _load_data() -> Dictionary:
	var key := prefab_id if prefab_data.is_empty() else "inline:%d" % prefab_data.hash()
	if key == _resolved_key and not _resolved_data.is_empty():
		return _resolved_data
	_resolved_key = key
	_resolved_data = {}
	if not prefab_data.is_empty():
		_resolved_data = prefab_data
	elif prefab_id != "":
		var loaded := PrefabRuntime.load_prefab(prefab_id, prefab_dir)
		if bool(loaded.get("ok", false)):
			_resolved_data = loaded.get("data", {})
	_reach = _compute_reach(_resolved_data)
	return _resolved_data


## Maximum horizontal reach of the prefab over all four quarter turns (plus 1 cell margin).
static func _compute_reach(data: Dictionary) -> int:
	var blocks_variant = data.get("blocks", [])
	if not (blocks_variant is Array):
		return 1
	var reach := 1
	for turns in 4:
		for block_variant in blocks_variant:
			if not (block_variant is Dictionary):
				continue
			var block: Dictionary = block_variant
			var pos = block.get("pos", block.get("cell", [0, 0, 0]))
			if not (pos is Array) or pos.size() < 3:
				continue
			var cell := Vector3i(int(pos[0]), int(pos[1]), int(pos[2]))
			var rotated := PrefabRuntime.transform_cell(cell, turns)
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


func apply(context: VoxelGenerationContext) -> void:
	var data := _load_data()
	if data.is_empty() or _reach <= 0:
		return
	if spacing <= 0:
		return
	var origin := context.origin
	var pad := _reach
	var gx_min := floori(float(origin.x - pad) / float(spacing)) - 1
	var gx_max := floori(float(origin.x + context.size - 1 + pad) / float(spacing)) + 1
	var gz_min := floori(float(origin.z - pad) / float(spacing)) - 1
	var gz_max := floori(float(origin.z + context.size - 1 + pad) / float(spacing)) + 1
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
			if chance < 1.0 and context.unit2(gx, gz, seed_salt) > chance:
				continue
			var turns := base_turns
			if random_turns:
				turns = posmod(base_turns + (VoxelGenerationContext.hash_cell(gx, 0, gz, seed_salt + 17, context.seed) % 4), 4)
			var ay := fixed_y
			if ay < 0:
				ay = context.height_at(ax, az) + 1 + surface_offset
			var prefab_key := "scatter:%s:%d:%d:%d:%d" % [pass_name, seed_salt, gx, gz, int(context.unit2(gx, gz, seed_salt + 53) * 1000003.0)]
			context.place_prefab(data, Vector3i(ax, ay, az), turns, {
				"key": prefab_key,
				"skip_existing": skip_existing,
			})
