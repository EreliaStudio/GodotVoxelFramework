class_name PredefinedRoom
extends RefCounted
## Spawn room stored as a data-only prefab (`examples/mini_minecraft/prefabs/spawn_room.json`).
## `MiniVoxelWorldGenerator` places it near spawn through `VoxelPrefabPlacementPass`; this
## class keeps the layout constants/chunk bounds and a direct-apply helper for tests/tools.

const PREFAB_PATH := "res://examples/mini_minecraft/prefabs/spawn_room.json"
const CHUNK_SIZE := 16
const PLATEAU_TOP_CELL := 10
const HALL_FLOOR_TOP := 11.0
const SMALL_FLOOR_TOP := 17.0
const SPAWN_POSITION := Vector3(0.5, 11.12, 29.5)
const SPAWN_MARKER_TAG := "spawn"

# Cell-space bounds of all placed/cleared cells (used to wait for chunk streaming).
const MIN_X := -8
const MAX_X := 9
const MIN_Z := -13
const MAX_Z := 29
const MAX_Y := 22


static func required_chunks() -> Array:
	var result: Array = []
	var min_cx := int(floor(float(MIN_X) / float(CHUNK_SIZE)))
	var max_cx := int(floor(float(MAX_X) / float(CHUNK_SIZE)))
	var max_cy := int(floor(float(MAX_Y) / float(CHUNK_SIZE)))
	var min_cz := int(floor(float(MIN_Z) / float(CHUNK_SIZE)))
	var max_cz := int(floor(float(MAX_Z) / float(CHUNK_SIZE)))
	for cy in range(0, max_cy + 1):
		for cz in range(min_cz, max_cz + 1):
			for cx in range(min_cx, max_cx + 1):
				result.append(Vector3i(cx, cy, cz))
	return result


static func load_prefab_data() -> Dictionary:
	var loaded := PrefabStore.load_file(PREFAB_PATH)
	return loaded.get("data", {}) if bool(loaded.get("ok", false)) else {}


## Applies the spawn room prefab directly to `world` (tests/tools; the generator bakes it
## into chunks through the placement pass). Returns the number of applied voxel edits.
static func build(world: VoxelWorld, _name_to_registry: Dictionary = {}) -> int:
	if world == null:
		return 0
	var data := load_prefab_data()
	if data.is_empty():
		return 0
	var result := PrefabRuntime.apply_to_world(world, data, Vector3i.ZERO, 0)
	return int(result.get("applied", 0))
