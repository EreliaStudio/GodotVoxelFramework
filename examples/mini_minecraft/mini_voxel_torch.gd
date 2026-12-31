class_name MiniVoxelTorch
extends RefCounted
## Example game-layer content: an animated torch voxel (handle + crossed flame quads +
## dynamic light + post-only collision) seeded into the data-only pack. The addon itself
## contains no torch content.

const MATERIAL_ID := "torch"
const RENDER_SHAPE_ID := "torch_render"
const COLLISION_SHAPE_ID := "torch_collision"
const VOXEL_ID := "torch"
const REGISTRY_ID := 100
const TORCH_TILE_SIZE := 32
const TORCH_GRID := 3


static func install(pack: VoxelContentPack) -> void:
	if pack == null:
		return
	if pack.material_defs.has(MATERIAL_ID) and pack.shape_defs.has(RENDER_SHAPE_ID) and pack.collision_shape_defs.has(COLLISION_SHAPE_ID) and pack.voxel_defs.has(VOXEL_ID):
		return
	_seed_material(pack)
	_seed_shapes(pack)
	_seed_voxel(pack)
	pack.invalidate()


static func _seed_material(pack: VoxelContentPack) -> void:
	var texture_rel := "textures/materials/%s.png" % MATERIAL_ID
	if not FileAccess.file_exists(pack.pack_dir.path_join(texture_rel)):
		pack.write_png_file(texture_rel, _make_torch_atlas())
	pack.material_defs[MATERIAL_ID] = {
		"id": MATERIAL_ID,
		"name": "Torche",
		"atlas": {"texture": texture_rel, "columns": TORCH_GRID, "rows": TORCH_GRID},
		"tint": [1.0, 1.0, 1.0, 1.0],
		"roughness": 0.8,
		"metallic": 0.0,
		"alpha_mode": "alpha_scissor",
		"cull_mode": "disabled",
		"emission": {"color": [1.0, 0.62, 0.2, 1.0], "energy": 1.8},
	}
	pack.clear_material_texture_cache()


static func _quad(slot: String, positions: Array, uvs: Array) -> Dictionary:
	return {"slot": slot, "positions": positions, "uvs": uvs}


static func _seed_shapes(pack: VoxelContentPack) -> void:
	var face_uvs := [[0, 0], [1, 0], [1, 1], [0, 1]]
	var post_polygons: Array = [
		# +X / -X / +Z / -Z / +Y / -Y faces of the wooden post (x,z 0.375..0.625, y 0..0.62).
		_quad("post", [[0.625, 0.0, 0.625], [0.625, 0.0, 0.375], [0.625, 0.62, 0.375], [0.625, 0.62, 0.625]], face_uvs),
		_quad("post", [[0.375, 0.0, 0.375], [0.375, 0.0, 0.625], [0.375, 0.62, 0.625], [0.375, 0.62, 0.375]], face_uvs),
		_quad("post", [[0.375, 0.0, 0.625], [0.625, 0.0, 0.625], [0.625, 0.62, 0.625], [0.375, 0.62, 0.625]], face_uvs),
		_quad("post", [[0.625, 0.0, 0.375], [0.375, 0.0, 0.375], [0.375, 0.62, 0.375], [0.625, 0.62, 0.375]], face_uvs),
		_quad("post", [[0.375, 0.62, 0.625], [0.625, 0.62, 0.625], [0.625, 0.62, 0.375], [0.375, 0.62, 0.375]], face_uvs),
		_quad("post", [[0.375, 0.0, 0.375], [0.625, 0.0, 0.375], [0.625, 0.0, 0.625], [0.375, 0.0, 0.625]], face_uvs),
	]
	var flame_uvs := [[0, 1], [1, 1], [1, 0], [0, 0]]
	var flame_polygons: Array = [
		_quad("flame", [[0.24, 0.5, 0.24], [0.76, 0.5, 0.76], [0.76, 0.99, 0.76], [0.24, 0.99, 0.24]], flame_uvs),
		_quad("flame", [[0.24, 0.5, 0.76], [0.76, 0.5, 0.24], [0.76, 0.99, 0.24], [0.24, 0.99, 0.76]], flame_uvs),
	]
	pack.shape_defs[RENDER_SHAPE_ID] = {
		"id": RENDER_SHAPE_ID,
		"name": "Torche · rendu",
		"data": {"slots": ["post", "flame"], "polygons": post_polygons + flame_polygons},
	}
	var collision := VoxelCollisionShape.new()
	collision.make_box(Vector3(0.375, 0.0, 0.375), Vector3(0.625, 0.62, 0.625))
	pack.collision_shape_defs[COLLISION_SHAPE_ID] = {
		"id": COLLISION_SHAPE_ID,
		"name": "Torche · poteau",
		"data": VoxelContentPack.collision_shape_to_dict(collision),
	}


static func _seed_voxel(pack: VoxelContentPack) -> void:
	pack.voxel_defs[VOXEL_ID] = {
		"id": VOXEL_ID,
		"name": "Torche",
		"registry_id": REGISTRY_ID,
		"render": {"shape": RENDER_SHAPE_ID},
		"collision": {"shape": COLLISION_SHAPE_ID},
		"material": MATERIAL_ID,
		"slots": {
			"post": {"tile": 0},
			"flame": {
				"tile": 1,
				"tile_span": [1, 1],
				"animation": {"frame_count": 8, "duration_ms": 800, "frame_stride": 1},
			},
		},
		"tags": ["light_source", "decorative"],
		"light": {
			"type": "omni",
			"color": [1.0, 0.72, 0.35, 1.0],
			"energy": 1.6,
			"range": 9.0,
			"attenuation": 1.2,
			"offset": [0.5, 0.75, 0.5],
			"shadow": true,
			"priority": 0,
			"flicker": {"amplitude": 0.08, "speed": 6.0},
		},
	}


# ---------------------------------------------------------------------------
# Procedural torch atlas: tile 0 = wooden handle, tiles 1..8 = flame flipbook frames
# ---------------------------------------------------------------------------

static func _hash(x: int, y: int, salt: int) -> float:
	var h := (x * 374761393 + y * 668265263 + salt * 1274126177) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = (h ^ (h >> 16)) & 0x7fffffff
	return float(h & 0xffff) / 65535.0


static func _make_torch_atlas() -> Image:
	var cell := TORCH_TILE_SIZE
	var image := Image.create(cell * TORCH_GRID, cell * TORCH_GRID, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for y in cell:
		for x in cell:
			var n := _hash(x, y, 3) - 0.5
			var inside := x >= 12 and x <= 19
			if inside and y < 30:
				var edge := x == 12 or x == 19 or y == 0
				var base := Color(0.36, 0.24, 0.14)
				base = Color(clampf(base.r + n * 0.12 + (0.05 if edge else 0.0), 0.0, 1.0), clampf(base.g + n * 0.1 + (0.04 if edge else 0.0), 0.0, 1.0), clampf(base.b + n * 0.08, 0.0, 1.0))
				image.set_pixel(x, y, base)
			if y == 1 and x >= 13 and x <= 18:
				image.set_pixel(x, y, Color(0.12, 0.08, 0.05))
	for frame in 8:
		var tile := 1 + frame
		var ox := (tile % TORCH_GRID) * cell
		var oy := (tile / TORCH_GRID) * cell
		var flicker := sin(float(frame) * TAU / 8.0)
		for y in cell:
			for x in cell:
				var nx := (float(x) - 15.5) / 13.0
				var ny := (float(y) - 29.0) / 27.0
				if ny > 0.0:
					continue
				var tip_shift := 0.12 * flicker * (-ny)
				var width := (1.0 - (1.0 + ny) * 0.92) * (0.78 + 0.18 * sin(float(frame * 2) + ny * 5.0))
				var sway := 0.06 * flicker * (1.0 + ny)
				if absf(nx - tip_shift - sway) <= maxf(0.03, width):
					var core := absf(nx - sway) < maxf(0.02, width * 0.42) and ny > -0.82
					var noise := _hash(x, y, frame * 17 + 5) * 0.12 - 0.06
					var color: Color
					if core:
						color = Color(1.0, clampf(0.93 + noise, 0.0, 1.0), clampf(0.62 + noise, 0.0, 1.0))
					else:
						color = Color(1.0, clampf(0.52 + noise + ny * 0.25, 0.0, 1.0), clampf(0.10 + noise * 0.5, 0.0, 1.0))
					image.set_pixel(ox + x, oy + y, color)
	return image
