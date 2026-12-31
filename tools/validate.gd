extends SceneTree
## Validates the bundled starter pack and prints a JSON summary.

func _init() -> void:
	var pack := VoxelContentPack.new()
	pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	var errors := pack.validate()
	var report := {
		"ok": errors.is_empty(),
		"errors": errors,
		"materials": pack.material_defs.size(),
		"shapes": pack.shape_defs.size(),
		"collision_shapes": pack.collision_shape_defs.size(),
		"voxels": pack.voxel_defs.size(),
		"parts": pack.part_defs.size(),
		"models": pack.model_defs.size(),
		"animations": pack.anim_defs.size(),
		"content_hash": pack.content_hash(),
	}
	print(JSON.stringify(report, "  "))
	quit(0 if errors.is_empty() else 1)
