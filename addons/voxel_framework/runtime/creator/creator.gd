class_name VoxelCreator
extends Control
## Full-screen in-game content creator. Five pages: Shape, Voxel, Part, Model, Animation.
## Edits a VoxelContentPack (data only), saves it and asks the game to reload the world.

signal pack_saved(pack: VoxelContentPack)
signal closed()
signal dirty_changed(is_dirty: bool)

const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")
const ThemeBuilder = preload("res://addons/voxel_framework/runtime/theme.gd")
const PAGE_SCRIPTS := [
	{"id": "shape", "title": "Forme", "script": preload("res://addons/voxel_framework/runtime/creator/shape_page.gd")},
	{"id": "voxel", "title": "Voxel", "script": preload("res://addons/voxel_framework/runtime/creator/voxel_page.gd")},
	{"id": "part", "title": "Partie", "script": preload("res://addons/voxel_framework/runtime/creator/part_page.gd")},
	{"id": "model", "title": "Modèle", "script": preload("res://addons/voxel_framework/runtime/creator/model_page.gd")},
	{"id": "animation", "title": "Animation", "script": preload("res://addons/voxel_framework/runtime/creator/animation_page.gd")},
]

var pack: VoxelContentPack
var current_page_id := ""
var dirty := false
var _pages: Dictionary = {}
var _page_host: Control
var _tabs: Dictionary = {}
var _status_label: Label
var _message_label: Label
var _save_button: Button
var _subtitle: Label
var _validation_errors: Array = []
var _embedded := false
var _shell_root: VBoxContainer
var _background: ColorRect
var _title_label: Label
var _close_button: Button
var _last_emitted_dirty := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = ThemeBuilder.build()
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_shell()


func setup(p_pack: VoxelContentPack, embedded: bool = false, top_inset: float = 58.0) -> void:
	pack = p_pack
	_embedded = embedded
	if _page_host == null:
		_build_shell()
	if _shell_root != null:
		_shell_root.offset_top = top_inset if embedded else 0.0
	if _title_label != null:
		_title_label.text = "Éditeur de contenu" if embedded else "Voxel Creator"
	if _close_button != null:
		_close_button.visible = not embedded
	if _background != null:
		_background.color = Color("#070D18") if embedded else Color("#070D18F7")
	_build_pages()
	_subtitle.text = "%s · v%s · IDs stables JSON + PNG (data-only)" % [str(pack.manifest.get("name", "Pack")), str(pack.manifest.get("version", "1.0.0"))]
	dirty = false
	var target := current_page_id if _pages.has(current_page_id) else "shape"
	open_page(target)
	_refresh_validation()
	_emit_dirty_changed()


func _emit_dirty_changed() -> void:
	if dirty != _last_emitted_dirty:
		_last_emitted_dirty = dirty
		dirty_changed.emit(dirty)


func _build_shell() -> void:
	if _page_host != null:
		return
	_background = ColorRect.new()
	_background.color = Color("#070D18F7")
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_background)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	_shell_root = root

	var top := PanelContainer.new()
	top.theme_type_variation = "PageBar"
	top.custom_minimum_size.y = 58
	root.add_child(top)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	top.add_child(margin)
	var row := Ui.hbox(10)
	margin.add_child(row)
	var title_box := Ui.vbox(0)
	_title_label = Ui.title("Voxel Creator")
	title_box.add_child(_title_label)
	_subtitle = Ui.muted("Pack")
	title_box.add_child(_subtitle)
	row.add_child(title_box)
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 18
	row.add_child(spacer)
	var group := ButtonGroup.new()
	for entry in PAGE_SCRIPTS:
		var tab := Button.new()
		tab.text = str(entry["title"])
		tab.theme_type_variation = "TabButton"
		tab.toggle_mode = true
		tab.button_group = group
		tab.focus_mode = Control.FOCUS_NONE
		tab.custom_minimum_size.y = 34
		var page_id := str(entry["id"])
		tab.pressed.connect(func(): open_page(page_id))
		row.add_child(tab)
		_tabs[page_id] = tab
	var expand := Control.new()
	expand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(expand)
	_message_label = Ui.muted("")
	_message_label.custom_minimum_size.x = 0
	_message_label.clip_text = true
	_message_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_message_label)
	_status_label = Ui.label("Prêt", "CalloutLabel")
	_status_label.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_status_label)
	_save_button = Ui.button("Enregistrer", true)
	_save_button.pressed.connect(save_pack)
	row.add_child(_save_button)
	_close_button = Ui.button("Fermer (F7)", false, false, true)
	_close_button.pressed.connect(close_creator)
	row.add_child(_close_button)

	_page_host = Control.new()
	_page_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(_page_host)


func _build_pages() -> void:
	if not _pages.is_empty():
		return
	for entry in PAGE_SCRIPTS:
		var page: Control = (entry["script"] as Script).new()
		page.name = "Page_" + str(entry["id"])
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		page.visible = false
		_page_host.add_child(page)
		_pages[str(entry["id"])] = page


func get_page(page_id: String) -> Control:
	return _pages.get(page_id)


func open_page(page_id: String) -> void:
	if pack == null or not _pages.has(page_id):
		return
	current_page_id = page_id
	for id in _pages:
		(_pages[id] as Control).visible = id == page_id
	if _tabs.has(page_id):
		(_tabs[page_id] as Button).button_pressed = true
	var page: Control = _pages[page_id]
	if page.has_method("setup"):
		page.setup(pack, self)
	if page.has_method("on_shown"):
		page.on_shown()


func open_creator(p_pack: VoxelContentPack = null) -> void:
	if p_pack != null:
		pack = p_pack
	setup(pack)
	visible = true


func close_creator() -> void:
	if dirty:
		save_pack()
	visible = false
	emit_signal("closed")


func notify_changed(message: String = "", mark_dirty: bool = true) -> void:
	if message != "":
		_message_label.text = message
	if mark_dirty:
		dirty = true
	_refresh_validation()
	_emit_dirty_changed()


func _refresh_validation() -> void:
	if pack == null or _status_label == null:
		return
	_validation_errors = pack.validate()
	dirty = dirty or not _validation_errors.is_empty()
	if _validation_errors.is_empty():
		_status_label.text = "✓ Pack valide"
		_status_label.add_theme_color_override("font_color", Color("#34D399"))
		_status_label.tooltip_text = "Aucune erreur de validation."
	else:
		_status_label.text = "⚠ %d erreur(s)" % _validation_errors.size()
		_status_label.add_theme_color_override("font_color", Color("#F87171"))
		_status_label.tooltip_text = "\n".join(_validation_errors.slice(0, 12))
	_save_button.text = "Enregistrer *" if dirty else "Enregistrer"


func save_pack() -> bool:
	if pack == null:
		return false
	var errors := pack.validate()
	pack.save()
	dirty = false
	_validation_errors = errors
	_message_label.text = "Pack enregistré · %d erreur(s) de validation" % errors.size()
	_save_button.text = "Enregistrer"
	_refresh_validation()
	_emit_dirty_changed()
	emit_signal("pack_saved", pack)
	return true
