class_name MiniServerScripts
extends Node
## Example game-layer server-side script integration (not part of the framework addon):
## wraps the generic `VoxelScriptRunner`, loads data-only scripts from
## `mods/mini_minecraft/scripts/` and registers the game actions (`force_move`, `camera`).
## The script runner is authoritative and replicates every lifecycle/step payload to all
## clients (`voxel_script` custom messages) so scripts are visible to every player.

signal script_message(payload: Dictionary)

const SCRIPT_DIR := "res://mods/mini_minecraft/scripts"

var runner: VoxelScriptRunner
var world: VoxelWorld
var server: VoxelServer
var server_players: MiniServerPlayers
var loaded_script_ids: Array = []
var last_load_result: Dictionary = {}


func _ready() -> void:
	if runner == null:
		runner = VoxelScriptRunner.new()
		runner.name = "Runner"
		add_child(runner)
		runner.script_message.connect(_on_runner_message)


func _on_runner_message(payload: Dictionary) -> void:
	script_message.emit(payload)


func setup(p_world: VoxelWorld, p_server: VoxelServer, p_players: MiniServerPlayers) -> void:
	_ready()
	runner.stop_all()
	world = p_world
	server = p_server
	server_players = p_players
	runner.server = server
	runner.auto_replicate = true
	runner.register_action("force_move", _action_force_move)
	runner.register_action("camera", _action_camera)
	last_load_result = runner.load_script_dir(SCRIPT_DIR, true)
	loaded_script_ids = last_load_result.get("scripts", [])
	if not bool(last_load_result.get("ok", false)):
		push_warning("MiniServerScripts: %s" % str(last_load_result.get("errors", [])))


func stop_all() -> void:
	if runner != null:
		runner.stop_all()


## Runs a registered server-side script; returns the runner id (0 if unknown).
func run_script(script_id: String, context: Dictionary = {}) -> int:
	if runner == null:
		return 0
	return runner.run_script(script_id, context)


func _resolve_targets(target: Variant, context: Dictionary) -> Array:
	var ids: Array = []
	if server == null:
		return ids
	var players: Dictionary = server.get_players()
	if target is String:
		var name: String = (target as String).strip_edges()
		if name == "all":
			for peer_key in players:
				ids.append(int(peer_key))
		elif name == "invoker":
			var invoker := int(context.get("invoker", 0))
			if invoker > 0 and players.has(invoker):
				ids.append(invoker)
		elif name.is_valid_int():
			var peer_id := int(name)
			if players.has(peer_id):
				ids.append(peer_id)
	elif target is int or target is float:
		var peer_id := int(target)
		if players.has(peer_id):
			ids.append(peer_id)
	elif target is Array:
		for value in target:
			if value is int or value is float:
				var peer_id := int(value)
				if players.has(peer_id) and not ids.has(peer_id):
					ids.append(peer_id)
	return ids


static func _to_vec3(value: Variant) -> Variant:
	if value is Vector3:
		return value
	if value is Array and (value as Array).size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return null


func _action_force_move(step: Dictionary, context: Dictionary) -> void:
	if server_players == null:
		return
	var params: Dictionary = step.get("params", {})
	var path: Array = []
	var raw_path = params.get("path", [])
	if raw_path is Array:
		for raw_point in raw_path:
			var point = _to_vec3(raw_point)
			if point is Vector3:
				path.append(point)
	if path.is_empty():
		return
	var duration := float(params.get("duration", 0.0))
	var yaw = params.get("yaw", null)
	for peer_id in _resolve_targets(params.get("target", "all"), context):
		server_players.force_move(int(peer_id), path, duration, yaw)


func _action_camera(_step: Dictionary, _context: Dictionary) -> void:
	# Camera playback is driven by the clients (and the host's local cutscene director) from
	# the replicated script step; the server only validates that the action exists.
	pass
