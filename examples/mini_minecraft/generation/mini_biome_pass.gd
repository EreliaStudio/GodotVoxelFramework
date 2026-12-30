class_name MiniBiomePass
extends VoxelGenerationPass
## Selects a game biome for each world column from the content pack's custom `biome`
## content definitions and stores the result in the cached `VoxelGenerationColumn`.
##
## Earlier column passes (for example `MiniDataTerrainPass`) sample climate fields such as
## `temperature` and `humidity`. This pass compares them with each biome definition's target
## `temperature` / `humidity` (closest match, ids sorted for deterministic ties) and writes:
## - `biome_id`, `biome_name`, `biome_weather`, `biome_hostile`
## - `surface_id` / `biome_surface` from the biome's `surface_voxel` (used by terrain filling)
## - `biome_tree_density` from the biome's `tree_density` (used by scatter passes)
##
## Editing a biome in Voxel Studio (surface voxel, climate, tree density) therefore changes
## the generated world after the pack is saved/reloaded.

var pack: VoxelContentPack
var biome_type: String = "biome"
var temperature_field: String = "temperature"
var humidity_field: String = "humidity"
var default_temperature: float = 0.4
var default_humidity: float = 0.55
var temperature_weight: float = 1.0
var humidity_weight: float = 1.0

var _biomes: Array = []
var _voxel_map: Dictionary = {}


func _init(p_name: String = "biomes") -> void:
	pass_name = p_name
	provides_columns = true


func prepare_generation(_p_seed: int) -> void:
	_refresh_biomes()
	_voxel_map = MiniGenerationData.voxel_map_from_pack(pack)


func _refresh_biomes() -> void:
	_biomes.clear()
	if pack == null or not pack.has_content_type(biome_type):
		return
	var defs := pack.get_content_defs(biome_type)
	var ids := defs.keys()
	ids.sort()
	for id_variant in ids:
		var def_variant = defs[id_variant]
		if not (def_variant is Dictionary):
			continue
		var def: Dictionary = (def_variant as Dictionary).duplicate(true)
		def["id"] = str(id_variant)
		_biomes.append(def)


func _resolve_voxel(name: String) -> int:
	if name == "":
		return 0
	if _voxel_map.has(name):
		return int(_voxel_map[name])
	if name.is_valid_int():
		return int(name)
	return 0


func populate_column(column: VoxelGenerationColumn, _p_seed: int) -> void:
	if _biomes.is_empty():
		# Also supports direct population in tests/tools without a prior prepare_generation().
		_refresh_biomes()
		if _voxel_map.is_empty():
			_voxel_map = MiniGenerationData.voxel_map_from_pack(pack)
	if _biomes.is_empty():
		return
	var temperature := float(column.fields.get(temperature_field, default_temperature))
	var humidity := float(column.fields.get(humidity_field, default_humidity))
	var best: Dictionary = {}
	var best_score := INF
	for biome_variant in _biomes:
		var biome: Dictionary = biome_variant
		var dt := temperature - float(biome.get("temperature", 0.0))
		var dh := humidity - float(biome.get("humidity", 0.0))
		var score := dt * dt * temperature_weight + dh * dh * humidity_weight
		if score < best_score:
			best_score = score
			best = biome
	if best.is_empty():
		return
	var biome_id := str(best.get("id", ""))
	column.data["biome_id"] = biome_id
	column.data["biome_name"] = str(best.get("name", biome_id))
	column.data["biome_weather"] = str(best.get("weather", "clear"))
	column.data["biome_hostile"] = bool(best.get("hostile", false))
	column.data["biome_tree_density"] = maxf(0.0, float(best.get("tree_density", 0)))
	var surface_name := str(best.get("surface_voxel", ""))
	var surface_id := _resolve_voxel(surface_name)
	if surface_id > 0:
		column.data["surface_id"] = surface_id
		column.data["biome_surface"] = surface_name
	else:
		column.data["biome_surface"] = ""


func describe() -> Dictionary:
	var info := super.describe()
	info["biome_type"] = biome_type
	info["biomes"] = _biomes.size()
	info["temperature_field"] = temperature_field
	info["humidity_field"] = humidity_field
	return info
