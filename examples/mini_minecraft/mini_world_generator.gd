class_name MiniVoxelWorldGenerator
extends VoxelGenerator
## Mini Minecraft generation pipeline. Every concrete pass lives in the game layer
## (`examples/mini_minecraft/generation/`) and implements the framework's generic
## `VoxelGenerationPass` / column-pass interface; the framework only supplies the pipeline
## engine, column cache/context, prefab buffer and markers.
##   1. height          — MiniDataTerrainPass loading the data-only generation profile from
##                        `mods/mini_minecraft/generation/mini_meadow.json` (game-layer JSON).
##   2. biomes          — MiniBiomePass selecting a pack `biome` definition per column from
##                        climate fields (controls surface voxel + tree density).
##   3. spawn_prefabs   — MiniPrefabPlacementPass placing the server-only prefabs from `mods/`.
##   4. trees           — MiniPrefabScatterPass scattering the oak tree prefab, chance scaled
##                        by each biome's `tree_density`.
##   5. rocks           — MiniPrefabScatterPass scattering the boulder prefab.

const MODS_DIR := "res://mods/mini_minecraft"
const PREFAB_DIR := "res://mods/mini_minecraft/prefabs"
const GENERATION_PATH := "res://mods/mini_minecraft/generation/mini_meadow.json"
const SPAWN_CLEARING := {"min_x": -20, "max_x": 22, "min_z": -24, "max_z": 38}
const SPAWN_PREFAB_ID := "spawn_room"
const COURSE_PREFAB_ID := "physics_course"
const SPAWNED_PREFABS := [SPAWN_PREFAB_ID, COURSE_PREFAB_ID]
const SPAWN_MARKER_TAG := "spawn"

var _voxel_pack: VoxelContentPack


func _init(p_pack: VoxelContentPack = null) -> void:
	_voxel_pack = p_pack
	if _voxel_pack == null:
		_voxel_pack = VoxelContentPack.new()
		_voxel_pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	# Ensure the game biome content type/definitions exist even when the generator is used
	# outside main.gd (tests, dedicated tools). Existing saved biomes are kept.
	MiniVoxelContent.install(_voxel_pack)
	_build_pipeline()
	worker_threads = clampi(OS.get_processor_count(), 2, 4)


static func create_height_pass(p_pack: VoxelContentPack = null) -> MiniDataTerrainPass:
	var height := MiniDataTerrainPass.new("height")
	height.data_path = GENERATION_PATH
	height.pack = p_pack
	height.ensure_loaded()
	return height


static func create_biomes_pass(p_pack: VoxelContentPack = null) -> MiniBiomePass:
	var biomes := MiniBiomePass.new("biomes")
	biomes.pack = p_pack
	biomes.biome_type = MiniVoxelContent.BIOME_TYPE
	return biomes


static func create_spawn_prefabs_pass() -> MiniPrefabPlacementPass:
	var spawn_prefabs := MiniPrefabPlacementPass.new("spawn_prefabs")
	spawn_prefabs.prefab_dir = PREFAB_DIR
	# Spawn structures are plain prefabs inserted at the world origin.
	spawn_prefabs.placements = [
		{"prefab_id": SPAWN_PREFAB_ID, "origin": Vector3i.ZERO, "turns": 0},
		{"prefab_id": COURSE_PREFAB_ID, "origin": Vector3i.ZERO, "turns": 0},
	]
	return spawn_prefabs


func _build_pipeline() -> void:
	add_pass(create_height_pass(_voxel_pack))
	add_pass(create_biomes_pass(_voxel_pack))
	add_pass(create_spawn_prefabs_pass())
	var trees := MiniPrefabScatterPass.new("trees")
	trees.prefab_id = "tree_oak"
	trees.prefab_dir = PREFAB_DIR
	trees.spacing = 9
	trees.chance = 0.9
	trees.chance_column_key = "biome_tree_density"
	trees.chance_column_max = 64.0
	trees.exclusion_regions = [SPAWN_CLEARING.duplicate(true)]
	trees.seed_salt = 1101
	add_pass(trees)
	var rocks := MiniPrefabScatterPass.new("rocks")
	rocks.prefab_id = "rock"
	rocks.prefab_dir = PREFAB_DIR
	rocks.spacing = 11
	rocks.chance = 0.32
	rocks.exclusion_regions = [SPAWN_CLEARING.duplicate(true)]
	rocks.seed_salt = 2202
	add_pass(rocks)
