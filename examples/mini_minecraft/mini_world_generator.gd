class_name MiniVoxelWorldGenerator
extends VoxelNativeGenerator
## Mini Minecraft world pipeline built on the native C++ generator (`VoxelNativeGenerator`).
## All generation runs in native code + native worker threads; this script only loads the
## data-only profile and server-only prefabs from `mods/` and registers passes:
##   1. height          — data-only generation profile from the server mods folder
##                        (`mods/mini_minecraft/generation/mini_meadow.json`): noise fields,
##                        height field, grass/dirt/stone rule, flat spawn plateau; columns
##                        are computed once in C++.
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
	_configure_native_pipeline()
	set_worker_threads(clampi(OS.get_processor_count(), 2, 4))


func _configure_native_pipeline() -> void:
	var profile := VoxelGenerationData.load_file(ProjectSettings.globalize_path(GENERATION_PATH))
	var data_dict: Dictionary = profile.raw if profile != null and profile.is_valid() else {}
	add_data_pass(data_dict, VoxelGenerationData.voxel_map_from_pack(_voxel_pack), "height")
	for prefab_id in ["spawn_room", "physics_course", "tree_oak", "rock"]:
		var loaded := PrefabRuntime.load_prefab(prefab_id, PREFAB_DIR)
		if bool(loaded.get("ok", false)):
			register_prefab(prefab_id, loaded.get("data", {}))
	add_placement({
		"name": "spawn_prefabs",
		"placements": [
			{"prefab_id": "spawn_room", "origin": Vector3i.ZERO, "turns": 0},
			{"prefab_id": "physics_course", "origin": Vector3i.ZERO, "turns": 0},
		],
	})
	add_scatter({
		"name": "trees",
		"prefab_id": "tree_oak",
		"spacing": 9,
		"chance": 0.55,
		"exclusion_regions": [SPAWN_CLEARING.duplicate(true)],
		"seed_salt": 1101,
	})
	add_scatter({
		"name": "rocks",
		"prefab_id": "rock",
		"spacing": 11,
		"chance": 0.32,
		"exclusion_regions": [SPAWN_CLEARING.duplicate(true)],
		"seed_salt": 2202,
	})
