extends Control
## In-game Shape editor: shared SketchUp-style workspace (Crayon + Pousser/Tirer)
## for free drawn profiles on faces or y=0 ground, plus holes/base helpers.

const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")

var pack: VoxelContentPack
var creator = null

var _built := false
var _list_box: VBoxContainer
var _workspace: VoxelSketchWorkspace
var _preview: VoxelPreviewStage
var _name_edit: LineEdit
var _info_label: Label
var _validation_label: Label
var _message_label: Label
var _open_button: Button
var _ground_slot_select: OptionButton

var _selected_id := ""
var _shape: VoxelShape
var _faces: Array = []
var _selected_face := -1
var _undo_stack: Array = []
var _preview_initialized := false
var _updating := false


func setup(p_pack: VoxelContentPack, p_creator) -> void:
	pack = p_pack
	creator = p_creator
	if not _built:
		_build()
		_built = true
	_refresh_list()
	if _selected_id != "" and pack.shape_defs.has(_selected_id):
		_select(_selected_id, false)
	elif not pack.shape_defs.is_empty():
		var ids: Array = pack.shape_defs.keys()
		ids.sort()
		_select(str(ids[0]), true)
	else:
		_selected_id = ""
		_shape = null
		_refresh_all()


func on_shown() -> void:
	_refresh_list()
	_refresh_all()


func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)
	var root := Ui.hbox(12)
	margin.add_child(root)

	# ---- Left column: shape list ----
	var left := Ui.panel()
	left.custom_minimum_size.x = 248
	root.add_child(left)
	var left_box := Ui.vbox(8)
	left.add_child(left_box)
	left_box.add_child(Ui.section("FORMES"))
	left_box.add_child(Ui.muted("Formes convexes CSG placées dans une cellule voxel 1×1×1."))
	var list_scroll := Ui.scroll()
	list_scroll.custom_minimum_size.y = 360
	left_box.add_child(list_scroll)
	_list_box = Ui.vbox(4)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(_list_box)
	var actions := Ui.hbox(6)
	left_box.add_child(actions)
	var new_btn := Ui.button("Nouvelle", true)
	new_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_btn.pressed.connect(_on_new)
	actions.add_child(new_btn)
	var dup_btn := Ui.button("Dupliquer")
	dup_btn.pressed.connect(_on_duplicate)
	actions.add_child(dup_btn)
	var del_btn := Ui.button("Suppr.", false, true)
	del_btn.pressed.connect(_on_delete)
	actions.add_child(del_btn)
	left_box.add_child(Ui.divider())
	var tip := Ui.muted("Astuce : outil Crayon pour dessiner un profil sur une face ou au sol (y=0), puis Pousser/Tirer pour extruder ou creuser dans le cube unité.")
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_box.add_child(tip)

	# ---- Center column: shared SketchUp-style modeling workspace ----
	var center_panel := Ui.panel("InspectorPanel")
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center_panel)
	var preview_wrap := Control.new()
	preview_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_wrap.clip_contents = true
	center_panel.add_child(preview_wrap)
	_workspace = VoxelSketchWorkspace.new()
	_workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_wrap.add_child(_workspace)
	_workspace.configure(_workspace_config())
	_preview = _workspace.preview

	# ---- Right column: properties ----
	var right := Ui.panel()
	right.custom_minimum_size.x = 312
	root.add_child(right)
	var right_scroll := Ui.scroll()
	right.add_child(right_scroll)
	var props := Ui.vbox(8)
	props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(props)
	props.add_child(Ui.section("PROPRIÉTÉS"))
	props.add_child(Ui.muted("Nom affiché"))
	_name_edit = Ui.line_edit("", "Nom de la forme")
	_name_edit.text_changed.connect(_on_name_changed)
	_name_edit.text_submitted.connect(func(_t): _refresh_list())
	_name_edit.focus_exited.connect(_refresh_list)
	props.add_child(_name_edit)
	_info_label = Ui.muted("")
	props.add_child(_info_label)
	_validation_label = Ui.label("", "CalloutLabel")
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_validation_label)
	props.add_child(Ui.divider())
	props.add_child(Ui.section("PROFILS DESSINÉS"))
	props.add_child(Ui.wrapped_muted("Les profils dessinés sur une face reprennent son slot ; ceux dessinés au sol (y=0) utilisent le slot choisi ci-dessous."))
	var slot_row := Ui.hbox(6)
	props.add_child(slot_row)
	var slot_lbl := Ui.muted("Slot au sol")
	slot_lbl.custom_minimum_size.x = 86
	slot_row.add_child(slot_lbl)
	_ground_slot_select = Ui.option([], "top")
	_ground_slot_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_row.add_child(_ground_slot_select)
	props.add_child(Ui.divider())
	props.add_child(Ui.section("PERÇAGES & BASE"))
	var hole_row := Ui.hbox(6)
	props.add_child(hole_row)
	for axis in ["X", "Y", "Z"]:
		var hole_btn := Ui.button("Percer " + axis)
		hole_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hole_btn.pressed.connect(func(): _apply_hole(axis))
		hole_row.add_child(hole_btn)
	var reset_btn := Ui.button("Cube de base")
	reset_btn.pressed.connect(_on_reset_cube)
	props.add_child(reset_btn)
	var clear_btn := Ui.button("Vider la forme")
	clear_btn.pressed.connect(_on_clear_shape)
	props.add_child(clear_btn)
	_open_button = Ui.button("Ouvrir dans l'éditeur Voxel")
	_open_button.pressed.connect(func():
		if creator != null and creator.has_method("open_page"):
			creator.open_page("voxel")
	)
	props.add_child(_open_button)
	var undo_btn := Ui.button("Annuler la dernière opération")
	undo_btn.pressed.connect(_on_undo)
	props.add_child(undo_btn)
	_message_label = Ui.muted("")
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_message_label)


func _workspace_config() -> Dictionary:
	return {
		"get_faces": Callable(self, "_workspace_faces"),
		"get_ground_slot": Callable(self, "_workspace_ground_slot"),
		"build_candidate": Callable(self, "_workspace_build_candidate"),
		"commit_profile": Callable(self, "_workspace_commit_profile"),
		"refresh": Callable(self, "_on_workspace_refresh"),
		"use_bounds": true,
		"bounds_min": Vector3.ZERO,
		"bounds_max": Vector3.ONE,
		"max_depth": 1.0,
		"face_draw_radius": 0.0,
		"ground_grid_center": Vector3(0.5, 0.0, 0.5),
		"ground_grid_extent": 0.5,
		"ground_grid_step": 0.125,
		"ground_camera_distance": 3.6,
	}


func _workspace_faces() -> Array:
	return _faces


func _workspace_ground_slot() -> String:
	var slot := Ui.option_value(_ground_slot_select) if _ground_slot_select != null else "top"
	if slot == "" or slot == "—":
		return "top"
	return slot


func _set_message(text: String, is_error: bool = false) -> void:
	_message_label.text = text
	_message_label.add_theme_color_override("font_color", Color("#F87171") if is_error else Color("#34D399"))


func _workspace_build_candidate(profile: Array[Vector3], normal: Vector3, signed_depth: float, slot: String) -> Dictionary:
	if _shape == null:
		return {"ok": false, "error": "Aucune forme."}
	var temp := VoxelShape.new()
	temp.set_shape_data(_shape.get_shape_data())
	var err: String = temp.push_pull_profile(PackedVector3Array(profile), normal, signed_depth, slot)
	if err != "":
		return {"ok": false, "error": err}
	var mesh: ArrayMesh = temp.build_preview_mesh()
	if mesh == null or mesh.get_surface_count() == 0:
		return {"ok": false, "error": "L'opération ne produit aucune géométrie."}
	return {"ok": true, "mesh": mesh, "material": _shape_material()}


func _workspace_commit_profile(profile: Array[Vector3], normal: Vector3, signed_depth: float, slot: String) -> String:
	if _shape == null or _selected_id == "":
		return "Aucune forme."
	_push_undo()
	var err: String = _shape.push_pull_profile(PackedVector3Array(profile), normal, signed_depth, slot)
	if err != "":
		_undo_stack.pop_back()
		_set_message(err, true)
		return err
	_selected_face = -1
	pack.shape_defs[_selected_id]["data"] = VoxelContentPack.shape_to_dict(_shape)
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_set_message("Profil extrudé (%s)." % ("creuser" if signed_depth < 0.0 else "ajout"))
	return ""


func _on_workspace_refresh() -> void:
	_refresh_all()


func _refresh_all() -> void:
	_updating = true
	var has_shape := _shape != null
	_name_edit.editable = has_shape
	if has_shape:
		_name_edit.text = str(pack.shape_defs[_selected_id].get("name", _selected_id))
	else:
		_name_edit.text = ""
	_open_button.disabled = not has_shape
	_updating = false
	_refresh_ground_slot_options()
	_update_info()
	_refresh_preview()
	if _workspace != null:
		_workspace.rebuild_overlay()
		_workspace.refresh_ui()
	if creator != null:
		creator.notify_changed("", false)


func _refresh_ground_slot_options() -> void:
	if _ground_slot_select == null:
		return
	var current := Ui.option_value(_ground_slot_select)
	Ui.clear_option(_ground_slot_select)
	var slots: Array = []
	if _shape != null:
		for slot in _shape.get_slots():
			slots.append(str(slot))
	if slots.is_empty():
		slots.append("top")
	for slot in slots:
		_ground_slot_select.add_item(str(slot), _ground_slot_select.item_count)
		_ground_slot_select.set_item_metadata(_ground_slot_select.item_count - 1, str(slot))
	if current != "" and slots.has(current):
		Ui.option_select(_ground_slot_select, current)
	elif slots.has("top"):
		Ui.option_select(_ground_slot_select, "top")
	else:
		Ui.option_select(_ground_slot_select, str(slots[0]))


func _refresh_list() -> void:
	if _list_box == null:
		return
	Ui.clear(_list_box)
	var ids: Array = pack.shape_defs.keys()
	ids.sort()
	for id in ids:
		var def: Dictionary = pack.shape_defs[id]
		var text := str(def.get("name", id))
		var btn := Ui.list_button(text, str(id) == _selected_id, func(): _select(str(id), true))
		btn.tooltip_text = "id: %s" % id
		_list_box.add_child(btn)


func _select(id: String, reset_camera: bool) -> void:
	if not pack.shape_defs.has(id):
		return
	_selected_id = id
	_shape = pack.shape_resource(id)
	_selected_face = -1
	_undo_stack.clear()
	_message_label.text = ""
	_preview_initialized = false
	if _workspace != null:
		_workspace.reset()
	_refresh_list()
	_refresh_all()
	if reset_camera or not _preview_initialized:
		_frame_camera()


func _frame_camera() -> void:
	_preview.target = Vector3(0.5, 0.5, 0.5)
	_preview.distance = 3.6
	_preview.yaw = deg_to_rad(35.0)
	_preview.pitch = deg_to_rad(24.0)
	_preview._update_camera()
	_preview_initialized = true


func _shape_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.56, 0.66, 0.82)
	material.roughness = 0.62
	material.metallic = 0.08
	return material


func _refresh_preview() -> void:
	if _preview == null:
		return
	_preview.clear_content()
	_faces = []
	if _shape == null:
		if _workspace != null:
			_workspace.rebuild_overlay()
		return
	_collect_faces()
	var mesh: ArrayMesh = _shape.build_preview_mesh()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, _shape_material())
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		_preview.get_content_root().add_child(instance)
	if _workspace != null:
		_workspace.rebuild_overlay()


func _collect_faces() -> void:
	if _shape == null:
		return
	for i in _shape.polygon_count():
		var polygon: Dictionary = _shape.get_polygon(i)
		var positions: PackedVector3Array = polygon.get("positions", PackedVector3Array())
		if positions.size() < 3:
			continue
		_faces.append({
			"positions": positions,
			"normal": _shape.face_normal(i),
			"centroid": _shape.face_centroid(i),
			"slot": str(polygon.get("slot", "")),
		})


func _update_info() -> void:
	if _shape == null:
		_info_label.text = "Aucune forme."
		_validation_label.text = ""
		return
	var info: Dictionary = _shape.get_mesh_info()
	var volume := float(info.get("material_volume", 0.0))
	_info_label.text = "Faces : %d  ·  Triangles : %d\nVolume matière : %.3f\nCoques : %d (%d ext. / %d int.)  ·  Fermée : %s\nCube plein : %s" % [
		int(info.get("polygons", 0)), int(info.get("triangles", 0)), volume,
		int(info.get("shells", 0)), int(info.get("outer_shells", 0)), int(info.get("inner_shells", 0)),
		"oui" if bool(info.get("closed", false)) else "non",
		"oui" if bool(info.get("is_full_cube", false)) else "non"]
	var errors: Array = _shape.validate()
	if errors.is_empty():
		_validation_label.text = "Forme valide."
		_validation_label.add_theme_color_override("font_color", Color("#34D399"))
	else:
		_validation_label.text = "%d erreur(s) : %s" % [errors.size(), " · ".join(errors.slice(0, 2))]
		_validation_label.add_theme_color_override("font_color", Color("#F87171"))


func _on_name_changed(new_name: String) -> void:
	if _updating or _selected_id == "" or not pack.shape_defs.has(_selected_id):
		return
	pack.shape_defs[_selected_id]["name"] = new_name.strip_edges()
	if creator != null:
		creator.notify_changed("")


func _push_undo() -> void:
	if _shape == null:
		return
	_undo_stack.append(VoxelContentPack.shape_to_dict(_shape).duplicate(true))
	if _undo_stack.size() > 32:
		_undo_stack.pop_front()


## Legacy/API face extrusion (kept for scripts/tests); UI uses Crayon + Pousser/Tirer.
func _apply_extrude(sign_value: float) -> void:
	if _shape == null or _selected_face < 0:
		return
	var depth := _workspace.get_depth_value() if _workspace != null else 0.2
	if depth < 0.02:
		depth = 0.2
	_push_undo()
	var err: String = _shape.extrude_face(_selected_face, sign_value * depth)
	if err != "":
		_undo_stack.pop_back()
		_set_message(err, true)
		return
	_set_message("Face extrudée." if sign_value > 0.0 else "Poches creusées.")
	_selected_face = -1
	_commit_shape()


func _apply_hole(axis: String) -> void:
	if _shape == null:
		return
	if _workspace != null:
		_workspace.reset()
	_push_undo()
	var minimum := Vector3.ZERO
	var maximum := Vector3.ZERO
	match axis:
		"X":
			minimum = Vector3(-0.05, 0.3, 0.3)
			maximum = Vector3(1.05, 0.7, 0.7)
		"Y":
			minimum = Vector3(0.3, -0.05, 0.3)
			maximum = Vector3(0.7, 1.05, 0.7)
		_:
			minimum = Vector3(0.3, 0.3, -0.05)
			maximum = Vector3(0.7, 0.7, 1.05)
	var err: String = _shape.subtract_box(minimum, maximum)
	if err != "":
		_undo_stack.pop_back()
		_set_message(err, true)
		return
	_set_message("Perçage axe %s effectué." % axis)
	_selected_face = -1
	_commit_shape()


func _on_reset_cube() -> void:
	if _shape == null:
		return
	if _workspace != null:
		_workspace.reset()
	_push_undo()
	_shape.make_box(1.0)
	_selected_face = -1
	_set_message("Forme réinitialisée : cube 1×1×1.")
	_commit_shape()


func _on_clear_shape() -> void:
	if _shape == null:
		return
	if _workspace != null:
		_workspace.reset()
	_push_undo()
	_shape.set_polygons([])
	_selected_face = -1
	_set_message("Forme vidée : dessinez un profil au sol (y=0) avec le Crayon.")
	_commit_shape()
	if _workspace != null and _faces.is_empty():
		_workspace.set_tool("pencil")


func _on_undo() -> void:
	if _shape == null or _undo_stack.is_empty():
		return
	if _workspace != null:
		_workspace.reset()
	var data: Dictionary = _undo_stack.pop_back()
	_shape.set_shape_data(data)
	_selected_face = -1
	_message_label.text = "Opération annulée."
	_message_label.add_theme_color_override("font_color", Color("#A9BCD8"))
	_commit_shape()


func _commit_shape() -> void:
	if _shape == null or _selected_id == "":
		return
	pack.shape_defs[_selected_id]["data"] = VoxelContentPack.shape_to_dict(_shape)
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_refresh_all()


func _on_new() -> void:
	var id := VoxelContentPack.next_id("shape", pack.shape_defs)
	var shape := VoxelShape.new()
	shape.make_box(1.0)
	var display := "Forme %d" % (pack.shape_defs.size() + 1)
	pack.shape_defs[id] = {"id": id, "name": display, "data": VoxelContentPack.shape_to_dict(shape)}
	pack.invalidate()
	_selected_id = id
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Nouvelle forme « %s »." % display)


func _on_duplicate() -> void:
	if _selected_id == "" or not pack.shape_defs.has(_selected_id):
		return
	var source: Dictionary = pack.shape_defs[_selected_id]
	var id := VoxelContentPack.next_id(str(_selected_id), pack.shape_defs)
	pack.shape_defs[id] = {
		"id": id,
		"name": str(source.get("name", _selected_id)) + " copie",
		"data": (source.get("data", {}) as Dictionary).duplicate(true),
	}
	pack.invalidate()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Forme dupliquée.")
	_refresh_list()


func _on_delete() -> void:
	if _selected_id == "" or not pack.shape_defs.has(_selected_id):
		return
	if _workspace != null:
		_workspace.reset()
	pack.shape_defs.erase(_selected_id)
	pack.invalidate()
	_selected_id = ""
	_shape = null
	_selected_face = -1
	_undo_stack.clear()
	_refresh_list()
	if not pack.shape_defs.is_empty():
		var ids: Array = pack.shape_defs.keys()
		ids.sort()
		_select(str(ids[0]), true)
	else:
		_refresh_all()
	if creator != null:
		creator.notify_changed("Forme supprimée.")
