class_name MiniServerPlayers
extends Node
## Example game-layer authoritative player simulation (not part of the framework addon):
## owns one server-side `CharacterBody3D` per player, consumes sanitized input commands
## (`player_input` client messages or direct host input) and pushes authoritative states
## through `VoxelServer.set_player_state` at 20 Hz. Clients never set their position; they
## predict locally and reconcile against these states.

const SNAPSHOT_INTERVAL := 0.05

var world: VoxelWorld
var server: VoxelServer

var _bodies: Dictionary = {}
var _inputs: Dictionary = {}
var _snapshot_timer: float = 0.0


func setup(p_world: VoxelWorld, p_server: VoxelServer) -> void:
	_disconnect_server()
	world = p_world
	server = p_server
	clear()
	_snapshot_timer = 0.0
	if server != null:
		server.peer_joined.connect(_on_peer_joined)
		server.peer_left.connect(_on_peer_left)
		server.peer_world_changed.connect(_on_peer_world_changed)
		server.message_received.connect(_on_message)


func clear() -> void:
	for peer_id in _bodies.keys():
		var body = _bodies[peer_id]
		if body != null and is_instance_valid(body):
			body.queue_free()
	_bodies.clear()
	_inputs.clear()


func _disconnect_server() -> void:
	if server == null or not is_instance_valid(server):
		return
	if server.peer_joined.is_connected(_on_peer_joined):
		server.peer_joined.disconnect(_on_peer_joined)
	if server.peer_left.is_connected(_on_peer_left):
		server.peer_left.disconnect(_on_peer_left)
	if server.peer_world_changed.is_connected(_on_peer_world_changed):
		server.peer_world_changed.disconnect(_on_peer_world_changed)
	if server.message_received.is_connected(_on_message):
		server.message_received.disconnect(_on_message)


func has_player(peer_id: int) -> bool:
	return _bodies.has(peer_id)


func get_player_ids() -> Array:
	return _bodies.keys()


func get_body(peer_id: int) -> CharacterBody3D:
	var body = _bodies.get(peer_id)
	return body if body != null and is_instance_valid(body) else null


## Creates (or teleports) the server-side body for `peer_id` from the server player record.
func add_player(peer_id: int, info: Dictionary) -> CharacterBody3D:
	if has_player(peer_id):
		var existing := get_body(peer_id)
		if existing != null:
			return existing
	var body := MiniServerPlayer.new()
	body.name = "ServerPlayer_%d" % peer_id
	body.peer_id = peer_id
	add_child(body)
	var pos_value = info.get("position", Vector3.ZERO)
	var pos: Vector3 = pos_value if pos_value is Vector3 else Vector3.ZERO
	body.global_position = pos
	body.velocity = Vector3.ZERO
	body.yaw = float(info.get("yaw", 0.0))
	body.pitch = float(info.get("pitch", 0.0))
	body.third_person = bool(info.get("third_person", false))
	_bodies[peer_id] = body
	_inputs[peer_id] = MiniPlayerMotion.neutral_input(body.yaw, body.pitch, body.third_person)
	return body


func remove_player(peer_id: int) -> void:
	var body = _bodies.get(peer_id)
	if body != null and is_instance_valid(body):
		body.queue_free()
	_bodies.erase(peer_id)
	_inputs.erase(peer_id)


## Stores the latest sanitized input command for a player (server-side validation).
func submit_input(peer_id: int, input: Dictionary) -> void:
	if not _bodies.has(peer_id):
		return
	_inputs[peer_id] = MiniPlayerMotion.sanitize_input(input)


## Server-side respawn/teleport: moves the authoritative body directly and pushes the state.
func teleport_player(peer_id: int, pos: Vector3, yaw = null, p_broadcast: bool = true) -> bool:
	var body := get_body(peer_id)
	if body == null:
		return false
	body.global_position = pos
	body.velocity = Vector3.ZERO
	if yaw != null:
		var current: Dictionary = (_inputs.get(peer_id, {}) as Dictionary).duplicate(true)
		current["yaw"] = float(yaw)
		_inputs[peer_id] = MiniPlayerMotion.sanitize_input(current)
	if p_broadcast:
		_push_state(peer_id)
	return true


func _on_peer_joined(peer_id: int, info: Dictionary) -> void:
	add_player(peer_id, info)
	_push_state(peer_id)


func _on_peer_left(peer_id: int) -> void:
	remove_player(peer_id)


func _on_peer_world_changed(peer_id: int, _from_world_id: String, _to_world_id: String) -> void:
	if server == null:
		return
	var info: Dictionary = server.get_player(peer_id)
	if info.is_empty():
		return
	var body := get_body(peer_id)
	if body == null:
		add_player(peer_id, info)
	else:
		var pos_value = info.get("position", body.global_position)
		teleport_player(peer_id, pos_value if pos_value is Vector3 else Vector3.ZERO, info.get("yaw", null), false)


func _on_message(peer_id: int, kind: String, data: Variant) -> void:
	if kind == "player_input" and data is Dictionary:
		submit_input(peer_id, data)


func _chunks_loaded_for(body: CharacterBody3D) -> bool:
	if world == null:
		return false
	var chunk_size := float(world.get_chunk_size())
	var p := body.global_position
	for y in [p.y - 0.25, p.y + 0.85]:
		var coord := Vector3i(floori(p.x / chunk_size), floori(float(y) / chunk_size), floori(p.z / chunk_size))
		if not world.is_chunk_loaded(coord):
			return false
	return true


func _push_state(peer_id: int) -> void:
	if server == null or not server.is_running():
		return
	var body := get_body(peer_id)
	if body == null:
		return
	var input: Dictionary = _inputs.get(peer_id, {})
	server.set_player_state(peer_id, {
		"position": body.global_position,
		"velocity": body.velocity,
		"on_floor": body.is_on_floor(),
		"yaw": float(input.get("yaw", body.yaw)),
		"pitch": float(input.get("pitch", body.pitch)),
		"third_person": bool(input.get("third_person", body.third_person)),
	}, true, false)


func _physics_process(delta: float) -> void:
	if server == null or not server.is_running() or _bodies.is_empty():
		return
	_snapshot_timer -= delta
	var push_now := _snapshot_timer <= 0.0
	if push_now:
		_snapshot_timer = SNAPSHOT_INTERVAL
	for peer_key in _bodies.keys():
		var peer_id := int(peer_key)
		var body := get_body(peer_id)
		if body == null:
			continue
		if _chunks_loaded_for(body):
			var input: Dictionary = _inputs.get(peer_id, MiniPlayerMotion.neutral_input(body.yaw, body.pitch, body.third_person))
			body.apply_input(input, delta)
		if push_now:
			_push_state(peer_id)
