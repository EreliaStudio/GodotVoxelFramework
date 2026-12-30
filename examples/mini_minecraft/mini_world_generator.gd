class_name MiniVoxelWorldGenerator
extends VoxelGenerator
## Mini Minecraft pass pipeline built only from the generic framework generator:
##   1. height          — Perlin (FastNoiseLite) height field + layered terrain and a flat
##                        spawn plateau (`flat_regions`); exposes `height_at()` to later passes.
##   2. spawn_prefabs   — explicit placement of the data-only spawn room + physics course
##                        prefabs near spawn (`examples/mini_minecraft/prefabs/*.json`).
##   3. trees           — data-only oak tree prefab scattered on a deterministic world grid.
##   4. rocks           — data-only boulder prefab scattered on a deterministic world grid.
## All passes use the generic `VoxelGenerator` / `VoxelPrefabBuffer`: prefabs larger than a
## chunk are split into per-chunk buckets, and trees/rocks/structures agree across chunk borders.

const PREFAB_DIR := "res://examples/mini_minecraft/prefabs"
const SPAWN_PLATEAU := {"min_x": -18, "max_x": 20, "min_z": -22, "max_z": 36, "top": 10, "blend": 8}
const SPAWN_CLEARING := {"min_x": -20, "max_x": 22, "min_z": -24, "max_z": 38}


func _init() -> void:
	_build_pipeline()


static func create_height_pass() -> VoxelNoiseTerrainPass:
	var height := VoxelNoiseTerrainPass.new("height")
	height.noise_type = FastNoiseLite.TYPE_PERLIN
	height.seed_salt = 101
	height.frequency = 0.011
	height.octaves = 3
	height.gain = 0.5
	height.lacunarity = 2.0
	height.base_height = 8.0
	height.amplitude = 6.0
	height.min_height = 3
	height.max_height = 22
	height.surface_id = 3
	height.subsurface_id = 2
	height.fill_id = 1
	height.subsurface_depth = 2
	height.flat_regions = [SPAWN_PLATEAU.duplicate(true)]
	return height


static func create_spawn_prefabs_pass() -> VoxelPrefabPlacementPass:
	var spawn_prefabs := VoxelPrefabPlacementPass.new("spawn_prefabs")
	spawn_prefabs.prefab_dir = PREFAB_DIR
	spawn_prefabs.placements = [
		{"prefab_id": "spawn_room", "origin": Vector3i.ZERO, "turns": 0},
		{"prefab_id": "physics_course", "origin": Vector3i.ZERO, "turns": 0},
	]
	return spawn_prefabs


func _build_pipeline() -> void:
	add_pass(create_height_pass())
	add_pass(create_spawn_prefabs_pass())
	var trees := VoxelPrefabScatterPass.new("trees")
	trees.prefab_id = "tree_oak"
	trees.prefab_dir = PREFAB_DIR
	trees.spacing = 9
	trees.chance = 0.55
	trees.exclusion_regions = [SPAWN_CLEARING.duplicate(true)]
	trees.seed_salt = 1101
	add_pass(trees)
	var rocks := VoxelPrefabScatterPass.new("rocks")
	rocks.prefab_id = "rock"
	rocks.prefab_dir = PREFAB_DIR
	rocks.spacing = 11
	rocks.chance = 0.32
	rocks.exclusion_regions = [SPAWN_CLEARING.duplicate(true)]
	rocks.seed_salt = 2202
	add_pass(rocks)
