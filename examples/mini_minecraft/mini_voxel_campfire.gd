class_name MiniVoxelCampfire
extends RefCounted
## Example game-layer content: a small campfire voxel (wooden slab + a cross of flame
## flipbook quads on top + dynamic light + slab-only collision) seeded into the data-only
## pack. The addon itself contains no campfire content.

const MATERIAL_ID := "campfire"
const RENDER_SHAPE_ID := "campfire_render"
const COLLISION_SHAPE_ID := "campfire_collision"
const VOXEL_ID := "campfire"
const REGISTRY_ID := 100
const TILE_SIZE := 32
const ATLAS_COLUMNS := 4
const ATLAS_ROWS := 2
const FLAME_FRAMES := 4
const TILE_BASE_SIDE := 0
const TILE_FIRE_START := 1
const TILE_BASE_TOP := 5


static func install(pack: VoxelContentPack) -> void:
	if pack == null:
		return
	_remove_legacy_torch(pack)
	if pack.material_defs.has(MATERIAL_ID) and pack.shape_defs.has(RENDER_SHAPE_ID) and pack.collision_shape_defs.has(COLLISION_SHAPE_ID) and pack.voxel_defs.has(VOXEL_ID):
		return
	_seed_material(pack)
	_seed_shapes(pack)
	_seed_voxel(pack)
	pack.invalidate()


## Clean up example torch content seeded by 0.25.0 working packs (the example now uses a
## campfire; the addon itself never knows about either).
static func _remove_legacy_torch(pack: VoxelContentPack) -> void:
	var changed := false
	if pack.material_defs.has("torch"):
		pack.material_defs.erase("torch")
		changed = true
	if pack.shape_defs.has("torch_render"):
		pack.shape_defs.erase("torch_render")
		changed = true
	if pack.collision_shape_defs.has("torch_collision"):
		pack.collision_shape_defs.erase("torch_collision")
		changed = true
	if pack.voxel_defs.has("torch"):
		pack.voxel_defs.erase("torch")
		changed = true
	var torch_texture := pack.pack_dir.path_join("textures/materials/torch.png")
	if FileAccess.file_exists(torch_texture):
		DirAccess.remove_absolute(torch_texture)
		changed = true
	if changed:
		pack.clear_material_texture_cache()
		pack.invalidate()


static func _seed_material(pack: VoxelContentPack) -> void:
	var texture_rel := "textures/materials/%s.png" % MATERIAL_ID
	if not FileAccess.file_exists(pack.pack_dir.path_join(texture_rel)):
		pack.write_png_file(texture_rel, _make_campfire_atlas())
	pack.material_defs[MATERIAL_ID] = {
		"id": MATERIAL_ID,
		"name": "Feu de camp",
		"atlas": {"texture": texture_rel, "columns": ATLAS_COLUMNS, "rows": ATLAS_ROWS},
		"tint": [1.0, 1.0, 1.0, 1.0],
		"roughness": 0.85,
		"metallic": 0.0,
		"alpha_mode": "alpha_scissor",
		"cull_mode": "disabled",
		"emission": {"color": [1.0, 0.5, 0.16, 1.0], "energy": 0.32},
	}
	pack.clear_material_texture_cache()


static func _quad(slot: String, positions: Array, uvs: Array) -> Dictionary:
	return {"slot": slot, "positions": positions, "uvs": uvs}


static func _seed_shapes(pack: VoxelContentPack) -> void:
	var x0 := 0.04
	var x1 := 0.96
	var z0 := 0.04
	var z1 := 0.96
	var y1 := 0.25
	# Inset tile UVs by one texel so nearest filtering never samples the neighbouring tile
	# on quad edges (especially the nearly edge-on cross quad).
	var inset := 1.0 / float(TILE_SIZE)
	var full_uvs := [[inset, inset], [1.0 - inset, inset], [1.0 - inset, 1.0 - inset], [inset, 1.0 - inset]]
	var base_polygons: Array = [
		# Wooden slab base: top face samples the charred wood top tile, sides/bottom the plank side tile.
		_quad("base_top", [[x0, y1, z1], [x1, y1, z1], [x1, y1, z0], [x0, y1, z0]], full_uvs),
		_quad("base_side", [[x1, 0.0, z1], [x1, 0.0, z0], [x1, y1, z0], [x1, y1, z1]], full_uvs),
		_quad("base_side", [[x0, 0.0, z0], [x0, 0.0, z1], [x0, y1, z1], [x0, y1, z0]], full_uvs),
		_quad("base_side", [[x0, 0.0, z1], [x1, 0.0, z1], [x1, y1, z1], [x0, y1, z1]], full_uvs),
		_quad("base_side", [[x1, 0.0, z0], [x0, 0.0, z0], [x0, y1, z0], [x1, y1, z0]], full_uvs),
		_quad("base_side", [[x0, 0.0, z0], [x1, 0.0, z0], [x1, 0.0, z1], [x0, 0.0, z1]], full_uvs),
	]
	var flame_uvs := [[inset, 1.0 - inset], [1.0 - inset, 1.0 - inset], [1.0 - inset, inset], [inset, inset]]
	var flame_polygons: Array = [
		_quad("fire", [[0.12, 0.22, 0.12], [0.88, 0.22, 0.88], [0.88, 0.97, 0.88], [0.12, 0.97, 0.12]], flame_uvs),
		_quad("fire", [[0.12, 0.22, 0.88], [0.88, 0.22, 0.12], [0.88, 0.97, 0.12], [0.12, 0.97, 0.88]], flame_uvs),
	]
	pack.shape_defs[RENDER_SHAPE_ID] = {
		"id": RENDER_SHAPE_ID,
		"name": "Feu de camp · rendu",
		"data": {"slots": ["base_side", "base_top", "fire"], "polygons": base_polygons + flame_polygons},
	}
	var collision := VoxelCollisionShape.new()
	collision.make_box(Vector3(x0, 0.0, z0), Vector3(x1, y1, z1))
	pack.collision_shape_defs[COLLISION_SHAPE_ID] = {
		"id": COLLISION_SHAPE_ID,
		"name": "Feu de camp · dalle",
		"data": VoxelContentPack.collision_shape_to_dict(collision),
	}


static func _seed_voxel(pack: VoxelContentPack) -> void:
	pack.voxel_defs[VOXEL_ID] = {
		"id": VOXEL_ID,
		"name": "Feu de camp",
		"registry_id": REGISTRY_ID,
		"render": {"shape": RENDER_SHAPE_ID},
		"collision": {"shape": COLLISION_SHAPE_ID},
		"material": MATERIAL_ID,
		"slots": {
			"base_side": {"tile": TILE_BASE_SIDE},
			"base_top": {"tile": TILE_BASE_TOP},
			"fire": {
				"tile": TILE_FIRE_START,
				"tile_span": [1, 1],
				"animation": {"frame_count": FLAME_FRAMES, "duration_ms": 700, "frame_stride": 1},
			},
		},
		"tags": ["campfire", "light_source", "decorative"],
		"light": {
			"type": "omni",
			"color": [1.0, 0.6, 0.28, 1.0],
			"energy": 2.2,
			"range": 7.5,
			"attenuation": 1.2,
			"offset": [0.5, 0.55, 0.5],
			"shadow": true,
			"priority": 0,
			"flicker": {"amplitude": 0.12, "speed": 5.0},
		},
	}


# ---------------------------------------------------------------------------
# Procedural campfire atlas (4x2 tiles):
#   tile 0 = wooden slab side planks
#   tiles 1..4 = four flame flipbook frames (alpha cutout)
#   tile 5 = wooden slab top with a charred ember ring
# ---------------------------------------------------------------------------

static func _hash(x: int, y: int, salt: int) -> float:
	var h := (x * 374761393 + y * 668265263 + salt * 1274126177) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = (h ^ (h >> 16)) & 0x7fffffff
	return float(h & 0xffff) / 65535.0


static func _wood_pixel(x: int, y: int, horizontal_planks: bool, salt: int) -> Color:
	var n := _hash(x, y, salt) - 0.5
	var grain := 0.05 * sin(float(x) * 0.9 + float(y) * 0.35 + float(salt))
	var plank := y / 8 if horizontal_planks else x / 8
	var seam := (y % 8 == 0) if horizontal_planks else (x % 8 == 0)
	var tint := 0.03 * float(plank % 2)
	var base := Color(0.31 + tint + grain + n * 0.09, 0.195 + tint * 0.6 + grain * 0.6 + n * 0.07, 0.10 + grain * 0.3 + n * 0.04)
	if seam:
		base = Color(0.13, 0.08, 0.04)
	return base


static func _make_campfire_atlas() -> Image:
	var cell := TILE_SIZE
	var image := Image.create(cell * ATLAS_COLUMNS, cell * ATLAS_ROWS, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	# Tile 0: wooden slab side (horizontal planks).
	for y in cell:
		for x in cell:
			image.set_pixel(x, y, _wood_pixel(x, y, true, 5))
	# Tile 5: wooden slab top with a charred ember ring.
	var top_ox := (TILE_BASE_TOP % ATLAS_COLUMNS) * cell
	var top_oy := (TILE_BASE_TOP / ATLAS_COLUMNS) * cell
	for y in cell:
		for x in cell:
			var color := _wood_pixel(x, y, false, 23)
			var dx := float(x) - 15.5
			var dy := float(y) - 15.5
			var dist := sqrt(dx * dx + dy * dy)
			var ember := _hash(x / 2, y / 2, 19)
			if dist < 10.0:
				var charred := Color(0.08 + _hash(x, y, 7) * 0.05, 0.07 + _hash(x, y, 9) * 0.04, 0.06)
				color = charred
				if ember > 0.48 and dist < 8.2:
					var heat := clampf(1.0 - dist / 9.0, 0.0, 1.0)
					if ember > 0.78 or dist < 3.4:
						color = Color(1.0, clampf(0.72 + heat * 0.22, 0.0, 1.0), clampf(0.28 + heat * 0.30, 0.0, 1.0))
					else:
						color = Color(1.0, clampf(0.32 + heat * 0.25, 0.0, 1.0), 0.06)
			elif dist < 11.2:
				color = color.darkened(0.35 + _hash(x, y, 33) * 0.15)
			image.set_pixel(top_ox + x, top_oy + y, color)
	# Tiles 1..4: alpha-cutout flame silhouettes with 4-frame flicker.
	for frame in FLAME_FRAMES:
		var tile := TILE_FIRE_START + frame
		var ox := (tile % ATLAS_COLUMNS) * cell
		var oy := (tile / ATLAS_COLUMNS) * cell
		var flicker := sin(float(frame) * TAU / float(FLAME_FRAMES))
		var flicker_b := cos(float(frame) * TAU / float(FLAME_FRAMES) + 0.7)
		for y in cell:
			for x in cell:
				var nx := (float(x) - 15.5) / 13.5
				var t := (30.0 - float(y)) / 28.0
				if t < 0.0 or t > 1.0:
					continue
				var sway := (0.10 * flicker + 0.05 * flicker_b) * t + 0.06 * sin(t * 5.0 + float(frame) * 1.4) * t
				var half_width := (1.0 - pow(t, 1.3)) * 0.80 + 0.05
				var in_main := absf(nx - sway) <= half_width
				var side_t := t * 1.18
				var side_sway := sway + 0.26 * flicker + 0.05
				var side_width := (1.0 - pow(minf(1.0, side_t), 1.2)) * 0.40 + 0.02 if side_t < 1.0 else 0.0
				var in_side := side_t < 0.86 and absf(nx - side_sway) <= side_width
				if not in_main and not in_side:
					continue
				var local_center := sway if in_main else side_sway
				var local_width := half_width if in_main else maxf(0.05, side_width)
				var core := 1.0 - absf(nx - local_center) / maxf(0.05, local_width)
				var noise := _hash(x, y, frame * 13 + 7) * 0.10 - 0.05
				var color: Color
				if core > 0.58 and t < 0.78:
					color = Color(1.0, clampf(0.93 + noise, 0.0, 1.0), clampf(0.62 + noise, 0.0, 1.0))
				elif core > 0.28:
					color = Color(1.0, clampf(0.68 + noise + (1.0 - t) * 0.12, 0.0, 1.0), clampf(0.16 + noise * 0.5, 0.0, 1.0))
				else:
					color = Color(1.0, clampf(0.32 + noise + (1.0 - t) * 0.18, 0.0, 1.0), clampf(0.06 + noise * 0.4, 0.0, 1.0))
				image.set_pixel(ox + x, oy + y, color)
	return image
