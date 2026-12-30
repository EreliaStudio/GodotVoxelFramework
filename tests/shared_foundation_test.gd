extends SceneTree
## Shared-foundation audit tests for games built on the framework (Erelia / Vaylora):
## sharing the same data-only content/models between two game packs, shared model
## mesh/material caches and snapshot spawning, prefab runtime placement/rotation/markers,
## and the configurable terrain profile of VoxelWorld.

var _passed := 0
var _failed := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[shared] ok   ", label)
	else:
		_failed += 1
		print("[shared] FAIL ", label)


func _remove_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in dir.get_directories():
		_remove_dir_recursive(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var dir_erelia := "user://test_shared_erelia"
	var dir_vaylora := "user://test_shared_vaylora"
	var prefab_dir := "user://test_shared_prefabs"
	_remove_dir_recursive(dir_erelia)
	_remove_dir_recursive(dir_vaylora)
	_remove_dir_recursive(prefab_dir)

	# ------------------------------------------------------------------
	# 1. Two games can share the same data-only content pack (models etc.).
	# ------------------------------------------------------------------
	var pack_erelia := VoxelContentPack.load_or_create(dir_erelia)
	var pack_vaylora := VoxelContentPack.load_or_create(dir_vaylora)
	var hash_erelia := pack_erelia.content_hash()
	var hash_vaylora := pack_vaylora.content_hash()
	_check(hash_erelia == hash_vaylora and hash_erelia.length() == 64, "two game packs seeded from the same content have identical content hashes")
	_check(pack_erelia.model_defs.keys().size() == pack_vaylora.model_defs.keys().size() and pack_erelia.part_defs.keys().size() == pack_vaylora.part_defs.keys().size() and pack_erelia.anim_defs.keys().size() == pack_vaylora.anim_defs.keys().size(), "two games share the same model/part/animation libraries")
	var snapshot_erelia := pack_erelia.build_snapshot(true)
	var snapshot_vaylora := pack_vaylora.build_snapshot(true)
	_check(snapshot_erelia["models"].has("golem") and snapshot_vaylora["models"].has("golem") and snapshot_erelia["animations"].has("walk") and snapshot_vaylora["animations"].has("walk"), "shared models and animations are present in both snapshots")

	var erelia_root := Node3D.new()
	erelia_root.name = "EreliaGame"
	root.add_child(erelia_root)
	var vaylora_root := Node3D.new()
	vaylora_root.name = "VayloraGame"
	root.add_child(vaylora_root)
	var cache_erelia: Dictionary = {}
	var cache_vaylora: Dictionary = {}
	var erelia_golem := VoxelModelInstance.new()
	var vaylora_golem := VoxelModelInstance.new()
	erelia_root.add_child(erelia_golem)
	vaylora_root.add_child(vaylora_golem)
	_check(erelia_golem.setup_from_snapshot(snapshot_erelia, "golem", cache_erelia), "VoxelModelInstance.setup_from_snapshot spawns a shared model in game 1")
	_check(vaylora_golem.setup_from_snapshot(snapshot_vaylora, "golem", cache_vaylora), "VoxelModelInstance.setup_from_snapshot spawns the same shared model in game 2")
	_check(erelia_golem.get_element_node("body") != null and erelia_golem.get_joint_node("body", "arm_l") != null and vaylora_golem.get_joint_node("body", "arm_l") != null, "both shared model instances build the same part hierarchy and articulation joints")
	erelia_golem.play("walk", true)
	vaylora_golem.play("walk", true)
	erelia_golem.playing = false
	vaylora_golem.playing = false
	erelia_golem.seek(0.5)
	vaylora_golem.seek(0.5)
	var erelia_arm: Node3D = erelia_golem.get_joint_node("body", "arm_l")
	var vaylora_arm: Node3D = vaylora_golem.get_joint_node("body", "arm_l")
	_check(is_equal_approx(erelia_arm.rotation_degrees.x, vaylora_arm.rotation_degrees.x) and absf(erelia_arm.rotation_degrees.x) > 1.0, "shared animation clips produce identical poses in both games")
	# Material/mesh sharing through the optional cache dictionary.
	var erelia_golem_2 := VoxelModelInstance.new()
	erelia_root.add_child(erelia_golem_2)
	erelia_golem_2.setup_from_snapshot(snapshot_erelia, "golem", cache_erelia)
	_check(cache_erelia.has("body") and cache_erelia.has("@material:body"), "shared mesh and material caches store baked parts and materials")
	var mesh_a := erelia_golem.get_element_node("body").get_node_or_null("Mesh_body") as MeshInstance3D
	var mesh_b := erelia_golem_2.get_element_node("body").get_node_or_null("Mesh_body") as MeshInstance3D
	_check(mesh_a != null and mesh_b != null and mesh_a.mesh == mesh_b.mesh and mesh_a.material_override == mesh_b.material_override, "instances sharing a cache reuse the same mesh and material resources for a model part")
	_check(vaylora_golem.get_element_node("body").get_node_or_null("Mesh_body") != null and not cache_vaylora.has("statue"), "game 2 has its own independent cache")
	_check(not erelia_golem_2.setup_from_snapshot(snapshot_erelia, "unknown_model", cache_erelia) and erelia_golem_2.get_element_node("body") == null, "setup_from_snapshot returns false and clears the instance for unknown model ids")
	var shared_statue := VoxelModelInstance.new()
	erelia_root.add_child(shared_statue)
	_check(shared_statue.setup_from_snapshot(snapshot_erelia, "statue", cache_erelia) and shared_statue.get_element_node(shared_statue.model.get_nodes()[0].get("name", "body")) != null, "other shared models can be spawned from the same snapshot")
	erelia_root.queue_free()
	vaylora_root.queue_free()
	await process_frame

	# ------------------------------------------------------------------
	# 2. Prefab runtime: rotation convention, blocks, markers, world placement.
	# ------------------------------------------------------------------
	var blocks := [
		{"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false},
		{"pos": [1, 0, 0], "id": 20, "turns": 1, "flip": true},
		{"pos": [0, 1, 0], "id": 12, "turns": 2, "flip": false},
	]
	var markers := [
		{"id": 1, "tag": "spawnA", "text": "Spawn joueur", "position": Vector3(0.5, 1.0, 0.5)},
		{"id": 2, "tag": "ChestA", "text": "Coffre de départ", "position": Vector3(2.5, 1.0, 0.5)},
	]
	var saved := PrefabStore.save_prefab("maison_partagee", blocks, markers, prefab_dir)
	_check(bool(saved.get("ok", false)), "prefab store saves a shared prefab for runtime placement")
	_check(PrefabRuntime.transform_cell(Vector3i(1, 2, 0), 0) == Vector3i(1, 2, 0) and PrefabRuntime.transform_cell(Vector3i(1, 2, 0), 1) == Vector3i(0, 2, -1), "PrefabRuntime cell rotation matches Sparkle Y-turn (turns 0/1)")
	_check(PrefabRuntime.transform_cell(Vector3i(1, 2, 0), 2) == Vector3i(-1, 2, 0) and PrefabRuntime.transform_cell(Vector3i(1, 2, 0), 3) == Vector3i(0, 2, 1), "PrefabRuntime cell rotation turns 2/3")
	_check(PrefabRuntime.transform_cell(Vector3i(1, 2, 0), 4) == Vector3i(1, 2, 0) and PrefabRuntime.transform_cell(Vector3i(1, 2, 0), -1) == Vector3i(0, 2, 1), "PrefabRuntime normalizes turns modulo 4")
	var marker_point := Vector3(1.5, 2.0, 0.5)
	_check(PrefabRuntime.transform_position(marker_point, 1).is_equal_approx(Vector3(0.5, 2.0, -0.5)) and PrefabRuntime.transform_position(marker_point, 4).is_equal_approx(marker_point), "PrefabRuntime continuous rotation matches cell rotation for marker points")
	var rotated_block := PrefabRuntime.transform_block(blocks[1], 1)
	_check(rotated_block["pos"] == [0, 0, -1] and int(rotated_block["turns"]) == 2 and bool(rotated_block["flip"]), "transform_block rotates cells and composes orientation (turns + flip)")
	var loaded_prefab := PrefabRuntime.load_prefab("maison_partagee", prefab_dir)
	_check(bool(loaded_prefab.get("ok", false)) and str(loaded_prefab["data"].get("name", "")) == "maison_partagee" and not bool(PrefabRuntime.load_prefab("absent", prefab_dir).get("ok", true)), "load_prefab resolves saved prefabs by id/name and reports missing ones")
	var prefab_data: Dictionary = loaded_prefab["data"]
	var built := PrefabRuntime.build_prefab(prefab_data, Vector3i(10, 5, -3), 1)
	var edits: Array = built["edits"]
	var edit_by_cell := {}
	for edit in edits:
		edit_by_cell[edit["cell"]] = edit
	_check(edits.size() == 3 and prefab_data.get("blocks", []).size() == 3, "build_prefab emits one world edit per prefab block")
	_check(edit_by_cell.has(Vector3i(10, 5, -3)) and int(edit_by_cell[Vector3i(10, 5, -3)]["id"]) == 7 and int(edit_by_cell[Vector3i(10, 5, -3)]["turns"]) == 1, "origin block lands at origin and inherits the structure turn (turns 0+1)")
	_check(edit_by_cell.has(Vector3i(10, 5, -4)) and int(edit_by_cell[Vector3i(10, 5, -4)]["turns"]) == 2 and bool(edit_by_cell[Vector3i(10, 5, -4)]["flip"]), "rotated oriented block composes turns and keeps vertical flip")
	_check(edit_by_cell.has(Vector3i(10, 6, -3)) and int(edit_by_cell[Vector3i(10, 6, -3)]["turns"]) == 3, "elevated block rotates around the prefab origin")
	var built_markers: Array = built["markers"]
	var spawn_markers := PrefabRuntime.find_markers(built_markers, "spawnA")
	var chest_markers := PrefabRuntime.find_markers(built_markers, "ChestA")
	_check(spawn_markers.size() == 1 and chest_markers.size() == 1 and PrefabRuntime.find_markers(built_markers).size() == 2, "find_markers filters transformed markers by tag")
	var spawn_marker: Dictionary = spawn_markers[0]
	var chest_marker: Dictionary = chest_markers[0]
	_check(spawn_marker["position"].is_equal_approx(Vector3(10.5, 6.0, -2.5)) and spawn_marker["text"] == "Spawn joueur" and spawn_marker["tag"] == "spawnA", "marker position is rotated and translated to world space while tag/text are preserved")
	_check(chest_marker["position"].is_equal_approx(Vector3(10.5, 6.0, -4.5)) and chest_marker["cell"] == Vector3i(10, 6, -5), "marker helper exposes the containing world cell")
	_check(built["bounds"].position.is_equal_approx(Vector3(10.0, 5.0, -4.5)) and built["bounds"].size.is_equal_approx(Vector3(1.0, 2.0, 2.5)), "build_prefab computes world bounds from rotated blocks and markers")
	_check(PrefabRuntime.find_marker(built_markers, "ChestA").get("id", 0) == 2 and PrefabRuntime.find_marker(built_markers, "missing").is_empty(), "find_marker returns one marker or an empty dictionary")

	# Apply the shared prefab into a live world chunk.
	var world := VoxelWorld.new()
	world.set_seed(2026)
	world.set_chunk_size(16)
	world.set_view_distance(0)
	world.set_vertical_radius(0)
	world.set_worker_threads(1)
	world.set_stream_center(Vector3(8.5, 12.0, 24.5))
	world.set_registry(snapshot_erelia["registry"])
	root.add_child(world)
	for _frame in 240:
		await process_frame
		if world.is_chunk_loaded(Vector3i(0, 0, 1)) and int(world.get_stats().get("pending_remesh", 0)) == 0 and int(world.get_stats().get("queued_chunks", 0)) == 0:
			break
	_check(world.is_chunk_loaded(Vector3i(0, 0, 1)), "world loads the target chunk for prefab placement")
	var applied := PrefabRuntime.apply_to_world(world, "maison_partagee", Vector3i(10, 12, 22), 1, prefab_dir)
	_check(bool(applied.get("ok", false)) and int(applied.get("applied", 0)) == 3 and int(applied.get("missing", -1)) == 0, "apply_to_world places all prefab blocks into loaded chunks")
	_check(world.get_voxel(Vector3i(10, 12, 22)) == 7 and world.get_voxel_orientation(Vector3i(10, 12, 22)) == 1, "placed prefab block 1 is written with its composed orientation")
	_check(world.get_voxel(Vector3i(10, 12, 21)) == 20 and world.get_voxel_orientation(Vector3i(10, 12, 21)) == 6, "placed rotated+flipped prefab block stores turns|flip bits (2|4=6)")
	_check(world.get_voxel(Vector3i(10, 13, 22)) == 12 and world.get_voxel_orientation(Vector3i(10, 13, 22)) == 3, "placed rotated slab stores orientation bits 3")
	var applied_markers: Array = applied.get("markers", [])
	_check(applied_markers.size() == 2 and PrefabRuntime.find_marker(applied_markers, "spawnA").get("position", Vector3.ZERO).is_equal_approx(Vector3(10.5, 13.0, 22.5)), "apply_to_world returns world-space markers for game logic (spawn/anchors/chests)")
	var missing_placement := PrefabRuntime.apply_to_world(world, prefab_data, Vector3i(500, 12, 500), 0)
	_check(bool(missing_placement.get("ok", false)) and int(missing_placement.get("applied", -1)) == 0 and int(missing_placement.get("missing", 0)) == 3, "blocks in unloaded chunks are reported as missing instead of silently counted")
	# ------------------------------------------------------------------
	# 3. Configurable terrain profile (no demo constants hardcoded for games).
	# ------------------------------------------------------------------
	var profile_world := VoxelWorld.new()
	var default_profile := profile_world.get_terrain_profile()
	_check(default_profile.get("height", {}).get("base", 0.0) == 6.0 and default_profile.get("plateau", {}).get("enabled", false) == true and default_profile.get("trees", {}).get("enabled", false) == true, "default terrain profile exposes the starter terrain settings")
	_check(profile_world.get_terrain_height_at(0, 0) == 10 and profile_world.get_terrain_height_at(200, 200) != 10, "default profile keeps the spawn plateau and procedural terrain outside")
	profile_world.set_terrain_profile({
		"height": {"base": 6.0, "amplitude": 0.0, "min": 2, "max": 30, "octaves": []},
		"layers": {"surface": 6, "subsurface": 9, "fill": 1, "subsurface_depth": 2},
		"trees": {"enabled": false},
		"plateau": {"enabled": false},
	})
	var custom_profile := profile_world.get_terrain_profile()
	_check(custom_profile.get("height", {}).get("base", 0.0) == 6.0 and int(custom_profile.get("height", {}).get("max", 0)) == 30 and (custom_profile.get("height", {}).get("octaves", [1]) as Array).is_empty(), "set_terrain_profile merges partial overrides and exposes the effective profile")
	_check(custom_profile.get("layers", {}).get("surface", 0) == 6 and custom_profile.get("layers", {}).get("subsurface", 0) == 9 and custom_profile.get("layers", {}).get("fill", 0) == 1 and int(custom_profile.get("layers", {}).get("subsurface_depth", 0)) == 2, "terrain layers are data-driven ids and depth")
	_check(custom_profile.get("trees", {}).get("enabled", true) == false and custom_profile.get("plateau", {}).get("enabled", true) == false, "trees and plateau can be disabled per game")
	_check(profile_world.get_terrain_height_at(0, 0) == 6 and profile_world.get_terrain_height_at(123, -456) == 6, "flat custom profile yields the configured base height everywhere")
	var profile_world2 := VoxelWorld.new()
	profile_world2.set_seed(2026)
	profile_world2.set_chunk_size(8)
	profile_world2.set_view_distance(0)
	profile_world2.set_vertical_radius(0)
	profile_world2.set_worker_threads(1)
	profile_world2.set_stream_center(Vector3(4.5, 6.5, 4.5))
	profile_world2.set_registry(snapshot_erelia["registry"])
	profile_world2.set_terrain_profile(custom_profile)
	root.add_child(profile_world2)
	for _frame in 240:
		await process_frame
		if profile_world2.is_chunk_loaded(Vector3i(0, 0, 0)) and int(profile_world2.get_stats().get("pending_remesh", 0)) == 0 and int(profile_world2.get_stats().get("queued_chunks", 0)) == 0:
			break
	_check(profile_world2.is_chunk_loaded(Vector3i(0, 0, 0)) and int(profile_world2.get_stats().get("loaded_chunks", 0)) == 1, "custom terrain profile streams its chunk")
	_check(profile_world2.get_voxel(Vector3i(4, 6, 4)) == 6 and profile_world2.get_voxel(Vector3i(4, 5, 4)) == 9 and profile_world2.get_voxel(Vector3i(4, 3, 4)) == 1, "custom terrain uses configured surface/subsurface/fill ids and depth")
	_check(profile_world2.get_voxel(Vector3i(4, 7, 4)) == 0, "custom flat terrain stops at its configured height")
	var tree_voxels_found := false
	for x in 8:
		for y in 8:
			for z in 8:
				var id := profile_world2.get_voxel(Vector3i(x, y, z))
				if id == 4 or id == 5:
					tree_voxels_found = true
	_check(not tree_voxels_found, "custom terrain profile with trees disabled generates no wood/leaves")
	# Changing the profile triggers a world reload with the new palette.
	profile_world2.set_terrain_profile({
		"height": {"base": 4.0, "amplitude": 0.0, "octaves": []},
		"layers": {"surface": 8, "subsurface": 7, "fill": 1, "subsurface_depth": 1},
		"trees": {"enabled": false},
		"plateau": {"enabled": false},
	})
	for _frame in 240:
		await process_frame
		if profile_world2.is_chunk_loaded(Vector3i(0, 0, 0)) and int(profile_world2.get_stats().get("pending_remesh", 0)) == 0 and int(profile_world2.get_stats().get("queued_chunks", 0)) == 0:
			break
	_check(profile_world2.get_voxel(Vector3i(4, 4, 4)) == 8 and profile_world2.get_voxel(Vector3i(4, 3, 4)) == 7 and profile_world2.get_voxel(Vector3i(4, 5, 4)) == 0, "setting a new terrain profile reloads loaded chunks with the new generation")
	profile_world2.queue_free()
	profile_world.free()
	world.queue_free()
	await process_frame
	await process_frame

	# Cleanup.
	_remove_dir_recursive(dir_erelia)
	_remove_dir_recursive(dir_vaylora)
	_remove_dir_recursive(prefab_dir)

	print("[shared] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[shared] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
