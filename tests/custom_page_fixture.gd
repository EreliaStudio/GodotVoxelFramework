extends VoxelCreatorPage
## Minimal custom page fixture for the extensibility tests.

var build_count := 0
var prepare_count := 0
var shown_count := 0
var hidden_count := 0
var refresh_count := 0
var label: Label


func _build_page() -> void:
	build_count += 1
	label = VoxelCreatorUi.label("Custom page", "BodyLabel")
	add_child(label)


func prepare_pack(p_pack: VoxelContentPack) -> void:
	prepare_count += 1
	super.prepare_pack(p_pack)


func refresh() -> void:
	refresh_count += 1
	if label != null and pack != null:
		label.text = "Custom %s (%d voxels)" % [page_id, pack.voxel_defs.size()]


func on_shown() -> void:
	shown_count += 1


func on_hidden() -> void:
	hidden_count += 1
