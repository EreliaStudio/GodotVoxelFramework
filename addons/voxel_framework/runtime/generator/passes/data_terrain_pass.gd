class_name VoxelDataTerrainPass
extends VoxelGenerationPass
## Data-only terrain pass driven by a `VoxelGenerationData` profile (JSON file or dictionary).
## Every column is computed once through `populate_column()` (noise/constant fields, height,
## flat regions, first matching biome/surface rule) and cached by the generator, then reused
## for terrain filling and by later passes (filters, scatter, structures).
##
## Rule voxel names (`"grass"`, `"dirt"`, `"stone"`, ...) are resolved through `pack` /
## `voxel_map`, so the same generation data can be reused across generations even if registry
## ids change. Supply the profile from the distributed pack or from server-only `mods/`.

var generation_data: VoxelGenerationData
var data_path: String = ""
var data: Dictionary = {}
var pack: VoxelContentPack
var voxel_map: Dictionary = {}
## Used when the profile JSON does not define `min_y`.
var min_y: int = 0

var _ensure_attempted: bool = false
var _warned_missing_voxel: Dictionary = {}
var _warning_mutex: Mutex = Mutex.new()


func _init(p_name: String = "data_terrain") -> void:
	pass_name = p_name
	provides_height = true
	provides_columns = true


## Loads `generation_data` from `data`/`data_path` now (also called automatically on first
## column/height/chunk use) and resolves `voxel_map` from `pack` when needed.
func ensure_loaded() -> bool:
	return _ensure_data()


func _ensure_data() -> bool:
	if not _ensure_attempted:
		_ensure_attempted = true
		if generation_data == null:
			if not data.is_empty():
				generation_data = VoxelGenerationData.new()
				generation_data.load_dict(data)
			elif data_path != "":
				generation_data = VoxelGenerationData.load_file(data_path)
			else:
				generation_data = VoxelGenerationData.new()
				generation_data.errors.append("VoxelDataTerrainPass: aucune generation data fournie (data, data_path ou generation_data).")
		if generation_data != null and not generation_data.errors.is_empty():
			push_warning("VoxelDataTerrainPass '%s': %s" % [pass_name, " ; ".join(generation_data.errors)])
	if pack != null and voxel_map.is_empty():
		voxel_map = VoxelGenerationData.voxel_map_from_pack(pack)
	return generation_data != null and generation_data.is_valid()


func _resolve_voxel(value) -> int:
	if value is int or value is float:
		return int(value)
	if value is String:
		var key := str(value)
		if key == "":
			return 0
		if voxel_map.has(key):
			return int(voxel_map[key])
		if key.is_valid_int():
			return int(key)
		_warning_mutex.lock()
		if not _warned_missing_voxel.has(key):
			_warned_missing_voxel[key] = true
			_warning_mutex.unlock()
			push_warning("VoxelDataTerrainPass '%s': voxel inconnu '%s'." % [pass_name, key])
		else:
			_warning_mutex.unlock()
	return 0


func _resolve_rule(rule: Dictionary) -> Dictionary:
	var resolved := rule.duplicate(true)
	resolved["surface_id"] = _resolve_voxel(rule.get("surface", rule.get("surface_id", 0)))
	resolved["subsurface_id"] = _resolve_voxel(rule.get("subsurface", rule.get("subsurface_id", 0)))
	resolved["fill_id"] = _resolve_voxel(rule.get("fill", rule.get("fill_id", 0)))
	resolved["subsurface_depth"] = int(rule.get("subsurface_depth", 2))
	resolved["biome_id"] = str(rule.get("id", "default"))
	return resolved


func _effective_min_y() -> int:
	if generation_data != null and generation_data.raw.has("min_y"):
		return generation_data.min_y
	return min_y


func prepare_generation(p_seed: int) -> void:
	if _ensure_data():
		generation_data.prewarm_noise(p_seed)


func sample_height(world_x: int, world_z: int, p_seed: int) -> int:
	if not _ensure_data():
		return 0
	var values := generation_data.sample_fields(world_x, world_z, p_seed)
	return generation_data.height_from(values, world_x, world_z)


func populate_column(column: VoxelGenerationColumn, p_seed: int) -> void:
	if not _ensure_data():
		return
	var values := generation_data.sample_fields(column.x, column.z, p_seed)
	var height := generation_data.height_from(values, column.x, column.z)
	values[generation_data.height_field] = float(height)
	column.fields.merge(values, true)
	column.height = height
	column.has_height = true
	var rule := _resolve_rule(generation_data.select_rule(values))
	column.data["generation_data"] = generation_data.id
	column.data["rule"] = rule
	column.data["biome_id"] = str(rule.get("biome_id", "default"))
	column.data["surface_id"] = int(rule.get("surface_id", 0))
	column.data["subsurface_id"] = int(rule.get("subsurface_id", 0))
	column.data["fill_id"] = int(rule.get("fill_id", 0))
	column.data["subsurface_depth"] = int(rule.get("subsurface_depth", 0))


func apply(context: VoxelGenerationContext) -> void:
	if not _ensure_data():
		return
	var origin := context.origin
	var lower_y := _effective_min_y()
	for lz in range(context.size):
		var wz := origin.z + lz
		for lx in range(context.size):
			var wx := origin.x + lx
			var column := context.column(wx, wz)
			var height := column.height
			var surface := int(column.data.get("surface_id", 0))
			var subsurface := int(column.data.get("subsurface_id", surface))
			var fill := int(column.data.get("fill_id", subsurface))
			var depth := int(column.data.get("subsurface_depth", 2))
			for ly in range(context.size):
				var wy := origin.y + ly
				if wy < lower_y or wy > height:
					continue
				var id := fill
				if wy == height:
					id = surface
				elif depth > 0 and wy >= height - depth:
					id = subsurface
				var index := context.index(lx, ly, lz)
				context.ids[index] = id
				context.orientations[index] = 0


func describe() -> Dictionary:
	var info := super.describe()
	if generation_data != null:
		info["generation_data"] = generation_data.describe()
	info["data_path"] = data_path
	info["voxel_names"] = voxel_map.size()
	return info
