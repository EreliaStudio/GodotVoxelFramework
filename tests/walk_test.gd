extends SceneTree
## Physics integration test: the predefined room must be walkable — slope ramp to the
## inverted-slab mezzanine, grand staircase, covered corridor and small raised room.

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
	root.add_child(world)
	var frames := 0
	while frames < 600:
		await process_frame
		frames += 1
		var ready := true
		for coord in PredefinedRoom.required_chunks():
			if not world.is_chunk_loaded(coord):
				ready = false
				break
		if ready:
			break
	var name_to_id: Dictionary = {}
	for id in pack.voxel_defs:
		name_to_id[str(id)] = int(pack.voxel_defs[id].get("registry_id", 0))
	var applied := PredefinedRoom.build(world, name_to_id)
	_check(applied > 1500, "predefined room built (%d voxel edits, %d stream frames)" % [applied, frames])

	var player: CharacterBody3D = CharacterBody3D.new()
	player.set_script(load("res://game/player.gd"))
	root.add_child(player)
	await physics_frame
	await physics_frame

	# Slope ramp to the mezzanine: start east of the ramp on the hall floor, walk west.
	player.teleport(Vector3(2.6, 11.15, 15.0))
	player.set("yaw", PI * 0.5)
	player.call("apply_look")
	player.set_playing(true)
	Input.action_press("ui_up")
	for _i in 170:
		await physics_frame
	Input.action_release("ui_up")
	await physics_frame
	var p1: Vector3 = player.global_position
	_check(p1.y > 14.85 and p1.y < 15.25, "ramp reaches mezzanine height ~15 (y=%.2f)" % p1.y)
	_check(p1.x < -3.2, "player walks up the slope onto the mezzanine (x=%.2f)" % p1.x)

	# Grand staircase + landing + covered corridor + small room: walk north from the hall.
	player.teleport(Vector3(0.0, 11.15, 14.2))
	player.set("yaw", 0.0)
	player.call("apply_look")
	player.velocity = Vector3.ZERO
	Input.action_press("ui_up")
	for _i in 330:
		await physics_frame
	Input.action_release("ui_up")
	await physics_frame
	var p2: Vector3 = player.global_position
	_check(p2.y > 16.8 and p2.y < 17.3, "grand staircase reaches upper floor height ~17 (y=%.2f)" % p2.y)
	_check(p2.z < -4.0, "player crosses the covered corridor into the small room (z=%.2f)" % p2.z)

	print("[walk] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[walk] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
