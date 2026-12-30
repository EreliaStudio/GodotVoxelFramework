class_name VoxelGenerationData
extends RefCounted
## Data-only world-generation profile (JSON) that games/server mods can supply without code:
## per-column noise/constant fields, height derivation with flat regions, and ordered surface
## rules selecting biome/layer voxel names from field ranges.
##
## Example (`mods/<game>/generation/meadow.json`):
## {
##   "format": 1, "id": "meadow", "name": "Meadow",
##   "fields": {
##     "height": {"type": "noise2d", "noise": "perlin", "frequency": 0.011, "octaves": 3,
##                "gain": 0.5, "lacunarity": 2.0, "seed_salt": 101, "base": 8.0, "amplitude": 6.0},
##     "temperature": {"type": "noise2d", "noise": "simplex", "frequency": 0.004, "base": 0.5, "amplitude": 0.5}
##   },
##   "height_field": "height", "min_height": 3, "max_height": 22,
##   "flat_regions": [{"min_x": -18, "max_x": 20, "min_z": -22, "max_z": 36, "top": 10, "blend": 8}],
##   "rules": [
##     {"id": "desert", "when": {"temperature": [0.65, 1.0]},
##      "surface": "sand", "subsurface": "sand", "fill": "stone", "subsurface_depth": 2},
##     {"id": "meadow", "surface": "grass", "subsurface": "dirt", "fill": "stone", "subsurface_depth": 2}
##   ]
## }
##
## The data pack is loaded from a file (or dictionary) and can be reused for every new world
## generation. `VoxelDataTerrainPass` resolves rule voxel *names* through the current content
## pack / voxel map so registry ids stay stable across generations. Fields are sampled once per
## column by the generator's column cache (`VoxelGenerationColumn`).

const FORMAT := 1
const MIN_WORLD_Y := -2147483647

var id: String = ""
var name: String = ""
var fields: Dictionary = {}
var height_field: String = "height"
var min_height: int = 0
var max_height: int = 255
var flat_regions: Array = []
var rules: Array = []
var default_rule: Dictionary = {}
var min_y: int = 0
var raw: Dictionary = {}
var errors: Array = []

var _noise_cache: Dictionary = {}


static func load_file(path: String) -> VoxelGenerationData:
	var result := VoxelGenerationData.new()
	if not FileAccess.file_exists(path):
		result.errors.append("Generation data introuvable : %s" % path)
		return result
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		result.errors.append("JSON invalide dans %s." % path)
		return result
	result.load_dict(parsed)
	return result


static func voxel_map_from_pack(pack: VoxelContentPack) -> Dictionary:
	var result: Dictionary = {}
	if pack == null:
		return result
	for voxel_id in pack.voxel_defs:
		var def: Dictionary = pack.voxel_defs[voxel_id]
		result[str(voxel_id)] = int(def.get("registry_id", 0))
	return result


static func noise_type_from_string(text: String) -> int:
	match text.to_lower():
		"simplex", "simplex_smooth":
			return FastNoiseLite.TYPE_SIMPLEX_SMOOTH if text.to_lower() == "simplex_smooth" else FastNoiseLite.TYPE_SIMPLEX
		"cellular":
			return FastNoiseLite.TYPE_CELLULAR
		"value", "value_cubic":
			return FastNoiseLite.TYPE_VALUE_CUBIC if text.to_lower() == "value_cubic" else FastNoiseLite.TYPE_VALUE
		_:
			return FastNoiseLite.TYPE_PERLIN


static func flatten_height(height: int, world_x: int, world_z: int, regions: Array, p_min_height: int, p_max_height: int) -> int:
	for region_variant in regions:
		if not (region_variant is Dictionary):
			continue
		var region: Dictionary = region_variant
		if not region.has("top"):
			continue
		var min_x := mini(int(region.get("min_x", 0)), int(region.get("max_x", 0)))
		var max_x := maxi(int(region.get("min_x", 0)), int(region.get("max_x", 0)))
		var min_z := mini(int(region.get("min_z", 0)), int(region.get("max_z", 0)))
		var max_z := maxi(int(region.get("min_z", 0)), int(region.get("max_z", 0)))
		var top := int(region["top"])
		var blend := maxi(0, int(region.get("blend", 0)))
		var dx := maxf(maxf(float(min_x - world_x), float(world_x - max_x)), 0.0)
		var dz := maxf(maxf(float(min_z - world_z), float(world_z - max_z)), 0.0)
		if dx > 0.0 or dz > 0.0:
			if blend <= 0:
				continue
			var distance := sqrt(dx * dx + dz * dz)
			if distance >= float(blend):
				continue
			var t := 1.0 - distance / float(blend)
			var weight := t * t * (3.0 - 2.0 * t)
			height = roundi(lerpf(float(height), float(top), weight))
		else:
			height = top
	if p_min_height >= 0 and p_max_height >= p_min_height:
		return clampi(height, p_min_height, p_max_height)
	return height


static func _validate_condition(value) -> bool:
	if value is Array and value.size() >= 2:
		return (value[0] is int or value[0] is float) and (value[1] is int or value[1] is float)
	if value is Dictionary:
		return value.has("min") or value.has("max")
	return value is int or value is float


func validate_data(data: Dictionary) -> Array:
	var result: Array = []
	if int(data.get("format", FORMAT)) != FORMAT:
		result.append("Format de generation data non supporté (attendu %d)." % FORMAT)
	if str(data.get("id", "")).strip_edges() == "":
		result.append("Le champ id est obligatoire.")
	if str(data.get("name", "")).strip_edges() == "":
		result.append("Le champ name est obligatoire.")
	var raw_fields = data.get("fields", {})
	if not (raw_fields is Dictionary) or (raw_fields as Dictionary).is_empty():
		result.append("fields doit être un objet non vide.")
	else:
		for field_name in raw_fields:
			var spec = raw_fields[field_name]
			if not (spec is Dictionary):
				result.append("Champ %s invalide." % str(field_name))
				continue
			var field_type := str((spec as Dictionary).get("type", "noise2d"))
			if field_type != "noise2d" and field_type != "constant":
				result.append("Champ %s : type inconnu '%s'." % [str(field_name), field_type])
			if field_type == "noise2d":
				var frequency := float((spec as Dictionary).get("frequency", 0.01))
				if frequency <= 0.0:
					result.append("Champ %s : frequency doit être > 0." % str(field_name))
	var hfield := str(data.get("height_field", "height"))
	if raw_fields is Dictionary and not (raw_fields as Dictionary).has(hfield):
		result.append("height_field '%s' introuvable dans fields." % hfield)
	if float(data.get("min_height", 0)) > float(data.get("max_height", 255)):
		result.append("min_height doit être <= max_height.")
	var raw_rules = data.get("rules", [])
	if not (raw_rules is Array):
		result.append("rules doit être une liste.")
	else:
		var has_default := false
		for rule_index in (raw_rules as Array).size():
			var rule = raw_rules[rule_index]
			if not (rule is Dictionary):
				result.append("Règle %d invalide." % rule_index)
				continue
			var when = (rule as Dictionary).get("when", {})
			if when == null or (when is Dictionary and (when as Dictionary).is_empty()):
				has_default = true
				continue
			if not (when is Dictionary):
				result.append("Règle %d : when doit être un objet." % rule_index)
				continue
			for condition_key in when:
				var condition = (when as Dictionary)[condition_key]
				if not _validate_condition(condition):
					result.append("Règle %d : condition invalide pour %s." % [rule_index, str(condition_key)])
		if not has_default and not (data.get("default_rule") is Dictionary and not (data["default_rule"] as Dictionary).is_empty()):
			result.append("rules doit contenir une règle par défaut (sans when) ou default_rule.")
	return result


func load_dict(data: Dictionary) -> bool:
	raw = data.duplicate(true)
	errors = validate_data(raw)
	id = str(raw.get("id", ""))
	name = str(raw.get("name", id))
	fields = (raw.get("fields", {}) as Dictionary).duplicate(true)
	height_field = str(raw.get("height_field", "height"))
	min_height = int(raw.get("min_height", 0))
	max_height = int(raw.get("max_height", 255))
	flat_regions = (raw.get("flat_regions", []) as Array).duplicate(true)
	rules = (raw.get("rules", []) as Array).duplicate(true)
	default_rule = (raw.get("default_rule", {}) as Dictionary).duplicate(true)
	min_y = int(raw.get("min_y", 0))
	_noise_cache.clear()
	return errors.is_empty()


func is_valid() -> bool:
	return errors.is_empty() and not fields.is_empty()


func _configure_noise(field_name: String, spec: Dictionary, p_seed: int) -> FastNoiseLite:
	var full_seed := p_seed + int(spec.get("seed_salt", 0))
	var noise_kind := noise_type_from_string(str(spec.get("noise", "perlin")))
	var frequency := float(spec.get("frequency", 0.01))
	var octaves := maxi(1, int(spec.get("octaves", 1)))
	var gain := float(spec.get("gain", 0.5))
	var lacunarity := float(spec.get("lacunarity", 2.0))
	var signature := "%d|%d|%.6f|%d|%.6f|%.6f" % [full_seed, noise_kind, frequency, octaves, gain, lacunarity]
	var entry: Dictionary = _noise_cache.get(field_name, {})
	if entry.is_empty() or str(entry.get("signature", "")) != signature:
		var noise: FastNoiseLite = entry.get("noise") if entry.get("noise") is FastNoiseLite else FastNoiseLite.new()
		noise.seed = full_seed
		noise.noise_type = noise_kind
		noise.frequency = frequency
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
		noise.fractal_octaves = octaves
		noise.fractal_gain = gain
		noise.fractal_lacunarity = lacunarity
		entry = {"signature": signature, "noise": noise}
		_noise_cache[field_name] = entry
	return entry["noise"]


## Configures/caches every noise field for `p_seed` so later sampling calls are read-only
## (safe to share a loaded profile across threaded chunk generation).
func prewarm_noise(p_seed: int) -> void:
	for field_name in fields:
		var spec = fields[field_name]
		if spec is Dictionary and str((spec as Dictionary).get("type", "noise2d")) == "noise2d":
			_configure_noise(str(field_name), spec, p_seed)


## Samples every configured field at a world column. Deterministic for (seed, x, z).
func sample_fields(world_x: int, world_z: int, p_seed: int) -> Dictionary:
	var values: Dictionary = {}
	for field_name in fields:
		var spec = fields[field_name]
		if not (spec is Dictionary):
			continue
		var field: Dictionary = spec
		var field_type := str(field.get("type", "noise2d"))
		if field_type == "constant":
			values[field_name] = float(field.get("value", 0.0))
		elif field_type == "noise2d":
			var noise := _configure_noise(str(field_name), field, p_seed)
			var raw_value := noise.get_noise_2d(float(world_x), float(world_z))
			values[field_name] = float(field.get("base", 0.0)) + raw_value * float(field.get("amplitude", 1.0))
		else:
			values[field_name] = 0.0
	return values


func height_from(fields_values: Dictionary, world_x: int, world_z: int) -> int:
	var value = fields_values.get(height_field, 0.0)
	var base := roundi(float(value)) if (value is int or value is float) else 0
	var h_min := min_height
	var h_max := max_height if max_height >= min_height else min_height
	base = clampi(base, h_min, h_max)
	return flatten_height(base, world_x, world_z, flat_regions, h_min, h_max)


static func _matches_condition(value: float, condition) -> bool:
	if condition is Array and condition.size() >= 2:
		return value >= float(condition[0]) and value <= float(condition[1])
	if condition is Dictionary:
		var cond: Dictionary = condition
		if cond.has("min") and value < float(cond["min"]):
			return false
		if cond.has("max") and value > float(cond["max"]):
			return false
		return true
	if condition is int or condition is float:
		return is_equal_approx(value, float(condition))
	return false


func rule_matches(rule: Dictionary, fields_values: Dictionary) -> bool:
	var when = rule.get("when", {})
	if when == null or not (when is Dictionary) or (when as Dictionary).is_empty():
		return true
	for condition_key in when:
		var key := str(condition_key)
		var field_name := key
		var mode := "range"
		if not fields_values.has(field_name) and key.ends_with("_min"):
			field_name = key.substr(0, key.length() - 4)
			mode = "min"
		elif not fields_values.has(field_name) and key.ends_with("_max"):
			field_name = key.substr(0, key.length() - 4)
			mode = "max"
		if not fields_values.has(field_name):
			return false
		var field_value := float(fields_values[field_name])
		var condition = (when as Dictionary)[condition_key]
		if mode == "min":
			if field_value < float(condition):
				return false
		elif mode == "max":
			if field_value > float(condition):
				return false
		elif not _matches_condition(field_value, condition):
			return false
	return true


## First rule whose `when` conditions match (or the default rule), as a copy.
func select_rule(fields_values: Dictionary) -> Dictionary:
	for rule_variant in rules:
		if rule_variant is Dictionary and rule_matches(rule_variant, fields_values):
			return (rule_variant as Dictionary).duplicate(true)
	if not default_rule.is_empty():
		return default_rule.duplicate(true)
	return {}


func describe() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"fields": fields.keys(),
		"height_field": height_field,
		"min_height": min_height,
		"max_height": max_height,
		"flat_regions": flat_regions.size(),
		"rules": rules.size(),
		"min_y": min_y,
		"valid": is_valid(),
	}
