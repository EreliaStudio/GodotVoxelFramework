extends Control
## In-game Model Part editor: free geometric forms combined with CSG, articulation slots,
## baked geometry and a generated UV texture that can be repainted outside and reloaded.

const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")

const PALETTE := [
	Color(0.34, 0.5, 0.7), Color(0.46, 0.64, 0.86), Color(0.27, 0.82, 0.96),
	Color(0.36, 0.4, 0.47), Color(0.75, 0.55, 0.32), Color(0.52, 0.72, 0.38),
	Color(0.78, 0.36, 0.36), Color(0.66, 0.5, 0.82)]

var pack: VoxelContentPack
var creator = null

var _built := false
var _list_box: VBoxContainer
var _preview: VoxelPreviewStage
var _name_edit: LineEdit
var _color_picker: ColorPickerButton
var _info_label: Label
var _forms_list: VBoxContainer
var _form_props: VBoxContainer
var _form_summary: Label
var _slots_list: VBoxContainer
var _slot_props: VBoxContainer
var _slot_summary: Label
var _texture_rect: TextureRect
var _texture_path_label: Label
var _texture_hint: Label
var _validation_label: Label
var _message_label: Label
var _delete_button: Button
var _open_model_button: Button
var _regenerate_button: Button
var _export_button: Button
var _reload_button: Button
var _copy_path_button: Button

var _selected_id := ""
var _selected_form := -1
var _selected_slot := -1
var _updating := false
var _preview_initialized := false
var _geometry_dirty := false

# Free-form tools (SketchUp-style selection / pencil / push-pull).
var _baked_faces: Array = []
var _tool := "select"
var _tool_buttons: Dictionary = {}
var _snap_toggle: CheckBox
var _status_label: Label
var _push_depth_label: Label
var _push_depth_spin: SpinBox
var _push_commit_button: Button
var _push_cancel_button: Button
var _overlay_node: Node3D
var _pencil_drawing := false
var _pencil_locked := false
var _pencil_face := -1
var _pencil_plane_origin := Vector3.ZERO
var _pencil_plane_normal := Vector3.UP
var _pencil_points: Array[Vector3] = []
var _hover_valid := false
var _hover_point := Vector3.ZERO
var _hover_face := -1
var _hover_plane_origin := Vector3.ZERO
var _hover_plane_normal := Vector3.UP
var _last_click_msec := 0
var _last_click_screen := Vector2.ZERO
var _push_active := false
var _push_profile: Array[Vector3] = []
var _push_normal := Vector3.UP
var _push_origin := Vector3.ZERO
var _push_face := -1
var _push_is_pending := false
var _push_anchor_screen := Vector2.ZERO
var _push_depth := 0.0
var _push_valid := true
var _push_preview_shown := false
var _updating_push_spin := false

func setup(p_pack: VoxelContentPack, p_creator) -> void:
	pack = p_pack
	creator = p_creator
	if not _built:
		_build()
		_built = true
	_refresh_list()
	var ids := _sorted_ids()
	if _selected_id != "" and pack.part_defs.has(_selected_id):
		_select(_selected_id, false)
	elif not ids.is_empty():
		_select(str(ids[0]), true)
	else:
		_selected_id = ""
		_refresh_all()


func on_shown() -> void:
	_refresh_list()
	_refresh_all()


func _sorted_ids() -> Array:
	var ids: Array = pack.part_defs.keys()
	ids.sort()
	return ids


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

	# ---- Left: parts list ----
	var left := Ui.panel()
	left.custom_minimum_size.x = 248
	root.add_child(left)
	var left_box := Ui.vbox(8)
	left.add_child(left_box)
	left_box.add_child(Ui.section("PARTIES DE MODÈLE"))
	left_box.add_child(Ui.wrapped_muted("Profils dessinés et formes CSG bakeés en mesh, avec slots d'articulation et texture UV générée."))
	var list_scroll := Ui.scroll()
	list_scroll.custom_minimum_size.y = 340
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
	_delete_button = Ui.button("Suppr.", false, true)
	_delete_button.pressed.connect(_on_delete)
	actions.add_child(_delete_button)
	left_box.add_child(Ui.divider())
	_open_model_button = Ui.button("Ouvrir dans l'éditeur Modèle")
	_open_model_button.pressed.connect(func():
		if creator != null and creator.has_method("open_page"):
			creator.open_page("model")
	)
	left_box.add_child(_open_model_button)
	var tip := Ui.muted("Astuce : outil Crayon pour dessiner un profil sur une face ou au sol (y=0), puis Pousser/Tirer pour extruder ou creuser. Les slots servent de pivots pour assembler et animer le modèle.")
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_box.add_child(tip)

	# ---- Center: preview ----
	var center_panel := Ui.panel("InspectorPanel")
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center_panel)
	var preview_wrap := Control.new()
	preview_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_wrap.clip_contents = true
	center_panel.add_child(preview_wrap)
	_preview = VoxelPreviewStage.new()
	_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_wrap.add_child(_preview)
	_preview.clicked.connect(_on_preview_clicked)
	_preview.pointer_moved.connect(_on_preview_pointer_moved)
	var hint_top := Ui.label("APERÇU 3D  ·  PASTILLES OR = SLOTS", "SectionLabel")
	hint_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_top.position = Vector2(14, 10)
	preview_wrap.add_child(hint_top)
	var hint := Ui.muted("Clic droit glisser : orbiter  ·  Molette : zoom")
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.position = Vector2(14, 34)
	preview_wrap.add_child(hint)

	# Floating SketchUp-style tool palette (top center).
	var tool_holder := CenterContainer.new()
	tool_holder.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tool_holder.offset_top = 54
	tool_holder.offset_bottom = 112
	tool_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_wrap.add_child(tool_holder)
	var toolbar := PanelContainer.new()
	toolbar.add_theme_stylebox_override("panel", _overlay_panel_style())
	tool_holder.add_child(toolbar)
	var tool_row := Ui.hbox(6)
	toolbar.add_child(tool_row)
	for entry in [["select", "Sélection", "Orbiter / sélectionner (aucun tracé)"], ["pencil", "Crayon", "Dessiner un profil sur une face ou au sol (y=0)"], ["pushpull", "Pousser/Tirer", "Extruder ou creuser une face ou un profil"]]:
		var tool_btn := Button.new()
		tool_btn.text = entry[1]
		tool_btn.tooltip_text = entry[2]
		tool_btn.focus_mode = Control.FOCUS_NONE
		tool_btn.custom_minimum_size = Vector2(0, 34)
		tool_btn.pressed.connect(func(): _set_tool(entry[0]))
		tool_row.add_child(tool_btn)
		_tool_buttons[entry[0]] = tool_btn
	_snap_toggle = CheckBox.new()
	_snap_toggle.text = "Aimant 0.05"
	_snap_toggle.button_pressed = true
	_snap_toggle.focus_mode = Control.FOCUS_NONE
	_snap_toggle.tooltip_text = "Aligner les points et les profondeurs sur une grille de 0.05"
	_snap_toggle.add_theme_font_size_override("font_size", 12)
	tool_row.add_child(_snap_toggle)

	# SketchUp-style bottom status / measurement bar.
	var status_panel := PanelContainer.new()
	status_panel.add_theme_stylebox_override("panel", _overlay_panel_style())
	status_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status_panel.offset_left = 8
	status_panel.offset_right = -8
	status_panel.offset_top = -66
	status_panel.offset_bottom = -8
	preview_wrap.add_child(status_panel)
	var status_row := Ui.hbox(8)
	status_panel.add_child(status_row)
	_status_label = Ui.muted("")
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color("#DCE8F8"))
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_row.add_child(_status_label)
	_push_depth_label = Ui.muted("Prof.")
	_push_depth_label.visible = false
	status_row.add_child(_push_depth_label)
	_push_depth_spin = Ui.spin(-4.0, 4.0, 0.05, 0.0, 2)
	_push_depth_spin.custom_minimum_size.x = 86
	_push_depth_spin.visible = false
	_push_depth_spin.value_changed.connect(func(v):
		if _updating_push_spin or not _push_active:
			return
		_set_push_depth(float(v), false)
	)
	status_row.add_child(_push_depth_spin)
	_push_commit_button = Ui.button("Valider", true)
	_push_commit_button.visible = false
	_push_commit_button.pressed.connect(_commit_push)
	status_row.add_child(_push_commit_button)
	_push_cancel_button = Ui.button("Annuler")
	_push_cancel_button.visible = false
	_push_cancel_button.pressed.connect(_cancel_active_operation)
	status_row.add_child(_push_cancel_button)

	# ---- Right: properties ----
	var right := Ui.panel()
	right.custom_minimum_size.x = 380
	root.add_child(right)
	var right_scroll := Ui.scroll()
	right.add_child(right_scroll)
	var props := Ui.vbox(8)
	props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(props)

	props.add_child(Ui.section("PROPRIÉTÉS"))
	props.add_child(Ui.muted("Nom affiché"))
	_name_edit = Ui.line_edit("", "Nom de la partie")
	_name_edit.text_changed.connect(_on_name_changed)
	_name_edit.focus_exited.connect(_refresh_list)
	props.add_child(_name_edit)
	var color_row := Ui.hbox(6)
	var color_lbl := Ui.muted("Couleur de base")
	color_lbl.custom_minimum_size.x = 76
	color_row.add_child(color_lbl)
	_color_picker = Ui.color_editor(Color(0.34, 0.5, 0.7), _on_color_changed)
	color_row.add_child(_color_picker)
	props.add_child(color_row)
	_info_label = Ui.muted("")
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_info_label)
	props.add_child(Ui.divider())


	# Forms (drawn profiles + quick CSG primitives)
	props.add_child(Ui.section("FORMES DE LA PARTIE"))
	_forms_list = Ui.vbox(3)
	props.add_child(_forms_list)
	var form_actions := Ui.hbox(6)
	props.add_child(form_actions)
	var add_box := Ui.button("+ Boîte", true)
	add_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_box.pressed.connect(func(): add_form("box", "add"))
	form_actions.add_child(add_box)
	var add_prism := Ui.button("+ Prisme")
	add_prism.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_prism.pressed.connect(func(): add_form("prism", "add"))
	form_actions.add_child(add_prism)
	var add_cut := Ui.button("+ Soustraction", false, true)
	add_cut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_cut.pressed.connect(func(): add_form("box", "subtract"))
	form_actions.add_child(add_cut)
	var del_form := Ui.button("Supprimer la forme")
	del_form.pressed.connect(_on_delete_form)
	props.add_child(del_form)
	_form_summary = Ui.muted("Sélectionnez une forme pour la modifier.")
	props.add_child(_form_summary)
	_form_props = Ui.vbox(6)
	props.add_child(_form_props)
	props.add_child(Ui.divider())

	# Slots
	props.add_child(Ui.section("SLOTS D'ARTICULATION"))
	_slots_list = Ui.vbox(3)
	props.add_child(_slots_list)
	var slot_actions := Ui.hbox(6)
	props.add_child(slot_actions)
	var add_slot_btn := Ui.button("+ Slot", true)
	add_slot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_slot_btn.pressed.connect(_on_add_slot)
	slot_actions.add_child(add_slot_btn)
	var del_slot_btn := Ui.button("Supprimer le slot")
	del_slot_btn.pressed.connect(_on_delete_slot)
	slot_actions.add_child(del_slot_btn)
	_slot_summary = Ui.muted("Sélectionnez un slot pour régler sa position et son orientation.")
	props.add_child(_slot_summary)
	_slot_props = Ui.vbox(6)
	props.add_child(_slot_props)
	props.add_child(Ui.divider())

	# Texture
	props.add_child(Ui.section("TEXTURE GÉNÉRÉE"))
	_texture_hint = Ui.muted("Texture PNG produite à partir des faces de la partie. Redessinez-la dans un logiciel externe puis rechargez-la.")
	_texture_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_texture_hint)
	var tex_holder := CenterContainer.new()
	props.add_child(tex_holder)
	_texture_rect = TextureRect.new()
	_texture_rect.custom_minimum_size = Vector2(200, 200)
	_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_texture_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex_holder.add_child(_texture_rect)
	_texture_path_label = Ui.muted("")
	_texture_path_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	props.add_child(_texture_path_label)
	_copy_path_button = Ui.button("Copier le chemin")
	_copy_path_button.pressed.connect(func():
		if _selected_id != "":
			DisplayServer.clipboard_set(ProjectSettings.globalize_path(pack.part_texture_path(_selected_id)))
			_message_label.text = "Chemin de la texture copié."
			_message_label.add_theme_color_override("font_color", Color("#34D399"))
	)
	props.add_child(_copy_path_button)
	var tex_actions := Ui.hbox(6)
	props.add_child(tex_actions)
	_regenerate_button = Ui.button("Régénérer la texture", true)
	_regenerate_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_regenerate_button.pressed.connect(regenerate_texture)
	tex_actions.add_child(_regenerate_button)
	_reload_button = Ui.button("Recharger")
	_reload_button.pressed.connect(reload_texture)
	tex_actions.add_child(_reload_button)
	_export_button = Ui.button("Exporter vers user://exports")
	_export_button.pressed.connect(export_texture)
	props.add_child(_export_button)
	props.add_child(Ui.divider())

	_validation_label = Ui.label("", "CalloutLabel")
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_validation_label)
	_message_label = Ui.muted("")
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_message_label)


# ---------------------------------------------------------------------------
# List & selection
# ---------------------------------------------------------------------------

func _refresh_list() -> void:
	if _list_box == null:
		return
	Ui.clear(_list_box)
	for id in _sorted_ids():
		var def: Dictionary = pack.part_defs[id]
		var text := str(def.get("name", id))
		var btn := Ui.list_button(text, str(id) == _selected_id, func(): _select(str(id), true))
		btn.tooltip_text = "id: %s · %d forme(s) · %d slot(s)" % [id, (def.get("forms", []) as Array).size(), (def.get("slots", []) as Array).size()]
		_list_box.add_child(btn)


func _select(id: String, reset_camera: bool) -> void:
	if not pack.part_defs.has(id):
		return
	_selected_id = id
	_selected_form = -1
	_selected_slot = -1
	_geometry_dirty = false
	_message_label.text = ""
	_clear_pencil_state()
	_clear_push_state()
	_tool = "select"
	_preview_initialized = false if reset_camera else _preview_initialized
	_refresh_list()
	_refresh_all()
	_refresh_tool_ui()
	if reset_camera or not _preview_initialized:
		_frame_camera()


func _frame_camera() -> void:
	var part := pack.build_part(_selected_id)
	var info: Dictionary = part.get_bake_info()
	var aabb := AABB(Vector3(-0.5, -0.5, -0.5), Vector3(1, 1, 1))
	if info.has("bounds_min") and info.has("bounds_size"):
		aabb = AABB(info["bounds_min"], info["bounds_size"])
	_preview.yaw = deg_to_rad(35.0)
	_preview.pitch = deg_to_rad(24.0)
	_preview.frame_aabb(aabb, 1.12)
	_preview_initialized = true


func _refresh_all() -> void:
	_updating = true
	var has_part := _selected_id != "" and pack.part_defs.has(_selected_id)
	var def: Dictionary = pack.part_defs.get(_selected_id, {}) if has_part else {}
	_name_edit.editable = has_part
	_color_picker.disabled = not has_part
	_delete_button.disabled = not has_part
	_open_model_button.disabled = not has_part
	_regenerate_button.disabled = not has_part
	_export_button.disabled = not has_part
	_reload_button.disabled = not has_part
	_copy_path_button.disabled = not has_part
	_name_edit.text = str(def.get("name", _selected_id)) if has_part else ""
	_color_picker.color = VoxelContentPack.color_of(def.get("base_color", [0.34, 0.5, 0.7, 1.0])) if has_part else Color(0.34, 0.5, 0.7)
	_updating = false
	_rebuild_forms_list()
	_rebuild_form_props()
	_rebuild_slots_list()
	_rebuild_slot_props()
	_refresh_texture_preview()
	_refresh_preview()
	_update_validation()
	if creator != null:
		creator.notify_changed("", false)


func _def() -> Dictionary:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return {}
	return pack.part_defs[_selected_id]


func _forms() -> Array:
	var d := _def()
	if not d.has("forms"):
		d["forms"] = []
	return d["forms"]


func _slots() -> Array:
	var d := _def()
	if not d.has("slots"):
		d["slots"] = []
	return d["slots"]


# ---------------------------------------------------------------------------
# Forms
# ---------------------------------------------------------------------------

func _rebuild_forms_list() -> void:
	Ui.clear(_forms_list)
	var forms := _forms()
	for i in forms.size():
		var form: Dictionary = forms[i]
		var op := str(form.get("op", "add"))
		var kind := str(form.get("kind", "box"))
		var symbol := "+" if op == "add" else "−"
		var kind_label: String
		if kind == "box":
			kind_label = "boîte"
		elif kind == "prism":
			kind_label = "prisme %d côtés" % int(form.get("sides", 6))
		else:
			kind_label = "profil libre · %d pts" % (form.get("profile", []) as Array).size()
		var text := "%d  %s  %s" % [i + 1, symbol, kind_label]
		var btn := Ui.list_button(text, i == _selected_form, func():
			_selected_form = i
			_rebuild_forms_list()
			_rebuild_form_props()
		)
		_forms_list.add_child(btn)


func _form_changed(rebuild_list: bool = false) -> void:
	if _updating or _selected_id == "":
		return
	_geometry_dirty = true
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	if rebuild_list:
		_rebuild_forms_list()
	_refresh_preview()
	_refresh_texture_preview()
	_update_validation()
	_update_form_summary()


func _rebuild_form_props() -> void:
	Ui.clear(_form_props)
	var forms := _forms()
	if _selected_form < 0 or _selected_form >= forms.size():
		_form_summary.text = "Aucune forme sélectionnée." if forms.is_empty() else "Sélectionnez une forme dans la liste."
		return
	_update_form_summary()
	var form: Dictionary = forms[_selected_form]
	var kind := str(form.get("kind", "box"))
	var op_select := Ui.option([{"id": "add", "label": "Ajouter (union)"}, {"id": "subtract", "label": "Soustraire (creuser)"}], str(form.get("op", "add")))
	op_select.item_selected.connect(func(_i):
		form["op"] = Ui.option_value(op_select)
		_form_changed(true)
	)
	_form_props.add_child(_labeled("Opération", op_select))
	if kind == "profile":
		var points_count := (form.get("profile", []) as Array).size()
		_form_props.add_child(_labeled("Type", Ui.muted("Profil dessiné libre (%d points)" % points_count)))
		_form_props.add_child(Ui.vec3_row("Position", VoxelContentPack.v3(form.get("position", [0, 0, 0])), -8.0, 8.0, 0.05, func(v):
			form["position"] = VoxelContentPack.a3(v)
			_form_changed()
		))
		_form_props.add_child(Ui.vec3_row("Rotation", VoxelContentPack.v3(form.get("rotation", [0, 0, 0])), -180.0, 180.0, 5.0, func(v):
			form["rotation"] = VoxelContentPack.a3(v)
			_form_changed()
		))
		var depth_row := Ui.hbox(6)
		var depth_lbl := Ui.muted("Profondeur")
		depth_lbl.custom_minimum_size.x = 76
		depth_row.add_child(depth_lbl)
		var depth_spin := Ui.spin(0.05, 4.0, 0.05, float(form.get("depth", 0.4)), 2)
		depth_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		depth_spin.value_changed.connect(func(v):
			form["depth"] = float(v)
			_form_changed()
			_update_form_summary()
		)
		depth_row.add_child(depth_spin)
		_form_props.add_child(depth_row)
		return
	var kind_select := Ui.option([{"id": "box", "label": "Boîte"}, {"id": "prism", "label": "Prisme régulier"}], kind)
	kind_select.item_selected.connect(func(_i):
		form["kind"] = Ui.option_value(kind_select)
		_form_changed(true)
		_rebuild_form_props()
	)
	_form_props.add_child(_labeled("Type", kind_select))
	_form_props.add_child(Ui.vec3_row("Position", VoxelContentPack.v3(form.get("position", [0, 0, 0])), -8.0, 8.0, 0.05, func(v):
		form["position"] = VoxelContentPack.a3(v)
		_form_changed()
	))
	_form_props.add_child(Ui.vec3_row("Rotation", VoxelContentPack.v3(form.get("rotation", [0, 0, 0])), -180.0, 180.0, 5.0, func(v):
		form["rotation"] = VoxelContentPack.a3(v)
		_form_changed()
	))
	_form_props.add_child(Ui.vec3_row("Taille", VoxelContentPack.v3(form.get("size", [1, 1, 1]), Vector3(1, 1, 1)), 0.05, 8.0, 0.05, func(v):
		form["size"] = VoxelContentPack.a3(v)
		_form_changed()
	))
	if kind == "prism":
		var sides_row := Ui.hbox(6)
		var lbl := Ui.muted("Côtés")
		lbl.custom_minimum_size.x = 76
		sides_row.add_child(lbl)
		var sides_spin := Ui.spin(3, 12, 1, float(form.get("sides", 6)), 0)
		sides_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sides_spin.value_changed.connect(func(v):
			form["sides"] = int(v)
			_form_changed(true)
		)
		sides_row.add_child(sides_spin)
		_form_props.add_child(sides_row)


func _update_form_summary() -> void:
	var forms := _forms()
	if _selected_form < 0 or _selected_form >= forms.size():
		return
	var form: Dictionary = forms[_selected_form]
	var kind := str(form.get("kind", "box"))
	if kind == "profile":
		_form_summary.text = "Forme %d : %s · profil libre (%d points) · profondeur %.2f" % [
			_selected_form + 1, "ajout" if str(form.get("op", "add")) == "add" else "soustraction",
			(form.get("profile", []) as Array).size(), float(form.get("depth", 0.4))]
		return
	_form_summary.text = "Forme %d : %s · %s · taille (%.2f, %.2f, %.2f)" % [
		_selected_form + 1, "ajout" if str(form.get("op", "add")) == "add" else "soustraction",
		"boîte" if kind == "box" else "prisme",
		VoxelContentPack.v3(form.get("size", [1, 1, 1]), Vector3.ONE).x,
		VoxelContentPack.v3(form.get("size", [1, 1, 1]), Vector3.ONE).y,
		VoxelContentPack.v3(form.get("size", [1, 1, 1]), Vector3.ONE).z]


func _labeled(text: String, control: Control) -> HBoxContainer:
	var row := Ui.hbox(6)
	var lbl := Ui.muted(text)
	lbl.custom_minimum_size.x = 76
	row.add_child(lbl)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func add_form(kind: String, op: String) -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	if _pencil_drawing or _push_active:
		_cancel_active_operation()
	var forms := _forms()
	var pos := Vector3(0, 0.25 * forms.size(), 0) if op == "add" else Vector3(0.5, 0.5, 0.5)
	var form := {
		"op": op,
		"kind": kind,
		"position": VoxelContentPack.a3(pos),
		"rotation": [0, 0, 0],
		"size": [1, 1, 1] if kind == "box" else [0.8, 0.8, 0.8],
		"sides": 6,
	}
	forms.append(form)
	_selected_form = forms.size() - 1
	_geometry_dirty = true
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_rebuild_forms_list()
	_rebuild_form_props()
	_refresh_preview()
	_refresh_texture_preview()
	_update_validation()
	_message_label.text = "Forme ajoutée%s. Régénérez la texture pour mettre à jour la disposition UV." % (" (soustraction)" if op == "subtract" else "")
	_message_label.add_theme_color_override("font_color", Color("#FBBF24"))


func _on_delete_form() -> void:
	if _selected_id == "" or _selected_form < 0:
		return
	if _pencil_drawing or _push_active:
		_cancel_active_operation()
	var forms := _forms()
	if _selected_form >= forms.size():
		return
	forms.remove_at(_selected_form)
	_selected_form = -1
	_geometry_dirty = true
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_rebuild_forms_list()
	_rebuild_form_props()
	_refresh_preview()
	_refresh_texture_preview()
	_update_validation()


# ---------------------------------------------------------------------------
# Slots
# ---------------------------------------------------------------------------

func _rebuild_slots_list() -> void:
	Ui.clear(_slots_list)
	var slots := _slots()
	for i in slots.size():
		var slot: Dictionary = slots[i]
		var pos := VoxelContentPack.v3(slot.get("position", [0, 0, 0]))
		var text := "%s   ·   (%.2f, %.2f, %.2f)" % [str(slot.get("name", "slot")), pos.x, pos.y, pos.z]
		var btn := Ui.list_button(text, i == _selected_slot, func():
			_selected_slot = i
			_rebuild_slots_list()
			_rebuild_slot_props()
		)
		_slots_list.add_child(btn)


func _on_add_slot() -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	var slots := _slots()
	var used: Dictionary = {}
	for slot in slots:
		used[str(slot.get("name", ""))] = true
	var index := 1
	while used.has("slot_%d" % index):
		index += 1
	slots.append({"name": "slot_%d" % index, "position": [0.0, 0.5, 0.0], "rotation": [0.0, 0.0, 0.0]})
	_selected_slot = slots.size() - 1
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_rebuild_slots_list()
	_rebuild_slot_props()
	_refresh_preview()
	_update_validation()
	_message_label.text = "Slot « slot_%d » ajouté." % index
	_message_label.add_theme_color_override("font_color", Color("#34D399"))


func _on_delete_slot() -> void:
	if _selected_id == "" or _selected_slot < 0:
		return
	var slots := _slots()
	if _selected_slot >= slots.size():
		return
	slots.remove_at(_selected_slot)
	_selected_slot = -1
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_rebuild_slots_list()
	_rebuild_slot_props()
	_refresh_preview()
	_update_validation()


func _slot_changed() -> void:
	if _updating or _selected_id == "":
		return
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_refresh_preview()
	_update_validation()
	_rebuild_slots_list()


func _rebuild_slot_props() -> void:
	Ui.clear(_slot_props)
	var slots := _slots()
	if _selected_slot < 0 or _selected_slot >= slots.size():
		_slot_summary.text = "Aucun slot sélectionné." if slots.is_empty() else "Sélectionnez un slot dans la liste."
		return
	var slot: Dictionary = slots[_selected_slot]
	_slot_summary.text = "Slot « %s »" % str(slot.get("name", "slot"))
	var name_row := Ui.hbox(6)
	var lbl := Ui.muted("Nom")
	lbl.custom_minimum_size.x = 76
	name_row.add_child(lbl)
	var name_edit := Ui.line_edit(str(slot.get("name", "slot")), "nom du slot")
	name_edit.text_changed.connect(func(text):
		if _updating:
			return
		slot["name"] = VoxelContentPack.slug(text, "slot")
		_slot_changed()
	)
	name_row.add_child(name_edit)
	_slot_props.add_child(name_row)
	_slot_props.add_child(Ui.vec3_row("Position", VoxelContentPack.v3(slot.get("position", [0, 0, 0])), -8.0, 8.0, 0.05, func(v):
		slot["position"] = VoxelContentPack.a3(v)
		_slot_changed()
	))
	_slot_props.add_child(Ui.vec3_row("Rotation", VoxelContentPack.v3(slot.get("rotation", [0, 0, 0])), -180.0, 180.0, 5.0, func(v):
		slot["rotation"] = VoxelContentPack.a3(v)
		_slot_changed()
	))


# ---------------------------------------------------------------------------
# Texture & preview
# ---------------------------------------------------------------------------

func _refresh_texture_preview() -> void:
	if _texture_rect == null:
		return
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		_texture_rect.texture = null
		_texture_path_label.text = ""
		return
	var image := pack.part_image(_selected_id, true)
	if image != null:
		_texture_rect.texture = ImageTexture.create_from_image(image)
	_texture_path_label.text = "PNG : %s" % pack.part_texture_path(_selected_id)
	if _geometry_dirty:
		_texture_hint.text = "Géométrie modifiée : la disposition UV a changé. Utilisez « Régénérer la texture » (écrase le PNG) ou adaptez votre texture."
		_texture_hint.add_theme_color_override("font_color", Color("#FBBF24"))
	else:
		_texture_hint.text = "Texture PNG produite à partir des faces de la partie. Redessinez-la dans un logiciel externe puis rechargez-la."
		_texture_hint.add_theme_color_override("font_color", Color("#7389A8"))


func _refresh_preview(reset_camera: bool = false) -> void:
	if _preview == null:
		return
	_preview.clear_content()
	_overlay_node = null
	_baked_faces = []
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	var part := pack.build_part(_selected_id)
	_baked_faces = part.get_baked_faces()
	var mesh := part.build_mesh()
	if mesh != null and mesh.get_surface_count() > 0:
		var material := StandardMaterial3D.new()
		material.roughness = 0.82
		material.metallic = 0.0
		var image := pack.part_image(_selected_id, true)
		if image != null:
			material.albedo_texture = ImageTexture.create_from_image(image)
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		else:
			material.albedo_color = part.get_base_color()
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		_preview.get_content_root().add_child(instance)
	_preview.get_content_root().add_child(_preview.make_slot_markers(part.get_slots()))
	_rebuild_overlay()
	if reset_camera:
		_frame_camera()


func regenerate_texture() -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	var part := pack.build_part(_selected_id)
	var image := part.generate_texture(512)
	pack.save_part_texture(_selected_id, image)
	_geometry_dirty = false
	_persist_part_meta()
	_refresh_texture_preview()
	_refresh_preview()
	_message_label.text = "Texture régénérée (512×512) et enregistrée dans le pack."
	_message_label.add_theme_color_override("font_color", Color("#34D399"))
	if creator != null:
		creator.notify_changed("")


func reload_texture() -> void:
	if _selected_id == "":
		return
	if pack.reload_part_texture(_selected_id):
		_refresh_texture_preview()
		_refresh_preview()
		_message_label.text = "Texture rechargée depuis le PNG du pack."
		_message_label.add_theme_color_override("font_color", Color("#34D399"))
	else:
		_message_label.text = "Aucun PNG trouvé pour cette partie."
		_message_label.add_theme_color_override("font_color", Color("#F87171"))


func export_texture() -> void:
	if _selected_id == "":
		return
	var image := pack.part_image(_selected_id, true)
	if image == null:
		return
	var export_dir := "user://exports"
	DirAccess.make_dir_recursive_absolute(export_dir)
	var path := export_dir.path_join("%s.png" % _selected_id)
	image.save_png(path)
	_message_label.text = "Texture exportée : %s" % ProjectSettings.globalize_path(path)
	_message_label.add_theme_color_override("font_color", Color("#34D399"))


func _on_color_changed(color: Color) -> void:
	if _updating or _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	pack.part_defs[_selected_id]["base_color"] = VoxelContentPack.acolor(color)
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_refresh_preview()
	_update_validation()


func _on_name_changed(text: String) -> void:
	if _updating or _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	pack.part_defs[_selected_id]["name"] = text.strip_edges()
	if creator != null:
		creator.notify_changed("")


func _persist_part_meta() -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	pack.part_defs[_selected_id]["texture"] = "textures/parts/%s.png" % _selected_id


func _update_validation() -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		_validation_label.text = ""
		_info_label.text = "Aucune partie."
		_refresh_tool_ui()
		return
	var part := pack.build_part(_selected_id)
	var info: Dictionary = part.get_bake_info()
	_info_label.text = "%d polygones · %d triangles · %d slot(s) · grille UV %d×%d" % [
		int(info.get("polygons", 0)), int(info.get("triangles", 0)), int(info.get("slots", 0)),
		int(info.get("sheet_cols", 1)), int(info.get("sheet_rows", 1))]
	var errors: Array = part.validate()
	if errors.is_empty():
		_validation_label.text = "Partie valide."
		_validation_label.add_theme_color_override("font_color", Color("#34D399"))
	else:
		_validation_label.text = "%d erreur(s) : %s" % [errors.size(), " · ".join(errors.slice(0, 2))]
		_validation_label.add_theme_color_override("font_color", Color("#F87171"))
	_refresh_tool_ui()


# ---------------------------------------------------------------------------
# Free-form SketchUp-style tools: pencil (draw on face or y=0 ground) + push/pull
# ---------------------------------------------------------------------------

func _overlay_panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.07, 0.13, 0.92)
	sb.border_color = Color(0.2, 0.32, 0.5, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 5.0
	return sb


func _set_message(text: String, is_error: bool = false) -> void:
	_message_label.text = text
	_message_label.add_theme_color_override("font_color", Color("#F87171") if is_error else Color("#34D399"))


func _frame_ground_camera() -> void:
	_preview.target = Vector3(0.0, 0.1, 0.0)
	_preview.distance = 4.6
	_preview.yaw = deg_to_rad(35.0)
	_preview.pitch = deg_to_rad(35.0)
	_preview._update_camera()


func _clear_pencil_state() -> void:
	_pencil_drawing = false
	_pencil_locked = false
	_pencil_face = -1
	_pencil_plane_origin = Vector3.ZERO
	_pencil_plane_normal = Vector3.UP
	_pencil_points.clear()
	_hover_valid = false
	_hover_face = -1
	_hover_point = Vector3.ZERO
	_hover_plane_origin = Vector3.ZERO
	_hover_plane_normal = Vector3.UP


func _clear_push_state() -> void:
	_push_active = false
	_push_profile.clear()
	_push_normal = Vector3.UP
	_push_origin = Vector3.ZERO
	_push_face = -1
	_push_is_pending = false
	_push_depth = 0.0
	_push_valid = true
	_push_preview_shown = false
	_updating_push_spin = true
	if _push_depth_spin != null:
		_push_depth_spin.value = 0.0
	_updating_push_spin = false


func _cancel_active_operation() -> void:
	if _push_active:
		var had_preview := _push_preview_shown
		_clear_push_state()
		_hover_valid = false
		_hover_face = -1
		if had_preview:
			_refresh_preview()
		_rebuild_overlay()
		_refresh_tool_ui()
		_set_message("Extrusion annulée.")
		return
	if _pencil_drawing or not _pencil_points.is_empty():
		_clear_pencil_state()
		_rebuild_overlay()
		_refresh_tool_ui()
		_set_message("Tracé annulé.")
		return
	if _tool != "select":
		_tool = "select"
		_clear_pencil_state()
		_rebuild_overlay()
		_refresh_tool_ui()


func _set_tool(tool: String) -> void:
	if not ["select", "pencil", "pushpull"].has(tool):
		return
	if _tool == tool and not _push_active and not _pencil_drawing:
		return
	var had_push_preview := _push_preview_shown
	_clear_pencil_state()
	_clear_push_state()
	_tool = tool
	if tool == "pencil" and _selected_id != "" and pack.part_defs.has(_selected_id) and _baked_faces.is_empty():
		_frame_ground_camera()
	if had_push_preview:
		_refresh_preview()
	_rebuild_overlay()
	_refresh_tool_ui()


func _refresh_tool_ui() -> void:
	if _status_label == null:
		return
	var has_part := _selected_id != "" and pack.part_defs.has(_selected_id)
	var has_geom := not _baked_faces.is_empty()
	for key in _tool_buttons:
		var btn: Button = _tool_buttons[key]
		btn.disabled = not has_part
		btn.theme_type_variation = "PrimaryButton" if key == _tool else "Button"
	if _snap_toggle != null:
		_snap_toggle.disabled = not has_part
	var push_ui := has_part and _push_active
	_push_depth_label.visible = push_ui
	_push_depth_spin.visible = push_ui
	_push_commit_button.visible = push_ui
	_push_cancel_button.visible = has_part and (push_ui or _pencil_drawing or _tool != "select")
	if push_ui:
		_updating_push_spin = true
		_push_depth_spin.value = _push_depth
		_updating_push_spin = false
	var text := ""
	if not has_part:
		text = "Aucune partie."
	elif _push_active:
		var mode := "Ajout" if _push_depth > 0.0 else ("Creuser" if _push_depth < 0.0 else "Extrusion")
		text = "Pousser/Tirer — %s %.2f · déplacez la souris puis cliquez dans l'aperçu (ou Valider)." % [mode, absf(_push_depth)]
		if not _push_valid and absf(_push_depth) >= 0.02:
			text += " Profondeur invalide."
	elif _tool == "pencil":
		if _pencil_drawing:
			var target := "Face %d" % (_pencil_face + 1) if _pencil_face >= 0 else "Sol y=0"
			text = "Crayon — %s · %d point(s). Cliquez le premier point ou double-cliquez pour fermer." % [target, _pencil_points.size()]
		elif has_geom:
			text = "Crayon — cliquez sur une face de la partie ou sur le sol (y=0) pour commencer."
		else:
			text = "Crayon — aucune forme : cliquez sur le sol (y=0) pour dessiner le premier point."
	elif _tool == "pushpull":
		if has_geom:
			text = "Pousser/Tirer — cliquez une face de la partie, ou dessinez un profil avec le Crayon."
		else:
			text = "Pousser/Tirer — aucune face : dessinez d'abord un profil avec le Crayon (ou au sol y=0)."
	else:
		if has_geom:
			text = "Sélection — cliquez Crayon pour dessiner, Pousser/Tirer pour extruder une face."
		else:
			text = "Sélection — aucune forme : cliquez Crayon puis dessinez sur le sol (y=0)."
	_status_label.text = text


func _point_in_polygon(point: Vector2, polygon: PackedVector2Array) -> bool:
	var inside := false
	var count := polygon.size()
	var j := count - 1
	for i in count:
		var a := polygon[i]
		var b := polygon[j]
		if ((a.y > point.y) != (b.y > point.y)) and (point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x):
			inside = not inside
		j = i
	return inside


func _pick_face_at(screen_position: Vector2, front_only: bool = true) -> int:
	if _preview == null or _preview.camera == null:
		return -1
	var camera_pos: Vector3 = _preview.camera.global_position
	var xform: Transform3D = _preview.pivot.global_transform
	var best_face := -1
	var best_depth := 1.0e20
	for i in _baked_faces.size():
		var face: Dictionary = _baked_faces[i]
		var positions: PackedVector3Array = face.get("positions", PackedVector3Array())
		if positions.size() < 3:
			continue
		var screen_poly := PackedVector2Array()
		for point in positions:
			screen_poly.append(_preview.project(point))
		if not _point_in_polygon(screen_position, screen_poly):
			continue
		var centroid: Vector3 = face.get("centroid", Vector3.ZERO)
		var world_centroid: Vector3 = xform * centroid
		if front_only:
			var face_normal: Vector3 = face.get("normal", Vector3.UP)
			var world_normal: Vector3 = (xform.basis * face_normal).normalized()
			if world_normal.dot(camera_pos - world_centroid) <= 0.0:
				continue
		var depth := camera_pos.distance_to(world_centroid)
		if depth < best_depth:
			best_depth = depth
			best_face = i
	return best_face


func _snap_point(point: Vector3, plane_origin: Vector3, plane_normal: Vector3) -> Vector3:
	if _snap_toggle == null or not _snap_toggle.button_pressed:
		return point
	var snapped := Vector3(
		roundf(point.x / 0.05) * 0.05,
		roundf(point.y / 0.05) * 0.05,
		roundf(point.z / 0.05) * 0.05)
	snapped -= plane_normal * (snapped - plane_origin).dot(plane_normal)
	return snapped


func _valid_plane_point(point: Vector3, face_index: int, plane_origin: Vector3) -> bool:
	if face_index >= 0 and face_index < _baked_faces.size():
		var centroid: Vector3 = _baked_faces[face_index].get("centroid", plane_origin)
		return centroid.distance_to(point) <= 4.0
	return absf(point.x) <= 8.0 and absf(point.z) <= 8.0 and absf(point.y - plane_origin.y) <= 0.01


func _update_pencil_hover(screen_position: Vector2) -> void:
	_hover_valid = false
	if _preview == null:
		return
	if _pencil_drawing and _pencil_locked:
		_hover_face = _pencil_face
		_hover_plane_origin = _pencil_plane_origin
		_hover_plane_normal = _pencil_plane_normal
	else:
		var face_index := _pick_face_at(screen_position, true)
		if face_index >= 0:
			var face: Dictionary = _baked_faces[face_index]
			_hover_face = face_index
			_hover_plane_origin = face.get("centroid", Vector3.ZERO)
			var face_normal: Vector3 = face.get("normal", Vector3.UP)
			_hover_plane_normal = face_normal.normalized()
		else:
			_hover_face = -1
			_hover_plane_origin = Vector3.ZERO
			_hover_plane_normal = Vector3.UP
	var hit: Dictionary = _preview.screen_to_plane(screen_position, _hover_plane_origin, _hover_plane_normal)
	if not bool(hit.get("hit", false)):
		return
	var point: Vector3 = hit["point"]
	point = _snap_point(point, _hover_plane_origin, _hover_plane_normal)
	if not _valid_plane_point(point, _hover_face, _hover_plane_origin):
		return
	_hover_point = point
	_hover_valid = true


func _centroid(points) -> Vector3:
	if points.is_empty():
		return Vector3.ZERO
	var sum := Vector3.ZERO
	for point in points:
		sum += point
	return sum / float(points.size())


func _start_push_pending(points: Array[Vector3], normal: Vector3, plane_origin: Vector3, face_index: int, anchor_screen: Vector2) -> void:
	_clear_push_state()
	_tool = "pushpull"
	_push_active = true
	_push_is_pending = true
	_push_profile.clear()
	for point in points:
		_push_profile.append(point)
	_push_normal = normal.normalized()
	_push_origin = _centroid(points)
	_push_face = face_index
	_push_anchor_screen = anchor_screen
	_push_depth = 0.0
	_push_valid = true
	_hover_valid = false
	_hover_face = -1
	_rebuild_overlay()
	_refresh_tool_ui()


func _start_push_on_face(face_index: int, screen_position: Vector2) -> void:
	var face: Dictionary = _baked_faces[face_index]
	var positions: PackedVector3Array = face.get("positions", PackedVector3Array())
	if positions.size() < 3:
		return
	_clear_push_state()
	_tool = "pushpull"
	_push_active = true
	_push_is_pending = false
	_push_profile.clear()
	for point in positions:
		_push_profile.append(point)
	var face_normal: Vector3 = face.get("normal", Vector3.UP)
	_push_normal = face_normal.normalized()
	_push_origin = face.get("centroid", _centroid(_push_profile))
	_push_face = face_index
	_push_anchor_screen = screen_position
	_push_depth = 0.0
	_push_valid = true
	_hover_valid = false
	_hover_face = face_index
	_rebuild_overlay()
	_refresh_tool_ui()


func _finish_pencil_profile() -> void:
	if _pencil_points.size() < 3:
		return
	var points: Array[Vector3] = []
	for point in _pencil_points:
		points.append(point)
	var normal := _pencil_plane_normal
	var plane_origin := _pencil_plane_origin
	var face_index := _pencil_face
	var anchor := _last_click_screen
	_clear_pencil_state()
	_start_push_pending(points, normal, plane_origin, face_index, anchor)


func _on_pencil_click(screen_position: Vector2) -> void:
	var now := Time.get_ticks_msec()
	if _pencil_drawing and _pencil_points.size() >= 3 and now - _last_click_msec <= 340 and screen_position.distance_to(_last_click_screen) <= 8.0:
		_finish_pencil_profile()
		return
	_update_pencil_hover(screen_position)
	if not _hover_valid:
		_set_message("Cliquez sur une face visible ou sur le sol (y=0).", true)
		return
	if not _pencil_drawing:
		_pencil_drawing = true
		_pencil_locked = true
		_pencil_face = _hover_face
		_pencil_plane_origin = _hover_plane_origin
		_pencil_plane_normal = _hover_plane_normal
		_pencil_points.clear()
		_pencil_points.append(_hover_point)
		_last_click_msec = now
		_last_click_screen = screen_position
		_refresh_tool_ui()
		_rebuild_overlay()
		return
	if _pencil_points.size() >= 3:
		var first_screen: Vector2 = _preview.project(_pencil_points[0])
		if first_screen.distance_to(screen_position) <= 12.0:
			_finish_pencil_profile()
			return
	if _pencil_points[_pencil_points.size() - 1].distance_to(_hover_point) < 0.02:
		return
	if _pencil_points.size() >= 64:
		_set_message("Limite de 64 points atteinte pour un profil.", true)
		return
	_pencil_points.append(_hover_point)
	_last_click_msec = now
	_last_click_screen = screen_position
	_refresh_tool_ui()
	_rebuild_overlay()


func _push_form_for(op: String, depth: float) -> Dictionary:
	var payload: Array = []
	for point in _push_profile:
		payload.append(VoxelContentPack.a3(point))
	return {
		"op": op,
		"kind": "profile",
		"profile": payload,
		"normal": VoxelContentPack.a3(_push_normal.normalized()),
		"depth": depth,
		"position": [0.0, 0.0, 0.0],
		"rotation": [0.0, 0.0, 0.0],
	}


func _make_temp_part(forms_arr: Array) -> VoxelModelPart:
	var def: Dictionary = pack.part_defs.get(_selected_id, {})
	var part := VoxelModelPart.new()
	part.set_part_id(str(def.get("id", _selected_id)))
	part.set_part_name(str(def.get("name", _selected_id)))
	part.set_forms(pack.forms_to_runtime(forms_arr))
	part.set_slots(pack._to_slots_array(_selected_id))
	part.set_base_color(VoxelContentPack.color_of(def.get("base_color", [0.62, 0.72, 0.84, 1.0])))
	return part


func _display_temp_preview(temp_part: VoxelModelPart) -> void:
	if _preview == null:
		return
	_preview.clear_content()
	_overlay_node = null
	var mesh := temp_part.build_mesh()
	if mesh != null and mesh.get_surface_count() > 0:
		var material := StandardMaterial3D.new()
		material.roughness = 0.82
		material.metallic = 0.0
		material.albedo_color = temp_part.get_base_color()
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		_preview.get_content_root().add_child(instance)
	_preview.get_content_root().add_child(_preview.make_slot_markers(temp_part.get_slots()))
	_rebuild_overlay()


func _update_push_from_screen(screen_position: Vector2) -> void:
	if _preview == null or not _push_active:
		return
	var centroid_screen: Vector2 = _preview.project(_push_origin)
	var normal_screen: Vector2 = _preview.project(_push_origin + _push_normal * 0.5)
	var delta := normal_screen - centroid_screen
	var pixels_per_unit := delta.length() / 0.5
	var depth := 0.0
	if pixels_per_unit >= 8.0:
		depth = (screen_position - _push_anchor_screen).dot(delta.normalized()) / pixels_per_unit
	else:
		depth = (_push_anchor_screen.y - screen_position.y) / 100.0
	if _snap_toggle != null and _snap_toggle.button_pressed:
		depth = roundf(depth / 0.05) * 0.05
	depth = clampf(depth, -4.0, 4.0)
	if absf(depth - _push_depth) < 0.001 and _push_valid:
		return
	_set_push_depth(depth, true)


func _set_push_depth(depth: float, update_spin: bool) -> void:
	depth = clampf(depth, -4.0, 4.0)
	_push_depth = depth
	if update_spin and _push_depth_spin != null:
		_updating_push_spin = true
		_push_depth_spin.value = depth
		_updating_push_spin = false
	if absf(depth) < 0.02:
		_push_valid = false
		if _push_preview_shown:
			_push_preview_shown = false
			_refresh_preview()
		_rebuild_overlay()
		_refresh_tool_ui()
		return
	var op := "add" if depth > 0.0 else "subtract"
	var candidate_forms: Array = _forms().duplicate(true)
	candidate_forms.append(_push_form_for(op, absf(depth)))
	var temp_part := _make_temp_part(candidate_forms)
	var errors: Array = temp_part.validate()
	var info: Dictionary = temp_part.get_bake_info()
	if not errors.is_empty() or int(info.get("polygons", 0)) == 0:
		_push_valid = false
		_rebuild_overlay()
		_refresh_tool_ui()
		return
	_push_valid = true
	_push_preview_shown = true
	_display_temp_preview(temp_part)
	_refresh_tool_ui()


func _commit_push() -> void:
	if not _push_active:
		return
	if not _push_valid or absf(_push_depth) < 0.02:
		_set_message("Déplacez la souris pour choisir une profondeur valide.", true)
		return
	var op := "add" if _push_depth > 0.0 else "subtract"
	var depth := absf(_push_depth)
	var form := _push_form_for(op, depth)
	var forms := _forms()
	var candidate_forms: Array = forms.duplicate(true)
	candidate_forms.append(form)
	var temp_part := _make_temp_part(candidate_forms)
	var errors: Array = temp_part.validate()
	var info: Dictionary = temp_part.get_bake_info()
	if not errors.is_empty() or int(info.get("polygons", 0)) == 0:
		_set_message(str(errors[0]) if not errors.is_empty() else "L'opération ne produit aucune géométrie.", true)
		return
	forms.append(form)
	_selected_form = forms.size() - 1
	_geometry_dirty = true
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	var keep_tool := _tool
	_clear_push_state()
	_clear_pencil_state()
	_tool = keep_tool
	_rebuild_forms_list()
	_rebuild_form_props()
	_refresh_preview()
	_refresh_texture_preview()
	_update_validation()
	_rebuild_overlay()
	_refresh_tool_ui()
	_set_message("Profil extrudé (%s). Régénérez la texture pour mettre à jour la disposition UV." % ("creuser" if op == "subtract" else "ajout"))
	_message_label.add_theme_color_override("font_color", Color("#FBBF24"))


func _on_preview_clicked(screen_position: Vector2) -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	if _push_active:
		_commit_push()
		return
	if _tool == "pencil":
		_on_pencil_click(screen_position)
	elif _tool == "pushpull":
		var face_index := _pick_face_at(screen_position, true)
		if face_index < 0:
			_set_message("Cliquez une face visible de la partie.", true)
			return
		_start_push_on_face(face_index, screen_position)


func _on_preview_pointer_moved(screen_position: Vector2) -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id) or _preview == null:
		return
	if _push_active:
		_update_push_from_screen(screen_position)
		return
	if _tool == "pencil":
		var previous_valid := _hover_valid
		var previous_point := _hover_point
		var previous_face := _hover_face
		_update_pencil_hover(screen_position)
		if previous_valid != _hover_valid or previous_face != _hover_face or previous_point.distance_to(_hover_point) > 0.001:
			_rebuild_overlay()
	elif _tool == "pushpull":
		var previous_face := _hover_face
		_hover_valid = false
		_hover_face = _pick_face_at(screen_position, true)
		if previous_face != _hover_face:
			_rebuild_overlay()


func _rebuild_overlay() -> void:
	if _overlay_node != null and is_instance_valid(_overlay_node):
		_overlay_node.queue_free()
	_overlay_node = null
	if _preview == null or _selected_id == "":
		return
	var root := _preview.get_content_root()
	if root == null:
		return
	_overlay_node = Node3D.new()
	_overlay_node.name = "ToolOverlay"
	root.add_child(_overlay_node)
	if _push_active:
		var normal := _push_normal.normalized()
		var outline_color := Color(1.0, 0.55, 0.2, 0.95) if _push_depth >= 0.0 else Color(1.0, 0.35, 0.35, 0.95)
		_add_polygon_outline(_overlay_node, _push_profile, normal, outline_color)
		if absf(_push_depth) > 0.005:
			var tip := _push_origin + normal * _push_depth
			var line_color := Color(0.35, 0.95, 0.6, 0.95) if _push_depth > 0.0 else Color(1.0, 0.4, 0.35, 0.95)
			_add_line_segment(_overlay_node, _push_origin + normal * 0.01, tip + normal * 0.01, line_color, true)
			_add_dot(_overlay_node, tip, 0.045, line_color, true)
		return
	if _tool == "pencil":
		var target_face := _pencil_face if (_pencil_drawing and _pencil_locked) else _hover_face
		if target_face >= 0 and target_face < _baked_faces.size():
			_add_face_highlight(_overlay_node, _baked_faces[target_face], Color(0.22, 0.74, 1.0, 0.28))
		elif (_pencil_drawing and _pencil_locked and _pencil_face < 0) or (not _pencil_drawing and _hover_valid and _hover_face < 0):
			_add_ground_grid(_overlay_node)
		if _hover_valid:
			_add_dot(_overlay_node, _hover_point, 0.045, Color(0.85, 0.98, 1.0, 0.95))
		if not _pencil_points.is_empty():
			_add_pencil_points_and_lines(_overlay_node)
	elif _tool == "pushpull" and _hover_face >= 0 and _hover_face < _baked_faces.size():
		_add_face_highlight(_overlay_node, _baked_faces[_hover_face], Color(1.0, 0.62, 0.22, 0.30))


func _overlay_material(color: Color, over_depth: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = over_depth
	if color.a < 0.999:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _add_face_highlight(parent: Node3D, face: Dictionary, color: Color) -> void:
	var positions: PackedVector3Array = face.get("positions", PackedVector3Array())
	if positions.size() < 3:
		return
	var normal: Vector3 = face.get("normal", Vector3.UP)
	normal = normal.normalized()
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in positions.size():
		vertices.append(positions[i] + normal * 0.004)
	for i in range(1, positions.size() - 1):
		indices.append(0)
		indices.append(i + 1)
		indices.append(i)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _overlay_material(color))
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	parent.add_child(instance)


func _add_polygon_outline(parent: Node3D, points, normal: Vector3, color: Color) -> void:
	if points.size() < 2:
		return
	var offset := normal * 0.006
	var segments := PackedVector3Array()
	for i in points.size():
		segments.append(points[i] + offset)
		segments.append(points[(i + 1) % points.size()] + offset)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = segments
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	mesh.surface_set_material(0, _overlay_material(color))
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	parent.add_child(instance)


func _add_line_segment(parent: Node3D, from: Vector3, to: Vector3, color: Color, over_depth: bool = false) -> void:
	var segments := PackedVector3Array([from, to])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = segments
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	mesh.surface_set_material(0, _overlay_material(color, over_depth))
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	parent.add_child(instance)


func _add_dot(parent: Node3D, point: Vector3, radius: float, color: Color, over_depth: bool = false) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _overlay_material(color, over_depth)
	instance.position = point
	parent.add_child(instance)


func _add_ground_grid(parent: Node3D) -> void:
	var extent := 3.0
	var step := 0.25
	var lines := PackedVector3Array()
	var count := int(extent / step)
	for i in range(-count, count + 1):
		var c := float(i) * step
		lines.append(Vector3(c, 0.003, -extent))
		lines.append(Vector3(c, 0.003, extent))
		lines.append(Vector3(-extent, 0.003, c))
		lines.append(Vector3(extent, 0.003, c))
	var line_arrays: Array = []
	line_arrays.resize(Mesh.ARRAY_MAX)
	line_arrays[Mesh.ARRAY_VERTEX] = lines
	var line_mesh := ArrayMesh.new()
	line_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, line_arrays)
	line_mesh.surface_set_material(0, _overlay_material(Color(0.25, 0.75, 1.0, 0.38)))
	var line_instance := MeshInstance3D.new()
	line_instance.mesh = line_mesh
	parent.add_child(line_instance)
	var quad := PackedVector3Array([Vector3(-extent, 0.001, -extent), Vector3(extent, 0.001, -extent), Vector3(extent, 0.001, extent), Vector3(-extent, 0.001, extent)])
	var fill_arrays: Array = []
	fill_arrays.resize(Mesh.ARRAY_MAX)
	fill_arrays[Mesh.ARRAY_VERTEX] = quad
	fill_arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	var fill_mesh := ArrayMesh.new()
	fill_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fill_arrays)
	fill_mesh.surface_set_material(0, _overlay_material(Color(0.16, 0.5, 0.9, 0.06)))
	var fill_instance := MeshInstance3D.new()
	fill_instance.mesh = fill_mesh
	parent.add_child(fill_instance)


func _add_pencil_points_and_lines(parent: Node3D) -> void:
	var normal_offset := _pencil_plane_normal.normalized() * 0.006
	for point in _pencil_points:
		_add_dot(parent, point, 0.035, Color(0.35, 0.92, 1.0))
	if _pencil_points.size() >= 2:
		var segments := PackedVector3Array()
		for i in range(_pencil_points.size() - 1):
			segments.append(_pencil_points[i] + normal_offset)
			segments.append(_pencil_points[i + 1] + normal_offset)
		var line_arrays: Array = []
		line_arrays.resize(Mesh.ARRAY_MAX)
		line_arrays[Mesh.ARRAY_VERTEX] = segments
		var line_mesh := ArrayMesh.new()
		line_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, line_arrays)
		line_mesh.surface_set_material(0, _overlay_material(Color(0.35, 0.92, 1.0, 0.95)))
		var line_instance := MeshInstance3D.new()
		line_instance.mesh = line_mesh
		parent.add_child(line_instance)
	if _hover_valid:
		var hover := PackedVector3Array()
		hover.append(_pencil_points[_pencil_points.size() - 1] + normal_offset)
		hover.append(_hover_point + normal_offset)
		var hover_arrays: Array = []
		hover_arrays.resize(Mesh.ARRAY_MAX)
		hover_arrays[Mesh.ARRAY_VERTEX] = hover
		var hover_mesh := ArrayMesh.new()
		hover_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, hover_arrays)
		hover_mesh.surface_set_material(0, _overlay_material(Color(1.0, 0.78, 0.25, 0.85)))
		var hover_instance := MeshInstance3D.new()
		hover_instance.mesh = hover_mesh
		parent.add_child(hover_instance)


# ---------------------------------------------------------------------------
# CRUD
# ---------------------------------------------------------------------------

func _on_new() -> void:
	var id := VoxelContentPack.next_id("part", pack.part_defs)
	var color: Color = PALETTE[pack.part_defs.size() % PALETTE.size()]
	var def := {
		"id": id,
		"name": "Partie %d" % (pack.part_defs.size() + 1),
		"forms": [{"op": "add", "kind": "box", "position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0], "size": [1.0, 1.0, 1.0], "sides": 6}],
		"slots": [{"name": "top", "position": [0.0, 0.5, 0.0], "rotation": [0.0, 0.0, 0.0]}],
		"base_color": VoxelContentPack.acolor(color),
		"texture": "textures/parts/%s.png" % id,
	}
	pack.part_defs[id] = def
	pack.invalidate()
	var part := pack.build_part(id)
	pack.save_part_texture(id, part.generate_texture(512))
	_selected_id = id
	_selected_form = -1
	_selected_slot = -1
	_geometry_dirty = false
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Nouvelle partie « %s »." % def["name"])


func _on_duplicate() -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	var source: Dictionary = pack.part_defs[_selected_id]
	var id := VoxelContentPack.next_id(str(_selected_id), pack.part_defs)
	var copy: Dictionary = source.duplicate(true)
	copy["id"] = id
	copy["name"] = str(source.get("name", _selected_id)) + " copie"
	copy["texture"] = "textures/parts/%s.png" % id
	pack.part_defs[id] = copy
	var image := pack.part_image(_selected_id, true)
	if image != null:
		pack.save_part_texture(id, image.duplicate())
	pack.invalidate()
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Partie dupliquée.")


func _on_delete() -> void:
	if _selected_id == "" or not pack.part_defs.has(_selected_id):
		return
	var old_id := _selected_id
	pack.part_defs.erase(old_id)
	pack.invalidate()
	_selected_id = ""
	_selected_form = -1
	_selected_slot = -1
	_refresh_list()
	var ids := _sorted_ids()
	if not ids.is_empty():
		_select(str(ids[0]), true)
	else:
		_refresh_all()
	if creator != null:
		creator.notify_changed("Partie supprimée.")
