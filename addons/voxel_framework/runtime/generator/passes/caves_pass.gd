class_name VoxelCavesPass
extends VoxelGenerationPass
## Deterministic 3D-noise caves carved below the local surface. `surface_margin` keeps the
## top layers intact so terrain, structures and spawn areas stay solid; `carve_ids` limits
## carving to specific voxel ids (empty = any solid voxel). Uses `ctx.fbm3` on world
## coordinates, so caves continue seamlessly across chunk borders.

var threshold: float = 0.64
var frequency: float = 0.07
var min_y: int = 2
var max_y: int = 30
var surface_margin: int = 4
var octaves: int = 2
var gain: float = 0.5
var seed_salt: int = 911
var carve_ids: Array[int] = []


func _init(p_name: String = "caves") -> void:
	pass_name = p_name


func apply(context: VoxelGenerationContext) -> void:
	var origin := context.origin
	var y_start := maxi(0, min_y - origin.y)
	var y_cap := mini(context.size - 1, max_y - origin.y)
	if y_start > y_cap:
		return
	for lz in range(context.size):
		var wz := origin.z + lz
		for lx in range(context.size):
			var wx := origin.x + lx
			var top := context.column_top(lx, lz)
			if top < 0:
				continue
			var y_end := mini(y_cap, top - surface_margin)
			if y_end < y_start:
				continue
			for ly in range(y_start, y_end + 1):
				var idx := context.index(lx, ly, lz)
				var id := context.ids[idx]
				if id == 0:
					continue
				if not carve_ids.is_empty() and not carve_ids.has(id):
					continue
				var wy := origin.y + ly
				var noise := context.fbm3(float(wx) + 0.5, float(wy) + 0.5, float(wz) + 0.5, frequency, seed_salt, octaves, gain)
				if noise > threshold:
					context.ids[idx] = 0
					context.orientations[idx] = 0
