class_name PhysicsCourse
extends RefCounted
## Walkable physics test course east of the predefined room (x[10..14], z[4..28])
## built at spawn to showcase collisions and movement:
##  - "Murets" (z 23..28): obstacles laid across the 5-wide lane as successive rows — a 0.5
##    slab curb (stepped over), a 0.75 stone muret (blocks walking, jumpable), a 1-block wooden
##    step (jump required, step-up is too low), and a 2-high stone wall with a 2-wide doorway
##    (blocks walking and jumping, passable through the gap);
##  - "Montees" (z 12..22): 4-block platform (top y=15) with stone stairs on x[11..12] and a
##    stone slope ramp on x[13..14], both 2 wide, plus murets/wood rail around the top and
##    an open drop on x=10 to test gravity and landing;
##  - "Murs" (z 4..11): 3-high thin-wall enclosure (wall_stone) with brick/ore corner pillars,
##    2-wide doorways with lintels and an interior partition forming an S-shaped path.
## The course sits entirely inside the chunk range required by PredefinedRoom.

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


static func _resolve_ids(name_to_registry: Dictionary) -> Dictionary:
	var pairs := [
		["stone", 1], ["planks", 7], ["bricks", 8], ["moss_stone", 9], ["ore", 10],
		["slab_planks", 12], ["post_wood", 13], ["slope_stone", 18],
		["wall_stone", 20], ["muret_stone", 21], ["muret_planks", 23],
		["stairs_stone", 24], ["stairs_bricks", 25],
	]
	var resolved: Dictionary = {}
	for pair in pairs:
		resolved[pair[0]] = int(name_to_registry.get(pair[0], pair[1]))
	return resolved


static func _put(edits: Array, x: int, y: int, z: int, id: int, turns: int = 0, flip: bool = false) -> void:
	if id <= 0:
		return
	edits.append({"cell": Vector3i(x, y, z), "id": id, "turns": turns, "flip": flip})


static func _floor(edits: Array, x: int, z: int, id: int) -> void:
	_put(edits, x, PLATEAU_TOP_CELL, z, id)


static func _moss_accent(ids: Dictionary, x: int, y: int, z: int) -> int:
	var h := absi((x * 73856093) ^ (y * 19349663) ^ (z * 83492791))
	return int(ids["moss_stone"]) if h % 7 == 0 else int(ids["bricks"])


static func build(world: VoxelWorld, name_to_registry: Dictionary) -> int:
	var ids := _resolve_ids(name_to_registry)
	var stone: int = ids["stone"]
	var planks: int = ids["planks"]
	var bricks: int = ids["bricks"]
	var ore: int = ids["ore"]
	var slab_planks: int = ids["slab_planks"]
	var wall_stone: int = ids["wall_stone"]
	var muret_stone: int = ids["muret_stone"]
	var muret_planks: int = ids["muret_planks"]
	var stairs_stone: int = ids["stairs_stone"]
	var slope_stone: int = ids["slope_stone"]
	var edits: Array = []

	# ------------------------------------------------------------------
	# Paved connector from the room's south path to the course (row z=28),
	# plus the course floor pads (top surface stays at y=11).
	# ------------------------------------------------------------------
	for x in range(1, 15):
		_floor(edits, x, 28, _moss_accent(ids, x, PLATEAU_TOP_CELL, 28) if x < 10 else stone)
	for z in range(23, 29):
		for x in range(10, 15):
			_floor(edits, x, z, bricks if (x + z) % 2 == 0 else stone)
	for z in range(12, 23):
		for x in range(10, 15):
			_floor(edits, x, z, bricks if z == 20 else stone)
	for z in range(4, 12):
		for x in range(10, 15):
			_floor(edits, x, z, bricks if (x + z) % 2 == 0 else stone)

	# ------------------------------------------------------------------
	# Zone 1 - Murets (low walls), z 21..28, crossed from south (connector) to north.
	# Rows across the 5-wide lane (cells x=10..14, physical x 10..15), spaced by a free
	# floor cell each so every obstacle can be tested on its own.
	# ------------------------------------------------------------------
	# Row z=27: 0.5-high slab curb (stepped over automatically).
	for x in range(10, 15):
		_put(edits, x, 11, 27, slab_planks, 0, false)
	# Row z=25: 0.75-high stone muret (blocks walking, jumpable).
	for x in range(10, 15):
		_put(edits, x, 11, 25, muret_stone, 0)
	# Row z=23: 1-block-high wooden step (too high for step-up, cleared by jumping).
	for x in range(10, 15):
		_put(edits, x, 11, 23, planks)
	# Row z=21: 2-high stone wall (blocks walking and jumping) with a 2-wide doorway
	# at x=12..13 leading to the stairs / ramp pad (cell z=20).
	for x in range(10, 15):
		if x == 12 or x == 13:
			continue
		for y in [11, 12]:
			_put(edits, x, y, 21, wall_stone, 0)
	# Wooden muret accents on the east edge of the zone (x=14, cells z=24 and 26, leaving the
	# stone muret row at z=25 continuous across the full 5-cell width).
	for z in [24, 26]:
		_put(edits, 14, 11, z, muret_planks, 1)

	# ------------------------------------------------------------------
	# Zone 2 - Montees (stairs / ramp platform), z 12..20.
	# Platform x[10..14], z[12..15], floor top y=15 (cells y=11..14).
	# ------------------------------------------------------------------
	for z in range(12, 16):
		for x in range(10, 15):
			for y in range(11, 15):
				var top := y == 14
				_put(edits, x, y, z, planks if top else _moss_accent(ids, x, y, z))
	# Stone stairs (2 wide, x[11..12]) climbing north from z=19 to z=16.
	for step in 4:
		var sz := 19 - step
		var sy := 11 + step
		for x in [11, 12]:
			_put(edits, x, sy, sz, stairs_stone, 1, false)
			for fill_y in range(11, sy):
				_put(edits, x, fill_y, sz, bricks)
	# Stone slope ramp (2 wide, x[13..14]) climbing north from z=19 to z=16.
	for step in 4:
		var rz := 19 - step
		var ry := 11 + step
		for x in [13, 14]:
			_put(edits, x, ry, rz, slope_stone, 1, false)
			for fill_y in range(11, ry):
				_put(edits, x, fill_y, rz, bricks)
	# Platform guard rails on top (cell y=15, sitting on the floor at y=15).
	# North edge: 1-high stone murets between two brick corner posts.
	_put(edits, 10, 15, 12, bricks)
	_put(edits, 14, 15, 12, bricks)
	for x in [11, 12, 13]:
		_put(edits, x, 15, 12, muret_stone, 0)
	# West edge: a wooden muret (z=13); cells z=14..15 on x=10 stay open as a 1-wide
	# lane ending in a 4-block drop off the south edge (gravity / landing demo).
	_put(edits, 10, 15, 13, muret_planks, 1)
	# East edge: stone murets (z 13..14), leaving the ramp landing at z=15 open.
	for z in range(13, 15):
		_put(edits, 14, 15, z, muret_stone, 1)

	# ------------------------------------------------------------------
	# Zone 3 - Murs (thin wall enclosure), x[10..14], z[5..10].
	# Thin walls run along X with turns=0, along Z with turns=1.
	# ------------------------------------------------------------------
	var corners := [Vector2i(10, 5), Vector2i(14, 5), Vector2i(10, 10), Vector2i(14, 10)]
	for y in range(11, 14):
		for corner in corners:
			_put(edits, corner.x, y, corner.y, bricks)
		# North wall z=5: solid at x=11, doorway opening at x=12..13.
		_put(edits, 11, y, 5, wall_stone, 0)
		# South wall z=10: solid at x=13, doorway opening at x=11..12.
		_put(edits, 13, y, 10, wall_stone, 0)
		# West / east walls.
		for z in range(6, 10):
			_put(edits, 10, y, z, wall_stone, 1)
			_put(edits, 14, y, z, wall_stone, 1)
		# Interior partition at x=12, z[7..9], forcing an S-shaped path.
		for z in range(7, 10):
			_put(edits, 12, y, z, wall_stone, 1)
	# Ore caps on the four corner pillars.
	for corner in corners:
		_put(edits, corner.x, 14, corner.y, ore)
	# Lintels (y=14) above both doorways.
	for x in [11, 12]:
		_put(edits, x, 14, 10, wall_stone, 0)
	for x in [12, 13]:
		_put(edits, x, 14, 5, wall_stone, 0)

	return world.apply_voxel_edits(edits)
