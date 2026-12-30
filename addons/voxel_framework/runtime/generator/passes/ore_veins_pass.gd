class_name VoxelOreVeinsPass
extends VoxelGenerationPass
## Replaces host voxels with an ore/vein voxel wherever a deterministic 3D noise field
## exceeds `threshold` in the configured world-Y range. Cross-chunk consistent thanks to
## world-cell noise; `replace_ids` restricts which voxel ids can be converted.

var threshold: float = 0.68
var frequency: float = 0.16
var min_y: int = 1
var max_y: int = 32
var octaves: int = 2
var seed_salt: int = 733
var with_id: int = 10
var replace_ids: Array[int] = [1]


func _init(p_name: String = "ore_veins") -> void:
	pass_name = p_name


func apply(context: VoxelGenerationContext) -> void:
	var origin := context.origin
	var y_start := maxi(0, min_y - origin.y)
	var y_end := mini(context.size - 1, max_y - origin.y)
	if y_start > y_end:
		return
	for lz in range(context.size):
		var wz := origin.z + lz
		for lx in range(context.size):
			var wx := origin.x + lx
			for ly in range(y_start, y_end + 1):
				var idx := context.index(lx, ly, lz)
				var id := context.ids[idx]
				if id == 0 or not replace_ids.has(id):
					continue
				var wy := origin.y + ly
				var noise := context.fbm3(float(wx) + 0.5, float(wy) + 0.5, float(wz) + 0.5, frequency, seed_salt, octaves, 0.5)
				if noise > threshold:
					context.ids[idx] = with_id
					context.orientations[idx] = 0
