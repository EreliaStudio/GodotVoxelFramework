extends Control
## In-game Animation editor: Sparkle-style step/keyframe animations (rotation at joints,
## translation and scale on elements) with timeline preview.

const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")
const DocumentBar = preload("res://addons/voxel_framework/runtime/creator/document_bar.gd")

const INTERPOLATIONS := ["linear", "quadratic", "cubic", "logarithmic", "step"]
const TARGETS := [{"id": "rotation", "label": "Rotation (joint)"}, {"id": "translation", "label": "Translation (nœud)"}, {"id": "scale", "label": "Échelle (nœud)"}]

var pack: VoxelContentPack
var creator = null

var _built := false
var _document_bar
var _preview: VoxelPreviewStage
var _instance: VoxelModelInstance
var _name_edit: LineEdit
var _model_select: OptionButton
var _duration_spin: SpinBox
var _loop_check: CheckBox
var _info_label: Label
var _validation_label: Label
var _message_label: Label
var _delete_button: Button
var _tracks_list: VBoxContainer
var _track_target: OptionButton
var _track_target_select: OptionButton
var _add_track_button: Button
var _track_summary: Label
var _track_props: VBoxContainer
var _delete_track_button: Button
var _keys_list: VBoxContainer
var _key_props: VBoxContainer
var _add_key_button: Button
var _delete_key_button: Button
var _key_summary: Label
var _timeline: HSlider
var _time_label: Label
var _play_button: Button
var _stop_button: Button

var _selected_id := ""
var _selected_track := -1
var _selected_key := -1
var _preview_time := 0.0
var _playing := false
var _updating := false
var _preview_initialized := false
var _mesh_cache: Dictionary = {}


func setup(p_pack: VoxelContentPack, p_creator) -> void:
	pack = p_pack
	creator = p_creator
	if not _built:
		_build()
		_built = true
	_refresh_list()
	var ids := _sorted_ids()
	if _selected_id != "" and pack.anim_defs.has(_selected_id):
		_select(_selected_id, false)
	elif not ids.is_empty():
		_select(str(ids[0]), true)
	else:
		_selected_id = ""
		_refresh_all()


func on_shown() -> void:
	_mesh_cache.clear()
	_refresh_list()
	_refresh_all()


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _playing and _instance != null and _instance.current_animation != null:
		_preview_time = _instance.animation_time
		_update_timeline_widgets()


func _sorted_ids() -> Array:
	var ids: Array = pack.anim_defs.keys()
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

	# ---- Center ----
	var center_panel := Ui.panel("InspectorPanel")
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center_panel)
	var center_box := Ui.vbox(0)
	center_panel.add_child(center_box)
	_document_bar = DocumentBar.new()
	center_box.add_child(_document_bar)
	_document_bar.setup(
		"Ouvrir une animation",
		Callable(self, "_open_menu_items"),
		Callable(self, "_current_id"),
		[
			{"id": "new", "icon": "new", "tooltip": "Nouvelle animation", "callback": Callable(self, "_on_new")},
			{"id": "duplicate", "icon": "duplicate", "tooltip": "Dupliquer l'animation", "callback": Callable(self, "_on_duplicate")},
			{"id": "delete", "icon": "delete", "tooltip": "Supprimer l'animation", "danger": true, "callback": Callable(self, "_on_delete")},
			{"id": "open_model", "icon": "model", "tooltip": "Ouvrir l'éditeur Modèle", "callback": Callable(self, "_open_model_editor")},
		],
		"Aucune animation")
	_document_bar.open_requested.connect(func(anim_id: String): _select(anim_id, true))
	_delete_button = _document_bar.get_button("delete")
	var preview_wrap := Control.new()
	preview_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_wrap.clip_contents = true
	center_box.add_child(preview_wrap)
	_preview = VoxelPreviewStage.new()
	_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_wrap.add_child(_preview)
	var hint_top := Ui.label("APERÇU DE L'ANIMATION", "SectionLabel")
	hint_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_top.position = Vector2(14, 10)
	preview_wrap.add_child(hint_top)
	var hint := Ui.muted("Clic droit glisser : orbiter  ·  Molette : zoom")
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.position = Vector2(14, 34)
	preview_wrap.add_child(hint)
	var bar := Ui.panel("PageBar")
	bar.custom_minimum_size.y = 46
	center_box.add_child(bar)
	var bar_row := Ui.hbox(8)
	bar.add_child(bar_row)
	_play_button = Ui.button("Lire", true)
	_play_button.pressed.connect(_on_play)
	bar_row.add_child(_play_button)
	_stop_button = Ui.button("Stop")
	_stop_button.pressed.connect(_on_stop)
	bar_row.add_child(_stop_button)
	_timeline = HSlider.new()
	_timeline.min_value = 0.0
	_timeline.max_value = 1.0
	_timeline.step = 0.001
	_timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timeline.focus_mode = Control.FOCUS_NONE
	_timeline.value_changed.connect(_on_timeline_changed)
	bar_row.add_child(_timeline)
	_time_label = Ui.muted("0.00 s")
	_time_label.custom_minimum_size.x = 92
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar_row.add_child(_time_label)

	# ---- Right ----
	var right := Ui.panel()
	right.custom_minimum_size.x = 400
	root.add_child(right)
	var right_scroll := Ui.scroll()
	right.add_child(right_scroll)
	var props := Ui.vbox(8)
	props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(props)
	props.add_child(Ui.section("CLIP D'ANIMATION"))
	props.add_child(Ui.muted("Nom affiché"))
	_name_edit = Ui.line_edit("", "Nom de l'animation")
	_name_edit.text_changed.connect(_on_name_changed)
	_name_edit.focus_exited.connect(_refresh_list)
	props.add_child(_name_edit)
	var model_row := Ui.hbox(6)
	var model_lbl := Ui.muted("Modèle")
	model_lbl.custom_minimum_size.x = 76
	model_row.add_child(model_lbl)
	_model_select = Ui.option([], "")
	_model_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_model_select.item_selected.connect(_on_model_selected)
	model_row.add_child(_model_select)
	props.add_child(model_row)
	var duration_row := Ui.hbox(6)
	var dur_lbl := Ui.muted("Durée")
	dur_lbl.custom_minimum_size.x = 76
	duration_row.add_child(dur_lbl)
	_duration_spin = Ui.spin(0.1, 20.0, 0.05, 1.0, 2)
	_duration_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_duration_spin.suffix = " s"
	_duration_spin.value_changed.connect(_on_duration_changed)
	duration_row.add_child(_duration_spin)
	props.add_child(duration_row)
	_loop_check = CheckBox.new()
	_loop_check.text = "Boucler l'animation"
	_loop_check.toggled.connect(_on_loop_toggled)
	props.add_child(_loop_check)
	_info_label = Ui.muted("")
	props.add_child(_info_label)
	_validation_label = Ui.label("", "CalloutLabel")
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_validation_label)
	props.add_child(Ui.divider())

	# Tracks
	props.add_child(Ui.section("PISTES"))
	_tracks_list = Ui.vbox(3)
	props.add_child(_tracks_list)
	_delete_track_button = Ui.button("Supprimer la piste", false, true)
	_delete_track_button.pressed.connect(_on_delete_track)
	props.add_child(_delete_track_button)
	_track_summary = Ui.muted("Sélectionnez une piste.")
	props.add_child(_track_summary)
	_track_props = Ui.vbox(6)
	props.add_child(_track_props)
	props.add_child(Ui.divider())

	props.add_child(Ui.section("AJOUTER UNE PISTE"))
	var add_target_row := Ui.hbox(6)
	var target_lbl := Ui.muted("Cible")
	target_lbl.custom_minimum_size.x = 76
	add_target_row.add_child(target_lbl)
	_track_target = Ui.option(TARGETS, "rotation")
	_track_target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_track_target.item_selected.connect(func(_i): _refresh_add_target_select())
	add_target_row.add_child(_track_target)
	props.add_child(add_target_row)
	_track_target_select = Ui.option([], "")
	props.add_child(_track_target_select)
	_add_track_button = Ui.button("Ajouter la piste", true)
	_add_track_button.pressed.connect(_on_add_track)
	props.add_child(_add_track_button)
	props.add_child(Ui.divider())

	# Keys of the selected track
	props.add_child(Ui.section("CLÉS DE LA PISTE SÉLECTIONNÉE"))
	_keys_list = Ui.vbox(3)
	props.add_child(_keys_list)
	var key_actions := Ui.hbox(6)
	props.add_child(key_actions)
	_add_key_button = Ui.button("+ Clé au temps courant", true)
	_add_key_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_key_button.pressed.connect(_on_add_key)
	key_actions.add_child(_add_key_button)
	_delete_key_button = Ui.button("Supprimer la clé", false, true)
	_delete_key_button.pressed.connect(_on_delete_key)
	key_actions.add_child(_delete_key_button)
	_key_summary = Ui.muted("Sélectionnez une clé.")
	props.add_child(_key_summary)
	_key_props = Ui.vbox(6)
	props.add_child(_key_props)
	_message_label = Ui.muted("")
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_message_label)
	props.add_child(Ui.divider())
	props.add_child(Ui.wrapped_muted("Aucune déformation de sommets : la géométrie bakeée est seulement transformée par les nœuds et les joints."))


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _def() -> Dictionary:
	if _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return {}
	return pack.anim_defs[_selected_id]


func _tracks() -> Array:
	var d := _def()
	if not d.has("tracks"):
		d["tracks"] = []
	return d["tracks"]


func _keys() -> Array:
	var tracks := _tracks()
	if _selected_track < 0 or _selected_track >= tracks.size():
		return []
	var track: Dictionary = tracks[_selected_track]
	if not track.has("keys"):
		track["keys"] = []
	return track["keys"]


func _model_nodes() -> Array:
	var d := _def()
	var model_id := str(d.get("model", ""))
	if model_id == "" or not pack.model_defs.has(model_id):
		return []
	return pack.model_defs[model_id].get("nodes", [])


func _track_label(track: Dictionary) -> String:
	var target := str(track.get("target", "rotation"))
	if target == "rotation":
		return "rotation · %s :: %s" % [str(track.get("node", "")), str(track.get("slot", ""))]
	return "%s · %s" % [target, str(track.get("node", ""))]


func _default_value(target: String) -> Vector3:
	return Vector3.ONE if target == "scale" else Vector3.ZERO


func _labeled(text: String, control: Control) -> HBoxContainer:
	var row := Ui.hbox(6)
	var lbl := Ui.muted(text)
	lbl.custom_minimum_size.x = 76
	row.add_child(lbl)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


# ---------------------------------------------------------------------------
# List / selection / refresh
# ---------------------------------------------------------------------------

func _open_menu_items() -> Array:
	var items: Array = []
	for id_variant in _sorted_ids():
		var id := str(id_variant)
		var def: Dictionary = pack.anim_defs[id]
		items.append({"id": id, "label": "%s   [%s]" % [str(def.get("name", id)), str(def.get("model", "—"))]})
	return items


func _current_id() -> String:
	return _selected_id


func _open_model_editor() -> void:
	if creator != null and creator.has_method("open_page"):
		creator.open_page("model")


func _refresh_list() -> void:
	var has_anim := _selected_id != "" and pack.anim_defs.has(_selected_id)
	if _document_bar != null:
		_document_bar.set_open_disabled(pack.anim_defs.is_empty())
		_document_bar.set_button_disabled("duplicate", not has_anim)
		_document_bar.set_button_disabled("delete", not has_anim)
		_document_bar.set_button_disabled("open_model", not has_anim)


func _select(id: String, reset_camera: bool) -> void:
	if not pack.anim_defs.has(id):
		return
	if id != _selected_id:
		_playing = false
	_selected_id = id
	_selected_track = -1
	_selected_key = -1
	_preview_time = 0.0
	_message_label.text = ""
	_preview_initialized = false if reset_camera else _preview_initialized
	_refresh_list()
	_refresh_all()
	if reset_camera or not _preview_initialized:
		_frame_camera()


func _frame_camera() -> void:
	_preview.target = Vector3(0.0, 2.0, 0.0)
	_preview.distance = 9.6
	_preview.yaw = deg_to_rad(35.0)
	_preview.pitch = deg_to_rad(-16.0)
	_preview._update_camera()
	_preview_initialized = true


func _refresh_all() -> void:
	_updating = true
	var has_anim := _selected_id != "" and pack.anim_defs.has(_selected_id)
	var def: Dictionary = pack.anim_defs.get(_selected_id, {}) if has_anim else {}
	_name_edit.editable = has_anim
	_model_select.disabled = not has_anim
	_duration_spin.editable = has_anim
	_loop_check.disabled = not has_anim
	_delete_button.disabled = not has_anim
	_name_edit.text = str(def.get("name", _selected_id)) if has_anim else ""
	_duration_spin.set_value_no_signal(float(def.get("duration", 1.0)))
	_loop_check.set_pressed_no_signal(bool(def.get("loop", true)))
	Ui.clear_option(_model_select)
	var model_ids: Array = pack.model_defs.keys()
	model_ids.sort()
	for id in model_ids:
		_model_select.add_item(str(pack.model_defs[id].get("name", id)), _model_select.item_count)
		_model_select.set_item_metadata(_model_select.item_count - 1, str(id))
	VoxelCreatorUi.option_select(_model_select, str(def.get("model", "")))
	_updating = false
	_rebuild_tracks_list()
	_rebuild_track_props()
	_rebuild_keys_list()
	_rebuild_key_props()
	_refresh_add_target_select()
	if _preview_time > float(_duration_spin.value):
		_preview_time = 0.0
	_refresh_preview_instance()
	_update_timeline_widgets()
	_update_validation()
	if creator != null:
		creator.notify_changed("", false)


func _rebuild_tracks_list() -> void:
	Ui.clear(_tracks_list)
	var tracks := _tracks()
	for i in tracks.size():
		var track: Dictionary = tracks[i]
		var keys_count: int = (track.get("keys", []) as Array).size()
		var btn := Ui.list_button("%d  %s   ·  %d clé(s)" % [i + 1, _track_label(track), keys_count], i == _selected_track, func():
			_selected_track = i
			_selected_key = -1
			_rebuild_tracks_list()
			_rebuild_track_props()
			_rebuild_keys_list()
			_rebuild_key_props()
		)
		_tracks_list.add_child(btn)


func _rebuild_track_props() -> void:
	Ui.clear(_track_props)
	var tracks := _tracks()
	_delete_track_button.disabled = _selected_track < 0 or _selected_track >= tracks.size()
	_add_key_button.disabled = _selected_track < 0 or _selected_track >= tracks.size()
	_delete_key_button.disabled = _selected_track < 0 or _selected_key < 0
	if _selected_track < 0 or _selected_track >= tracks.size():
		_track_summary.text = "Aucune piste sélectionnée." if tracks.is_empty() else "Sélectionnez une piste dans la liste."
		return
	var track: Dictionary = tracks[_selected_track]
	var target := str(track.get("target", "rotation"))
	_track_summary.text = "Piste %d · %s" % [_selected_track + 1, _track_label(track)]
	_track_props.add_child(Ui.muted("Cible : %s" % target + (" — rotation appliquée au joint (nœud parent + slot)." if target == "rotation" else " — appliquée au nœud.")))
	if target == "scale":
		_track_props.add_child(Ui.muted("Échelle de base 1 ; les clés multiplient l'échelle du nœud."))


func _rebuild_keys_list() -> void:
	Ui.clear(_keys_list)
	var keys := _keys()
	for i in keys.size():
		var key: Dictionary = keys[i]
		var value := VoxelContentPack.v3(key.get("value", [0, 0, 0]))
		var btn := Ui.list_button("t=%.2f s  ·  (%.2f, %.2f, %.2f)  ·  %s" % [float(key.get("time", 0.0)), value.x, value.y, value.z, str(key.get("interpolation", "linear"))], i == _selected_key, func():
			_selected_key = i
			_rebuild_keys_list()
			_rebuild_key_props()
		)
		_keys_list.add_child(btn)


func _rebuild_key_props() -> void:
	Ui.clear(_key_props)
	var keys := _keys()
	_delete_key_button.disabled = _selected_key < 0 or _selected_key >= keys.size()
	if _selected_key < 0 or _selected_key >= keys.size():
		_key_summary.text = "Aucune clé sélectionnée." if keys.is_empty() else "Sélectionnez une clé."
		return
	var key: Dictionary = keys[_selected_key]
	_key_summary.text = "Clé %d" % (_selected_key + 1)
	var time_row := Ui.hbox(6)
	var time_lbl := Ui.muted("Temps")
	time_lbl.custom_minimum_size.x = 76
	time_row.add_child(time_lbl)
	var duration := maxf(0.1, float(_def().get("duration", 1.0)))
	var time_spin := Ui.spin(0.0, duration, 0.05, float(key.get("time", 0.0)), 2)
	time_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_spin.suffix = " s"
	time_spin.value_changed.connect(func(v):
		if _updating:
			return
		key["time"] = v
		_key_changed(true)
	)
	time_row.add_child(time_spin)
	_key_props.add_child(time_row)
	var target := str((_tracks()[_selected_track] as Dictionary).get("target", "rotation"))
	var step := 1.0 if target == "rotation" else 0.05
	var minimum := -360.0 if target == "rotation" else -8.0
	var maximum := 360.0 if target == "rotation" else 8.0
	_key_props.add_child(Ui.vec3_row("Valeur", VoxelContentPack.v3(key.get("value", [0, 0, 0])), minimum, maximum, step, func(v):
		key["value"] = VoxelContentPack.a3(v)
		_key_changed(false)
	))
	var interp_select := Ui.option(INTERPOLATIONS, str(key.get("interpolation", "linear")))
	interp_select.item_selected.connect(func(_i):
		key["interpolation"] = Ui.option_value(interp_select)
		_key_changed(true)
	)
	_key_props.add_child(_labeled("Interpolation", interp_select))


func _key_changed(rebuild_list: bool) -> void:
	if _updating or _selected_id == "":
		return
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	if rebuild_list:
		_rebuild_keys_list()
		_rebuild_track_props()
	_refresh_current_pose()
	_update_validation()


func _refresh_add_target_select() -> void:
	if _track_target_select == null:
		return
	Ui.clear_option(_track_target_select)
	var target := Ui.option_value(_track_target)
	var nodes := _model_nodes()
	var any := false
	if target == "rotation":
		for node in nodes:
			var parent := int(node.get("parent", -1))
			if parent < 0 or parent >= nodes.size():
				continue
			var parent_name := str(nodes[parent].get("name", ""))
			var slot := str(node.get("slot", ""))
			if parent_name == "" or slot == "":
				continue
			_track_target_select.add_item("%s :: %s" % [parent_name, slot], _track_target_select.item_count)
			_track_target_select.set_item_metadata(_track_target_select.item_count - 1, "%s|%s" % [parent_name, slot])
			any = true
	else:
		for node in nodes:
			var node_name := str(node.get("name", ""))
			if node_name == "":
				continue
			_track_target_select.add_item(node_name, _track_target_select.item_count)
			_track_target_select.set_item_metadata(_track_target_select.item_count - 1, node_name)
			any = true
	if not any:
		_track_target_select.add_item("— aucun nœud disponible —", 0)
		_track_target_select.set_item_metadata(0, "")
	_track_target_select.disabled = not any
	_add_track_button.disabled = not any


# ---------------------------------------------------------------------------
# Editing handlers
# ---------------------------------------------------------------------------

func _on_name_changed(text: String) -> void:
	if _updating or _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	pack.anim_defs[_selected_id]["name"] = text.strip_edges()
	if creator != null:
		creator.notify_changed("")


func _on_model_selected(index: int) -> void:
	if _updating or _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	pack.anim_defs[_selected_id]["model"] = str(_model_select.get_item_metadata(index))
	_selected_track = -1
	_selected_key = -1
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_refresh_all()


func _on_duration_changed(value: float) -> void:
	if _updating or _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	pack.anim_defs[_selected_id]["duration"] = value
	_preview_time = clampf(_preview_time, 0.0, value)
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_rebuild_key_props()
	_refresh_preview_instance()
	_update_timeline_widgets()
	_update_validation()


func _on_loop_toggled(pressed: bool) -> void:
	if _updating or _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	pack.anim_defs[_selected_id]["loop"] = pressed
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_refresh_preview_instance()


func _on_add_track() -> void:
	if _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	var target := Ui.option_value(_track_target)
	var raw := Ui.option_value(_track_target_select)
	if raw == "":
		_message_label.text = "Aucun nœud ou joint disponible pour cette cible."
		_message_label.add_theme_color_override("font_color", Color("#F87171"))
		return
	var node := raw
	var slot := ""
	if target == "rotation":
		var parts := raw.split("|", true, 1)
		node = parts[0]
		slot = parts[1] if parts.size() > 1 else ""
		var exists := false
		for t in _tracks():
			if str(t.get("target", "")) == "rotation" and str(t.get("node", "")) == node and str(t.get("slot", "")) == slot:
				exists = true
				break
		if exists:
			_message_label.text = "Cette piste existe déjà."
			_message_label.add_theme_color_override("font_color", Color("#FBBF24"))
			return
		_tracks().append({"target": "rotation", "node": node, "slot": slot, "keys": [
			{"time": 0.0, "value": [0.0, 0.0, 0.0], "interpolation": "linear"},
			{"time": 1.0, "value": [0.0, 0.0, 0.0], "interpolation": "linear"}]})
	else:
		var exists := false
		for t in _tracks():
			if str(t.get("target", "")) == target and str(t.get("node", "")) == node:
				exists = true
				break
		if exists:
			_message_label.text = "Cette piste existe déjà."
			_message_label.add_theme_color_override("font_color", Color("#FBBF24"))
			return
		var base := [1.0, 1.0, 1.0] if target == "scale" else [0.0, 0.0, 0.0]
		_tracks().append({"target": target, "node": node, "slot": "", "keys": [
			{"time": 0.0, "value": base, "interpolation": "linear"},
			{"time": 1.0, "value": base, "interpolation": "linear"}]})
	var duration := float(_def().get("duration", 1.0))
	var track: Dictionary = _tracks()[_tracks().size() - 1]
	track["keys"][1]["time"] = duration
	_selected_track = _tracks().size() - 1
	_selected_key = 0
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_message_label.text = "Piste ajoutée : %s." % _track_label(track)
	_message_label.add_theme_color_override("font_color", Color("#34D399"))
	_rebuild_tracks_list()
	_rebuild_track_props()
	_rebuild_keys_list()
	_rebuild_key_props()
	_refresh_preview_instance()
	_update_validation()


func _on_delete_track() -> void:
	if _selected_track < 0:
		return
	var tracks := _tracks()
	if _selected_track >= tracks.size():
		return
	tracks.remove_at(_selected_track)
	_selected_track = -1
	_selected_key = -1
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_rebuild_tracks_list()
	_rebuild_track_props()
	_rebuild_keys_list()
	_rebuild_key_props()
	_refresh_preview_instance()
	_update_validation()


func _on_add_key() -> void:
	var keys := _keys()
	if _selected_track < 0:
		return
	var track: Dictionary = _tracks()[_selected_track]
	var target := str(track.get("target", "rotation"))
	var value := _default_value(target)
	if keys.size() > 0:
		var last: Dictionary = keys[keys.size() - 1]
		value = VoxelContentPack.v3(last.get("value", value), value)
	var duration := maxf(0.1, float(_def().get("duration", 1.0)))
	var time := clampf(snappedf(_preview_time, 0.05), 0.0, duration)
	keys.append({"time": time, "value": VoxelContentPack.a3(value), "interpolation": "linear"})
	_selected_key = keys.size() - 1
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_rebuild_tracks_list()
	_rebuild_track_props()
	_rebuild_keys_list()
	_rebuild_key_props()
	_refresh_current_pose()
	_update_validation()


func _on_delete_key() -> void:
	var keys := _keys()
	if _selected_track < 0 or _selected_key < 0 or _selected_key >= keys.size():
		return
	keys.remove_at(_selected_key)
	_selected_key = -1
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_rebuild_tracks_list()
	_rebuild_track_props()
	_rebuild_keys_list()
	_rebuild_key_props()
	_refresh_current_pose()
	_update_validation()


# ---------------------------------------------------------------------------
# Preview
# ---------------------------------------------------------------------------

func _refresh_preview_instance() -> void:
	if _preview == null:
		return
	_instance = null
	_preview.clear_content()
	if _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	var model_id := str(_def().get("model", ""))
	if model_id == "" or not pack.model_defs.has(model_id):
		return
	if pack.model_defs[model_id].get("nodes", []).is_empty():
		return
	_preview.clear_content()
	var snapshot: Dictionary = pack.build_snapshot(true)
	var model: VoxelModel = pack.build_model(model_id)
	_instance = VoxelModelInstance.new()
	_instance.name = "AnimationPreview"
	_instance.setup(model, snapshot["parts"], {}, _mesh_cache)
	_preview.get_content_root().add_child(_instance)
	_refresh_current_pose()


func _refresh_current_pose() -> void:
	if _instance == null or _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	var animation := pack.build_animation(_selected_id)
	var duration := maxf(0.1, animation.get_duration())
	_preview_time = clampf(_preview_time, 0.0, duration)
	_instance.play_animation(animation)
	_instance.animation_time = _preview_time
	_instance.seek(_preview_time)
	_instance.playing = _playing
	_update_timeline_widgets()


func _update_timeline_widgets() -> void:
	if _timeline == null:
		return
	var duration := maxf(0.1, float(_def().get("duration", 1.0)))
	_updating = true
	_timeline.set_value_no_signal(clampf(_preview_time / duration, 0.0, 1.0))
	_updating = false
	_time_label.text = "%.2f / %.2f s" % [_preview_time, duration]
	_play_button.disabled = _selected_id == ""
	_stop_button.disabled = _selected_id == ""


func _on_play() -> void:
	if _instance == null:
		return
	_playing = true
	_refresh_current_pose()


func _on_stop() -> void:
	_playing = false
	if _instance != null:
		_instance.playing = false
	_update_timeline_widgets()


func _on_timeline_changed(value: float) -> void:
	if _updating:
		return
	var duration := maxf(0.1, float(_def().get("duration", 1.0)))
	_playing = false
	_preview_time = clampf(value * duration, 0.0, duration)
	if _instance != null:
		_instance.playing = false
		_instance.animation_time = _preview_time
		if _instance.current_animation != null:
			_instance.seek(_preview_time)
	_update_timeline_widgets()


# ---------------------------------------------------------------------------
# Validation & CRUD
# ---------------------------------------------------------------------------

func _update_validation() -> void:
	if _selected_id == "" or not pack.anim_defs.has(_selected_id):
		_info_label.text = "Aucune animation."
		_validation_label.text = ""
		return
	var animation := pack.build_animation(_selected_id)
	var errors: Array = animation.validate()
	var model_id := str(animation.get_model_id())
	var nodes: Array = []
	if model_id == "" or not pack.model_defs.has(model_id):
		errors.append("modèle « %s » introuvable" % model_id)
	else:
		nodes = pack.model_defs[model_id].get("nodes", [])
		var by_name: Dictionary = {}
		for node in nodes:
			by_name[str(node.get("name", ""))] = node
		for track in animation.get_tracks():
			if not (track is Dictionary):
				continue
			var node_name := str(track.get("node", ""))
			if not by_name.has(node_name):
				errors.append("nœud « %s » introuvable dans le modèle" % node_name)
				continue
			if str(track.get("target", "")) == "rotation":
				var slot := str(track.get("slot", ""))
				var found := false
				for child in nodes:
					if int(child.get("parent", -1)) >= 0:
						var parent_name := str(nodes[int(child.get("parent", -1))].get("name", ""))
						if parent_name == node_name and str(child.get("slot", "")) == slot:
							found = true
							break
				if not found:
					errors.append("joint %s :: %s introuvable" % [node_name, slot])
	var key_count := 0
	for track in animation.get_tracks():
		if track is Dictionary:
			key_count += (track.get("keys", []) as Array).size()
	_info_label.text = "%d piste(s) · %d clé(s) · durée %.2f s · %s" % [animation.get_tracks().size(), key_count, animation.get_duration(), "boucle" if animation.get_loop() else "une fois"]
	if errors.is_empty():
		_validation_label.text = "Animation valide."
		_validation_label.add_theme_color_override("font_color", Color("#34D399"))
	else:
		_validation_label.text = "%d erreur(s) : %s" % [errors.size(), " · ".join(errors.slice(0, 2))]
		_validation_label.add_theme_color_override("font_color", Color("#F87171"))


func _on_new() -> void:
	var id := VoxelContentPack.next_id("anim", pack.anim_defs)
	var model_ids: Array = pack.model_defs.keys()
	model_ids.sort()
	var model_id := str(model_ids[0]) if not model_ids.is_empty() else ""
	if _selected_id != "" and pack.anim_defs.has(_selected_id):
		var current_model := str(pack.anim_defs[_selected_id].get("model", ""))
		if current_model != "":
			model_id = current_model
	pack.anim_defs[id] = {
		"id": id,
		"name": "Animation %d" % (pack.anim_defs.size() + 1),
		"model": model_id,
		"duration": 1.0,
		"loop": true,
		"tracks": [],
	}
	pack.invalidate()
	_selected_id = ""
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Nouvelle animation créée.")


func _on_duplicate() -> void:
	if _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	var source: Dictionary = pack.anim_defs[_selected_id]
	var id := VoxelContentPack.next_id(str(_selected_id), pack.anim_defs)
	var copy: Dictionary = source.duplicate(true)
	copy["id"] = id
	copy["name"] = str(source.get("name", _selected_id)) + " copie"
	pack.anim_defs[id] = copy
	pack.invalidate()
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Animation dupliquée.")


func _on_delete() -> void:
	if _selected_id == "" or not pack.anim_defs.has(_selected_id):
		return
	pack.anim_defs.erase(_selected_id)
	pack.invalidate()
	_selected_id = ""
	_selected_track = -1
	_selected_key = -1
	_playing = false
	_refresh_list()
	var ids := _sorted_ids()
	if not ids.is_empty():
		_select(str(ids[0]), true)
	else:
		_refresh_all()
	if creator != null:
		creator.notify_changed("Animation supprimée.")
