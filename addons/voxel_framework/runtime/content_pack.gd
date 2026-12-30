class_name VoxelContentPack
extends RefCounted
## Data-only content pack: JSON definitions + PNG textures in a directory, zippable.
## A pack holds shapes, voxels, model parts, models and animations. It never holds code.

const FORMAT_VERSION := 1
const DEFAULT_DIR := "user://pack"
const STARTER_DIR := "res://starter_pack"

var pack_dir := DEFAULT_DIR
var manifest: Dictionary = {}
var shape_defs: Dictionary = {}
var voxel_defs: Dictionary = {}
var part_defs: Dictionary = {}
var model_defs: Dictionary = {}
var anim_defs: Dictionary = {}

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
	var snapshot := {
		"registry": build_registry(),
		"parts": parts,
		"models": models,
		"animations": animations,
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


func _collect_files_recursive(root: String, relative: String, files: Array) -> void:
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


func content_hash() -> String:
	save()
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	for rel in _collect_files():
		var file := FileAccess.open(pack_dir.path_join(rel), FileAccess.READ)
		if file == null:
			continue
		context.update(rel.to_utf8_buffer())
		context.update(file.get_buffer(file.get_length()))
	return context.finish().hex_encode()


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
