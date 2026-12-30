class_name VoxelVisualPreview
extends Control
## Preview pane used by the generic `entity` / `effect` creator pages: renders the selected
## visual definition in a `VoxelPreviewStage` so games can see models/animations/effects
## while editing them in Voxel Studio.

var preview_kind: String = "entity"
var snapshot: Dictionary = {}
var definition: Dictionary = {}
var preview_id: String = ""
var stage: VoxelPreviewStage
var info_label: Label


static func make(p_kind: String, p_snapshot: Dictionary, p_definition: Dictionary, p_id: String) -> VoxelVisualPreview:
	var preview := VoxelVisualPreview.new()
	preview.preview_kind = p_kind
	preview.snapshot = p_snapshot
	preview.definition = p_definition.duplicate(true)
	preview.preview_id = p_id
	return preview


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	stage = VoxelPreviewStage.new()
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(stage)
	info_label = Label.new()
	info_label.position = Vector2(16.0, 12.0)
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_label.modulate = Color("#DCEBFF")
	info_label.add_theme_font_size_override("font_size", 13)
	add_child(info_label)
	_populate()


func _populate() -> void:
	if stage == null:
		return
	stage.clear_content()
	var display_name := str(definition.get("name", preview_id))
	if preview_kind == "effect":
		var kind_value := str(definition.get("kind", "pulse"))
		var kind_label := "particules" if kind_value == "particles" or kind_value == "burst" else kind_value
		var extra := " · continu" if bool(definition.get("continuous", false)) else ""
		info_label.text = "Effet · %s\nType : %s · durée %.2fs%s" % [display_name, kind_label, float(definition.get("duration", definition.get("lifetime", 1.0))), extra]
		stage.target = Vector3(0.0, 0.6, 0.0)
		stage.distance = 6.5
		stage.yaw = deg_to_rad(32.0)
		stage.pitch = deg_to_rad(-20.0)
		stage._update_camera()
		VoxelVisualEffect.spawn(stage.get_content_root(), snapshot, preview_id, Vector3(0.0, 0.7, 0.0), {"loop": true, "free_on_finish": false})
	else:
		var entity := VoxelVisualEntity.new()
		stage.get_content_root().add_child(entity)
		var ok := entity.setup_definition(definition, snapshot, {})
		info_label.text = "Entité visuelle · %s\nModèle : %s" % [display_name, str(definition.get("model", "?"))]
		if not ok:
			info_label.text += "  (modèle introuvable)"
		var scale_value := maxf(0.25, float(definition.get("scale", 1.0)))
		stage.target = Vector3(0.0, 1.4 * scale_value, 0.0)
		stage.distance = clampf(7.5 / scale_value, 4.0, 16.0)
		stage.yaw = deg_to_rad(32.0)
		stage.pitch = deg_to_rad(-16.0)
		stage._update_camera()
