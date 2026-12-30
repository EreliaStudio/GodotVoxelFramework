class_name VoxelCreatorSchemaPage
extends VoxelCreatorPage
## Declarative CRUD content page driven by a schema dictionary. It creates the standard
## list / preview / inspector UI for a custom content type and edits its JSON definitions.
##
## Descriptor config (`VoxelCreator.register_page({..., "script": VoxelCreatorSchemaPage,
## "config": { ... }})`):
##   content: Dictionary        content type spec auto-registered on the pack (see
##                              VoxelContentPack.register_content_type) OR
##   content_type: String       id of an already registered content type (built-in or custom)
##   fields: Array[Dictionary]  field descriptors (see below)
##   hint, plural, label, default_name, id_prefix, duplicate_suffix, hide_name, new_defaults
##   preview: Callable(page, id, data) -> Control   optional center preview
##
## Field descriptor: {key, type, label, default, section?, hint?, ...}
## Types: string, text, int, float, bool, color, vec3, option (choices), content_ref (content).

signal selection_changed(id: String)
signal data_changed(id: String, data: Dictionary)

var content_type := ""
var _content_cfg: Dictionary = {}
var _fields: Array = []
var _config_resolved := false
var _selected_id := ""

var _list_box: VBoxContainer
var _fields_box: VBoxContainer
var _preview_host: Control
var _center_panel: PanelContainer
var _right_panel: PanelContainer
var _id_label: Label
var _validation_label: Label
var _message_label: Label
var _delete_button: Button
var _duplicate_button: Button
var _field_nodes: Dictionary = {}
var _updating := false


func configure(config: Dictionary) -> void:
	super.configure(config)
	_config_resolved = false


func prepare_pack(p_pack: VoxelContentPack) -> void:
	_resolve_config()
	if p_pack == null:
		return
	if content_type == "":
		content_type = page_id if page_id != "" else "custom"
	if not _content_cfg.is_empty() and not p_pack.has_content_type(content_type):
		var spec: Dictionary = _content_cfg.duplicate(true)
		spec["id"] = content_type
		p_pack.register_content_type(spec)


func get_selected_id() -> String:
	return _selected_id


func _resolve_config() -> void:
	if _config_resolved:
		return
	_config_resolved = true
	var raw_content = page_config.get("content", {})
	_content_cfg = raw_content if raw_content is Dictionary else {}
	content_type = str(page_config.get("content_type", _content_cfg.get("id", page_id))).strip_edges()
	if content_type == "":
		content_type = "custom"
	_fields = []
	var auto_name := not bool(page_config.get("hide_name", false))
	for field_variant in page_config.get("fields", []):
		if not (field_variant is Dictionary):
			continue
		var field: Dictionary = (field_variant as Dictionary).duplicate(true)
		if not field.has("key") or str(field["key"]).strip_edges() == "":
			continue
		if not field.has("type"):
			field["type"] = "string"
		if str(field["key"]) == "name":
			auto_name = false
		_fields.append(field)
	if auto_name:
		_fields.push_front({"key": "name", "type": "string", "label": str(page_config.get("name_label", "Nom"))})


func _type_label() -> String:
	if pack != null:
		var schema := pack.get_content_type_schema(content_type)
		if not schema.is_empty():
			return str(schema.get("label", content_type))
	return str(page_config.get("label", content_type.capitalize()))


func _type_plural() -> String:
	if pack != null:
		var schema := pack.get_content_type_schema(content_type)
		if not schema.is_empty():
			return str(schema.get("plural", _type_label() + "s"))
	return str(page_config.get("plural", _type_label() + "s"))


func _build_page() -> void:
	_resolve_config()
	var layout := make_standard_layout(
		int(page_config.get("left_width", 248)),
		int(page_config.get("right_width", 360)))
	_center_panel = layout["center_panel"]
	_right_panel = layout["right_panel"]
	var left: VBoxContainer = layout["left"]
	var right: VBoxContainer = layout["right"]

	# ---- Left: entry list + CRUD actions -------------------------------------
	left.add_child(Ui.section(_type_plural().to_upper()))
	var hint_text := str(page_config.get("hint", "Définitions JSON du pack pour ce type de contenu custom."))
	var hint := Ui.wrapped_muted(hint_text)
	left.add_child(hint)
	var list_scroll := Ui.scroll()
	list_scroll.custom_minimum_size.y = 320
	left.add_child(list_scroll)
	_list_box = Ui.vbox(4)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(_list_box)
	var actions := Ui.hbox(6)
	left.add_child(actions)
	var new_btn := Ui.button(str(page_config.get("new_label", "Nouveau")), true)
	new_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_btn.pressed.connect(_on_new)
	actions.add_child(new_btn)
	_duplicate_button = Ui.button(str(page_config.get("duplicate_label", "Dupliquer")))
	_duplicate_button.pressed.connect(_on_duplicate)
	actions.add_child(_duplicate_button)
	_delete_button = Ui.button(str(page_config.get("delete_label", "Suppr.")), false, true)
	_delete_button.pressed.connect(_on_delete)
	actions.add_child(_delete_button)
	left.add_child(Ui.divider())
	_message_label = Ui.wrapped_muted("")
	left.add_child(_message_label)

	# ---- Center: optional preview --------------------------------------------
	var preview_callable: Callable = page_config.get("preview", Callable())
	if preview_callable.is_valid():
		var preview_wrap := Control.new()
		preview_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preview_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
		preview_wrap.clip_contents = true
		_center_panel.add_child(preview_wrap)
		var preview_title := Ui.label("APERÇU", "SectionLabel")
		preview_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview_title.position = Vector2(14, 10)
		preview_wrap.add_child(preview_title)
		_preview_host = Control.new()
		_preview_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_preview_host.offset_top = 34.0
		preview_wrap.add_child(_preview_host)
	else:
		_center_panel.visible = false
		_right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# ---- Right: inspector form ------------------------------------------------
	right.add_child(Ui.section("PROPRIÉTÉS"))
	_id_label = Ui.wrapped_muted("Aucune entrée sélectionnée.")
	right.add_child(_id_label)
	_validation_label = Ui.label("", "CalloutLabel")
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_validation_label)
	right.add_child(Ui.divider())
	_fields_box = Ui.vbox(9)
	_fields_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_fields_box)
	_build_fields()


func _build_fields() -> void:
	var last_section := ""
	for field_variant in _fields:
		var field: Dictionary = field_variant
		var section := str(field.get("section", ""))
		if section != "" and section != last_section:
			last_section = section
			_fields_box.add_child(Ui.section(section.to_upper()))
		var key := str(field["key"])
		var field_type := str(field.get("type", "string"))
		var wrapper := Ui.vbox(3)
		wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_fields_box.add_child(wrapper)
		var entry := {"field": field, "type": field_type, "wrapper": wrapper, "node": null}
		if field_type == "bool":
			var check := CheckBox.new()
			check.text = str(field.get("label", key))
			check.focus_mode = Control.FOCUS_NONE
			check.toggled.connect(func(value): _on_control_changed(key, value))
			wrapper.add_child(check)
			entry["node"] = check
		else:
			wrapper.add_child(Ui.muted(str(field.get("label", key))))
			var control := _build_field_control(key, field, entry)
			entry["node"] = control
			wrapper.add_child(control)
		if field.has("hint"):
			wrapper.add_child(Ui.wrapped_muted(str(field["hint"])))
		_field_nodes[key] = entry


func _build_field_control(key: String, field: Dictionary, entry: Dictionary) -> Control:
	var field_type := str(field.get("type", "string"))
	match field_type:
		"text":
			var text_edit := TextEdit.new()
			text_edit.custom_minimum_size = Vector2(0, 92)
			text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			text_edit.text_changed.connect(func(): _on_control_changed(key, text_edit.text))
			return text_edit
		"int":
			var spin := Ui.spin(
				float(field.get("min", -1000000.0)),
				float(field.get("max", 1000000.0)),
				float(field.get("step", 1.0)),
				0.0, 0)
			spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spin.value_changed.connect(func(value): _on_control_changed(key, int(round(value))))
			return spin
		"float":
			var step := float(field.get("step", 0.1))
			var decimals := int(field.get("decimals", 2 if step < 1.0 else 1))
			var spin := Ui.spin(
				float(field.get("min", -1000000.0)),
				float(field.get("max", 1000000.0)),
				step,
				0.0, decimals)
			spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if field.has("prefix"):
				spin.prefix = str(field["prefix"])
			if field.has("suffix"):
				spin.suffix = str(field["suffix"])
			spin.value_changed.connect(func(value): _on_control_changed(key, float(value)))
			return spin
		"color":
			var picker := ColorPickerButton.new()
			picker.edit_alpha = bool(field.get("alpha", false))
			picker.custom_minimum_size = Vector2(80, 30)
			picker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			picker.color_changed.connect(func(value): _on_control_changed(key, VoxelContentPack.acolor(value)))
			return picker
		"vec3":
			var row := Ui.hbox(4)
			var spins: Array = []
			var minimum := float(field.get("min", -100.0))
			var maximum := float(field.get("max", 100.0))
			var step := float(field.get("step", 0.1))
			var decimals := int(field.get("decimals", 2 if step < 1.0 else 0))
			for axis in 3:
				var spin := Ui.spin(minimum, maximum, step, 0.0, decimals)
				spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				spin.prefix = ["X", "Y", "Z"][axis]
				spin.value_changed.connect(func(_value): _on_control_changed(key, [spins[0].value, spins[1].value, spins[2].value]))
				row.add_child(spin)
				spins.append(spin)
			entry["spins"] = spins
			return row
		"option":
			var option := OptionButton.new()
			option.focus_mode = Control.FOCUS_NONE
			option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			for choice_variant in field.get("choices", []):
				if choice_variant is Dictionary:
					_add_option(option, str(choice_variant.get("id", "")), str(choice_variant.get("label", choice_variant.get("id", ""))))
				else:
					_add_option(option, str(choice_variant), str(choice_variant))
			option.item_selected.connect(func(_index): _on_control_changed(key, VoxelCreatorUi.option_value(option)))
			return option
		"content_ref":
			var option := OptionButton.new()
			option.focus_mode = Control.FOCUS_NONE
			option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			option.item_selected.connect(func(_index): _on_control_changed(key, VoxelCreatorUi.option_value(option)))
			return option
		_:
			var line := Ui.line_edit("", str(field.get("placeholder", "")))
			line.text_changed.connect(func(value): _on_control_changed(key, value))
			if key == "name":
				line.focus_exited.connect(_refresh_list)
			return line


static func _add_option(option: OptionButton, id: String, label: String) -> void:
	option.add_item(label)
	option.set_item_metadata(option.item_count - 1, id)


func _refresh_content_ref_options(entry: Dictionary) -> void:
	var option: OptionButton = entry["node"]
	var field: Dictionary = entry["field"]
	var target_type := str(field.get("content", "voxel"))
	VoxelCreatorUi.clear_option(option)
	_add_option(option, "", str(field.get("empty_label", "(aucun)")))
	if pack == null:
		return
	var defs := pack.get_content_defs(target_type)
	var ids: Array = defs.keys()
	ids.sort()
	for id_variant in ids:
		var id := str(id_variant)
		var def: Dictionary = defs[id] if defs[id] is Dictionary else {}
		var label := str(def.get("name", id))
		_add_option(option, id, "%s (%s)" % [label, id] if label != id else id)


func _default_for_field(field: Dictionary) -> Variant:
	var field_type := str(field.get("type", "string"))
	var has_default := field.has("default")
	match field_type:
		"int":
			return int(field.get("default", 0)) if has_default else 0
		"float":
			return float(field.get("default", 0.0)) if has_default else 0.0
		"bool":
			return bool(field.get("default", false)) if has_default else false
		"color":
			return VoxelContentPack.acolor(VoxelContentPack.color_of(field.get("default", [0.65, 0.72, 0.82, 1.0])))
		"vec3":
			return VoxelContentPack.a3(field.get("default", [0, 0, 0]))
		"option":
			if has_default:
				return str(field["default"])
			var choices: Array = field.get("choices", [])
			if choices.is_empty():
				return ""
			var first = choices[0]
			return str(first.get("id", "")) if first is Dictionary else str(first)
		"content_ref":
			return str(field.get("default", "")) if has_default else ""
		"text":
			return str(field.get("default", "")) if has_default else ""
		_:
			return str(field.get("default", "")) if has_default else ""


func _write_control(entry: Dictionary, value: Variant) -> void:
	var field_type := str(entry.get("type", "string"))
	match field_type:
		"text":
			(entry["node"] as TextEdit).text = str(value)
		"int", "float":
			(entry["node"] as SpinBox).set_value_no_signal(float(value))
		"bool":
			(entry["node"] as CheckBox).set_pressed_no_signal(bool(value))
		"color":
			(entry["node"] as ColorPickerButton).color = VoxelContentPack.color_of(value)
		"vec3":
			var vec := VoxelContentPack.v3(value)
			var spins: Array = entry["spins"]
			for axis in 3:
				(spins[axis] as SpinBox).set_value_no_signal(vec[axis])
		"option":
			var option: OptionButton = entry["node"]
			VoxelCreatorUi.option_select(option, str(value))
		"content_ref":
			_refresh_content_ref_options(entry)
			var option: OptionButton = entry["node"]
			var wanted := str(value)
			VoxelCreatorUi.option_select(option, wanted)
			if wanted != "" and VoxelCreatorUi.option_value(option) != wanted:
				# Keep stale references visible so the user can fix them.
				_add_option(option, wanted, "%s (introuvable)" % wanted)
				VoxelCreatorUi.option_select(option, wanted)
		_:
			(entry["node"] as LineEdit).text = str(value)


func _set_control_enabled(entry: Dictionary, enabled: bool) -> void:
	var field_type := str(entry.get("type", "string"))
	match field_type:
		"text":
			(entry["node"] as TextEdit).editable = enabled
		"int", "float":
			(entry["node"] as SpinBox).editable = enabled
		"bool":
			(entry["node"] as CheckBox).disabled = not enabled
		"color":
			(entry["node"] as ColorPickerButton).disabled = not enabled
		"vec3":
			for spin in entry["spins"]:
				(spin as SpinBox).editable = enabled
		"option", "content_ref":
			(entry["node"] as OptionButton).disabled = not enabled
		_:
			(entry["node"] as LineEdit).editable = enabled


func _coerce_value(entry: Dictionary, value: Variant) -> Variant:
	match str(entry.get("type", "string")):
		"int":
			return int(round(float(value)))
		"float":
			return float(value)
		"bool":
			return bool(value)
		"color":
			if value is Color:
				return VoxelContentPack.acolor(value)
			return VoxelContentPack.acolor(VoxelContentPack.color_of(value))
		"vec3":
			return VoxelContentPack.a3(value)
		_:
			return str(value)


func _on_control_changed(key: String, value: Variant) -> void:
	if _updating:
		return
	_store_field_value(key, value, false)


## Programmatic field edit (also used by tests/scripts): updates the selected definition.
func set_field_value(key: String, value: Variant) -> bool:
	var entry: Dictionary = _field_nodes.get(key, {})
	if entry.is_empty():
		return false
	return _store_field_value(key, value, true)


func _store_field_value(key: String, value: Variant, sync_control: bool) -> bool:
	if pack == null or _selected_id == "" or not pack.has_content_type(content_type):
		return false
	var defs := pack.get_content_defs(content_type)
	if not defs.has(_selected_id) or not (defs[_selected_id] is Dictionary):
		return false
	var entry: Dictionary = _field_nodes.get(key, {})
	if entry.is_empty():
		return false
	var coerced = _coerce_value(entry, value)
	(defs[_selected_id] as Dictionary)[key] = coerced
	pack.invalidate()
	notify_changed("", true)
	if sync_control:
		_updating = true
		_write_control(entry, coerced)
		_updating = false
		if key == "name":
			_refresh_list()
	_refresh_validation()
	refresh_preview()
	data_changed.emit(_selected_id, defs[_selected_id])
	return true


func _build_new_defaults() -> Dictionary:
	var defaults: Dictionary = page_config.get("new_defaults", {}).duplicate(true)
	for field_variant in _fields:
		var field: Dictionary = field_variant
		var key := str(field["key"])
		if not defaults.has(key):
			defaults[key] = _default_for_field(field)
	if not defaults.has("name") or str(defaults["name"]).strip_edges() == "":
		defaults["name"] = str(page_config.get("default_name", "Nouveau %s" % _type_label().to_lower()))
	return defaults


func _first_id() -> String:
	if pack == null:
		return ""
	var ids: Array = pack.get_content_defs(content_type).keys()
	ids.sort()
	return str(ids[0]) if not ids.is_empty() else ""


func refresh() -> void:
	if not is_built or pack == null:
		return
	_refresh_list()
	var defs := pack.get_content_defs(content_type)
	if _selected_id == "" or not defs.has(_selected_id):
		_selected_id = _first_id()
	_refresh_props()


func _refresh_list() -> void:
	if _list_box == null:
		return
	Ui.clear(_list_box)
	if pack == null:
		return
	var defs := pack.get_content_defs(content_type)
	var ids: Array = defs.keys()
	ids.sort()
	for id_variant in ids:
		var id := str(id_variant)
		var def: Dictionary = defs[id] if defs[id] is Dictionary else {}
		var text := str(def.get("name", id)).strip_edges()
		if text == "":
			text = id
		var button := Ui.list_button(text, id == _selected_id, func(): select_entry(id))
		button.tooltip_text = id
		_list_box.add_child(button)


func _refresh_props() -> void:
	var defs := pack.get_content_defs(content_type) if pack != null else {}
	var has_selection := _selected_id != "" and defs.has(_selected_id) and defs[_selected_id] is Dictionary
	var def: Dictionary = defs.get(_selected_id, {}) if has_selection else {}
	_updating = true
	_id_label.text = ("ID : %s" % _selected_id) if has_selection else "Aucune entrée sélectionnée."
	if _delete_button != null:
		_delete_button.disabled = not has_selection
	if _duplicate_button != null:
		_duplicate_button.disabled = not has_selection
	for key in _field_nodes:
		var entry: Dictionary = _field_nodes[key]
		var value: Variant = def[key] if (has_selection and def.has(key)) else _default_for_field(entry["field"])
		_write_control(entry, value)
		_set_control_enabled(entry, has_selection)
	_updating = false
	_refresh_validation()
	refresh_preview()


func _refresh_validation() -> void:
	if _validation_label == null:
		return
	if pack == null or _selected_id == "" or not pack.has_content_type(content_type):
		_validation_label.text = ""
		return
	var errors: Array = pack.validate_content_entry(content_type, _selected_id)
	if errors.is_empty():
		_validation_label.text = "✓ Valide"
		_validation_label.add_theme_color_override("font_color", Color("#34D399"))
		_validation_label.tooltip_text = ""
	else:
		_validation_label.text = "⚠ %d erreur(s)\n%s" % [errors.size(), "\n".join(errors.slice(0, 6))]
		_validation_label.add_theme_color_override("font_color", Color("#F87171"))
		_validation_label.tooltip_text = "\n".join(errors)


func refresh_preview() -> void:
	if _preview_host == null:
		return
	Ui.clear(_preview_host)
	var preview: Callable = page_config.get("preview", Callable())
	if not preview.is_valid() or pack == null or _selected_id == "":
		return
	var defs := pack.get_content_defs(content_type)
	if not defs.has(_selected_id):
		return
	var node = preview.call(self, _selected_id, defs[_selected_id])
	if node is Control:
		var control: Control = node
		control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_preview_host.add_child(control)


## Selects an entry by id (emits selection_changed).
func select_entry(id: String) -> void:
	if pack == null or not pack.has_content(content_type, id):
		return
	var changed := _selected_id != id
	_selected_id = id
	_refresh_list()
	_refresh_props()
	if changed:
		selection_changed.emit(id)


func _on_new() -> void:
	prepare_pack(pack)
	if pack == null or content_type == "" or not pack.has_content_type(content_type):
		_message_label.text = "Type de contenu non enregistré sur le pack."
		return
	var defaults := _build_new_defaults()
	var prefix := str(page_config.get("id_prefix", content_type))
	var new_id := pack.create_content(content_type, prefix, defaults)
	if new_id == "":
		return
	_selected_id = new_id
	_message_label.text = "%s « %s » créé." % [_type_label(), str(defaults.get("name", new_id))]
	notify_changed(_message_label.text)
	refresh()
	selection_changed.emit(new_id)


func _on_duplicate() -> void:
	if pack == null or _selected_id == "" or not pack.has_content(content_type, _selected_id):
		return
	var suffix := str(page_config.get("duplicate_suffix", "copie"))
	var new_id := pack.duplicate_content(content_type, _selected_id, suffix)
	if new_id == "":
		return
	_selected_id = new_id
	_message_label.text = "%s dupliqué." % _type_label()
	notify_changed(_message_label.text)
	refresh()
	selection_changed.emit(new_id)


func _on_delete() -> void:
	if pack == null or _selected_id == "" or not pack.delete_content(content_type, _selected_id):
		return
	_message_label.text = "%s supprimé." % _type_label()
	notify_changed(_message_label.text)
	_selected_id = _first_id()
	refresh()
	selection_changed.emit(_selected_id)
