extends SceneTree
## Voxel vertical slice tests: pack format 2 (materials, collision shapes, voxels),
## render grouping by material, flipbook attributes, tags + callable raycast, greedy
## collision + cache, pooled dynamic lights, collision kernel and campfire example content.

var _passed := 0
var _failed := 0
var _pack: VoxelContentPack
var _test_dir := "user://test_voxel_slice"
var _supply_cells: Dictionary = {}


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[voxel] ok   ", label)
	else:
		_failed += 1
		print("[voxel] FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _remove_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in dir.get_directories():
		_remove_dir(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _fresh_pack() -> VoxelContentPack:
	_remove_dir(_test_dir)
	return VoxelContentPack.load_or_create(_test_dir)


func _cube_shape() -> VoxelShape:
	var shape := VoxelShape.new()
	shape.make_box(1.0)
	return shape


func _make_voxel_def(pack: VoxelContentPack, id: String, registry_id: int, material_id: String, shape_id: String = "cube", collision_id: String = "cube_collision", extra: Dictionary = {}) -> void:
	var shape: VoxelShape = pack.shape_resource(shape_id)
	var slots: Dictionary = {}
	if shape != null:
		for slot in shape.get_slots():
			slots[str(slot)] = {"tile": 0}
	var def := {
		"id": id,
		"name": id.capitalize(),
		"registry_id": registry_id,
		"render": {"shape": shape_id},
		"material": material_id,
		"slots": slots,
	}
	if collision_id != "":
		def["collision"] = {"shape": collision_id}
	for key in extra:
		def[key] = extra[key]
	pack.voxel_defs[id] = def


# ---------------------------------------------------------------------------
# Rendering / collision / light test world
# ---------------------------------------------------------------------------

func _supply_requested(world: VoxelWorld, coord: Vector3i) -> void:
	var size := 8
	var count := size * size * size
	var ids := PackedInt32Array()
	ids.resize(count)
	ids.fill(0)
	var orientations := PackedByteArray()
	orientations.resize(count)
	orientations.fill(0)
	for key in _supply_cells:
		var local: Vector3i = key
		if local.x >= 0 and local.x < size and local.y >= 0 and local.y < size and local.z >= 0 and local.z < size:
			ids[local.x + local.y * size + local.z * size * size] = int(_supply_cells[key])
	var ok := world.supply_chunk_volume(coord, ids, orientations)
	if not ok:
		print("[voxel] supply failed for ", coord)


func _wait_loaded(world: VoxelWorld, coord: Vector3i, max_frames: int = 120) -> bool:
	for _i in max_frames:
		await process_frame
		if world.is_chunk_loaded(coord):
			return true
	return false


func _run() -> void:
	_pack = _fresh_pack()
	# Starter pack format 2 summary.
	_check(int(_pack.manifest.get("format", 0)) == 2 and str(_pack.manifest.get("version", "")) == "2.0.0", "starter pack is format 2 version 2.0.0 with no global atlas")
	_check(not _pack.manifest.has("atlas"), "manifest has no global atlas block")
	_check(_pack.material_defs.size() == 1 and _pack.material_defs.has("starter"), "starter pack defines the shared starter material")
	_check(_pack.collision_shape_defs.size() == 9 and _pack.collision_shape_defs.has("cube_collision"), "starter pack defines nine geometry-only collision shapes")
	_check(_pack.shape_defs.size() == 9 and _pack.voxel_defs.size() == 25, "starter pack keeps its nine render shapes and 25 voxels")
	_check(_pack.validate().is_empty(), "starter pack validates clean: %s" % str(_pack.validate()))
	var starter_def: Dictionary = _pack.material_defs["starter"]
	_check(not (starter_def.get("atlas", {}) as Dictionary).is_empty() and FileAccess.file_exists(_pack.material_texture_path("starter")), "material atlas PNG exists under textures/materials")
	var starter_voxel: Dictionary = _pack.voxel_defs["grass"]
	_check(starter_voxel.has("render") and starter_voxel.has("material") and starter_voxel.has("slots") and not starter_voxel.has("shape") and not starter_voxel.has("slot_sprites") and not starter_voxel.has("fallback_color") and not starter_voxel.has("translucent"), "voxel definitions use render/collision/material/slots and no legacy fields")

	# Collision file is geometry-only.
	var cube_collision: Dictionary = _pack.collision_shape_defs["cube_collision"]
	var geometry_only := true
	for polygon_variant in (cube_collision.get("data", {}) as Dictionary).get("polygons", []):
		if polygon_variant is Dictionary:
			if (polygon_variant as Dictionary).has("slot") or (polygon_variant as Dictionary).has("uvs"):
				geometry_only = false
	_check(geometry_only and _pack.collision_shape_resource("cube_collision").is_full_cube(), "collision files are geometry-only and cube_collision is a full cube")

	# ------------------------------------------------------------------
	# Material validation
	# ------------------------------------------------------------------
	_pack.material_defs["starter"]["roughness"] = 1.5
	var errors := _pack.validate()
	_check(errors.any(func(e): return str(e).contains("roughness")), "material validation rejects roughness outside 0..1")
	_pack.material_defs["starter"]["roughness"] = 0.85
	_pack.material_defs["starter"]["atlas"]["columns"] = 3
	errors = _pack.validate()
	_check(errors.any(func(e): return str(e).contains("divisibles")), "material validation rejects a grid that does not divide the texture")
	_pack.material_defs["starter"]["atlas"]["columns"] = 4
	_pack.material_defs["starter"]["alpha_mode"] = "bogus"
	_check(not _pack.validate().is_empty(), "material validation rejects an unknown alpha_mode")
	_pack.material_defs["starter"]["alpha_mode"] = "opaque"
	_pack.material_defs["starter"]["atlas"]["texture"] = "textures/materials/missing.png"
	errors = _pack.validate()
	_check(errors.any(func(e): return str(e).contains("introuvable")), "material validation rejects a missing atlas PNG")
	_pack.material_defs["starter"]["atlas"]["texture"] = "textures/materials/starter.png"
	_check(_pack.validate().is_empty(), "material validation returns clean after restoring the definition")

	# Voxel slots / tags / light validation.
	_pack.voxel_defs["stone"]["slots"]["top"]["tile"] = 15
	_pack.voxel_defs["stone"]["slots"]["top"]["animation"] = {"frame_count": 2, "duration_ms": 500, "frame_stride": 1}
	errors = _pack.validate()
	_check(errors.any(func(e): return str(e).contains("dépasse")), "flipbook validation rejects frames outside the atlas")
	_pack.voxel_defs["stone"]["slots"]["top"]["tile"] = 0
	_pack.voxel_defs["stone"]["slots"]["top"]["animation"] = {"frame_count": 2, "duration_ms": 500, "duration": 0.5}
	errors = _pack.validate()
	_check(errors.any(func(e): return str(e).contains("exactement")), "flipbook validation requires exactly one duration unit")
	_pack.voxel_defs["stone"]["slots"]["top"]["animation"] = {"frame_count": 0, "duration_ms": 500, "frame_stride": 1}
	errors = _pack.validate()
	_check(errors.any(func(e): return str(e).contains(">= 1")), "flipbook validation rejects zero frame_count")
	_pack.voxel_defs["stone"]["slots"]["top"]["animation"] = {"frame_count": 1, "duration_ms": 500, "frame_stride": 1}
	_check(_pack._validate_voxel_slots(_pack.voxel_defs["stone"]).is_empty(), "flipbook validation accepts single-frame animation")
	_pack.voxel_defs["stone"]["slots"]["top"].erase("animation")
	_pack.voxel_defs["stone"]["tags"] = ["dup", "dup"]
	_check(not _pack.validate().is_empty(), "tag validation rejects duplicate tags")
	_pack.voxel_defs["stone"]["tags"] = ["", "ok"]
	_check(not _pack.validate().is_empty(), "tag validation rejects empty tags")
	_pack.voxel_defs["stone"]["tags"] = []
	_pack.voxel_defs["stone"]["light"] = {"type": "spot", "energy": -1.0, "range": 2.0, "angle": 200.0}
	errors = _pack.validate()
	_check(errors.any(func(e): return str(e).contains("light.energy")) and errors.any(func(e): return str(e).contains("light.angle")), "light validation rejects negative energy and invalid spot angle")
	_pack.voxel_defs["stone"].erase("light")
	_pack.voxel_defs["stone"]["collision"] = {"shape": "missing_collision"}
	_check(not _pack.validate().is_empty(), "voxel validation rejects an unknown collision shape")
	_pack.voxel_defs["stone"]["collision"] = {"shape": "cube_collision"}
	_pack.voxel_defs["stone"]["slots"].erase("top")
	_check(not _pack.validate().is_empty(), "voxel validation requires every render shape slot")
	_pack.voxel_defs["stone"]["slots"]["top"] = {"tile": 0}
	_pack.voxel_defs["stone"].erase("material")
	_check(not _pack.validate().is_empty(), "voxel validation requires a material")
	_pack.voxel_defs["stone"]["material"] = "starter"
	_pack.collision_shape_defs["bad_collision"] = {"id": "bad_collision", "name": "Bad", "data": {"polygons": [{"slot": "top", "positions": [[0, 0, 0], [1, 0, 0], [1, 1, 0]]}]}}
	_check(not _pack.validate().is_empty(), "collision validation rejects slots/UVs in collision files")
	_pack.collision_shape_defs.erase("bad_collision")
	_check(_pack.validate().is_empty(), "edited pack validates clean after restoring definitions")

	# ------------------------------------------------------------------
	# Campfire example content (example layer)
	# ------------------------------------------------------------------
	MiniVoxelCampfire.install(_pack)
	_check(_pack.material_defs.has("campfire") and _pack.shape_defs.has("campfire_render") and _pack.collision_shape_defs.has("campfire_collision") and _pack.voxel_defs.has("campfire"), "example campfire installs material, render shape, collision shape and voxel")
	_check(_pack.validate().is_empty(), "pack with campfire validates clean: %s" % str(_pack.validate()))
	var campfire_def: Dictionary = _pack.voxel_defs["campfire"]
	_check(int(campfire_def["registry_id"]) == 100 and str(campfire_def["render"]["shape"]) == "campfire_render" and str(campfire_def["collision"]["shape"]) == "campfire_collision" and str(campfire_def["material"]) == "campfire", "campfire binds registry 100, campfire_render, campfire_collision and material campfire")
	_check((campfire_def["tags"] as Array).has("light_source") and (campfire_def["light"] as Dictionary).get("type", "") == "omni", "campfire carries free tags and an omni light profile")
	var campfire_collision: Dictionary = _pack.collision_shape_defs["campfire_collision"]
	var max_collision_y := 0.0
	for polygon_variant in (campfire_collision["data"]["polygons"] as Array):
		for point in (polygon_variant as Dictionary)["positions"]:
			max_collision_y = maxf(max_collision_y, float(point[1]))
	_check(max_collision_y <= 0.251, "campfire collision contains only the wooden slab base (no flame geometry)")
	var campfire_render: Dictionary = _pack.shape_defs["campfire_render"]
	var render_slots: Array = (campfire_render["data"] as Dictionary)["slots"]
	_check(render_slots.has("base_side") and render_slots.has("base_top") and render_slots.has("fire") and (campfire_render["data"]["polygons"] as Array).size() == 8, "campfire render shape has a wooden slab + two crossed flame quads")
	if (campfire_render["data"]["polygons"] as Array).size() != 8:
		_check(false, "campfire render shape polygon count expected 8")

	# Additional test voxels: traversable ghost, high-priority lamp, spot probe.
	_pack.material_defs["glass"] = {"id": "glass", "name": "Glass", "atlas": {"texture": "textures/materials/starter.png", "columns": 4, "rows": 4}, "alpha_mode": "alpha_blend", "cull_mode": "disabled"}
	_make_voxel_def(_pack, "ghost", 200, "starter", "cube", "", {"tags": ["ghost"]})
	_make_voxel_def(_pack, "lamp_high", 201, "starter", "cube", "cube_collision", {"light": {"type": "omni", "energy": 1.0, "range": 8.0, "priority": 10, "shadow": true, "flicker": {"amplitude": 0.0, "speed": 0.0}}})
	_make_voxel_def(_pack, "spot_probe", 202, "starter", "cube", "cube_collision", {"light": {"type": "spot", "energy": 2.0, "range": 12.0, "direction": [0, -1, 0], "angle": 35.0}})
	_make_voxel_def(_pack, "blend_cube", 203, "glass", "cube", "", {})
	_check(_pack.validate().is_empty(), "extended test pack validates clean: %s" % str(_pack.validate()))
	var registry: VoxelRegistry = _pack.build_registry()
	_check(registry.validate().is_empty(), "C++ registry validates clean")

	# ------------------------------------------------------------------
	# Fixed shader + material grouping + flipbook attributes
	# ------------------------------------------------------------------
	var stone_def: VoxelDefinition = registry.get_definition(1)
	_check(stone_def != null and stone_def.get_render_shape() != null and stone_def.get_collision_shape() != null and stone_def.get_material_id() == "starter", "C++ VoxelDefinition exposes render/collision shapes and material id")
	var stone_mesh: ArrayMesh = registry.build_definition_mesh(stone_def, 0)
	_check(stone_mesh.get_surface_count() == 1 and stone_mesh.surface_get_material(0) is ShaderMaterial, "voxel preview mesh uses a single surface with the fixed-shader material")
	var shader_material := stone_mesh.surface_get_material(0) as ShaderMaterial
	_check(shader_material != null and shader_material.shader != null and shader_material.shader.code.contains("CUSTOM0") and shader_material.shader.code.contains("alpha_mode"), "fixed base voxel shader implements flipbook CUSTOM0 and material params")
	var stone_arrays: Array = stone_mesh.surface_get_arrays(0)
	var stone_custom: PackedFloat32Array = stone_arrays[Mesh.ARRAY_CUSTOM0]
	_check(stone_custom.size() == (stone_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() * 4 and absf(stone_custom[1] - 1.0) < 0.001 and absf(stone_custom[3]) < 0.001, "static slots carry frame_count=1 and duration=0 in ARRAY_CUSTOM0")

	# Rendering grouping by material params: same atlas + same params merge, different params split.
	var base_material := _pack.material_resource("starter")
	var same_material: VoxelMaterial = _pack.material_resource("starter")
	same_material.set_material_id("starter_copy")
	var diff_material: VoxelMaterial = _pack.material_resource("starter")
	diff_material.set_material_id("starter_rough")
	diff_material.set_roughness(0.3)
	var group_registry := VoxelRegistry.new()
	group_registry.set_materials([base_material, same_material, diff_material])
	var def_a := VoxelDefinition.new()
	def_a.set_registry_id(1)
	def_a.set_render_shape(_cube_shape())
	def_a.set_material_id("starter")
	def_a.set_slots({"bottom": {"tile": 0}, "side": {"tile": 0}, "top": {"tile": 0}})
	var def_b := VoxelDefinition.new()
	def_b.set_registry_id(2)
	def_b.set_render_shape(_cube_shape())
	def_b.set_material_id("starter_copy")
	def_b.set_slots({"bottom": {"tile": 0}, "side": {"tile": 0}, "top": {"tile": 0}})
	var def_c := VoxelDefinition.new()
	def_c.set_registry_id(3)
	def_c.set_render_shape(_cube_shape())
	def_c.set_material_id("starter_rough")
	def_c.set_slots({"bottom": {"tile": 0}, "side": {"tile": 0}, "top": {"tile": 0}})
	group_registry.set_definitions([def_a, def_b, def_c])
	var volume_data := {
		"size": Vector3i(2, 1, 1),
		"ids": PackedInt32Array([1, 2]),
		"orientations": PackedByteArray([0, 0]),
	}
	var merged: Dictionary = group_registry.debug_mesh_volume(volume_data)
	_check((merged.get("surfaces", []) as Array).size() == 1, "materials sharing atlas + identical params merge into one render surface")
	var volume_data2 := {
		"size": Vector3i(2, 1, 1),
		"ids": PackedInt32Array([1, 3]),
		"orientations": PackedByteArray([0, 0]),
	}
	var split: Dictionary = group_registry.debug_mesh_volume(volume_data2)
	_check((split.get("surfaces", []) as Array).size() == 2, "materials with the same atlas but different params get separate surfaces")
	var blend_registry := VoxelRegistry.new()
	blend_registry.set_materials([_pack.material_resource("glass")])
	var blend_def := VoxelDefinition.new()
	blend_def.set_registry_id(1)
	blend_def.set_render_shape(_cube_shape())
	blend_def.set_material_id("glass")
	blend_def.set_slots({"bottom": {"tile": 0}, "side": {"tile": 0}, "top": {"tile": 0}})
	blend_registry.set_definitions([blend_def])
	var blend_material := blend_registry.make_material_for_group(0)
	_check(blend_material.shader.code.contains("VOXEL_ALPHA_BLEND") and int(blend_material.get_shader_parameter("alpha_mode")) == 2, "alpha_blend material uses the addon's internal blend shader variant")
	var blend_debug: Dictionary = blend_registry.debug_mesh_volume({"size": Vector3i(1, 1, 1), "ids": PackedInt32Array([1]), "orientations": PackedByteArray([0])})
	_check(bool(((blend_debug.get("surfaces", []) as Array)[0] as Dictionary).get("alpha_blend", false)), "alpha_blend surfaces are flagged as translucent surfaces")

	# Flipbook data on campfire mesh: flame vertices carry frame_count 4, start tile 1, stride 1, duration 0.7.
	var campfire_cpp: VoxelDefinition = registry.get_definition(100)
	var campfire_mesh: ArrayMesh = registry.build_definition_mesh(campfire_cpp, 0)
	_check(campfire_mesh.get_surface_count() == 1, "campfire wooden slab + flame share one mesh surface (one material)")
	var campfire_arrays: Array = campfire_mesh.surface_get_arrays(0)
	var campfire_custom: PackedFloat32Array = campfire_arrays[Mesh.ARRAY_CUSTOM0]
	var campfire_uvs: PackedVector2Array = campfire_arrays[Mesh.ARRAY_TEX_UV]
	var flame_vertices := 0
	var flame_uv_ok := true
	var flame_attrs_ok := true
	for i in range(campfire_custom.size() / 4):
		if absf(campfire_custom[i * 4 + 1] - 4.0) < 0.001:
			flame_vertices += 1
			if absf(campfire_custom[i * 4 + 0] - 1.0) > 0.001 or absf(campfire_custom[i * 4 + 2] - 1.0) > 0.001 or absf(campfire_custom[i * 4 + 3] - 0.7) > 0.001:
				flame_attrs_ok = false
			var uv := campfire_uvs[i]
			# tile 1 in a 4x2 grid: col 1 row 0 -> u in [1/4, 1/2], v in [0, 1/2]
			if uv.x < 0.249 or uv.x > 0.501 or uv.y < -0.001 or uv.y > 0.501:
				flame_uv_ok = false
	_check(flame_vertices == 12 and flame_attrs_ok, "flame vertices carry flipbook (start_tile=1, frame_count=4, stride=1, duration=0.7s)")
	_check(flame_uv_ok, "flame base UVs are baked into tile 1 of the 4x2 campfire atlas")
	# Multi-tile span UV mapping.
	var span_pack := _fresh_pack()
	span_pack.material_defs["span_mat"] = {"id": "span_mat", "name": "Span", "atlas": {"texture": "textures/materials/starter.png", "columns": 4, "rows": 4}}
	_make_voxel_def(span_pack, "span_cube", 300, "span_mat", "cube", "", {"slots": {"bottom": {"tile": 4, "tile_span": [2, 1]}, "side": {"tile": 4, "tile_span": [2, 1]}, "top": {"tile": 4, "tile_span": [2, 1]}}})
	_check(span_pack.validate().is_empty(), "multi-tile (2x1) slot configuration validates clean: %s" % str(span_pack.validate()))
	var span_registry: VoxelRegistry = span_pack.build_registry()
	var span_mesh: ArrayMesh = span_registry.build_definition_mesh(span_registry.get_definition(300), 0)
	var span_uvs: PackedVector2Array = (span_mesh.surface_get_arrays(0) as Array)[Mesh.ARRAY_TEX_UV]
	var span_ok := true
	for uv in span_uvs:
		# tile 4 = col0 row1, span 2x1 -> u in [0, 0.5], v in [0.25, 0.5]
		if uv.x < -0.001 or uv.x > 0.501 or uv.y < 0.249 or uv.y > 0.501:
			span_ok = false
	_check(span_ok, "tile_span stretches local UVs across a multi-tile rectangle")

	# ------------------------------------------------------------------
	# Collision kernel (VoxelCollisionShape) and copy-import
	# ------------------------------------------------------------------
	var kernel := VoxelCollisionShape.new()
	kernel.make_box(Vector3.ZERO, Vector3.ONE)
	_check(kernel.validate().is_empty() and kernel.is_full_cube() and kernel.polygon_count() == 6, "collision kernel builds a valid unit cube")
	kernel.make_box(Vector3(0.2, 0.2, 0.2), Vector3(0.8, 0.8, 0.8))
	var err: String = kernel.add_convex_prism(Vector3(0.5, 0.5, 0.5), 6, 0.25, 0.4, 15.0)
	_check(err == "" and kernel.validate().is_empty(), "collision kernel adds a convex prism")
	var err2: String = kernel.add_box(Vector3(0.35, 0.35, 0.35), Vector3(0.65, 0.65, 0.65))
	_check(err2 == "" and kernel.validate().is_empty(), "collision kernel adds a box")
	var count_before := kernel.polygon_count()
	var err3: String = kernel.subtract_box(Vector3(0.45, 0.45, 0.45), Vector3(0.55, 0.55, 0.55))
	_check(err3 == "" and kernel.validate().is_empty() and kernel.polygon_count() >= count_before, "collision kernel subtracts a box cavity")
	var err4: String = kernel.subtract_box(Vector3(0.2, 0.2, 0.2), Vector3(0.1, 0.3, 0.3))
	_check(err4 != "", "collision kernel rejects an inverted box")
	var copied: Dictionary = _pack.render_polygons_as_collision_data("campfire_render")
	var copy_shape := VoxelContentPack.collision_shape_from_dict(copied)
	_check(copy_shape.validate().is_empty() and copy_shape.polygon_count() == 8, "render shape copy-import produces geometry-only collision polygons (8 campfire polygons)")
	var copy_data: Dictionary = copy_shape.get_collision_data()
	var copy_clean := true
	for polygon_variant in copy_data["polygons"]:
		if (polygon_variant as Dictionary).has("slot") or (polygon_variant as Dictionary).has("uvs"):
			copy_clean = false
	_check(copy_clean, "copied collision polygons contain positions only")

	# ------------------------------------------------------------------
	# World: chunk surfaces, collision merging/cache, tags, callable raycast
	# ------------------------------------------------------------------
	_supply_cells = {}
	for z in 8:
		for x in 8:
			_supply_cells[Vector3i(x, 0, z)] = 1 # stone layer
	# campfires on top of the layer (y=1)
	for p in [Vector2i(1, 1), Vector2i(2, 2), Vector2i(3, 3), Vector2i(4, 4), Vector2i(5, 5), Vector2i(6, 6)]:
		_supply_cells[Vector3i(p.x, 1, p.y)] = 100
	# ghost (traversable) and blend cube; high-priority lamp and spot probe
	_supply_cells[Vector3i(6, 1, 1)] = 200
	_supply_cells[Vector3i(5, 1, 1)] = 201
	_supply_cells[Vector3i(4, 1, 1)] = 202
	_supply_cells[Vector3i(3, 1, 1)] = 203
	var world := VoxelWorld.new()
	world.set_chunk_size(8)
	world.set_view_distance(0)
	world.set_vertical_radius(0)
	world.set_worker_threads(1)
	world.set_stream_center(Vector3(4, 4, 4))
	world.set_registry(registry)
	world.chunk_requested.connect(func(coord: Vector3i): _supply_requested(world, coord))
	root.add_child(world)
	var loaded := await _wait_loaded(world, Vector3i(0, 0, 0))
	_check(loaded, "test chunk streams through supply_chunk_volume")
	var chunk_info: Dictionary = world.get_chunk_info(Vector3i(0, 0, 0))
	_check(int(chunk_info.get("surfaces", 0)) == 3 and int(chunk_info.get("render_groups", 0)) == 3, "chunk mesh groups surfaces by material render group (starter + campfire + glass split)")
	_check(int(chunk_info.get("alpha_blend_triangles", 0)) > 0, "chunk stats count alpha_blend triangles separately")
	var mesh_nodes := 0
	var has_translucent_node := false
	var first_mesh_instance_id := 0
	for child in world.get_children():
		if child is MeshInstance3D:
			mesh_nodes += 1
			if first_mesh_instance_id == 0:
				first_mesh_instance_id = child.get_instance_id()
		if str(child.name).contains("Translucent"):
			has_translucent_node = true
	_check(mesh_nodes == 1 and not has_translucent_node, "world builds one MeshInstance3D per chunk and no legacy translucent node")
	# Collision: one full stone layer with partial shapes; greedy boxes << naive per-cell.
	_check(int(chunk_info.get("collision_boxes", 0)) > 0 and int(chunk_info.get("collision_boxes", 0)) < 64, "full-cube layer is greedily merged into far fewer boxes (%d boxes for 64 cells)" % int(chunk_info.get("collision_boxes", 0)))
	_check(int(chunk_info.get("collision_triangles", 0)) < int(chunk_info.get("collision_triangles_naive", 0)), "partial collision faces are merged/skipped (%d vs naive %d triangles)" % [int(chunk_info.get("collision_triangles", 0)), int(chunk_info.get("collision_triangles_naive", 0))])
	_check(bool(chunk_info.get("has_collision", false)) and int(chunk_info.get("collision_shapes", 0)) == int(chunk_info.get("collision_boxes", 0)) + 1, "chunk StaticBody mixes BoxShape3D children with one ConcavePolygonShape3D")
	var stats: Dictionary = world.get_stats()
	_check(int(stats.get("collision_builds", 0)) == 1, "collision built once for the initial chunk")
	# Cache reuse when replacing a voxel with another voxel having the same collision geometry.
	_check(world.set_voxel(Vector3i(0, 0, 0), 2), "replace stone by dirt (render-only id change) succeeds")
	var reused_mesh_id := 0
	for child in world.get_children():
		if child is MeshInstance3D:
			reused_mesh_id = child.get_instance_id()
	_check(first_mesh_instance_id != 0 and reused_mesh_id == first_mesh_instance_id, "remeshing a chunk reuses its existing MeshInstance3D node")
	stats = world.get_stats()
	_check(int(stats.get("collision_builds", 0)) == 1 and int(stats.get("collision_cache_hits", 0)) >= 1, "collision cache reuses the body when collision geometry is unchanged")
	_check(world.set_voxel(Vector3i(0, 0, 0), 1), "restore stone voxel")
	# Collision change rebuilds.
	_chunk_rebuild_probe(world)
	# Traversable ghost world.
	_supply_cells = {Vector3i(2, 1, 2): 200}
	var ghost_world := VoxelWorld.new()
	ghost_world.set_chunk_size(8)
	ghost_world.set_view_distance(0)
	ghost_world.set_vertical_radius(0)
	ghost_world.set_worker_threads(1)
	ghost_world.set_stream_center(Vector3(4, 4, 4))
	ghost_world.set_registry(registry)
	ghost_world.chunk_requested.connect(func(coord: Vector3i):
		var ids := PackedInt32Array()
		ids.resize(512)
		ids.fill(0)
		ids[2 + 1 * 8 + 2 * 64] = 200
		var orientations := PackedByteArray()
		orientations.resize(512)
		orientations.fill(0)
		ghost_world.supply_chunk_volume(coord, ids, orientations)
	)
	root.add_child(ghost_world)
	var ghost_loaded := await _wait_loaded(ghost_world, Vector3i(0, 0, 0))
	var ghost_info: Dictionary = ghost_world.get_chunk_info(Vector3i(0, 0, 0))
	_check(ghost_loaded and bool(ghost_info.get("has_mesh", false)) and not bool(ghost_info.get("has_collision", false)) and int(ghost_info.get("collision_shapes", 0)) == 0, "voxel without collision shape renders with no collider (traversable)")
	_check(bool(ghost_world.raycast_voxel(Vector3(2.5, 3.0, 2.5), Vector3(0, -1, 0), 5.0).get("hit", false)), "traversable ghost voxel is still targetable by raycast")
	_check(ghost_world.get_voxel_tags(Vector3i(2, 1, 2)) == PackedStringArray(["ghost"]) and ghost_world.has_voxel_tag(Vector3i(2, 1, 2), "ghost") and not ghost_world.has_voxel_tag(Vector3i(2, 1, 2), "light_source"), "get_voxel_tags / has_voxel_tag expose free voxel tags")
	_check(ghost_world.get_voxel_tags(Vector3i(0, 0, 0)).is_empty() and not ghost_world.has_voxel_tag(Vector3i(0, 0, 0), "ghost"), "tags helpers return empty/false for air")

	# Tags + callable raycast filter on the main world.
	var campfire_cell := Vector3i(2, 1, 2)
	_check(world.has_voxel_tag(campfire_cell, "light_source") and world.has_voxel_tag(campfire_cell, "campfire") and world.get_voxel_tags(campfire_cell).has("decorative"), "campfire cell exposes its tags")
	var default_hit: Dictionary = world.raycast_voxel(Vector3(2.5, 3.5, 2.5), Vector3.DOWN, 6.0)
	_check(bool(default_hit.get("hit", false)) and default_hit.get("cell") == campfire_cell and int(default_hit.get("voxel_id", 0)) == 100 and (default_hit.get("tags", PackedStringArray()) as PackedStringArray).has("light_source"), "raycast returns cell, voxel_id and tags")
	var calls: Array = []
	var filtered_hit: Dictionary = world.raycast_voxel(Vector3(2.5, 3.5, 2.5), Vector3.DOWN, 6.0, func(cell, voxel_id, tags):
		calls.append({"cell": cell, "id": voxel_id, "tags": tags})
		return not (tags as PackedStringArray).has("light_source")
	)
	_check(bool(filtered_hit.get("hit", false)) and filtered_hit.get("cell") == Vector3i(2, 0, 2) and int(filtered_hit.get("voxel_id", 0)) == 1, "callable raycast filter skips rejected voxels and continues to the next hit")
	var saw_air := false
	for call in calls:
		if int((call as Dictionary)["id"]) == 0:
			saw_air = true
	_check(calls.size() >= 2 and not saw_air and (calls[0] as Dictionary)["cell"] == campfire_cell and ((calls[0] as Dictionary)["tags"] as PackedStringArray).has("decorative"), "raycast filter is only called for non-air voxels with (cell, voxel_id, tags)")
	var start_filtered: Dictionary = world.raycast_voxel(Vector3(2.5, 1.5, 2.5), Vector3.DOWN, 4.0, func(cell, voxel_id, tags):
		return int(voxel_id) == 1
	)
	_check(bool(start_filtered.get("hit", false)) and start_filtered.get("cell") == Vector3i(2, 0, 2), "starting inside a rejected voxel continues traversal with the filter")
	var accept_all: Dictionary = world.raycast_voxel(Vector3(2.5, 3.5, 2.5), Vector3.DOWN, 6.0, func(_c, _id, _tags): return 1)
	_check(not bool(accept_all.get("hit", true)), "non-boolean filter results are rejected")

	# ------------------------------------------------------------------
	# Dynamic light manager: defaults, budgets, shadows, culling, priority, flicker, unload
	# ------------------------------------------------------------------
	var camera := Camera3D.new()
	camera.position = Vector3(4.0, 3.0, 4.0)
	root.add_child(camera)
	var manager := VoxelLightManager.new()
	root.add_child(manager)
	manager.world = world
	manager.camera = camera
	_check(manager.max_lights == 32 and manager.max_shadow_lights == 4 and is_equal_approx(manager.max_distance, 64.0), "light manager defaults are 32 lights / 4 shadows / 64 m")
	manager.refresh()
	# 6 campfires + lamp_high + spot_probe = 8 lights
	_check(manager.get_active_light_count() == 8, "light manager collects all luminous cells of loaded chunks (8 active)")
	_check(manager.get_shadow_light_count() == 4, "default shadow budget caps shadowed lights at 4")
	var spot_nodes := 0
	for node in manager._pool:
		if node != null and node.visible and node is SpotLight3D:
			spot_nodes += 1
	_check(spot_nodes == 1, "pooled lights use OmniLight3D and SpotLight3D nodes")
	manager.max_lights = 1
	manager.refresh()
	var debug_one: Array = manager.get_debug_lights()
	_check(manager.get_active_light_count() == 1 and int((debug_one[0] as Dictionary)["priority"]) == 10 and int((debug_one[0] as Dictionary)["cell"].y) == 1, "light budget keeps the highest-priority light first")
	manager.max_lights = 32
	manager.max_shadow_lights = 2
	manager.refresh()
	_check(manager.get_shadow_light_count() == 2, "max_shadow_lights budget is honored")
	manager.max_distance = 0.5
	manager.refresh()
	_check(manager.get_active_light_count() == 0, "distance culling drops lights beyond max_distance")
	manager.max_distance = 64.0
	manager.max_shadow_lights = 4
	manager.refresh()
	# Deterministic flicker between two managers at the same clock time.
	var manager_b := VoxelLightManager.new()
	root.add_child(manager_b)
	manager_b.world = world
	manager_b.camera = camera
	manager.advance_time(0.25)
	manager_b.advance_time(0.25)
	manager.refresh()
	manager_b.refresh()
	var energies_a: Array = []
	var energies_b: Array = []
	for light_info in manager.get_debug_lights():
		energies_a.append(float((light_info as Dictionary)["energy"]))
	for light_info in manager_b.get_debug_lights():
		energies_b.append(float((light_info as Dictionary)["energy"]))
	_check(energies_a == energies_b and energies_a.size() == 8, "flicker is deterministic from cell hash and simulation time")
	var flicker_changed := false
	for light_info in manager.get_debug_lights():
		if absf(float((light_info as Dictionary)["energy"]) - 2.4) > 0.0001 and int((light_info as Dictionary)["priority"]) == 0:
			flicker_changed = true
	_check(flicker_changed, "campfire flicker modulates energy around the profile energy")
	manager_b.queue_free()
	# Unload chunk: move streaming far away -> chunk_unloaded clears lights.
	world.set_stream_center(Vector3(500.0, 4.0, 500.0))
	for _i in 10:
		await process_frame
		if not world.is_chunk_loaded(Vector3i(0, 0, 0)):
			break
	await process_frame
	manager.refresh()
	_check(not world.is_chunk_loaded(Vector3i(0, 0, 0)) and manager.get_active_light_count() == 0, "unloading a chunk removes its pooled lights")
	manager.queue_free()
	ghost_world.queue_free()
	world.queue_free()
	camera.queue_free()
	await process_frame

	# Final summary & cleanup.
	_remove_dir(_test_dir)
	print("[voxel] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[voxel] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)


func _chunk_rebuild_probe(world: VoxelWorld) -> void:
	# Replacing a voxel by a traversable one changes collision geometry -> rebuild.
	var builds_before := int(world.get_stats().get("collision_builds", 0))
	world.set_voxel(Vector3i(1, 0, 1), 200)
	var builds_after := int(world.get_stats().get("collision_builds", 0))
	_check(builds_after == builds_before + 1, "collision rebuilds when voxel collision geometry changes")
	world.set_voxel(Vector3i(1, 0, 1), 1)
	_check(int(world.get_stats().get("collision_builds", 0)) == builds_after + 1, "collision rebuilds when solidity is restored")
