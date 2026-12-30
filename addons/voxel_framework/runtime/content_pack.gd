class_name VoxelContentPack
extends RefCounted
## Data-only content pack: JSON definitions + PNG textures in a directory, zippable.
## A pack holds shapes, voxels, model parts, models and animations. It never holds code.

const FORMAT_VERSION := 1
const DEFAULT_DIR := "user://pack"
const STARTER_DIR := "res://starter_pack"
## Built-in content types exposed through the same generic content API as game-defined
## types, so custom pages (and games) can treat every content type uniformly.
const BUILTIN_CONTENT_TYPES := {
	"shape": {"id": "shape", "folder": "shapes", "label": "Forme", "plural": "Formes"},
	"voxel": {"id": "voxel", "folder": "voxels", "label": "Voxel", "plural": "Voxels"},
	"part": {"id": "part", "folder": "parts", "label": "Partie", "plural": "Parties"},
	"model": {"id": "model", "folder": "models", "label": "Modèle", "plural": "Modèles"},
	"animation": {"id": "animation", "folder": "animations", "label": "Animation", "plural": "Animations"},
}

var pack_dir := DEFAULT_DIR
var manifest: Dictionary = {}
var shape_defs: Dictionary = {}
var voxel_defs: Dictionary = {}
var part_defs: Dictionary = {}
var model_defs: Dictionary = {}
var anim_defs: Dictionary = {}
## Custom content types registered by a game: type id -> {id: definition dictionary}.
var custom_defs: Dictionary = {}
var _content_types: Dictionary = {}

var atlas_image: Image
var atlas_texture: ImageTexture
var atlas_grid := Vector2i(4, 4)
var _atlas_dirty := false

var _part_images: Dictionary = {}
var _part_textures: Dictionary = {}
var _snapshot: Dictionary = {}


# ---------------------------------------------------------------------------
# Loading / saving
# ---------------------------------------------------------------------------

static func load_or_create(dir_path: String = DEFAULT_DIR, seed_dir: String = STARTER_DIR) -> VoxelContentPack:
	var local_manifest := _read_json(dir_path.path_join("pack.json"))
	var seed_manifest := _read_json(seed_dir.path_join("pack.json"))
	var should_seed := local_manifest.is_empty()
	if not should_seed and not seed_manifest.is_empty():
		# A newer bundled starter pack (version bump) replaces the working copy so new default
		# shapes/voxels reach existing players; edits made in the creator survive same-version runs.
		if _version_greater(str(seed_manifest.get("version", "0")), str(local_manifest.get("version", "0"))):
			_remove_tree(dir_path)
			should_seed = true
	if should_seed:
		_remove_tree(dir_path)
		_copy_tree(seed_dir, dir_path)
	var pack := VoxelContentPack.new()
	pack.pack_dir = dir_path
	pack.load_dir(dir_path)
	return pack


static func _version_parts(version: String) -> Array:
	var parts: Array = []
	for piece in version.split("."):
		parts.append(int(piece) if piece.is_valid_int() else 0)
	return parts


static func _version_greater(a: String, b: String) -> bool:
	var pa := _version_parts(a)
	var pb := _version_parts(b)
	for i in maxi(pa.size(), pb.size()):
		var va := int(pa[i]) if i < pa.size() else 0
		var vb := int(pb[i]) if i < pb.size() else 0
		if va != vb:
			return va > vb
	return false


static func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in dir.get_directories():
		_remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)


static func _copy_tree(source: String, target: String) -> void:
	DirAccess.make_dir_recursive_absolute(target)
	var dir := DirAccess.open(source)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.ends_with(".import") or file_name.ends_with(".uid") or file_name == ".gdignore":
			continue
		DirAccess.copy_absolute(source.path_join(file_name), target.path_join(file_name))
	for sub in dir.get_directories():
		_copy_tree(source.path_join(sub), target.path_join(sub))


func load_dir(dir_path: String) -> void:
	pack_dir = dir_path
	shape_defs.clear()
	voxel_defs.clear()
	part_defs.clear()
	model_defs.clear()
	anim_defs.clear()
	for type_id in custom_defs:
		(custom_defs[type_id] as Dictionary).clear()
	_part_images.clear()
	_part_textures.clear()
	_snapshot = {}
	manifest = _read_json(pack_dir.path_join("pack.json"))
	if manifest.is_empty():
		manifest = {"format": FORMAT_VERSION, "id": "pack", "name": "Content Pack", "version": "1.0.0", "atlas": {"texture": "textures/atlas.png", "grid": [4, 4]}}
	var atlas_info: Dictionary = manifest.get("atlas", {})
	atlas_grid = Vector2i(4, 4)
	var grid_variant = atlas_info.get("grid", [4, 4])
	if grid_variant is Array and grid_variant.size() >= 2:
		atlas_grid = Vector2i(int(grid_variant[0]), int(grid_variant[1]))
	atlas_image = null
	atlas_texture = null
	var atlas_rel: String = str(atlas_info.get("texture", "textures/atlas.png"))
	var atlas_path := pack_dir.path_join(atlas_rel)
	if FileAccess.file_exists(atlas_path):
		atlas_image = Image.load_from_file(ProjectSettings.globalize_path(atlas_path))
		if atlas_image != null:
			atlas_image.generate_mipmaps()
			atlas_grid = Vector2i(maxi(1, atlas_grid.x), maxi(1, atlas_grid.y))
			atlas_texture = ImageTexture.create_from_image(atlas_image)
	_read_defs("shapes", shape_defs)
	_read_defs("voxels", voxel_defs)
	_read_defs("parts", part_defs)
	_read_defs("models", model_defs)
	_read_defs("animations", anim_defs)
	for type_id in _content_types:
		var schema: Dictionary = _content_types[type_id]
		_read_defs(str(schema["folder"]), custom_defs[type_id])


func _read_defs(folder: String, target: Dictionary) -> void:
	var dir_path := pack_dir.path_join(folder)
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		if not file_name.ends_with(".json"):
			continue
		var data := _read_json(dir_path.path_join(file_name))
		if data.is_empty() or not data.has("id"):
			continue
		target[str(data["id"])] = data


func save() -> void:
	DirAccess.make_dir_recursive_absolute(pack_dir)
	manifest["format"] = FORMAT_VERSION
	manifest["atlas"] = {"texture": "textures/atlas.png", "grid": [atlas_grid.x, atlas_grid.y]}
	_write_json(pack_dir.path_join("pack.json"), manifest)
	_write_defs("shapes", shape_defs)
	_write_defs("voxels", voxel_defs)
	_write_defs("parts", part_defs)
	_write_defs("models", model_defs)
	_write_defs("animations", anim_defs)
	for type_id in _content_types:
		_write_defs(str(_content_types[type_id]["folder"]), custom_defs[type_id])
	if _atlas_dirty and atlas_image != null:
		DirAccess.make_dir_recursive_absolute(pack_dir.path_join("textures"))
		atlas_image.save_png(pack_dir.path_join("textures/atlas.png"))
		_atlas_dirty = false
	_snapshot = {}


func _write_defs(folder: String, defs: Dictionary) -> void:
	var dir_path := pack_dir.path_join(folder)
	DirAccess.make_dir_recursive_absolute(dir_path)
	var dir := DirAccess.open(dir_path)
	if dir != null:
		for file_name in dir.get_files():
			if file_name.ends_with(".json") and not defs.has(file_name.get_basename()):
				DirAccess.remove_absolute(dir_path.path_join(file_name))
	for id in defs:
		_write_json(dir_path.path_join(str(id) + ".json"), defs[id])


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		return parsed
	return {}


func _write_json(path: String, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write %s" % path)
		return
	file.store_string(JSON.stringify(data, "  ") + "\n")


func invalidate() -> void:
	_snapshot = {}


# ---------------------------------------------------------------------------
# IDs and helpers
# ---------------------------------------------------------------------------

static func slug(text: String, fallback: String = "item") -> String:
	var out := ""
	var lower := text.strip_edges().to_lower()
	for i in lower.length():
		var ch := lower[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif ch == " " or ch == "-" or ch == "_":
			out += "_"
	while out.contains("__"):
		out = out.replace("__", "_")
	out = out.strip_edges().lstrip("_").rstrip("_")
	if out.is_empty():
		out = fallback
	return out


static func next_id(prefix: String, defs: Dictionary) -> String:
	var base := slug(prefix, "item")
	if not defs.has(base):
		return base
	var index := 2
	while defs.has("%s_%d" % [base, index]):
		index += 1
	return "%s_%d" % [base, index]


static func v3(value, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Vector3:
		return value
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


static func a3(value) -> Array:
	var vec := v3(value)
	return [vec.x, vec.y, vec.z]


static func color_of(value, fallback: Color = Color(0.65, 0.72, 0.82, 1.0)) -> Color:
	if value is Color:
		return value
	if value is Array and value.size() >= 3:
		return Color(float(value[0]), float(value[1]), float(value[2]), float(value[3]) if value.size() >= 4 else 1.0)
	return fallback


static func acolor(value: Color) -> Array:
	return [value.r, value.g, value.b, value.a]


func next_voxel_registry_id() -> int:
	var max_id := 0
	for id in voxel_defs:
		max_id = maxi(max_id, int(voxel_defs[id].get("registry_id", 0)))
	return max_id + 1


# ---------------------------------------------------------------------------
# Generic content types (built-in + game-defined)
# ---------------------------------------------------------------------------

## Registers a game-defined content type stored as `<pack>/<folder>/<id>.json`.
## Spec keys: id (required), folder (default `<id>s`), label, plural, description,
## validate: Callable(data, pack, id) -> String | Array[String],
## build: Callable(pack, id, data) -> Variant (optional, used by build_snapshot()["custom"]).
func register_content_type(spec: Dictionary) -> bool:
	var type_id := str(spec.get("id", "")).strip_edges()
	if type_id == "" or BUILTIN_CONTENT_TYPES.has(type_id) or _content_types.has(type_id):
		return false
	if type_id.contains("/") or type_id.contains("\\") or type_id.contains(" "):
		return false
	var folder := str(spec.get("folder", type_id + "s")).strip_edges()
	if not _safe_relative_path(folder) or folder == "textures" or folder == ".":
		return false
	for builtin_variant in BUILTIN_CONTENT_TYPES.values():
		if str((builtin_variant as Dictionary).get("folder", "")) == folder:
			return false
	for existing in _content_types.values():
		if str((existing as Dictionary).get("folder", "")) == folder:
			return false
	if spec.has("validate") and not (spec["validate"] is Callable):
		return false
	if spec.has("build") and not (spec["build"] is Callable):
		return false
	var label := str(spec.get("label", type_id.capitalize()))
	var normalized := {
		"id": type_id,
		"folder": folder,
		"label": label,
		"plural": str(spec.get("plural", label + "s")),
		"description": str(spec.get("description", "")),
		"validate": spec.get("validate", Callable()),
		"build": spec.get("build", Callable()),
	}
	_content_types[type_id] = normalized
	var defs: Dictionary = {}
	custom_defs[type_id] = defs
	if pack_dir != "":
		_read_defs(folder, defs)
	invalidate()
	return true


func unregister_content_type(type_id: String) -> bool:
	if not _content_types.has(type_id):
		return false
	_content_types.erase(type_id)
	custom_defs.erase(type_id)
	invalidate()
	return true


func has_content_type(type_id: String) -> bool:
	return BUILTIN_CONTENT_TYPES.has(type_id) or _content_types.has(type_id)


func get_content_type_ids() -> Array:
	var ids: Array = []
	for type_id in BUILTIN_CONTENT_TYPES:
		ids.append(str(type_id))
	for type_id in _content_types:
		ids.append(str(type_id))
	return ids


func get_content_type_schema(type_id: String) -> Dictionary:
	if BUILTIN_CONTENT_TYPES.has(type_id):
		return (BUILTIN_CONTENT_TYPES[type_id] as Dictionary).duplicate(true)
	if _content_types.has(type_id):
		return (_content_types[type_id] as Dictionary).duplicate(false)
	return {}


## Returns the live definitions dictionary for a content type (or an empty dict if unknown).
func get_content_defs(type_id: String) -> Dictionary:
	match type_id:
		"shape":
			return shape_defs
		"voxel":
			return voxel_defs
		"part":
			return part_defs
		"model":
			return model_defs
		"animation":
			return anim_defs
	if custom_defs.has(type_id):
		return custom_defs[type_id]
	return {}


func get_content_def(type_id: String, id: String) -> Dictionary:
	var defs := get_content_defs(type_id)
	if defs.has(id) and defs[id] is Dictionary:
		return defs[id]
	return {}


func has_content(type_id: String, id: String) -> bool:
	return get_content_defs(type_id).has(id)


func next_content_id(type_id: String, prefix: String = "item") -> String:
	return next_id(prefix, get_content_defs(type_id))


## Creates a new definition, stores it in memory (call save() to persist) and returns its id.
func create_content(type_id: String, prefix: String = "item", defaults: Dictionary = {}) -> String:
	if not has_content_type(type_id):
		return ""
	var defs := get_content_defs(type_id)
	var new_id := next_id(prefix, defs)
	var data: Dictionary = defaults.duplicate(true)
	data["id"] = new_id
	if not data.has("name") or str(data["name"]).strip_edges() == "":
		data["name"] = str(prefix).capitalize()
	defs[new_id] = data
	invalidate()
	return new_id


func set_content_def(type_id: String, id: String, data: Dictionary) -> bool:
	if not has_content_type(type_id) or id.strip_edges() == "":
		return false
	var defs := get_content_defs(type_id)
	var stored: Dictionary = data.duplicate(true)
	stored["id"] = id
	defs[id] = stored
	invalidate()
	return true


func duplicate_content(type_id: String, source_id: String, suffix: String = "copie") -> String:
	var defs := get_content_defs(type_id)
	if not defs.has(source_id) or not (defs[source_id] is Dictionary):
		return ""
	var clean_suffix := slug(suffix, "copie")
	var new_id := next_id(source_id + "_" + clean_suffix, defs)
	var copy: Dictionary = (defs[source_id] as Dictionary).duplicate(true)
	copy["id"] = new_id
	var base_name := str(copy.get("name", source_id))
	copy["name"] = base_name + (" (copie)" if clean_suffix == "copie" else " (%s)" % clean_suffix)
	defs[new_id] = copy
	invalidate()
	return new_id


func delete_content(type_id: String, id: String) -> bool:
	var defs := get_content_defs(type_id)
	if not defs.has(id):
		return false
	defs.erase(id)
	invalidate()
	return true


func _validate_custom_def(type_id: String, id: String, def) -> Array:
	var errors: Array = []
	if not (def is Dictionary):
		errors.append("définition invalide (objet JSON attendu).")
		return errors
	if str(def.get("id", "")) != id:
		errors.append("l'identifiant interne (« %s ») ne correspond pas au nom de fichier." % str(def.get("id", "")))
	var schema: Dictionary = _content_types.get(type_id, {})
	var validator: Callable = schema.get("validate", Callable())
	if validator.is_valid():
		var result = validator.call(def, self, id)
		if result is String:
			if result.strip_edges() != "":
				errors.append(result)
		elif result is Array:
			for item in result:
				var message := str(item).strip_edges()
				if message != "":
					errors.append(message)
	return errors


## Validates a single definition and returns unprefixed error messages.
func validate_content_entry(type_id: String, id: String) -> Array:
	if custom_defs.has(type_id):
		var defs: Dictionary = custom_defs[type_id]
		if not defs.has(id):
			return ["Entrée introuvable."]
		return _validate_custom_def(type_id, id, defs[id])
	if BUILTIN_CONTENT_TYPES.has(type_id):
		if not get_content_defs(type_id).has(id):
			return ["Entrée introuvable."]
		var prefix := "%s %s : " % [str(BUILTIN_CONTENT_TYPES[type_id]["label"]), id]
		var filtered: Array = []
		for error in validate():
			if str(error).begins_with(prefix):
				filtered.append(str(error).substr(prefix.length()))
		return filtered
	return ["Type de contenu inconnu : %s." % type_id]


## Validates every definition of a content type (prefixed messages, like validate()).
func validate_content_type(type_id: String) -> Array:
	if custom_defs.has(type_id):
		var schema: Dictionary = _content_types[type_id]
		var result: Array = []
		var defs: Dictionary = custom_defs[type_id]
		for id in defs:
			for error in _validate_custom_def(type_id, id, defs[id]):
				result.append("%s %s : %s" % [str(schema["label"]), id, error])
		return result
	if BUILTIN_CONTENT_TYPES.has(type_id):
		var prefix := str(BUILTIN_CONTENT_TYPES[type_id]["label"]) + " "
		var result: Array = []
		for error in validate():
			if str(error).begins_with(prefix):
				result.append(str(error))
		return result
	return []


## Builds the runtime representation of a definition: C++ resources for built-ins, the
## registered `build` callable (or a deep copy) for custom types.
func build_content(type_id: String, id: String):
	if custom_defs.has(type_id):
		var defs: Dictionary = custom_defs[type_id]
		if not defs.has(id):
			return null
		var schema: Dictionary = _content_types[type_id]
		var builder: Callable = schema.get("build", Callable())
		if builder.is_valid():
			return builder.call(self, id, defs[id])
		return (defs[id] as Dictionary).duplicate(true)
	if not has_content(type_id, id):
		return null
	match type_id:
		"shape":
			return shape_resource(id)
		"part":
			return build_part(id)
		"model":
			return build_model(id)
		"animation":
			return build_animation(id)
	return get_content_def(type_id, id).duplicate(true)


static func _safe_relative_path(relative_path: String) -> bool:
	var clean := relative_path.strip_edges()
	if clean == "" or clean.begins_with("/") or clean.contains(".."):
		return false
	return true


func read_json_file(relative_path: String) -> Dictionary:
	if not _safe_relative_path(relative_path):
		return {}
	return _read_json(pack_dir.path_join(relative_path))


func write_json_file(relative_path: String, data: Dictionary) -> bool:
	if not _safe_relative_path(relative_path):
		return false
	var path := pack_dir.path_join(relative_path)
	_write_json(path, data)
	invalidate()
	return FileAccess.file_exists(path)


func write_png_file(relative_path: String, image: Image) -> bool:
	if image == null or not _safe_relative_path(relative_path):
		return false
	var path := pack_dir.path_join(relative_path)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if image.save_png(path) != OK:
		return false
	invalidate()
	return true


# ---------------------------------------------------------------------------
# Shape conversion / resources
# ---------------------------------------------------------------------------

static func shape_to_dict(shape: VoxelShape) -> Dictionary:
	var data := shape.get_shape_data()
	var out_polygons: Array = []
	var source_polygons: Array = data.get("polygons", [])
	for polygon_variant in source_polygons:
		var polygon: Dictionary = polygon_variant
		var positions: PackedVector3Array = polygon.get("positions", PackedVector3Array())
		var uvs: PackedVector2Array = polygon.get("uvs", PackedVector2Array())
		var pos_json: Array = []
		var uv_json: Array = []
		for point in positions:
			pos_json.append([point.x, point.y, point.z])
		for uv in uvs:
			uv_json.append([uv.x, uv.y])
		out_polygons.append({"slot": str(polygon.get("slot", "side")), "positions": pos_json, "uvs": uv_json})
	return {
		"slots": Array(data.get("slots", PackedStringArray())),
		"polygons": out_polygons,
	}


static func shape_from_dict(data: Dictionary) -> VoxelShape:
	var shape := VoxelShape.new()
	var slots: Array = data.get("slots", [])
	shape.set_slots(PackedStringArray(slots))
	var polygons: Array = []
	for polygon_variant in data.get("polygons", []):
		if not (polygon_variant is Dictionary):
			continue
		var polygon: Dictionary = polygon_variant
		var positions := PackedVector3Array()
		for point in polygon.get("positions", []):
			positions.append(v3(point))
		var uvs := PackedVector2Array()
		for uv in polygon.get("uvs", []):
			if uv is Array and uv.size() >= 2:
				uvs.append(Vector2(float(uv[0]), float(uv[1])))
		if uvs.size() != positions.size():
			uvs.resize(positions.size())
		polygons.append({"slot": str(polygon.get("slot", "side")), "positions": positions, "uvs": uvs})
	shape.set_polygons(polygons)
	return shape


func shape_resource(id: String) -> VoxelShape:
	if not shape_defs.has(id):
		return null
	return shape_from_dict(shape_defs[id].get("data", {}))


# ---------------------------------------------------------------------------
# Part textures
# ---------------------------------------------------------------------------

func part_texture_path(id: String) -> String:
	var def: Dictionary = part_defs.get(id, {})
	var rel: String = str(def.get("texture", "textures/parts/%s.png" % id))
	return pack_dir.path_join(rel)


func part_image(id: String, generate_if_missing: bool = true) -> Image:
	if _part_images.has(id):
		return _part_images[id]
	var path := part_texture_path(id)
	if FileAccess.file_exists(path):
		var loaded := Image.load_from_file(ProjectSettings.globalize_path(path))
		if loaded != null:
			_part_images[id] = loaded
			return loaded
	if generate_if_missing and part_defs.has(id):
		var image := build_part(id).generate_texture(512)
		if image != null:
			_part_images[id] = image
			return image
	return null


func save_part_texture(id: String, image: Image) -> void:
	if image == null:
		return
	var rel := "textures/parts/%s.png" % id
	var path := pack_dir.path_join(rel)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	image.save_png(path)
	_part_images[id] = image.duplicate()
	_part_textures.erase(id)
	part_defs[id]["texture"] = rel
	invalidate()


func reload_part_texture(id: String) -> bool:
	_part_images.erase(id)
	_part_textures.erase(id)
	var path := part_texture_path(id)
	if not FileAccess.file_exists(path):
		return false
	var loaded := Image.load_from_file(ProjectSettings.globalize_path(path))
	if loaded == null:
		return false
	_part_images[id] = loaded
	invalidate()
	return true


func part_texture(id: String) -> Texture2D:
	if _part_textures.has(id):
		return _part_textures[id]
	var image := part_image(id, true)
	if image == null:
		return null
	var texture := ImageTexture.create_from_image(image)
	_part_textures[id] = texture
	return texture


func set_atlas_image(image: Image) -> void:
	atlas_image = image
	atlas_texture = ImageTexture.create_from_image(image) if image != null else null
	_atlas_dirty = true
	invalidate()


func import_atlas(path: String) -> bool:
	var loaded := Image.load_from_file(path)
	if loaded == null:
		return false
	set_atlas_image(loaded)
	save()
	return true


# ---------------------------------------------------------------------------
# Resource builders (C++ objects)
# ---------------------------------------------------------------------------

func _to_forms_array(id: String) -> Array:
	var out: Array = []
	var def: Dictionary = part_defs.get(id, {})
	for form_variant in def.get("forms", []):
		if not (form_variant is Dictionary):
			continue
		var form: Dictionary = form_variant
		out.append({
			"op": str(form.get("op", "add")),
			"kind": str(form.get("kind", "box")),
			"position": v3(form.get("position", [0, 0, 0])),
			"rotation": v3(form.get("rotation", [0, 0, 0])),
			"size": v3(form.get("size", [1, 1, 1]), Vector3(1, 1, 1)),
			"sides": int(form.get("sides", 6)),
		})
	return out


func _to_slots_array(id: String) -> Array:
	var out: Array = []
	var def: Dictionary = part_defs.get(id, {})
	for slot_variant in def.get("slots", []):
		if not (slot_variant is Dictionary):
			continue
		var slot: Dictionary = slot_variant
		out.append({
			"name": str(slot.get("name", "slot")),
			"position": v3(slot.get("position", [0, 0, 0])),
			"rotation": v3(slot.get("rotation", [0, 0, 0])),
		})
	return out


func build_part(id: String) -> VoxelModelPart:
	var def: Dictionary = part_defs.get(id, {})
	var part: VoxelModelPart = VoxelModelPart.new()
	part.set_part_id(str(def.get("id", id)))
	part.set_part_name(str(def.get("name", id)))
	part.set_forms(_to_forms_array(id))
	part.set_slots(_to_slots_array(id))
	part.set_base_color(color_of(def.get("base_color", [0.62, 0.72, 0.84, 1.0])))
	var path := part_texture_path(id)
	if FileAccess.file_exists(path):
		var image := part_image(id, false)
		if image != null:
			part.set_texture(ImageTexture.create_from_image(image))
	return part


func build_model(id: String) -> VoxelModel:
	var def: Dictionary = model_defs.get(id, {})
	var model: VoxelModel = VoxelModel.new()
	model.set_model_id(str(def.get("id", id)))
	model.set_model_name(str(def.get("name", id)))
	var nodes: Array = []
	for node_variant in def.get("nodes", []):
		if not (node_variant is Dictionary):
			continue
		var node: Dictionary = node_variant
		nodes.append({
			"name": str(node.get("name", "node")),
			"part_id": str(node.get("part_id", "")),
			"parent": int(node.get("parent", -1)),
			"slot": str(node.get("slot", "")),
			"position": v3(node.get("position", [0, 0, 0])),
			"rotation": v3(node.get("rotation", [0, 0, 0])),
			"scale": v3(node.get("scale", [1, 1, 1]), Vector3(1, 1, 1)),
		})
	model.set_nodes(nodes)
	return model


func build_animation(id: String) -> VoxelAnimation:
	var def: Dictionary = anim_defs.get(id, {})
	var animation: VoxelAnimation = VoxelAnimation.new()
	animation.set_animation_id(str(def.get("id", id)))
	animation.set_animation_name(str(def.get("name", id)))
	animation.set_model_id(str(def.get("model", "")))
	animation.set_duration(float(def.get("duration", 1.0)))
	animation.set_loop(bool(def.get("loop", true)))
	var tracks: Array = []
	for track_variant in def.get("tracks", []):
		if not (track_variant is Dictionary):
			continue
		var track: Dictionary = track_variant
		var keys: Array = []
		for key_variant in track.get("keys", []):
			if not (key_variant is Dictionary):
				continue
			var key: Dictionary = key_variant
			keys.append({
				"time": float(key.get("time", 0.0)),
				"value": v3(key.get("value", [0, 0, 0])),
				"interpolation": str(key.get("interpolation", "linear")),
			})
		tracks.append({
			"target": str(track.get("target", "rotation")),
			"node": str(track.get("node", "")),
			"slot": str(track.get("slot", "")),
			"keys": keys,
		})
	animation.set_tracks(tracks)
	return animation


func build_registry() -> VoxelRegistry:
	var registry: VoxelRegistry = VoxelRegistry.new()
	var ids: Array = voxel_defs.keys()
	ids.sort_custom(func(a, b): return int(voxel_defs[a].get("registry_id", 0)) < int(voxel_defs[b].get("registry_id", 0)))
	var definitions: Array = []
	for id in ids:
		var def: Dictionary = voxel_defs[id]
		var shape: VoxelShape = shape_resource(str(def.get("shape", "")))
		if shape == null:
			shape = VoxelShape.new()
			shape.make_box(1.0)
		var definition: VoxelDefinition = VoxelDefinition.new()
		definition.set_registry_id(int(def.get("registry_id", 0)))
		definition.set_display_name(str(def.get("name", id)))
		definition.set_shape(shape)
		definition.set_fallback_color(color_of(def.get("fallback_color", [0.7, 0.76, 0.86, 1.0])))
		definition.set_translucent(bool(def.get("translucent", false)))
		var sprites: Dictionary = {}
		var raw_sprites: Dictionary = def.get("slot_sprites", {})
		for slot in raw_sprites:
			sprites[str(slot)] = int(raw_sprites[slot])
		definition.set_slot_sprites(sprites)
		definitions.append(definition)
	registry.set_definitions(definitions)
	registry.set_atlas_grid(atlas_grid)
	if atlas_texture != null:
		registry.set_atlas_texture(atlas_texture)
	return registry


func build_snapshot(force: bool = false) -> Dictionary:
	if not force and not _snapshot.is_empty():
		return _snapshot
	var parts: Dictionary = {}
	for id in part_defs:
		parts[id] = build_part(id)
	var models: Dictionary = {}
	for id in model_defs:
		models[id] = build_model(id)
	var animations: Dictionary = {}
	for id in anim_defs:
		animations[id] = build_animation(id)
	var custom: Dictionary = {}
	for type_id in _content_types:
		var built: Dictionary = {}
		var defs: Dictionary = custom_defs[type_id]
		for id in defs:
			built[id] = build_content(type_id, id)
		custom[type_id] = built
	var snapshot := {
		"registry": build_registry(),
		"parts": parts,
		"models": models,
		"animations": animations,
		"custom": custom,
	}
	_snapshot = snapshot
	return snapshot


# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

func validate() -> Array:
	var errors: Array = []
	for id in shape_defs:
		var shape := shape_resource(id)
		if shape != null:
			for err in shape.validate():
				errors.append("Forme %s : %s" % [id, err])
	var seen_ids: Dictionary = {}
	for id in voxel_defs:
		var def: Dictionary = voxel_defs[id]
		var rid := int(def.get("registry_id", 0))
		if rid <= 0:
			errors.append("Voxel %s : identifiant de registre invalide." % id)
		if seen_ids.has(rid):
			errors.append("Voxel %s : identifiant de registre %d déjà utilisé." % [id, rid])
		seen_ids[rid] = true
		var shape_id := str(def.get("shape", ""))
		if shape_id != "" and not shape_defs.has(shape_id):
			errors.append("Voxel %s : forme %s introuvable." % [id, shape_id])
	for id in part_defs:
		for err in build_part(id).validate():
			errors.append("Partie %s : %s" % [id, err])
	for id in model_defs:
		var model := build_model(id)
		for err in model.validate():
			errors.append("Modèle %s : %s" % [id, err])
		for node in model.get_nodes():
			var part_id := str(node.get("part_id", ""))
			if not part_defs.has(part_id):
				errors.append("Modèle %s : partie %s introuvable." % [id, part_id])
			else:
				var parent := int(node.get("parent", -1))
				if parent >= 0:
					var parent_node: Dictionary = model.get_nodes()[parent]
					var parent_part_id := str(parent_node.get("part_id", ""))
					if part_defs.has(parent_part_id) and not _part_has_slot(parent_part_id, str(node.get("slot", ""))):
						errors.append("Modèle %s : slot %s introuvable sur %s." % [id, str(node.get("slot", "")), parent_part_id])
	for id in anim_defs:
		var animation := build_animation(id)
		for err in animation.validate():
			errors.append("Animation %s : %s" % [id, err])
		var model_id := str(animation.get_model_id())
		if model_id != "" and not model_defs.has(model_id):
			errors.append("Animation %s : modèle %s introuvable." % [id, model_id])
	for type_id in _content_types:
		var schema: Dictionary = _content_types[type_id]
		var defs: Dictionary = custom_defs[type_id]
		for id in defs:
			for error in _validate_custom_def(type_id, id, defs[id]):
				errors.append("%s %s : %s" % [str(schema["label"]), id, error])
	return errors


func _part_has_slot(part_id: String, slot_name: String) -> bool:
	var def: Dictionary = part_defs.get(part_id, {})
	for slot in def.get("slots", []):
		if slot is Dictionary and str(slot.get("name", "")) == slot_name:
			return true
	return false


# ---------------------------------------------------------------------------
# Hashing / zipping
# ---------------------------------------------------------------------------

func _collect_files() -> Array:
	var files: Array = []
	_collect_files_recursive(pack_dir, "", files)
	files.sort()
	return files


static func _collect_files_recursive(root: String, relative: String, files: Array) -> void:
	var dir_path := root.path_join(relative) if relative != "" else root
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.ends_with(".import") or file_name.ends_with(".uid") or file_name == ".gdignore":
			continue
		files.append(relative.path_join(file_name) if relative != "" else file_name)
	for sub in dir.get_directories():
		_collect_files_recursive(root, relative.path_join(sub) if relative != "" else sub, files)


## SHA-256 of a data-only pack directory (relative file paths + file bytes, sorted). Pure
## read-only helper usable by handshake code on both client and server without rewriting files.
static func hash_directory(dir_path: String) -> String:
	var files: Array = []
	_collect_files_recursive(dir_path, "", files)
	files.sort()
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	for rel in files:
		var file := FileAccess.open(dir_path.path_join(rel), FileAccess.READ)
		if file == null:
			continue
		context.update(str(rel).to_utf8_buffer())
		var bytes := file.get_buffer(file.get_length())
		if not bytes.is_empty():
			context.update(bytes)
	return context.finish().hex_encode()


func content_hash(save_first: bool = true) -> String:
	if save_first:
		save()
	return hash_directory(pack_dir)


func export_zip(zip_path: String) -> bool:
	save()
	DirAccess.make_dir_recursive_absolute(zip_path.get_base_dir())
	var packer := ZIPPacker.new()
	var err := packer.open(zip_path)
	if err != OK:
		return false
	for rel in _collect_files():
		var file := FileAccess.open(pack_dir.path_join(rel), FileAccess.READ)
		if file == null:
			continue
		packer.start_file(rel)
		packer.write_file(file.get_buffer(file.get_length()))
		packer.close_file()
	packer.close()
	return true
