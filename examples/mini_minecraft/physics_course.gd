class_name PhysicsCourse
extends RefCounted
## Walkable physics course east of the spawn room, stored as a data-only prefab
## (`examples/mini_minecraft/prefabs/physics_course.json`). Placed by the generator next to
## the spawn room prefab; this class keeps bounds/constants and a direct-apply helper.

const PREFAB_PATH := "res://examples/mini_minecraft/prefabs/physics_course.json"
const CHUNK_SIZE := 16
const PLATEAU_TOP_CELL := 10
const FLOOR_TOP := 11.0
const PLATFORM_TOP := 15.0

const MIN_X := 10
const MAX_X := 14
const MIN_Z := 4
const MAX_Z := 28
const MAX_Y := 15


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


static func build(world: VoxelWorld, _name_to_registry: Dictionary = {}) -> int:
	if world == null:
		return 0
	var data := load_prefab_data()
	if data.is_empty():
		return 0
	var result := PrefabRuntime.apply_to_world(world, data, Vector3i.ZERO, 0)
	return int(result.get("applied", 0))
