class_name VoxelServer
extends Node
## Authoritative multiplayer session for a `VoxelWorld`. Runs either inside the player-hosted
## process (listen server: local host player keeps observer 0 and direct world access, remote
## players get observers `peer_id`) or inside a dedicated headless program (set
## `world.local_observer_enabled = false`, add a persistent lobby/spawn observer if desired,
## then `start()`). It answers the pack-hash handshake, streams chunks per player on request
## (throttled), validates/broadcasts voxel edits with a revision + per-chunk journal (replayed
## when the server reloads a chunk), and relays player states and generic game events.

signal started(port: int)
signal stopped
signal peer_joined(peer_id: int, info: Dictionary)
signal peer_left(peer_id: int)
signal peer_rejected(peer_id: int, reason: String)
signal player_state_updated(peer_id: int, state: Dictionary)
signal event_received(event_name: String, data: Variant, sender_peer: int)
signal message_received(peer_id: int, kind: String, data: Variant)
signal chunk_sent(peer_id: int, coord: Vector3i)
signal edit_intent_received(peer_id: int, edits: Array)
signal game_ready(meta: Dictionary)
signal notice(text: String)

const PROTOCOL_VERSION := 1
const MAX_PENDING_CHUNKS := 512
const MAX_EDITS_PER_INTENT := 512
const AUTH_TIMEOUT_MS := 10000
const REJECT_DELAY_MS := 350

var world: VoxelWorld
var port: int = 7777
var max_clients: int = 16
var pack_hash: String = ""
var require_pack_match: bool = true
var protocol_version: int = PROTOCOL_VERSION
var server_name: String = "Voxel Server"
var default_spawn: Vector3 = Vector3(8.5, 16.0, 8.5)
var chunks_per_tick: int = 4
var allow_remote_interest: bool = true
var auto_apply_client_edits: bool = true
## Optional Callable(peer_id, edits) -> bool to veto/filter client edit intents.
var edit_validator: Callable = Callable()
## Optional Callable(peer_id, event_name, data) -> bool to veto client event broadcasts.
var event_policy: Callable = Callable()

var _running: bool = false
var _channel: VoxelNetworkChannel
var _peer: ENetMultiplayerPeer
var _tree: SceneTree
var _players: Dictionary = {}
var _authenticated: Dictionary = {}
var _pending_queues: Dictionary = {}
var _pending_sets: Dictionary = {}
var _pending_ages: Dictionary = {}
var _pending_connected_at: Dictionary = {}
var _pending_reject: Dictionary = {}
var _journal: Dictionary = {}
var _revision: int = 0
var _replaying: bool = false
var _game_ready: bool = false
var _game_ready_meta: Dictionary = {}
var _host_registered: bool = false
var _local_player_state: Dictionary = {}
var _chunks_sent: int = 0
var _edits_broadcast: int = 0
var _rejections: Dictionary = {}
var _process_order_seen: bool = false


func _ready() -> void:
	set_process(true)


func start(p_port: int = 0, p_options: Dictionary = {}) -> bool:
	if _running:
		stop()
	if world == null:
		notice.emit("VoxelServer.start: no world assigned")
		return false
	_tree = get_tree()
	if _tree == null:
		return false
	if p_port > 0:
		port = p_port
	port = int(p_options.get("port", port))
	max_clients = int(p_options.get("max_clients", max_clients))
	pack_hash = str(p_options.get("pack_hash", pack_hash))
	require_pack_match = bool(p_options.get("require_pack_match", require_pack_match))
	server_name = str(p_options.get("server_name", server_name))
	if p_options.has("default_spawn"):
		default_spawn = p_options["default_spawn"]
	if p_options.has("chunks_per_tick"):
		chunks_per_tick = maxi(1, int(p_options["chunks_per_tick"]))
	if p_options.has("allow_remote_interest"):
		allow_remote_interest = bool(p_options["allow_remote_interest"])
	_channel = VoxelNetworkChannel.ensure(_tree)
	if not _channel.c2s_received.is_connected(_on_c2s):
		_channel.c2s_received.connect(_on_c2s)
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(port, max_clients)
	if err != OK:
		notice.emit("VoxelServer: ENet create_server failed on port %d (error %d)" % [port, err])
		_peer = null
		return false
	var api := _channel.get_multiplayer()
	api.set_multiplayer_peer(_peer)
	if not api.peer_connected.is_connected(_on_peer_connected):
		api.peer_connected.connect(_on_peer_connected)
	if not api.peer_disconnected.is_connected(_on_peer_disconnected):
		api.peer_disconnected.connect(_on_peer_disconnected)
	if not world.chunk_loaded.is_connected(_on_world_chunk_loaded):
		world.chunk_loaded.connect(_on_world_chunk_loaded)
	if not world.edits_applied.is_connected(_on_world_edits_applied):
		world.edits_applied.connect(_on_world_edits_applied)
	_players.clear()
	_authenticated.clear()
	_pending_queues.clear()
	_pending_sets.clear()
	_pending_ages.clear()
	_pending_connected_at.clear()
	_pending_reject.clear()
	_journal.clear()
	_revision = 0
	_replaying = false
	_game_ready = false
	_game_ready_meta = {}
	_host_registered = false
	_local_player_state = {}
	_chunks_sent = 0
	_edits_broadcast = 0
	_running = true
	started.emit(port)
	return true


func stop() -> void:
	if not _running:
		return
	_running = false
	if _tree != null:
		var api := _channel.get_multiplayer() if _channel != null else null
		if api != null:
			if api.peer_connected.is_connected(_on_peer_connected):
				api.peer_connected.disconnect(_on_peer_connected)
			if api.peer_disconnected.is_connected(_on_peer_disconnected):
				api.peer_disconnected.disconnect(_on_peer_disconnected)
			if api.has_multiplayer_peer():
				api.set_multiplayer_peer(null)
	if _channel != null and _channel.c2s_received.is_connected(_on_c2s):
		_channel.c2s_received.disconnect(_on_c2s)
	if world != null:
		if world.chunk_loaded.is_connected(_on_world_chunk_loaded):
			world.chunk_loaded.disconnect(_on_world_chunk_loaded)
		if world.edits_applied.is_connected(_on_world_edits_applied):
			world.edits_applied.disconnect(_on_world_edits_applied)
	if _peer != null:
		_peer.close()
		_peer = null
	_players.clear()
	_authenticated.clear()
	_pending_queues.clear()
	_pending_sets.clear()
	_pending_ages.clear()
	_pending_connected_at.clear()
	_pending_reject.clear()
	stopped.emit()


func is_running() -> bool:
	return _running


func get_channels() -> VoxelNetworkChannel:
	return _channel


# ---------------------------------------------------------------------------
# Public session helpers
# ---------------------------------------------------------------------------

## Registers the local host player (peer id 1) for listen-server sessions. Its world stream
## comes from the host world's local observer (id 0); remote clients receive its state.
func register_host(host_name: String = "Host", state: Dictionary = {}) -> void:
	_host_registered = true
	var info := state.duplicate(true)
	info["id"] = 1
	info["name"] = host_name
	if not info.has("position"):
		info["position"] = world.get_stream_center() if world != null else Vector3.ZERO
	_local_player_state = info
	_players[1] = info


func set_local_player_state(state: Dictionary) -> void:
	if not _running:
		return
	if not _host_registered:
		var info := state.duplicate(true)
		if not info.has("name"):
			info["name"] = "Host"
		register_host(str(info.get("name", "Host")), info)
	else:
		var changed := false
		var info: Dictionary = _players.get(1, {})
		for key in state:
			if key == "id":
				continue
			var value = state[key]
			if not info.has(key) or info[key] != value:
				info[key] = value
				changed = true
		_players[1] = info
		_local_player_state = info
		if not changed:
			return
	broadcast("player_state", _players[1], 1)


## Marks the authoritative game state ready (room/course/spawn built) and notifies clients;
## late joiners receive it in their welcome payload.
func mark_game_ready(meta: Dictionary = {}) -> void:
	_game_ready = true
	_game_ready_meta = meta.duplicate(true)
	if _running:
		broadcast("game_ready", _game_ready_meta)
	game_ready.emit(_game_ready_meta)


func is_game_ready() -> bool:
	return _game_ready


func get_game_ready_meta() -> Dictionary:
	return _game_ready_meta.duplicate(true)


func get_players() -> Dictionary:
	return _players.duplicate(true)


func get_player(peer_id: int) -> Dictionary:
	return (_players.get(peer_id, {}) as Dictionary).duplicate(true)


func get_peer_ids() -> Array:
	var ids: Array = []
	for id in _players:
		ids.append(int(id))
	return ids


func get_peer_chunks(peer_id: int) -> Array:
	return world.get_observer_chunks(peer_id) if world != null else []


func get_revision() -> int:
	return _revision


## Drops the edit journal/revision, e.g. after a host reloads its content pack: freshly built
## room/course edits then start a new authoritative revision without replaying stale cells.
func reset_journal() -> void:
	_journal.clear()
	_revision = 0


## Exports every authoritative edit (room/course + player edits) as JSON-friendly entries
## `{cell: [x, y, z], id, turns, flip}`, in deterministic chunk/cell order. Used by saves.
func export_journal_edits() -> Array:
	var result: Array = []
	var coords: Array = _journal.keys()
	coords.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		if a.x != b.x: return a.x < b.x
		if a.y != b.y: return a.y < b.y
		return a.z < b.z
	)
	for coord in coords:
		var cells: Array = (_journal[coord] as Dictionary).keys()
		cells.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
			if a.x != b.x: return a.x < b.x
			if a.y != b.y: return a.y < b.y
			return a.z < b.z
		)
		for cell in cells:
			var edit: Dictionary = _journal[coord][cell]
			var c: Vector3i = cell
			result.append({"cell": [c.x, c.y, c.z], "id": int(edit.get("id", 0)), "turns": int(edit.get("turns", 0)), "flip": bool(edit.get("flip", false))})
	return result


## Restores a saved edit journal (see `export_journal_edits`) silently: no revision bump and
## no broadcast. Chunks already loaded are updated immediately; future chunk loads replay the
## journal through `_on_world_chunk_loaded`. Returns the number of restored edits.
func import_journal_edits(edits: Array, revision: int = 0) -> int:
	var chunk_size := world.get_chunk_size() if world != null else 16
	var count := 0
	for variant in edits:
		if not (variant is Dictionary):
			continue
		var edit: Dictionary = variant
		if not edit.has("id"):
			continue
		var cell := Vector3i.ZERO
		var cell_value = edit.get("cell")
		if cell_value is Vector3i:
			cell = cell_value
		elif cell_value is Array and cell_value.size() >= 3:
			cell = Vector3i(int(cell_value[0]), int(cell_value[1]), int(cell_value[2]))
		else:
			continue
		var id := int(edit.get("id", 0))
		if id < 0:
			continue
		var clean := {"cell": cell, "id": id, "turns": 0 if id == 0 else posmod(int(edit.get("turns", 0)), 4), "flip": false if id == 0 else bool(edit.get("flip", false))}
		var coord := _chunk_coord_for(cell, chunk_size)
		if not _journal.has(coord):
			_journal[coord] = {}
		(_journal[coord] as Dictionary)[cell] = clean
		count += 1
	if revision > _revision:
		_revision = revision
	if world != null:
		_replaying = true
		for coord in _journal.keys():
			if world.is_chunk_loaded(coord):
				var chunk_edits: Array = []
				for cell in _journal[coord]:
					chunk_edits.append((_journal[coord][cell] as Dictionary).duplicate(true))
				world.apply_voxel_edits(chunk_edits)
		_replaying = false
	return count


func get_journal_edit_count() -> int:
	var count := 0
	for coord in _journal:
		count += (_journal[coord] as Dictionary).size()
	return count


func get_chunk_journal(coord: Vector3i) -> Array:
	var result: Array = []
	if _journal.has(coord):
		for cell in _journal[coord]:
			result.append((_journal[coord][cell] as Dictionary).duplicate(true))
	return result


func get_stats() -> Dictionary:
	return {
		"running": _running,
		"port": port,
		"pack_hash": pack_hash,
		"authenticated_peers": _authenticated.size(),
		"players": _players.size(),
		"revision": _revision,
		"journal_edits": get_journal_edit_count(),
		"chunks_sent": _chunks_sent,
		"edits_broadcast": _edits_broadcast,
		"game_ready": _game_ready,
	}


## Broadcasts an arbitrary message to authenticated clients (kind "message" on the wire).
func broadcast_message(kind: String, data: Variant = null, except_peer: int = 0) -> void:
	broadcast("message", {"kind": kind, "data": data}, except_peer)


## Broadcasts a game event to clients and emits `event_received` locally too.
func broadcast_event(event_name: String, data: Variant = null, sender_peer: int = 0) -> void:
	if _running and not event_name.is_empty():
		broadcast("event", {"name": event_name, "data": data, "sender": sender_peer}, 0)
	event_received.emit(event_name, data, sender_peer)


func broadcast(kind: String, payload: Variant, except_peer: int = 0) -> void:
	if not _running or _channel == null:
		return
	for peer_id in _authenticated:
		if int(peer_id) == 1 or int(peer_id) == except_peer:
			continue
		VoxelNetworkChannel.send_to_peer(_channel, int(peer_id), kind, payload, true)


func send_to(peer_id: int, kind: String, payload: Variant, reliable: bool = true) -> bool:
	if not _running or not _authenticated.has(peer_id) or peer_id == 1:
		return false
	return VoxelNetworkChannel.send_to_peer(_channel, peer_id, kind, payload, reliable) == OK


## Applies edits server-side (journals + broadcasts them through `edits_applied`).
func apply_edits(edits: Array) -> int:
	if world == null:
		return 0
	return world.apply_voxel_edits(edits)


func disconnect_peer(peer_id: int, reason: String = "kicked") -> void:
	if _pending_reject.has(peer_id):
		return
	_pending_reject[peer_id] = {
		"deadline": Time.get_ticks_msec() + REJECT_DELAY_MS,
		"reason": reason,
	}


# ---------------------------------------------------------------------------
# Transport callbacks
# ---------------------------------------------------------------------------

func _on_peer_connected(peer_id: int) -> void:
	if not _running or peer_id == 1:
		return
	_pending_connected_at[peer_id] = Time.get_ticks_msec()


func _on_peer_disconnected(peer_id: int) -> void:
	if not _running:
		return
	var was_authenticated := _authenticated.has(peer_id)
	_authenticated.erase(peer_id)
	_players.erase(peer_id)
	_pending_queues.erase(peer_id)
	_pending_sets.erase(peer_id)
	_pending_connected_at.erase(peer_id)
	_pending_reject.erase(peer_id)
	_rejections.erase(peer_id)
	if world != null:
		world.remove_stream_observer(peer_id)
	if was_authenticated:
		broadcast("player_left", {"id": peer_id})
		peer_left.emit(peer_id)


func _on_c2s(peer_id: int, kind: String, payload: Variant) -> void:
	if not _running or peer_id == 1:
		return
	match kind:
		"hello":
			if not _authenticated.has(peer_id):
				_handle_hello(peer_id, payload if payload is Dictionary else {})
		"chunk_request":
			if _authenticated.has(peer_id):
				_handle_chunk_request(peer_id, payload)
		"edit_intent":
			if _authenticated.has(peer_id):
				_handle_edit_intent(peer_id, payload)
		"player_state":
			if _authenticated.has(peer_id):
				_handle_player_state(peer_id, payload)
		"event":
			if _authenticated.has(peer_id):
				_handle_event_request(peer_id, payload)
		"message":
			if _authenticated.has(peer_id) and payload is Dictionary:
				message_received.emit(peer_id, str(payload.get("kind", "")), payload.get("data"))
		_:
			if _authenticated.has(peer_id):
				message_received.emit(peer_id, kind, payload)


func _handle_hello(peer_id: int, payload: Dictionary) -> void:
	var client_protocol := int(payload.get("protocol", 0))
	if client_protocol != protocol_version:
		_reject(peer_id, "protocol_mismatch", {"server_protocol": protocol_version, "client_protocol": client_protocol})
		return
	if require_pack_match:
		var client_hash := str(payload.get("pack_hash", ""))
		if client_hash != pack_hash:
			_reject(peer_id, "pack_hash_mismatch", {"server_hash": pack_hash, "client_hash": client_hash})
			return
	if _authenticated.size() >= max_clients:
		_reject(peer_id, "server_full", {"max_clients": max_clients})
		return
	var info := payload.duplicate(true)
	info.erase("protocol")
	info.erase("pack_hash")
	info["id"] = peer_id
	var clean_name := str(info.get("name", "Player")).strip_edges()
	if clean_name.is_empty():
		clean_name = "Player %d" % peer_id
	info["name"] = clean_name.substr(0, 48)
	var position := default_spawn
	if info.has("position"):
		var p = info["position"]
		if p is Vector3:
			position = p
	info["position"] = position
	if not info.has("yaw"):
		info["yaw"] = 0.0
	_players[peer_id] = info
	_authenticated[peer_id] = true
	_pending_queues[peer_id] = []
	_pending_sets[peer_id] = {}
	_pending_connected_at.erase(peer_id)
	world.set_stream_observer(peer_id, position, -1, -1, 0)
	var existing: Array = []
	for id in _players:
		if int(id) != peer_id:
			existing.append((_players[id] as Dictionary).duplicate(true))
	var world_info := {
		"seed": world.get_seed(),
		"chunk_size": world.get_chunk_size(),
		"voxel_size": world.get_voxel_size(),
		"view_distance": world.get_view_distance(),
		"vertical_radius": world.get_vertical_radius(),
		"spawn": default_spawn,
	}
	var welcome := {
		"protocol": protocol_version,
		"peer_id": peer_id,
		"server_name": server_name,
		"pack_hash": pack_hash,
		"world": world_info,
		"players": existing,
		"revision": _revision,
		"game_ready": _game_ready,
		"game_ready_meta": _game_ready_meta.duplicate(true),
	}
	VoxelNetworkChannel.send_to_peer(_channel, peer_id, "welcome", welcome, true)
	broadcast("player_joined", info, peer_id)
	peer_joined.emit(peer_id, info.duplicate(true))


func _reject(peer_id: int, reason: String, details: Dictionary = {}) -> void:
	var info := details.duplicate(true)
	info["reason"] = reason
	_rejections[peer_id] = info.duplicate(true)
	VoxelNetworkChannel.send_to_peer(_channel, peer_id, "reject", info, true)
	_pending_reject[peer_id] = {"deadline": Time.get_ticks_msec() + REJECT_DELAY_MS, "reason": reason}
	peer_rejected.emit(peer_id, reason)


func _handle_chunk_request(peer_id: int, payload: Variant) -> void:
	var coord := Vector3i.ZERO
	if payload is Vector3i:
		coord = payload
	elif payload is Dictionary and payload.get("coord") is Vector3i:
		coord = payload["coord"]
	else:
		return
	if not _pending_sets.has(peer_id):
		return
	var set: Dictionary = _pending_sets[peer_id]
	if set.has(coord):
		return
	var queue: Array = _pending_queues[peer_id]
	if queue.size() >= MAX_PENDING_CHUNKS:
		return
	set[coord] = true
	queue.append(coord)
	_pending_ages["%d:%d:%d:%d" % [peer_id, coord.x, coord.y, coord.z]] = 0


func _handle_edit_intent(peer_id: int, payload: Variant) -> void:
	var edits: Array = []
	if payload is Array:
		edits = payload
	elif payload is Dictionary and payload.get("edits") is Array:
		edits = payload["edits"]
	else:
		return
	var normalized := _normalize_edits(edits, MAX_EDITS_PER_INTENT)
	if normalized.is_empty():
		return
	if edit_validator.is_valid():
		var verdict = edit_validator.call(peer_id, normalized)
		if verdict is bool and not verdict:
			return
		if verdict is Array:
			normalized = _normalize_edits(verdict, MAX_EDITS_PER_INTENT)
			if normalized.is_empty():
				return
	edit_intent_received.emit(peer_id, normalized.duplicate(true))
	if auto_apply_client_edits:
		world.apply_voxel_edits(normalized)


func _handle_player_state(peer_id: int, payload: Variant) -> void:
	if not (payload is Dictionary):
		return
	var incoming: Dictionary = payload
	var state: Dictionary = (_players.get(peer_id, {}) as Dictionary).duplicate(true)
	for key in incoming:
		if key == "id":
			continue
		state[key] = incoming[key]
	state["id"] = peer_id
	if state.has("position") and not (state["position"] is Vector3):
		if _players.has(peer_id):
			state["position"] = (_players[peer_id] as Dictionary).get("position", default_spawn)
		else:
			state["position"] = default_spawn
	var position: Vector3 = state.get("position", default_spawn)
	_players[peer_id] = state
	if world != null:
		world.set_stream_observer(peer_id, position, -1, -1, 0)
	broadcast("player_state", state, peer_id)
	player_state_updated.emit(peer_id, state.duplicate(true))


func _handle_event_request(peer_id: int, payload: Variant) -> void:
	if not (payload is Dictionary):
		return
	var event_name := str(payload.get("name", "")).strip_edges()
	if event_name.is_empty():
		return
	var data = payload.get("data")
	if event_policy.is_valid():
		var verdict = event_policy.call(peer_id, event_name, data)
		if verdict is bool and not verdict:
			return
	broadcast_event(event_name, data, peer_id)


func _normalize_edits(source: Array, limit: int = MAX_EDITS_PER_INTENT) -> Array:
	var result: Array = []
	for variant in source:
		if result.size() >= limit:
			break
		if not (variant is Dictionary):
			continue
		var edit: Dictionary = variant
		if not edit.has("cell") or not edit.has("id"):
			continue
		var cell_value = edit["cell"]
		if not (cell_value is Vector3i):
			continue
		var id_value = edit.get("id")
		if not (id_value is int or id_value is float):
			continue
		var id := int(id_value)
		if id < 0:
			continue
		var turns := posmod(int(edit.get("turns", 0)), 4)
		var flip := bool(edit.get("flip", false))
		result.append({"cell": cell_value, "id": id, "turns": 0 if id == 0 else turns, "flip": false if id == 0 else flip})
	return result


# ---------------------------------------------------------------------------
# World callbacks: replication + edit journal
# ---------------------------------------------------------------------------

func _chunk_coord_for(cell: Vector3i, chunk_size: int) -> Vector3i:
	return Vector3i(floori(float(cell.x) / float(chunk_size)), floori(float(cell.y) / float(chunk_size)), floori(float(cell.z) / float(chunk_size)))


func _on_world_edits_applied(edits: Array) -> void:
	if not _running or _replaying:
		return
	var normalized := _normalize_edits(edits, 100000)
	if normalized.is_empty():
		return
	var chunk_size := world.get_chunk_size()
	for edit_variant in normalized:
		var edit: Dictionary = edit_variant
		var coord := _chunk_coord_for(edit["cell"], chunk_size)
		if not _journal.has(coord):
			_journal[coord] = {}
		(_journal[coord] as Dictionary)[edit["cell"]] = edit
	_revision += 1
	_edits_broadcast += normalized.size()
	broadcast("chunk_edits", {"revision": _revision, "edits": normalized})


func _on_world_chunk_loaded(coord: Vector3i) -> void:
	if not _journal.has(coord):
		return
	var stored: Dictionary = _journal[coord]
	if stored.is_empty():
		return
	var edits: Array = []
	for cell in stored:
		edits.append((stored[cell] as Dictionary).duplicate(true))
	_replaying = true
	world.apply_voxel_edits(edits)
	_replaying = false


# ---------------------------------------------------------------------------
# Per-frame chunk throttle + rejection/authentication timers
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if not _running:
		return
	var now := Time.get_ticks_msec()
	for peer_id in _pending_reject.keys():
		var info: Dictionary = _pending_reject[peer_id]
		if now >= int(info.get("deadline", 0)):
			_pending_reject.erase(peer_id)
			if _peer != null:
				_peer.disconnect_peer(int(peer_id))
	for peer_id in _pending_connected_at.keys():
		if now - int(_pending_connected_at[peer_id]) > AUTH_TIMEOUT_MS:
			_pending_connected_at.erase(peer_id)
			if _peer != null:
				_peer.disconnect_peer(int(peer_id))
	if not _process_order_seen:
		# Chunk sending below waits for the world's own _process to refresh observers; this
		# flag only avoids doing work during the very first tick after start().
		_process_order_seen = true
	_drain_chunk_queues()


func _allowed_chunk(peer_id: int, coord: Vector3i, wanted: Dictionary) -> int:
	# Returns 1 when wanted, 0 when not (yet) wanted, -1 when never valid for this peer.
	if world == null:
		return 0
	if allow_remote_interest:
		return 1 if wanted.has(coord) else 0
	for candidate in world.get_observer_chunks(peer_id):
		if candidate == coord:
			return 1
	return -1


func _drain_chunk_queues() -> void:
	if world == null:
		return
	var wanted: Dictionary = {}
	for coord in world.get_wanted_chunks():
		wanted[coord] = true
	for peer_key in _pending_queues.keys():
		var peer_id := int(peer_key)
		if not _authenticated.has(peer_id) or peer_id == 1:
			continue
		var queue: Array = _pending_queues[peer_id]
		var set: Dictionary = _pending_sets[peer_id]
		var budget := chunks_per_tick
		var checked := queue.size()
		for _i in range(checked):
			if queue.is_empty():
				break
			var coord: Vector3i = queue.pop_front()
			var age_key := "%d:%d:%d:%d" % [peer_id, coord.x, coord.y, coord.z]
			var age := int(_pending_ages.get(age_key, 0)) + 1
			var allowed := _allowed_chunk(peer_id, coord, wanted)
			if allowed < 0:
				set.erase(coord)
				_pending_ages.erase(age_key)
				continue
			if allowed == 0 or not world.is_chunk_loaded(coord):
				if age > 600:
					set.erase(coord)
					_pending_ages.erase(age_key)
					continue
				_pending_ages[age_key] = age
				if not queue.has(coord):
					queue.append(coord)
				continue
			if budget <= 0:
				if not queue.has(coord):
					queue.append(coord)
				continue
			var packet: Dictionary = world.export_chunk_volume(coord)
			if not bool(packet.get("loaded", false)):
				_pending_ages[age_key] = age
				if not queue.has(coord):
					queue.append(coord)
				continue
			packet["coord"] = coord
			packet["revision"] = _revision
			VoxelNetworkChannel.send_to_peer(_channel, peer_id, "chunk", packet, true)
			set.erase(coord)
			_pending_ages.erase(age_key)
			budget -= 1
			_chunks_sent += 1
			chunk_sent.emit(peer_id, coord)
