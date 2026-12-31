class_name MiniPrefabPlacementPass
extends VoxelGenerationPass
## Places an explicit list of data-only prefabs (fixed structures: spawn room, dungeon,
## village piece, ...). Each placement goes through the generator's `VoxelPrefabBuffer`, so
## a prefab larger than a chunk is expanded once and only its cells overlapping each
## generated chunk are written. If the prefab contains a marker tagged `origin` or `anchor`,
## the placement target is where that marker's cell lands (see `PrefabRuntime`).
##
## `placements` items:
##   {
##     "prefab_id": "spawn_room",          # loaded from prefab_dir (or inline prefab_data)
##     "prefab_data": {...},                 # optional inline prefab dictionary
##     "prefab_dir": "res://.../prefabs",    # optional per-placement directory override
##     "origin": Vector3i(0, 0, 0),          # target world cell (array [x,y,z] also accepted);
##                                             # aligns the prefab's origin/anchor marker cell
##                                             # when present, otherwise the local block origin
##     "turns": 0,                           # quarter turns around Y
##     "snap_to_surface": false,             # if true, origin.y = height_at(x,z) + 1 + surface_offset
##     "surface_offset": 0,
##     "skip_existing": false,               # keep non-air cells already generated
##   }

var prefab_dir: String = PrefabStore.DEFAULT_DIR
var placements: Array = []

var _data_cache: Dictionary = {}
var _failed_cache: Dictionary = {}


func _init(p_name: String = "prefab_placement") -> void:
	pass_name = p_name


static func _as_cell(value, fallback: Vector3i = Vector3i.ZERO) -> Vector3i:
	if value is Vector3i:
		return value
	if value is Vector3:
		return Vector3i(roundi(value.x), roundi(value.y), roundi(value.z))
	if value is Array and value.size() >= 3:
		return Vector3i(int(round(float(value[0]))), int(round(float(value[1]))), int(round(float(value[2]))))
	return fallback


func _resolve_origin(placement: Dictionary, context: VoxelGenerationContext) -> Vector3i:
	var origin := _as_cell(placement.get("origin", Vector3i.ZERO))
	if bool(placement.get("snap_to_surface", false)):
		origin.y = context.height_at(origin.x, origin.z) + 1 + int(placement.get("surface_offset", 0))
	return origin


func _load_placement_data(placement: Dictionary) -> Dictionary:
	if placement.get("prefab_data") is Dictionary and not (placement["prefab_data"] as Dictionary).is_empty():
		return placement["prefab_data"]
	var dir := str(placement.get("prefab_dir", prefab_dir))
	var prefab_id := str(placement.get("prefab_id", placement.get("id", "")))
	if prefab_id == "":
		return {}
	var cache_key := "%s|%s" % [dir, prefab_id]
	if _data_cache.has(cache_key):
		return _data_cache[cache_key]
	if _failed_cache.has(cache_key):
		return {}
	var loaded := PrefabRuntime.load_prefab(prefab_id, dir)
	if not bool(loaded.get("ok", false)):
		_failed_cache[cache_key] = true
		push_warning("MiniPrefabPlacementPass: %s" % str(loaded.get("error", "prefab introuvable")))
		return {}
	var data: Dictionary = loaded.get("data", {})
	_data_cache[cache_key] = data
	return data


func prepare_generation(_p_seed: int) -> void:
	for placement_variant in placements:
		if placement_variant is Dictionary:
			_load_placement_data(placement_variant)


func apply(context: VoxelGenerationContext) -> void:
	for index in range(placements.size()):
		var variant = placements[index]
		if not (variant is Dictionary):
			continue
		var placement: Dictionary = variant
		var data := _load_placement_data(placement)
		if data.is_empty():
			continue
		var origin := _resolve_origin(placement, context)
		var turns := posmod(int(placement.get("turns", 0)), 4)
		var prefab_id := str(placement.get("prefab_id", placement.get("id", "inline")))
		var key := str(placement.get("cache_key", "placement:%d:%s:%d,%d,%d:%d" % [
			index, prefab_id, origin.x, origin.y, origin.z, turns,
		]))
		context.place_prefab(data, origin, turns, {
			"key": key,
			"skip_existing": bool(placement.get("skip_existing", false)),
		})


func describe() -> Dictionary:
	var info := super.describe()
	var ids: Array = []
	for placement_variant in placements:
		if placement_variant is Dictionary:
			var placement: Dictionary = placement_variant
			ids.append(str(placement.get("prefab_id", placement.get("id", "inline"))))
	info["placements"] = ids
	return info
