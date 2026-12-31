extends Node
## Headless network fixture used by tests/multiplayer_test.gd.
##  * `--voxel-server` : dedicated authoritative server (world + VoxelServer), writes ready file.
##  * otherwise       : real ENet VoxelClient, performs scripted chunk/edit/player/event probes
##                       and writes a JSON result file (--out).

const TestTerrain = preload("res://tests/fixtures/test_terrain.gd")

var _args: PackedStringArray
var _server: VoxelServer
var _world: VoxelWorld
var _world_dungeon: VoxelWorld
var _world_generators: Array = []
var _ready_file: String = ""
var _stats_file: String = ""
var _parent_pid: int = 0
var _stats_timer: float = 0.0
var _is_server: bool = false
var _started_ms: int = 0
var _peak_tracking: bool = false
var _client_peak_loaded: int = 0
var _client_peak_wanted: int = 0


func _ready() -> void:
	_args = OS.get_cmdline_user_args()
	call_deferred("_start")


func _get_arg(name: String, fallback: String = "") -> String:
	return MiniServerLauncher.get_arg(_args, name, fallback)


func _get_args(name: String) -> Array:
	var values: Array = []
	for i in _args.size():
		if _args[i] == name and i + 1 < _args.size():
			values.append(_args[i + 1])
		elif _args[i].begins_with(name + "="):
			values.append(_args[i].substr(name.length() + 1))
	return values


func _pack_dir() -> String:
	var dir := _get_arg("--pack-dir", "res://starter_pack")
	if dir.begins_with("res://") or dir.begins_with("user://"):
		return ProjectSettings.globalize_path(dir)
	return dir


func _load_pack() -> VoxelContentPack:
	var pack := VoxelContentPack.new()
	pack.load_dir(_pack_dir())
	return pack


func _load_registry() -> VoxelRegistry:
	var snapshot: Dictionary = _load_pack().build_snapshot(true)
	return snapshot["registry"]


func _start() -> void:
	_started_ms = Time.get_ticks_msec()
	if _args.has("--voxel-server"):
		_start_dedicated()
	else:
		await _start_client()


func _start_dedicated() -> void:
	_is_server = true
	_ready_file = _get_arg("--ready-file")
	_stats_file = _get_arg("--stats-file")
	_parent_pid = int(_get_arg("--parent-pid", "0"))
	var port := int(_get_arg("--port", "27100"))
	_world = VoxelWorld.new()
	_world.name = "ServerWorld"
	_world.set_seed(2026)
	_world.set_chunk_size(16)
	_world.set_voxel_size(1.0)
	_world.set_view_distance(1)
	_world.set_vertical_radius(1)
	_world.set_worker_threads(1)
	_world.set_registry(_load_registry())
	_world_generators.append(TestTerrain.attach_flat(_world, _load_pack(), 10))
	_world.set_local_observer_enabled(false)
	_world.set_stream_center(Vector3(8.5, 12.5, 20.5))
	add_child(_world)
	_world.set_stream_observer(1000000, Vector3(8.5, 12.5, 20.5), 1, 1, -500)
	var multi_world := MiniServerLauncher.has_arg(_args, "--multi-world")
	if multi_world:
		_world_dungeon = VoxelWorld.new()
		_world_dungeon.name = "ServerWorldDungeon"
		_world_dungeon.set_seed(7777)
		_world_dungeon.set_chunk_size(16)
		_world_dungeon.set_voxel_size(1.0)
		_world_dungeon.set_view_distance(1)
		_world_dungeon.set_vertical_radius(1)
		_world_dungeon.set_worker_threads(1)
		_world_dungeon.set_registry(_load_registry())
		_world_generators.append(TestTerrain.attach_flat(_world_dungeon, _load_pack(), 10))
		_world_dungeon.set_local_observer_enabled(false)
		_world_dungeon.set_stream_center(Vector3(8.5, 12.5, 8.5))
		add_child(_world_dungeon)
		_world_dungeon.set_stream_observer(1000001, Vector3(8.5, 12.5, 8.5), 1, 1, -500)
	_server = VoxelServer.new()
	_server.name = "Server"
	_server.world = _world
	_server.pack_hash = _content_hash()
	_server.default_spawn = Vector3(8.5, 12.5, 20.5)
	_server.server_name = "Fixture Dedicated"
	# The transport fixture exercises legacy client-authored join positions/player_state.
	_server.server_authoritative_players = false
	add_child(_server)
	_server.event_received.connect(func(_name, _data, _sender): pass)
	if multi_world:
		_server.register_world("dungeon", _world_dungeon)
		_server.set_world_spawn("dungeon", Vector3(8.5, 12.5, 8.5))
	var ok := _server.start(port, {"pack_hash": _content_hash(), "chunks_per_tick": 4})
	if not ok:
		print("[net_fixture] server start failed")
		get_tree().quit(2)
		return
	_server.mark_game_ready({"room": "fixture", "mode": "dedicated"})
	if multi_world:
		_server.mark_game_ready({"mode": "dungeon"}, "dungeon")
	if _ready_file != "":
		var file := FileAccess.open(_ready_file, FileAccess.WRITE)
		if file != null:
			file.store_string("ready %d\n" % port)
	print("[net_fixture] dedicated server ready on port %d" % port)
	_write_stats()


func _content_hash() -> String:
	return VoxelContentPack.hash_directory(_pack_dir())


func _write_stats() -> void:
	if _stats_file == "" or _server == null:
		return
	var observer_chunks: Dictionary = {}
	var observer_counts: Dictionary = {}
	for peer_id in _server.get_peer_ids():
		observer_chunks[str(peer_id)] = _server.get_peer_chunks(int(peer_id)).size()
		observer_counts[str(peer_id)] = _world.get_observer_chunks(int(peer_id)).size()
	var world_journals: Dictionary = {}
	var world_ids: Array = _server.get_world_ids()
	for wid in world_ids:
		world_journals[str(wid)] = _server.get_journal_edit_count(str(wid))
	var dungeon_world := _server.get_world("dungeon")
	var data := {
		"stats": _server.get_stats(),
		"players": _server.get_players(),
		"peer_chunks": observer_chunks,
		"observer_counts": observer_counts,
		"world": _world.get_stats(),
		"world_ids": world_ids,
		"world_journals": world_journals,
		"world_cells": {
			"default": _world.get_voxel(Vector3i(2, 12, 20)),
			"dungeon": dungeon_world.get_voxel(Vector3i(2, 12, 20)) if dungeon_world != null else 0,
		},
		"journal": _server.get_journal_edit_count(),
		"edits_cells": {
			"alice": _world.get_voxel(Vector3i(2, 12, 20)),
			"bob": _world.get_voxel(Vector3i(36, 13, 20)),
		},
	}
	var file := FileAccess.open(_stats_file, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data))


func _process(delta: float) -> void:
	if _is_server:
		_stats_timer -= delta
		if _stats_timer <= 0.0:
			_stats_timer = 0.2
			_write_stats()
		if _parent_pid > 0 and not MiniServerLauncher.is_parent_alive(_parent_pid):
			print("[net_fixture] parent process gone, stopping dedicated server")
			if _server != null:
				_server.stop()
			get_tree().quit(0)
	elif _peak_tracking and _world != null:
		_client_peak_loaded = maxi(_client_peak_loaded, _world.get_loaded_chunks().size())
		_client_peak_wanted = maxi(_client_peak_wanted, _world.get_wanted_chunks().size())


func _wait_until(predicate: Callable, timeout_ms: int = 15000) -> bool:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < timeout_ms:
		if bool(predicate.call()):
			return true
		await get_tree().process_frame
	return bool(predicate.call())


func _parse_vec3_list(text: String, fallback: Vector3) -> Vector3:
	var parts := text.split(",")
	if parts.size() >= 3:
		return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
	return fallback


func _parse_edit_list(text: String) -> Dictionary:
	var parts := text.split(",")
	if parts.size() < 4:
		return {}
	return {
		"cell": Vector3i(int(parts[0]), int(parts[1]), int(parts[2])),
		"id": int(parts[3]),
		"turns": int(parts[4]) if parts.size() > 4 else 0,
		"flip": bool(int(parts[5])) if parts.size() > 5 else false,
	}


func _start_client() -> void:
	var out_file := _get_arg("--out")
	var name := _get_arg("--name", "Client")
	var host := _get_arg("--host", "127.0.0.1")
	var port := int(_get_arg("--port", "27100"))
	var position := _parse_vec3_list(_get_arg("--position"), Vector3(8.5, 12.5, 20.5))
	var bad_hash := _get_arg("--pack-hash", "")
	var actual_hash := _content_hash()
	var pack_hash := bad_hash if bad_hash != "" else actual_hash
	var expect_reject := _get_arg("--expect-reject", "")
	var linger_ms := int(_get_arg("--linger-ms", "900"))
	var result := {
		"ok": false,
		"name": name,
		"host": host,
		"port": port,
		"joined": false,
		"rejected": false,
		"reject_reason": "",
		"events": [],
		"messages": [],
		"edit_results": {},
		"watch_results": {},
		"chunks_loaded": 0,
		"wanted_chunks": 0,
		"chunks_received": 0,
		"edits_received": 0,
		"players": {},
		"peer_id": 0,
		"game_ready": false,
		"local_peer_id": 0,
		"world_config": {},
		"world_id": "default",
		"world_id_after_switch": "",
		"switch_requested": "",
		"switched": false,
		"switch_loaded": 0,
		"switch_wanted": 0,
		"switch_all_wanted": false,
		"switch_edit_ok": false,
		"world_config_after_switch": {},
		"final_state": {},
	}
	_world = VoxelWorld.new()
	_world.name = "ClientWorld"
	_world.set_seed(2026)
	_world.set_chunk_size(16)
	_world.set_voxel_size(1.0)
	_world.set_view_distance(1)
	_world.set_vertical_radius(1)
	_world.set_worker_threads(1)
	_world.set_stream_center(position)
	_world.set_registry(_load_registry())
	add_child(_world)
	var client := VoxelClient.new()
	client.name = "Client"
	client.world = _world
	client.pack_hash = pack_hash
	client.player_name = name
	add_child(client)
	var joined_flag := [false]
	var rejected_flag := [false]
	var failed_flag := [false]
	var closed_flag := [false]
	var reject_info := [{}]
	var client_events: Array = []
	var client_messages: Array = []
	var local_state_updates := [0]
	client.joined.connect(func(_info): joined_flag[0] = true)
	client.rejected.connect(func(info): rejected_flag[0] = true; reject_info[0] = info)
	client.connection_failed.connect(func(): failed_flag[0] = true)
	client.disconnected.connect(func(_reason): closed_flag[0] = true)
	client.game_ready.connect(func(_meta): pass)
	client.event_received.connect(func(event_name, data, sender): client_events.append({"name": event_name, "data": data, "sender": sender}))
	client.message_received.connect(func(kind, data): client_messages.append({"kind": kind, "data": data}))
	client.local_player_state_updated.connect(func(_state): local_state_updates[0] += 1)
	var started := client.start(host, port, {
		"pack_hash": pack_hash,
		"name": name,
		"join_data": {"position": position, "yaw": 0.0, "world_id": _get_arg("--world-id", "default")},
	})
	if not started:
		result["error"] = "client_start_failed"
		_write_result(out_file, result)
		get_tree().quit(0)
		return
	# Wait for handshake outcome.
	await _wait_until(func(): return joined_flag[0] or rejected_flag[0] or failed_flag[0], 15000)
	result["joined"] = joined_flag[0]
	result["rejected"] = rejected_flag[0]
	result["error"] = "connection_failed" if failed_flag[0] else ""
	if bool(rejected_flag[0]):
		result["reject_reason"] = str((reject_info[0] as Dictionary).get("reason", ""))
		result["reject_info"] = reject_info[0]
		result["ok"] = expect_reject != "" and str(result["reject_reason"]) == expect_reject
		_write_result(out_file, result)
		await get_tree().process_frame
		get_tree().quit(0)
		return
	if not bool(joined_flag[0]):
		result["ok"] = expect_reject != ""
		_write_result(out_file, result)
		get_tree().quit(0)
		return
	await get_tree().process_frame
	_client_peak_loaded = _world.get_loaded_chunks().size()
	_client_peak_wanted = _world.get_wanted_chunks().size()
	_peak_tracking = true
	result["peer_id"] = client.get_local_peer_id()
	result["local_peer_id"] = client.get_local_peer_id()
	result["game_ready"] = bool(client.get_stats().get("game_ready", false))
	result["world_id"] = client.get_active_world_id()
	result["world_infos"] = client.get_world_infos()
	result["world_config"] = client.get_welcome().get("world", {})
	# Wait for all currently wanted chunks (real streaming from the server).
	await _wait_until(func():
		var wanted: Array = _world.get_wanted_chunks()
		if wanted.is_empty():
			return false
		for coord in wanted:
			if not _world.is_chunk_loaded(coord):
				return false
		return int(_world.get_stats().get("requested_chunks", 0)) == 0
	, 15000)
	# Send one player state and then run scripted edits/events.
	client.send_player_state({"position": position, "yaw": 0.25})
	client.send_event("fixture_ping", {"name": name, "position": position})
	var edits := _get_args("--edit")
	for edit_text in edits:
		var edit := _parse_edit_list(str(edit_text))
		if edit.is_empty():
			continue
		var cell: Vector3i = edit["cell"]
		var v_id := int(edit["id"])
		var turns := int(edit["turns"])
		var flip := bool(edit["flip"])
		client.request_edits([edit])
		await _wait_until(func():
			return _world.get_voxel(cell) == v_id and _world.get_voxel_orientation(cell) == (posmod(turns, 4) | (4 if flip else 0))
		, 10000)
		result["edit_results"]["%d,%d,%d" % [cell.x, cell.y, cell.z]] = {
			"id": _world.get_voxel(cell),
			"orientation": _world.get_voxel_orientation(cell),
			"expected": v_id,
			"ok": _world.get_voxel(cell) == v_id,
		}
		client.send_event("edit_done", {"name": name, "cell": [cell.x, cell.y, cell.z], "id": v_id})
	var switch_world_arg := _get_arg("--switch-world", "")
	if switch_world_arg != "":
		var switch_pos := _parse_vec3_list(_get_arg("--switch-position", "8.5,12.5,20.5"), Vector3(8.5, 12.5, 20.5))
		var changed_box := [false]
		client.world_changed.connect(func(_info): changed_box[0] = true)
		result["switch_requested"] = switch_world_arg
		client.request_world_switch(switch_world_arg, switch_pos)
		await _wait_until(func(): return changed_box[0], 15000)
		result["switched"] = changed_box[0] and client.get_active_world_id() == switch_world_arg
		await get_tree().create_timer(0.3).timeout
		await _wait_until(func():
			var wanted: Array = _world.get_wanted_chunks()
			if wanted.is_empty():
				return false
			for coord in wanted:
				if not _world.is_chunk_loaded(coord):
					return false
			return int(_world.get_stats().get("requested_chunks", 0)) == 0
		, 15000)
		var switch_wanted: Array = _world.get_wanted_chunks()
		var switch_loaded: Array = _world.get_loaded_chunks()
		result["switch_loaded"] = switch_loaded.size()
		result["switch_wanted"] = switch_wanted.size()
		result["switch_all_wanted"] = switch_wanted.size() > 0 and switch_loaded.size() >= switch_wanted.size()
		result["world_config_after_switch"] = client.get_welcome().get("world", {})
		result["world_id_after_switch"] = client.get_active_world_id()
		var switch_edit_text := _get_arg("--switch-edit", "")
		if switch_edit_text != "":
			var switch_edit := _parse_edit_list(switch_edit_text)
			if not switch_edit.is_empty():
				var sw_cell: Vector3i = switch_edit["cell"]
				var sw_id := int(switch_edit["id"])
				client.request_edits([switch_edit])
				await _wait_until(func(): return _world.get_voxel(sw_cell) == sw_id, 10000)
				result["switch_edit_ok"] = _world.get_voxel(sw_cell) == sw_id
				result["switch_edit_cell"] = "%d,%d,%d" % [sw_cell.x, sw_cell.y, sw_cell.z]
				result["switch_edit_value"] = _world.get_voxel(sw_cell)
	for watch_text in _get_args("--watch"):
		var parts := str(watch_text).split(",")
		if parts.size() < 4:
			continue
		var cell := Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))
		var expected := int(parts[3])
		await _wait_until(func(): return _world.get_voxel(cell) == expected, 12000)
		result["watch_results"]["%d,%d,%d" % [cell.x, cell.y, cell.z]] = {"id": _world.get_voxel(cell), "expected": expected, "ok": _world.get_voxel(cell) == expected}
	# Optional second state update to exercise live per-player streaming/observer updates.
	if MiniServerLauncher.has_arg(_args, "--second-state-yaw"):
		client.send_player_state({"position": position, "yaw": float(_get_arg("--second-state-yaw", "1.25"))})
	# Linger so cross-player edits, events and host state updates arrive.
	var linger_start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - linger_start < linger_ms:
		await get_tree().process_frame
	var wanted_final: Array = _world.get_wanted_chunks()
	var loaded_final: Array = _world.get_loaded_chunks()
	_peak_tracking = false
	result["chunks_loaded"] = loaded_final.size()
	result["wanted_chunks"] = wanted_final.size()
	result["peak_chunks_loaded"] = _client_peak_loaded
	result["peak_wanted_chunks"] = _client_peak_wanted
	result["chunks_received"] = int(client.get_stats().get("chunks_received", 0))
	result["edits_received"] = int(client.get_stats().get("edits_received", 0))
	result["players"] = client.get_players()
	result["events"] = client_events
	result["messages"] = client_messages
	result["game_ready"] = bool(client.get_stats().get("game_ready", false))
	var local_state: Dictionary = client.get_local_player_state()
	result["local_state_updates"] = int(local_state_updates[0])
	result["local_state_yaw"] = float(local_state.get("yaw", -999.0))
	result["local_state_third_person"] = bool(local_state.get("third_person", false))
	result["local_state_position"] = str(local_state.get("position", ""))
	result["final_state"] = client.get_stats()
	result["world_stats"] = _world.get_stats()
	result["all_wanted_loaded"] = loaded_final.size() >= wanted_final.size() and wanted_final.size() > 0
	result["ok"] = bool(joined_flag[0]) and not closed_flag[0] and bool(result["all_wanted_loaded"])
	client.stop("fixture_done")
	_write_result(out_file, result)
	await get_tree().process_frame
	get_tree().quit(0)


func _write_result(out_file: String, result: Dictionary) -> void:
	if out_file == "":
		print("[net_fixture] result: ", JSON.stringify(result))
		return
	var file := FileAccess.open(out_file, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(result, "  "))
	print("[net_fixture] wrote %s ok=%s joined=%s rejected=%s" % [out_file, str(result.get("ok", false)), str(result.get("joined", false)), str(result.get("rejected", false))])
