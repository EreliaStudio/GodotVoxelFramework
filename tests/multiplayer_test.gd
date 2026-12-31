extends SceneTree
## Real ENet multiplayer integration tests:
##  A. dedicated server subprocess (hidden program) + two real clients at different positions:
##     pack handshake, per-player chunk streaming (server union, client remote observers),
##     bidirectional edit replication, events, journal + pack mismatch rejection;
##  B. player-hosted / listen server in-process (local host player + remote client):
##     host world observer 0 + peer observer, client->server edit intent, host edit broadcast,
##     host player state + events, per-peer streaming and journal.

const TestTerrain = preload("res://tests/fixtures/test_terrain.gd")
const FIXTURE_SCENE := "res://tests/fixtures/net_fixture.tscn"
const TMP_DIR := "/tmp/opencode"
const PLAYER_Y := 12.5
const ALICE_POS := Vector3(8.5, PLAYER_Y, 20.5)
const BOB_POS := Vector3(40.5, PLAYER_Y, 20.5)
const ALICE_CELL := Vector3i(2, 12, 20)
const BOB_CELL := Vector3i(36, 13, 20)
const CAROL_POS := Vector3(24.5, PLAYER_Y, 20.5)
const HOST_CELL := Vector3i(1, 12, 20)
const CAROL_CELL := Vector3i(18, 13, 20)

var _passed := 0
var _failed := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[mp] ok   ", label)
	else:
		_failed += 1
		print("[mp] FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}


func _wait_until(predicate: Callable, timeout_ms: int = 20000) -> bool:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < timeout_ms:
		if bool(predicate.call()):
			return true
		await process_frame
	return bool(predicate.call())


func _wait_json(path: String, timeout_ms: int = 30000) -> Dictionary:
	var done := await _wait_until(func(): return FileAccess.file_exists(path) and not _read_json(path).is_empty(), timeout_ms)
	return _read_json(path) if done else {}


func _spawn_fixture(extra_args: Array) -> int:
	var args := PackedStringArray()
	args.append("--headless")
	args.append("--path")
	args.append(ProjectSettings.globalize_path("res://"))
	args.append(FIXTURE_SCENE)
	args.append("--")
	for arg in extra_args:
		args.append(str(arg))
	return OS.create_process(OS.get_executable_path(), args)


func _kill(pid: int) -> void:
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)


func _event_names(events: Array) -> Array:
	var names: Array = []
	for event_variant in events:
		if event_variant is Dictionary:
			names.append(str((event_variant as Dictionary).get("name", "")))
	return names


func _starter_pack() -> VoxelContentPack:
	var pack := VoxelContentPack.new()
	pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	return pack


func _load_registry() -> VoxelRegistry:
	return (_starter_pack().build_snapshot(true) as Dictionary)["registry"]


func _run() -> void:
	var stamp := str(Time.get_ticks_usec())
	var state_file := TMP_DIR.path_join("mp_dedicated_stats_%s.json" % stamp)
	var alice_file := TMP_DIR.path_join("mp_alice_%s.json" % stamp)
	var bob_file := TMP_DIR.path_join("mp_bob_%s.json" % stamp)
	var reject_file := TMP_DIR.path_join("mp_reject_%s.json" % stamp)
	for path in [state_file, alice_file, bob_file, reject_file]:
		_remove(path)

	# ==================================================================
	# A. Dedicated server program + two clients (different areas).
	# ==================================================================
	var launcher := MiniServerLauncher.new()
	launcher.name = "DedicatedLauncher"
	root.add_child(launcher)
	var launched: Dictionary = await launcher.launch_and_wait(0, {
		"scene_path": FIXTURE_SCENE,
		"extra_server_args": ["--stats-file", state_file],
	})
	_check(bool(launched.get("ok", false)), "dedicated server subprocess starts hidden on loopback and writes its ready file (%s)" % str(launched.get("error", "")))
	var port := int(launched.get("port", 0))
	var server_pid := int(launched.get("pid", 0))
	_check(port > 0 and server_pid > 0 and launcher.port == port and not FileAccess.file_exists(str(launcher.ready_file)), "launcher picks a free port, returns the child pid and consumes the ready file")

	var alice_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", port, "--name", "Alice",
		"--position", "8.5,12.5,20.5", "--out", alice_file,
		"--edit", "2,12,20,8,0,0", "--watch", "36,13,20,21", "--linger-ms", "2200",
	])
	var bob_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", port, "--name", "Bob",
		"--position", "40.5,12.5,20.5", "--out", bob_file,
		"--edit", "36,13,20,21,0,0", "--watch", "2,12,20,8", "--linger-ms", "2200",
	])
	_check(alice_pid > 0 and bob_pid > 0, "two real client processes are launched against the dedicated server")

	# Capture live server stats while both clients are connected.
	var live_stats_box := [{}]
	var observed := await _wait_until(func():
		if not FileAccess.file_exists(state_file):
			return false
		var data := _read_json(state_file)
		if data.is_empty():
			return false
		var stats: Dictionary = data.get("stats", {})
		var cells: Dictionary = data.get("edits_cells", {})
		if int(stats.get("authenticated_peers", 0)) >= 2 and int(cells.get("alice", 0)) == 8 and int(cells.get("bob", 0)) == 21:
			live_stats_box[0] = data.duplicate(true)
			return true
		return false
	, 30000)
	var live_stats: Dictionary = live_stats_box[0]
	_check(observed and not live_stats.is_empty(), "dedicated server reports 2 authenticated peers, 2 journaled edits and both edited cells live")

	var alice: Dictionary = await _wait_json(alice_file, 30000)
	var bob: Dictionary = await _wait_json(bob_file, 30000)
	_check(not alice.is_empty() and bool(alice.get("ok", false)) and bool(alice.get("joined", false)), "Alice completes the ENet handshake and loads all wanted chunks (%s)" % str(alice.get("error", "")))
	_check(not bob.is_empty() and bool(bob.get("ok", false)) and bool(bob.get("joined", false)), "Bob completes the ENet handshake and loads all wanted chunks (%s)" % str(bob.get("error", "")))
	_check(bool(alice.get("game_ready", false)) and bool(bob.get("game_ready", false)) and not bool(alice.get("rejected", false)), "clients receive game_ready in the welcome payload")
	_check(int(alice.get("peer_id", 0)) > 1 and int(bob.get("peer_id", 0)) > 1 and int(alice.get("peer_id", 0)) != int(bob.get("peer_id", 0)), "clients get distinct server-assigned peer ids")
	_check(bool(alice.get("all_wanted_loaded", false)) and int(alice.get("chunks_loaded", 0)) >= 10, "Alice's client world has every wanted chunk loaded at exit (%d loaded / %d wanted; hysteresis may keep extra chunks)" % [int(alice.get("chunks_loaded", 0)), int(alice.get("wanted_chunks", 0))])
	_check(bool(bob.get("all_wanted_loaded", false)) and int(bob.get("chunks_loaded", 0)) >= 10, "Bob's client world has every wanted chunk loaded at exit (%d loaded / %d wanted)" % [int(bob.get("chunks_loaded", 0)), int(bob.get("wanted_chunks", 0))])
	_check(int(alice.get("peak_chunks_loaded", 0)) >= 30 and int(bob.get("peak_chunks_loaded", 0)) >= 30 and int(alice.get("peak_wanted_chunks", 0)) >= 30 and int(bob.get("peak_wanted_chunks", 0)) >= 30, "streaming follows BOTH players: while both are connected each client loads own area + remote-player area (peak %d, %d chunks)" % [int(alice.get("peak_chunks_loaded", 0)), int(bob.get("peak_chunks_loaded", 0))])
	_check((alice.get("world_config", {}) as Dictionary).get("seed", -1) == 2026 and int((alice.get("world_config", {}) as Dictionary).get("chunk_size", 0)) == 16, "welcome carries the authoritative world configuration (seed/chunk size)")
	var alice_edit: Dictionary = alice.get("edit_results", {}).get("2,12,20", {})
	var bob_edit: Dictionary = bob.get("edit_results", {}).get("36,13,20", {})
	_check(bool(alice_edit.get("ok", false)) and int(alice_edit.get("id", 0)) == 8, "Alice's edit intent is applied on the server and broadcast back (bricks at 2,12,20)")
	_check(bool(bob_edit.get("ok", false)) and int(bob_edit.get("id", 0)) == 21, "Bob's edit intent is applied on the server and broadcast back (muret at 36,13,20)")
	var alice_watch: Dictionary = alice.get("watch_results", {}).get("36,13,20", {})
	var bob_watch: Dictionary = bob.get("watch_results", {}).get("2,12,20", {})
	_check(bool(alice_watch.get("ok", false)) and bool(bob_watch.get("ok", false)), "edits replicate across players: each client sees the other player's edited voxel")
	_check(int(alice.get("edits_received", 0)) >= 2 and int(bob.get("edits_received", 0)) >= 2, "both clients receive the authoritative edit batches (%d, %d)" % [int(alice.get("edits_received", 0)), int(bob.get("edits_received", 0))])
	_check(_event_names(alice.get("events", [])).has("fixture_ping") and _event_names(bob.get("events", [])).has("fixture_ping"), "client game events are relayed by the server to all clients")
	var bob_players: Dictionary = bob.get("players", {})
	var alice_players: Dictionary = alice.get("players", {})
	_check(bob_players.has(str(int(alice.get("peer_id", 0)))) or alice_players.has(str(int(bob.get("peer_id", 0)))), "clients know about other connected players (remote player snapshot/replication)")
	var seen_other: Dictionary = {}
	if bob_players.has(str(int(alice.get("peer_id", 0)))):
		seen_other = bob_players[str(int(alice.get("peer_id", 0)))]
	elif alice_players.has(str(int(bob.get("peer_id", 0)))):
		seen_other = alice_players[str(int(bob.get("peer_id", 0)))]
	var seen_position_text := str(seen_other.get("position", ""))
	_check(not seen_other.is_empty() and str(seen_other.get("name", "")) in ["Alice", "Bob"] and (seen_position_text.contains("8.5") or seen_position_text.contains("40.5")), "remote player state carries name and position for proxy/streaming")
	var srv_stats: Dictionary = live_stats.get("stats", {})
	var peer_chunks: Dictionary = live_stats.get("peer_chunks", {})
	var observer_counts: Dictionary = live_stats.get("observer_counts", {})
	_check(int(srv_stats.get("players", 0)) == 2 and int(srv_stats.get("journal_edits", 0)) >= 2 and int(srv_stats.get("revision", 0)) >= 2, "server stats: 2 players, revision and edit journal advanced (rev=%s, journal=%s)" % [str(srv_stats.get("revision", 0)), str(srv_stats.get("journal_edits", 0))])
	_check(peer_chunks.size() == 2 and peer_chunks.values().all(func(count): return int(count) >= 10), "per-player interest sets: each peer has its own ~18-chunk observer set (%s)" % str(peer_chunks))
	_check(observer_counts.size() == 2 and (live_stats.get("world", {}) as Dictionary).get("stream_observers", 0) == 3 and int((live_stats.get("world", {}) as Dictionary).get("wanted_chunks", 0)) >= 30, "dedicated world streams the union of both players + persistent anchor observer (%s observers, %s wanted)" % [str((live_stats.get("world", {}) as Dictionary).get("stream_observers", 0)), str((live_stats.get("world", {}) as Dictionary).get("wanted_chunks", 0))])
	_check(int(srv_stats.get("chunks_sent", 0)) >= 60 and int(srv_stats.get("edits_broadcast", 0)) == 2, "server sent streamed chunks (>=60) and broadcast both edits exactly once")

	# Pack hash mismatch is rejected by the same dedicated server.
	var reject_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", port, "--name", "Mismatch",
		"--pack-hash", "0000000000000000000000000000000000000000000000000000000000000000",
		"--expect-reject", "pack_hash_mismatch", "--out", reject_file,
	])
	var rejected: Dictionary = await _wait_json(reject_file, 20000)
	_check(not rejected.is_empty() and bool(rejected.get("rejected", false)) and str(rejected.get("reject_reason", "")) == "pack_hash_mismatch", "client with a mismatched content hash is rejected (pack_hash_mismatch)")
	_check(bool(rejected.get("ok", false)) and str((rejected.get("reject_info", {}) as Dictionary).get("server_hash", "")) == _starter_pack().content_hash(), "rejection includes the server pack hash for the future download/update handshake")
	var still_running := MiniServerLauncher.is_process_alive(server_pid)
	launcher.stop()
	await process_frame
	await process_frame
	_check(still_running and not MiniServerLauncher.is_process_alive(server_pid), "launcher.stop() terminates the dedicated server process")
	_kill(alice_pid)
	_kill(bob_pid)
	_kill(reject_pid)
	launcher.queue_free()
	await process_frame

	# ==================================================================
	# B. Player-hosted (listen) server in this process + remote client.
	# ==================================================================
	var host_file := TMP_DIR.path_join("mp_carol_%s.json" % stamp)
	_remove(host_file)
	var world := VoxelWorld.new()
	world.name = "HostWorld"
	world.set_seed(2026)
	world.set_chunk_size(16)
	world.set_view_distance(1)
	world.set_vertical_radius(1)
	world.set_worker_threads(2)
	world.set_stream_center(ALICE_POS)
	world.set_registry(_load_registry())
	var host_terrain: VoxelGenerator = TestTerrain.attach_flat(world, _starter_pack(), 10)
	root.add_child(world)
	var host_chunks_ready := await _wait_until(func():
		var wanted: Array = world.get_wanted_chunks()
		if wanted.is_empty():
			return false
		for coord in wanted:
			if not world.is_chunk_loaded(coord):
				return false
		return int(world.get_stats().get("requested_chunks", 0)) == 0 and int(world.get_stats().get("pending_remesh", 0)) == 0
	, 20000)
	_check(host_chunks_ready and world.is_chunk_loaded(Vector3i(0, 0, 1)), "host world generator supplies its chunks in-process (no subprocess, listen-server mode)")
	var server := VoxelServer.new()
	server.name = "HostServer"
	server.world = world
	server.pack_hash = _starter_pack().content_hash()
	server.default_spawn = ALICE_POS
	server.server_name = "Listen Host"
	server.server_authoritative_players = false
	root.add_child(server)
	var server_events: Array = []
	server.event_received.connect(func(event_name, data, sender): server_events.append({"name": event_name, "data": data, "sender": sender}))
	var host_port := MiniServerLauncher.pick_free_udp_port()
	var server_started := server.start(host_port, {"pack_hash": server.pack_hash, "chunks_per_tick": 4})
	server.register_local_player({"name": "Host", "position": ALICE_POS, "yaw": 0.0, "skin": "blue"})
	_check(server_started and server.is_running() and server.get_players().has(1), "listen server starts in the host process and registers local host player 1 alongside world observer 0")

	var carol_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", host_port, "--name", "Carol",
		"--position", "24.5,12.5,20.5", "--out", host_file,
		"--edit", "18,13,20,9,0,0", "--watch", "1,12,20,7", "--linger-ms", "2200",
	])
	var carol_joined := await _wait_until(func(): return server.get_peer_ids().size() == 2 and world.is_chunk_loaded(Vector3i(1, 0, 1)), 20000)
	_check(carol_joined, "remote client joins the player-hosted server and its observer streams chunks around it")
	var carol_peer := 0
	for id in server.get_peer_ids():
		if int(id) != 1:
			carol_peer = int(id)
	var separate_observers := await _wait_until(func(): return world.get_observer_chunks(carol_peer).size() >= 10 and world.get_observer_chunks(0).size() >= 10, 10000)
	_check(carol_peer > 1 and separate_observers, "listen server keeps separate observer sets for host (id 0) and remote player (%d)" % carol_peer)
	var carol_world_ready := await _wait_until(func(): return server.get_stats().chunks_sent >= 10, 10000)
	_check(carol_world_ready, "host server streams chunks to the remote client over ENet")
	await process_frame
	await process_frame

	# Host-side authoritative actions: direct world edit, host player state, game event.
	var host_edit_ok := world.set_voxel_oriented(HOST_CELL, 7, 0, false)
	server.set_local_player_state({"position": Vector3(22.5, 12.5, 22.5), "yaw": 0.5})
	server.broadcast_event("host_hello", {"v": 1}, 1)
	_check(host_edit_ok and world.get_voxel(HOST_CELL) == 7, "host edits its authoritative world directly")
	var carol_edit_applied := await _wait_until(func(): return world.get_voxel(CAROL_CELL) == 9, 15000)
	_check(carol_edit_applied, "client edit intent is applied to the host's authoritative world (moss at 18,13,20)")
	_check(server.get_revision() >= 2 and server.get_journal_edit_count() >= 2 and server.get_chunk_journal(Vector3i(0, 0, 1)).size() >= 1 and server.get_chunk_journal(Vector3i(1, 0, 1)).size() >= 1, "host server journals edits per chunk and broadcasts both edits (rev=%d, journal=%d)" % [server.get_revision(), server.get_journal_edit_count()])
	_check(world.get_observer_chunks(0).size() >= 10 and world.get_observer_chunks(carol_peer).size() >= 10, "per-player streaming sets remain distinct around host and Carol")
	var live_host_stats: Dictionary = server.get_stats()
	var live_host_observers := int(world.get_stats().get("stream_observers", 0))
	await process_frame

	var carol: Dictionary = await _wait_json(host_file, 30000)
	_check(not carol.is_empty() and bool(carol.get("ok", false)) and bool(carol.get("joined", false)), "Carol completes join against the player-hosted server (%s)" % str(carol.get("error", "")))
	_check(bool((carol.get("edit_results", {}).get("18,13,20", {}) as Dictionary).get("ok", false)), "Carol receives the broadcast of her own authoritative edit")
	var host_watch: Dictionary = carol.get("watch_results", {}).get("1,12,20", {})
	_check(bool(host_watch.get("ok", false)) and int(host_watch.get("id", 0)) == 7, "host's direct world edit is replicated to the remote client")
	_check(_event_names(carol.get("events", [])).has("host_hello") and _event_names(carol.get("events", [])).has("fixture_ping"), "events flow both ways (server broadcast host_hello + client fixture_ping relayed)")
	var carol_players: Dictionary = carol.get("players", {})
	var host_info: Dictionary = carol_players.get("1", {})
	_check(str(host_info.get("name", "")) == "Host" and is_equal_approx(float(host_info.get("yaw", 0.0)), 0.5) and str(host_info.get("skin", "")) == "blue", "remote client receives host player state updates (name, yaw, skin)")
	_check(int(carol.get("chunks_loaded", 0)) >= 18 and int(carol.get("wanted_chunks", 0)) >= 18 and bool(carol.get("all_wanted_loaded", false)), "client streams chunks around itself and the host player (loaded=%d wanted=%d)" % [int(carol.get("chunks_loaded", 0)), int(carol.get("wanted_chunks", 0))])
	var server_event_names := _event_names(server_events)
	_check(server_event_names.has("fixture_ping") and server_event_names.has("edit_done"), "host server receives client game events (fixture_ping, edit_done)")
	_check(live_host_observers == 2 and int(live_host_stats.get("players", 0)) == 2 and int(live_host_stats.get("authenticated_peers", 0)) == 1, "live listen-server state: local observer + one peer observer, 2 players registered")

	_kill(carol_pid)
	server.stop()
	await process_frame
	_check(not server.is_running(), "listen server stops cleanly")
	host_terrain.detach()
	world.queue_free()
	await process_frame
	await process_frame
	for path in [state_file, alice_file, bob_file, reject_file, host_file]:
		_remove(path)

	# ==================================================================
	# C. Multi-world dedicated server: two worlds in parallel + world switch.
	# ==================================================================
	var multi_stats := TMP_DIR.path_join("mp_multi_stats_%s.json" % stamp)
	var alice_mw_file := TMP_DIR.path_join("mp_alice_mw_%s.json" % stamp)
	var bob_mw_file := TMP_DIR.path_join("mp_bob_mw_%s.json" % stamp)
	for path in [multi_stats, alice_mw_file, bob_mw_file]:
		_remove(path)
	var launcher_mw := MiniServerLauncher.new()
	launcher_mw.name = "DedicatedLauncherMW"
	root.add_child(launcher_mw)
	var launched_mw: Dictionary = await launcher_mw.launch_and_wait(0, {
		"scene_path": FIXTURE_SCENE,
		"extra_server_args": ["--multi-world", "--stats-file", multi_stats],
	})
	_check(bool(launched_mw.get("ok", false)), "dedicated server hosting multiple worlds starts (%s)" % str(launched_mw.get("error", "")))
	var mw_port := int(launched_mw.get("port", 0))
	var mw_server_pid := int(launched_mw.get("pid", 0))
	var alice_mw_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", mw_port, "--name", "AliceMW",
		"--position", "8.5,12.5,20.5", "--out", alice_mw_file,
		"--edit", "2,12,20,8,0,0", "--linger-ms", "2600",
	])
	var bob_mw_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", mw_port, "--name", "BobMW",
		"--position", "8.5,12.5,8.5", "--out", bob_mw_file, "--world-id", "dungeon",
		"--edit", "2,12,20,9,0,0", "--linger-ms", "1600",
		"--switch-world", "default", "--switch-position", "12.5,12.5,20.5",
		"--switch-edit", "3,12,20,22,0,0", "--watch", "2,12,20,8",
	])
	_check(alice_mw_pid > 0 and bob_mw_pid > 0, "two real clients connect to different worlds of the same server")
	var mw_live_box := [{}]
	var mw_live := await _wait_until(func():
		if not FileAccess.file_exists(multi_stats):
			return false
		var data := _read_json(multi_stats)
		if data.is_empty():
			return false
		var stats: Dictionary = data.get("stats", {})
		var journals: Dictionary = data.get("world_journals", {})
		var cells: Dictionary = data.get("world_cells", {})
		if int(stats.get("authenticated_peers", 0)) >= 2 and int(stats.get("worlds", 0)) == 2 and int(journals.get("default", 0)) >= 1 and int(journals.get("dungeon", 0)) >= 1 and int(cells.get("dungeon", 0)) == 9:
			mw_live_box[0] = data.duplicate(true)
			return true
		return false
	, 30000)
	var mw_live_stats: Dictionary = mw_live_box[0]
	_check(mw_live and (mw_live_stats.get("world_ids", []) as Array).has("default") and (mw_live_stats.get("world_ids", []) as Array).has("dungeon"), "server reports two registered worlds with independent journals/cells")
	var alice_mw: Dictionary = await _wait_json(alice_mw_file, 30000)
	var bob_mw: Dictionary = await _wait_json(bob_mw_file, 30000)
	_check(bool(alice_mw.get("ok", false)) and str(alice_mw.get("world_id", "")) == "default" and int((alice_mw.get("world_config", {}) as Dictionary).get("seed", -1)) == 2026, "Alice joins the default world and receives its config (seed 2026)")
	var mw_infos: Array = alice_mw.get("world_infos", [])
	var mw_info_ids: Array = []
	for info_variant in mw_infos:
		if info_variant is Dictionary:
			mw_info_ids.append(str((info_variant as Dictionary).get("id", "")))
	_check(mw_infos.size() == 2 and mw_info_ids.has("default") and mw_info_ids.has("dungeon"), "clients receive the world catalogue (world_infos) for world selection")
	_check(bool(bob_mw.get("ok", false)) and str(bob_mw.get("world_id", "")) == "dungeon" and int((bob_mw.get("world_config", {}) as Dictionary).get("seed", -1)) == 7777, "Bob joins the dungeon world in parallel and receives its own config (seed 7777)")
	_check(bool((bob_mw.get("edit_results", {}).get("2,12,20", {}) as Dictionary).get("ok", false)), "Bob edits his dungeon world while Alice edits the default world")
	_check(bool(bob_mw.get("switched", false)) and str(bob_mw.get("world_id_after_switch", "")) == "default" and int((bob_mw.get("world_config_after_switch", {}) as Dictionary).get("seed", -1)) == 2026, "Bob switches from dungeon to default and receives the new world config")
	_check(bool(bob_mw.get("switch_all_wanted", false)) and int(bob_mw.get("switch_loaded", 0)) >= 10 and int(bob_mw.get("switch_wanted", 0)) >= 10, "after switching worlds the client streams the target world chunks (%d/%d)" % [int(bob_mw.get("switch_loaded", 0)), int(bob_mw.get("switch_wanted", 0))])
	_check(bool((bob_mw.get("watch_results", {}).get("2,12,20", {}) as Dictionary).get("ok", false)), "world switch transfers the target world edit journal (Bob sees Alice's default-world edit)")
	_check(bool(bob_mw.get("switch_edit_ok", false)) and int(bob_mw.get("switch_edit_value", 0)) == 22, "the switched client edits the target world and receives its authoritative broadcast")
	await create_timer(0.5).timeout
	var mw_final := _read_json(multi_stats)
	var mw_journals: Dictionary = mw_final.get("world_journals", {})
	var mw_cells: Dictionary = mw_final.get("world_cells", {})
	_check(int(mw_journals.get("default", 0)) == 2 and int(mw_journals.get("dungeon", 0)) == 1 and int(mw_cells.get("default", 0)) == 8 and int(mw_cells.get("dungeon", 0)) == 9, "journals and voxel cells stay isolated per world (default 2 edits/cell 8, dungeon 1 edit/cell 9)")
	launcher_mw.stop()
	await process_frame
	await process_frame
	_kill(alice_mw_pid)
	_kill(bob_mw_pid)
	launcher_mw.queue_free()
	await process_frame
	for path in [multi_stats, alice_mw_file, bob_mw_file]:
		_remove(path)

	# ==================================================================
	# D. Server-authoritative player state transport (`server_authoritative_players`):
	#    client hello position + player_state packets are ignored; the game pushes states
	#    through `set_player_state`, broadcast to all clients including the owner.
	# ==================================================================
	var auth_file := TMP_DIR.path_join("mp_auth_%s.json" % stamp)
	_remove(auth_file)
	var auth_world := VoxelWorld.new()
	auth_world.name = "AuthWorld"
	auth_world.set_seed(2026)
	auth_world.set_chunk_size(16)
	auth_world.set_view_distance(1)
	auth_world.set_vertical_radius(1)
	auth_world.set_worker_threads(1)
	auth_world.set_stream_center(ALICE_POS)
	auth_world.set_registry(_load_registry())
	var auth_terrain: VoxelGenerator = TestTerrain.attach_flat(auth_world, _starter_pack(), 10)
	root.add_child(auth_world)
	var auth_chunks_ready := await _wait_until(func():
		var wanted: Array = auth_world.get_wanted_chunks()
		if wanted.is_empty():
			return false
		for coord in wanted:
			if not auth_world.is_chunk_loaded(coord):
				return false
		return int(auth_world.get_stats().get("requested_chunks", 0)) == 0
	, 20000)
	_check(auth_chunks_ready, "authoritative player-state test world chunks are ready")
	var auth_server := VoxelServer.new()
	auth_server.name = "AuthServer"
	auth_server.world = auth_world
	auth_server.pack_hash = _starter_pack().content_hash()
	auth_server.default_spawn = ALICE_POS
	auth_server.server_authoritative_players = true
	root.add_child(auth_server)
	var auth_port := MiniServerLauncher.pick_free_udp_port()
	var auth_started := auth_server.start(auth_port, {"pack_hash": auth_server.pack_hash, "chunks_per_tick": 4})
	var auth_client_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", auth_port, "--name", "AuthClient",
		"--position", "10.5,12.5,22.5", "--out", auth_file, "--linger-ms", "2400",
	])
	var auth_peer_box := [0]
	var auth_joined := await _wait_until(func():
		for id in auth_server.get_peer_ids():
			auth_peer_box[0] = int(id)
		return int(auth_peer_box[0]) > 0 and int(auth_server.get_stats().get("chunks_sent", 0)) >= 10
	, 20000)
	var auth_peer := int(auth_peer_box[0])
	await create_timer(0.9).timeout
	var auth_info: Dictionary = auth_server.get_player(auth_peer)
	var auth_pos = auth_info.get("position", Vector3.ZERO)
	_check(auth_started and auth_joined and auth_pos is Vector3 and (auth_pos as Vector3).distance_to(ALICE_POS) < 0.01 and is_equal_approx(float(auth_info.get("yaw", -1.0)), 0.0), "authoritative server ignores client hello position and client player_state packets (spawn at world spawn, yaw 0)")
	var auth_pushed := auth_server.set_player_state(auth_peer, {"position": Vector3(9.5, 12.5, 20.5), "yaw": 0.75, "pitch": -0.1, "third_person": true})
	var auth_pushed_info: Dictionary = auth_server.get_player(auth_peer)
	var auth_pushed_pos = auth_pushed_info.get("position", Vector3.ZERO)
	_check(auth_pushed and auth_pushed_pos is Vector3 and (auth_pushed_pos as Vector3).distance_to(Vector3(9.5, 12.5, 20.5)) < 0.01 and is_equal_approx(float(auth_pushed_info.get("yaw", 0.0)), 0.75) and bool(auth_pushed_info.get("third_person", false)), "set_player_state updates the server player table and stream observer")
	var auth_result: Dictionary = await _wait_json(auth_file, 30000)
	var auth_local_pos_text := str(auth_result.get("local_state_position", ""))
	_check(bool(auth_result.get("ok", false)) and int(auth_result.get("local_state_updates", 0)) >= 1 and is_equal_approx(float(auth_result.get("local_state_yaw", 0.0)), 0.75) and bool(auth_result.get("local_state_third_person", false)) and auth_local_pos_text.contains("9.5"), "client receives its own authoritative state via local_player_state_updated/get_local_player_state (position, yaw, third_person)")
	var auth_players: Dictionary = auth_result.get("players", {})
	_check(not auth_players.has(str(auth_peer)), "the local player's authoritative state is not registered as a remote player/observer on its own client")
	_kill(auth_client_pid)
	auth_server.stop()
	auth_terrain.detach()
	auth_world.queue_free()
	await process_frame
	await process_frame
	_remove(auth_file)

	print("[mp] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[mp] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
