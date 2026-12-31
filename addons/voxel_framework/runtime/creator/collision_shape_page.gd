extends Control
## In-game Collision Shape editor: shared SketchUp-style workspace (Crayon + Pousser/Tirer)
## for geometry-only collision shapes, plus box/prism/hole helpers and explicit render import.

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
var _undo_button: Button
var _box_min_edits: Array[SpinBox] = []
var _box_max_edits: Array[SpinBox] = []
var _prism_center_edits: Array[SpinBox] = []
var _prism_sides_spin: SpinBox
var _prism_radius_spin: SpinBox
var _prism_height_spin: SpinBox
var _prism_rotation_spin: SpinBox
var _import_select: OptionButton
var _import_confirm: ConfirmationDialog

var _selected_id := ""
var _shape: VoxelCollisionShape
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
	if _selected_id != "" and pack.collision_shape_defs.has(_selected_id):
		_select(_selected_id, false)
	elif not pack.collision_shape_defs.is_empty():
		var ids: Array = pack.collision_shape_defs.keys()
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

	var left := Ui.panel()
	left.custom_minimum_size.x = 250
	root.add_child(left)
	var left_box := Ui.vbox(8)
	left.add_child(left_box)
	left_box.add_child(Ui.section("COLLISIONS"))
	left_box.add_child(Ui.wrapped_muted("Géométrie seule, sans slots ni UV. Absente d'un voxel = traversable. L'import depuis une forme de rendu est une copie explicite."))
	var list_scroll := Ui.scroll()
	list_scroll.custom_minimum_size.y = 330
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
	left_box.add_child(Ui.section("IMPORT RENDU → COLLISION"))
	_import_select = Ui.option([], "")
	left_box.add_child(_import_select)
	var import_btn := Ui.button("Importer (copie)…")
	import_btn.pressed.connect(_on_import_pressed)
	left_box.add_child(import_btn)
	left_box.add_child(Ui.wrapped_muted("Copie uniquement les positions des polygones. Aucun lien : les modifications ultérieures du rendu ne touchent pas la collision."))
	left_box.add_child(Ui.divider())
	var tip := Ui.wrapped_muted("Astuce : outil Crayon pour dessiner un profil sur une face ou au sol (y=0), puis Pousser/Tirer pour extruder ou creuser dans le cube unité.")
	left_box.add_child(tip)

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

	var right := Ui.panel()
	right.custom_minimum_size.x = 336
	root.add_child(right)
	var right_scroll := Ui.scroll()
	right.add_child(right_scroll)
	var props := Ui.vbox(8)
	props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(props)
	props.add_child(Ui.section("PROPRIÉTÉS"))
	props.add_child(Ui.muted("Nom affiché"))
	_name_edit = Ui.line_edit("", "Nom de la collision")
	_name_edit.text_changed.connect(_on_name_changed)
	_name_edit.focus_exited.connect(_refresh_list)
	props.add_child(_name_edit)
	_info_label = Ui.muted("")
	props.add_child(_info_label)
	_validation_label = Ui.label("", "CalloutLabel")
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_validation_label)
	props.add_child(Ui.divider())
	props.add_child(Ui.section("BOÎTE (AJOUT / SOUSTRACTION)"))
	var min_row := Ui.vec3_row("Min", Vector3(0.25, 0.0, 0.25), 0.0, 1.0, 0.05, func(_v): pass)
	props.add_child(min_row)
	_collect_spinboxes(min_row, _box_min_edits)
	var max_row := Ui.vec3_row("Max", Vector3(0.75, 0.75, 0.75), 0.0, 1.0, 0.05, func(_v): pass)
	props.add_child(max_row)
	_collect_spinboxes(max_row, _box_max_edits)
	var box_actions := Ui.hbox(6)
	props.add_child(box_actions)
	var add_box_btn := Ui.button("Ajouter +", true)
	add_box_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_box_btn.pressed.connect(_apply_add_box)
	box_actions.add_child(add_box_btn)
	var sub_box_btn := Ui.button("Soustraire −", false, true)
	sub_box_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_box_btn.pressed.connect(_apply_subtract_box)
	box_actions.add_child(sub_box_btn)
	props.add_child(Ui.divider())
	props.add_child(Ui.section("PRISME CONVEXE"))
	var center_row := Ui.vec3_row("Centre", Vector3(0.5, 0.5, 0.5), 0.0, 1.0, 0.05, func(_v): pass)
	props.add_child(center_row)
	_collect_spinboxes(center_row, _prism_center_edits)
	var prism_grid := GridContainer.new()
	prism_grid.columns = 2
	props.add_child(prism_grid)
	prism_grid.add_child(Ui.muted("Côtés"))
	_prism_sides_spin = Ui.spin(3, 12, 1, 6, 0)
	prism_grid.add_child(_prism_sides_spin)
	prism_grid.add_child(Ui.muted("Rayon"))
	_prism_radius_spin = Ui.spin(0.05, 0.9, 0.05, 0.3, 2)
	prism_grid.add_child(_prism_radius_spin)
	prism_grid.add_child(Ui.muted("Hauteur"))
	_prism_height_spin = Ui.spin(0.05, 1.0, 0.05, 0.6, 2)
	prism_grid.add_child(_prism_height_spin)
	prism_grid.add_child(Ui.muted("Rotation Y°"))
	_prism_rotation_spin = Ui.spin(-180.0, 180.0, 5.0, 0.0, 1)
	prism_grid.add_child(_prism_rotation_spin)
	var add_prism_btn := Ui.button("Ajouter le prisme +", true)
	add_prism_btn.pressed.connect(_apply_add_prism)
	props.add_child(add_prism_btn)
	props.add_child(Ui.divider())
	props.add_child(Ui.section("BASE"))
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
	var clear_btn := Ui.button("Vider la collision")
	clear_btn.pressed.connect(_on_clear_shape)
	props.add_child(clear_btn)
	_undo_button = Ui.button("Annuler la dernière opération")
	_undo_button.pressed.connect(_on_undo)
	props.add_child(_undo_button)
	_message_label = Ui.muted("")
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_message_label)

	_import_confirm = ConfirmationDialog.new()
	_import_confirm.title = "Remplacer la collision ?"
	_import_confirm.dialog_text = "Importer copie la géométrie de la forme de rendu et remplace la forme de collision actuelle. Continuer ?"
	_import_confirm.confirmed.connect(_on_import_confirmed)
	add_child(_import_confirm)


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
	return ""


func _set_message(text: String, is_error: bool = false) -> void:
	_message_label.text = text
	_message_label.add_theme_color_override("font_color", Color("#F87171") if is_error else Color("#34D399"))


func _workspace_build_candidate(profile: Array[Vector3], normal: Vector3, signed_depth: float, _slot: String) -> Dictionary:
	if _shape == null:
		return {"ok": false, "error": "Aucune collision."}
	var temp := VoxelCollisionShape.new()
	temp.set_collision_data(_shape.get_collision_data())
	var err: String = temp.push_pull_profile(PackedVector3Array(profile), normal, signed_depth)
	if err != "":
		return {"ok": false, "error": err}
	var mesh: ArrayMesh = temp.build_preview_mesh()
	if mesh == null or mesh.get_surface_count() == 0:
		return {"ok": false, "error": "L'opération ne produit aucune géométrie."}
	return {"ok": true, "mesh": mesh, "material": _collision_material()}


func _workspace_commit_profile(profile: Array[Vector3], normal: Vector3, signed_depth: float, _slot: String) -> String:
	if _shape == null or _selected_id == "":
		return "Aucune collision."
	_push_undo()
	var err: String = _shape.push_pull_profile(PackedVector3Array(profile), normal, signed_depth)
	if err != "":
		_undo_stack.pop_back()
		_set_message(err, true)
		return err
	_selected_face = -1
	pack.collision_shape_defs[_selected_id]["data"] = VoxelContentPack.collision_shape_to_dict(_shape)
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_set_message("Profil extrudé (%s)." % ("creuser" if signed_depth < 0.0 else "ajout"))
	return ""


func _on_workspace_refresh() -> void:
	_refresh_all()


func _collect_spinboxes(node: Node, target: Array[SpinBox]) -> void:
	for child in node.get_children():
		if child is SpinBox:
			target.append(child)
		else:
			_collect_spinboxes(child, target)


func _sorted_ids() -> Array:
	var ids: Array = pack.collision_shape_defs.keys()
	ids.sort()
	return ids


func _refresh_list() -> void:
	if _list_box == null:
		return
	Ui.clear(_list_box)
	for id in _sorted_ids():
		var def: Dictionary = pack.collision_shape_defs[id]
		var btn := Ui.list_button(str(def.get("name", id)), str(id) == _selected_id, func(): _select(str(id), true))
		btn.tooltip_text = "id: %s" % id
		_list_box.add_child(btn)


func _refresh_import_options() -> void:
	if _import_select == null:
		return
	Ui.clear_option(_import_select)
	var ids: Array = pack.shape_defs.keys()
	ids.sort()
	for id in ids:
		_import_select.add_item(str(pack.shape_defs[id].get("name", id)), _import_select.item_count)
		_import_select.set_item_metadata(_import_select.item_count - 1, str(id))
	if _import_select.item_count == 0:
		_import_select.add_item("—")
		_import_select.set_item_metadata(0, "")


func _select(id: String, reset_camera: bool) -> void:
	if not pack.collision_shape_defs.has(id):
		return
	_selected_id = id
	_shape = pack.collision_shape_resource(id)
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


func _refresh_all() -> void:
	_updating = true
	var has_shape := _shape != null
	_name_edit.editable = has_shape
	if has_shape:
		_name_edit.text = str(pack.collision_shape_defs[_selected_id].get("name", _selected_id))
	else:
		_name_edit.text = ""
	_undo_button.disabled = _undo_stack.is_empty()
	_updating = false
	_refresh_import_options()
	_update_info()
	_refresh_preview()
	if _workspace != null:
		_workspace.rebuild_overlay()
		_workspace.refresh_ui()


func _collision_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.68, 0.92)
	material.roughness = 0.7
	material.metallic = 0.05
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
		mesh.surface_set_material(0, _collision_material())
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
		})


func _update_info() -> void:
	if _shape == null:
		_info_label.text = "Aucune collision."
		_validation_label.text = ""
		return
	_info_label.text = "Polygones : %d · cube plein : %s" % [_shape.polygon_count(), "oui" if _shape.is_full_cube() else "non"]
	var errors: Array = _shape.validate()
	if errors.is_empty():
		_validation_label.text = "Collision valide."
		_validation_label.add_theme_color_override("font_color", Color("#34D399"))
	else:
		_validation_label.text = "%d erreur(s) : %s" % [errors.size(), " · ".join(errors.slice(0, 2))]
		_validation_label.add_theme_color_override("font_color", Color("#F87171"))


func _on_name_changed(new_name: String) -> void:
	if _updating or _selected_id == "" or not pack.collision_shape_defs.has(_selected_id):
		return
	pack.collision_shape_defs[_selected_id]["name"] = new_name.strip_edges()
	if creator != null:
		creator.notify_changed("")


func _push_undo() -> void:
	if _shape == null:
		return
	_undo_stack.append(VoxelContentPack.collision_shape_to_dict(_shape).duplicate(true))
	if _undo_stack.size() > 32:
		_undo_stack.pop_front()


func _commit_shape() -> void:
	if _shape == null or _selected_id == "":
		return
	pack.collision_shape_defs[_selected_id]["data"] = VoxelContentPack.collision_shape_to_dict(_shape)
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_refresh_all()


func _vec_from_spins(spins: Array) -> Vector3:
	var values: Array = []
	for spin in spins:
		values.append((spin as SpinBox).value)
	if values.size() < 3:
		return Vector3.ZERO
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


func _apply_add_box() -> void:
	if _shape == null:
		return
	if _workspace != null:
		_workspace.reset()
	_push_undo()
	var err: String = _shape.add_box(_vec_from_spins(_box_min_edits), _vec_from_spins(_box_max_edits))
	if err != "":
		_undo_stack.pop_back()
		_set_message(err, true)
		return
	_set_message("Boîte ajoutée.")
	_selected_face = -1
	_commit_shape()


func _apply_subtract_box() -> void:
	if _shape == null:
		return
	if _workspace != null:
		_workspace.reset()
	_push_undo()
	var err: String = _shape.subtract_box(_vec_from_spins(_box_min_edits), _vec_from_spins(_box_max_edits))
	if err != "":
		_undo_stack.pop_back()
		_set_message(err, true)
		return
	_set_message("Boîte soustraite.")
	_selected_face = -1
	_commit_shape()


func _apply_add_prism() -> void:
	if _shape == null:
		return
	if _workspace != null:
		_workspace.reset()
	_push_undo()
	var err: String = _shape.add_convex_prism(_vec_from_spins(_prism_center_edits), int(_prism_sides_spin.value), float(_prism_radius_spin.value), float(_prism_height_spin.value), float(_prism_rotation_spin.value))
	if err != "":
		_undo_stack.pop_back()
		_set_message(err, true)
		return
	_set_message("Prisme convexe ajouté.")
	_selected_face = -1
	_commit_shape()


## Legacy/API face extrusion (kept for scripts); UI uses Crayon + Pousser/Tirer.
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
	_set_message("Face extrudée." if sign_value > 0.0 else "Poche creusée.")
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
	_shape.make_box(Vector3.ZERO, Vector3.ONE)
	_selected_face = -1
	_set_message("Collision réinitialisée : cube 1×1×1.")
	_commit_shape()


func _on_clear_shape() -> void:
	if _shape == null:
		return
	if _workspace != null:
		_workspace.reset()
	_push_undo()
	_shape.clear()
	_selected_face = -1
	_set_message("Collision vidée : dessinez un profil au sol (y=0) avec le Crayon.")
	_commit_shape()
	if _workspace != null and _faces.is_empty():
		_workspace.set_tool("pencil")


func _on_undo() -> void:
	if _shape == null or _undo_stack.is_empty():
		return
	if _workspace != null:
		_workspace.reset()
	var data: Dictionary = _undo_stack.pop_back()
	_shape.set_collision_data(data)
	_selected_face = -1
	_message_label.text = "Opération annulée."
	_message_label.add_theme_color_override("font_color", Color("#A9BCD8"))
	_commit_shape()


func _on_import_pressed() -> void:
	if _shape == null:
		return
	_import_confirm.set_meta("render_id", str(_import_select.get_item_metadata(_import_select.selected)))
	_import_confirm.popup_centered()


func _on_import_confirmed() -> void:
	var render_id := str(_import_confirm.get_meta("render_id", ""))
	if render_id == "":
		render_id = str(_import_select.get_item_metadata(_import_select.selected))
	_import_from_render(render_id)


## Explicit copy-import: copies polygon positions only (slots/UVs stripped).
func _import_from_render(render_id: String) -> bool:
	if _shape == null or not pack.shape_defs.has(render_id):
		_set_message("Forme de rendu introuvable.", true)
		return false
	if _workspace != null:
		_workspace.reset()
	_push_undo()
	var data: Dictionary = pack.render_polygons_as_collision_data(render_id)
	_shape.set_collision_data(data)
	_selected_face = -1
	_set_message("Import copié depuis « %s » (géométrie seule)." % render_id)
	_commit_shape()
	return true


func _on_new() -> void:
	var id := VoxelContentPack.next_id("collision", pack.collision_shape_defs)
	var shape := VoxelCollisionShape.new()
	shape.make_box(Vector3.ZERO, Vector3.ONE)
	var display := "Collision %d" % (pack.collision_shape_defs.size() + 1)
	pack.collision_shape_defs[id] = {"id": id, "name": display, "data": VoxelContentPack.collision_shape_to_dict(shape)}
	pack.invalidate()
	_selected_id = id
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Nouvelle collision « %s »." % display)


func _on_duplicate() -> void:
	if _selected_id == "" or not pack.collision_shape_defs.has(_selected_id):
		return
	var source: Dictionary = pack.collision_shape_defs[_selected_id]
	var id := VoxelContentPack.next_id(str(_selected_id), pack.collision_shape_defs)
	pack.collision_shape_defs[id] = {
		"id": id,
		"name": str(source.get("name", _selected_id)) + " copie",
		"data": (source.get("data", {}) as Dictionary).duplicate(true),
	}
	pack.invalidate()
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Collision dupliquée.")


func _on_delete() -> void:
	if _selected_id == "" or not pack.collision_shape_defs.has(_selected_id):
		return
	if _workspace != null:
		_workspace.reset()
	pack.collision_shape_defs.erase(_selected_id)
	pack.invalidate()
	_selected_id = ""
	_shape = null
	_selected_face = -1
	_undo_stack.clear()
	_refresh_list()
	if not pack.collision_shape_defs.is_empty():
		var ids: Array = _sorted_ids()
		_select(str(ids[0]), true)
	else:
		_refresh_all()
	if creator != null:
		creator.notify_changed("Collision supprimée.")
