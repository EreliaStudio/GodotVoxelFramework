extends SceneTree
## Physics integration test: spawn-room prefab walkability (slope ramp, staircase, corridor,
## small room), physics course collisions (walls, murets, stairs, ramp, jump, fall) and
## FPS / TPS camera toggle with SpringArm3D wall collision.

const TestTerrain = preload("res://tests/fixtures/test_terrain.gd")

var _passed := 0
var _failed := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[walk] ok   ", label)
	else:
		_failed += 1
		print("[walk] FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _release_inputs() -> void:
	Input.action_release("ui_up")
	Input.action_release("ui_accept")


func _place(player: CharacterBody3D, pos: Vector3, yaw: float) -> void:
	_release_inputs()
	player.teleport(pos)
	player.set("yaw", yaw)
	player.set("pitch", 0.0)
	player.call("apply_look")


func _walk(player: CharacterBody3D, frames: int) -> void:
	Input.action_press("ui_up")
	for _i in frames:
		await physics_frame
	Input.action_release("ui_up")
	await physics_frame
	await physics_frame


func _run() -> void:
	var pack := VoxelContentPack.new()
	pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	var snap: Dictionary = pack.build_snapshot(true)
	var world := VoxelWorld.new()
	world.set_seed(2026)
	world.set_chunk_size(16)
	world.set_view_distance(2)
	world.set_vertical_radius(2)
	world.set_stream_center(Vector3(0.5, 12.0, 20.5))
	world.set_registry(snap["registry"])
	var terrain_gen: VoxelGenerator = TestTerrain.flat_generator(pack, 10)
	terrain_gen.add_pass(MiniVoxelWorldGenerator.create_spawn_prefabs_pass())
	terrain_gen.chunk_size = 16
	terrain_gen.attach(world)
	root.add_child(world)
	var spawn_prefab_path := MiniVoxelWorldGenerator.PREFAB_DIR.path_join(MiniVoxelWorldGenerator.SPAWN_PREFAB_ID + ".json")
	var course_prefab_path := MiniVoxelWorldGenerator.PREFAB_DIR.path_join(MiniVoxelWorldGenerator.COURSE_PREFAB_ID + ".json")
	var required_chunks := {}
	for coord in TestTerrain.prefab_chunk_coords(spawn_prefab_path, 16):
		required_chunks[coord] = true
	for coord in TestTerrain.prefab_chunk_coords(course_prefab_path, 16):
		required_chunks[coord] = true
	var frames := 0
	while frames < 600:
		await process_frame
		frames += 1
		var ready := true
		for coord in required_chunks.keys():
			if not world.is_chunk_loaded(coord):
				ready = false
				break
		if ready:
			break
	var room_prefab := PrefabStore.load_file(spawn_prefab_path)
	var room_blocks := ((room_prefab.get("data", {}) as Dictionary).get("blocks", []) as Array).size() if bool(room_prefab.get("ok", false)) else 0
	_check(room_blocks > 1500 and world.get_voxel(Vector3i(-8, 11, 10)) == 8, "spawn_room prefab baked at world origin (%d blocks, %d stream frames)" % [room_blocks, frames])
	var course_prefab := PrefabStore.load_file(course_prefab_path)
	var course_blocks := ((course_prefab.get("data", {}) as Dictionary).get("blocks", []) as Array).size() if bool(course_prefab.get("ok", false)) else 0
	_check(course_blocks > 300 and world.get_voxel(Vector3i(11, 11, 25)) == 21, "physics_course prefab baked at world origin (%d blocks)" % course_blocks)

	var player: CharacterBody3D = CharacterBody3D.new()
	player.set_script(load("res://examples/mini_minecraft/player.gd"))
	root.add_child(player)
	await physics_frame
	await physics_frame

	# ------------------------------------------------------------------
	# Predefined room: slope ramp to the mezzanine, stairs + corridor.
	# ------------------------------------------------------------------
	_place(player, Vector3(2.6, 11.15, 15.0), PI * 0.5)
	player.set_playing(true)
	await _walk(player, 170)
	var p1: Vector3 = player.global_position
	_check(p1.y > 14.85 and p1.y < 15.25, "ramp reaches mezzanine height ~15 (y=%.2f)" % p1.y)
	_check(p1.x < -3.2, "player walks up the slope onto the mezzanine (x=%.2f)" % p1.x)

	_place(player, Vector3(0.0, 11.15, 14.2), 0.0)
	await _walk(player, 330)
	var p2: Vector3 = player.global_position
	_check(p2.y > 16.8 and p2.y < 17.3, "grand staircase reaches upper floor height ~17 (y=%.2f)" % p2.y)
	_check(p2.z < -4.0, "player crosses the covered corridor into the small room (z=%.2f)" % p2.z)

	# ------------------------------------------------------------------
	# Physics course - thin walls and doorways.
	# ------------------------------------------------------------------
	_place(player, Vector3(11.5, 11.15, 8.5), PI * 0.5)
	await _walk(player, 80)
	var p3: Vector3 = player.global_position
	_check(p3.x > 10.8 and p3.x < 11.2 and absf(p3.y - 11.0) < 0.25, "thin wall stops the player (x=%.2f, y=%.2f)" % [p3.x, p3.y])

	_place(player, Vector3(11.5, 11.15, 11.5), 0.0)
	await _walk(player, 115)
	var p4: Vector3 = player.global_position
	_check(p4.z < 7.5 and p4.z > 5.4 and absf(p4.y - 11.0) < 0.25, "south doorway lets the player in, north wall stops them (z=%.2f)" % p4.z)

	_place(player, Vector3(12.5, 11.15, 6.6), 0.0)
	await _walk(player, 70)
	var p5: Vector3 = player.global_position
	_check(p5.z < 4.0 and absf(p5.y - 11.0) < 0.3, "north doorway lets the player exit the enclosure (z=%.2f)" % p5.z)

	# ------------------------------------------------------------------
	# Physics course - murets: step over slab, blocked by muret, jump.
	# ------------------------------------------------------------------
	_place(player, Vector3(11.5, 11.15, 28.6), 0.0)
	await _walk(player, 90)
	var p6: Vector3 = player.global_position
	_check(p6.z < 26.4 and p6.z > 25.7 and absf(p6.y - 11.0) < 0.25, "slab curb is stepped over, then the 0.75 muret blocks walking (z=%.2f, y=%.2f)" % [p6.z, p6.y])

	_place(player, Vector3(11.5, 11.15, 26.0), 0.0)
	Input.action_press("ui_up")
	for _i in 8:
		await physics_frame
	Input.action_press("ui_accept")
	for _i in 3:
		await physics_frame
	Input.action_release("ui_accept")
	for _i in 75:
		await physics_frame
	Input.action_release("ui_up")
	await physics_frame
	await physics_frame
	var p7: Vector3 = player.global_position
	_check(p7.z < 24.9 and p7.z > 24.2 and absf(p7.y - 11.0) < 0.3, "jump clears the 0.75 muret, then the 1-block step blocks walking (z=%.2f, y=%.2f)" % [p7.z, p7.y])

	_place(player, Vector3(11.5, 11.15, 24.4), 0.0)
	Input.action_press("ui_up")
	for _i in 6:
		await physics_frame
	Input.action_press("ui_accept")
	for _i in 4:
		await physics_frame
	Input.action_release("ui_accept")
	for _i in 75:
		await physics_frame
	Input.action_release("ui_up")
	await physics_frame
	await physics_frame
	var p7a: Vector3 = player.global_position
	_check(p7a.z < 22.5 and p7a.z > 21.8 and absf(p7a.y - 11.0) < 0.3, "jump climbs the 1-block planks step but not the 2-high wall (z=%.2f, y=%.2f)" % [p7a.z, p7a.y])

	_place(player, Vector3(12.5, 11.15, 20.5), PI)
	await _walk(player, 45)
	var p7b: Vector3 = player.global_position
	_check(p7b.z > 22.5 and p7b.z < 22.8 and absf(p7b.y - 11.0) < 0.3, "2-wide doorway through the tall wall is passable, then the planks step stops the player (z=%.2f)" % p7b.z)

	# ------------------------------------------------------------------
	# Physics course - stairs, ramp, platform rails, drop and landing.
	# ------------------------------------------------------------------
	_place(player, Vector3(11.5, 11.15, 20.5), 0.0)
	await _walk(player, 160)
	var p8: Vector3 = player.global_position
	_check(p8.y > 14.8 and p8.y < 15.25 and p8.z < 14.0 and p8.z > 12.6, "stone stairs climb to the platform and the north muret stops the player (y=%.2f, z=%.2f)" % [p8.y, p8.z])

	_place(player, Vector3(13.5, 11.15, 20.5), 0.0)
	await _walk(player, 160)
	var p9: Vector3 = player.global_position
	_check(p9.y > 14.8 and p9.y < 15.25 and p9.z < 14.0 and p9.z > 12.6, "stone slope ramp climbs to the platform and the north muret stops the player (y=%.2f, z=%.2f)" % [p9.y, p9.z])

	_place(player, Vector3(10.5, 15.15, 14.5), PI)
	await _walk(player, 75)
	var p10: Vector3 = player.global_position
	_check(p10.y > 10.85 and p10.y < 11.3 and p10.z > 17.2, "player falls off the platform drop lane and lands on the floor (y=%.2f, z=%.2f)" % [p10.y, p10.z])

	# ------------------------------------------------------------------
	# FPS / TPS camera toggle.
	# ------------------------------------------------------------------
	_place(player, Vector3(0.5, 11.15, 25.0), 0.0)
	player.call("set_third_person", true)
	_check(player.call("is_third_person"), "third-person mode can be enabled")
	for _i in 12:
		await physics_frame
	var cam: Camera3D = player.camera
	var dz: float = cam.global_position.z - player.global_position.z
	var dy: float = cam.global_position.y - player.global_position.y
	_check(dz > 3.6 and dz < 4.8 and absf(dy - 1.55) < 0.15, "TPS camera sits behind the player at arm length (dz=%.2f, dy=%.2f)" % [dz, dy])
	_check(bool(player.get("_body_visual").visible), "player body is visible in TPS")

	_place(player, Vector3(4.5, 11.15, 16.5), 0.0)
	for _i in 12:
		await physics_frame
	dz = cam.global_position.z - player.global_position.z
	_check(dz > 0.4 and dz < 1.6 and cam.global_position.z < 18.05, "TPS camera is pulled in by the wall behind the player (dz=%.2f, cam z=%.2f)" % [dz, cam.global_position.z])

	var now_tps: bool = player.call("toggle_view")
	_check(not now_tps and not player.call("is_third_person"), "toggle_view switches back to FPS")
	for _i in 10:
		await physics_frame
	var eye: Vector3 = player.call("get_eye_position")
	_check(cam.global_position.distance_to(eye) < 0.08, "FPS camera returns to the player's eyes (dist=%.3f)" % cam.global_position.distance_to(eye))
	_check(not bool(player.get("_body_visual").visible), "player body is hidden in FPS")

	terrain_gen.detach()
	_release_inputs()
	print("[walk] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[walk] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
