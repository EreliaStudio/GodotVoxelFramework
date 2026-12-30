class_name VoxelBaseTerrainPass
extends VoxelGenerationPass
## Fills the chunk with the world's native C++ terrain profile (`VoxelWorld.generate_chunk_volume`:
## height noise/octaves, surface/subsurface/fill layers, trees and plateau). It is the usual
## first pass of a pipeline; later passes can carve caves, add ores or scatter prefabs on top.

func _init(p_name: String = "base_terrain") -> void:
	pass_name = p_name


func apply(context: VoxelGenerationContext) -> void:
	if context.world == null:
		return
	var data: Dictionary = context.world.generate_chunk_volume(context.coord)
	var new_ids: PackedInt32Array = data.get("ids", PackedInt32Array())
	var new_orientations: PackedByteArray = data.get("orientations", PackedByteArray())
	if new_ids.size() == context.ids.size():
		context.ids = new_ids
	if new_orientations.size() == context.orientations.size():
		context.orientations = new_orientations
