class_name MiniCutsceneDirector
extends Node
## Example game-layer client-side cinematic/lock handler: consumes replicated
## `voxel_script` payloads (run by `VoxelScriptRunner` on the authoritative server) and plays
## scripted camera shots + locks local player input while the script requests it. Also used by
## the host process for its local player (via the runner's `script_message` signal).

var player: CharacterBody3D
var local_peer_id: int = 0

var _locked_runs: Dictionary = {}
var _camera: Camera3D
var _camera_active: bool = false
var _camera_run_id: int = 0
var _shots: Array = []
var _shot_index: int = 0
var _shot_time: float = 0.0
var _shots_finished: bool = false


func setup(p_player: CharacterBody3D) -> void:
	player = p_player


func reset() -> void:
	_locked_runs.clear()
	if player != null:
		player.input_locked = false
	_stop_camera()
	local_peer_id = 0


func is_controls_locked() -> bool:
	return not _locked_runs.is_empty()


func is_camera_active() -> bool:
	return _camera_active


func get_cutscene_camera() -> Camera3D:
	return _camera


func handle_message(payload: Dictionary) -> void:
	var phase := str(payload.get("phase", ""))
	var run_id := int(payload.get("run_id", 0))
	var context_value = payload.get("context", {})
	var context: Dictionary = context_value if context_value is Dictionary else {}
	match phase:
		"started":
			if bool(context.get("lock_controls", false)):
				_lock_run(run_id)
		"step":
			if str(payload.get("action", "")) == "camera":
				var params_value = payload.get("params", {})
				if params_value is Dictionary and _targets_local(params_value, context):
					_start_camera(run_id, params_value)
		"finished":
			_unlock_run(run_id)
			if _camera_active and _camera_run_id == run_id:
				_stop_camera()


func _lock_run(run_id: int) -> void:
	if run_id <= 0:
		return
	_locked_runs[run_id] = true
	if player != null:
		player.input_locked = true


func _unlock_run(run_id: int) -> void:
	_locked_runs.erase(run_id)
	if _locked_runs.is_empty() and player != null:
		player.input_locked = false


func _targets_local(params: Dictionary, context: Dictionary) -> bool:
	var target = params.get("target", "all")
	if local_peer_id <= 0:
		return false
	if target is String:
		var text: String = (target as String).strip_edges()
		if text == "all":
			return true
		if text == "invoker":
			return int(context.get("invoker", 0)) == local_peer_id
		if text.is_valid_int():
			return int(text) == local_peer_id
		return false
	if target is int or target is float:
		return int(target) == local_peer_id
	if target is Array:
		for value in target:
			if (value is int or value is float) and int(value) == local_peer_id:
				return true
	return false


static func _to_vec3(value: Variant) -> Variant:
	if value is Vector3:
		return value
	if value is Array and (value as Array).size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return null


func _start_camera(run_id: int, params: Dictionary) -> void:
	var shots_raw = params.get("shots", [])
	if not (shots_raw is Array) or (shots_raw as Array).is_empty():
		return
	var shots: Array = []
	for raw_variant in shots_raw:
		if not (raw_variant is Dictionary):
			continue
		var raw: Dictionary = raw_variant
		var duration := float(raw.get("duration", 1.0))
		if duration <= 0.0 or not is_finite(duration):
			continue
		var from_value = _to_vec3(raw.get("from", null))
		if not (from_value is Vector3):
			continue
		var from: Vector3 = from_value
		var to_value = _to_vec3(raw.get("to", from))
		var to: Vector3 = to_value if to_value is Vector3 else from
		var look_from_value = _to_vec3(raw.get("look_from", raw.get("look_at", null)))
		var look_to_value = _to_vec3(raw.get("look_to", raw.get("look_at", look_from_value)))
		var look_from: Vector3 = look_from_value if look_from_value is Vector3 else (from + Vector3(0.0, 0.0, -1.0))
		var look_to: Vector3 = look_to_value if look_to_value is Vector3 else look_from
		shots.append({
			"duration": duration,
			"from": from,
			"to": to,
			"look_from": look_from,
			"look_to": look_to,
		})
	if shots.is_empty():
		return
	_ensure_camera()
	_shots = shots
	_shot_index = 0
	_shot_time = 0.0
	_shots_finished = false
	_camera_run_id = run_id
	_camera_active = true
	if player != null:
		var player_camera = player.get("camera")
		if player_camera is Camera3D:
			(player_camera as Camera3D).current = false
	if _camera != null:
		_camera.current = true
		_apply_shot(shots[0], 0.0)


func _ensure_camera() -> void:
	if _camera != null and is_instance_valid(_camera):
		return
	_camera = Camera3D.new()
	_camera.name = "CutsceneCamera"
	_camera.fov = 72.0
	_camera.near = 0.05
	_camera.far = 320.0
	add_child(_camera)


func _apply_shot(shot: Dictionary, t: float) -> void:
	if _camera == null:
		return
	var e := smoothstep(0.0, 1.0, clampf(t, 0.0, 1.0))
	var pos: Vector3 = (shot["from"] as Vector3).lerp(shot["to"], e)
	var look: Vector3 = (shot["look_from"] as Vector3).lerp(shot["look_to"], e)
	_camera.global_position = pos
	var dir := look - pos
	if dir.length_squared() > 0.000001:
		var up := Vector3.UP
		if absf(dir.normalized().dot(up)) > 0.999:
			up = Vector3.FORWARD
		_camera.look_at(look, up)


func _stop_camera() -> void:
	if _camera != null and is_instance_valid(_camera):
		_camera.current = false
	if player != null:
		var player_camera = player.get("camera")
		if player_camera is Camera3D:
			(player_camera as Camera3D).current = true
	_shots.clear()
	_shot_index = 0
	_shot_time = 0.0
	_shots_finished = false
	_camera_active = false
	_camera_run_id = 0


func _process(delta: float) -> void:
	if not _camera_active or _shots.is_empty() or _shots_finished:
		return
	_shot_time += delta
	while _shot_index < _shots.size():
		var shot: Dictionary = _shots[_shot_index]
		var duration := float(shot.get("duration", 1.0))
		if _shot_time < duration:
			_apply_shot(shot, _shot_time / duration)
			return
		_apply_shot(shot, 1.0)
		_shot_time -= duration
		_shot_index += 1
	if _shot_index >= _shots.size():
		_shots_finished = true
