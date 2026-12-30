class_name PredefinedRoom
extends RefCounted
## Predefined demo structure built at spawn on the flat plateau:
##  - large open-air hall (no ceiling) with a west mezzanine made of upside-down slabs,
##    reached by a slope ramp;
##  - a grand staircase (stairs blocks) climbing to a landing and door at the top of the hall;
##  - a covered corridor linking the hall door to a smaller covered room.
## The plateau and spawn area are flattened by VoxelWorld's generator (see world.cpp constants).

const CHUNK_SIZE := 16
const PLATEAU_TOP_CELL := 10
const HALL_FLOOR_TOP := 11.0
const SMALL_FLOOR_TOP := 17.0
const SPAWN_POSITION := Vector3(0.5, 11.12, 29.5)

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


static func _resolve_ids(name_to_registry: Dictionary) -> Dictionary:
	var pairs := [
		["stone", 1], ["grass", 3], ["planks", 7], ["bricks", 8], ["moss_stone", 9],
		["ore", 10], ["slab_stone", 11], ["slab_planks", 12], ["post_wood", 13],
		["window_stone", 14], ["stairs_planks", 15], ["slope_planks", 17],
	]
	var resolved: Dictionary = {}
	for pair in pairs:
		resolved[pair[0]] = int(name_to_registry.get(pair[0], pair[1]))
	return resolved


static func _put(edits: Array, x: int, y: int, z: int, id: int, turns: int = 0, flip: bool = false) -> void:
	edits.append({"cell": Vector3i(x, y, z), "id": id, "turns": turns, "flip": flip})


static func _wall_voxel(ids: Dictionary, x: int, y: int, z: int) -> int:
	var h := absi((x * 73856093) ^ (y * 19349663) ^ (z * 83492791))
	if h % 19 == 0:
		return int(ids["moss_stone"])
	return int(ids["bricks"])


static func build(world: VoxelWorld, name_to_registry: Dictionary) -> int:
	var ids := _resolve_ids(name_to_registry)
	var brick: int = ids["bricks"]
	var moss: int = ids["moss_stone"]
	var planks: int = ids["planks"]
	var slab_planks: int = ids["slab_planks"]
	var slab_stone: int = ids["slab_stone"]
	var post_wood: int = ids["post_wood"]
	var window: int = ids["window_stone"]
	var stairs: int = ids["stairs_planks"]
	var slope: int = ids["slope_planks"]
	var ore: int = ids["ore"]
	var edits: Array = []

	# ------------------------------------------------------------------
	# Large open-air hall: interior x[-7..8], z[4..17], floor top y=11
	# Walls x=-8/x=9, z=3/z=18, cells y=11..19 (9 high), no roof.
	# ------------------------------------------------------------------
	for z in range(4, 18):
		for x in range(-7, 9):
			var floor_id := planks if ((x >= -1 and x <= 0) or (x >= -7 and x <= -4 and z >= 8 and z <= 16)) else brick
			_put(edits, x, 10, z, floor_id)
	# Side and south walls are 6 high (top y=17, level with the upper floor); the north
	# wall rises to y=20 to host the upper door and frame the corridor/small room.
	for y in range(11, 17):
		for z in range(3, 19):
			_put(edits, -8, y, z, _wall_voxel(ids, -8, y, z))
			_put(edits, 9, y, z, _wall_voxel(ids, 9, y, z))
		for x in range(-8, 10):
			_put(edits, x, y, 18, _wall_voxel(ids, x, y, 18))
	for y in range(11, 20):
		for x in range(-8, 10):
			_put(edits, x, y, 3, _wall_voxel(ids, x, y, 3))
	# Entrance opening in south wall (2 wide, 3 high).
	for y in range(11, 14):
		for x in [-1, 0]:
			_put(edits, x, y, 18, 0)
	# Door opening at the top landing in north wall (3 wide, 3 high).
	for y in range(17, 20):
		for x in range(-2, 1):
			_put(edits, x, y, 3, 0)
	# Hall windows (holes through the wall axis: turns=1 for X-facing walls).
	for x in [-5, 6]:
		_put(edits, x, 15, 18, window, 0)
	for x in [-5, 4]:
		_put(edits, x, 14, 3, window, 0)
	for z in [8, 13]:
		_put(edits, 9, 15, z, window, 1)
	for z in [10, 14]:
		_put(edits, -8, 16, z, window, 1)

	# ------------------------------------------------------------------
	# Grand staircase: 4 cells wide (x[-2..1]), climbing north from z=12
	# (floor 11) to z=7 (top 17), then landing z[4..6] at floor top 17.
	# Stair blocks ascend toward -Z with horizontal turns = 1.
	# ------------------------------------------------------------------
	for step in 6:
		var z := 12 - step
		var base_y := 11 + step
		for x in range(-2, 2):
			_put(edits, x, base_y, z, stairs, 1, false)
			for fill_y in range(11, base_y):
				_put(edits, x, fill_y, z, brick)
	for z in range(4, 7):
		for x in range(-2, 2):
			for fill_y in range(11, 16):
				_put(edits, x, fill_y, z, brick)
			_put(edits, x, 16, z, planks)

	# ------------------------------------------------------------------
	# Mezzanine: upside-down slab_planks at cell y=14 (walk surface y=15),
	# x[-7..-4], z[8..16]. Reached by a slope ramp on z=14/15 climbing
	# west (turns=2): cells (x=0,y=11) -> (x=-3,y=14), high edge at x=-3
	# flush with the mezzanine slab top at y=15.
	# ------------------------------------------------------------------
	for z in range(8, 17):
		for x in range(-7, -3):
			_put(edits, x, 14, z, slab_planks, 0, true)
	# Support posts under the open edge.
	for z in [8, 12, 16]:
		for y in range(11, 14):
			_put(edits, -4, y, z, post_wood)
	# Low railing curbs (normal half slabs) on the mezzanine edges, open at the ramp (z=14,15).
	for z in range(8, 17):
		if z != 14 and z != 15:
			_put(edits, -4, 15, z, slab_planks)
	for x in range(-7, -3):
		_put(edits, x, 15, 8, slab_planks)
		_put(edits, x, 15, 16, slab_planks)
	# Slope ramp (2 cells wide) with brick support underneath.
	for step in 4:
		var x := -step
		var y := 11 + step
		for z in [14, 15]:
			_put(edits, x, y, z, slope, 2, false)
			for fill_y in range(11, y):
				_put(edits, x, fill_y, z, brick)

	# ------------------------------------------------------------------
	# Small raised room: podium y=11..15, floor cell y=16 (top 17),
	# footprint x[-6..5], z[-13..-4]; interior x[-5..4], z[-12..-5];
	# walls cells y=17..21, roof cell y=22.
	# ------------------------------------------------------------------
	for z in range(-13, -3):
		for x in range(-6, 6):
			for y in range(11, 16):
				_put(edits, x, y, z, brick)
			var interior := x >= -5 and x <= 4 and z >= -12 and z <= -5
			_put(edits, x, 16, z, planks if interior else brick)
	for y in range(17, 22):
		for z in range(-13, -3):
			_put(edits, -6, y, z, _wall_voxel(ids, -6, y, z))
			_put(edits, 5, y, z, _wall_voxel(ids, 5, y, z))
		for x in range(-6, 6):
			_put(edits, x, y, -13, _wall_voxel(ids, x, y, -13))
			_put(edits, x, y, -4, _wall_voxel(ids, x, y, -4))
	for z in range(-13, -3):
		for x in range(-6, 6):
			_put(edits, x, 22, z, _wall_voxel(ids, x, 22, z))
	# South doorway from corridor (3 wide, 3 high).
	for y in range(17, 20):
		for x in range(-2, 1):
			_put(edits, x, y, -4, 0)
	# Windows.
	for z in [-10, -7]:
		_put(edits, -6, 19, z, window, 1)
		_put(edits, 5, 19, z, window, 1)
	for x in [-3, 2]:
		_put(edits, x, 19, -13, window, 0)
	for x in [-4, 3]:
		_put(edits, x, 19, -4, window, 0)

	# ------------------------------------------------------------------
	# Covered corridor: footprint x[-3..1], z[-3..2], podium y=11..15,
	# interior floor cells y=16 (top 17), walls y=17..20, roof y=21.
	# ------------------------------------------------------------------
	for z in range(-3, 3):
		for x in range(-3, 2):
			for y in range(11, 16):
				_put(edits, x, y, z, brick)
			_put(edits, x, 16, z, planks if (x >= -2 and x <= 0) else brick)
	for y in range(17, 21):
		for z in range(-3, 3):
			_put(edits, -3, y, z, _wall_voxel(ids, -3, y, z))
			_put(edits, 1, y, z, _wall_voxel(ids, 1, y, z))
	for z in range(-3, 3):
		for x in range(-3, 2):
			_put(edits, x, 21, z, _wall_voxel(ids, x, 21, z))
	# Corridor side windows (holes along X: turns=1).
	for z in [0, -2]:
		_put(edits, -3, 18, z, window, 1)
		_put(edits, 1, 18, z, window, 1)

	# ------------------------------------------------------------------
	# Exterior approach: paved path (2 wide) from spawn to the south door
	# and two entrance pillars topped with ore blocks.
	# ------------------------------------------------------------------
	for z in range(19, 30):
		for x in [-1, 0]:
			_put(edits, x, 10, z, brick)
	for x in [-3, 2]:
		for y in range(11, 15):
			_put(edits, x, y, 19, _wall_voxel(ids, x, y, 19))
		_put(edits, x, 15, 19, ore)

	return world.apply_voxel_edits(edits)
