class_name VoxelEmptyChunkPass
extends VoxelGenerationPass
## Resets the working chunk to all air. Useful for fully custom generators that do not want
## the native terrain base (then add height/biome/structure passes after it).

func _init(p_name: String = "empty_chunk") -> void:
	pass_name = p_name


func apply(context: VoxelGenerationContext) -> void:
	context.ids.fill(0)
	context.orientations.fill(0)
