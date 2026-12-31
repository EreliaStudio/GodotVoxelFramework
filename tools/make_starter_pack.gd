extends SceneTree
## Generates the bundled starter content pack in res://starter_pack:
## atlas, shapes, voxels, free-form model parts (with generated textures),
## a golem model and walk/idle animations.

const PACK_ROOT := "res://starter_pack"


func _init() -> void:
	var root := ProjectSettings.globalize_path(PACK_ROOT)
	DirAccess.make_dir_recursive_absolute(root)
	var pack := VoxelContentPack.new()
	pack.pack_dir = root
	pack.manifest = {
		"format": 2,
		"id": "starter",
		"name": "Starter Pack",
		"version": "2.0.0",
		"description": "Bundled sample content for the Godot Voxel Framework demo.",
	}
	_make_materials(pack)
	_make_shapes(pack)
	_make_collision_shapes(pack)
	_make_voxels(pack)
	_make_parts(pack)
	_make_models(pack)
	_make_animations(pack)

	var errors := pack.validate()
	pack.save()
	FileAccess.open(root.path_join(".gdignore"), FileAccess.WRITE).store_string("")
	print("[starter] saved ", pack.content_hash())
	print("[starter] materials=", pack.material_defs.size(), " shapes=", pack.shape_defs.size(), " collisions=", pack.collision_shape_defs.size(), " voxels=", pack.voxel_defs.size(), " parts=", pack.part_defs.size(), " models=", pack.model_defs.size(), " animations=", pack.anim_defs.size())
	print("[starter] validation errors=", errors.size(), " ", errors)
	quit(0 if errors.is_empty() else 1)


func _make_materials(pack: VoxelContentPack) -> void:
	pack.write_png_file("textures/materials/starter.png", _make_atlas())
	pack.material_defs["starter"] = {
		"id": "starter",
		"name": "Starter Atlas",
		"atlas": {"texture": "textures/materials/starter.png", "columns": 4, "rows": 4},
		"tint": [1.0, 1.0, 1.0, 1.0],
		"roughness": 0.85,
		"metallic": 0.0,
		"alpha_mode": "opaque",
		"cull_mode": "back",
		"emission": {"color": [0.0, 0.0, 0.0, 1.0], "energy": 0.0},
	}


func _add_shape(pack: VoxelContentPack, id: String, display_name: String, shape: VoxelShape) -> void:
	pack.shape_defs[id] = {"id": id, "name": display_name, "data": VoxelContentPack.shape_to_dict(shape)}


func _make_collision_shapes(pack: VoxelContentPack) -> void:
	for shape_id in pack.shape_defs:
		var data: Dictionary = pack.render_polygons_as_collision_data(str(shape_id))
		pack.collision_shape_defs[str(shape_id) + "_collision"] = {
			"id": str(shape_id) + "_collision",
			"name": str(pack.shape_defs[shape_id].get("name", shape_id)) + " (collision)",
			"data": data,
		}


func _add_sparkle_shape(pack: VoxelContentPack, id: String, display_name: String, file_name: String) -> void:
	var path := "res://tools/sparkle_shapes/" + file_name
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_error("Missing Sparkle shape fixture: " + path)
		return
	var slots: Array = []
	for slot_name in (parsed.get("slots", {}) as Dictionary).keys():
		slots.append(str(slot_name))
	var polygons: Array = []
	for polygon_variant in parsed.get("polygons", []):
		var polygon: Dictionary = polygon_variant
		var positions: Array = []
		var uvs: Array = []
		for vertex in polygon.get("vertices", []):
			positions.append(vertex.get("position", [0, 0, 0]))
			uvs.append(vertex.get("uv", [0, 0]))
		polygons.append({"slot": str(polygon.get("slot", "side")), "positions": positions, "uvs": uvs})
	var shape := VoxelContentPack.shape_from_dict({"slots": slots, "polygons": polygons})
	_add_shape(pack, id, display_name, shape)


func _make_shapes(pack: VoxelContentPack) -> void:
	var cube := VoxelShape.new()
	cube.make_box(1.0)
	_add_shape(pack, "cube", "Cube", cube)

	_add_sparkle_shape(pack, "slab", "Dalle (slab)", "slab.json")
	_add_sparkle_shape(pack, "slope", "Pente (slope)", "slope.json")
	_add_sparkle_shape(pack, "stairs", "Escalier (stair)", "stair.json")

	# Thin full-height wall panel (1 x 1 x 0.25) running along X in its base orientation.
	var wall := VoxelShape.new()
	wall.make_box(1.0)
	wall.subtract_box(Vector3(-0.05, -0.05, -0.05), Vector3(1.05, 1.05, 0.375))
	wall.subtract_box(Vector3(-0.05, -0.05, 0.625), Vector3(1.05, 1.05, 1.05))
	_add_shape(pack, "wall", "Mur (panneau fin)", wall)

	# Waist-high low wall (0.75 high, 0.25 thick) with a slightly wider top cap.
	var muret := VoxelShape.new()
	muret.make_box(1.0)
	muret.subtract_box(Vector3(-0.05, 0.75, -0.05), Vector3(1.05, 1.05, 1.05))
	muret.subtract_box(Vector3(-0.05, -0.05, -0.05), Vector3(1.05, 1.05, 0.375))
	muret.subtract_box(Vector3(-0.05, -0.05, 0.625), Vector3(1.05, 1.05, 1.05))
	muret.add_box(Vector3(0.0, 0.63, 0.33), Vector3(1.0, 0.75, 0.67))
	_add_shape(pack, "muret", "Muret (0.75 de haut)", muret)

	var post := VoxelShape.new()
	post.make_box(1.0)
	post.subtract_box(Vector3(-0.05, -0.05, -0.05), Vector3(0.32, 1.05, 1.05))
	post.subtract_box(Vector3(0.68, -0.05, -0.05), Vector3(1.05, 1.05, 1.05))
	post.subtract_box(Vector3(0.32, -0.05, -0.05), Vector3(0.68, 1.05, 0.32))
	post.subtract_box(Vector3(0.32, -0.05, 0.68), Vector3(0.68, 1.05, 1.05))
	_add_shape(pack, "post", "Poteau", post)

	var window := VoxelShape.new()
	window.make_box(1.0)
	window.subtract_box(Vector3(0.27, 0.27, -0.05), Vector3(0.73, 0.73, 1.05))
	_add_shape(pack, "window", "Fenêtre", window)

	var shelf := VoxelShape.new()
	shelf.make_box(1.0)
	shelf.subtract_box(Vector3(-0.05, 0.18, -0.05), Vector3(1.05, 0.36, 1.0))
	shelf.subtract_box(Vector3(-0.05, 0.62, -0.05), Vector3(1.05, 0.80, 1.0))
	_add_shape(pack, "bracket", "Étagère", shelf)


func _sprites(shape: VoxelShape, default_tile: int, overrides: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {}
	for slot in shape.get_slots():
		result[str(slot)] = {"tile": int(overrides.get(str(slot), default_tile))}
	return result


func _add_voxel(pack: VoxelContentPack, id: String, name: String, registry_id: int, shape_id: String, default_sprite: int, overrides: Dictionary = {}, _fallback: Color = Color(0.72, 0.78, 0.88, 1.0)) -> void:
	var shape := pack.shape_resource(shape_id)
	pack.voxel_defs[id] = {
		"id": id,
		"name": name,
		"registry_id": registry_id,
		"render": {"shape": shape_id},
		"collision": {"shape": shape_id + "_collision"},
		"material": "starter",
		"slots": _sprites(shape, default_sprite, overrides),
		"tags": [],
	}


func _make_voxels(pack: VoxelContentPack) -> void:
	_add_voxel(pack, "stone", "Pierre", 1, "cube", 0, {}, Color(0.55, 0.58, 0.63))
	_add_voxel(pack, "dirt", "Terre", 2, "cube", 1, {}, Color(0.47, 0.34, 0.24))
	_add_voxel(pack, "grass", "Herbe", 3, "cube", 1, {"top": 2, "side": 3, "bottom": 1}, Color(0.34, 0.58, 0.31))
	_add_voxel(pack, "wood", "Bois", 4, "cube", 4, {"top": 5, "bottom": 5}, Color(0.48, 0.35, 0.22))
	_add_voxel(pack, "leaves", "Feuilles", 5, "cube", 6, {}, Color(0.22, 0.48, 0.27))
	_add_voxel(pack, "sand", "Sable", 6, "cube", 7, {}, Color(0.8, 0.73, 0.5))
	_add_voxel(pack, "planks", "Planches", 7, "cube", 8, {}, Color(0.62, 0.45, 0.27))
	_add_voxel(pack, "bricks", "Briques", 8, "cube", 9, {}, Color(0.6, 0.62, 0.66))
	_add_voxel(pack, "moss_stone", "Pierre moussue", 9, "cube", 10, {}, Color(0.47, 0.58, 0.48))
	_add_voxel(pack, "ore", "Minerai", 10, "cube", 11, {}, Color(0.57, 0.6, 0.65))
	_add_voxel(pack, "slab_stone", "Dalle de pierre", 11, "slab", 0, {}, Color(0.55, 0.58, 0.63))
	_add_voxel(pack, "slab_planks", "Dalle en bois", 12, "slab", 8, {}, Color(0.62, 0.45, 0.27))
	_add_voxel(pack, "post_wood", "Poteau en bois", 13, "post", 4, {"top": 5, "bottom": 5, "cut": 4}, Color(0.48, 0.35, 0.22))
	_add_voxel(pack, "window_stone", "Fenêtre de pierre", 14, "window", 0, {}, Color(0.55, 0.58, 0.63))
	_add_voxel(pack, "stairs_planks", "Escalier en bois", 15, "stairs", 8, {}, Color(0.62, 0.45, 0.27))
	_add_voxel(pack, "bracket_stone", "Étagère de pierre", 16, "bracket", 9, {}, Color(0.6, 0.62, 0.66))
	_add_voxel(pack, "slope_planks", "Pente en bois", 17, "slope", 8, {}, Color(0.62, 0.45, 0.27))
	_add_voxel(pack, "slope_stone", "Pente de pierre", 18, "slope", 0, {}, Color(0.55, 0.58, 0.63))
	_add_voxel(pack, "slope_bricks", "Pente en briques", 19, "slope", 9, {}, Color(0.6, 0.62, 0.66))
	_add_voxel(pack, "wall_stone", "Mur en pierre", 20, "wall", 0, {}, Color(0.55, 0.58, 0.63))
	_add_voxel(pack, "muret_stone", "Muret en pierre", 21, "muret", 0, {}, Color(0.55, 0.58, 0.63))
	_add_voxel(pack, "wall_planks", "Mur en bois", 22, "wall", 8, {}, Color(0.62, 0.45, 0.27))
	_add_voxel(pack, "muret_planks", "Muret en bois", 23, "muret", 8, {}, Color(0.62, 0.45, 0.27))
	_add_voxel(pack, "stairs_stone", "Escalier en pierre", 24, "stairs", 0, {}, Color(0.55, 0.58, 0.63))
	_add_voxel(pack, "stairs_bricks", "Escalier en briques", 25, "stairs", 9, {}, Color(0.6, 0.62, 0.66))


func _slot(slot_name: String, position: Array, rotation: Array = [0, 0, 0]) -> Dictionary:
	return {"name": slot_name, "position": position, "rotation": rotation}


func _form(op: String, kind: String, position: Array, size: Array, rotation: Array = [0, 0, 0], sides: int = 6) -> Dictionary:
	return {"op": op, "kind": kind, "position": position, "size": size, "rotation": rotation, "sides": sides}


func _add_part(pack: VoxelContentPack, id: String, name: String, forms: Array, slots: Array, color: Color) -> void:
	pack.part_defs[id] = {
		"id": id,
		"name": name,
		"forms": forms,
		"slots": slots,
		"base_color": VoxelContentPack.acolor(color),
		"texture": "textures/parts/%s.png" % id,
	}


func _make_parts(pack: VoxelContentPack) -> void:
	_add_part(pack, "body", "Torse",
		[_form("add", "box", [0, 2.0, 0], [2.0, 2.0, 1.1])],
		[
			_slot("head", [0, 3.0, 0]),
			_slot("arm_l", [-1.08, 2.75, 0]),
			_slot("arm_r", [1.08, 2.75, 0]),
			_slot("leg_l", [-0.5, 1.0, 0]),
			_slot("leg_r", [0.5, 1.0, 0]),
		],
		Color(0.34, 0.5, 0.7))
	_add_part(pack, "head", "Tête",
		[
			_form("add", "box", [0, 0.625, 0], [1.25, 1.25, 1.25]),
			_form("subtract", "box", [0, 0.78, 0.625], [1.0, 0.22, 0.22]),
		],
		[_slot("top", [0, 1.25, 0])],
		Color(0.46, 0.64, 0.86))
	_add_part(pack, "crystal", "Cristal",
		[
			_form("add", "prism", [0, 0.22, 0], [0.42, 0.44, 0.42], [0, 0, 0], 6),
		],
		[],
		Color(0.27, 0.82, 0.96))
	_add_part(pack, "arm", "Bras",
		[
			_form("add", "box", [0, -0.95, 0], [0.55, 1.9, 0.55]),
			_form("add", "box", [0, -1.95, 0.08], [0.68, 0.32, 0.68]),
		],
		[_slot("hand", [0, -2.15, 0])],
		Color(0.26, 0.39, 0.56))
	_add_part(pack, "leg", "Jambe",
		[
			_form("add", "box", [0, -0.5, 0], [0.78, 1.0, 0.82]),
			_form("add", "box", [0, -0.94, 0.12], [0.86, 0.16, 1.1]),
		],
		[],
		Color(0.23, 0.34, 0.5))
	# A standalone demo part built from several boxes and a subtract.
	_add_part(pack, "anvil", "Enclume",
		[
			_form("add", "box", [0, 0.15, 0], [1.4, 0.3, 0.8]),
			_form("add", "box", [0, 0.55, 0], [0.7, 0.5, 0.55]),
			_form("add", "box", [0, 0.95, 0], [1.8, 0.35, 0.9]),
			_form("add", "box", [-1.12, 0.78, 0], [0.5, 0.36, 0.55]),
			_form("add", "prism", [1.08, 0.95, 0], [0.6, 0.35, 0.5], [0, 45, 0], 4),
		],
		[_slot("top", [0, 1.15, 0])],
		Color(0.36, 0.4, 0.47))
	for id in ["body", "head", "crystal", "arm", "leg", "anvil"]:
		var part := pack.build_part(id)
		pack.save_part_texture(id, part.generate_texture(512))


func _node(node_name: String, part_id: String, parent: int, slot: String = "", position: Array = [0, 0, 0], rotation: Array = [0, 0, 0], scale: Array = [1, 1, 1]) -> Dictionary:
	return {"name": node_name, "part_id": part_id, "parent": parent, "slot": slot, "position": position, "rotation": rotation, "scale": scale}


func _make_models(pack: VoxelContentPack) -> void:
	pack.model_defs["golem"] = {
		"id": "golem",
		"name": "Golem de pierre",
		"nodes": [
			_node("body", "body", -1),
			_node("head", "head", 0, "head"),
			_node("crystal", "crystal", 1, "top"),
			_node("arm_l", "arm", 0, "arm_l"),
			_node("arm_r", "arm", 0, "arm_r"),
			_node("leg_l", "leg", 0, "leg_l"),
			_node("leg_r", "leg", 0, "leg_r"),
		],
	}
	pack.model_defs["statue"] = {
		"id": "statue",
		"name": "Statue au marteau",
		"nodes": [
			_node("body", "body", -1),
			_node("head", "head", 0, "head"),
			_node("crystal", "crystal", 1, "top"),
			_node("arm_r", "arm", 0, "arm_r", [0, 0, 0], [0, 0, -55]),
			_node("hammer", "anvil", 3, "hand", [0, 0, 0], [0, 0, 90], [0.45, 0.45, 0.45]),
		],
	}


func _key(time: float, value: Array, interpolation: String = "linear") -> Dictionary:
	return {"time": time, "value": value, "interpolation": interpolation}


func _track(target: String, node: String, slot: String, keys: Array) -> Dictionary:
	return {"target": target, "node": node, "slot": slot, "keys": keys}


func _make_animations(pack: VoxelContentPack) -> void:
	pack.anim_defs["walk"] = {
		"id": "walk",
		"name": "Marche",
		"model": "golem",
		"duration": 1.0,
		"loop": true,
		"tracks": [
			_track("rotation", "body", "arm_l", [_key(0.0, [28, 0, 0]), _key(0.5, [-28, 0, 0]), _key(1.0, [28, 0, 0])]),
			_track("rotation", "body", "arm_r", [_key(0.0, [-28, 0, 0]), _key(0.5, [28, 0, 0]), _key(1.0, [-28, 0, 0])]),
			_track("rotation", "body", "leg_l", [_key(0.0, [-22, 0, 0]), _key(0.5, [22, 0, 0]), _key(1.0, [-22, 0, 0])]),
			_track("rotation", "body", "leg_r", [_key(0.0, [22, 0, 0]), _key(0.5, [-22, 0, 0]), _key(1.0, [22, 0, 0])]),
			_track("rotation", "body", "head", [_key(0.0, [0, -10, 0]), _key(0.5, [0, 10, 0]), _key(1.0, [0, -10, 0])]),
			_track("translation", "body", "", [_key(0.0, [0, 0, 0], "quadratic"), _key(0.25, [0, 0.1, 0], "quadratic"), _key(0.5, [0, 0, 0], "quadratic"), _key(0.75, [0, 0.1, 0], "quadratic"), _key(1.0, [0, 0, 0])]),
		],
	}
	pack.anim_defs["idle"] = {
		"id": "idle",
		"name": "Respiration",
		"model": "golem",
		"duration": 2.4,
		"loop": true,
		"tracks": [
			_track("rotation", "body", "head", [_key(0.0, [0, -14, 0], "quadratic"), _key(1.2, [0, 14, 0], "quadratic"), _key(2.4, [0, -14, 0])]),
			_track("rotation", "body", "arm_l", [_key(0.0, [4, 0, 4]), _key(1.2, [7, 0, 9], "quadratic"), _key(2.4, [4, 0, 4])]),
			_track("rotation", "body", "arm_r", [_key(0.0, [4, 0, -4]), _key(1.2, [7, 0, -9], "quadratic"), _key(2.4, [4, 0, -4])]),
			_track("scale", "crystal", "", [_key(0.0, [0.9, 0.9, 0.9]), _key(1.2, [1.1, 1.18, 1.1], "quadratic"), _key(2.4, [0.9, 0.9, 0.9])]),
		],
	}


# ---------------------------------------------------------------------------
# Procedural pixel-art atlas (4x4 tiles, 16x16 pixels each, scaled x4)
# ---------------------------------------------------------------------------

static func _rand(x: int, y: int, salt: int) -> float:
	var h := (x * 374761393 + y * 668265263 + salt * 1274126177) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = (h ^ (h >> 16)) & 0x7fffffff
	return float(h & 0xffff) / 65535.0


static func _shade(color: Color, amount: float) -> Color:
	return Color(clampf(color.r + amount, 0.0, 1.0), clampf(color.g + amount, 0.0, 1.0), clampf(color.b + amount, 0.0, 1.0), 1.0)


func _tile_color(tile: int, x: int, y: int) -> Color:
	var n := _rand(x, y, tile * 7 + 1) - 0.5
	match tile:
		0: # stone
			var base := Color(0.47, 0.5, 0.55)
			var c := _shade(base, n * 0.12)
			if y % 8 == 0 or (x + ((y / 8) * 4)) % 8 == 0:
				c = _shade(c, -0.08)
			return c
		1: # dirt
			var c := _shade(Color(0.42, 0.29, 0.19), n * 0.14)
			if _rand(x, y, 91) > 0.9:
				c = _shade(c, -0.1)
			return c
		2: # grass top
			var c := _shade(Color(0.28, 0.56, 0.25), n * 0.16)
			if _rand(x, y, 33) > 0.88:
				c = _shade(c, 0.09)
			return c
		3: # grass side
			var edge := 4 + int(_rand(x, 0, 44) * 2.0)
			if y < edge:
				return _shade(Color(0.28, 0.56, 0.25), n * 0.14)
			return _shade(Color(0.42, 0.29, 0.19), n * 0.14)
		4: # wood side
			var base := Color(0.43, 0.3, 0.18)
			var stripe := 0.06 if (x % 4) < 2 else -0.04
			var c := _shade(base, stripe + n * 0.1)
			if (x == 3 or x == 11) and _rand(x, y, 17) > 0.55:
				c = _shade(c, -0.08)
			return c
		5: # wood top rings
			var dx := x - 7.5
			var dy := y - 7.5
			var d := sqrt(dx * dx + dy * dy)
			var rings := 0.07 if int(d) % 3 == 0 else -0.03
			return _shade(Color(0.5, 0.36, 0.22), rings + n * 0.05)
		6: # leaves
			var c := _shade(Color(0.16, 0.42, 0.2), n * 0.2)
			if _rand(x, y, 61) > 0.84:
				c = _shade(c, 0.1)
			elif _rand(x, y, 62) > 0.86:
				c = _shade(c, -0.08)
			return c
		7: # sand
			return _shade(Color(0.8, 0.72, 0.48), n * 0.09)
		8: # planks
			var base := Color(0.58, 0.41, 0.24)
			var c := _shade(base, n * 0.08)
			if y % 4 == 0:
				c = _shade(c, -0.13)
			elif (y / 4) % 2 == 0 and x == 7:
				c = _shade(c, -0.1)
			elif (y / 4) % 2 == 1 and x == 15:
				c = _shade(c, -0.1)
			return c
		9: # stone bricks
			var base := Color(0.5, 0.52, 0.57)
			var row := y / 4
			var offset := (row % 2) * 4
			var c := _shade(base, n * 0.08)
			if y % 4 == 0 or (x + offset) % 8 == 0:
				c = _shade(c, -0.15)
			return c
		10: # mossy stone
			var base := _shade(Color(0.47, 0.5, 0.55), n * 0.1)
			var moss := _rand(x / 2, y / 2, 73)
			if moss > 0.62:
				base = _shade(Color(0.28, 0.5, 0.28), n * 0.14)
			return base
		11: # ore
			var base := _shade(Color(0.46, 0.49, 0.54), n * 0.1)
			var r := _rand(x / 2, y / 2, 83)
			if r > 0.86:
				return Color(0.25, 0.85, 0.95)
			if r < 0.07:
				return Color(0.98, 0.8, 0.3)
			return base
		12:
			return _shade(Color(0.85, 0.66, 0.25), n * 0.08)
		13:
			return _shade(Color(0.22, 0.74, 0.9), n * 0.08)
		14:
			return _shade(Color(0.2, 0.24, 0.34), n * 0.08)
		_:
			return _shade(Color(0.75, 0.35, 0.35), n * 0.08)


func _make_atlas() -> Image:
	const CELL := 16
	const SCALE := 4
	const TEX := CELL * SCALE
	var image := Image.create(TEX * 4, TEX * 4, false, Image.FORMAT_RGBA8)
	image.fill(Color("#0A1120"))
	for tile in 16:
		var col := tile % 4
		var row := tile / 4
		for y in CELL:
			for x in CELL:
				var color := _tile_color(tile, x, y)
				for sy in SCALE:
					for sx in SCALE:
						image.set_pixel(col * TEX + x * SCALE + sx, row * TEX + y * SCALE + sy, color)
	return image
