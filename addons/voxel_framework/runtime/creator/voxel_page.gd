extends Control
## In-game Voxel editor: registry ID, shape binding, atlas sprite per slot, textured preview.

const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")


class AtlasGrid extends Control:
	var texture: Texture2D
	var grid := Vector2i(4, 4)
	var selected_index := 0
	var on_selected: Callable

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(220, 220)

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color("#0A1120"))
		if texture != null:
			draw_texture_rect(texture, rect, false)
		var cols := maxi(1, grid.x)
		var rows := maxi(1, grid.y)
		for x in cols + 1:
			var px := size.x * float(x) / float(cols)
			draw_line(Vector2(px, 0), Vector2(px, size.y), Color(0.02, 0.04, 0.08, 0.85), 1.0)
		for y in rows + 1:
			var py := size.y * float(y) / float(rows)
			draw_line(Vector2(0, py), Vector2(size.x, py), Color(0.02, 0.04, 0.08, 0.85), 1.0)
		if selected_index >= 0 and selected_index < cols * rows:
			var col := selected_index % cols
			var row := selected_index / cols
			var cell := Rect2(Vector2(size.x * col / cols, size.y * row / rows), Vector2(size.x / cols, size.y / rows))
			draw_rect(cell.grow(-2.0), Color(0.22, 0.74, 1.0, 0.9), false, 3.0)
			draw_rect(cell.grow(-5.0), Color(0.22, 0.74, 1.0, 0.12), true)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var cols := maxi(1, grid.x)
				var rows := maxi(1, grid.y)
				var col := clampi(int(mb.position.x / maxf(1.0, size.x) * cols), 0, cols - 1)
				var row := clampi(int(mb.position.y / maxf(1.0, size.y) * rows), 0, rows - 1)
				if on_selected.is_valid():
					on_selected.call(row * cols + col)
				accept_event()


var pack: VoxelContentPack
var creator = null

var _built := false
var _list_box: VBoxContainer
var _preview: VoxelPreviewStage
var _name_edit: LineEdit
var _id_spin: SpinBox
var _shape_select: OptionButton
var _color_picker: ColorPickerButton
var _slots_box: VBoxContainer
var _atlas_grid: AtlasGrid
var _atlas_info: Label
var _info_label: Label
var _validation_label: Label
var _message_label: Label
var _open_shape_button: Button
var _delete_button: Button
var _atlas_dialog: FileDialog

var _selected_id := ""
var _selected_slot := ""
var _updating := false
var _preview_initialized := false
var _preview_turns := 0
var _preview_flip := false
var _preview_rot_select: OptionButton
var _preview_flip_check: CheckBox


func setup(p_pack: VoxelContentPack, p_creator) -> void:
	pack = p_pack
	creator = p_creator
	if not _built:
		_build()
		_built = true
	_refresh_list()
	var ids := _sorted_ids()
	if _selected_id != "" and pack.voxel_defs.has(_selected_id):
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
	var ids: Array = pack.voxel_defs.keys()
	ids.sort_custom(func(a, b): return int(pack.voxel_defs[a].get("registry_id", 0)) < int(pack.voxel_defs[b].get("registry_id", 0)))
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

	var left := Ui.panel()
	left.custom_minimum_size.x = 260
	root.add_child(left)
	var left_box := Ui.vbox(8)
	left.add_child(left_box)
	left_box.add_child(Ui.section("VOXELS"))
	left_box.add_child(Ui.wrapped_muted("Chaque voxel lie une forme à une apparence : sprites d'atlas par slot + couleur de repli."))
	var list_scroll := Ui.scroll()
	list_scroll.custom_minimum_size.y = 330
	left_box.add_child(list_scroll)
	_list_box = Ui.vbox(4)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(_list_box)
	var actions := Ui.hbox(6)
	left_box.add_child(actions)
	var new_btn := Ui.button("Nouveau", true)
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
	var import_btn := Ui.button("Importer un atlas PNG…")
	import_btn.pressed.connect(_open_atlas_dialog)
	left_box.add_child(import_btn)
	var atlas_tip := Ui.muted("L'atlas est une grille %d×%d. Les PNG peuvent être retravaillés à l'extérieur puis réimportés." % [pack.atlas_grid.x, pack.atlas_grid.y])
	atlas_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_box.add_child(atlas_tip)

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
	var hint_top := Ui.label("APERÇU TEXTURÉ", "SectionLabel")
	hint_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_top.position = Vector2(14, 10)
	preview_wrap.add_child(hint_top)
	var hint := Ui.muted("Clic droit glisser : orbiter  ·  Molette : zoom")
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.position = Vector2(14, 34)
	preview_wrap.add_child(hint)

	var right := Ui.panel()
	right.custom_minimum_size.x = 350
	root.add_child(right)
	var right_scroll := Ui.scroll()
	right.add_child(right_scroll)
	var props := Ui.vbox(8)
	props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(props)
	props.add_child(Ui.section("DÉFINITION"))
	props.add_child(Ui.muted("Nom affiché"))
	_name_edit = Ui.line_edit("", "Nom du voxel")
	_name_edit.text_changed.connect(_on_name_changed)
	_name_edit.focus_exited.connect(_refresh_list)
	props.add_child(_name_edit)
	var id_row := Ui.hbox(6)
	var id_lbl := Ui.muted("ID registre")
	id_lbl.custom_minimum_size.x = 88
	id_row.add_child(id_lbl)
	_id_spin = Ui.spin(1, 4096, 1, 1, 0)
	_id_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_id_spin.value_changed.connect(_on_id_changed)
	id_row.add_child(_id_spin)
	props.add_child(id_row)
	var shape_row := Ui.hbox(6)
	var shape_lbl := Ui.muted("Forme")
	shape_lbl.custom_minimum_size.x = 88
	shape_row.add_child(shape_lbl)
	_shape_select = Ui.option([], "")
	_shape_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shape_select.item_selected.connect(_on_shape_selected)
	shape_row.add_child(_shape_select)
	props.add_child(shape_row)
	_open_shape_button = Ui.button("Ouvrir dans l'éditeur Forme")
	_open_shape_button.pressed.connect(func():
		if creator != null and creator.has_method("open_page"):
			creator.open_page("shape")
	)
	props.add_child(_open_shape_button)
	var color_row := Ui.hbox(6)
	var color_lbl := Ui.muted("Couleur")
	color_lbl.custom_minimum_size.x = 88
	color_row.add_child(color_lbl)
	_color_picker = Ui.color_editor(Color(0.7, 0.76, 0.86), _on_color_changed)
	color_row.add_child(_color_picker)
	props.add_child(color_row)
	props.add_child(Ui.section("APERÇU DE L'ORIENTATION"))
	var orient_row := Ui.hbox(6)
	var orient_lbl := Ui.muted("Rotation")
	orient_lbl.custom_minimum_size.x = 88
	orient_row.add_child(orient_lbl)
	_preview_rot_select = Ui.option([{"id": "0", "label": "0°"}, {"id": "1", "label": "90°"}, {"id": "2", "label": "180°"}, {"id": "3", "label": "270°"}], "0")
	_preview_rot_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_rot_select.item_selected.connect(func(i):
		_preview_turns = i
		_refresh_preview()
	)
	orient_row.add_child(_preview_rot_select)
	props.add_child(orient_row)
	_preview_flip_check = CheckBox.new()
	_preview_flip_check.text = "Renverser verticalement"
	_preview_flip_check.toggled.connect(func(pressed):
		_preview_flip = pressed
		_refresh_preview()
	)
	props.add_child(_preview_flip_check)
	props.add_child(Ui.muted("En jeu : R tourne le voxel à poser, F le renverse (escaliers, pentes, dalles)."))
	_info_label = Ui.muted("")
	props.add_child(_info_label)
	_validation_label = Ui.label("", "CalloutLabel")
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_validation_label)
	props.add_child(Ui.divider())
	props.add_child(Ui.section("SPRITES PAR SLOT"))
	var slots_scroll := ScrollContainer.new()
	slots_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	slots_scroll.custom_minimum_size.y = 104
	props.add_child(slots_scroll)
	_slots_box = Ui.vbox(3)
	_slots_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slots_scroll.add_child(_slots_box)
	var atlas_holder := CenterContainer.new()
	props.add_child(atlas_holder)
	_atlas_grid = AtlasGrid.new()
	_atlas_grid.custom_minimum_size = Vector2(220, 220)
	_atlas_grid.on_selected = _on_atlas_cell_selected
	atlas_holder.add_child(_atlas_grid)
	_atlas_info = Ui.muted("")
	props.add_child(_atlas_info)
	_message_label = Ui.muted("")
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	props.add_child(_message_label)

	_atlas_dialog = FileDialog.new()
	_atlas_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_atlas_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_atlas_dialog.filters = PackedStringArray(["*.png ; Image PNG"])
	_atlas_dialog.file_selected.connect(_on_atlas_file_selected)
	add_child(_atlas_dialog)


func _open_atlas_dialog() -> void:
	_atlas_dialog.popup_centered_ratio(0.7)


func _on_atlas_file_selected(path: String) -> void:
	if pack.import_atlas(path):
		_message_label.text = "Atlas importé : %s" % path.get_file()
		_message_label.add_theme_color_override("font_color", Color("#34D399"))
		_preview_initialized = false
		_refresh_all()
	else:
		_message_label.text = "Impossible de lire l'image."
		_message_label.add_theme_color_override("font_color", Color("#F87171"))


func _refresh_list() -> void:
	if _list_box == null:
		return
	Ui.clear(_list_box)
	for id in _sorted_ids():
		var def: Dictionary = pack.voxel_defs[id]
		var text := "%d · %s" % [int(def.get("registry_id", 0)), str(def.get("name", id))]
		var btn := Ui.list_button(text, str(id) == _selected_id, func(): _select(str(id), true))
		btn.tooltip_text = "id: %s · forme: %s" % [id, str(def.get("shape", ""))]
		_list_box.add_child(btn)


func _select(id: String, reset_camera: bool) -> void:
	if not pack.voxel_defs.has(id):
		return
	_selected_id = id
	_selected_slot = ""
	_preview_initialized = not reset_camera and _preview_initialized
	_refresh_list()
	_refresh_all()
	if reset_camera or not _preview_initialized:
		_preview.target = Vector3(0.5, 0.5, 0.5)
		_preview.distance = 3.4
		_preview.yaw = deg_to_rad(35.0)
		_preview.pitch = deg_to_rad(-24.0)
		_preview._update_camera()
		_preview_initialized = true


func _make_definition(def: Dictionary) -> VoxelDefinition:
	var definition := VoxelDefinition.new()
	definition.set_registry_id(maxi(1, int(def.get("registry_id", 1))))
	definition.set_display_name(str(def.get("name", "voxel")))
	definition.set_fallback_color(VoxelContentPack.color_of(def.get("fallback_color", [0.7, 0.76, 0.86, 1.0])))
	var shape: VoxelShape = pack.shape_resource(str(def.get("shape", "")))
	if shape == null:
		shape = VoxelShape.new()
		shape.make_box(1.0)
	definition.set_shape(shape)
	var sprites: Dictionary = {}
	var raw: Dictionary = def.get("slot_sprites", {})
	for slot in raw:
		sprites[str(slot)] = int(raw[slot])
	definition.set_slot_sprites(sprites)
	return definition


func _refresh_all() -> void:
	_updating = true
	var has_voxel := _selected_id != "" and pack.voxel_defs.has(_selected_id)
	var def: Dictionary = pack.voxel_defs.get(_selected_id, {}) if has_voxel else {}
	_name_edit.editable = has_voxel
	_id_spin.editable = has_voxel
	_shape_select.disabled = not has_voxel
	_open_shape_button.disabled = not has_voxel
	_color_picker.disabled = not has_voxel
	_delete_button.disabled = not has_voxel
	if has_voxel:
		_name_edit.text = str(def.get("name", _selected_id))
		_id_spin.set_value_no_signal(int(def.get("registry_id", 1)))
		_color_picker.color = VoxelContentPack.color_of(def.get("fallback_color", [0.7, 0.76, 0.86, 1.0]))
		_populate_shapes(str(def.get("shape", "")))
		if _selected_slot == "":
			var slots := _shape_slots()
			if not slots.is_empty():
				_selected_slot = str(slots[0])
		_atlas_grid.selected_index = int((def.get("slot_sprites", {}) as Dictionary).get(_selected_slot, 0))
		_atlas_grid.queue_redraw()
	else:
		_name_edit.text = ""
		Ui.clear_option(_shape_select)
		_shape_select.add_item("—")
	_updating = false
	_atlas_grid.texture = pack.atlas_texture
	_atlas_grid.grid = pack.atlas_grid
	_atlas_grid.queue_redraw()
	_atlas_info.text = "Atlas %d×%d · %d sprites" % [pack.atlas_grid.x, pack.atlas_grid.y, pack.atlas_grid.x * pack.atlas_grid.y]
	_rebuild_slots()
	_update_info_and_validation()
	_refresh_preview()


func _populate_shapes(selected: String) -> void:
	Ui.clear_option(_shape_select)
	var ids: Array = pack.shape_defs.keys()
	ids.sort()
	for id in ids:
		_shape_select.add_item(str(pack.shape_defs[id].get("name", id)), _shape_select.item_count)
		_shape_select.set_item_metadata(_shape_select.item_count - 1, str(id))
	VoxelCreatorUi.option_select(_shape_select, selected)


func _shape_slots() -> Array:
	if _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return []
	var shape: VoxelShape = pack.shape_resource(str(pack.voxel_defs[_selected_id].get("shape", "")))
	if shape == null:
		return []
	var result: Array = []
	for slot in shape.get_slots():
		result.append(str(slot))
	return result


func _rebuild_slots() -> void:
	Ui.clear(_slots_box)
	if _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return
	var def: Dictionary = pack.voxel_defs[_selected_id]
	if not def.has("slot_sprites"):
		def["slot_sprites"] = {}
	var sprites: Dictionary = def["slot_sprites"]
	for slot in _shape_slots():
		if not sprites.has(slot):
			sprites[slot] = 0
		var text := "%s   →   sprite %d" % [slot, int(sprites[slot])]
		var btn := Ui.list_button(text, slot == _selected_slot, func():
			_selected_slot = slot
			_atlas_grid.selected_index = int(sprites.get(slot, 0))
			_atlas_grid.queue_redraw()
			_rebuild_slots()
		)
		_slots_box.add_child(btn)


func _on_atlas_cell_selected(index: int) -> void:
	if _updating or _selected_id == "" or not pack.voxel_defs.has(_selected_id) or _selected_slot == "":
		return
	if not pack.voxel_defs[_selected_id].has("slot_sprites"):
		pack.voxel_defs[_selected_id]["slot_sprites"] = {}
	pack.voxel_defs[_selected_id]["slot_sprites"][_selected_slot] = index
	_atlas_grid.selected_index = index
	_atlas_grid.queue_redraw()
	_message_label.text = "Slot « %s » → sprite %d." % [_selected_slot, index]
	_message_label.add_theme_color_override("font_color", Color("#34D399"))
	_commit(false)


func _on_name_changed(text: String) -> void:
	if _updating or _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return
	pack.voxel_defs[_selected_id]["name"] = text.strip_edges()
	if creator != null:
		creator.notify_changed("")


func _on_id_changed(value: float) -> void:
	if _updating or _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return
	pack.voxel_defs[_selected_id]["registry_id"] = int(value)
	_commit(false, true)
	_refresh_list()


func _on_shape_selected(index: int) -> void:
	if _updating or _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return
	var shape_id := str(_shape_select.get_item_metadata(index))
	pack.voxel_defs[_selected_id]["shape"] = shape_id
	var shape: VoxelShape = pack.shape_resource(shape_id)
	var old_sprites: Dictionary = pack.voxel_defs[_selected_id].get("slot_sprites", {})
	var new_sprites: Dictionary = {}
	if shape != null:
		for slot in shape.get_slots():
			new_sprites[str(slot)] = int(old_sprites.get(str(slot), 0))
	pack.voxel_defs[_selected_id]["slot_sprites"] = new_sprites
	_selected_slot = ""
	_commit(true)


func _on_color_changed(color: Color) -> void:
	if _updating or _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return
	pack.voxel_defs[_selected_id]["fallback_color"] = VoxelContentPack.acolor(color)
	_commit(false)


func _commit(reset_slot: bool = false, refresh_list: bool = false) -> void:
	if _selected_id == "":
		return
	if reset_slot:
		_selected_slot = ""
	pack.invalidate()
	if creator != null:
		creator.notify_changed("")
	_refresh_all()
	if refresh_list:
		_refresh_list()


func _refresh_preview() -> void:
	if _preview == null:
		return
	_preview.clear_content()
	if _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return
	var definition := _make_definition(pack.voxel_defs[_selected_id])
	var registry := VoxelRegistry.new()
	registry.set_atlas_texture(pack.atlas_texture)
	registry.set_atlas_grid(pack.atlas_grid)
	var orientation: int = (_preview_turns & 3) | (4 if _preview_flip else 0)
	var mesh: ArrayMesh = registry.build_definition_mesh(definition, orientation)
	if mesh != null and mesh.get_surface_count() > 0:
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		_preview.get_content_root().add_child(instance)


func _update_info_and_validation() -> void:
	if _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		_info_label.text = "Aucun voxel."
		_validation_label.text = ""
		return
	var def: Dictionary = pack.voxel_defs[_selected_id]
	var shape_id := str(def.get("shape", ""))
	var shape: VoxelShape = pack.shape_resource(shape_id)
	var errors: Array = []
	if shape == null:
		errors.append("forme « %s » introuvable" % shape_id)
	else:
		var shape_errors: Array = shape.validate()
		if not shape_errors.is_empty():
			errors.append("forme invalide (%s)" % shape_errors[0])
		for slot in shape.get_slots():
			if not (def.get("slot_sprites", {}) as Dictionary).has(str(slot)):
				errors.append("sprite manquant pour le slot %s" % slot)
		if not shape.validate().is_empty():
			errors.append("forme en erreur")
	var rid := int(def.get("registry_id", 0))
	for other_id in pack.voxel_defs:
		if other_id != _selected_id and int(pack.voxel_defs[other_id].get("registry_id", 0)) == rid:
			errors.append("ID registre %d déjà utilisé par %s" % [rid, other_id])
	if shape != null:
		var info: Dictionary = shape.get_mesh_info()
		_info_label.text = "Forme : %s · %d faces · cube plein : %s · volume %.2f" % [
			shape_id, int(info.get("polygons", 0)), "oui" if bool(info.get("is_full_cube", false)) else "non", float(info.get("material_volume", 0.0))]
		for slot in shape.get_slots():
			if not (def.get("slot_sprites", {}) as Dictionary).has(str(slot)):
				pass
	if errors.is_empty():
		_validation_label.text = "Voxel valide. Utilisé par le monde avec l'ID %d." % rid
		_validation_label.add_theme_color_override("font_color", Color("#34D399"))
	else:
		_validation_label.text = "%d erreur(s) : %s" % [errors.size(), " · ".join(errors.slice(0, 2))]
		_validation_label.add_theme_color_override("font_color", Color("#F87171"))


func _on_new() -> void:
	var shape_id := ""
	var shape_ids: Array = pack.shape_defs.keys()
	shape_ids.sort()
	if not shape_ids.is_empty():
		shape_id = str(shape_ids[0])
	var id := VoxelContentPack.next_id("voxel", pack.voxel_defs)
	var shape: VoxelShape = pack.shape_resource(shape_id)
	var sprites: Dictionary = {}
	if shape != null:
		for slot in shape.get_slots():
			sprites[str(slot)] = 0
	var def := {
		"id": id,
		"name": "Voxel %d" % (pack.voxel_defs.size() + 1),
		"registry_id": pack.next_voxel_registry_id(),
		"shape": shape_id,
		"slot_sprites": sprites,
		"fallback_color": VoxelContentPack.acolor(Color(0.72, 0.78, 0.88, 1.0)),
	}
	pack.voxel_defs[id] = def
	pack.invalidate()
	_selected_id = id
	_selected_slot = ""
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Nouveau voxel « %s » (ID %d)." % [def["name"], def["registry_id"]])


func _on_duplicate() -> void:
	if _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return
	var source: Dictionary = pack.voxel_defs[_selected_id]
	var id := VoxelContentPack.next_id(str(_selected_id), pack.voxel_defs)
	var copy: Dictionary = source.duplicate(true)
	copy["id"] = id
	copy["name"] = str(source.get("name", _selected_id)) + " copie"
	copy["registry_id"] = pack.next_voxel_registry_id()
	pack.voxel_defs[id] = copy
	pack.invalidate()
	_selected_slot = ""
	_refresh_list()
	_select(id, true)
	if creator != null:
		creator.notify_changed("Voxel dupliqué.")


func _on_delete() -> void:
	if _selected_id == "" or not pack.voxel_defs.has(_selected_id):
		return
	pack.voxel_defs.erase(_selected_id)
	pack.invalidate()
	_selected_id = ""
	_selected_slot = ""
	_refresh_list()
	var ids := _sorted_ids()
	if not ids.is_empty():
		_select(str(ids[0]), true)
	else:
		_refresh_all()
	if creator != null:
		creator.notify_changed("Voxel supprimé.")
