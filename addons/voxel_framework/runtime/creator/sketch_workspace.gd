class_name VoxelSketchWorkspace
extends Control
## Reusable SketchUp-style modeling workspace: 3D preview + floating tool palette
## (Sélection / Crayon / Pousser/Tirer) + bottom status/measurement bar + overlays.
## Used by the Forme, Collision, Partie (render & collision) editors with the same UX.
##
## The host page owns the geometry kernel and provides callbacks:
##   get_faces() -> Array[{positions, normal, centroid, slot?}]
##   build_candidate(profile: Array[Vector3], normal: Vector3, signed_depth: float, slot: String)
##       -> {ok: bool, mesh: Mesh, material: Material, extra_nodes: Array?, error: String}
##   commit_profile(profile: Array[Vector3], normal: Vector3, signed_depth: float, slot: String)
##       -> String (empty = success)
##   refresh() -> void (rebuild the host's normal preview/UI after a commit or cancel)
## Optional:
##   get_ground_slot() -> String
##   bounds_min / bounds_max / use_bounds / max_depth / face_draw_radius
##   ground_grid_center / ground_grid_extent / ground_grid_step / ground_camera_distance

const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")
const Icons = preload("res://addons/voxel_framework/runtime/creator/icons.gd")
const GRID_SNAP := 0.05

var preview: VoxelPreviewStage
var _stage: Control
var _header_bar: PanelContainer
var _header_row: HBoxContainer
var _open_label := "Ouvrir"
var _items_provider: Callable
var _current_provider: Callable
var _open_callback: Callable
var _header_actions: Array = []
var _header_menus: Array = []
var _toolbar_panel: PanelContainer
var _status_panel: PanelContainer
var _hint_top_label: Label
var _tool_buttons: Dictionary = {}
var _snap_toggle: Button
var _status_label: Label
var _push_depth_label: Label
var _push_depth_spin: SpinBox
var _push_commit_button: Button
var _push_cancel_button: Button
var _undo_button: Button
var _redo_button: Button
var _overlay_node: Node3D

var _get_faces: Callable
var _get_ground_slot: Callable
var _build_candidate: Callable
var _commit_profile: Callable
var _refresh_callback: Callable
var _undo_callback: Callable
var _redo_callback: Callable
var _can_undo_callback: Callable
var _can_redo_callback: Callable
var _selected_face_provider: Callable
var _selected_vertex_provider: Callable
var _select_face_callback: Callable
var _tool_changed_callback: Callable

var _use_bounds := true
var _bounds_min := Vector3.ZERO
var _bounds_max := Vector3.ONE
var _max_depth := 1.0
var _face_draw_radius := 0.0
var _ground_grid_center := Vector3.ZERO
var _ground_grid_extent := 3.0
var _ground_grid_step := 0.25
var _ground_camera_distance := 4.6

var _built := false
var _tool := "select"
var _pencil_drawing := false
var _pencil_locked := false
var _pencil_face := -1
var _pencil_slot := ""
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
var _push_holes: Array = []
var _push_normal := Vector3.UP
var _push_origin := Vector3.ZERO
var _push_face := -1
var _push_slot := ""
var _push_is_pending := false
var _push_anchor_screen := Vector2.ZERO
var _push_depth := 0.0
var _push_valid := true
var _push_preview_shown := false
var _updating_push_spin := false


func _ready() -> void:
	_ensure_built()


func configure(params: Dictionary) -> void:
	_ensure_built()
	_get_faces = params.get("get_faces", Callable())
	_get_ground_slot = params.get("get_ground_slot", Callable())
	_build_candidate = params.get("build_candidate", Callable())
	_commit_profile = params.get("commit_profile", Callable())
	_refresh_callback = params.get("refresh", Callable())
	_undo_callback = params.get("undo", Callable())
	_redo_callback = params.get("redo", Callable())
	_can_undo_callback = params.get("can_undo", Callable())
	_can_redo_callback = params.get("can_redo", Callable())
	_selected_face_provider = params.get("selected_face_provider", Callable())
	_selected_vertex_provider = params.get("selected_vertex_provider", Callable())
	_select_face_callback = params.get("select_face_callback", Callable())
	_tool_changed_callback = params.get("tool_changed", Callable())
	_open_label = str(params.get("open_label", "Ouvrir"))
	_items_provider = params.get("items_provider", Callable())
	_current_provider = params.get("current_provider", Callable())
	_open_callback = params.get("open_callback", Callable())
	_header_actions = params.get("actions", [])
	_header_menus = params.get("menus", [])
	_use_bounds = bool(params.get("use_bounds", true))
	_bounds_min = params.get("bounds_min", Vector3.ZERO)
	_bounds_max = params.get("bounds_max", Vector3.ONE)
	_max_depth = float(params.get("max_depth", 1.0))
	_face_draw_radius = float(params.get("face_draw_radius", 0.0))
	_ground_grid_center = params.get("ground_grid_center", Vector3.ZERO)
	_ground_grid_extent = float(params.get("ground_grid_extent", 3.0))
	_ground_grid_step = float(params.get("ground_grid_step", 0.25))
	_ground_camera_distance = float(params.get("ground_camera_distance", 4.6))
	if _hint_top_label != null:
		_hint_top_label.text = str(params.get("hint_title", "APERÇU 3D"))
	if _push_depth_spin != null:
		_push_depth_spin.min_value = -_max_depth
		_push_depth_spin.max_value = _max_depth
	_rebuild_header()
	refresh_ui()
	rebuild_overlay()


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_vbox.add_theme_constant_override("separation", 0)
	root_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_vbox)
	_header_bar = PanelContainer.new()
	var header_style := StyleBoxFlat.new()
	header_style.bg_color = Color("#0A1424")
	header_style.border_color = Color("#223652")
	header_style.border_width_bottom = 1
	header_style.content_margin_left = 10.0
	header_style.content_margin_right = 10.0
	header_style.content_margin_top = 5.0
	header_style.content_margin_bottom = 5.0
	_header_bar.add_theme_stylebox_override("panel", header_style)
	root_vbox.add_child(_header_bar)
	_header_row = Ui.hbox(6)
	_header_bar.add_child(_header_row)
	_stage = Control.new()
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.clip_contents = true
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_vbox.add_child(_stage)
	preview = VoxelPreviewStage.new()
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(preview)
	preview.clicked.connect(_on_preview_clicked)
	preview.pointer_moved.connect(_on_preview_pointer_moved)
	preview.camera_changed.connect(func(): pass)

	_hint_top_label = Ui.label("APERÇU 3D", "SectionLabel")
	_hint_top_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_top_label.position = Vector2(14, 10)
	_stage.add_child(_hint_top_label)
	var hint := Ui.muted("Clic droit glisser : orbiter  ·  Molette : zoom")
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.position = Vector2(14, 34)
	_stage.add_child(hint)

	var tool_holder := CenterContainer.new()
	tool_holder.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tool_holder.offset_top = 54
	tool_holder.offset_bottom = 112
	tool_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(tool_holder)
	_toolbar_panel = PanelContainer.new()
	_toolbar_panel.add_theme_stylebox_override("panel", _overlay_panel_style())
	tool_holder.add_child(_toolbar_panel)
	var tool_row := Ui.hbox(6)
	_toolbar_panel.add_child(tool_row)
	for entry in [["select", "Sélection", "Sélection (Espace)", "select"], ["pencil", "Crayon", "Crayon (L) : dessiner un profil sur une face ou au sol y=0", "pencil"], ["pushpull", "Pousser/Tirer", "Pousser/Tirer (P) : extruder ou creuser une face ou un profil", "pushpull"]]:
		var tool_btn := Button.new()
		tool_btn.custom_minimum_size = Vector2(38, 34)
		Icons.apply_icon(tool_btn, str(entry[3]), str(entry[2]), 21)
		tool_btn.pressed.connect(func(): set_tool(entry[0]))
		tool_row.add_child(tool_btn)
		_tool_buttons[entry[0]] = tool_btn
	_undo_button = Button.new()
	_undo_button.custom_minimum_size = Vector2(34, 34)
	Icons.apply_icon(_undo_button, "undo", "Annuler (Ctrl+Z)", 20)
	_undo_button.pressed.connect(_do_undo)
	tool_row.add_child(_undo_button)
	_redo_button = Button.new()
	_redo_button.custom_minimum_size = Vector2(34, 34)
	Icons.apply_icon(_redo_button, "redo", "Rétablir (Ctrl+Shift+Z)", 20)
	_redo_button.pressed.connect(_do_redo)
	tool_row.add_child(_redo_button)
	_snap_toggle = Button.new()
	_snap_toggle.toggle_mode = true
	_snap_toggle.button_pressed = true
	_snap_toggle.custom_minimum_size = Vector2(34, 34)
	_snap_toggle.theme_type_variation = "PrimaryButton"
	Icons.apply_icon(_snap_toggle, "snap", "Aimant grille 0.05 (actif)", 20)
	_snap_toggle.toggled.connect(func(enabled):
		_snap_toggle.theme_type_variation = "PrimaryButton" if enabled else "Button"
		_snap_toggle.tooltip_text = "Aimant grille 0.05 (actif)" if enabled else "Aimant grille 0.05 (désactivé)"
	)
	tool_row.add_child(_snap_toggle)

	_status_panel = PanelContainer.new()
	_status_panel.add_theme_stylebox_override("panel", _overlay_panel_style())
	_status_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_status_panel.offset_left = 8
	_status_panel.offset_right = -8
	_status_panel.offset_top = -66
	_status_panel.offset_bottom = -8
	_stage.add_child(_status_panel)
	var status_row := Ui.hbox(8)
	_status_panel.add_child(status_row)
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
	_push_depth_spin = Ui.spin(-1.0, 1.0, 0.05, 0.0, 2)
	_push_depth_spin.custom_minimum_size.x = 86
	_push_depth_spin.visible = false
	_push_depth_spin.value_changed.connect(func(v):
		if _updating_push_spin or not _push_active:
			return
		_set_push_depth(float(v), false)
	)
	status_row.add_child(_push_depth_spin)
	_push_commit_button = Ui.button("", true)
	_push_commit_button.visible = false
	_push_commit_button.custom_minimum_size = Vector2(34, 30)
	Icons.apply_icon(_push_commit_button, "validate", "Valider (Entrée)", 18)
	_push_commit_button.pressed.connect(_commit_push)
	status_row.add_child(_push_commit_button)
	_push_cancel_button = Ui.button("")
	_push_cancel_button.visible = false
	_push_cancel_button.custom_minimum_size = Vector2(34, 30)
	Icons.apply_icon(_push_cancel_button, "deselect", "Annuler (Échap)", 18)
	_push_cancel_button.pressed.connect(cancel_active_operation)
	status_row.add_child(_push_cancel_button)


func _rebuild_header() -> void:
	if _header_bar == null or _header_row == null:
		return
	for child in _header_row.get_children():
		_header_row.remove_child(child)
		child.queue_free()
	var has_header := not _items_provider.is_null() or not _header_actions.is_empty() or not _header_menus.is_empty()
	_header_bar.visible = has_header
	if not has_header:
		return
	if not _items_provider.is_null():
		var open_btn := MenuButton.new()
		open_btn.custom_minimum_size = Vector2(36, 30)
		Icons.apply_menu_icon(open_btn, "open", _open_label, 20)
		var popup := open_btn.get_popup()
		popup.about_to_popup.connect(func(): _populate_header_menu(popup, _items_provider, _current_provider))
		popup.index_pressed.connect(func(index):
			var item_id := str(popup.get_item_metadata(index))
			if not _open_callback.is_null():
				_open_callback.call(item_id)
		)
		_header_row.add_child(open_btn)
	for entry_variant in _header_actions:
		if not (entry_variant is Dictionary):
			continue
		var entry: Dictionary = entry_variant
		var icon_name := str(entry.get("icon", ""))
		var btn := Ui.button("" if icon_name != "" else str(entry.get("label", "")), bool(entry.get("primary", false)), bool(entry.get("danger", false)), bool(entry.get("ghost", false)))
		var tooltip_text := str(entry.get("tooltip", entry.get("label", "")))
		if icon_name != "":
			Icons.apply_icon(btn, icon_name, tooltip_text, 20)
			btn.custom_minimum_size = Vector2(36, 30)
		else:
			btn.tooltip_text = tooltip_text
			btn.focus_mode = Control.FOCUS_NONE
			btn.custom_minimum_size.y = 30
			btn.add_theme_font_size_override("font_size", 13)
		var callback: Callable = entry.get("callback", Callable())
		if callback.is_valid():
			btn.pressed.connect(func(): callback.call())
		_header_row.add_child(btn)
	for menu_variant in _header_menus:
		if not (menu_variant is Dictionary):
			continue
		var menu_entry: Dictionary = menu_variant
		var menu_btn := MenuButton.new()
		var menu_icon := str(menu_entry.get("icon", ""))
		if menu_icon != "":
			menu_btn.custom_minimum_size = Vector2(36, 30)
			Icons.apply_menu_icon(menu_btn, menu_icon, str(menu_entry.get("tooltip", menu_entry.get("label", "Menu"))), 20)
		else:
			menu_btn.text = str(menu_entry.get("label", "Menu"))
			menu_btn.tooltip_text = str(menu_entry.get("tooltip", ""))
			menu_btn.focus_mode = Control.FOCUS_NONE
			menu_btn.custom_minimum_size.y = 30
			menu_btn.add_theme_font_size_override("font_size", 13)
		var menu_popup := menu_btn.get_popup()
		var items_cb: Callable = menu_entry.get("items_provider", Callable())
		var current_cb: Callable = menu_entry.get("current_provider", Callable())
		var menu_callback: Callable = menu_entry.get("callback", Callable())
		menu_popup.about_to_popup.connect(func(): _populate_header_menu(menu_popup, items_cb, current_cb))
		menu_popup.index_pressed.connect(func(index):
			var item_id := str(menu_popup.get_item_metadata(index))
			if menu_callback.is_valid():
				menu_callback.call(item_id)
		)
		_header_row.add_child(menu_btn)


func _populate_header_menu(popup: PopupMenu, items_cb: Callable, current_cb: Callable) -> void:
	popup.clear()
	if items_cb.is_null():
		return
	var items = items_cb.call()
	if not (items is Array):
		return
	var current := ""
	if not current_cb.is_null():
		var cur = current_cb.call()
		if cur != null:
			current = str(cur)
	for entry_variant in (items as Array):
		if not (entry_variant is Dictionary):
			continue
		var entry: Dictionary = entry_variant
		var item_id := str(entry.get("id", ""))
		var label := str(entry.get("label", item_id))
		var idx := popup.item_count
		popup.add_radio_check_item(label, idx)
		popup.set_item_metadata(idx, item_id)
		if item_id == current:
			popup.set_item_checked(idx, true)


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


## Escape behavior: cancel active tool/operation, else deselect the selected face.
func handle_escape() -> bool:
	if _push_active or _pencil_drawing or not _pencil_points.is_empty() or _tool != "select":
		cancel_active_operation()
		return true
	if _selected_face() >= 0 and not _select_face_callback.is_null():
		_select_face_callback.call(-1)
		rebuild_overlay()
		refresh_ui()
		return true
	return false


func _can_undo() -> bool:
	if _can_undo_callback.is_null():
		return false
	return bool(_can_undo_callback.call())


func _can_redo() -> bool:
	if _can_redo_callback.is_null():
		return false
	return bool(_can_redo_callback.call())


func _do_undo() -> void:
	if _undo_callback.is_null() or not _can_undo():
		return
	if _push_active or _pencil_drawing:
		cancel_active_operation()
	_undo_callback.call()
	rebuild_overlay()
	refresh_ui()


func _do_redo() -> void:
	if _redo_callback.is_null() or not _can_redo():
		return
	if _push_active or _pencil_drawing:
		cancel_active_operation()
	_redo_callback.call()
	rebuild_overlay()
	refresh_ui()


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var ctrl := key.ctrl_pressed or key.meta_pressed
	if ctrl and key.keycode == KEY_Z:
		if key.shift_pressed:
			_do_redo()
		else:
			_do_undo()
		get_viewport().set_input_as_handled()
		return
	if ctrl and key.keycode == KEY_Y:
		_do_redo()
		get_viewport().set_input_as_handled()
		return
	if ctrl or key.alt_pressed:
		return
	if key.keycode == KEY_ESCAPE:
		if handle_escape():
			get_viewport().set_input_as_handled()
	elif key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		if _push_active:
			_commit_push()
			get_viewport().set_input_as_handled()
		elif _pencil_drawing and _pencil_points.size() >= 3:
			_finish_pencil_profile()
			get_viewport().set_input_as_handled()
	elif _push_active or _pencil_drawing:
		return
	elif key.keycode == KEY_SPACE:
		_set_tool("select")
	elif key.keycode == KEY_L:
		_set_tool("pencil")
	elif key.keycode == KEY_P:
		_set_tool("pushpull")


func get_depth_value() -> float:
	return float(_push_depth_spin.value) if _push_depth_spin != null else 0.2


func get_tool() -> String:
	return _tool


func pencil_point_count() -> int:
	return _pencil_points.size()


func is_pencil_drawing() -> bool:
	return _pencil_drawing


func is_push_active() -> bool:
	return _push_active


func is_push_pending() -> bool:
	return _push_is_pending


func push_depth() -> float:
	return _push_depth


func is_push_valid() -> bool:
	return _push_valid


func is_push_preview_shown() -> bool:
	return _push_preview_shown


func set_push_depth(depth: float, update_spin: bool = true) -> void:
	_set_push_depth(depth, update_spin)


func commit_push() -> void:
	_commit_push()


func simulate_pointer_moved(screen_position: Vector2) -> void:
	_on_preview_pointer_moved(screen_position)


func simulate_click(screen_position: Vector2) -> void:
	_on_preview_clicked(screen_position)


## Clears tool state and overlay (used when switching selected content or before quick actions).
func reset() -> void:
	_clear_pencil_state()
	_clear_push_state()
	_tool = "select"
	if _overlay_node != null and is_instance_valid(_overlay_node):
		_overlay_node.queue_free()
	_overlay_node = null
	_notify_tool_changed()
	refresh_ui()


func refresh_ui() -> void:
	if _status_label == null:
		return
	var has_geometry := _has_geometry()
	for key in _tool_buttons:
		var btn: Button = _tool_buttons[key]
		btn.disabled = _get_faces.is_null() and _build_candidate.is_null()
		btn.theme_type_variation = "PrimaryButton" if key == _tool else "Button"
	if _snap_toggle != null:
		_snap_toggle.disabled = _get_faces.is_null() and _build_candidate.is_null()
	if _undo_button != null:
		_undo_button.disabled = not _can_undo()
	if _redo_button != null:
		_redo_button.disabled = not _can_redo()
	var push_ui := _push_active
	_push_depth_label.visible = push_ui
	_push_depth_spin.visible = push_ui
	_push_commit_button.visible = push_ui
	_push_cancel_button.visible = push_ui or _pencil_drawing or _tool != "select"
	if push_ui:
		_updating_push_spin = true
		_push_depth_spin.value = _push_depth
		_updating_push_spin = false
	var text := ""
	if _push_active:
		var mode := "Ajout" if _push_depth > 0.0 else ("Creuser" if _push_depth < 0.0 else "Extrusion")
		text = "Pousser/Tirer — %s %.2f · déplacez la souris puis cliquez dans l'aperçu (ou Valider)." % [mode, absf(_push_depth)]
		if not _push_valid and absf(_push_depth) >= 0.02:
			text += " Profondeur invalide."
	elif _tool == "pencil":
		if _pencil_drawing:
			var target := "Face %d" % (_pencil_face + 1) if _pencil_face >= 0 else "Sol y=0"
			text = "Crayon — %s · %d point(s). Cliquez le premier point ou double-cliquez pour fermer." % [target, _pencil_points.size()]
		elif has_geometry:
			text = "Crayon — cliquez sur une face ou sur le sol (y=0) pour commencer."
		else:
			text = "Crayon — aucune forme : cliquez sur le sol (y=0) pour dessiner le premier point."
	elif _tool == "pushpull":
		if has_geometry:
			text = "Pousser/Tirer — cliquez une face, ou dessinez un profil avec le Crayon."
		else:
			text = "Pousser/Tirer — aucune face : dessinez d'abord un profil avec le Crayon (ou au sol y=0)."
	else:
		var selected_face := _selected_face()
		if has_geometry:
			if selected_face >= 0:
				text = "Sélection — face %d sélectionnée · Échap ou clic dans le vide pour désélectionner." % (selected_face + 1)
			else:
				text = "Sélection — cliquez une face pour l'inspecter, ou Crayon / Pousser/Tirer pour modeler."
		else:
			text = "Sélection — aucune forme : cliquez Crayon puis dessinez sur le sol (y=0)."
	_status_label.text = text


func _set_status_hint(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


func _selected_face() -> int:
	if _selected_face_provider.is_null():
		return -1
	var value = _selected_face_provider.call()
	return int(value) if value != null else -1


func _selected_vertex() -> int:
	if _selected_vertex_provider.is_null():
		return -1
	var value = _selected_vertex_provider.call()
	return int(value) if value != null else -1


func _notify_tool_changed() -> void:
	if not _tool_changed_callback.is_null():
		_tool_changed_callback.call(_tool)


func _has_geometry() -> bool:
	if _get_faces.is_null():
		return false
	var faces = _get_faces.call()
	return faces is Array and not (faces as Array).is_empty()


func _faces() -> Array:
	if _get_faces.is_null():
		return []
	var faces = _get_faces.call()
	return faces if faces is Array else []


func _ground_slot() -> String:
	if _get_ground_slot.is_null():
		return ""
	var slot = _get_ground_slot.call()
	return str(slot) if slot != null else ""


func _set_tool(tool: String) -> void:
	if not ["select", "pencil", "pushpull"].has(tool):
		return
	if _tool == tool and not _push_active and not _pencil_drawing:
		return
	if tool != "select" and _selected_face() >= 0 and not _select_face_callback.is_null():
		_select_face_callback.call(-1)
	var had_push_preview := _push_preview_shown
	_clear_pencil_state()
	_clear_push_state()
	_tool = tool
	if tool == "pencil" and not _has_geometry():
		_frame_ground_camera()
	if had_push_preview:
		_refresh_host()
	_notify_tool_changed()
	rebuild_overlay()
	refresh_ui()


func set_tool(tool: String) -> void:
	_set_tool(tool)


func _frame_ground_camera() -> void:
	if preview == null:
		return
	preview.target = Vector3(_ground_grid_center.x, 0.1, _ground_grid_center.z)
	preview.distance = _ground_camera_distance
	preview.yaw = deg_to_rad(35.0)
	preview.pitch = deg_to_rad(35.0)
	preview._update_camera()


func _refresh_host() -> void:
	if not _refresh_callback.is_null():
		_refresh_callback.call()


func _clear_pencil_state() -> void:
	_pencil_drawing = false
	_pencil_locked = false
	_pencil_face = -1
	_pencil_slot = ""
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
	_push_holes.clear()
	_push_normal = Vector3.UP
	_push_origin = Vector3.ZERO
	_push_face = -1
	_push_slot = ""
	_push_is_pending = false
	_push_depth = 0.0
	_push_valid = true
	_push_preview_shown = false
	_updating_push_spin = true
	if _push_depth_spin != null:
		_push_depth_spin.value = 0.0
	_updating_push_spin = false


func cancel_active_operation() -> void:
	if _push_active:
		var had_preview := _push_preview_shown
		_clear_push_state()
		_hover_valid = false
		_hover_face = -1
		if had_preview:
			_refresh_host()
		rebuild_overlay()
		refresh_ui()
		return
	if _pencil_drawing or not _pencil_points.is_empty():
		_clear_pencil_state()
		rebuild_overlay()
		refresh_ui()
		return
	if _tool != "select":
		_tool = "select"
		_clear_pencil_state()
		_notify_tool_changed()
		rebuild_overlay()
		refresh_ui()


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
	if preview == null or preview.camera == null:
		return -1
	var faces := _faces()
	var camera_pos: Vector3 = preview.camera.global_position
	var xform: Transform3D = preview.pivot.global_transform
	var best_face := -1
	var best_depth := 1.0e20
	for i in faces.size():
		var face: Dictionary = faces[i]
		var positions: PackedVector3Array = face.get("positions", PackedVector3Array())
		if positions.size() < 3:
			continue
		var screen_poly := PackedVector2Array()
		for point in positions:
			screen_poly.append(preview.project(point))
		if not _point_in_polygon(screen_position, screen_poly):
			continue
		var inside_hole := false
		for hole_variant in face.get("holes", []):
			if not (hole_variant is Dictionary):
				continue
			var hole_positions: PackedVector3Array = (hole_variant as Dictionary).get("positions", PackedVector3Array())
			if hole_positions.size() < 3:
				continue
			var hole_poly := PackedVector2Array()
			for point in hole_positions:
				hole_poly.append(preview.project(point))
			if _point_in_polygon(screen_position, hole_poly):
				inside_hole = true
				break
		if inside_hole:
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
		roundf(point.x / GRID_SNAP) * GRID_SNAP,
		roundf(point.y / GRID_SNAP) * GRID_SNAP,
		roundf(point.z / GRID_SNAP) * GRID_SNAP)
	snapped -= plane_normal * (snapped - plane_origin).dot(plane_normal)
	return snapped


func _point_in_bounds(point: Vector3) -> bool:
	if not _use_bounds:
		return true
	const eps := 1.0e-4
	return point.x >= _bounds_min.x - eps and point.x <= _bounds_max.x + eps and point.y >= _bounds_min.y - eps and point.y <= _bounds_max.y + eps and point.z >= _bounds_min.z - eps and point.z <= _bounds_max.z + eps


func _valid_plane_point(point: Vector3, face_index: int, plane_origin: Vector3) -> bool:
	if not _point_in_bounds(point):
		return false
	if face_index >= 0 and _face_draw_radius > 0.0:
		var faces := _faces()
		if face_index < faces.size():
			var centroid: Vector3 = faces[face_index].get("centroid", plane_origin)
			if centroid.distance_to(point) > _face_draw_radius:
				return false
	return true


func _update_pencil_hover(screen_position: Vector2) -> void:
	_hover_valid = false
	if preview == null:
		return
	if _pencil_drawing and _pencil_locked:
		_hover_face = _pencil_face
		_hover_plane_origin = _pencil_plane_origin
		_hover_plane_normal = _pencil_plane_normal
	else:
		var face_index := _pick_face_at(screen_position, true)
		if face_index >= 0:
			var faces := _faces()
			var face: Dictionary = faces[face_index]
			_hover_face = face_index
			_hover_plane_origin = face.get("centroid", Vector3.ZERO)
			var face_normal: Vector3 = face.get("normal", Vector3.UP)
			_hover_plane_normal = face_normal.normalized()
		else:
			_hover_face = -1
			_hover_plane_origin = Vector3(0.0, 0.0, 0.0)
			_hover_plane_normal = Vector3.UP
	var hit: Dictionary = preview.screen_to_plane(screen_position, _hover_plane_origin, _hover_plane_normal)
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


func _clamp_depth_to_bounds(profile: Array[Vector3], normal: Vector3, depth: float) -> float:
	var clamped := clampf(depth, -_max_depth, _max_depth)
	if not _use_bounds or profile.is_empty():
		return clamped
	var dir := normal.normalized() if clamped > 0.0 else -normal.normalized()
	var max_t := _max_depth
	for point in profile:
		for axis in 3:
			var d: float = dir[axis]
			if d > 1.0e-6:
				max_t = minf(max_t, maxf(0.0, (_bounds_max[axis] - point[axis]) / d))
			elif d < -1.0e-6:
				max_t = minf(max_t, maxf(0.0, (_bounds_min[axis] - point[axis]) / d))
	var magnitude := minf(absf(clamped), maxf(0.0, max_t))
	return magnitude if clamped >= 0.0 else -magnitude


func _start_push_pending(points: Array[Vector3], normal: Vector3, plane_origin: Vector3, face_index: int, anchor_screen: Vector2, slot: String) -> void:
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
	_push_slot = slot
	_push_anchor_screen = anchor_screen
	_push_depth = 0.0
	_push_valid = true
	_hover_valid = false
	_hover_face = -1
	rebuild_overlay()
	refresh_ui()


func _start_push_on_face(face_index: int, screen_position: Vector2) -> void:
	var faces := _faces()
	if face_index < 0 or face_index >= faces.size():
		return
	var face: Dictionary = faces[face_index]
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
	for hole_variant in face.get("holes", []):
		if hole_variant is Dictionary:
			var hole_positions = (hole_variant as Dictionary).get("positions", PackedVector3Array())
			if hole_positions is PackedVector3Array and (hole_positions as PackedVector3Array).size() >= 3:
				_push_holes.append((hole_positions as PackedVector3Array).duplicate())
	var face_normal: Vector3 = face.get("normal", Vector3.UP)
	_push_normal = face_normal.normalized()
	_push_origin = face.get("centroid", _centroid(_push_profile))
	_push_face = face_index
	_push_slot = str(face.get("slot", ""))
	_push_anchor_screen = screen_position
	_push_depth = 0.0
	_push_valid = true
	_hover_valid = false
	_hover_face = face_index
	rebuild_overlay()
	refresh_ui()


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
	var slot := _pencil_slot
	_clear_pencil_state()
	_start_push_pending(points, normal, plane_origin, face_index, anchor, slot)


func _on_pencil_click(screen_position: Vector2) -> void:
	var now := Time.get_ticks_msec()
	if _pencil_drawing and _pencil_points.size() >= 3 and now - _last_click_msec <= 340 and screen_position.distance_to(_last_click_screen) <= 8.0:
		_finish_pencil_profile()
		return
	_update_pencil_hover(screen_position)
	if not _hover_valid:
		rebuild_overlay()
		return
	if not _pencil_drawing:
		_pencil_drawing = true
		_pencil_locked = true
		_pencil_face = _hover_face
		_pencil_plane_origin = _hover_plane_origin
		_pencil_plane_normal = _hover_plane_normal
		if _hover_face >= 0:
			var faces := _faces()
			if _hover_face < faces.size():
				_pencil_slot = str((faces[_hover_face] as Dictionary).get("slot", ""))
		else:
			_pencil_slot = _ground_slot()
		_pencil_points.clear()
		_pencil_points.append(_hover_point)
		_last_click_msec = now
		_last_click_screen = screen_position
		refresh_ui()
		rebuild_overlay()
		return
	if _pencil_points.size() >= 3:
		var first_screen: Vector2 = preview.project(_pencil_points[0])
		if first_screen.distance_to(screen_position) <= 12.0:
			_finish_pencil_profile()
			return
	if _pencil_points[_pencil_points.size() - 1].distance_to(_hover_point) < 0.02:
		return
	if _pencil_points.size() >= 64:
		return
	_pencil_points.append(_hover_point)
	_last_click_msec = now
	_last_click_screen = screen_position
	refresh_ui()
	rebuild_overlay()


func _update_push_from_screen(screen_position: Vector2) -> void:
	if preview == null or not _push_active:
		return
	var centroid_screen: Vector2 = preview.project(_push_origin)
	var normal_screen: Vector2 = preview.project(_push_origin + _push_normal * 0.5)
	var delta := normal_screen - centroid_screen
	var pixels_per_unit := delta.length() / 0.5
	var depth := 0.0
	if pixels_per_unit >= 8.0:
		depth = (screen_position - _push_anchor_screen).dot(delta.normalized()) / pixels_per_unit
	else:
		depth = (_push_anchor_screen.y - screen_position.y) / 100.0
	if _snap_toggle != null and _snap_toggle.button_pressed:
		depth = roundf(depth / GRID_SNAP) * GRID_SNAP
	depth = _clamp_depth_to_bounds(_push_profile, _push_normal, depth)
	if absf(depth - _push_depth) < 0.001 and _push_valid:
		return
	_set_push_depth(depth, true)


func _set_push_depth(depth: float, update_spin: bool) -> void:
	depth = _clamp_depth_to_bounds(_push_profile, _push_normal, depth)
	_push_depth = depth
	if update_spin and _push_depth_spin != null:
		_updating_push_spin = true
		_push_depth_spin.value = depth
		_updating_push_spin = false
	if absf(depth) < 0.02:
		_push_valid = false
		if _push_preview_shown:
			_push_preview_shown = false
			_refresh_host()
		rebuild_overlay()
		refresh_ui()
		return
	if _build_candidate.is_null():
		_push_valid = false
		rebuild_overlay()
		refresh_ui()
		return
	var candidate = _build_candidate.call(_push_profile, _push_normal, depth, _push_slot, _push_holes)
	var ok := candidate is Dictionary and bool((candidate as Dictionary).get("ok", false))
	if not ok:
		_push_valid = false
		rebuild_overlay()
		refresh_ui()
		return
	_push_valid = true
	_push_preview_shown = true
	_display_candidate(candidate)
	rebuild_overlay()
	refresh_ui()


func _display_candidate(candidate: Dictionary) -> void:
	if preview == null:
		return
	preview.clear_content()
	_overlay_node = null
	var mesh = candidate.get("mesh", null)
	if mesh is Mesh and (mesh as Mesh).get_surface_count() > 0:
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		var material = candidate.get("material", null)
		if material is Material:
			instance.material_override = material
		preview.get_content_root().add_child(instance)
	var extra = candidate.get("extra_nodes", [])
	if extra is Array:
		for node in extra:
			if node is Node:
				preview.get_content_root().add_child(node)
	rebuild_overlay()


func _on_preview_clicked(screen_position: Vector2) -> void:
	if _push_active:
		_commit_push()
		return
	if _get_faces.is_null():
		return
	if _tool == "select":
		var hit_face := _pick_face_at(screen_position, true)
		if not _select_face_callback.is_null():
			_select_face_callback.call(hit_face)
		rebuild_overlay()
		refresh_ui()
		return
	if _tool == "pencil":
		_on_pencil_click(screen_position)
	elif _tool == "pushpull":
		var face_index := _pick_face_at(screen_position, true)
		if face_index < 0:
			return
		_start_push_on_face(face_index, screen_position)


func _on_preview_pointer_moved(screen_position: Vector2) -> void:
	if preview == null:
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
			rebuild_overlay()
	elif _tool == "pushpull":
		var previous_face := _hover_face
		_hover_valid = false
		_hover_face = _pick_face_at(screen_position, true)
		if previous_face != _hover_face:
			rebuild_overlay()


func _commit_push() -> void:
	if not _push_active:
		return
	if not _push_valid or absf(_push_depth) < 0.02:
		return
	if _commit_profile.is_null():
		return
	var error = _commit_profile.call(_push_profile, _push_normal, _push_depth, _push_slot, _push_holes)
	if error is String and str(error) != "":
		return
	_clear_push_state()
	_clear_pencil_state()
	_hover_valid = false
	_hover_face = -1
	_refresh_host()
	rebuild_overlay()
	refresh_ui()


func rebuild_overlay() -> void:
	if _overlay_node != null:
		if is_instance_valid(_overlay_node):
			_overlay_node.queue_free()
		_overlay_node = null
	if preview == null:
		return
	var root := preview.get_content_root()
	if root == null:
		return
	_overlay_node = Node3D.new()
	_overlay_node.name = "ToolOverlay"
	root.add_child(_overlay_node)
	if _push_active:
		var normal := _push_normal.normalized()
		var outline_color := Color(1.0, 0.55, 0.2, 0.95) if _push_depth >= 0.0 else Color(1.0, 0.35, 0.35, 0.95)
		_add_polygon_outline(_overlay_node, _push_profile, normal, outline_color)
		for hole_variant in _push_holes:
			if hole_variant is PackedVector3Array:
				_add_polygon_outline(_overlay_node, hole_variant, normal, outline_color)
		if absf(_push_depth) > 0.005:
			var tip := _push_origin + normal * _push_depth
			var line_color := Color(0.35, 0.95, 0.6, 0.95) if _push_depth > 0.0 else Color(1.0, 0.4, 0.35, 0.95)
			_add_line_segment(_overlay_node, _push_origin + normal * 0.01, tip + normal * 0.01, line_color, true)
			_add_dot(_overlay_node, tip, 0.035, line_color, true)
		return
	if _tool == "select":
		var select_faces := _faces()
		var selected_face := _selected_face()
		if selected_face >= 0 and selected_face < select_faces.size():
			var selected_face_data: Dictionary = select_faces[selected_face]
			var selected_positions: PackedVector3Array = selected_face_data.get("positions", PackedVector3Array())
			var selected_normal: Vector3 = selected_face_data.get("normal", Vector3.UP)
			_add_face_highlight(_overlay_node, selected_face_data, Color(0.22, 0.74, 1.0, 0.34))
			_add_polygon_outline(_overlay_node, selected_positions, selected_normal, Color(0.45, 0.86, 1.0, 0.95))
			for hole_variant in selected_face_data.get("holes", []):
				if hole_variant is Dictionary:
					_add_polygon_outline(_overlay_node, (hole_variant as Dictionary).get("positions", PackedVector3Array()), selected_normal, Color(0.45, 0.86, 1.0, 0.95))
			_add_face_vertex_numbers(_overlay_node, _face_all_positions(selected_face_data), selected_normal, _selected_vertex(), selected_face_data.get("loop_sizes", PackedInt32Array()))
		return
	if _tool == "pencil":
		var faces := _faces()
		var target_face := _pencil_face if (_pencil_drawing and _pencil_locked) else _hover_face
		if target_face >= 0 and target_face < faces.size():
			_add_face_highlight(_overlay_node, faces[target_face], Color(0.22, 0.74, 1.0, 0.28))
		elif (_pencil_drawing and _pencil_locked and _pencil_face < 0) or (not _pencil_drawing and _hover_valid and _hover_face < 0):
			_add_ground_grid(_overlay_node)
		if _hover_valid:
			_add_dot(_overlay_node, _hover_point, 0.035, Color(0.85, 0.98, 1.0, 0.95))
		if not _pencil_points.is_empty():
			_add_pencil_points_and_lines(_overlay_node)
	elif _tool == "pushpull" and _hover_face >= 0:
		var push_faces := _faces()
		if _hover_face < push_faces.size():
			_add_face_highlight(_overlay_node, push_faces[_hover_face], Color(1.0, 0.62, 0.22, 0.30))


func _overlay_material(color: Color, over_depth: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = over_depth
	if color.a < 0.999:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _face_all_positions(face: Dictionary) -> PackedVector3Array:
	var provided = face.get("all_positions", null)
	if provided is PackedVector3Array:
		return provided as PackedVector3Array
	var outer: PackedVector3Array = face.get("positions", PackedVector3Array())
	var holes: Array = face.get("holes", [])
	if holes.is_empty():
		return outer
	var combined := PackedVector3Array()
	combined.append_array(outer)
	for hole_variant in holes:
		if hole_variant is Dictionary:
			var hole_positions = (hole_variant as Dictionary).get("positions", PackedVector3Array())
			if hole_positions is PackedVector3Array:
				combined.append_array(hole_positions)
	return combined


func _face_triangle_indices(face: Dictionary, positions: PackedVector3Array) -> PackedInt32Array:
	var provided = face.get("triangles", null)
	if provided is PackedInt32Array:
		var packed := provided as PackedInt32Array
		if not packed.is_empty() and packed.size() % 3 == 0:
			var valid := true
			for index in packed:
				if index < 0 or index >= positions.size():
					valid = false
					break
			if valid:
				return packed
	var fallback := PackedInt32Array()
	if positions.size() <= 4:
		for i in range(1, positions.size() - 1):
			fallback.append(0)
			fallback.append(i)
			fallback.append(i + 1)
		return fallback
	var normal: Vector3 = face.get("normal", Vector3.UP)
	var abs_normal := normal.abs()
	var poly := PackedVector2Array()
	for point in positions:
		if abs_normal.y >= abs_normal.x and abs_normal.y >= abs_normal.z:
			poly.append(Vector2(point.x, point.z))
		elif abs_normal.x >= abs_normal.z:
			poly.append(Vector2(point.y, point.z))
		else:
			poly.append(Vector2(point.x, point.y))
	var triangulated := Geometry2D.triangulate_polygon(poly)
	if not triangulated.is_empty():
		return triangulated
	for i in range(1, positions.size() - 1):
		fallback.append(0)
		fallback.append(i)
		fallback.append(i + 1)
	return fallback


func _add_face_highlight(parent: Node3D, face: Dictionary, color: Color) -> void:
	var positions: PackedVector3Array = _face_all_positions(face)
	if positions.size() < 3:
		return
	var normal: Vector3 = face.get("normal", Vector3.UP)
	normal = normal.normalized()
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in positions.size():
		vertices.append(positions[i] + normal * 0.004)
	var triangles := _face_triangle_indices(face, positions)
	for t in range(0, triangles.size(), 3):
		indices.append(triangles[t])
		indices.append(triangles[t + 2])
		indices.append(triangles[t + 1])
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


func _add_face_vertex_numbers(parent: Node3D, positions: PackedVector3Array, normal: Vector3, selected_vertex: int, loop_sizes: PackedInt32Array = PackedInt32Array()) -> void:
	if positions.size() < 3:
		return
	var ranges: Array = []
	var loops_valid := not loop_sizes.is_empty()
	var total := 0
	if loops_valid:
		for size in loop_sizes:
			if size < 3:
				loops_valid = false
				break
			total += size
		if loops_valid and total == positions.size():
			var start_index := 0
			for size in loop_sizes:
				ranges.append(Vector2i(start_index, size))
				start_index += size
		else:
			loops_valid = false
	if not loops_valid:
		ranges = [Vector2i(0, positions.size())]
	var n := normal.normalized()
	for range_index in ranges.size():
		var range_value: Vector2i = ranges[range_index]
		var loop_centroid := Vector3.ZERO
		for k in range_value.y:
			loop_centroid += positions[range_value.x + k]
		loop_centroid /= float(range_value.y)
		for k in range_value.y:
			var i := range_value.x + k
			var point: Vector3 = positions[i]
			var selected := i == selected_vertex
			var color := Color("#FDE68A") if selected else Color("#7DD3FC")
			_add_dot(parent, point + n * 0.015, 0.045 if selected else 0.032, color, false)
			var outward := point - loop_centroid
			outward -= n * outward.dot(n)
			if outward.length() > 1.0e-4:
				outward = outward.normalized() * (0.055 if range_index > 0 else 0.095)
			else:
				outward = Vector3.ZERO
			if range_index > 0:
				# Hole vertices: place labels on the hole side (toward the hole center) so they
				# never collide with the outer loop numbers.
				if outward.length() > 1.0e-4:
					outward = -outward.normalized() * 0.075
			var label := Label3D.new()
			label.text = str(i + 1)
			label.position = point + n * 0.05 + outward
			label.pixel_size = 0.0027 if range_index > 0 else 0.003
			label.font_size = 46
			label.outline_size = 12
			label.modulate = Color("#FDE68A") if selected else Color("#EAF6FF")
			label.outline_modulate = Color(0.03, 0.06, 0.11, 0.98)
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = false
			label.shaded = false
			label.double_sided = true
			label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			label.render_priority = 10
			parent.add_child(label)


func _add_ground_grid(parent: Node3D) -> void:
	var center := _ground_grid_center
	var extent := _ground_grid_extent
	var step := maxf(0.01, _ground_grid_step)
	var lines := PackedVector3Array()
	var count := maxi(1, int(round(extent / step)))
	for i in range(-count, count + 1):
		var c := float(i) * step
		lines.append(center + Vector3(c, 0.003, -extent))
		lines.append(center + Vector3(c, 0.003, extent))
		lines.append(center + Vector3(-extent, 0.003, c))
		lines.append(center + Vector3(extent, 0.003, c))
	var line_arrays: Array = []
	line_arrays.resize(Mesh.ARRAY_MAX)
	line_arrays[Mesh.ARRAY_VERTEX] = lines
	var line_mesh := ArrayMesh.new()
	line_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, line_arrays)
	line_mesh.surface_set_material(0, _overlay_material(Color(0.25, 0.75, 1.0, 0.38)))
	var line_instance := MeshInstance3D.new()
	line_instance.mesh = line_mesh
	parent.add_child(line_instance)
	var quad := PackedVector3Array([
		center + Vector3(-extent, 0.001, -extent),
		center + Vector3(extent, 0.001, -extent),
		center + Vector3(extent, 0.001, extent),
		center + Vector3(-extent, 0.001, extent)])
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
		_add_dot(parent, point, 0.03, Color(0.35, 0.92, 1.0))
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
