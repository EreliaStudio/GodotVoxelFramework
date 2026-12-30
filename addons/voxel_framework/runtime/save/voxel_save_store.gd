class_name VoxelSaveStore
extends RefCounted
## Data-only save slots for authoritative worlds (JSON in `user://saves/<slot>.json`).
## A save stores the world configuration (seed, sizes, terrain profile), the primary player
## state, the server edit journal (room/course + player edits, so the world can be rebuilt
## from the generator + replayed edits without storing full chunk volumes) and free-form game
## metadata. Works for both the player-hosted server and a dedicated process.

const FORMAT := 1
const DEFAULT_DIR := "user://saves"
const GAME_ID := "godot_voxel_framework_demo"


static func sanitize_slot(text: String) -> String:
	var result := ""
	for i in text.length():
		var code := text.unicode_at(i)
		if (code >= 97 and code <= 122) or (code >= 48 and code <= 57):
			result += char(code)
		elif code >= 65 and code <= 90:
			result += char(code + 32)
		elif code == 95 or code == 45 or code == 32:
			if result != "" and not result.ends_with("_"):
				result += "_"
	while result.begins_with("_"):
		result = result.substr(1)
	while result.ends_with("_"):
		result = result.substr(0, result.length() - 1)
	return result if result != "" else "slot"


static func slot_path(slot: String, dir_path: String = DEFAULT_DIR) -> String:
	return dir_path.path_join(sanitize_slot(slot) + ".json")


static func _to_vec3(value, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Vector3:
		return value
	if value is Vector3i:
		return Vector3(value)
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


static func encode_player(info: Dictionary) -> Dictionary:
	var pos := _to_vec3(info.get("position", Vector3.ZERO))
	return {
		"name": str(info.get("name", "Joueur")),
		"id": int(info.get("id", 1)),
		"position": [pos.x, pos.y, pos.z],
		"yaw": float(info.get("yaw", 0.0)),
		"pitch": float(info.get("pitch", 0.0)),
		"third_person": bool(info.get("third_person", false)),
	}


static func decode_player(info: Dictionary) -> Dictionary:
	var result := info.duplicate(true)
	result["name"] = str(result.get("name", "Joueur"))
	result["id"] = int(result.get("id", 1))
	result["position"] = _to_vec3(result.get("position", Vector3.ZERO))
	result["yaw"] = float(result.get("yaw", 0.0))
	result["pitch"] = float(result.get("pitch", 0.0))
	result["third_person"] = bool(result.get("third_person", false))
	return result


## Builds a save payload from an authoritative `VoxelServer`, the primary player state and
## extra game metadata (JSON-friendly values, e.g. `{structure_built: true}`).
static func capture(server: VoxelServer, primary_player: Dictionary = {}, extra: Dictionary = {}) -> Dictionary:
	if server == null or server.world == null:
		return {}
	var world := server.world
	var meta := extra.duplicate(true)
	meta["game"] = str(meta.get("game", GAME_ID))
	return {
		"format": FORMAT,
		"saved_at": int(Time.get_unix_time_from_system()),
		"pack_hash": server.pack_hash,
		"world": {
			"seed": world.get_seed(),
			"chunk_size": world.get_chunk_size(),
			"voxel_size": world.get_voxel_size(),
			"view_distance": world.get_view_distance(),
			"vertical_radius": world.get_vertical_radius(),
			"terrain_profile": world.get_terrain_profile(),
		},
		"player": encode_player(primary_player),
		"edits": server.export_journal_edits(),
		"meta": meta,
	}


static func write_slot(slot: String, data: Dictionary, dir_path: String = DEFAULT_DIR) -> Dictionary:
	var clean_slot := sanitize_slot(slot)
	if data.is_empty():
		return {"ok": false, "slot": clean_slot, "error": "empty_save"}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path) if dir_path.begins_with("user://") or dir_path.begins_with("res://") else dir_path)
	var path := slot_path(clean_slot, dir_path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "slot": clean_slot, "path": path, "error": "cannot_write"}
	file.store_string(JSON.stringify(data, "  ") + "\n")
	return {"ok": true, "slot": clean_slot, "path": path, "error": "", "edits": (data.get("edits", []) as Array).size() if data.get("edits") is Array else 0}


static func read_slot(slot: String, dir_path: String = DEFAULT_DIR) -> Dictionary:
	var path := slot_path(slot, dir_path)
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		return {}
	var data: Dictionary = parsed
	if int(data.get("format", 0)) != FORMAT or not data.has("world") or not data.has("edits"):
		return {}
	return data


static func delete_slot(slot: String, dir_path: String = DEFAULT_DIR) -> bool:
	var path := slot_path(slot, dir_path)
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK or not FileAccess.file_exists(path)


static func list_slots(dir_path: String = DEFAULT_DIR) -> Array:
	var result: Array = []
	var abs_dir := ProjectSettings.globalize_path(dir_path)
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	for file_name in dir.get_files():
		if not file_name.ends_with(".json"):
			continue
		var slot := file_name.get_basename()
		var data := read_slot(slot, dir_path)
		if data.is_empty():
			continue
		var player: Dictionary = decode_player(data.get("player", {}))
		var pos: Vector3 = player["position"]
		var meta: Dictionary = data.get("meta", {})
		result.append({
			"slot": slot,
			"path": abs_dir.path_join(file_name),
			"saved_at": int(data.get("saved_at", 0)),
			"pack_hash": str(data.get("pack_hash", "")),
			"player_name": str(player.get("name", "Joueur")),
			"player_position": pos,
			"edits": (data.get("edits", []) as Array).size(),
			"structure_built": bool(meta.get("structure_built", false)),
		})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["saved_at"]) != int(b["saved_at"]):
			return int(a["saved_at"]) > int(b["saved_at"])
		return str(a["slot"]) < str(b["slot"])
	)
	return result


static func is_compatible(data: Dictionary, pack_hash: String) -> bool:
	return not data.is_empty() and int(data.get("format", 0)) == FORMAT and str(data.get("pack_hash", "")) == pack_hash
