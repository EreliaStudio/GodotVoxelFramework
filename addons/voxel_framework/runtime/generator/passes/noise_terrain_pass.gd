class_name VoxelNoiseTerrainPass
extends VoxelGenerationPass
## Generic 2D-noise terrain pass (Perlin by default, `FastNoiseLite` noise type configurable).
## Fills each chunk column from Y=0 up to the sampled surface height with optional surface,
## subsurface and fill voxel ids. It provides its height field to later passes through
## `context.height_at(wx, wz)` (used by prefab placement/scatter passes).
##
## `flat_regions` can flatten chosen X/Z rectangles to an exact `top` height, with an
## optional `blend` distance (in cells) smoothing the transition back into the noise terrain:
##   {"min_x": -18, "max_x": 20, "min_z": -22, "max_z": 36, "top": 10, "blend": 8}
## Everything is a deterministic function of world coordinates + world seed, so neighbouring
## chunks and passes sampling the height field (trees, rocks, structures) agree.

var noise_type: int = FastNoiseLite.TYPE_PERLIN
var seed_salt: int = 0
var frequency: float = 0.012
var octaves: int = 3
var gain: float = 0.5
var lacunarity: float = 2.0
var base_height: float = 8.0
var amplitude: float = 5.0
var min_height: int = 2
var max_height: int = 30
var surface_id: int = 3
var subsurface_id: int = 2
var fill_id: int = 1
var subsurface_depth: int = 2
## Array of `{min_x, max_x, min_z, max_z, top, blend?}` rectangles (world X/Z cells).
var flat_regions: Array = []

var _noise: FastNoiseLite
var _noise_signature: String = ""


func _init(p_name: String = "height") -> void:
	pass_name = p_name
	provides_height = true
	provides_columns = true


func _configure_noise(p_seed: int) -> FastNoiseLite:
	if _noise == null:
		_noise = FastNoiseLite.new()
	var full_seed := p_seed + seed_salt
	var signature := "%d|%d|%.6f|%d|%.6f|%.6f" % [full_seed, noise_type, frequency, octaves, gain, lacunarity]
	if signature != _noise_signature:
		_noise_signature = signature
		_noise.seed = full_seed
		_noise.noise_type = noise_type
		_noise.frequency = frequency
		_noise.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
		_noise.fractal_octaves = maxi(1, octaves)
		_noise.fractal_gain = gain
		_noise.fractal_lacunarity = lacunarity
	return _noise


func _raw_height(world_x: int, world_z: int, p_seed: int) -> int:
	var noise := _configure_noise(p_seed)
	var value := noise.get_noise_2d(float(world_x), float(world_z))
	return clampi(roundi(base_height + value * amplitude), min_height, max_height)


func _flatten(height: int, world_x: int, world_z: int) -> int:
	for region_variant in flat_regions:
		if not (region_variant is Dictionary):
			continue
		var region: Dictionary = region_variant
		if not region.has("top"):
			continue
		var min_x := int(region.get("min_x", 0))
		var max_x := int(region.get("max_x", 0))
		var min_z := int(region.get("min_z", 0))
		var max_z := int(region.get("max_z", 0))
		var lo_x := mini(min_x, max_x)
		var hi_x := maxi(min_x, max_x)
		var lo_z := mini(min_z, max_z)
		var hi_z := maxi(min_z, max_z)
		var top := int(region["top"])
		var blend := maxi(0, int(region.get("blend", 0)))
		var dx := maxf(maxf(float(lo_x - world_x), float(world_x - hi_x)), 0.0)
		var dz := maxf(maxf(float(lo_z - world_z), float(world_z - hi_z)), 0.0)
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
	return clampi(height, min_height, max_height)


func prepare_generation(p_seed: int) -> void:
	_configure_noise(p_seed)


## Highest solid cell Y at a world column for the given world seed.
func sample_height(world_x: int, world_z: int, p_seed: int) -> int:
	return _flatten(_raw_height(world_x, world_z, p_seed), world_x, world_z)


## Populates the cached column once: height + default layer ids in `column.data`.
func populate_column(column: VoxelGenerationColumn, p_seed: int) -> void:
	var height := sample_height(column.x, column.z, p_seed)
	column.height = height
	column.has_height = true
	column.fields["height"] = float(height)
	column.data["biome_id"] = "default"
	column.data["surface_id"] = surface_id
	column.data["subsurface_id"] = subsurface_id
	column.data["fill_id"] = fill_id
	column.data["subsurface_depth"] = subsurface_depth


func apply(context: VoxelGenerationContext) -> void:
	var origin := context.origin
	var p_seed := context.seed
	_configure_noise(p_seed)
	for lz in range(context.size):
		var wz := origin.z + lz
		for lx in range(context.size):
			var wx := origin.x + lx
			var column := context.column(wx, wz)
			var height := column.height
			var layer_surface := int(column.data.get("surface_id", surface_id))
			var layer_subsurface := int(column.data.get("subsurface_id", subsurface_id))
			var layer_fill := int(column.data.get("fill_id", fill_id))
			var depth := int(column.data.get("subsurface_depth", subsurface_depth))
			for ly in range(context.size):
				var wy := origin.y + ly
				if wy < 0 or wy > height:
					continue
				var id := layer_fill
				if wy == height:
					id = layer_surface
				elif depth > 0 and wy >= height - depth:
					id = layer_subsurface
				var index := context.index(lx, ly, lz)
				context.ids[index] = id
				context.orientations[index] = 0


func describe() -> Dictionary:
	var info := super.describe()
	info["noise_type"] = noise_type
	info["frequency"] = frequency
	info["base_height"] = base_height
	info["amplitude"] = amplitude
	info["flat_regions"] = flat_regions.size()
	return info
