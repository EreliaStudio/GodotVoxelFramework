extends SceneTree
## Generic script runtime tests (VoxelScriptRunner: data validation, timeline ordering,
## registered actions, context/params, stop/errors, replication payloads) + example game-layer
## integration: data-only scripts in mods/mini_minecraft/scripts, server-side forced movement
## and replicated cinematic camera/lock payloads on a real host session with a real client.

const FIXTURE_SCENE := "res://tests/fixtures/net_fixture.tscn"
const TMP_DIR := "/tmp/opencode"

var _passed := 0
var _failed := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[script] ok   ", label)
	else:
		_failed += 1
		print("[script] FAIL ", label)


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


func _run() -> void:
	# ==================================================================
	# A. Generic VoxelScriptRunner: validation, loading, timeline, actions, errors, stop.
	# ==================================================================
	var runner := VoxelScriptRunner.new()
	root.add_child(runner)
	await process_frame
	var bad_id := VoxelScriptRunner.normalize_script({"format": 1, "steps": [{"at": 0.0, "action": "x"}]})
	var bad_steps := VoxelScriptRunner.normalize_script({"format": 1, "id": "x", "steps": "nope"})
	var bad_duration := VoxelScriptRunner.normalize_script({"format": 1, "id": "x", "duration": 0.1, "steps": [{"at": 1.0, "action": "x"}]})
	_check(not bool(bad_id.get("ok", true)) and not bool(bad_steps.get("ok", true)) and not bool(bad_duration.get("ok", true)) and str(bad_duration.get("error", "")) == "duration is smaller than last step at", "normalize_script rejects missing id, non-array steps and duration shorter than the last step")
	var loaded_mods := runner.load_script_dir("res://mods/mini_minecraft/scripts", true)
	_check(bool(loaded_mods.get("ok", false)) and runner.has_script("spawn_cutscene") and runner.has_script("forced_walk") and runner.get_script_ids() == ["forced_walk", "spawn_cutscene"], "load_script_dir loads the data-only server script files (spawn_cutscene, forced_walk)")

	var events: Array = []
	var mark_handler := func(step: Dictionary, context: Dictionary) -> void:
		events.append({
			"n": int((step.get("params", {}) as Dictionary).get("n", -1)),
			"base": str(context.get("base", "")),
			"invoker": int(context.get("invoker", 0)),
			"elapsed": float(context.get("elapsed", -1.0)),
		})
	var action_registered := runner.register_action("mark", mark_handler)
	var timeline := runner.register_script({
		"format": 1,
		"id": "timeline",
		"context": {"base": "script"},
		"steps": [
			{"at": 0.2, "action": "mark", "params": {"n": 3}},
			{"at": 0.0, "action": "mark", "params": {"n": 1}},
			{"at": 0.1, "action": "mark", "params": {"n": 2}},
		],
	})
	var payloads: Array = []
	runner.script_message.connect(func(payload): payloads.append(payload))
	var finished_runs: Array = []
	runner.script_finished.connect(func(run_id, _script_id): finished_runs.append(run_id))
	var run_id := runner.run_script("timeline", {"invoker": 7, "base": "override"})
	var immediate_ok := action_registered and bool(timeline.get("ok", false)) and run_id > 0 and events.size() == 1 and int(events[0]["n"]) == 1 and str(events[0]["base"]) == "override" and int(events[0]["invoker"]) == 7 and is_equal_approx(float(runner.get_script_definition("timeline").get("duration", 0.0)), 0.2)
	_check(immediate_ok, "run_script fires at=0 steps immediately with merged invocation context overriding script defaults")
	await create_timer(0.13).timeout
	var mid_ok := events.size() == 2 and int(events[1]["n"]) == 2
	await create_timer(0.13).timeout
	_check(mid_ok and events.size() == 3 and int(events[2]["n"]) == 3 and finished_runs.has(run_id) and not runner.has_active_runs(), "timeline steps fire in sorted at-order and the script finishes at its duration")
	var phases: Array = []
	var actions: Array = []
	for payload_variant in payloads:
		if not (payload_variant is Dictionary):
			continue
		var payload: Dictionary = payload_variant
		phases.append(str(payload.get("phase", "")))
		if str(payload.get("phase", "")) == "step":
			actions.append(str(payload.get("action", "")))
	_check(phases == ["started", "step", "step", "step", "finished"] and actions == ["mark", "mark", "mark"] and payloads[0].get("context", {}).get("base", "") == "override", "script_message emits started/step/finished payloads with replicated context and step actions")

	var errors: Array = []
	runner.script_error.connect(func(_run, _script, message): errors.append(message))
	runner.register_script({"format": 1, "id": "unknown_action", "duration": 0.0, "steps": [{"at": 0.0, "action": "does_not_exist"}]})
	var err_run := runner.run_script("unknown_action")
	_check(err_run > 0 and errors.has("unknown_action:does_not_exist") and not runner.has_active_runs(), "an unknown action emits script_error without breaking the run")

	var stopped_payloads: Array = []
	runner.script_message.connect(func(payload): stopped_payloads.append(payload))
	runner.register_script({"format": 1, "id": "long", "duration": 5.0, "steps": [{"at": 0.0, "action": "mark", "params": {"n": 9}}]})
	var long_run := runner.run_script("long")
	var stop_ok := runner.is_running(long_run) and runner.stop_script(long_run)
	var stopped_finish := false
	for payload in stopped_payloads:
		if str(payload.get("phase", "")) == "finished" and int(payload.get("run_id", 0)) == long_run and bool(payload.get("stopped", false)):
			stopped_finish = true
	_check(stop_ok and not runner.has_active_runs() and stopped_finish, "stop_script ends an active run and broadcasts a finished payload with stopped=true")
	runner.queue_free()
	await process_frame

	# ==================================================================
	# B. Example game layer: real host main + real remote client subprocess.
	#    - spawn_cutscene: controls locked + host camera override + replicated to client
	#    - forced_walk: all players moved server-side + replicated state visible to everyone
	# ==================================================================
	var client_out := TMP_DIR.path_join("script_client_%s.json" % str(Time.get_ticks_usec()))
	_remove(client_out)
	var scene: PackedScene = load("res://examples/mini_minecraft/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await process_frame
	var host_port := MiniServerLauncher.pick_free_udp_port()
	main.call("start_host_game", host_port)
	var host_ready := await _wait_until(func(): return bool(main.get("_spawn_ready")), 25000)
	var server_scripts: MiniServerScripts = main.get("_server_scripts")
	var host_server: VoxelServer = main.get("_net_server")
	var server_players: MiniServerPlayers = main.get("_server_players")
	var director: MiniCutsceneDirector = main.get("_cutscene_director")
	var game_player: CharacterBody3D = main.get("player")
	_check(host_ready and server_scripts != null and server_scripts.runner.has_script("spawn_cutscene") and server_scripts.runner.has_script("forced_walk") and server_scripts.runner.has_action("force_move") and server_scripts.runner.has_action("camera"), "host session loads the example server scripts and registers force_move/camera actions")

	var client_pid := _spawn_fixture([
		"--role", "client", "--host", "127.0.0.1", "--port", host_port, "--name", "CutsceneClient",
		"--pack-dir", "user://pack", "--position", "8.5,12.5,20.5", "--out", client_out, "--linger-ms", "6500",
	])
	var peer_box := [0]
	var joined := await _wait_until(func():
		for id in host_server.get_peer_ids():
			if int(id) != VoxelServer.LOCAL_PLAYER_ID:
				peer_box[0] = int(id)
		return int(peer_box[0]) > 0 and host_server.get_players().size() == 2 and int(host_server.get_stats().get("chunks_sent", 0)) >= 20
	, 20000)
	var remote_peer := int(peer_box[0])
	_check(client_pid > 0 and joined, "a real remote client joins the host session before scripts run")

	# Cinematic camera script: lock, host camera override, movement locked, replicated payloads.
	var camera_before: Camera3D = game_player.camera
	var run_cutscene: int = main.call("run_server_script", "spawn_cutscene", {"invoker": VoxelServer.LOCAL_PLAYER_ID})
	await process_frame
	var locked_input: Dictionary = game_player.call("get_input_state")
	_check(run_cutscene > 0 and director.is_controls_locked() and bool(game_player.get("input_locked")) and is_equal_approx(float(locked_input.get("move_x", 1.0)), 0.0) and is_equal_approx(float(locked_input.get("move_z", 1.0)), 0.0), "spawn_cutscene locks local controls (movement inputs zeroed) on the host")
	var cut_cam := director.get_cutscene_camera()
	var cam_start := cut_cam.global_position if cut_cam != null else Vector3.ZERO
	_check(director.is_camera_active() and cut_cam != null and cut_cam.current and not camera_before.current, "spawn_cutscene overrides the host player camera with the cinematic camera")
	await create_timer(0.5).timeout
	var cam_mid := cut_cam.global_position if cut_cam != null else Vector3.ZERO
	_check(cam_mid.distance_to(cam_start) > 0.2, "the cinematic camera follows the scripted shot over time")
	var cutscene_done := await _wait_until(func(): return not server_scripts.runner.has_active_runs(), 6000)
	_check(cutscene_done and not director.is_controls_locked() and not bool(game_player.get("input_locked")) and not director.is_camera_active() and camera_before.current and not cut_cam.current, "finishing the cutscene releases controls and restores the player camera")

	# Forced movement script: server moves ALL players (host local + remote client), visible
	# everywhere through replicated authoritative states and script payloads.
	var host_start: Vector3 = host_server.get_player(VoxelServer.LOCAL_PLAYER_ID).get("position", Vector3.ZERO)
	var remote_start: Vector3 = host_server.get_player(remote_peer).get("position", Vector3.ZERO)
	var run_walk: int = main.call("run_server_script", "forced_walk", {"invoker": VoxelServer.LOCAL_PLAYER_ID})
	await process_frame
	_check(run_walk > 0 and server_players.is_forced(VoxelServer.LOCAL_PLAYER_ID) and server_players.is_forced(remote_peer) and director.is_controls_locked(), "forced_walk starts a server-side forced path for all players and locks controls")
	var forced_done := await _wait_until(func(): return not server_scripts.runner.has_active_runs() and not server_players.is_forced(VoxelServer.LOCAL_PLAYER_ID) and not server_players.is_forced(remote_peer), 5000)
	await create_timer(0.35).timeout
	var host_server_pos = host_server.get_player(VoxelServer.LOCAL_PLAYER_ID).get("position", Vector3.ZERO)
	var remote_server_pos = host_server.get_player(remote_peer).get("position", Vector3.ZERO)
	var host_ok_pos: bool = host_server_pos is Vector3 and absf(host_server_pos.x - 2.5) < 0.7 and absf(host_server_pos.z - 27.0) < 0.7 and host_server_pos.y > 10.5 and host_server_pos.y < 12.0
	var remote_ok_pos: bool = remote_server_pos is Vector3 and absf(remote_server_pos.x - 2.5) < 0.7 and absf(remote_server_pos.z - 27.0) < 0.7 and remote_server_pos.y > 10.5 and remote_server_pos.y < 12.0
	_check(forced_done and host_ok_pos and remote_ok_pos and host_server_pos.distance_to(host_start) > 1.0 and remote_server_pos.distance_to(remote_start) > 1.0, "forced_walk moves both host and remote authoritative players to the scripted endpoint (host=%s remote=%s)" % [str(host_server_pos), str(remote_server_pos)])
	_check(game_player.global_position.distance_to(host_server_pos) < 1.2 and not bool(game_player.get("input_locked")) and not director.is_controls_locked(), "the host's predicted player converges to the server-forced position and control lock is released")

	var client_result: Dictionary = await _wait_json(client_out, 30000)
	var has_cutscene_camera := false
	var has_force_move := false
	var started_scripts: Array = []
	var finished_scripts: Array = []
	for entry_variant in client_result.get("messages", []):
		if not (entry_variant is Dictionary):
			continue
		var entry: Dictionary = entry_variant
		if str(entry.get("kind", "")) != "voxel_script":
			continue
		var payload_value = entry.get("data", {})
		if not (payload_value is Dictionary):
			continue
		var payload: Dictionary = payload_value
		var phase := str(payload.get("phase", ""))
		var script_id := str(payload.get("script_id", ""))
		if phase == "started":
			started_scripts.append(script_id)
		elif phase == "finished":
			finished_scripts.append(script_id)
		elif phase == "step":
			if str(payload.get("action", "")) == "camera" and script_id == "spawn_cutscene":
				has_cutscene_camera = true
			elif str(payload.get("action", "")) == "force_move" and script_id == "forced_walk":
				has_force_move = true
	_check(bool(client_result.get("ok", false)) and started_scripts.has("spawn_cutscene") and started_scripts.has("forced_walk") and finished_scripts.has("spawn_cutscene") and finished_scripts.has("forced_walk") and has_cutscene_camera and has_force_move, "the remote client receives replicated voxel_script lifecycle and camera/force_move step payloads")
	var client_local_pos_text := str(client_result.get("local_state_position", ""))
	_check(client_local_pos_text.contains("2.5") and client_local_pos_text.contains("27"), "the remote client's own authoritative player state follows the server-side forced movement (%s)" % client_local_pos_text)

	main.call("_shutdown_network_session")
	main.queue_free()
	_kill(client_pid)
	await process_frame
	await process_frame
	_remove(client_out)

	print("[script] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[script] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
