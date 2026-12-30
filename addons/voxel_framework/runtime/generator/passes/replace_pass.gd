class_name VoxelReplacePass
extends VoxelGenerationPass
## Generic replacement/surface pass: swaps matching voxel ids for `to_id` over a world-Y
## range, optionally only on a fraction of cells (`chance`, deterministic per world cell).
## Handy for biome surface patches (grass -> sand), mossy ruins, snow lines, etc.

var from_ids: Array[int] = []
var to_id: int = 0
var min_y: int = -100000
var max_y: int = 100000
var chance: float = 1.0
var seed_salt: int = 31337
var output_turns: int = 0
var output_flip: bool = false


func _init(p_name: String = "replace") -> void:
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
				if id == 0:
					continue
				if not from_ids.is_empty() and not from_ids.has(id):
					continue
				if chance < 1.0:
					var wy := origin.y + ly
					if context.unit3(wx, wy, wz, seed_salt) > chance:
						continue
				context.ids[idx] = to_id
				context.orientations[idx] = 0 if to_id == 0 else (posmod(output_turns, 4) | (4 if output_flip else 0))
