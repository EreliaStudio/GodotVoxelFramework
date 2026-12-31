extends SceneTree
## Save/load tests:
##  A. Addon `VoxelSaveStore` + `VoxelServer.export_journal_edits/import_journal_edits`:
##     capture, JSON write/read/list/delete, compatibility, restore into a fresh world with
##     loaded chunks and replay-on-chunk-load.
##  B. Real demo solo session: place a voxel + move player, ask the hidden dedicated server
##     to save (client message -> save_result), load the slot into a fresh hidden server
##     (`--load-save`), verify edits/room/player restored, then return to the main menu.

const TestTerrain = preload("res://tests/fixtures/test_terrain.gd")
const SAVE_DIR := "user://test_save_store"
const DEMO_SLOT := "mp_test_slot"

var _pack: VoxelContentPack
var _terrain_generators: Array = []

var _passed := 0
var _failed := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[save] ok   ", label)
	else:
		_failed += 1
		print("[save] FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _wait_until(predicate: Callable, timeout_ms: int = 20000) -> bool:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < timeout_ms:
		if bool(predicate.call()):
			return true
		await process_frame
	return bool(predicate.call())


func _remove_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path.path_join(file_name)))
	for sub in dir.get_directories():
		_remove_dir(path.path_join(sub))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _load_pack() -> VoxelContentPack:
	var pack := VoxelContentPack.new()
	pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	return pack


func _spawn_fixture(extra_args: Array) -> int:
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "res://tests/fixtures/net_fixture.tscn", "--"])
	for arg in extra_args:
		args.append(str(arg))
	return OS.create_process(OS.get_executable_path(), args)


func _wait_json(path: String, timeout_ms: int = 30000) -> Dictionary:
	await _wait_until(func(): return FileAccess.file_exists(path) and FileAccess.get_file_as_string(path).length() > 2, timeout_ms)
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _all_wanted_loaded(world: VoxelWorld) -> bool:
	var wanted: Array = world.get_wanted_chunks()
	if wanted.is_empty():
		return false
	for coord in wanted:
		if not world.is_chunk_loaded(coord):
			return false
	return int(world.get_stats().get("requested_chunks", 0)) == 0 and int(world.get_stats().get("pending_remesh", 0)) == 0


func _make_world(registry: VoxelRegistry, config: Dictionary = {}) -> VoxelWorld:
	var world := VoxelWorld.new()
	world.set_seed(int(config.get("seed", 2026)))
	world.set_chunk_size(int(config.get("chunk_size", 16)))
	world.set_voxel_size(float(config.get("voxel_size", 1.0)))
	world.set_view_distance(int(config.get("view_distance", 0)))
	world.set_vertical_radius(int(config.get("vertical_radius", 0)))
	world.set_worker_threads(1)
	world.set_stream_center(Vector3(8.5, 8.5, 20.5))
	world.set_registry(registry)
	var terrain_gen: VoxelGenerator = TestTerrain.attach_flat(world, _pack, 10)
	terrain_gen.chunk_size = world.get_chunk_size()
	_terrain_generators.append(terrain_gen)
	return world


func _run() -> void:
	_pack = _load_pack()
	var pack := _pack
	var snapshot: Dictionary = pack.build_snapshot(true)
	var registry: VoxelRegistry = snapshot["registry"]
	var pack_hash := VoxelContentPack.hash_directory(pack.pack_dir)
	var edit_a := {"cell": Vector3i(2, 12, 20), "id": 8, "turns": 1, "flip": true}
	var edit_b := {"cell": Vector3i(4, 10, 20), "id": 0, "turns": 0, "flip": false}

	# ------------------------------------------------------------------
	# A. Addon save store + journal export/import.
	# ------------------------------------------------------------------
	_remove_dir(SAVE_DIR)
	var world := _make_world(registry)
	root.add_child(world)
	var loaded := await _wait_until(func(): return _all_wanted_loaded(world), 15000)
	_check(loaded and world.is_chunk_loaded(Vector3i(0, 0, 1)), "source server world generated its chunk (0,0,1)")
	var server := VoxelServer.new()
	server.world = world
	server.pack_hash = pack_hash
	root.add_child(server)
	var port := MiniServerLauncher.pick_free_udp_port()
	_check(server.start(port, {"pack_hash": pack_hash}), "source authoritative server starts")
	var applied := server.apply_edits([edit_a, edit_b, {"cell": Vector3i(0, 12, 20), "id": 7, "turns": 2, "flip": false}])
	_check(applied == 3 and server.get_journal_edit_count() == 3 and server.get_revision() == 1, "server edits are journaled with one revision")
	var primary := {"id": 1, "name": "Héro Test", "position": Vector3(4.5, 12.0, 20.5), "yaw": 1.15, "pitch": -0.2, "third_person": true}
	var data := VoxelSaveStore.capture(server, primary, {"structure_built": true, "game": "test_game", "difficulty": 3})
	_check(int(data.get("format", 0)) == VoxelSaveStore.FORMAT and str(data.get("pack_hash", "")) == pack_hash and data.get("meta", {}).get("game", "") == "test_game", "capture stores format, pack hash and game metadata")
	var world_cfg: Dictionary = data.get("world", {})
	_check(int(world_cfg.get("seed", 0)) == 2026 and int(world_cfg.get("chunk_size", 0)) == 16 and is_equal_approx(float(world_cfg.get("voxel_size", 0.0)), 1.0), "capture stores world configuration (seed, chunk size, voxel size)")
	_check(int(world_cfg.get("view_distance", -1)) == 0 and int(world_cfg.get("vertical_radius", -1)) == 0 and not world_cfg.has("terrain_profile"), "capture stores streaming config and no legacy terrain profile")
	var encoded: Dictionary = data.get("player", {})
	_check(encoded.get("position") is Array and (encoded.get("position", []) as Array).size() == 3 and is_equal_approx(float(encoded["position"][0]), 4.5), "player position is encoded as a JSON-safe array")
	var edits: Array = data.get("edits", [])
	_check(edits.size() == 3 and edits[0].has("cell") and edits[0]["cell"] is Array and bool((edits[1] as Dictionary).get("flip", false)) and int((edits[1] as Dictionary).get("turns", 0)) == 1, "edit journal exports JSON-friendly cells with orientation/flip")
	_check(VoxelSaveStore.is_compatible(data, pack_hash) and not VoxelSaveStore.is_compatible(data, "other_hash") and not VoxelSaveStore.is_compatible({}, pack_hash), "save compatibility checks format and pack hash")

	var write := VoxelSaveStore.write_slot("Partie 01 / test", data, SAVE_DIR)
	_check(bool(write.get("ok", false)) and str(write.get("slot", "")) == "partie_01_test" and int(write.get("edits", 0)) == 3, "write_slot sanitizes the slot name and writes JSON")
	var read_back := VoxelSaveStore.read_slot("partie_01_test", SAVE_DIR)
	_check(not read_back.is_empty() and int(read_back.get("format", 0)) == 1 and (read_back.get("edits", []) as Array).size() == 3, "read_slot parses the saved JSON")
	var decoded := VoxelSaveStore.decode_player(read_back.get("player", {}))
	_check(decoded.get("position") is Vector3 and (decoded["position"] as Vector3).distance_to(Vector3(4.5, 12.0, 20.5)) < 0.001 and is_equal_approx(float(decoded.get("yaw", 0.0)), 1.15), "decode_player restores Vector3 position and orientation")
	var listed: Array = VoxelSaveStore.list_slots(SAVE_DIR)
	_check(listed.size() == 1 and str(listed[0].get("slot", "")) == "partie_01_test" and int(listed[0].get("edits", 0)) == 3 and bool(listed[0].get("structure_built", false)), "list_slots reports slots with saved time, player and edit count")
	var corrupt_path := ProjectSettings.globalize_path(SAVE_DIR.path_join("corrupt.json"))
	var corrupt_file := FileAccess.open(corrupt_path, FileAccess.WRITE)
	corrupt_file.store_string("{not json")
	corrupt_file.close()
	_check(VoxelSaveStore.read_slot("corrupt", SAVE_DIR).is_empty() and VoxelSaveStore.read_slot("missing", SAVE_DIR).is_empty(), "corrupt and missing slots read as empty")
	_check(VoxelSaveStore.delete_slot("corrupt", SAVE_DIR) and not FileAccess.file_exists(corrupt_path) and not VoxelSaveStore.delete_slot("corrupt", SAVE_DIR), "delete_slot removes files and reports missing slots")
	server.stop()
	world.queue_free()
	await process_frame
	await process_frame

	# Restore into a fresh world with the chunk already loaded (immediate apply).
	var restored_world := _make_world(registry, world_cfg)
	root.add_child(restored_world)
	var restored_loaded := await _wait_until(func(): return _all_wanted_loaded(restored_world), 15000)
	var restored_server := VoxelServer.new()
	restored_server.world = restored_world
	restored_server.pack_hash = pack_hash
	root.add_child(restored_server)
	restored_server.start(MiniServerLauncher.pick_free_udp_port(), {"pack_hash": pack_hash})
	var imported := restored_server.import_journal_edits(read_back.get("edits", []), 5)
	_check(restored_loaded and imported == 3 and restored_server.get_journal_edit_count() == 3 and restored_server.get_revision() == 5, "import_journal_edits restores the journal and revision")
	_check(restored_world.get_voxel(Vector3i(2, 12, 20)) == 8 and restored_world.get_voxel_orientation(Vector3i(2, 12, 20)) == 5 and restored_world.get_voxel(Vector3i(4, 10, 20)) == 0 and restored_world.get_voxel(Vector3i(0, 12, 20)) == 7, "imported edits are applied to already-loaded chunks (ids + packed turns/flip)")
	restored_server.stop()
	restored_world.queue_free()
	await process_frame
	await process_frame

	# Restore before chunks exist: the journal replays on chunk_loaded (like a dedicated load).
	var replay_world := _make_world(registry, world_cfg)
	root.add_child(replay_world)
	var replay_server := VoxelServer.new()
	replay_server.world = replay_world
	replay_server.pack_hash = pack_hash
	root.add_child(replay_server)
	replay_server.start(MiniServerLauncher.pick_free_udp_port(), {"pack_hash": pack_hash})
	replay_server.import_journal_edits(read_back.get("edits", []), 5)
	var replay_loaded := await _wait_until(func(): return _all_wanted_loaded(replay_world), 15000)
	_check(replay_loaded and replay_world.get_voxel(Vector3i(2, 12, 20)) == 8 and replay_world.get_voxel_orientation(Vector3i(2, 12, 20)) == 5 and replay_world.get_voxel(Vector3i(4, 10, 20)) == 0 and replay_world.get_voxel(Vector3i(0, 12, 20)) == 7, "imported journal replays automatically when chunks load after import")
	replay_server.stop()
	replay_world.queue_free()
	await process_frame
	await process_frame

	# ------------------------------------------------------------------
	# A2. Multi-world save capture, world selection and restore.
	# ------------------------------------------------------------------
	var mw_config_a := {"seed": 2026, "chunk_size": 16, "voxel_size": 1.0, "view_distance": 0, "vertical_radius": 0}
	var mw_config_b := {"seed": 7777, "chunk_size": 16, "voxel_size": 1.0, "view_distance": 0, "vertical_radius": 0}
	var mw_world_a := _make_world(registry, mw_config_a)
	var mw_world_b := _make_world(registry, mw_config_b)
	root.add_child(mw_world_a)
	root.add_child(mw_world_b)
	var mw_worlds_loaded := await _wait_until(func(): return _all_wanted_loaded(mw_world_a) and _all_wanted_loaded(mw_world_b), 15000)
	var mw_server := VoxelServer.new()
	mw_server.world = mw_world_a
	mw_server.pack_hash = pack_hash
	root.add_child(mw_server)
	mw_server.register_world("dungeon", mw_world_b)
	mw_server.set_world_spawn("default", Vector3(4.5, 12.0, 20.5))
	mw_server.set_world_spawn("dungeon", Vector3(1.5, 14.0, 22.5))
	mw_server.start(MiniServerLauncher.pick_free_udp_port(), {"pack_hash": pack_hash})
	var mw_edit_a := Vector3i(2, 12, 20)
	var mw_edit_b := Vector3i(1, 14, 22)
	mw_server.apply_edits([{"cell": mw_edit_a, "id": 8, "turns": 0, "flip": false}], "default")
	mw_server.apply_edits([{"cell": mw_edit_b, "id": 9, "turns": 1, "flip": false}], "dungeon")
	mw_server.import_journal_edits([{"cell": Vector3i(3, 14, 22), "id": 7, "turns": 0, "flip": false}], 4, "dungeon")
	mw_server.mark_game_ready({"kind": "default"}, "default")
	mw_server.mark_game_ready({"kind": "dungeon"}, "dungeon")
	var mw_primary := {"id": 1, "name": "Voyageur", "position": Vector3(2.5, 15.0, 22.5), "yaw": 0.3, "world_id": "dungeon"}
	var mw_data := VoxelSaveStore.capture(mw_server, mw_primary, {"game": "multi_world_test", "world_meta": {"dungeon": {"difficulty": 2}}})
	_check(mw_worlds_loaded and mw_data.get("worlds") is Dictionary and VoxelSaveStore.get_world_ids(mw_data) == ["default", "dungeon"], "multi-world capture stores every registered world in save order")
	_check(VoxelSaveStore.get_world_config(mw_data, "default").get("seed", 0) == 2026 and VoxelSaveStore.get_world_config(mw_data, "dungeon").get("seed", 0) == 7777 and VoxelSaveStore.get_world_edits(mw_data, "default").size() == 1 and VoxelSaveStore.get_world_edits(mw_data, "dungeon").size() == 2, "each saved world keeps its own config and edit journal")
	_check(VoxelSaveStore.get_active_world_id(mw_data) == "dungeon" and VoxelSaveStore.get_default_world_id(mw_data) == "default" and VoxelSaveStore.get_world_meta(mw_data, "dungeon").get("difficulty", 0) == 2 and str((mw_data.get("player", {}) as Dictionary).get("world_id", "")) == "dungeon", "multi-world save stores active/default world, per-world meta and player world id")
	var mw_dungeon_entry := VoxelSaveStore.get_world_entry(mw_data, "dungeon")
	_check(int(mw_dungeon_entry.get("revision", 0)) == 4 and bool(mw_dungeon_entry.get("game_ready", false)) and str((mw_dungeon_entry.get("game_ready_meta", {}) as Dictionary).get("kind", "")) == "dungeon" and VoxelSaveStore.get_world_spawn(mw_data, "dungeon").distance_to(Vector3(1.5, 14.0, 22.5)) < 0.001, "world entries restore revision, game-ready metadata and world spawn")
	var mw_selected := VoxelSaveStore.select_world(mw_data, "default")
	var mw_selected_player := VoxelSaveStore.decode_player(mw_selected.get("player", {}))
	_check(not mw_selected.is_empty() and VoxelSaveStore.get_active_world_id(mw_selected) == "default" and str(mw_selected_player.get("world_id", "")) == "default" and (mw_selected_player.position as Vector3).distance_to(Vector3(4.5, 12.0, 20.5)) < 0.001 and VoxelSaveStore.select_world(mw_data, "missing").is_empty(), "select_world switches the active/player world to the target spawn and rejects unknown worlds")
	var mw_slot := "multi_world_save"
	var mw_write := VoxelSaveStore.write_slot(mw_slot, mw_data, SAVE_DIR)
	var mw_read := VoxelSaveStore.read_slot(mw_slot, SAVE_DIR)
	var mw_list_entry: Dictionary = {}
	for entry_variant in VoxelSaveStore.list_slots(SAVE_DIR):
		if str((entry_variant as Dictionary).get("slot", "")) == mw_slot:
			mw_list_entry = entry_variant
	_check(bool(mw_write.get("ok", false)) and int(mw_write.get("worlds", 0)) == 2 and int(mw_write.get("edits", 0)) == 1 and VoxelSaveStore.get_world_ids(mw_read) == ["default", "dungeon"] and int(mw_list_entry.get("worlds", 0)) == 2 and str(mw_list_entry.get("active_world_id", "")) == "dungeon" and (mw_list_entry.get("world_ids", []) as Array).size() == 2, "multi-world slots round-trip and list_slots exposes world ids/count/active world")
	var mw_summaries := VoxelSaveStore.get_world_summaries(mw_read)
	_check(mw_summaries.size() == 2 and str(mw_summaries[0].get("id", "")) == "default" and str(mw_summaries[1].get("id", "")) == "dungeon" and bool(mw_summaries[1].get("active", false)) and int(mw_summaries[1].get("edits", 0)) == 2, "get_world_summaries returns per-world rows for world-selection UIs")
	var legacy_data := mw_data.duplicate(true)
	legacy_data.erase("worlds")
	legacy_data.erase("world_order")
	legacy_data.erase("default_world_id")
	legacy_data.erase("active_world_id")
	if legacy_data.get("player") is Dictionary:
		(legacy_data["player"] as Dictionary).erase("world_id")
	(legacy_data["world"] as Dictionary)["terrain_profile"] = {"height": {"base": 4.0}, "plateau": {"enabled": true}}
	var legacy_written := VoxelSaveStore.write_slot("legacy_save", legacy_data, SAVE_DIR)
	var legacy_read := VoxelSaveStore.read_slot("legacy_save", SAVE_DIR)
	_check(bool(legacy_written.get("ok", false)) and VoxelSaveStore.get_world_ids(legacy_read) == ["default"] and VoxelSaveStore.get_world_edits(legacy_read).size() == 1 and VoxelSaveStore.get_active_world_id(legacy_read) == "default", "legacy single-world saves are normalized as a default world on read")
	_check(not (legacy_read.get("world", {}) as Dictionary).has("terrain_profile") and not VoxelSaveStore.get_world_config(legacy_read, "default").has("terrain_profile"), "legacy terrain_profile fields are dropped when old saves are normalized")
	var mw_restore_a := _make_world(registry, VoxelSaveStore.get_world_config(mw_read, "default"))
	var mw_restore_b := _make_world(registry, VoxelSaveStore.get_world_config(mw_read, "dungeon"))
	root.add_child(mw_restore_a)
	root.add_child(mw_restore_b)
	var mw_restore_loaded := await _wait_until(func(): return _all_wanted_loaded(mw_restore_a) and _all_wanted_loaded(mw_restore_b), 15000)
	var mw_restore_server := VoxelServer.new()
	mw_restore_server.world = mw_restore_a
	mw_restore_server.pack_hash = pack_hash
	root.add_child(mw_restore_server)
	mw_restore_server.register_world("dungeon", mw_restore_b)
	mw_restore_server.start(MiniServerLauncher.pick_free_udp_port(), {"pack_hash": pack_hash})
	var mw_report := VoxelSaveStore.restore_all_worlds_into_server(mw_restore_server, mw_read)
	_check(bool(mw_report.get("ok", false)) and int(mw_report.get("restored", 0)) == 2 and mw_restore_server.get_journal_edit_count("default") == 1 and mw_restore_server.get_journal_edit_count("dungeon") == 2 and mw_restore_server.get_revision("dungeon") == 4 and mw_restore_server.get_world_spawn("dungeon").distance_to(Vector3(1.5, 14.0, 22.5)) < 0.001, "restore_all_worlds_into_server restores journals/revisions/spawns into registered worlds")
	_check(bool(mw_restore_server.is_game_ready("default")) and str(mw_restore_server.get_game_ready_meta("dungeon").get("kind", "")) == "dungeon" and mw_restore_a.get_seed() == 2026 and mw_restore_b.get_seed() == 7777, "restored worlds keep their game-ready state/meta and config-driven seeds")
	var mw_restore_single := VoxelSaveStore.restore_world_into_server(mw_restore_server, mw_selected, "default")
	_check(bool(mw_restore_single.get("ok", false)) and mw_restore_server.get_journal_edit_count("default") == 1 and mw_restore_server.get_world_spawn("default").distance_to(Vector3(4.5, 12.0, 20.5)) < 0.001 and mw_restore_a.get_voxel(mw_edit_a) == 8 and mw_restore_b.get_voxel(mw_edit_b) == 9 and mw_restore_b.get_voxel(Vector3i(3, 14, 22)) == 7, "restore_world_into_server imports the selected world and journals replay onto loaded chunks")
	mw_server.stop()
	mw_restore_server.stop()
	mw_world_a.queue_free()
	mw_world_b.queue_free()
	mw_restore_a.queue_free()
	mw_restore_b.queue_free()
	await process_frame
	await process_frame

	# ------------------------------------------------------------------
	# B. Full demo flow: solo -> edit/move -> client-requested save -> load -> menu.
	# ------------------------------------------------------------------
	var demo_path := ProjectSettings.globalize_path(VoxelSaveStore.DEFAULT_DIR.path_join(DEMO_SLOT + ".json"))
	if FileAccess.file_exists(demo_path):
		DirAccess.remove_absolute(demo_path)
	var scene: PackedScene = load("res://examples/mini_minecraft/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await process_frame
	_check(str(main.get("_state")) == "main_menu" and (main.get("_main_menu") as Control).visible, "demo main scene starts on the project-skeleton main menu")
	main.call("start_solo_game", "")
	var first_ready := await _wait_until(func(): return bool(main.get("_spawn_ready")), 30000)
	var client1: VoxelClient = main.get("_net_client")
	var world1: VoxelWorld = main.get("world")
	var launcher: MiniServerLauncher = main.get("_server_launcher")
	var first_pid := launcher.pid if launcher != null else 0
	_check(first_ready and client1 != null and client1.is_joined() and first_pid > 0, "solo button launches the hidden dedicated server and joins as a real client")
	var edit_cell := Vector3i(3, 12, 25)
	client1.request_voxel_edit(edit_cell, 8, 0, false)
	var edit_seen := await _wait_until(func(): return world1.get_voxel(edit_cell) == 8, 10000)
	_check(edit_seen, "player edit intent is applied on the hidden server and broadcast back")
	var game_player: CharacterBody3D = main.get("player")
	var spawn_before: Vector3 = game_player.global_position
	game_player.teleport(Vector3(4.5, 11.2, 25.5))
	await create_timer(0.7).timeout
	_check(game_player.global_position.distance_to(spawn_before) < 1.6, "a client-side teleport is corrected back by the authoritative server (%.2f m from spawn)" % game_player.global_position.distance_to(spawn_before))
	Input.action_press("ui_up")
	for _i in 45:
		await physics_frame
	Input.action_release("ui_up")
	await create_timer(0.5).timeout
	var probe_pos: Vector3 = game_player.global_position
	_check(probe_pos.distance_to(spawn_before) > 0.8, "real movement input moves the player on the authoritative server (moved %.2f m)" % probe_pos.distance_to(spawn_before))
	game_player.set("yaw", 1.15)
	game_player.call("apply_look")
	await create_timer(0.35).timeout
	var save_requested: bool = main.call("request_save_game", DEMO_SLOT)
	var saved_on_disk := await _wait_until(func(): return FileAccess.file_exists(demo_path), 10000)
	_check(save_requested and saved_on_disk, "client save request reaches the hidden server which writes the save slot on disk")
	await process_frame
	await process_frame
	var saved := VoxelSaveStore.read_slot(DEMO_SLOT)
	var saved_pack_hash := str(main.get("_pack_hash"))
	_check(VoxelSaveStore.is_compatible(saved, saved_pack_hash) and int(saved.get("format", 0)) == 1, "server save uses the current pack hash and save format")
	_check((saved.get("edits", []) as Array).size() == 1 and bool(saved.get("meta", {}).get("structure_built", false)), "save journals only authoritative player edits (spawn prefabs are generated, not journaled) and keeps the structure flag")
	var saved_player := VoxelSaveStore.decode_player(saved.get("player", {}))
	var saved_pos: Vector3 = saved_player.get("position", Vector3.ZERO)
	_check(saved_pos.distance_to(probe_pos) < 1.0 and saved_pos.distance_to(spawn_before) > 0.5 and is_equal_approx(float(saved_player.get("yaw", 0.0)), 1.15), "save stores the server-simulated player position and yaw from the dedicated server (%s)" % str(saved_pos))

	var load_ok: bool = main.call("load_save_game", DEMO_SLOT)
	_check(load_ok and not bool(main.get("_spawn_ready")), "load_save_game validates the slot and immediately resets the session")
	var second_ready := await _wait_until(func(): return bool(main.get("_spawn_ready")), 30000)
	var client2: VoxelClient = main.get("_net_client")
	var world2: VoxelWorld = main.get("world")
	_check(second_ready and client2 != null and client2.is_joined(), "saved slot loads into a fresh hidden server and client reconnects")
	_check(launcher.pid > 0 and launcher.pid != first_pid, "loading starts a new dedicated server process with --load-save")
	_check(client2.get_spawn().distance_to(saved_pos) < 0.8, "welcome spawn comes from the saved player position")
	_check(world2.get_voxel(edit_cell) == 8, "saved player edit is restored in the loaded authoritative world")
	_check(world2.get_voxel(Vector3i(-5, 10, 10)) == 7 and world2.get_voxel(Vector3i(-8, 12, 10)) == 8, "generated spawn-room prefab blocks are present after save load (floor planks + brick wall)")
	await create_timer(0.4).timeout
	_check(game_player.global_position.distance_to(saved_pos) < 1.0 and is_equal_approx(float(game_player.get("yaw")), 1.15), "player respawns at the saved position and yaw after load (%s)" % str(game_player.global_position))

	# Return to the main menu: saves list is refreshed and offers the slot.
	main.call("_on_main_menu_button_pressed")
	await process_frame
	_check(str(main.get("_state")) == "main_menu" and (main.get("_main_menu") as Control).visible, "pause menu can return to the project-skeleton main menu")
	var saves_box: VBoxContainer = main.get("_main_menu_saves_box")
	var save_listed := false
	if saves_box != null:
		for child in saves_box.get_children():
			if child is Button and (child as Button).text.contains(DEMO_SLOT):
				save_listed = true
	_check(save_listed, "main menu save list shows the saved slot for one-click loading")

	# ------------------------------------------------------------------
	# C. Player-hosted (listen) main + real client process + host save.
	# ------------------------------------------------------------------
	var host_out := "/tmp/opencode/save_test_host_carol_%s.json" % str(Time.get_ticks_usec())
	if FileAccess.file_exists(host_out):
		DirAccess.remove_absolute(host_out)
	var host_port := MiniServerLauncher.pick_free_udp_port()
	main.call("start_host_game", host_port)
	var host_ready := await _wait_until(func(): return bool(main.get("_spawn_ready")), 25000)
	var host_server: VoxelServer = main.get("_net_server")
	var host_world: VoxelWorld = main.get("world")
	_check(host_ready and str(main.get("_session_mode")) == "host" and host_server != null and host_server.is_running() and host_server.get_players().has(1), "main menu Héberger starts a player-hosted listen server with host player 1 in this process")
	var carol_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", host_port, "--name", "Carol",
		"--pack-dir", "user://pack", "--position", "8.5,12.5,20.5", "--out", host_out,
		"--edit", "2,12,20,8,0,0", "--watch", "3,12,25,9", "--linger-ms", "1800",
	])
	var carol_joined_host := await _wait_until(func(): return host_server.get_players().size() == 2 and host_server.get_stats().get("chunks_sent", 0) >= 10, 20000)
	_check(carol_pid > 0 and carol_joined_host and host_server.get_peer_ids().size() == 2, "real client subprocess joins the player-hosted main game and receives streamed chunks")
	var host_cell := Vector3i(3, 12, 25)
	host_world.set_voxel_oriented(host_cell, 9, 0, false)
	var carol_edit_on_host := await _wait_until(func(): return host_world.get_voxel(Vector3i(2, 12, 20)) == 8, 15000)
	_check(carol_edit_on_host, "remote client edit intent is applied to the player-hosted authoritative world")
	var proxy_ready := await _wait_until(func(): return (main.get("_remote_proxies") as Dictionary).size() >= 1, 5000)
	_check(proxy_ready, "host process creates a remote player proxy from the replicated client state")
	var carol_result: Dictionary = await _wait_json(host_out, 30000)
	_check(not carol_result.is_empty() and bool(carol_result.get("ok", false)) and bool(carol_result.get("joined", false)), "client completes the handshake against the player-hosted main game (%s)" % str(carol_result.get("error", "")))
	_check(bool((carol_result.get("edit_results", {}).get("2,12,20", {}) as Dictionary).get("ok", false)) and bool((carol_result.get("watch_results", {}).get("3,12,25", {}) as Dictionary).get("ok", false)), "both edit directions replicate between host and client (client edit back + host edit broadcast)")
	_check(int(carol_result.get("chunks_loaded", 0)) >= 20 and bool(carol_result.get("all_wanted_loaded", false)), "player-hosted streaming follows the client and host areas (%d/%d chunks)" % [int(carol_result.get("chunks_loaded", 0)), int(carol_result.get("wanted_chunks", 0))])
	var host_save_slot := "mp_host_test"
	var host_save_path := ProjectSettings.globalize_path(VoxelSaveStore.DEFAULT_DIR.path_join(host_save_slot + ".json"))
	if FileAccess.file_exists(host_save_path):
		DirAccess.remove_absolute(host_save_path)
	var host_auth_pos: Vector3 = host_server.get_player(1).get("position", Vector3.ZERO)
	game_player.teleport(Vector3(60.0, 30.0, 60.0))
	await create_timer(0.7).timeout
	_check(game_player.global_position.distance_to(host_auth_pos) < 1.6, "host client-side teleport is corrected by the in-process authoritative server (%.2f m from authoritative)" % game_player.global_position.distance_to(host_auth_pos))
	var host_sim: MiniServerPlayers = main.get("_server_players")
	var host_tp_ok := host_sim != null and host_sim.teleport_player(1, Vector3(4.5, 11.2, 25.5), 0.75)
	game_player.set("yaw", 0.75)
	game_player.call("apply_look")
	await create_timer(0.7).timeout
	_check(host_tp_ok and game_player.global_position.distance_to(Vector3(4.5, 11.1, 25.5)) < 1.0, "server-side teleport converges the predicted host player (pos %s)" % str(game_player.global_position))
	var host_save_ok: bool = main.call("request_save_game", host_save_slot)
	var host_saved := VoxelSaveStore.read_slot(host_save_slot)
	var host_saved_player := VoxelSaveStore.decode_player(host_saved.get("player", {}))
	var host_saved_pos: Vector3 = host_saved_player.get("position", Vector3.ZERO)
	_check(host_save_ok and not host_saved.is_empty() and host_saved_pos.distance_to(Vector3(4.5, 11.1, 25.5)) < 0.8 and is_equal_approx(float(host_saved_player.get("yaw", 0.0)), 0.75), "player-hosted save writes locally from the server-side player state with host world/config/journal (%s)" % str(host_saved_pos))
	_check(int(host_saved.get("format", 0)) == 1 and bool(host_saved.get("meta", {}).get("structure_built", false)) and (host_saved.get("edits", []) as Array).size() == 2 and host_saved.get("meta", {}).get("host_name", "") != "", "host save contains the host + client edit journal and host metadata (spawn prefabs stay generated)")
	await create_timer(0.2).timeout
	if carol_pid > 0 and OS.is_process_running(carol_pid):
		OS.kill(carol_pid)
	if FileAccess.file_exists(host_out):
		DirAccess.remove_absolute(host_out)
	if FileAccess.file_exists(host_save_path):
		DirAccess.remove_absolute(host_save_path)
	main.call("_on_main_menu_button_pressed")
	await process_frame
	_check(not host_server.is_running() and str(main.get("_state")) == "main_menu", "returning to the main menu stops the player-hosted server cleanly")

	DirAccess.remove_absolute(demo_path)
	_remove_dir(SAVE_DIR)
	main.queue_free()
	await process_frame
	await process_frame
	await create_timer(0.2).timeout

	print("[save] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[save] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
