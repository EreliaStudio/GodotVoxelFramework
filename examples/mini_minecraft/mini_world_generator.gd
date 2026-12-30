class_name MiniVoxelWorldGenerator
extends VoxelGenerator
## Mini Minecraft pass pipeline built only from the generic framework generator:
##   1. height          — data-only generation profile loaded from the server mods folder
##                        (`mods/mini_minecraft/generation/mini_meadow.json`): Perlin height
##                        field + grass/dirt/stone layers + flat spawn plateau, sampled once
##                        per column through `VoxelDataTerrainPass`.
##   2. spawn_prefabs   — explicit placement of the server-only data prefabs (spawn room +
##                        physics course) near spawn.
##   3. trees           — data-only oak tree prefab scattered on a deterministic world grid.
##   4. rocks           — data-only boulder prefab scattered on a deterministic world grid.
## Prefabs and generation data live in `res://mods/` (server-only, never sent to clients);
## the distributed content pack only carries shapes/voxels/models/animations/entities.

const MODS_DIR := "res://mods/mini_minecraft"
const PREFAB_DIR := "res://mods/mini_minecraft/prefabs"
const GENERATION_PATH := "res://mods/mini_minecraft/generation/mini_meadow.json"
const SPAWN_CLEARING := {"min_x": -20, "max_x": 22, "min_z": -24, "max_z": 38}

var _voxel_pack: VoxelContentPack


func _init(p_pack: VoxelContentPack = null) -> void:
	_voxel_pack = p_pack
	if _voxel_pack == null:
		_voxel_pack = VoxelContentPack.new()
		_voxel_pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	_build_pipeline()
	worker_threads = clampi(OS.get_processor_count(), 2, 4)


static func create_height_pass(p_pack: VoxelContentPack = null) -> VoxelDataTerrainPass:
	var height := VoxelDataTerrainPass.new("height")
	height.data_path = GENERATION_PATH
	height.pack = p_pack
	height.ensure_loaded()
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
	add_pass(create_height_pass(_voxel_pack))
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
