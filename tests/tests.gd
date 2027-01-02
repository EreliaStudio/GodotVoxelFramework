extends SceneTree
## Headless test suite for the Godot Voxel Framework core + in-game creator.

const TestTerrain = preload("res://tests/fixtures/test_terrain.gd")

var _failed := 0
var _passed := 0
var _pack: VoxelContentPack


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("[test] ok   ", label)
	else:
		_failed += 1
		print("[test] FAIL ", label)


func _remove_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in dir.get_directories():
		_remove_dir_recursive(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _mesh_signature(mesh: ArrayMesh) -> String:
	if mesh == null or mesh.get_surface_count() == 0:
		return "empty"
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices = arrays[Mesh.ARRAY_INDEX]
	var parts: Array = []
	for p in vertices:
		parts.append("%.2f,%.2f,%.2f" % [p.x, p.y, p.z])
	if indices != null:
		parts.append(str(indices))
	return "|".join(parts)


func _staircase_ngon_shape_data() -> Dictionary:
	# Concave staircase profile in XZ, extruded along Y: 8-vertex concave caps + 8 side quads.
	var profile := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.33), Vector2(0.66, 0.33), Vector2(0.66, 0.66), Vector2(0.33, 0.66), Vector2(0.33, 1), Vector2(0, 1)]
	var polygons: Array = []
	for side in [1.0, 0.0]:
		var order: Array = profile.duplicate()
		if side == 1.0:
			order.reverse()
		var positions: Array = []
		var uvs: Array = []
		for i in order.size():
			var point: Vector2 = order[i]
			positions.append([point.x, side, point.y])
			uvs.append([0.2, 0.3] if i == 0 else [0.1 + point.x * 0.8, 0.1 + point.y * 0.8])
		polygons.append({"slot": "top" if side == 1.0 else "bottom", "positions": positions, "uvs": uvs, "name": "Escalier"})
	for i in profile.size():
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[(i + 1) % profile.size()]
		polygons.append({"slot": "side", "positions": [[a.x, 1, a.y], [b.x, 1, b.y], [b.x, 0, b.y], [a.x, 0, a.y]], "uvs": [[0, 0], [1, 0], [1, 1], [0, 1]]})
	return {"slots": ["top", "bottom", "side"], "polygons": polygons}


func _run() -> void:
	print("[test] === Core content / pack ===")
	_remove_dir_recursive("user://test_pack")
	_remove_dir_recursive("user://exports")
	_pack = VoxelContentPack.load_or_create("user://test_pack")
	_pack.load_dir("user://test_pack")
	_check(_pack.shape_defs.size() == 9, "starter pack loads 9 shapes")
	_check(_pack.voxel_defs.size() == 25, "starter pack loads 25 voxels")
	_check(_pack.part_defs.size() == 6, "starter pack loads 6 model parts")
	_check(_pack.model_defs.size() == 2, "starter pack loads 2 models")
	_check(_pack.anim_defs.size() == 2, "starter pack loads 2 animations")
	_check(_pack.validate().is_empty(), "starter pack validates clean: %s" % str(_pack.validate()))
	# A working copy from an older bundled pack version is replaced by the new starter pack.
	_remove_dir_recursive("user://test_pack_old")
	DirAccess.make_dir_recursive_absolute("user://test_pack_old")
	var old_file := FileAccess.open("user://test_pack_old/pack.json", FileAccess.WRITE)
	old_file.store_string('{"format": 1, "id": "old", "name": "Old", "version": "1.0.0"}')
	old_file.close()
	var upgraded := VoxelContentPack.load_or_create("user://test_pack_old")
	_check(str(upgraded.manifest.get("version", "")) == "2.0.0" and upgraded.shape_defs.size() == 9 and upgraded.voxel_defs.size() == 25 and upgraded.material_defs.size() == 1, "older working pack is reseeded from a newer bundled starter pack")
	_remove_dir_recursive("user://test_pack_old")

	# Sparkle-based default shapes.
	for spec in [["slab", 6], ["slope", 5], ["stairs", 10]]:
		var shape: VoxelShape = _pack.shape_resource(str(spec[0]))
		_check(shape != null, "shape %s exists" % spec[0])
		_check(shape != null and shape.polygon_count() == int(spec[1]), "shape %s has %d polygons (got %d)" % [spec[0], int(spec[1]), shape.polygon_count() if shape != null else -1])
		_check(shape != null and shape.validate().is_empty(), "shape %s validates clean" % spec[0])
		_check(shape != null and not shape.is_full_cube(), "shape %s is not a full cube" % spec[0])

	# Wall / muret custom shapes (thin panel and low wall with cap).
	for shape_id in ["wall", "muret"]:
		var custom_shape: VoxelShape = _pack.shape_resource(shape_id)
		_check(custom_shape != null, "shape %s exists" % shape_id)
		_check(custom_shape != null and custom_shape.polygon_count() >= 6, "shape %s has CSG polygons (%d)" % [shape_id, custom_shape.polygon_count() if custom_shape != null else -1])
		_check(custom_shape != null and custom_shape.validate().is_empty(), "shape %s validates clean" % shape_id)
		_check(custom_shape != null and not custom_shape.is_full_cube(), "shape %s is not a full cube" % shape_id)
	var wall_shape: VoxelShape = _pack.shape_resource("wall")
	_check(wall_shape != null and wall_shape.polygon_count() == 6, "wall is a thin 1x1x0.25 panel")

	# Shape JSON data round-trip + concave staircase N-gon face support.
	var roundtrip := VoxelShape.new()
	roundtrip.make_box(1.0)
	var rt_before: Dictionary = roundtrip.get_polygon(0)
	roundtrip.set_shape_data(VoxelContentPack.shape_to_dict(roundtrip).duplicate(true))
	var rt_after: Dictionary = roundtrip.get_polygon(0)
	_check(roundtrip.validate().is_empty() and (rt_after["positions"] as PackedVector3Array)[0].is_equal_approx((rt_before["positions"] as PackedVector3Array)[0]) and (rt_after["uvs"] as PackedVector2Array)[0].is_equal_approx((rt_before["uvs"] as PackedVector2Array)[0]), "shape JSON data round-trip preserves polygon positions and UVs")
	var ngon_shape := VoxelContentPack.shape_from_dict(_staircase_ngon_shape_data())
	var ngon_polygon: Dictionary = ngon_shape.get_polygon(0)
	var ngon_info: Dictionary = ngon_shape.get_mesh_info()
	_check(ngon_shape.validate().is_empty() and (ngon_polygon["positions"] as PackedVector3Array).size() == 8 and ngon_shape.get_face_triangles(0).size() == 18 and bool(ngon_info.get("closed", false)) and absf(float(ngon_info.get("material_volume", 0.0)) - 0.66) < 0.01, "concave 8-vertex staircase face validates, ear-clips to 6 triangles and closes the solid")
	var bowtie := VoxelShape.new()
	bowtie.set_slots(PackedStringArray(["top"]))
	bowtie.set_polygons([{"slot": "top", "positions": PackedVector3Array([Vector3(0, 1, 0), Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(0, 1, 1)]), "uvs": PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])}])
	_check(not bowtie.validate().is_empty(), "self-intersecting polygon is rejected by shape validation")
	_pack.shape_defs["ngon_test"] = {"id": "ngon_test", "name": "Ngon test", "data": _staircase_ngon_shape_data()}
	_pack.voxel_defs["ngon_test_voxel"] = {"id": "ngon_test_voxel", "name": "Ngon test voxel", "registry_id": 990, "render": {"shape": "ngon_test"}, "material": "starter", "slots": {"top": {"tile": 5}, "bottom": {"tile": 9}, "side": {"tile": 2}}}
	var ngon_registry: VoxelRegistry = _pack.build_registry()
	var ngon_mesh: ArrayMesh = ngon_registry.build_definition_mesh(ngon_registry.get_definition(990), 0)
	var ngon_arrays: Array = ngon_mesh.surface_get_arrays(0)
	var ngon_normals: PackedVector3Array = ngon_arrays[Mesh.ARRAY_NORMAL]
	var ngon_uvs: PackedVector2Array = ngon_arrays[Mesh.ARRAY_TEX_UV]
	var ngon_cap_vertices := 0
	var ngon_uv_rect_ok := true
	var ngon_custom_uv := false
	for i in ngon_normals.size():
		if ngon_normals[i].y > 0.9:
			ngon_cap_vertices += 1
			var uv: Vector2 = ngon_uvs[i]
			# starter atlas 4x4, top tile 5 = col 1 row 1 -> [0.25, 0.5]^2.
			if uv.x < 0.249 or uv.x > 0.501 or uv.y < 0.249 or uv.y > 0.501:
				ngon_uv_rect_ok = false
			if absf(uv.x - 0.30) < 0.002 and absf(uv.y - 0.325) < 0.002:
				ngon_custom_uv = true
	_check(ngon_mesh.get_surface_count() == 1 and ngon_cap_vertices == 18 and ngon_uv_rect_ok and ngon_custom_uv, "concave N-gon mesh ear-clips the cap and adds the selected slot tile offset to edited UVs")
	_pack.shape_defs.erase("ngon_test")
	_pack.voxel_defs.erase("ngon_test_voxel")
	_pack.invalidate()

	# Through-hole / tube shape: profile pushed through the full cube (depth -1), inner walls + UVs.
	var tube_shape := VoxelShape.new()
	tube_shape.make_box(1.0)
	var hole_profile := PackedVector3Array([Vector3(0.3, 1, 0.3), Vector3(0.7, 1, 0.3), Vector3(0.7, 1, 0.7), Vector3(0.3, 1, 0.7)])
	var tube_err: String = tube_shape.push_pull_profile(hole_profile, Vector3.UP, -1.0, "side")
	var tube_info: Dictionary = tube_shape.get_mesh_info()
	var tube_inner_face := -1
	var tube_inner_faces := 0
	var tube_top_hole_face := -1
	var tube_hole_faces := 0
	for i in tube_shape.polygon_count():
		var polygon: Dictionary = tube_shape.get_polygon(i)
		var positions: PackedVector3Array = polygon.get("positions", PackedVector3Array())
		var on_unit_plane := false
		for axis in 3:
			var at_zero := true
			var at_one := true
			for point in positions:
				var coordinate: float = point.x if axis == 0 else (point.y if axis == 1 else point.z)
				if absf(coordinate) > 0.001:
					at_zero = false
				if absf(coordinate - 1.0) > 0.001:
					at_one = false
			if at_zero or at_one:
				on_unit_plane = true
		if not on_unit_plane:
			tube_inner_faces += 1
			if tube_inner_face < 0:
				tube_inner_face = i
		if not (polygon.get("holes", []) as Array).is_empty():
			tube_hole_faces += 1
			if tube_shape.face_normal(i).y > 0.9:
				tube_top_hole_face = i
	_check(tube_err == "" and tube_shape.validate().is_empty() and bool(tube_info.get("closed", false)) and absf(float(tube_info.get("material_volume", 0.0)) - 0.84) < 0.01 and not tube_shape.point_inside(Vector3(0.5, 0.5, 0.5)) and tube_shape.point_inside(Vector3(0.1, 0.5, 0.5)) and tube_inner_faces == 4 and tube_shape.polygon_count() == 10, "pushing a square profile through the cube (depth -1) carves a valid closed tube (10 merged faces, 4 inner walls)")
	var tube_hole_polygon: Dictionary = tube_shape.get_polygon(tube_top_hole_face)
	_check(tube_hole_faces == 2 and tube_top_hole_face >= 0 and (tube_hole_polygon.get("holes", []) as Array).size() == 1 and (tube_hole_polygon["positions"] as PackedVector3Array).size() == 4 and (((tube_hole_polygon["holes"] as Array)[0] as Dictionary)["positions"] as PackedVector3Array).size() == 4 and tube_shape.get_face_triangles(tube_top_hole_face).size() == 24, "tube top/bottom caps merge into single hole faces (4 outer + 4 hole vertices, 8 triangles)")
	# Invalid hole outside the outer loop is rejected.
	var bad_hole_shape := VoxelShape.new()
	bad_hole_shape.set_slots(PackedStringArray(["top"]))
	bad_hole_shape.set_polygons([{"slot": "top", "positions": PackedVector3Array([Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(0, 1, 1)]), "uvs": PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]), "holes": [{"positions": PackedVector3Array([Vector3(0.2, 1, 0.2), Vector3(1.4, 1, 0.2), Vector3(1.4, 1, 0.8), Vector3(0.2, 1, 0.8)]), "uvs": PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])}]}])
	_check(not bad_hole_shape.validate().is_empty() and bad_hole_shape.get_face_triangles(0).is_empty(), "hole face with a hole crossing the outer loop is rejected")
	tube_shape.set_face_uv(tube_inner_face, 0, Vector2(0.25, 0.75))
	tube_shape.set_face_uv(tube_top_hole_face, 4, Vector2(0.8, 0.2))
	var tube_roundtrip := VoxelContentPack.shape_from_dict(VoxelContentPack.shape_to_dict(tube_shape))
	var tube_rt_polygon: Dictionary = tube_roundtrip.get_polygon(tube_top_hole_face)
	_check(tube_roundtrip.validate().is_empty() and (tube_rt_polygon.get("holes", []) as Array).size() == 1 and ((((tube_rt_polygon["holes"] as Array)[0] as Dictionary)["uvs"] as PackedVector2Array)[0]).is_equal_approx(Vector2(0.8, 0.2)) and tube_roundtrip.get_face_triangles(tube_top_hole_face).size() == 24, "shape JSON round-trip preserves hole faces, hole UVs and triangulation")
	var tube_undo_shape := VoxelShape.new()
	tube_undo_shape.set_shape_data(VoxelContentPack.shape_to_dict(tube_shape).duplicate(true))
	var tube_undo_polygon: Dictionary = tube_undo_shape.get_polygon(tube_top_hole_face)
	_check(tube_undo_shape.validate().is_empty() and (tube_undo_polygon.get("holes", []) as Array).size() == 1 and tube_undo_shape.get_face_triangles(tube_top_hole_face).size() == 24, "set_shape_data restores hole faces and their triangulation (Undo snapshot path)")
	var ring_outer := PackedVector3Array([Vector3(0, 0.5, 0), Vector3(1, 0.5, 0), Vector3(1, 0.5, 1), Vector3(0, 0.5, 1)])
	var ring_hole := PackedVector3Array([Vector3(0.3, 0.5, 0.3), Vector3(0.7, 0.5, 0.3), Vector3(0.7, 0.5, 0.7), Vector3(0.3, 0.5, 0.7)])
	var ring_shape := VoxelShape.new()
	ring_shape.set_slots(PackedStringArray(["top", "bottom", "side"]))
	var ring_err: String = ring_shape.push_pull_profile_with_holes(ring_outer, [ring_hole], Vector3.UP, 0.2, "top")
	var ring_top_hole := -1
	for i in ring_shape.polygon_count():
		var rp: Dictionary = ring_shape.get_polygon(i)
		if ring_shape.face_normal(i).y > 0.9 and not (rp.get("holes", []) as Array).is_empty():
			ring_top_hole = i
	_check(ring_err == "" and ring_shape.validate().is_empty() and ring_shape.polygon_count() == 10 and ring_top_hole >= 0 and ring_shape.get_face_triangles(ring_top_hole).size() == 24 and absf(float(ring_shape.get_mesh_info().get("material_volume", 0.0)) - 0.168) < 0.005, "push_pull_profile_with_holes extrudes a closed ring prism (top/bottom hole faces, open center)")
	_pack.shape_defs["tube_test"] = {"id": "tube_test", "name": "Tube test", "data": VoxelContentPack.shape_to_dict(tube_shape)}
	_pack.voxel_defs["tube_test_voxel"] = {"id": "tube_test_voxel", "name": "Tube test voxel", "registry_id": 991, "render": {"shape": "tube_test"}, "material": "starter", "slots": {"top": {"tile": 5}, "bottom": {"tile": 9}, "side": {"tile": 2}}}
	var tube_collision_data: Dictionary = _pack.render_polygons_as_collision_data("tube_test")
	var tube_collision_shape := VoxelContentPack.collision_shape_from_dict(tube_collision_data)
	_check(tube_collision_shape.validate().is_empty() and (tube_collision_data.get("polygons", []) as Array).size() == 24, "copying a hole-face render shape to collision triangulates the ring (the opening stays empty)")
	var tube_registry: VoxelRegistry = _pack.build_registry()
	var tube_alone: Dictionary = tube_registry.debug_mesh_volume({"size": Vector3i(1, 1, 1), "ids": PackedInt32Array([991]), "orientations": PackedByteArray([0])})
	var tube_alone_stats: Dictionary = tube_alone.get("stats", {})
	_check(int(tube_alone.get("triangles", 0)) == 32 and int(tube_alone_stats.get("inner_emitted", 0)) == 1, "isolated tube mesh renders the outer shell and 4 inner walls (32 triangles)")
	var tube_surface: Dictionary = (tube_alone.get("surfaces", []) as Array)[0]
	var tube_vertices: PackedVector3Array = tube_surface.get("vertices", PackedVector3Array())
	var tube_normals: PackedVector3Array = tube_surface.get("normals", PackedVector3Array())
	var tube_uvs: PackedVector2Array = tube_surface.get("uvs", PackedVector2Array())
	var tube_inner_vertices := 0
	var tube_inner_uv_ok := true
	var tube_inner_custom := false
	for i in tube_vertices.size():
		var point: Vector3 = tube_vertices[i]
		if absf(tube_normals[i].y) < 0.5 and point.x > 0.25 and point.x < 0.75 and point.z > 0.25 and point.z < 0.75:
			tube_inner_vertices += 1
			var uv: Vector2 = tube_uvs[i]
			# starter atlas 4x4, side tile 2 = col 2 row 0 -> [0.5, 0.75] x [0, 0.25].
			if uv.x < 0.499 or uv.x > 0.751 or uv.y < -0.001 or uv.y > 0.251:
				tube_inner_uv_ok = false
			if absf(uv.x - (0.5 + 0.25 / 4.0)) < 0.002 and absf(uv.y - (0.75 / 4.0)) < 0.002:
				tube_inner_custom = true
	_check(tube_inner_vertices == 24 and tube_inner_uv_ok and tube_inner_custom, "inner tube wall UVs use the slot tile offset and pick up edited UVs")
	var tube_top_vertices := 0
	var tube_top_uv_ok := true
	var tube_top_custom := false
	for i in tube_vertices.size():
		if tube_normals[i].y > 0.9:
			tube_top_vertices += 1
			var top_uv: Vector2 = tube_uvs[i]
			# starter atlas 4x4, top tile 5 = col 1 row 1 -> [0.25, 0.5]^2.
			if top_uv.x < 0.249 or top_uv.x > 0.501 or top_uv.y < 0.249 or top_uv.y > 0.501:
				tube_top_uv_ok = false
			if absf(top_uv.x - (0.25 + 0.8 / 4.0)) < 0.002 and absf(top_uv.y - (0.25 + 0.2 / 4.0)) < 0.002:
				tube_top_custom = true
	_check(tube_top_vertices == 24 and tube_top_uv_ok and tube_top_custom, "top hole face bakes 8 ring triangles with slot tile offset and edited hole UVs")
	var stone_test_id: int = int(_pack.voxel_defs["stone"]["registry_id"])
	var tube_plus_above: Dictionary = tube_registry.debug_mesh_volume({"size": Vector3i(1, 2, 1), "ids": PackedInt32Array([991, stone_test_id]), "orientations": PackedByteArray([0, 0])})
	_check(int((tube_plus_above.get("stats", {}) as Dictionary).get("inner_emitted", 0)) == 1 and int(tube_plus_above.get("triangles", 0)) == 38, "tube inner walls stay visible under a covering neighbour while the neighbour bottom keeps the opening cap")
	var enclosed_ids := PackedInt32Array()
	enclosed_ids.resize(27)
	enclosed_ids.fill(stone_test_id)
	enclosed_ids[13] = 991
	var tube_enclosed: Dictionary = tube_registry.debug_mesh_volume({"size": Vector3i(3, 3, 3), "ids": enclosed_ids, "orientations": PackedByteArray()})
	_check(int((tube_enclosed.get("stats", {}) as Dictionary).get("inner_emitted", 0)) == 0 and int((tube_enclosed.get("stats", {}) as Dictionary).get("inner_skipped_closed", 0)) == 1, "tube inner walls are skipped when the hole is fully enclosed by neighbours")
	_pack.shape_defs.erase("tube_test")
	_pack.voxel_defs.erase("tube_test_voxel")
	_pack.invalidate()

	# Oriented mesh variants via VoxelRegistry.
	var registry: VoxelRegistry = _pack.build_registry()
	var snap: Dictionary = _pack.build_snapshot(true)
	var slope_voxel: VoxelDefinition = registry.get_definition(17)
	_check(slope_voxel != null and slope_voxel.get_render_shape() != null and slope_voxel.get_material_id() == "starter", "slope voxel 17 bound to render shape and material")
	var mesh0: ArrayMesh = registry.build_definition_mesh(slope_voxel, 0)
	var mesh1: ArrayMesh = registry.build_definition_mesh(slope_voxel, 1)
	var mesh4: ArrayMesh = registry.build_definition_mesh(slope_voxel, 4)
	_check(mesh0 != null and mesh0.get_surface_count() == 1, "slope base orientation builds a textured mesh")
	_check(_mesh_signature(mesh0) != _mesh_signature(mesh1), "slope horizontal orientation 90° changes geometry")
	_check(_mesh_signature(mesh0) != _mesh_signature(mesh4), "slope vertical flip changes geometry")
	_check(mesh0.get_surface_count() == 1 and _mesh_signature(mesh0) == _mesh_signature(registry.build_definition_mesh(slope_voxel, 0)), "oriented mesh build is deterministic")
	var wall_voxel: VoxelDefinition = registry.get_definition(20)
	var wall_m0: ArrayMesh = registry.build_definition_mesh(wall_voxel, 0)
	var wall_m1: ArrayMesh = registry.build_definition_mesh(wall_voxel, 1)
	_check(wall_m0 != null and wall_m0.get_surface_count() == 1, "wall voxel 20 builds a textured mesh")
	_check(_mesh_signature(wall_m0) != _mesh_signature(wall_m1), "wall 90° orientation changes geometry")
	var muret_voxel: VoxelDefinition = registry.get_definition(21)
	var muret_m0: ArrayMesh = registry.build_definition_mesh(muret_voxel, 0)
	var muret_m1: ArrayMesh = registry.build_definition_mesh(muret_voxel, 1)
	var muret_m4: ArrayMesh = registry.build_definition_mesh(muret_voxel, 4)
	_check(muret_m0 != null and muret_m0.get_surface_count() == 1, "muret voxel 21 builds a textured mesh")
	_check(_mesh_signature(muret_m0) != _mesh_signature(muret_m1), "muret 90° orientation changes geometry")
	_check(_mesh_signature(muret_m0) != _mesh_signature(muret_m4), "muret vertical flip changes geometry")

	# Model parts: free forms + CSG + generated texture.
	var part := VoxelModelPart.new()
	part.set_part_id("test")
	part.set_part_name("Test")
	part.set_base_color(Color(0.4, 0.6, 0.8))
	part.set_forms([
		{"op": "add", "kind": "box", "position": Vector3.ZERO, "rotation": Vector3.ZERO, "size": Vector3(1, 1, 1), "sides": 6},
		{"op": "subtract", "kind": "box", "position": Vector3(0.35, 0.35, 0.35), "rotation": Vector3.ZERO, "size": Vector3(0.5, 0.5, 0.5), "sides": 6},
		{"op": "add", "kind": "prism", "position": Vector3(0.0, 0.8, 0.0), "rotation": Vector3(0, 45, 0), "size": Vector3(0.5, 0.4, 0.5), "sides": 6},
	])
	part.set_slots([{"name": "top", "position": Vector3(0, 1, 0), "rotation": Vector3.ZERO}])
	_check(part.validate().is_empty(), "CSG part validates: %s" % str(part.validate()))
	var bake_info: Dictionary = part.get_bake_info()
	_check(int(bake_info.get("polygons", 0)) > 6 and int(bake_info.get("triangles", 0)) > 12, "CSG part bakes additive + subtractive forms")
	_check(part.get_slot_position("top") == Vector3(0, 1, 0), "part slot position lookup works")
	var merged_part := VoxelModelPart.new()
	merged_part.set_forms([
		{"op": "add", "kind": "box", "position": Vector3(0, 0.25, 0), "rotation": Vector3.ZERO, "size": Vector3(1, 0.5, 1), "sides": 6},
		{"op": "add", "kind": "box", "position": Vector3(0, 0.75, 0), "rotation": Vector3.ZERO, "size": Vector3(1, 0.5, 1), "sides": 6},
	])
	var merged_info: Dictionary = merged_part.get_bake_info()
	var merged_faces: Array = merged_part.get_baked_faces()
	var all_quads := true
	for face_variant in merged_faces:
		if ((face_variant as Dictionary)["positions"] as PackedVector3Array).size() != 4:
			all_quads = false
	_check(int(merged_info.get("polygons", 0)) == 6 and all_quads and merged_part.validate().is_empty(), "part baking merges coplanar CSG fragments into simple maximal faces")
	var head_part: VoxelModelPart = _pack.build_part("head")
	var head_info: Dictionary = head_part.get_bake_info()
	var head_faces: Array = head_part.get_baked_faces()
	var head_rects: Array = head_info.get("face_rects", [])
	var head_front: Array = []
	for i in head_faces.size():
		var head_face: Dictionary = head_faces[i]
		var head_normal: Vector3 = head_face.get("normal", Vector3.ZERO)
		var head_centroid: Vector3 = head_face.get("centroid", Vector3.ZERO)
		if head_normal.z > 0.99 and head_centroid.z > 0.6:
			head_front.append(i)
	var front_min := Vector2i(1000000, 1000000)
	var front_max := Vector2i(-1000000, -1000000)
	for idx in head_front:
		var fr: Rect2i = head_rects[idx]
		front_min.x = mini(front_min.x, fr.position.x)
		front_min.y = mini(front_min.y, fr.position.y)
		front_max.x = maxi(front_max.x, fr.end.x)
		front_max.y = maxi(front_max.y, fr.end.y)
	var front_size := front_max - front_min
	var front_layout_ok := head_front.size() == 4 and front_size == Vector2i(80, 80)
	var front_left := false
	var front_right := false
	var front_top := false
	var front_bottom := false
	for idx in head_front:
		var fr: Rect2i = head_rects[idx]
		var rel := Rect2i(fr.position - front_min, fr.size)
		if rel.position == Vector2i(0, 0) and rel.size == Vector2i(8, 80):
			front_left = true
		elif rel.position == Vector2i(72, 0) and rel.size == Vector2i(8, 80):
			front_right = true
		elif rel.position == Vector2i(8, 0) and rel.size.x == 64 and rel.size.y >= 40 and rel.size.y < 80:
			front_bottom = true
		elif rel.position.x == 8 and rel.position.y > 0 and rel.end.y == 80 and rel.size.x == 64 and rel.size.y >= 20:
			front_top = true
	front_layout_ok = front_layout_ok and front_left and front_right and front_top and front_bottom
	var front_group_overlap := false
	for i in head_rects.size():
		if head_front.has(i):
			continue
		if (head_rects[i] as Rect2i).intersects(Rect2i(front_min, front_size)):
			front_group_overlap = true
	_check(front_layout_ok and not front_group_overlap, "head front coplanar fragments are packed together as one logical 80x80 group block preserving their relative layout")
	var part_mesh: ArrayMesh = part.build_mesh()
	_check(part_mesh.get_surface_count() == 1, "part builds mesh surface")
	var tex_a: Image = part.generate_texture(128)
	var tex_b: Image = part.generate_texture(128)
	_check(tex_a.get_size() == Vector2i(128, 128), "part texture has requested size")
	_check(tex_a.get_data() == tex_b.get_data(), "part texture generation is deterministic")
	var sized_part := VoxelModelPart.new()
	sized_part.set_forms([{"op": "add", "kind": "box", "position": Vector3.ZERO, "rotation": Vector3.ZERO, "size": Vector3(2.0, 1.0, 0.5), "sides": 6}])
	sized_part.set_slots([{"name": "top", "position": Vector3(2, 2, 2), "rotation": Vector3.ZERO}])
	sized_part.set_pixels_per_unit(64.0)
	var sized_info: Dictionary = sized_part.get_bake_info()
	var rects64: Array = sized_info.get("face_rects", [])
	var unique_sizes := {}
	var all_non_square := true
	for rect_variant in rects64:
		var rect: Rect2i = rect_variant
		unique_sizes[Vector2i(rect.size.x, rect.size.y)] = true
		if rect.size.x == rect.size.y:
			all_non_square = false
	_check(int(sized_info.get("texture_size", 0)) == 512 and is_equal_approx(float(sized_info.get("pixels_per_unit", 0.0)), 64.0) and unique_sizes.size() == 3 and all_non_square, "part atlas packs variable-size non-square face rects sized by physical dimensions")
	var sized_mesh: ArrayMesh = sized_part.build_mesh()
	var sized_arrays: Array = sized_mesh.surface_get_arrays(0)
	var sized_uvs: PackedVector2Array = sized_arrays[Mesh.ARRAY_TEX_UV]
	var uv_min := Vector2(1.0e9, 1.0e9)
	var uv_max := Vector2(-1.0e9, -1.0e9)
	for k in 4:
		uv_min.x = minf(uv_min.x, sized_uvs[k].x)
		uv_min.y = minf(uv_min.y, sized_uvs[k].y)
		uv_max.x = maxf(uv_max.x, sized_uvs[k].x)
		uv_max.y = maxf(uv_max.y, sized_uvs[k].y)
	var first_rect: Rect2i = rects64[0]
	var uv_span := uv_max - uv_min
	_check(absf(uv_span.x - float(first_rect.size.x) / 512.0) < 0.002 and absf(uv_span.y - float(first_rect.size.y) / 512.0) < 0.002, "part mesh UVs span each packed face rect proportionally")
	sized_part.set_pixels_per_unit(32.0)
	var sized_info32: Dictionary = sized_part.get_bake_info()
	var rects32: Array = sized_info32.get("face_rects", [])
	var halved := rects32.size() == rects64.size()
	if halved:
		for i in rects64.size():
			var r64: Rect2i = rects64[i]
			var r32: Rect2i = rects32[i]
			if absf(float(r64.size.x) * 0.5 - float(r32.size.x)) > 1.5 or absf(float(r64.size.y) * 0.5 - float(r32.size.y)) > 1.5:
				halved = false
	_check(halved and is_equal_approx(float(sized_info32.get("pixels_per_unit", 0.0)), 32.0) and int(sized_info32.get("texture_size", 0)) == 512, "pixels-per-unit setting scales every face texture rect proportionally")
	var bad_part := VoxelModelPart.new()
	bad_part.set_forms([{"op": "subtract", "kind": "box", "position": Vector3.ZERO, "rotation": Vector3.ZERO, "size": Vector3(1, 1, 1)}])
	_check(not bad_part.validate().is_empty(), "part without additive form is rejected")

	# Drawn profile forms (SketchUp-style pencil + push/pull): convex, concave, cut, invalid.
	var profile_part := VoxelModelPart.new()
	profile_part.set_slots([{"name": "top", "position": Vector3(0, 1, 0), "rotation": Vector3.ZERO}])
	var square_profile := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1)])
	profile_part.set_forms([{"op": "add", "kind": "profile", "profile": square_profile, "normal": Vector3(0, 1, 0), "depth": 0.5, "position": Vector3.ZERO, "rotation": Vector3.ZERO}])
	_check(profile_part.validate().is_empty(), "convex drawn profile validates")
	_check(int(profile_part.get_bake_info().get("polygons", 0)) == 6 and profile_part.get_baked_faces().size() == 6, "convex drawn profile extrudes to a closed prism with pickable baked faces")
	var l_profile := PackedVector3Array([Vector3(0, 0, 0), Vector3(1.5, 0, 0), Vector3(1.5, 0, 0.5), Vector3(0.5, 0, 0.5), Vector3(0.5, 0, 1.5), Vector3(0, 0, 1.5)])
	profile_part.set_forms([{"op": "add", "kind": "profile", "profile": l_profile, "normal": Vector3(0, 1, 0), "depth": 0.5, "position": Vector3.ZERO, "rotation": Vector3.ZERO}])
	_check(profile_part.validate().is_empty() and int(profile_part.get_bake_info().get("polygons", 0)) > 6, "concave drawn profile is triangulated and validates")
	var pocket_profile := PackedVector3Array([Vector3(0.25, 0.5, 0.25), Vector3(0.75, 0.5, 0.25), Vector3(0.75, 0.5, 0.75), Vector3(0.25, 0.5, 0.75)])
	profile_part.set_forms([
		{"op": "add", "kind": "box", "position": Vector3(0.5, 0.25, 0.5), "rotation": Vector3.ZERO, "size": Vector3(1, 0.5, 1), "sides": 6},
		{"op": "subtract", "kind": "profile", "profile": pocket_profile, "normal": Vector3(0, 1, 0), "depth": 0.25, "position": Vector3.ZERO, "rotation": Vector3.ZERO},
	])
	_check(profile_part.validate().is_empty() and int(profile_part.get_bake_info().get("triangles", 0)) > 12, "profile subtraction cuts a pocket")
	var bowtie_profile := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, 1)])
	profile_part.set_forms([{"op": "add", "kind": "profile", "profile": bowtie_profile, "normal": Vector3(0, 1, 0), "depth": 0.5, "position": Vector3.ZERO, "rotation": Vector3.ZERO}])
	_check(not profile_part.validate().is_empty(), "self-intersecting drawn profile is rejected")
	profile_part.set_forms([{"op": "add", "kind": "profile", "profile": PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 1)]), "normal": Vector3(0, 1, 0), "depth": 0.5, "position": Vector3.ZERO, "rotation": Vector3.ZERO}])
	_check(not profile_part.validate().is_empty(), "non-coplanar drawn profile is rejected")
	profile_part.set_forms([{"op": "add", "kind": "profile", "profile": square_profile, "normal": Vector3(0, 1, 0), "depth": 0.0, "position": Vector3.ZERO, "rotation": Vector3.ZERO}])
	_check(not profile_part.validate().is_empty(), "drawn profile with zero depth is rejected")

	# Model / animation runtime.
	_check(not (snap["models"]["golem"] as VoxelModel).validate().is_empty() == false, "golem model validates")
	var instance := VoxelModelInstance.new()
	instance.setup(snap["models"]["golem"], snap["parts"], snap["animations"])
	_check(instance.get_element_node("body") != null and instance.get_element_node("leg_l") != null, "model instance builds hierarchy")
	_check(instance.get_joint_node("body", "arm_l") != null, "model instance creates articulation joint")
	_check(instance.play("walk"), "walk animation can be played")
	instance.playing = false
	instance.seek(0.0)
	var arm_l := instance.get_joint_node("body", "arm_l")
	_check(absf(arm_l.rotation_degrees.x - 28.0) < 0.01, "walk t=0 sets arm_l rotation to 28° (got %.2f)" % arm_l.rotation_degrees.x)
	instance.seek(0.5)
	_check(absf(arm_l.rotation_degrees.x + 28.0) < 0.01, "walk t=0.5 sets arm_l rotation to -28°")
	_check(instance.play("idle"), "idle animation can be played")
	instance.playing = false
	instance.seek(1.2)
	var crystal := instance.get_element_node("crystal")
	_check(crystal.scale.y > 1.1 and crystal.scale.y < 1.25, "idle scale track animates crystal")
	var head_joint := instance.get_joint_node("body", "head")
	_check(head_joint.rotation_degrees.y > 10.0, "idle rotation track animates head joint")
	instance.stop_animation()
	_check(absf(head_joint.rotation_degrees.y) < 0.01 and absf(crystal.scale.y - 1.0) < 0.01, "stop_animation restores base pose")
	instance.free()

	# Pack hashing + zip export.
	var hash_before := _pack.content_hash()
	_check(hash_before.length() == 64, "content hash is a SHA-256 hex digest")
	_check(_pack.content_hash() == hash_before, "content hash is stable across calls")
	var zip_path := "user://test_export.zip"
	_check(_pack.export_zip(zip_path), "pack exports to zip")
	var reader := ZIPReader.new()
	_check(reader.open(zip_path) == OK, "exported zip opens")
	var zip_files: PackedStringArray = reader.get_files()
	_check(zip_files.has("pack.json") and zip_files.has("shapes/slope.json") and zip_files.has("materials/starter.json") and zip_files.has("collision_shapes/cube_collision.json") and zip_files.has("textures/materials/starter.png"), "zip contains manifest, material, collision shape, shape and atlas texture")
	_check(reader.read_file("pack.json").size() > 0, "zip entry can be read")
	reader.close()
	_check(_pack.content_hash() == hash_before, "zip export leaves content hash unchanged")
	_check(not _pack.content_hash().is_empty() and hash_before != "0".repeat(64), "hash is non trivial")

	# Reload from disk and compare hash.
	var reloaded := VoxelContentPack.new()
	reloaded.load_dir("user://test_pack")
	_check(reloaded.content_hash() == hash_before, "reloaded pack has identical content hash")

	print("[test] === Voxel world (3D chunks, streaming, orientation, raycast) ===")
	var world := VoxelWorld.new()
	world.set_seed(2026)
	world.set_chunk_size(16)
	world.set_view_distance(2)
	world.set_vertical_radius(2)
	world.set_stream_center(Vector3(0.5, 12.0, 20.5))
	world.set_registry(snap["registry"])
	var terrain_gen: VoxelGenerator = TestTerrain.flat_generator(_pack, 10)
	terrain_gen.add_pass(MiniVoxelWorldGenerator.create_spawn_prefabs_pass())
	terrain_gen.chunk_size = 16
	terrain_gen.attach(world)
	root.add_child(world)
	var spawn_prefab_path := MiniVoxelWorldGenerator.PREFAB_DIR.path_join(MiniVoxelWorldGenerator.SPAWN_PREFAB_ID + ".json")
	var course_prefab_path := MiniVoxelWorldGenerator.PREFAB_DIR.path_join(MiniVoxelWorldGenerator.COURSE_PREFAB_ID + ".json")
	var room_chunks := TestTerrain.prefab_chunk_coords(spawn_prefab_path, 16)
	var course_chunks := TestTerrain.prefab_chunk_coords(course_prefab_path, 16)
	var required_chunks := {}
	for coord in room_chunks:
		required_chunks[coord] = true
	for coord in course_chunks:
		required_chunks[coord] = true
	var frames := 0
	var room_ready := false
	while frames < 500:
		await process_frame
		frames += 1
		room_ready = true
		for coord in required_chunks.keys():
			if not world.is_chunk_loaded(coord):
				room_ready = false
				break
		if room_ready:
			break
	_check(room_ready, "world streams all chunks required by the spawn prefabs (%d loaded, %d frames)" % [int(world.get_stats().get("loaded_chunks", 0)), frames])
	_check(terrain_gen.sample_height(0, -16) == 10 and world.get_voxel(Vector3i(0, 10, -16)) != 0 and world.get_voxel(Vector3i(0, 11, -16)) == 0, "spawn plateau is flattened by the game-layer terrain pass attached to the world")
	var room_prefab := PrefabStore.load_file(spawn_prefab_path)
	var room_blocks := ((room_prefab.get("data", {}) as Dictionary).get("blocks", []) as Array).size() if bool(room_prefab.get("ok", false)) else 0
	_check(room_blocks > 1500 and world.get_voxel(Vector3i(-8, 11, 10)) == 8, "spawn_room prefab inserted at world origin is baked into streamed chunks (%d blocks)" % room_blocks)
	_check(world.get_voxel(Vector3i(-8, 11, 10)) == 8, "great hall wall built from bricks")
	_check(world.get_voxel(Vector3i(0, 18, 3)) == 0, "north doorway opening is air")
	_check(world.get_voxel(Vector3i(-7, 14, 8)) == 12 and world.get_voxel_orientation(Vector3i(-7, 14, 8)) == 4, "mezzanine uses upside-down slab_planks")
	_check(world.get_voxel(Vector3i(-3, 14, 14)) == 17 and world.get_voxel_orientation(Vector3i(-3, 14, 14)) == 2, "slope ramp reaches the mezzanine")
	_check(world.get_voxel(Vector3i(-2, 16, 7)) == 15 and world.get_voxel_orientation(Vector3i(-2, 16, 7)) == 1, "grand staircase uses north-ascending stair blocks")
	_check(world.get_voxel(Vector3i(-3, 18, 0)) == 14 and world.get_voxel_orientation(Vector3i(-3, 18, 0)) == 1, "corridor side window oriented through X")
	_check(world.get_voxel(Vector3i(0, 22, -10)) != 0 and world.get_voxel(Vector3i(0, 23, -10)) == 0, "small room has a roof")
	_check(world.get_voxel(Vector3i(0, 10, 23)) == 8, "paved path cell at spawn")
	var course_covered := not room_chunks.is_empty() and not course_chunks.is_empty()
	for coord in room_chunks:
		if not world.is_chunk_loaded(coord):
			course_covered = false
	for coord in course_chunks:
		if not world.is_chunk_loaded(coord):
			course_covered = false
	_check(course_covered, "physics_course prefab chunks stream alongside the spawn room")
	var course_prefab := PrefabStore.load_file(course_prefab_path)
	var course_blocks := ((course_prefab.get("data", {}) as Dictionary).get("blocks", []) as Array).size() if bool(course_prefab.get("ok", false)) else 0
	_check(course_blocks > 300 and world.get_voxel(Vector3i(11, 11, 25)) == 21, "physics_course prefab inserted at world origin is baked into streamed chunks (%d blocks)" % course_blocks)
	_check(world.get_voxel(Vector3i(10, 11, 27)) == 12 and world.get_voxel_orientation(Vector3i(10, 11, 27)) == 0 and world.get_voxel(Vector3i(14, 11, 27)) == 12, "course obstacle rows start with a 5-wide slab curb")
	_check(world.get_voxel(Vector3i(11, 11, 25)) == 21 and world.get_voxel_orientation(Vector3i(11, 11, 25)) == 0 and world.get_voxel(Vector3i(14, 11, 25)) == 21, "course has a 5-wide stone muret row along X")
	_check(world.get_voxel(Vector3i(12, 11, 23)) == 7 and world.get_voxel(Vector3i(10, 11, 23)) == 7 and world.get_voxel(Vector3i(12, 12, 23)) == 0, "course has a 5-wide 1-block-high planks step row")
	_check(world.get_voxel(Vector3i(11, 12, 21)) == 20 and world.get_voxel_orientation(Vector3i(11, 12, 21)) == 0 and world.get_voxel(Vector3i(10, 12, 21)) == 20, "course has a 2-high stone wall row along X")
	_check(world.get_voxel(Vector3i(12, 11, 21)) == 0 and world.get_voxel(Vector3i(13, 12, 21)) == 0 and world.get_voxel(Vector3i(11, 11, 21)) == 20, "course tall wall has a 2-wide 2-high doorway")
	_check(world.get_voxel(Vector3i(11, 14, 16)) == 24 and world.get_voxel_orientation(Vector3i(11, 14, 16)) == 1, "course stone stairs ascend toward -Z")
	_check(world.get_voxel(Vector3i(13, 14, 16)) == 18 and world.get_voxel_orientation(Vector3i(13, 14, 16)) == 1, "course stone slope ramp ascends toward -Z")
	_check(world.get_voxel(Vector3i(12, 14, 14)) == 7 and world.get_voxel(Vector3i(12, 15, 12)) == 21 and world.get_voxel_orientation(Vector3i(12, 15, 12)) == 0, "platform top has a plank floor and a stone muret rail")
	_check(world.get_voxel(Vector3i(10, 15, 14)) == 0 and world.get_voxel(Vector3i(10, 15, 15)) == 0 and world.get_voxel(Vector3i(10, 15, 13)) == 23, "platform west drop lane is open behind a wooden muret")
	_check(world.get_voxel(Vector3i(12, 12, 8)) == 20 and world.get_voxel_orientation(Vector3i(12, 12, 8)) == 1, "course enclosure interior partition is a thin wall along Z")
	_check(world.get_voxel(Vector3i(12, 11, 5)) == 0 and world.get_voxel(Vector3i(12, 14, 5)) == 20, "north doorway is open under its lintel")
	var batch_edits: Array = [
		{"cell": Vector3i(8, 12, 9), "id": 15, "turns": 1, "flip": true},
		{"cell": Vector3i(8, 13, 9), "id": 17, "turns": 2},
	]
	_check(world.apply_voxel_edits(batch_edits) == 2, "batch voxel edits apply")
	_check(world.get_voxel(Vector3i(8, 12, 9)) == 15 and world.get_voxel_orientation(Vector3i(8, 12, 9)) == 5, "batch edit stores voxel and orientation bits")
	var surface_y := terrain_gen.sample_height(8, 8)
	var surface_cell := Vector3i(8, surface_y, 8)
	var original_id := world.get_voxel(surface_cell)
	_check(original_id != 0, "terrain surface voxel exists at (8, %d, 8)" % surface_y)
	_check(world.set_voxel_oriented(surface_cell, 17, 1, true), "set_voxel_oriented succeeds on loaded chunk")
	_check(world.get_voxel(surface_cell) == 17, "oriented voxel id stored")
	_check(world.get_voxel_orientation(surface_cell) == 5, "orientation bits stored (90° + vertical flip)")
	_check(world.raycast_voxel(Vector3(8.5, float(surface_y) + 6.0, 8.5), Vector3(0, -1, 0), 12.0).get("hit", false), "voxel raycast hits placed voxel")
	_check(world.set_voxel(surface_cell, 0), "voxel can be removed")
	_check(world.get_voxel(surface_cell) == 0, "removed voxel reads as air")
	_check(not world.has_method("set_terrain_profile") and not world.has_method("get_terrain_profile") and not world.has_method("get_terrain_height_at") and not world.has_method("debug_generate_chunk") and not world.has_method("generate_chunk_volume") and not world.has_method("set_remote_source"), "VoxelWorld exposes no built-in terrain generation or remote-source toggle")
	terrain_gen.detach()
	world.queue_free()
	await process_frame
	await process_frame

	print("[test] === In-game creator ===")
	var creator := VoxelCreator.new()
	root.add_child(creator)
	creator.setup(_pack)
	_check(creator.get_page("material") != null and creator.get_page("shape") != null and creator.get_page("collision_shape") != null and creator.get_page("voxel") != null and creator.get_page("part") != null and creator.get_page("model") != null and creator.get_page("animation") != null, "creator builds its seven pages")

	# Material page: create, edit fields, import atlas, duplicate, delete.
	creator.open_page("material")
	var material_page = creator.get_page("material")
	var material_count := _pack.material_defs.size()
	var material_menu: PopupMenu = material_page._document_bar.open_button.get_popup()
	material_page._document_bar._populate(material_menu)
	_check(not ("_list_box" in material_page) and material_page._document_bar != null and material_page._document_bar.open_button.tooltip_text == "Ouvrir un matériau" and material_menu.item_count == material_count and material_page._delete_button.text == "" and material_page._document_bar.get_button("import").text == "", "material page has no left list and exposes icon-only document-bar actions with an Ouvrir un matériau menu")
	material_page._on_new()
	_check(_pack.material_defs.size() == material_count + 1, "material page creates a new material")
	var new_material_id: String = material_page._selected_id
	_check(FileAccess.file_exists(_pack.material_texture_path(new_material_id)), "new material gets a placeholder atlas PNG")
	material_page._on_pbr_changed(0.4, 0.25)
	_check(is_equal_approx(float(_pack.material_defs[new_material_id]["roughness"]), 0.4) and is_equal_approx(float(_pack.material_defs[new_material_id]["metallic"]), 0.25), "material page edits roughness and metallic")
	material_page._on_emission_energy_changed(2.5)
	_check(is_equal_approx(float(_pack.material_defs[new_material_id]["emission"]["energy"]), 2.5), "material page edits emission energy")
	material_page._on_alpha_selected(0)
	VoxelCreatorUi.option_select(material_page._alpha_select, "alpha_scissor")
	material_page._on_alpha_selected(0)
	_check(str(_pack.material_defs[new_material_id]["alpha_mode"]) == "alpha_scissor", "material page edits alpha mode")
	var temp_atlas := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	temp_atlas.fill(Color(0.2, 0.8, 0.4, 1.0))
	temp_atlas.save_png("user://test_material_import.png")
	_check(_pack.import_material_atlas(new_material_id, ProjectSettings.globalize_path("user://test_material_import.png"), "textures/materials/imported_test.png") and FileAccess.file_exists(_pack.material_texture_path(new_material_id)), "material atlas import copies the PNG into the pack")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_material_import.png"))
	material_page._on_duplicate()
	_check(_pack.material_defs.size() == material_count + 2, "material page duplicates material")
	material_page._on_delete()
	_check(_pack.material_defs.size() == material_count + 1, "material page deletes duplicated material")
	material_page._select(new_material_id, true)
	material_page._on_delete()
	_check(_pack.material_defs.size() == material_count, "material page deletes created material")

	# Collision page: create, add prism, undo, copy-import render shape, delete.
	creator.open_page("collision_shape")
	var collision_page = creator.get_page("collision_shape")
	var collision_count := _pack.collision_shape_defs.size()
	collision_page._on_new()
	_check(_pack.collision_shape_defs.size() == collision_count + 1, "collision page creates a new geometry-only collision shape")
	var new_collision_id: String = collision_page._selected_id
	_check(collision_page._shape != null and collision_page._shape.is_full_cube(), "new collision shape starts as a unit cube")
	_check(not collision_page.has_method("_apply_add_prism") and not collision_page.has_method("_apply_add_box") and not collision_page.has_method("_apply_subtract_box") and not collision_page.has_method("_apply_extrude") and not collision_page.has_method("_apply_hole") and not collision_page.has_method("_on_reset_cube") and not collision_page.has_method("_init_legacy_inputs") and not collision_page.has_node("LegacyInputs") and not collision_page._shape.has_method("extrude_face"), "collision page and kernel expose no legacy box/prism/extrude/hole/reset APIs")
	collision_page._import_from_render("stairs")
	var imported_collision: Dictionary = _pack.collision_shape_defs[new_collision_id]["data"]
	_check((imported_collision["polygons"] as Array).size() == _pack.shape_defs["stairs"]["data"]["polygons"].size() and collision_page._shape.validate().is_empty(), "collision page import-copy replaces geometry from the render shape (positions only)")
	var imported_clean := true
	for polygon_variant in imported_collision["polygons"]:
		if (polygon_variant as Dictionary).has("slot") or (polygon_variant as Dictionary).has("uvs"):
			imported_clean = false
	_check(imported_clean, "import-copied collision polygons strip slots and UVs")
	# Shared SketchUp workspace on Collision: empty ground drawing + push/pull.
	var collision_ws: VoxelSketchWorkspace = collision_page._workspace
	collision_page._on_clear_shape()
	await process_frame
	_check(collision_page._faces.is_empty() and collision_ws.get_tool() == "pencil" and collision_page._preview.camera.global_position.y > 0.0, "collision clear leaves an empty shape and the pencil tool frames y=0 from above")
	var collision_ground := [Vector3(0.25, 0, 0.25), Vector3(0.75, 0, 0.25), Vector3(0.5, 0, 0.75)]
	for pt in collision_ground:
		var c_screen: Vector2 = collision_page._preview.project(pt)
		collision_ws.simulate_pointer_moved(c_screen)
		collision_ws.simulate_click(c_screen)
		await process_frame
	_check(collision_ws.pencil_point_count() == 3 and collision_ws.get_tool() == "pencil" and collision_page._sketch.stroke_count() == 2 and collision_page._sketch.face_count() == 0, "collision pencil clicks add open strokes on the y=0 ground plane")
	var c_first: Vector2 = collision_page._preview.project(collision_ground[0])
	collision_ws.simulate_pointer_moved(c_first)
	collision_ws.simulate_click(c_first)
	await process_frame
	_check(collision_ws.get_tool() == "pencil" and collision_page._sketch.stroke_count() == 3 and collision_page._sketch.face_count() == 1, "closing a collision stroke loop creates a planar sketch face")
	collision_ws.set_tool("pushpull")
	await process_frame
	var c_face_screen: Vector2 = collision_page._preview.project(Vector3(0.5, 0.0, 0.4167))
	collision_ws.simulate_pointer_moved(c_face_screen)
	collision_ws.simulate_click(c_face_screen)
	await process_frame
	collision_ws.set_push_depth(0.4, true)
	_check(collision_ws.is_push_active() and collision_ws.is_push_valid() and collision_ws.is_push_preview_shown(), "collision push/pull on a sketch face updates a live preview and numeric depth")
	collision_ws.commit_push()
	await process_frame
	_check(collision_page._shape.polygon_count() == 5 and collision_page._shape.validate().is_empty() and collision_page._sketch.stroke_count() == 0 and collision_page._sketch.face_count() == 0, "collision push/pull commits a valid prism and consumes the old sketch strokes")
	collision_ws.set_tool("pushpull")
	await process_frame
	var collision_top := -1
	for i in collision_page._faces.size():
		var cn: Vector3 = collision_page._faces[i].get("normal", Vector3.UP)
		if cn.y > 0.9:
			collision_top = i
			break
	_check(collision_top >= 0, "collision baked faces are available for push/pull picking")
	if collision_top >= 0:
		var cut_before: int = collision_page._undo_stack.size()
		collision_ws.simulate_click(collision_page._preview.project(collision_page._faces[collision_top].get("centroid", Vector3.ZERO)))
		await process_frame
		collision_ws.set_push_depth(-0.15, true)
		collision_ws.commit_push()
		await process_frame
		_check(collision_page._shape.validate().is_empty() and collision_page._undo_stack.size() == cut_before + 1, "pulling a collision face inward carves a valid pocket")
	collision_page._on_delete()
	_check(_pack.collision_shape_defs.size() == collision_count, "collision page deletes collision shape")

	# Shape page: create, shared workspace modeling, delete.
	creator.open_page("shape")
	var shape_page = creator.get_page("shape")
	var shape_count := _pack.shape_defs.size()
	shape_page._on_new()
	_check(_pack.shape_defs.size() == shape_count + 1, "shape page creates a new shape")
	var new_shape_id: String = shape_page._selected_id
	_check(not shape_page.has_method("_apply_extrude") and not shape_page.has_method("_apply_hole") and not shape_page.has_method("_on_reset_cube") and not shape_page._shape.has_method("extrude_face") and not shape_page._shape.has_method("extrude_profile"), "form page and shape kernel expose no legacy extrude/hole/reset APIs")
	# Shared SketchUp workspace on Forme: empty ground drawing + push/pull face.
	var shape_ws: VoxelSketchWorkspace = shape_page._workspace
	shape_page._on_clear_shape()
	await process_frame
	_check(shape_page._faces.is_empty() and shape_ws.get_tool() == "pencil" and shape_page._preview.camera.global_position.y > 0.0, "cleared shape lets the pencil tool frame the y=0 ground plane")
	var shape_ground := [Vector3(0.25, 0, 0.25), Vector3(0.75, 0, 0.25), Vector3(0.5, 0, 0.75)]
	for pt in shape_ground:
		var s_screen: Vector2 = shape_page._preview.project(pt)
		shape_ws.simulate_pointer_moved(s_screen)
		shape_ws.simulate_click(s_screen)
		await process_frame
	_check(shape_ws.get_tool() == "pencil" and shape_ws.pencil_point_count() == 3 and shape_page._sketch.stroke_count() == 2 and shape_page._sketch.face_count() == 0, "pencil places open strokes one click at a time without creating a face yet")
	var s_first: Vector2 = shape_page._preview.project(shape_ground[0])
	shape_ws.simulate_pointer_moved(s_first)
	shape_ws.simulate_click(s_first)
	await process_frame
	_check(shape_ws.get_tool() == "pencil" and shape_page._sketch.stroke_count() == 3 and shape_page._sketch.face_count() == 1, "closing a planar loop with a stroke creates a sketch face without switching to push/pull")
	shape_ws.set_tool("pushpull")
	await process_frame
	shape_ws.simulate_pointer_moved(shape_page._preview.project(Vector3(0.5, 0.0, 0.4167)))
	shape_ws.simulate_click(shape_page._preview.project(Vector3(0.5, 0.0, 0.4167)))
	await process_frame
	shape_ws.set_push_depth(0.5, true)
	_check(shape_ws.is_push_active() and shape_ws.is_push_valid() and shape_ws.is_push_preview_shown(), "push/pull on a detected sketch face previews the live extrusion")
	shape_ws.commit_push()
	await process_frame
	_check(shape_page._shape.polygon_count() == 5 and shape_page._shape.validate().is_empty() and shape_page._sketch.stroke_count() == 0 and shape_page._sketch.face_count() == 0, "extruding a sketch face commits a valid solid and removes the old strokes/face")
	shape_ws.set_tool("pushpull")
	await process_frame
	var volume_before_face_push := float(shape_page._shape.get_mesh_info().get("material_volume", 0.0))
	var shape_top := -1
	for i in shape_page._faces.size():
		var sn: Vector3 = shape_page._faces[i].get("normal", Vector3.UP)
		if sn.y > 0.9:
			shape_top = i
			break
	if shape_top >= 0:
		shape_ws.simulate_click(shape_page._preview.project(shape_page._faces[shape_top].get("centroid", Vector3.ZERO)))
		await process_frame
		shape_ws.set_push_depth(0.2, true)
		shape_ws.commit_push()
		await process_frame
		_check(float(shape_page._shape.get_mesh_info().get("material_volume", 0.0)) > volume_before_face_push + 0.01 and shape_page._shape.polygon_count() >= 5 and shape_page._shape.validate().is_empty(), "pushing a shape face outward extrudes a valid prism (coplanar faces merge cleanly)")
	# Contextual face inspector on Forme: select face, rename face, rename slot, Escape/back to general info.
	shape_ws.set_tool("select")
	await process_frame
	_check(shape_page._right_panel.visible and shape_page._general_panel.visible and not shape_page._face_panel.visible, "form inspector shows general info in select mode")
	shape_ws.set_tool("pencil")
	await process_frame
	var hidden_while_modeling: bool = not shape_page._right_panel.visible
	shape_ws.set_tool("select")
	await process_frame
	_check(hidden_while_modeling and shape_page._right_panel.visible and shape_page._general_panel.visible and not shape_page._face_panel.visible, "form inspector hides while modeling and returns to general info in select mode")
	shape_top = -1
	for i in shape_page._faces.size():
		var sn2: Vector3 = shape_page._faces[i].get("normal", Vector3.UP)
		if sn2.y > 0.9:
			shape_top = i
			break
	if shape_top >= 0:
		var face_click: Vector2 = shape_page._preview.project(shape_page._faces[shape_top].get("centroid", Vector3.ZERO))
		shape_ws.simulate_click(face_click)
		await process_frame
		_check(shape_page._selected_face == shape_top and shape_page._face_panel.visible and not shape_page._general_panel.visible, "clicking a form face selects it and opens the face inspector")
		shape_ws.simulate_click(face_click)
		await process_frame
		_check(shape_page._selected_face == shape_top and shape_page._face_panel.visible, "clicking the already selected face keeps the inspector open without toggling")
		shape_page._on_face_name_changed("Dessus")
		var shaped_polygons: Array = _pack.shape_defs[new_shape_id]["data"]["polygons"]
		_check(shape_page._shape.get_face_name(shape_top) == "Dessus" and str((shaped_polygons[shape_top] as Dictionary).get("name", "")) == "Dessus", "renaming a face stores its name in the shape data")
		# Temporary voxel using the new shape to verify slot rename sync.
		var temp_slots: Dictionary = {}
		for slot_name in shape_page._shape.get_slots():
			temp_slots[str(slot_name)] = {"tile": 0}
		_pack.voxel_defs["slot_sync_test"] = {"id": "slot_sync_test", "name": "Slot sync", "registry_id": 900, "render": {"shape": new_shape_id}, "material": "starter", "slots": temp_slots}
		shape_page._apply_face_slot("custom_face")
		var temp_voxel: Dictionary = _pack.voxel_defs["slot_sync_test"]
		_check(shape_page._shape.get_slots().has("custom_face") and (temp_voxel["slots"] as Dictionary).has("custom_face") and str((shape_page._shape.get_polygon(shape_top) as Dictionary).get("slot", "")) == "custom_face", "renaming a face slot updates the shape slot and syncs referencing voxel slots")
		_pack.voxel_defs.erase("slot_sync_test")
		# Face list selection + Escape deselect.
		shape_page._clear_face_selection()
		await process_frame
		_check(shape_page._general_panel.visible and not shape_page._face_panel.visible and shape_page._face_list_box.get_child_count() == shape_page._faces.size(), "general shape info lists every face")
		shape_page._select_face(shape_top)
		await process_frame
		shape_page._on_uv_spin_changed(0.25, 0, 0)
		var uv_poly: Dictionary = shape_page._shape.get_polygon(shape_top)
		var uv_pack_defs: Array = _pack.shape_defs[new_shape_id]["data"]["polygons"]
		_check(is_equal_approx((uv_poly["uvs"] as PackedVector2Array)[0].x, 0.25) and is_equal_approx(float((uv_pack_defs[shape_top] as Dictionary)["uvs"][0][0]), 0.25), "UV spin edits the face UV and persists it in shape JSON")
		shape_page._on_uv_editor_changed(1, Vector2(0.8, 0.2))
		var uv_poly2: Dictionary = shape_page._shape.get_polygon(shape_top)
		_check((uv_poly2["uvs"] as PackedVector2Array)[1].is_equal_approx(Vector2(0.8, 0.2)) and is_equal_approx((shape_page._uv_v_spins[1] as SpinBox).value, 0.2), "2D UV editor drag updates the face UV and vertex spin fields")
		shape_page._on_uv_row_selected(2)
		_check(shape_page._selected_face_vertex == 2 and shape_page._workspace_selected_vertex() == 2 and (shape_page._uv_row_buttons[2] as Button).theme_type_variation == "PrimaryButton", "selecting a numbered UV vertex highlights it for the 3D face overlay")
		_check(shape_page._shape.set_face_uv(shape_top, 0, Vector2(1.5, 0.0)) != "" and shape_page._shape.validate().is_empty(), "UV values outside [0,1] are rejected")
		var escape_handled: bool = shape_ws.handle_escape()
		await process_frame
		_check(escape_handled and shape_page._selected_face == -1 and shape_page._general_panel.visible and not shape_page._face_panel.visible, "Escape deselects the face and restores general shape info")
	# Concave N-gon + triangular faces in the face inspector / UV editor, drag + undo.
	_pack.shape_defs["ngon_ui_test"] = {"id": "ngon_ui_test", "name": "Ngon UI test", "data": _staircase_ngon_shape_data()}
	shape_page._select("ngon_ui_test", true)
	await process_frame
	var ngon_face := -1
	for i in shape_page._faces.size():
		if (shape_page._faces[i].get("positions", PackedVector3Array()) as PackedVector3Array).size() == 8:
			ngon_face = i
			break
	_check(ngon_face >= 0 and (shape_page._faces[ngon_face].get("triangles", PackedInt32Array()) as PackedInt32Array).size() == 18, "shape page exposes a concave 8-vertex face with 6 ear-clipped triangles for the highlight")
	shape_page._select_face(ngon_face)
	await process_frame
	_check(shape_page._uv_row_buttons.size() == 8 and shape_page._uv_editor.triangles.size() == 18, "face inspector creates 8 numbered UV points and matching triangulation for the concave face")
	var ngon_uv_before: PackedVector2Array = shape_page._shape.get_polygon(ngon_face).get("uvs", PackedVector2Array())
	var ngon_undo_before: int = shape_page._undo_stack.size()
	var ngon_editor = shape_page._uv_editor
	var drag_start: Vector2 = ngon_editor._uv_to_local(ngon_uv_before[1])
	var drag_end: Vector2 = ngon_editor._uv_to_local(Vector2(0.78, 0.22))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = drag_start
	ngon_editor._gui_input(press)
	for step in 2:
		var move := InputEventMouseMotion.new()
		move.position = drag_start.lerp(drag_end, float(step + 1) / 2.0)
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		ngon_editor._gui_input(move)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = drag_end
	ngon_editor._gui_input(release)
	await process_frame
	var ngon_uv_after: PackedVector2Array = shape_page._shape.get_polygon(ngon_face).get("uvs", PackedVector2Array())
	var ngon_persisted: Array = _pack.shape_defs["ngon_ui_test"]["data"]["polygons"][ngon_face]["uvs"]
	_check(ngon_uv_after[1].distance_to(ngon_uv_before[1]) > 0.1 and absf(float(ngon_persisted[1][0]) - ngon_uv_after[1].x) < 0.001, "dragging a numbered point on an 8-vertex UV polygon updates and persists UVs")
	_check(shape_page._undo_stack.size() == ngon_undo_before + 1, "a full UV drag records a single undo step")
	shape_page._on_undo()
	await process_frame
	var ngon_uv_restored: PackedVector2Array = shape_page._shape.get_polygon(ngon_face).get("uvs", PackedVector2Array())
	_check(ngon_uv_restored[1].is_equal_approx(ngon_uv_before[1]) and shape_page._shape.validate().is_empty(), "undo restores the previous UV data (shape JSON round-trip)")
	_pack.shape_defs.erase("ngon_ui_test")
	shape_page._select("slope", true)
	await process_frame
	var triangle_face := -1
	for i in shape_page._faces.size():
		if (shape_page._faces[i].get("positions", PackedVector3Array()) as PackedVector3Array).size() == 3:
			triangle_face = i
			break
	if triangle_face >= 0:
		shape_page._select_face(triangle_face)
		await process_frame
	_check(triangle_face >= 0 and shape_page._uv_row_buttons.size() == 3 and shape_page._uv_editor.triangles.size() == 3, "triangular face shows 3 numbered UV points and one triangle in the UV editor")
	# Tube shape in the face inspector: merged hole face + click visible inner wall.
	_pack.shape_defs["tube_ui_test"] = {"id": "tube_ui_test", "name": "Tube UI test", "data": VoxelContentPack.shape_to_dict(tube_shape)}
	shape_page._select("tube_ui_test", true)
	await process_frame
	var tube_front_inner := -1
	var tube_top_hole := -1
	for i in shape_page._faces.size():
		var positions: PackedVector3Array = shape_page._faces[i].get("positions", PackedVector3Array())
		var on_unit_plane := false
		for axis in 3:
			var at_zero := true
			var at_one := true
			for point in positions:
				var coordinate: float = point.x if axis == 0 else (point.y if axis == 1 else point.z)
				if absf(coordinate) > 0.001:
					at_zero = false
				if absf(coordinate - 1.0) > 0.001:
					at_one = false
			if at_zero or at_one:
				on_unit_plane = true
		var normal: Vector3 = shape_page._faces[i].get("normal", Vector3.UP)
		var centroid: Vector3 = shape_page._faces[i].get("centroid", Vector3.ZERO)
		if normal.y > 0.9 and not (shape_page._faces[i].get("holes", []) as Array).is_empty():
			tube_top_hole = i
		if not on_unit_plane and normal.x > 0.9 and centroid.x < 0.4:
			tube_front_inner = i
	_check(shape_page._faces.size() == 10 and tube_top_hole >= 0 and tube_front_inner >= 0, "shape page exposes the merged tube: top/bottom hole faces, 4 outer walls and 4 inner walls")
	shape_page._preview.pitch = deg_to_rad(70.0)
	shape_page._preview._update_camera()
	await process_frame
	var hole_center_screen: Vector2 = shape_page._preview.project(Vector3(0.5, 1.0, 0.5))
	var tube_ring_screen: Vector2 = shape_page._preview.project(Vector3(0.15, 1.0, 0.5))
	var hole_center_pick: int = shape_ws._pick_face_at(hole_center_screen)
	var ring_pick: int = shape_ws._pick_face_at(tube_ring_screen)
	shape_ws.simulate_pointer_moved(tube_ring_screen)
	shape_ws.simulate_click(tube_ring_screen)
	await process_frame
	_check(ring_pick == tube_top_hole and hole_center_pick != tube_top_hole and shape_page._selected_face == tube_top_hole, "clicking the tube top ring selects one hole face; clicking the opening itself does not")
	_check(shape_page._uv_row_buttons.size() == 8 and shape_page._uv_editor.loop_sizes == PackedInt32Array([4, 4]) and shape_page._uv_editor.triangles.size() == 24 and shape_page._face_info_label.text.contains("1 trou"), "tube top face inspector exposes 8 points (outer 4 + hole 4), 2 UV loops and 8 triangles")
	shape_page._on_uv_spin_changed(0.75, 4, 0)
	var edited_hole_poly: Dictionary = shape_page._shape.get_polygon(tube_top_hole)
	var saved_hole_face: Dictionary = _pack.shape_defs["tube_ui_test"]["data"]["polygons"][tube_top_hole]
	_check(is_equal_approx((((edited_hole_poly["holes"] as Array)[0] as Dictionary)["uvs"] as PackedVector2Array)[0].x, 0.75) and is_equal_approx(float(((((saved_hole_face["holes"] as Array)[0] as Dictionary)["uvs"] as Array)[0] as Array)[0]), 0.75), "editing a hole vertex U value updates the hole UVs and persists them in shape JSON")
	var hole_labels := 0
	var hole_labels_depth := true
	if shape_ws._overlay_node != null:
		for child in shape_ws._overlay_node.get_children():
			if child is Label3D:
				hole_labels += 1
				if (child as Label3D).no_depth_test:
					hole_labels_depth = false
	_check(hole_labels == 8 and hole_labels_depth, "selected tube hole face shows 8 depth-tested vertex labels (outer 1-4, hole 5-8)")
	var volume_before_hole_push := float(shape_page._shape.get_mesh_info().get("material_volume", 0.0))
	shape_ws.set_tool("pushpull")
	await process_frame
	shape_ws.simulate_pointer_moved(tube_ring_screen)
	shape_ws.simulate_click(tube_ring_screen)
	await process_frame
	var hole_push_started: bool = shape_ws.is_push_active() and shape_ws._push_holes.size() == 1
	shape_ws.set_push_depth(-0.2, true)
	var hole_push_preview: bool = shape_ws.is_push_valid() and shape_ws.is_push_preview_shown()
	shape_ws.commit_push()
	await process_frame
	var lowered_hole_face := -1
	tube_front_inner = -1
	for i in shape_page._faces.size():
		var pushed_face: Dictionary = shape_page._faces[i]
		var pushed_normal: Vector3 = pushed_face.get("normal", Vector3.UP)
		var pushed_centroid: Vector3 = pushed_face.get("centroid", Vector3.ZERO)
		if pushed_normal.y > 0.9 and not (pushed_face.get("holes", []) as Array).is_empty():
			lowered_hole_face = i
		if pushed_normal.x > 0.9 and pushed_centroid.x < 0.4:
			tube_front_inner = i
	var lowered_volume := float(shape_page._shape.get_mesh_info().get("material_volume", 0.0))
	_check(hole_push_started and hole_push_preview, "Pousser/Tirer starts on a hole face with its hole loops and previews the hole-aware candidate")
	_check(lowered_hole_face >= 0 and tube_front_inner >= 0 and absf(shape_page._faces[lowered_hole_face].get("centroid", Vector3.ZERO).y - 0.8) < 0.01 and absf(lowered_volume - (volume_before_hole_push - 0.168)) < 0.005 and shape_page._shape.validate().is_empty() and (shape_page._faces[lowered_hole_face].get("holes", []) as Array).size() == 1, "pushing the tube top hole face inward by -0.2 keeps the opening and lowers the ring to y=0.8")
	shape_ws.set_tool("select")
	await process_frame
	var inner_screen: Vector2 = shape_page._preview.project(shape_page._faces[tube_front_inner].get("centroid", Vector3.ZERO))
	var inner_pick: int = shape_ws._pick_face_at(inner_screen)
	shape_ws.simulate_pointer_moved(inner_screen)
	shape_ws.simulate_click(inner_screen)
	await process_frame
	_check(inner_pick == tube_front_inner and shape_page._selected_face == tube_front_inner and shape_page._face_panel.visible and shape_page._uv_row_buttons.size() == 4, "clicking a visible inner tube wall through the opening opens its 4-point face inspector")
	var tube_depth_tested := true
	var tube_labels := 0
	if shape_ws._overlay_node != null:
		for child in shape_ws._overlay_node.get_children():
			if child is Label3D:
				tube_labels += 1
				if (child as Label3D).no_depth_test:
					tube_depth_tested = false
	_check(tube_labels == 4 and tube_depth_tested, "selected tube inner wall labels are depth-tested (no bleed through outer walls)")
	# Shared workspace: rectangle/circle tools + page settings (circle sides, hierarchical ground grid).
	shape_page._select(new_shape_id, true)
	await process_frame
	shape_page._on_clear_shape()
	await process_frame
	shape_ws.set_tool("select")
	await process_frame
	var grid_node := shape_ws._overlay_node.get_node_or_null("GroundGrid") if shape_ws._overlay_node != null else null
	var grid_mesh: ArrayMesh = (grid_node as MeshInstance3D).mesh if grid_node != null else null
	var grid_aabb := grid_mesh.get_aabb() if grid_mesh != null else AABB()
	_check(grid_node != null and grid_aabb.position.x <= -0.199 and grid_aabb.end.x >= 1.199 and grid_aabb.position.z <= -0.199 and grid_aabb.end.z >= 1.199, "ground grid stays visible in select mode and overflows 0.2 beyond the unit cube")
	var grid_material = grid_mesh.surface_get_material(0) if grid_mesh != null and grid_mesh.get_surface_count() > 0 else null
	_check(grid_material is ShaderMaterial and (grid_material as ShaderMaterial).shader != null and (grid_material as ShaderMaterial).shader.code.contains("hint_depth_texture") and (grid_material as ShaderMaterial).shader.code.contains("discard"), "ground grid uses a depth-masked overlay shader so it never draws in front of opaque part/shape geometry")
	_check(grid_mesh != null and grid_mesh.get_surface_count() == 3 and shape_ws._grid_line_level(0.0) == 2 and shape_ws._grid_line_level(0.5) == 2 and shape_ws._grid_line_level(1.0) == 2 and shape_ws._grid_line_level(0.1) == 1 and shape_ws._grid_line_level(0.05) == 0, "ground grid separates thin step lines, medium 0.1 lines and bold 0/0.5/1 lines")
	_check(shape_ws._settings_button != null and shape_ws._settings_panel != null and not shape_ws._settings_panel.visible and shape_ws._tool_buttons.has("rectangle") and shape_ws._tool_buttons.has("circle") and shape_ws._rectangle_tool_button.tooltip_text.contains("Rectangle (R)") and shape_ws._circle_tool_button.tooltip_text.contains("Cercle (C)") and shape_ws._circle_tool_button.tooltip_text.contains("32"), "workspace exposes rectangle/circle buttons with tooltips and a hidden page settings panel")
	shape_ws.toggle_settings_panel()
	await process_frame
	_check(shape_ws._settings_panel.visible and is_equal_approx(shape_ws._circle_sides_spin.value, 32.0) and shape_ws._circle_sides_spin.min_value == 3.0 and shape_ws._circle_sides_spin.max_value == 64.0 and shape_ws._grid_preview != null and is_equal_approx(shape_ws._grid_preview.step, 0.05) and is_equal_approx(shape_ws._grid_preview.overflow, 0.2), "settings panel opens with 32 circle points (3-64), 0.05 grid step, 0.2 overflow and a visual grid preview")
	shape_ws._circle_sides_spin.value = 12.0
	await process_frame
	_check(shape_ws.get_circle_sides() == 12 and shape_ws._circle_tool_button.tooltip_text.contains("12"), "circle point setting updates future circles and the circle tool tooltip")
	shape_ws._grid_step_spin.value = 0.1
	shape_ws._grid_overflow_spin.value = 0.3
	await process_frame
	var grid_node2 := shape_ws._overlay_node.get_node_or_null("GroundGrid") if shape_ws._overlay_node != null else null
	var grid_mesh2: ArrayMesh = (grid_node2 as MeshInstance3D).mesh if grid_node2 != null else null
	var grid_aabb2 := grid_mesh2.get_aabb() if grid_mesh2 != null else AABB()
	var snapped := shape_ws._snap_point(Vector3(0.26, 0.0, 0.26), Vector3.ZERO, Vector3.UP)
	_check(is_equal_approx(shape_ws.get_grid_step(), 0.1) and is_equal_approx(shape_ws.get_grid_overflow(), 0.3) and shape_ws._snap_toggle.tooltip_text.contains("0.1") and is_equal_approx(shape_ws._grid_preview.step, 0.1) and is_equal_approx(shape_ws._grid_preview.overflow, 0.3) and grid_aabb2.position.x <= -0.299 and grid_aabb2.end.x >= 1.299, "grid settings update the rendered grid, the visual preview, the snap tooltip and the 0.3 overflow")
	_check(absf(snapped.x - 0.3) < 0.001 and absf(snapped.z - 0.3) < 0.001, "grid step drives the magnet snap step")
	shape_ws.toggle_settings_panel()
	shape_ws.set_circle_sides(32)
	shape_ws.set_grid_step(0.05)
	shape_ws.set_grid_overflow(0.2)
	await process_frame
	# Rectangle tool on y=0 then on a visible face.
	shape_page._on_clear_shape()
	await process_frame
	shape_ws.set_tool("rectangle")
	await process_frame
	_check(shape_ws.get_tool() == "rectangle" and shape_page._preview.camera.global_position.y > 0.0, "rectangle tool frames the y=0 ground plane on an empty shape")
	var rect_a := Vector3(0.1, 0.0, 0.1)
	var rect_b := Vector3(0.9, 0.0, 0.9)
	shape_ws.simulate_pointer_moved(shape_page._preview.project(rect_a))
	shape_ws.simulate_click(shape_page._preview.project(rect_a))
	await process_frame
	_check(shape_ws.is_rectangle_drawing() and shape_ws._rectangle_plane_normal.is_equal_approx(Vector3.UP), "first rectangle click anchors the first corner on y=0")
	var rect_b_screen: Vector2 = shape_page._preview.project(rect_b)
	shape_ws.simulate_pointer_moved(rect_b_screen)
	await process_frame
	_check(shape_ws._current_rectangle_profile().size() == 4 and shape_ws._rectangle_dimensions().is_equal_approx(Vector2(0.8, 0.8)), "moving the pointer previews the opposite-corner rectangle dimensions")
	shape_ws.simulate_click(rect_b_screen)
	await process_frame
	_check(shape_ws.get_tool() == "pushpull" and shape_ws.is_push_active() and shape_ws.is_push_pending() and shape_ws._push_profile.size() == 4, "second rectangle click closes the 4-point profile and switches to push/pull")
	shape_ws.set_push_depth(0.2, true)
	shape_ws.commit_push()
	await process_frame
	_check(shape_page._shape.polygon_count() == 6 and shape_page._shape.validate().is_empty() and absf(float(shape_page._shape.get_mesh_info().get("material_volume", 0.0)) - 0.128) < 0.002, "rectangle profile pushes to a valid 0.8x0.8x0.2 prism")
	shape_page._preview.target = Vector3(0.5, 0.3, 0.5)
	shape_page._preview.distance = 3.4
	shape_page._preview.yaw = deg_to_rad(35.0)
	shape_page._preview.pitch = deg_to_rad(50.0)
	shape_page._preview._update_camera()
	await process_frame
	shape_ws.set_tool("rectangle")
	await process_frame
	var face_a := Vector3(0.3, 0.2, 0.3)
	var face_b := Vector3(0.7, 0.2, 0.7)
	shape_ws.simulate_pointer_moved(shape_page._preview.project(face_a))
	shape_ws.simulate_click(shape_page._preview.project(face_a))
	await process_frame
	_check(shape_ws.is_rectangle_drawing() and shape_ws._rectangle_face >= 0 and absf(shape_ws._rectangle_first.y - 0.2) < 0.001, "rectangle first corner can be placed on a visible face")
	var face_b_screen: Vector2 = shape_page._preview.project(face_b)
	shape_ws.simulate_pointer_moved(face_b_screen)
	shape_ws.simulate_click(face_b_screen)
	await process_frame
	var rect_face_volume := float(shape_page._shape.get_mesh_info().get("material_volume", 0.0))
	_check(shape_ws.is_push_active() and shape_ws._push_face >= 0 and shape_ws._push_profile.size() == 4, "rectangle drawn on a face extrudes along the face normal")
	shape_ws.set_push_depth(0.1, true)
	shape_ws.commit_push()
	await process_frame
	_check(float(shape_page._shape.get_mesh_info().get("material_volume", 0.0)) > rect_face_volume + 0.01 and shape_page._shape.validate().is_empty(), "face rectangle push/pull adds a valid prism on top of the shape")
	# Circle tool: center + drag/release diameter, default 32 points, configurable for future circles only.
	shape_page._on_clear_shape()
	await process_frame
	shape_ws.set_tool("circle")
	await process_frame
	_check(shape_ws.get_tool() == "circle" and shape_page._preview.camera.global_position.y > 0.0, "circle tool frames the y=0 ground plane on an empty shape")
	var circle_center := Vector3(0.5, 0.0, 0.5)
	var circle_edge := Vector3(0.8, 0.0, 0.5)
	var cc_screen: Vector2 = shape_page._preview.project(circle_center)
	var ce_screen: Vector2 = shape_page._preview.project(circle_edge)
	shape_ws.simulate_pointer_moved(cc_screen)
	shape_ws.simulate_click(cc_screen)
	await process_frame
	_check(shape_ws.is_circle_drawing() and shape_ws._circle_center.is_equal_approx(circle_center), "circle first click anchors the center on y=0")
	shape_ws.simulate_pointer_moved(ce_screen)
	await process_frame
	_check(absf(shape_ws._circle_radius_preview - 0.3) < 0.001 and shape_ws._circle_preview_valid and shape_ws._circle_sides_active == 32, "dragging the circle pointer previews the 0.3 radius with 32 points")
	shape_ws.simulate_pointer_released(ce_screen)
	await process_frame
	_check(shape_ws.get_tool() == "pushpull" and shape_ws.is_push_active() and shape_ws.is_push_pending() and shape_ws._push_profile.size() == 32, "releasing the circle drag closes a 32-point profile and switches to push/pull")
	shape_ws.set_push_depth(0.2, true)
	shape_ws.commit_push()
	await process_frame
	var circle_cap := -1
	for i in shape_page._faces.size():
		var cap_positions: PackedVector3Array = shape_page._faces[i].get("positions", PackedVector3Array())
		var cap_normal: Vector3 = shape_page._faces[i].get("normal", Vector3.UP)
		if cap_normal.y > 0.9 and cap_positions.size() == 32:
			circle_cap = i
	var circle_info: Dictionary = shape_page._shape.get_mesh_info()
	_check(circle_cap >= 0 and shape_page._shape.validate().is_empty() and bool(circle_info.get("closed", false)) and absf(float(circle_info.get("material_volume", 0.0)) - 0.056186) < 0.003, "32-point circle pushes to a valid closed cylinder with a 32-vertex cap")
	var existing_polygons: int = shape_page._shape.polygon_count()
	var existing_volume := float(shape_page._shape.get_mesh_info().get("material_volume", 0.0))
	shape_ws._circle_sides_spin.value = 8.0
	await process_frame
	var cap_still_32 := false
	for i in shape_page._faces.size():
		if (shape_page._faces[i].get("normal", Vector3.UP) as Vector3).y > 0.9 and (shape_page._faces[i].get("positions", PackedVector3Array()) as PackedVector3Array).size() == 32:
			cap_still_32 = true
	_check(shape_ws.get_circle_sides() == 8 and shape_page._shape.polygon_count() == existing_polygons and absf(float(shape_page._shape.get_mesh_info().get("material_volume", 0.0)) - existing_volume) < 0.0001 and cap_still_32, "changing circle point count leaves existing circles untouched")
	shape_page._on_clear_shape()
	await process_frame
	shape_ws.set_tool("circle")
	await process_frame
	var c8_center := Vector3(0.5, 0.0, 0.5)
	var c8_edge := Vector3(0.7, 0.0, 0.5)
	shape_ws.simulate_pointer_moved(shape_page._preview.project(c8_center))
	shape_ws.simulate_click(shape_page._preview.project(c8_center))
	await process_frame
	shape_ws.simulate_pointer_moved(shape_page._preview.project(c8_edge))
	shape_ws.simulate_click(shape_page._preview.project(c8_edge))
	await process_frame
	_check(shape_ws.is_push_active() and shape_ws.is_push_pending() and shape_ws._push_profile.size() == 8, "second circle click also validates the diameter and uses the configured 8 points")
	shape_ws.set_push_depth(0.1, true)
	shape_ws.commit_push()
	await process_frame
	var cap8 := false
	for i in shape_page._faces.size():
		if (shape_page._faces[i].get("normal", Vector3.UP) as Vector3).y > 0.9 and (shape_page._faces[i].get("positions", PackedVector3Array()) as PackedVector3Array).size() == 8:
			cap8 = true
	_check(cap8 and shape_page._shape.validate().is_empty(), "configured 8-point circle bakes an 8-vertex cap")
	shape_ws.set_circle_sides(32)
	shape_ws.set_grid_step(0.05)
	shape_ws.set_grid_overflow(0.2)
	await process_frame
	# Pencil strokes (edges), detected planar faces, stroke inspector, split/delete, extrusion consume/collapse.
	shape_page._on_clear_shape()
	await process_frame
	shape_ws.set_tool("pencil")
	await process_frame
	var sq := [Vector3(0.2, 0.0, 0.2), Vector3(0.8, 0.0, 0.2), Vector3(0.8, 0.0, 0.8), Vector3(0.2, 0.0, 0.8)]
	for p in sq:
		shape_ws.simulate_pointer_moved(shape_page._preview.project(p))
		shape_ws.simulate_click(shape_page._preview.project(p))
		await process_frame
	_check(shape_ws.get_tool() == "pencil" and shape_page._sketch.stroke_count() == 3 and shape_page._sketch.face_count() == 0, "pencil adds open segments one by one and creates no face until a loop closes")
	shape_ws.simulate_pointer_moved(shape_page._preview.project(sq[0]))
	shape_ws.simulate_click(shape_page._preview.project(sq[0]))
	await process_frame
	_check(shape_ws.get_tool() == "pencil" and shape_page._sketch.stroke_count() == 4 and shape_page._sketch.face_count() == 1, "closing the fourth stroke creates one planar sketch face and stays in pencil")
	_check(_pack.shape_defs[new_shape_id].has("sketch") and not ((_pack.shape_defs[new_shape_id]["sketch"] as Dictionary).get("strokes", []) as Array).is_empty(), "sketch strokes and faces are persisted in shape data")
	_check(_pack.validate().is_empty() and shape_page._validation_label.text == "Esquisse valide.", "a sketch-only shape with planar faces validates as a sketch without pack errors")
	shape_page._on_undo()
	await process_frame
	_check(shape_page._sketch.stroke_count() == 3 and shape_page._sketch.face_count() == 0, "undo removes the closing stroke and its detected face")
	shape_page._on_redo()
	await process_frame
	_check(shape_page._sketch.stroke_count() == 4 and shape_page._sketch.face_count() == 1, "redo restores sketch strokes and the detected face")
	shape_ws.set_tool("select")
	await process_frame
	shape_page._on_workspace_stroke_selected(0)
	await process_frame
	_check(shape_page._selected_stroke == 0 and shape_page._stroke_panel.visible and shape_page._stroke_title_label.text == "Trait 1" and is_equal_approx((shape_page._stroke_point_spins[0][0] as SpinBox).value, 0.2) and is_equal_approx(shape_page._stroke_length_spin.value, 0.6), "selecting a stroke opens the stroke inspector with both endpoints and length")
	_check(shape_page._stroke_delete_button.text == "Supprimer le trait" and (shape_page._stroke_point_spins[0][0] as SpinBox).prefix == "" and shape_page._stroke_lock_buttons[0].text == "", "inspector action buttons use text and stroke coordinate fields have no axis prefixes")
	shape_page._on_stroke_lock_toggled(true, 0)
	await process_frame
	_check(shape_page._sketch.is_stroke_point_locked(0, 0) and not (shape_page._stroke_point_spins[0][0] as SpinBox).editable, "locking one stroke point disables its coordinate fields")
	shape_page._stroke_length_spin.value = 0.4
	await process_frame
	var stroke_after_len: Dictionary = shape_page._sketch.get_stroke_info(0)
	_check(absf(float(stroke_after_len["length"]) - 0.4) < 0.002 and absf((stroke_after_len["b"] as Vector3).x - 0.6) < 0.002 and shape_page._sketch.face_count() == 1, "editing length pushes the unlocked point along the segment and keeps the face closed")
	shape_page._stroke_angle_spin.value = 30.0
	await process_frame
	var stroke_after_angle: Dictionary = shape_page._sketch.get_stroke_info(0)
	var expected_b := Vector3(0.2 + 0.4 * cos(deg_to_rad(30.0)), 0.0, 0.2 + 0.4 * sin(deg_to_rad(30.0)))
	_check(absf(float(stroke_after_angle["angle_deg"]) - 30.0) < 0.1 and (stroke_after_angle["b"] as Vector3).distance_to(expected_b) < 0.003 and shape_page._sketch.face_count() == 1, "editing angle rotates around the locked point using the X to Z ground basis")
	_check(shape_page._sketch.angle_reference_text(Vector3.UP) == "Réf. +X → +Z" and shape_page._sketch.angle_reference_text(Vector3.RIGHT) == "Réf. +Y → +Z", "angle reference falls back from +X to +Y on a vertical YZ plane without X")
	shape_page._on_clear_shape()
	await process_frame
	shape_ws.set_tool("pencil")
	await process_frame
	for p in sq:
		shape_ws.simulate_pointer_moved(shape_page._preview.project(p))
		shape_ws.simulate_click(shape_page._preview.project(p))
		await process_frame
	shape_ws.simulate_pointer_moved(shape_page._preview.project(sq[0]))
	shape_ws.simulate_click(shape_page._preview.project(sq[0]))
	await process_frame
	shape_ws.set_tool("pencil")
	await process_frame
	shape_ws.simulate_pointer_moved(shape_page._preview.project(sq[0]))
	shape_ws.simulate_click(shape_page._preview.project(sq[0]))
	await process_frame
	shape_ws.simulate_pointer_moved(shape_page._preview.project(sq[2]))
	shape_ws.simulate_click(shape_page._preview.project(sq[2]))
	await process_frame
	_check(shape_page._sketch.stroke_count() == 5 and shape_page._sketch.face_count() == 2, "a stroke cutting an existing sketch face splits it into two planar faces")
	shape_ws.set_tool("select")
	await process_frame
	shape_page._on_workspace_stroke_selected(4)
	await process_frame
	var deleted_via_workspace: bool = shape_ws._delete_selected_stroke()
	await process_frame
	_check(deleted_via_workspace and shape_page._sketch.stroke_count() == 4 and shape_page._sketch.face_count() == 1 and shape_page._selected_stroke == -1, "deleting the cutting stroke through the workspace merges the two faces back into one")
	var split_result: Dictionary = shape_page._sketch.add_stroke(Vector3(0.5, 0.0, 0.2), Vector3(0.5, 0.0, 0.8), Vector3.ZERO, Vector3.UP, "top")
	_check(bool(split_result.get("ok", false)) and shape_page._sketch.face_count() == 2, "a chord between edge midpoints splits a face in two")
	# Snap priority: existing stroke (vertex/edge) first, then grid; a point placed on an existing segment splits it.
	shape_page._on_clear_shape()
	await process_frame
	shape_ws.set_tool("pencil")
	await process_frame
	shape_ws._snap_toggle.button_pressed = true
	var diag_a := Vector3(0.1, 0.0, 0.1)
	var diag_b := Vector3(0.9, 0.0, 0.9)
	shape_ws.simulate_pointer_moved(shape_page._preview.project(diag_a))
	shape_ws.simulate_click(shape_page._preview.project(diag_a))
	await process_frame
	shape_ws.simulate_pointer_moved(shape_page._preview.project(diag_b))
	shape_ws.simulate_click(shape_page._preview.project(diag_b))
	await process_frame
	shape_ws._finish_pencil_chain()
	await process_frame
	var p_on_edge := Vector3(0.3667, 0.0, 0.3667)
	shape_ws.simulate_pointer_moved(shape_page._preview.project(p_on_edge))
	await process_frame
	_check(shape_ws._hover_valid and absf(shape_ws._hover_point.x - p_on_edge.x) < 0.006 and absf(shape_ws._hover_point.z - p_on_edge.z) < 0.006 and absf(shape_ws._hover_point.x - 0.35) > 0.005, "snap prioritizes existing strokes over the grid")
	shape_ws.simulate_click(shape_page._preview.project(p_on_edge))
	await process_frame
	shape_ws.simulate_pointer_moved(shape_page._preview.project(Vector3(0.7, 0.0, 0.2)))
	shape_ws.simulate_click(shape_page._preview.project(Vector3(0.7, 0.0, 0.2)))
	await process_frame
	var has_split_vertex := false
	for vertex_variant in shape_page._sketch.vertices:
		if ((vertex_variant as Dictionary)["pos"] as Vector3).distance_to(p_on_edge) < 0.01:
			has_split_vertex = true
	_check(shape_page._sketch.stroke_count() == 3 and has_split_vertex, "placing a new point on an existing segment splits the old segment in two at that point")
	shape_ws.simulate_pointer_moved(shape_page._preview.project(Vector3(0.52, 0.0, 0.02)))
	await process_frame
	_check(shape_ws._hover_valid and shape_ws._hover_point.distance_to(Vector3(0.5, 0.0, 0.0)) < 0.002, "grid snap applies as fallback when no stroke is nearby")
	shape_page._on_clear_shape()
	await process_frame
	shape_ws.set_tool("pencil")
	await process_frame
	for p in sq:
		shape_ws.simulate_pointer_moved(shape_page._preview.project(p))
		shape_ws.simulate_click(shape_page._preview.project(p))
		await process_frame
	shape_ws.simulate_pointer_moved(shape_page._preview.project(sq[0]))
	shape_ws.simulate_click(shape_page._preview.project(sq[0]))
	await process_frame
	shape_ws.set_tool("pushpull")
	await process_frame
	var sq_face_screen: Vector2 = shape_page._preview.project(Vector3(0.5, 0.0, 0.5))
	shape_ws.simulate_pointer_moved(sq_face_screen)
	shape_ws.simulate_click(sq_face_screen)
	await process_frame
	_check(shape_ws.is_push_active() and shape_ws._push_face >= 0 and shape_ws._push_profile.size() == 4, "push/pull picks the detected sketch face as a 4-point profile")
	shape_ws.set_push_depth(0.3, true)
	shape_ws.commit_push()
	await process_frame
	var solid_info: Dictionary = shape_page._shape.get_mesh_info()
	_check(shape_page._shape.polygon_count() == 6 and shape_page._shape.validate().is_empty() and absf(float(solid_info.get("material_volume", 0.0)) - 0.108) < 0.003 and shape_page._sketch.stroke_count() == 0 and shape_page._sketch.face_count() == 0, "extruding a sketch face commits the solid and removes its old strokes and sketch face")
	shape_ws.set_tool("pushpull")
	await process_frame
	var top_face_screen: Vector2 = shape_page._preview.project(Vector3(0.5, 0.3, 0.5))
	shape_ws.simulate_pointer_moved(top_face_screen)
	shape_ws.simulate_click(top_face_screen)
	await process_frame
	shape_ws.set_push_depth(-0.3, true)
	_check(shape_ws.is_push_active() and shape_ws.is_push_valid() and shape_ws.is_push_preview_shown(), "negative push bringing the volume back to its origin plane stays a valid preview")
	shape_ws.commit_push()
	await process_frame
	var collapse_y_zero := true
	for stroke_view_variant in shape_page._sketch.get_stroke_view():
		var sv: Dictionary = stroke_view_variant
		if absf((sv["a"] as Vector3).y) > 0.001 or absf((sv["b"] as Vector3).y) > 0.001:
			collapse_y_zero = false
	_check(shape_page._shape.polygon_count() == 0 and shape_page._sketch.stroke_count() == 4 and shape_page._sketch.face_count() == 1 and collapse_y_zero and shape_page._message_label.text.contains("Volume annulé"), "collapsing negative extrusion clears the solid and converts its edges back into reversed sketch segments on the origin plane")
	shape_page._on_clear_shape()
	await process_frame
	_pack.shape_defs.erase("tube_ui_test")
	shape_page._select(new_shape_id, true)
	shape_page._on_delete()
	_check(_pack.shape_defs.size() == shape_count, "shape page deletes shape")

	# Voxel page: create, pick tile, flipbook, tags, light, duplicate, delete.
	creator.open_page("voxel")
	var voxel_page = creator.get_page("voxel")
	var voxel_count := _pack.voxel_defs.size()
	var voxel_menu: PopupMenu = voxel_page._document_bar.open_button.get_popup()
	voxel_page._document_bar._populate(voxel_menu)
	_check(not ("_list_box" in voxel_page) and voxel_page._document_bar != null and voxel_page._document_bar.open_button.tooltip_text == "Ouvrir un voxel" and voxel_menu.item_count == voxel_count and voxel_page._delete_button.text == "", "voxel page has no left list and exposes icon-only document-bar actions with an Ouvrir un voxel menu")
	var voxel_helper_paragraphs := 0
	for voxel_label in voxel_page.find_children("*", "Label", true, false):
		var voxel_label_text := str((voxel_label as Label).text)
		if voxel_label_text.begins_with("Un voxel =") or voxel_label_text.begins_with("Frames consécutives"):
			voxel_helper_paragraphs += 1
	_check(voxel_helper_paragraphs == 0, "voxel page hides descriptive helper paragraphs from the creator inspector")
	_check(not ("_slot_span_x_spin" in voxel_page) and not ("_slot_span_y_spin" in voxel_page), "voxel slot editor exposes single-tile sprites without tile-span controls")
	var voxel_editor_buttons_ok: bool = voxel_page._open_shape_button != null and voxel_page._open_collision_button != null and voxel_page._open_material_button != null
	for entry in [[voxel_page._open_shape_button, voxel_page._shape_select, "Ouvrir l'éditeur Forme"], [voxel_page._open_collision_button, voxel_page._collision_select, "Ouvrir l'éditeur Collision"], [voxel_page._open_material_button, voxel_page._material_select, "Ouvrir l'éditeur Matériaux"]]:
		var open_btn: Button = entry[0]
		var select: OptionButton = entry[1]
		if open_btn.text != "" or open_btn.icon == null or open_btn.tooltip_text != str(entry[2]) or open_btn.get_parent() != select.get_parent():
			voxel_editor_buttons_ok = false
	_check(voxel_editor_buttons_ok, "voxel render/collision/material rows each expose an icon-only open-editor button beside the selector")
	voxel_page._select("grass", true)
	voxel_page._open_shape_button.pressed.emit()
	var opened_shape = creator.get_page("shape")
	var open_existing_ok: bool = creator.current_page_id == "shape" and opened_shape != null and opened_shape._selected_id == "cube"
	creator.open_page("voxel")
	voxel_page._select("grass", true)
	voxel_page._open_material_button.pressed.emit()
	var opened_material = creator.get_page("material")
	open_existing_ok = open_existing_ok and creator.current_page_id == "material" and opened_material != null and opened_material._selected_id == "starter"
	creator.open_page("voxel")
	voxel_page._select("grass", true)
	var collision_count_before := _pack.collision_shape_defs.size()
	VoxelCreatorUi.option_select(voxel_page._collision_select, "")
	voxel_page._open_collision_button.pressed.emit()
	var opened_collision = creator.get_page("collision_shape")
	var open_new_ok: bool = creator.current_page_id == "collision_shape" and opened_collision != null and _pack.collision_shape_defs.size() == collision_count_before + 1 and opened_collision._selected_id != "" and _pack.collision_shape_defs.has(opened_collision._selected_id)
	_check(open_existing_ok and open_new_ok, "voxel open buttons open the selected shape/material file directly and create a new blank collision file when the selector is empty")
	creator.open_page("voxel")
	voxel_page._select("grass", true)
	voxel_page._on_new()
	_check(_pack.voxel_defs.size() == voxel_count + 1, "voxel page creates a new voxel")
	var new_voxel_id: String = voxel_page._selected_id
	_check(int(_pack.voxel_defs[new_voxel_id]["registry_id"]) == 26, "new voxel takes next registry id")
	_check(str(_pack.voxel_defs[new_voxel_id]["material"]) == "starter" and _pack.voxel_defs[new_voxel_id].has("render") and _pack.voxel_defs[new_voxel_id].has("collision") and not _pack.voxel_defs[new_voxel_id].has("slot_sprites"), "new voxel defaults to one material, a render/collision shape and slot maps")
	var first_slot: String = str(voxel_page._shape_slots()[0]) if not voxel_page._shape_slots().is_empty() else ""
	voxel_page._selected_slot = first_slot
	voxel_page._sync_slot_controls()
	_check(not ("_slot_anim_check" in voxel_page) and voxel_page._slot_frame_count_spin.min_value == 1.0 and is_equal_approx(voxel_page._slot_frame_count_spin.value, 1.0) and voxel_page._slot_stride_spin.min_value == 1.0 and voxel_page._slot_duration_spin.min_value == 1.0 and voxel_page._slot_frame_count_spin.editable and voxel_page._slot_stride_spin.editable and voxel_page._slot_duration_spin.editable, "voxel slot animation is always editable with positive-only Frames/Pas/Duree defaults and no checkbox")
	voxel_page._slot_frame_count_spin.get_line_edit().text_changed.emit("0")
	_check(voxel_page._slot_frame_count_spin.get_line_edit().text == "1", "voxel slot numeric fields reject typing zero or negative values")
	voxel_page._on_atlas_cell_selected(4)
	_check(int(_pack.voxel_defs[new_voxel_id]["slots"].get(first_slot, {}).get("tile", -1)) == 4, "voxel page assigns a start tile to the selected slot")
	voxel_page._slot_frame_count_spin.set_value_no_signal(0)
	voxel_page._slot_stride_spin.set_value_no_signal(0)
	voxel_page._slot_duration_spin.set_value_no_signal(0)
	voxel_page._on_slot_animation_changed()
	var clamped_animation: Dictionary = _pack.voxel_defs[new_voxel_id]["slots"][first_slot].get("animation", {})
	_check(int(clamped_animation.get("frame_count", 0)) == 1 and int(clamped_animation.get("frame_stride", 0)) == 1 and is_equal_approx(float(clamped_animation.get("duration_ms", 0.0)), 1.0), "voxel slot animation clamps zero values to at least 1")
	voxel_page._slot_frame_count_spin.set_value_no_signal(4)
	voxel_page._slot_duration_spin.set_value_no_signal(600)
	voxel_page._slot_stride_spin.set_value_no_signal(1)
	voxel_page._on_slot_animation_changed()
	var animation: Dictionary = _pack.voxel_defs[new_voxel_id]["slots"][first_slot].get("animation", {})
	_check(int(animation.get("frame_count", 0)) == 4 and is_equal_approx(float(animation.get("duration_ms", 0.0)), 600.0) and int(animation.get("frame_stride", 0)) == 1, "voxel page configures slot flipbook frames, stride and duration without an enable checkbox")
	voxel_page._slot_frame_count_spin.set_value_no_signal(1)
	voxel_page._on_slot_animation_changed()
	_check(int((_pack.voxel_defs[new_voxel_id]["slots"][first_slot].get("animation", {}) as Dictionary).get("frame_count", 0)) == 1 and _pack._validate_voxel_slots(_pack.voxel_defs[new_voxel_id]).is_empty(), "voxel page allows single-frame slots as a 1-frame animation")
	_check(voxel_page._add_tag("demo_tag") and _pack.voxel_defs[new_voxel_id]["tags"].has("demo_tag"), "voxel page adds free tags")
	var tag_edit_node = voxel_page.find_child("TagEdit_0", true, false)
	var tag_remove_node = voxel_page.find_child("TagRemove_0", true, false)
	var tag_add_button = voxel_page.find_child("TagAddButton", true, false) as Button
	_check(tag_edit_node is LineEdit and (tag_edit_node as LineEdit).text == "demo_tag" and tag_remove_node is Button and tag_add_button != null and tag_add_button.theme_type_variation == "PrimaryButton" and tag_add_button.text == "Ajouter un tag", "voxel tags render editable rows with delete buttons and a centered light-blue add button")
	(tag_remove_node as Button).pressed.emit()
	_check(_pack.voxel_defs[new_voxel_id]["tags"].is_empty(), "voxel page removes tags")
	tag_add_button.pressed.emit()
	var added_tag_edit = voxel_page.find_child("TagEdit_0", true, false) as LineEdit
	var tag_add_ok: bool = added_tag_edit != null and (_pack.voxel_defs[new_voxel_id]["tags"] as Array) == [""]
	if added_tag_edit != null:
		voxel_page._on_tag_edited(0, "demo_tag")
	tag_add_ok = tag_add_ok and (_pack.voxel_defs[new_voxel_id]["tags"] as Array) == ["demo_tag"]
	_check(tag_add_ok, "voxel tag add button appends an editable empty row and edited tags commit")
	voxel_page._remove_tag("demo_tag")
	voxel_page._on_light_toggled(true)
	_check(_pack.voxel_defs[new_voxel_id].has("light") and str(_pack.voxel_defs[new_voxel_id]["light"].get("type", "")) == "omni", "voxel page adds a default omni light profile")
	voxel_page._on_light_toggled(false)
	_check(not _pack.voxel_defs[new_voxel_id].has("light"), "voxel page removes the light profile")
	voxel_page._on_duplicate()
	_check(_pack.voxel_defs.size() == voxel_count + 2, "voxel page duplicates voxel")
	voxel_page._on_delete()
	_check(_pack.voxel_defs.size() == voxel_count + 1, "voxel page deletes duplicated voxel")
	voxel_page._select(new_voxel_id, true)
	voxel_page._on_delete()
	_check(_pack.voxel_defs.size() == voxel_count, "voxel page deletes created voxel")

	# Part page: create, forms, slots, texture regenerate/export/reload, delete.
	creator.open_page("part")
	var part_page = creator.get_page("part")
	var part_count := _pack.part_defs.size()
	part_page._on_new()
	_check(_pack.part_defs.size() == part_count + 1, "part page creates a new part")
	var new_part_id: String = part_page._selected_id
	_check(FileAccess.file_exists(_pack.part_texture_path(new_part_id)), "new part gets a generated texture PNG")
	_check(not part_page.has_method("add_form") and not part_page.has_method("_on_delete_form") and not part_page.has_node("LegacyFormControls"), "part page exposes no legacy form editor controls or APIs")
	part_page._on_add_slot()
	var slot_rows: Array = part_page._slots_list.get_children()
	var slot_rows_ok: bool = slot_rows.size() == 2
	for row_variant in slot_rows:
		var row_node = row_variant as HBoxContainer
		if row_node == null or row_node.get_child_count() != 2:
			slot_rows_ok = false
			continue
		var select_btn := row_node.get_child(0) as Button
		var trash_btn := row_node.get_child(1) as Button
		if select_btn == null or select_btn.text == "" or not select_btn.text.contains("("):
			slot_rows_ok = false
		if trash_btn == null or trash_btn.text != "" or trash_btn.icon == null or trash_btn.tooltip_text != "Retirer l'ancrage":
			slot_rows_ok = false
	_check((part_page._slots() as Array).size() == 2 and slot_rows_ok and part_page._add_anchor_button != null and part_page._add_anchor_button.text == "Ajouter un ancrage" and part_page._add_anchor_button.size_flags_horizontal == Control.SIZE_EXPAND_FILL and str((part_page._slots()[1] as Dictionary).get("name", "")) == "anchor_1", "part page lists anchors as rows with name/position/trash icon and a wide Ajouter un ancrage button below")
	var slots_before_delete: int = (part_page._slots() as Array).size()
	part_page._on_delete_slot_at(1)
	var slot_deleted_ok: bool = (part_page._slots() as Array).size() == slots_before_delete - 1 and part_page._selected_slot == -1
	part_page._on_add_slot()
	_check(slot_deleted_ok and (part_page._slots() as Array).size() == slots_before_delete, "anchor row trash button removes its own row and clears selection")
	_check(is_equal_approx(part_page._ppu_spin.value, 64.0) and is_equal_approx(float(_pack.part_defs[new_part_id].get("pixels_per_unit", 0.0)), 64.0), "new part defaults to 64 pixels per unit")
	part_page._ppu_spin.value = 32.0
	await process_frame
	_check(is_equal_approx(float(_pack.part_defs[new_part_id].get("pixels_per_unit", 0.0)), 32.0) and part_page._info_label.text.contains("32 px/u") and is_equal_approx(_pack.build_part(new_part_id).get_pixels_per_unit(), 32.0), "part page pixels-per-unit setting persists, regenerates and reports the atlas scale")
	var built_part := _pack.build_part(new_part_id)
	_check(built_part.validate().is_empty(), "edited part validates: %s" % str(built_part.validate()))
	part_page.regenerate_texture()
	_check(not part_page._geometry_dirty, "regenerate_texture clears geometry-dirty flag")
	part_page.export_texture()
	_check(FileAccess.file_exists("user://exports/%s.png" % new_part_id), "part texture exports to user://exports")
	_check(part_page.reload_texture() or FileAccess.file_exists(_pack.part_texture_path(new_part_id)), "part texture can be reloaded")

	# SketchUp-style tools: pencil draws on y=0 when empty, push/pull previews + commits.
	var sketch_ws: VoxelSketchWorkspace = part_page._workspace
	_pack.part_defs[new_part_id]["forms"] = []
	part_page._select(new_part_id, true)
	_check((part_page._forms() as Array).is_empty() and part_page._baked_faces.is_empty(), "an empty part is ready for y=0 ground drawing")
	sketch_ws.set_tool("pencil")
	_check(sketch_ws.get_tool() == "pencil" and part_page._preview.camera.global_position.y > 0.0, "pencil tool on an empty part frames the y=0 ground plane from above")
	var ground_pts := [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)]
	for pt in ground_pts:
		var click_screen: Vector2 = part_page._preview.project(pt)
		sketch_ws.simulate_pointer_moved(click_screen)
		sketch_ws.simulate_click(click_screen)
		await process_frame
	_check(sketch_ws.pencil_point_count() == 3 and sketch_ws.get_tool() == "pencil" and part_page._sketch.stroke_count() == 2 and part_page._sketch.face_count() == 0, "pencil clicks add open strokes on the y=0 ground plane")
	var first_ground_screen: Vector2 = part_page._preview.project(ground_pts[0])
	sketch_ws.simulate_pointer_moved(first_ground_screen)
	sketch_ws.simulate_click(first_ground_screen)
	await process_frame
	_check(sketch_ws.get_tool() == "pencil" and part_page._sketch.stroke_count() == 3 and part_page._sketch.face_count() == 1, "closing a part stroke loop creates a planar sketch face")
	sketch_ws.set_tool("pushpull")
	await process_frame
	var p_face_screen: Vector2 = part_page._preview.project(Vector3(0.333, 0.0, 0.333))
	sketch_ws.simulate_pointer_moved(p_face_screen)
	sketch_ws.simulate_click(p_face_screen)
	await process_frame
	sketch_ws.set_push_depth(0.5, true)
	_check(sketch_ws.is_push_active() and sketch_ws.is_push_valid() and sketch_ws.is_push_preview_shown(), "push/pull on a part sketch face updates a live preview and numeric depth")
	sketch_ws.commit_push()
	await process_frame
	_check((part_page._forms() as Array).size() == 1 and str(part_page._forms()[0].get("kind", "")) == "profile" and _pack.build_part(new_part_id).validate().is_empty() and part_page._sketch.stroke_count() == 0, "push/pull commits the sketch face as a valid part profile form and consumes old strokes")
	sketch_ws.set_tool("pushpull")
	await process_frame
	var sketch_top := -1
	for i in part_page._baked_faces.size():
		var normal: Vector3 = part_page._baked_faces[i].get("normal", Vector3.UP)
		if normal.y > 0.9:
			sketch_top = i
			break
	_check(sketch_top >= 0, "baked faces are available for face picking")
	if sketch_top >= 0:
		var face_center: Vector3 = part_page._baked_faces[sketch_top].get("centroid", Vector3.ZERO)
		sketch_ws.simulate_click(part_page._preview.project(face_center))
		await process_frame
		sketch_ws.set_push_depth(0.25, true)
		sketch_ws.commit_push()
		await process_frame
		_check((part_page._forms() as Array).size() == 2 and str(part_page._forms()[1].get("op", "")) == "add", "push/pull face outward adds an extruded form")
		sketch_ws.set_tool("pushpull")
		await process_frame
		sketch_top = -1
		for i in part_page._baked_faces.size():
			var normal2: Vector3 = part_page._baked_faces[i].get("normal", Vector3.UP)
			if normal2.y > 0.9:
				sketch_top = i
				break
		if sketch_top >= 0:
			var face_center2: Vector3 = part_page._baked_faces[sketch_top].get("centroid", Vector3.ZERO)
			sketch_ws.simulate_click(part_page._preview.project(face_center2))
			await process_frame
			sketch_ws.set_push_depth(-0.15, true)
			sketch_ws.commit_push()
			await process_frame
			_check((part_page._forms() as Array).size() == 3 and str(part_page._forms()[2].get("op", "")) == "subtract" and _pack.build_part(new_part_id).validate().is_empty(), "pulling a face inward subtracts a pocket")
	sketch_ws.set_tool("pushpull")
	await process_frame
	var before_cancel: int = (part_page._forms() as Array).size()
	sketch_top = -1
	for i in part_page._baked_faces.size():
		var normal3: Vector3 = part_page._baked_faces[i].get("normal", Vector3.UP)
		if normal3.y > 0.9:
			sketch_top = i
			break
	if sketch_top >= 0:
		var cancel_center: Vector3 = part_page._baked_faces[sketch_top].get("centroid", Vector3.ZERO)
		sketch_ws.simulate_click(part_page._preview.project(cancel_center))
		await process_frame
		sketch_ws.set_push_depth(0.2, true)
		sketch_ws.cancel_active_operation()
		await process_frame
		_check(not sketch_ws.is_push_active() and (part_page._forms() as Array).size() == before_cancel and not sketch_ws.is_push_preview_shown(), "cancelling push/pull restores the model without adding a form")
	var count_for_undo: int = (part_page._forms() as Array).size()
	sketch_ws._do_undo()
	await process_frame
	var undo_ok := (part_page._forms() as Array).size() == count_for_undo - 1
	sketch_ws._do_redo()
	await process_frame
	_check(undo_ok and (part_page._forms() as Array).size() == count_for_undo, "shared workspace Undo/Redo restores part forms snapshots")
	part_page._on_delete()
	_check(_pack.part_defs.size() == part_count, "part page deletes part")

	# Model page: viewport-first document bar, create, add child node, preview, delete.
	creator.open_page("model")
	var model_page = creator.get_page("model")
	var model_count := _pack.model_defs.size()
	var model_menu: PopupMenu = model_page._open_menu_button.get_popup()
	model_page._populate_open_menu(model_menu)
	_check(not ("_list_box" in model_page) and model_page._header_bar != null and model_page._header_bar.visible and model_page._open_menu_button != null and model_page._open_menu_button.tooltip_text == "Ouvrir un modèle" and model_menu.item_count == model_count and model_page._delete_button.text == "" and model_page._open_part_button.text == "" and model_page._duplicate_button.text == "", "model page has no left model list and exposes icon-only document-bar actions with an Ouvrir un modèle menu")
	model_page._on_new()
	_check(_pack.model_defs.size() == model_count + 1, "model page creates a new model")
	var new_model_id: String = model_page._selected_id
	model_page._selected_node = 0
	model_page._rebuild_add_parent_options()
	model_page._refresh_add_slots()
	# Choose the arm part and attach to the first root slot.
	VoxelCreatorUi.option_select(model_page._add_part_select, "arm")
	model_page._on_add_node()
	_check((_pack.model_defs[new_model_id]["nodes"] as Array).size() == 2, "model page adds a child node through a slot")
	_check(_pack.build_model(new_model_id).validate().is_empty(), "edited model validates: %s" % str(_pack.build_model(new_model_id).validate()))
	_check(model_page._instance != null, "model page builds a preview instance")
	# Slot markers, Attacher menu and selected-part transform gizmo.
	model_page._select_node(-1)
	var new_markers: Array = model_page._slot_markers
	var new_marker_mesh: MeshInstance3D = null
	if not new_markers.is_empty():
		new_marker_mesh = (new_markers[0] as Node3D).get_node_or_null("MarkerSphere") as MeshInstance3D
	var new_marker_mat: StandardMaterial3D = new_marker_mesh.material_override as StandardMaterial3D if new_marker_mesh != null else null
	_check(new_markers.size() == 2 and new_marker_mesh != null and new_marker_mat != null and new_marker_mat.albedo_color == Color("#FBBF24") and new_marker_mat.no_depth_test and (new_markers[0] as Node3D).visible and (new_markers[0] as Node3D).name.begins_with("SlotMarker_"), "model preview shows clickable yellow slot spheres for every slot on the model")
	model_page._select_slot_marker(1, "hand")
	var hand_mesh := ((model_page._slot_markers[1] as Node3D).get_node_or_null("MarkerSphere") as MeshInstance3D)
	var other_mesh := ((model_page._slot_markers[0] as Node3D).get_node_or_null("MarkerSphere") as MeshInstance3D)
	_check(hand_mesh != null and other_mesh != null and (hand_mesh.material_override as StandardMaterial3D).albedo_color == Color("#7DD3FC") and (other_mesh.material_override as StandardMaterial3D).albedo_color == Color("#FBBF24"), "selected slot sphere is highlighted in light blue while other slots stay yellow")
	model_page._clear_slot_marker_selection()
	_check((hand_mesh.material_override as StandardMaterial3D).albedo_color == Color("#FBBF24"), "closing the Attacher menu restores the selected slot sphere to yellow")
	var attach_menu: PopupMenu = model_page._attach_menu
	model_page._attach_parent_index = 1
	model_page._attach_slot_name = "hand"
	model_page._populate_attach_menu(attach_menu)
	var crystal_item := -1
	for menu_index in attach_menu.item_count:
		if str(attach_menu.get_item_metadata(menu_index)) == "crystal":
			crystal_item = menu_index
	_check(attach_menu.item_count >= 8 and attach_menu.is_item_disabled(0) and str(attach_menu.get_item_text(0)) == "Attacher à arm · hand" and crystal_item >= 0, "clicking a slot opens the Attacher menu listing every available part")
	var nodes_before_attach: int = (model_page._nodes() as Array).size()
	if crystal_item >= 0:
		model_page._on_attach_menu_index_pressed(crystal_item)
	var attached_nodes: Array = _pack.model_defs[new_model_id]["nodes"]
	var attached_ok: bool = attached_nodes.size() == nodes_before_attach + 1
	if attached_ok:
		var attached: Dictionary = attached_nodes[attached_nodes.size() - 1]
		attached_ok = str(attached.get("part_id", "")) == "crystal" and int(attached.get("parent", -1)) == 1 and str(attached.get("slot", "")) == "hand" and (attached.get("position", []) as Array) == [0.0, 0.0, 0.0] and (attached.get("rotation", []) as Array) == [0.0, 0.0, 0.0] and (attached.get("scale", []) as Array) == [1.0, 1.0, 1.0] and _pack.build_model(new_model_id).validate().is_empty()
	_check(attached_ok, "Attacher attaches the chosen part with its anchor on the clicked slot and keeps the model valid")
	model_page._populate_attach_menu(attach_menu)
	var delete_index := attach_menu.item_count - 1
	var delete_meta = attach_menu.get_item_metadata(delete_index)
	var delete_ok: bool = delete_meta is Dictionary and str((delete_meta as Dictionary).get("action", "")) == "delete" and int((delete_meta as Dictionary).get("node_index", -1)) == 2 and str(attach_menu.get_item_text(delete_index)).contains("Cristal")
	_check(delete_ok and attach_menu.is_item_disabled(attach_menu.item_count - 2), "Attacher menu lists existing parts attached to the slot at the end with a delete action")
	if delete_ok:
		model_page._on_attach_menu_index_pressed(delete_index)
	_check((_pack.model_defs[new_model_id]["nodes"] as Array).size() == nodes_before_attach and _pack.build_model(new_model_id).validate().is_empty(), "deleting an attached part from the slot menu removes its node and keeps the model valid")
	_check(model_page._attach_part_to_slot(1, "missing_slot", "crystal") == -1, "Attacher rejects an unknown slot")
	# Gizmo pivot stays on the slot anchor even after the child is translated.
	model_page._select_node(1)
	var child_node: Dictionary = model_page._nodes()[1]
	var joint_before: Node3D = model_page._instance.get_joint_node(str(model_page._nodes()[0].get("name", "anvil")), "top")
	var ctx_before: Dictionary = model_page._gizmo_context()
	model_page._apply_gizmo_value(child_node, "position", Vector3(0.5, 0.0, 0.0))
	var ctx_after: Dictionary = model_page._gizmo_context()
	var child_element: Node3D = model_page._instance.get_element_node(str(child_node.get("name", "arm")))
	_check(joint_before != null and not ctx_before.is_empty() and (ctx_before["pivot"] as Vector3).is_equal_approx(joint_before.global_position) and (ctx_after["pivot"] as Vector3).is_equal_approx(joint_before.global_position) and child_element != null and not (ctx_after["pivot"] as Vector3).is_equal_approx(child_element.global_position), "gizmo stays centered on the slot anchor instead of the moved part origin")
	model_page._select_node(0)
	var markers_hidden: bool = not model_page._slot_markers.is_empty()
	for marker_node in model_page._slot_markers:
		if (marker_node as Node3D).visible:
			markers_hidden = false
	_check(markers_hidden and not model_page._gizmo_context().is_empty() and model_page._gizmo_root != null and model_page._gizmo_root.visible and model_page._gizmo_mode_bar.visible and (model_page._gizmo_mode_buttons["translate"] as Button).theme_type_variation == "PrimaryButton", "selecting a part hides the slot spheres and shows the part transform gizmo with mode buttons")
	model_page._set_gizmo_mode("rotate")
	_check(model_page._gizmo_mode == "rotate" and (model_page._gizmo_groups["rotate"] as Node3D).visible and not (model_page._gizmo_groups["translate"] as Node3D).visible and (model_page._gizmo_mode_buttons["rotate"] as Button).theme_type_variation == "PrimaryButton", "gizmo mode buttons switch between translate, rotate and scale")
	model_page._set_gizmo_mode("scale")
	var model_ev_r := InputEventKey.new()
	model_ev_r.physical_keycode = KEY_R
	model_ev_r.pressed = true
	model_page._unhandled_key_input(model_ev_r)
	var shortcut_ok: bool = model_page._gizmo_mode == "rotate" and (model_page._gizmo_groups["rotate"] as Node3D).visible
	var model_ev_t := InputEventKey.new()
	model_ev_t.physical_keycode = KEY_T
	model_ev_t.pressed = true
	model_page._unhandled_key_input(model_ev_t)
	shortcut_ok = shortcut_ok and model_page._gizmo_mode == "translate" and (model_page._gizmo_groups["translate"] as Node3D).visible
	var model_ev_e := InputEventKey.new()
	model_ev_e.physical_keycode = KEY_E
	model_ev_e.pressed = true
	model_page._unhandled_key_input(model_ev_e)
	shortcut_ok = shortcut_ok and model_page._gizmo_mode == "scale" and (model_page._gizmo_groups["scale"] as Node3D).visible
	_check(shortcut_ok, "R/T/E keyboard shortcuts switch the gizmo to rotate, translate and scale")
	var root_node: Dictionary = model_page._nodes()[0]
	model_page._apply_gizmo_value(root_node, "position", Vector3(0.5, 1.0, -0.5))
	model_page._apply_gizmo_value(root_node, "rotation", Vector3(0.0, 45.0, 0.0))
	model_page._apply_gizmo_value(root_node, "scale", Vector3(1.2, 1.2, 1.2))
	var root_element: Node3D = model_page._instance.get_element_node(str(root_node.get("name", "anvil")))
	_check(root_element != null and root_element.position.is_equal_approx(Vector3(0.5, 1.0, -0.5)) and root_element.rotation_degrees.is_equal_approx(Vector3(0.0, 45.0, 0.0)) and root_element.scale.is_equal_approx(Vector3(1.2, 1.2, 1.2)) and _pack.model_defs[new_model_id]["nodes"][0]["position"] == [0.5, 1.0, -0.5], "gizmo edits apply position, rotation and scale to the selected part node")
	model_page._select_node(-1)
	var markers_shown_again: bool = not model_page._slot_markers.is_empty()
	for marker_node in model_page._slot_markers:
		if not (marker_node as Node3D).visible:
			markers_shown_again = false
	_check(markers_shown_again and not model_page._gizmo_root.visible and not model_page._gizmo_mode_bar.visible, "deselecting a part hides the gizmo and shows the slot spheres again")
	model_page._select("golem", true)
	var golem_markers: Array = model_page._slot_markers
	var golem_marker_mesh: MeshInstance3D = null
	if not golem_markers.is_empty():
		golem_marker_mesh = (golem_markers[0] as Node3D).get_node_or_null("MarkerSphere") as MeshInstance3D
	var golem_marker_mat: StandardMaterial3D = golem_marker_mesh.material_override as StandardMaterial3D if golem_marker_mesh != null else null
	_check(golem_markers.size() == 8 and golem_marker_mat != null and golem_marker_mat.albedo_color == Color("#FBBF24") and golem_marker_mat.no_depth_test, "golem preview exposes its eight slot spheres drawn through the parts")
	model_page._select(new_model_id, false)
	model_page._on_delete()
	_check(_pack.model_defs.size() == model_count, "model page deletes model")

	# Animation page: create, add track/key, validate, delete.
	creator.open_page("animation")
	var anim_page = creator.get_page("animation")
	anim_page._select("idle", true)
	anim_page._selected_track = 3
	anim_page._select_key(0)
	_check(anim_page._gizmo_mode == "scale" and anim_page._gizmo_root != null and anim_page._gizmo_root.visible, "selecting a scale key shows the scale gizmo on the preview")
	anim_page._select("idle", true)
	var anim_count := _pack.anim_defs.size()
	var anim_menu: PopupMenu = anim_page._document_bar.open_button.get_popup()
	anim_page._document_bar._populate(anim_menu)
	_check(not ("_list_box" in anim_page) and anim_page._document_bar != null and anim_page._document_bar.open_button.tooltip_text == "Ouvrir une animation" and anim_menu.item_count == anim_count and anim_page._delete_button.text == "" and anim_page._document_bar.get_button("open_model").text == "", "animation page has no left list and exposes icon-only document-bar actions with an Ouvrir une animation menu")
	anim_page._on_new()
	_check(_pack.anim_defs.size() == anim_count + 1, "animation page creates a new animation")
	var new_anim_id: String = anim_page._selected_id
	_check(str(_pack.anim_defs[new_anim_id]["model"]) == "golem", "new animation inherits the current model")
	anim_page._on_add_track()
	VoxelCreatorUi.option_select(anim_page._track_target, "translation")
	anim_page._refresh_add_target_select()
	anim_page._on_add_track()
	_check((_pack.anim_defs[new_anim_id]["tracks"] as Array).size() == 2, "animation page adds rotation and translation tracks")
	anim_page._selected_track = 0
	anim_page._selected_key = -1
	anim_page._on_add_key()
	_check((_pack.anim_defs[new_anim_id]["tracks"][0]["keys"] as Array).size() == 3, "animation page adds a keyframe")
	var anim_tracks: Array = _pack.anim_defs[new_anim_id]["tracks"]
	var dope_lanes: int = anim_page._dope_sheet.lane_count()
	var dope_dots_ok: bool = anim_page._dope_sheet != null and dope_lanes == anim_tracks.size()
	for ti in anim_tracks.size():
		var track_keys: Array = (anim_tracks[ti] as Dictionary).get("keys", [])
		for ki in track_keys.size():
			var dot: Vector2 = anim_page._dope_sheet.key_dot_position(ti, ki)
			if absf(dot.y - anim_page._dope_sheet.lane_center_y(ti)) > 0.01:
				dope_dots_ok = false
	_check(dope_dots_ok, "animation dope sheet draws one lane per articulation/track with a dot per keyframe")
	var dope_click := InputEventMouseButton.new()
	dope_click.button_index = MOUSE_BUTTON_LEFT
	dope_click.pressed = true
	dope_click.position = anim_page._dope_sheet.key_dot_position(0, 1)
	anim_page._dope_sheet._gui_input(dope_click)
	_check(anim_page._selected_track == 0 and anim_page._selected_key == 1 and is_equal_approx(anim_page._preview_time, float(anim_tracks[0]["keys"][1]["time"])), "animation dope sheet selects the clicked keyframe dot and moves the playhead to it")
	_check(anim_page._gizmo_mode == "rotate" and anim_page._gizmo_root != null and anim_page._gizmo_root.visible, "selecting a rotation key shows the rotation gizmo over the articulation")
	var scrub_click := InputEventMouseButton.new()
	scrub_click.button_index = MOUSE_BUTTON_LEFT
	scrub_click.pressed = true
	scrub_click.position = Vector2(anim_page._dope_sheet.time_to_x(0.5), anim_page._dope_sheet.lane_center_y(1))
	anim_page._dope_sheet._gui_input(scrub_click)
	var lane_key_ok := false
	for lane_key in (anim_tracks[1] as Dictionary)["keys"]:
		if is_equal_approx(float((lane_key as Dictionary).get("time", 0.0)), 0.5):
			lane_key_ok = true
	_check(lane_key_ok and anim_page._selected_track == 1 and is_equal_approx(anim_page._preview_time, 0.5), "clicking an articulation lane at an instant creates/selects a key at that instant and shows the pose time")
	anim_page._selected_track = 1
	anim_page._select_key(0)
	var gizmo_translate_ok: bool = anim_page._gizmo_mode == "translate" and anim_page._gizmo_root != null and anim_page._gizmo_root.visible
	var drag_value_before := VoxelContentPack.v3((anim_tracks[1] as Dictionary)["keys"][0].get("value", [0, 0, 0]))
	var anim_camera: Camera3D = anim_page._preview.camera
	if anim_camera != null and gizmo_translate_ok:
		var gp0: Vector2 = anim_camera.unproject_position(anim_page._gizmo_pivot_world)
		var gp1: Vector2 = anim_camera.unproject_position(anim_page._gizmo_pivot_world + anim_page._gizmo_basis_world.x * (anim_page.GIZMO_AXIS_LENGTH * anim_page._gizmo_scale))
		var gdir: Vector2 = (gp1 - gp0).normalized()
		var gstart: Vector2 = gp0.lerp(gp1, 0.6)
		anim_page._begin_gizmo_drag(0, gstart)
		anim_page._update_gizmo_drag(gstart + gdir * 25.0)
		anim_page._on_preview_pointer_released(gstart + gdir * 25.0)
	var drag_value_after := VoxelContentPack.v3((anim_tracks[1] as Dictionary)["keys"][0].get("value", [0, 0, 0]))
	_check(gizmo_translate_ok and drag_value_after.x > drag_value_before.x + 0.001, "dragging the translation gizmo axis edits the selected keyframe value")
	var key_drag_press := InputEventMouseButton.new()
	key_drag_press.button_index = MOUSE_BUTTON_LEFT
	key_drag_press.pressed = true
	key_drag_press.position = anim_page._dope_sheet.key_dot_position(1, 0)
	anim_page._dope_sheet._gui_input(key_drag_press)
	var key_drag_motion := InputEventMouseMotion.new()
	key_drag_motion.position = Vector2(anim_page._dope_sheet.time_to_x(0.5), key_drag_press.position.y)
	anim_page._dope_sheet._gui_input(key_drag_motion)
	var key_drag_release := InputEventMouseButton.new()
	key_drag_release.button_index = MOUSE_BUTTON_LEFT
	key_drag_release.pressed = false
	key_drag_release.position = key_drag_motion.position
	anim_page._dope_sheet._gui_input(key_drag_release)
	_check(is_equal_approx(float((anim_tracks[1] as Dictionary)["keys"][0].get("time", -1.0)), 0.5) and is_equal_approx(anim_page._preview_time, 0.5), "dragging a keyframe dot horizontally moves it in time and updates the pose time")
	anim_page._on_frame_duration_changed(0.1)
	anim_page._on_step_duration_changed(0.5)
	_check(is_equal_approx(float(_pack.anim_defs[new_anim_id]["frame_duration"]), 0.1) and is_equal_approx(float(_pack.anim_defs[new_anim_id]["step_duration"]), 0.5) and is_equal_approx(anim_page._snap_time(0.36, false), 0.5) and is_equal_approx(anim_page._snap_time(0.36, true), 0.4), "animation frame/step settings control timeline snapping")
	anim_page._selected_track = 1
	anim_page._preview_time = 3.36
	anim_page._on_add_key()
	var extent_before: float = anim_page._timeline_extent
	anim_page._pan_timeline(100.0)
	_check(is_equal_approx(float(_pack.anim_defs[new_anim_id]["duration"]), 3.5) and is_equal_approx(anim_page._preview_time, 3.5) and anim_page._timeline_view_start > 0.0 and anim_page._timeline_extent > extent_before and anim_page._timeline_extent > float(_pack.anim_defs[new_anim_id]["duration"]), "animation duration auto-extends from keys and the timeline scrolls to infinite future time")
	var track0_before_pose := ((anim_tracks[0] as Dictionary)["keys"] as Array).size()
	anim_page._on_add_pose_key()
	var track0_has_end := false
	for pose_key in (anim_tracks[0] as Dictionary)["keys"]:
		if is_equal_approx(float((pose_key as Dictionary).get("time", 0.0)), 3.5):
			track0_has_end = true
	_check(track0_has_end and ((anim_tracks[0] as Dictionary)["keys"] as Array).size() == track0_before_pose + 1, "the full-pose key action snapshots every articulation at the current instant")
	anim_page._on_play()
	_check(anim_page._playing, "animation page plays preview")
	anim_page._on_stop()
	_check(not anim_page._playing, "animation page stops preview")
	anim_page._on_delete()
	_check(_pack.anim_defs.size() == anim_count, "animation page deletes animation")

	# Save from creator & signals.
	var saved_count := [0]
	creator.pack_saved.connect(func(_p): saved_count[0] += 1)
	creator.dirty = true
	creator.save_pack()
	_check(saved_count[0] == 1, "creator save emits pack_saved")
	_check(not creator.dirty, "creator is clean after save")
	_check(_pack.validate().is_empty(), "edited pack validates with no errors: %s" % str(_pack.validate()))
	creator.queue_free()
	await process_frame

	# Export of the edited pack.
	_check(_pack.export_zip("user://test_export_edited.zip"), "edited pack exports to zip")
	var edited_reader := ZIPReader.new()
	_check(edited_reader.open("user://test_export_edited.zip") == OK, "edited pack zip opens")
	edited_reader.close()

	print("[test] === Prefab documents & Voxel Studio ===")
	_remove_dir_recursive("user://test_prefabs")
	_remove_dir_recursive("user://test_prefabs_ui")
	var store_blocks := [
		{"pos": [2, 0, -1], "id": 20, "turns": 1, "flip": false},
		{"pos": [0, 0, 0], "id": 8, "turns": 2, "flip": true},
	]
	var store_markers := [
		{"id": 1, "tag": "spawnA", "text": "Spawn du joueur", "position": Vector3(0.5, 1.0, 0.5)},
		{"id": 2, "tag": "anchor", "text": "Entrée", "position": Vector3(0.5, 0.0, 3.0)},
	]
	var save_result := PrefabStore.save_prefab("Maison Test", store_blocks, store_markers, "user://test_prefabs")
	_check(bool(save_result.get("ok", false)) and str(save_result.get("path", "")) == "user://test_prefabs/maison_test.json", "prefab store saves a sanitized data-only JSON file")
	_check(FileAccess.file_exists("user://test_prefabs/maison_test.json"), "prefab file exists on disk")
	var loaded_prefab := PrefabStore.load_file(str(save_result.get("path", "")))
	_check(bool(loaded_prefab.get("ok", false)), "saved prefab loads back")
	var loaded_data: Dictionary = loaded_prefab.get("data", {})
	_check(str(loaded_data.get("name", "")) == "Maison Test" and (loaded_data.get("blocks", []) as Array).size() == 2 and (loaded_data.get("markers", []) as Array).size() == 2, "loaded prefab keeps name, blocks and markers")
	var first_block: Dictionary = loaded_data["blocks"][0]
	_check(first_block["pos"] == [0.0, 0.0, 0.0] and int(first_block["turns"]) == 2 and bool(first_block["flip"]), "prefab blocks are sorted and keep orientation bits")
	var second_block: Dictionary = loaded_data["blocks"][1]
	_check(second_block["pos"] == [2.0, 0.0, -1.0] and int(second_block["id"]) == 20 and int(second_block["turns"]) == 1, "prefab blocks keep registry ids and horizontal turns")
	var listed := PrefabStore.list_prefabs("user://test_prefabs")
	_check(listed.size() == 1 and str(listed[0]["name"]) == "Maison Test" and int(listed[0]["blocks"]) == 2 and int(listed[0]["markers"]) == 2, "prefab list reports block and marker counts")
	var bad_data := {"format": 1, "name": "", "blocks": [{"pos": [0, 0], "id": 0, "turns": 9}], "markers": [{"tag": "", "position": [0, 0, 0], "text": 3}]}
	_check(PrefabStore.validate(bad_data).size() >= 4, "prefab validation rejects malformed data")
	_check(not bool(PrefabStore.save_data(bad_data, "user://test_prefabs").get("ok", true)), "invalid prefab is not written")

	var stage := PrefabStage.new()
	root.add_child(stage)
	stage.setup(registry)
	_check(stage.cells.is_empty() and stage.markers.is_empty() and stage._grid_root != null, "prefab stage starts empty with its 1x1 grid at y=0")
	_check(stage._grid_root.get_node_or_null("GridLines") != null and stage._grid_root.get_node_or_null("GridPlane") != null, "prefab grid renders a plane and 1x1 grid lines")
	stage.set_voxel(Vector3i(0, 0, 0), 8, 1, true)
	_check(stage.block_count() == 1 and stage.get_voxel(Vector3i(0, 0, 0))["turns"] == 1 and bool(stage.get_voxel(Vector3i(0, 0, 0))["flip"]), "prefab stage stores oriented voxels")
	var orient_key := "8:5"
	_check(stage._multimeshes.has(orient_key) and (stage._multimeshes[orient_key] as MultiMeshInstance3D).visible and (stage._multimeshes[orient_key] as MultiMeshInstance3D).multimesh.instance_count == 1, "prefab stage batches oriented voxels in a MultiMesh")
	_check(not stage.set_voxel(Vector3i(0, -1, 0), 8), "prefab stage rejects cells below the grid plane")
	_check(not stage.set_voxel(Vector3i(PrefabStage.GRID_HALF, 0, 0), 8), "prefab stage rejects cells outside the grid bounds")
	_check(not stage.set_voxel(Vector3i(0, 1, 0), 999), "prefab stage rejects unknown voxel ids")
	var hit := stage.raycast(Vector3(0.5, 5.0, 0.5), Vector3(0, -1, 0), 20.0)
	_check(bool(hit.get("hit", false)) and str(hit.get("kind", "")) == "voxel" and hit.get("cell") == Vector3i(0, 0, 0) and hit.get("normal") == Vector3i(0, 1, 0) and hit.get("target_cell") == Vector3i(0, 1, 0), "prefab raycast hits voxels and computes the placement cell")
	var grid_hit := stage.raycast(Vector3(4.5, 5.0, 4.5), Vector3(0, -1, 0), 20.0)
	_check(bool(grid_hit.get("hit", false)) and str(grid_hit.get("kind", "")) == "grid" and grid_hit.get("target_cell") == Vector3i(4, 0, 4) and float(grid_hit.get("distance", 0.0)) > 4.9 and float(grid_hit.get("distance", 0.0)) < 5.1, "prefab raycast falls back to the y=0 grid")
	_check(stage.marker_position_for_hit(hit) == Vector3(0.5, 1.0, 0.5), "marker position on a top face sits on the surface")
	_check(stage.marker_position_for_hit(grid_hit) == Vector3(4.5, 0.0, 4.5), "marker position on the grid is at y=0")
	var marker_info := stage.add_marker(Vector3(0.5, 1.0, 0.5), " spawnA ", "Spawn du joueur")
	_check(int(marker_info["id"]) == 1 and str(marker_info["tag"]) == "spawnA" and stage.marker_count() == 1, "prefab stage adds tagged markers")
	var tag_label_found := false
	var text_label_found := false
	for child in stage._marker_root.get_child(0).get_children():
		if child is Label3D:
			if (child as Label3D).text == "spawnA":
				tag_label_found = true
			elif (child as Label3D).text == "Spawn du joueur":
				text_label_found = true
	_check(tag_label_found and text_label_found, "marker gizmo shows tag and hidden-text labels in the editor")
	_check(stage.update_marker(1, "ChestA", "Coffre"), "prefab stage updates a marker")
	_check(stage.get_marker(1).get("tag") == "ChestA" and stage.get_marker(1).get("text") == "Coffre", "updated marker keeps id and new tag/text")
	_check(stage.remove_marker(1) and stage.marker_count() == 0, "prefab stage removes a marker")
	stage.clear_all()
	stage.set_voxel(Vector3i(-1, 0, 2), 20, 3, true)
	stage.set_voxel(Vector3i(1, 1, 0), 24, 1, false)
	stage.add_marker(Vector3(0.5, 1.0, 2.5), "connection", "Vers le nord")
	var prefab_data := stage.to_data("Mon Prefab!")
	_check(str(prefab_data["id"]) == "mon_prefab" and (prefab_data["blocks"] as Array).size() == 2 and (prefab_data["markers"] as Array).size() == 1, "prefab stage serializes to clean prefab data")
	_check(PrefabStore.validate(prefab_data).is_empty(), "stage output validates clean")
	stage.clear_all()
	var load_errors := stage.from_data(prefab_data)
	_check(load_errors.is_empty() and stage.block_count() == 2 and stage.marker_count() == 1 and bool(stage.get_voxel(Vector3i(-1, 0, 2))["flip"]) and int(stage.get_voxel(Vector3i(-1, 0, 2))["turns"]) == 3, "prefab stage reloads blocks and markers from data")
	_check(int(stage.add_marker(Vector3.ZERO, "anchor", "").get("id", 0)) == 2, "marker ids continue after loaded markers")
	stage.queue_free()
	await process_frame

	var studio := VoxelStudio.new()
	studio.prefab_dir = "user://test_studio_ui"
	root.add_child(studio)
	var opened_count := [0]
	var closed_count := [0]
	studio.opened.connect(func(): opened_count[0] += 1)
	studio.closed.connect(func(): closed_count[0] += 1)
	studio.setup(_pack, snap)
	studio.open_studio()
	await process_frame
	var pack_editor := studio.get_pack_editor()
	_check(studio.is_open() and studio.get_active_document_id() == "pack", "studio.open_studio() opens on the content pack document")
	_check(pack_editor != null and pack_editor.visible and pack_editor.get_page("shape") != null and pack_editor.get_page("voxel") != null, "studio embeds the VoxelCreator pages as the content document")
	_check(opened_count[0] == 1, "studio emits opened when opened")
	var docs := studio.get_open_documents()
	_check(docs.size() == 1 and str(docs[0]["kind"]) == "pack" and str(docs[0]["title"]).contains("Contenu"), "open-files bar starts with the content pack tab")
	var prefab_doc := studio.new_prefab_document("")
	await process_frame
	var editor: PrefabEditor = studio.get_active_prefab_editor()
	var prefab_doc_id := str(prefab_doc["id"])
	_check(editor != null and studio.get_active_document_id() == prefab_doc_id and editor._active, "studio.new_prefab_document opens an active prefab tab")
	_check(not pack_editor.visible and editor._ui_root.visible and editor.fly_camera.current, "switching to a prefab tab shows its editor and camera")
	docs = studio.get_open_documents()
	_check(docs.size() == 2 and str(docs[1]["title"]).begins_with("Prefab · "), "open-files bar shows content + prefab tabs")
	_check(editor.get_display_name() == "nouveau_prefab" and editor.stage.block_count() == 0 and editor.stage.markers.is_empty(), "new prefab document starts empty with a unique name")
	_check(editor._hotbar_ids.size() == 9 and int(editor._hotbar_ids[0]) == 8 and int(editor._hotbar_ids[1]) == 20 and int(editor._hotbar_ids[8]) == 17, "prefab editor builds its 9-slot shortcut bar")
	editor.fly_camera.set_view(Vector3(0.5, 5.0, 5.0), 0.0, deg_to_rad(-48.0))
	editor._process(0.016)
	_check(bool(editor._target.get("hit", false)) and str(editor._target.get("kind", "")) == "grid", "prefab editor aims at the y=0 grid when empty")
	editor._handle_right_click()
	_check(int(editor.stage.get_voxel(Vector3i(0, 0, 0)).get("id", 0)) == 8, "right click places the selected block on the grid")
	editor.fly_camera.set_view(Vector3(0.5, 5.0, 0.5), 0.0, deg_to_rad(-88.0))
	editor._process(0.016)
	_check(str(editor._target.get("kind", "")) == "voxel" and editor._target.get("cell") == Vector3i(0, 0, 0) and editor._target.get("target_cell") == Vector3i(0, 1, 0), "aiming at a placed block gives the adjacent placement cell")
	var ev_r := InputEventKey.new()
	ev_r.physical_keycode = KEY_R
	ev_r.pressed = true
	editor._unhandled_input(ev_r)
	var ev_t := InputEventKey.new()
	ev_t.physical_keycode = KEY_T
	ev_t.pressed = true
	editor._unhandled_input(ev_t)
	_check(editor._place_turns == 1 and editor._place_flip, "R rotates and T flips the placement orientation")
	editor._handle_right_click()
	var placed_top := editor.stage.get_voxel(Vector3i(0, 1, 0))
	_check(int(placed_top.get("id", 0)) == 8 and int(placed_top.get("turns", -1)) == 1 and bool(placed_top.get("flip", false)), "placed block stores R rotation and T vertical flip")
	editor._process(0.016)
	editor._handle_left_click()
	_check(editor.stage.get_voxel(Vector3i(0, 1, 0)).is_empty(), "left click breaks the aimed block")
	editor._open_inventory()
	await process_frame
	_check(editor._inventory_open and editor._inventory_root.visible, "inventory opens as a creative overlay")
	_check(editor._inventory_grid.get_child_count() == _pack.voxel_defs.size(), "creative inventory lists every pack voxel (%d items)" % editor._inventory_grid.get_child_count())
	_check(editor._inventory_hotbar.get_child_count() == 9, "inventory shows the 9 clickable shortcut slots")
	editor._select_slot(2)
	editor._on_inventory_item_pressed(21)
	_check(int(editor._hotbar_ids[2]) == 21 and editor._selected_voxel_id() == 21, "clicking an inventory item assigns it to the selected shortcut slot")
	editor._on_inventory_slot_pressed(0)
	_check(editor._selected_slot == 0, "clicking a shortcut slot selects it")
	editor._close_inventory()
	editor._set_mode("markers")
	editor.fly_camera.set_view(Vector3(0.5, 5.0, 5.0), 0.0, deg_to_rad(-48.0))
	editor._process(0.016)
	editor._handle_right_click()
	_check(editor._marker_dialog_open and editor._marker_dialog.visible, "right click in marker mode opens the marker dialog")
	editor._marker_tag_edit.text = ""
	editor._on_marker_save_pressed()
	_check(editor.stage.marker_count() == 0 and editor._marker_dialog_open and editor._marker_dialog_error.text != "", "marker dialog requires a non-empty tag")
	editor._marker_tag_edit.text = "spawnA"
	editor._marker_text_edit.text = "Spawn du joueur"
	editor._on_marker_save_pressed()
	_check(editor.stage.marker_count() == 1 and str(editor.stage.markers[0]["tag"]) == "spawnA" and str(editor.stage.markers[0]["text"]) == "Spawn du joueur" and not editor._marker_dialog_open, "marker dialog saves tag and hidden text")
	editor._open_marker_dialog_for_id(1)
	editor._marker_tag_edit.text = "anchor"
	editor._marker_text_edit.text = "Entrée"
	editor._on_marker_save_pressed()
	_check(str(editor.stage.get_marker(1).get("tag", "")) == "anchor" and str(editor.stage.get_marker(1).get("text", "")) == "Entrée", "marker dialog edits an existing marker")
	editor._set_mode("blocks")
	editor._name_edit.text = "Maison UI"
	_check(editor.is_dirty(), "renaming a prefab marks it dirty")
	var first_summary := editor.save_current_prefab()
	var ui_prefabs := PrefabStore.list_prefabs("user://test_studio_ui")
	_check(bool(first_summary.get("ok", false)) and ui_prefabs.size() == 1 and str(ui_prefabs[0]["name"]) == "Maison UI" and int(ui_prefabs[0]["blocks"]) == 1 and int(ui_prefabs[0]["markers"]) == 1 and not editor.is_dirty(), "prefab editor saves blocks and markers from its tab")
	_check(editor.get_loaded_id() == "maison_ui", "saved prefab remembers its loaded id")
	docs = studio.get_open_documents()
	_check(str(docs[1]["title"]).contains("Maison UI") and not bool(docs[1]["dirty"]), "open tab title follows the prefab name and dirty state")
	var reopen_result := studio.open_prefab_document("maison_ui")
	_check(bool(reopen_result.get("ok", false)) and studio.get_active_document_id() == prefab_doc_id and studio.get_open_documents().size() == 2, "opening an already open prefab activates its existing tab")
	var second_doc := studio.new_prefab_document("deuxieme")
	await process_frame
	var editor2: PrefabEditor = studio.get_active_prefab_editor()
	var second_doc_id := str(second_doc["id"])
	editor2.stage.set_voxel(Vector3i(2, 0, 2), 20, 1, false)
	editor2.stage.add_marker(Vector3(2.5, 1.0, 2.5), "anchor", "Entrée")
	editor2.save_current_prefab()
	_check(studio.get_open_documents().size() == 3, "each new prefab gets its own open tab")
	editor2._on_prefab_entry_pressed("maison_ui")
	await process_frame
	_check(studio.get_active_document_id() == prefab_doc_id, "clicking a saved prefab in the list opens its tab")
	studio.close_document(second_doc_id)
	await process_frame
	_check(studio.get_open_documents().size() == 2, "closing a clean prefab tab removes it")
	var loaded_second := studio.open_prefab_document("deuxieme")
	await process_frame
	var third_editor: PrefabEditor = studio.get_active_prefab_editor()
	var loaded_second_doc_id := str(loaded_second.get("doc_id", ""))
	_check(bool(loaded_second.get("ok", false)) and loaded_second_doc_id != second_doc_id and loaded_second_doc_id != prefab_doc_id, "opening a closed prefab creates a new tab")
	_check(third_editor.stage.block_count() == 1 and third_editor.stage.marker_count() == 1 and str(third_editor.stage.get_marker(1).get("tag", "")) == "anchor" and str(third_editor.stage.get_marker(1).get("text", "")) == "Entrée", "reopened prefab restores blocks and markers")
	_check(int(third_editor.stage.get_voxel(Vector3i(2, 0, 2)).get("turns", -1)) == 1, "reopened prefab restores block orientation")
	var draft_doc := studio.new_prefab_document("brouillon")
	await process_frame
	var draft_editor: PrefabEditor = studio.get_active_prefab_editor()
	var draft_id := str(draft_doc["id"])
	draft_editor.stage.set_voxel(Vector3i(1, 0, 1), 8, 0, false)
	_check(draft_editor.is_dirty(), "editing a new prefab marks the tab dirty")
	studio.close_document(draft_id)
	_check(studio._confirm_root.visible and studio.get_open_documents().size() == 4, "closing a dirty prefab tab asks for confirmation")
	studio._on_confirm_discard()
	await process_frame
	_check(not studio._confirm_root.visible and studio.get_open_documents().size() == 3, "discarding the confirmation closes the dirty tab")
	studio._activate_doc("pack")
	await process_frame
	_check(studio.get_active_document_id() == "pack" and pack_editor.visible and not third_editor._ui_root.visible, "clicking the content tab switches back to the pack editor")
	studio._activate_doc(loaded_second_doc_id)
	await process_frame
	_check(studio.get_active_document_id() == loaded_second_doc_id and third_editor._ui_root.visible and third_editor.fly_camera.current, "switching back to a prefab tab restores its editor and camera")
	studio.close_studio()
	await process_frame
	_check(not studio.is_open() and closed_count[0] == 1 and not pack_editor.visible and not third_editor._active, "closing the studio deactivates documents and emits closed")
	studio.open_studio()
	await process_frame
	_check(studio.is_open() and opened_count[0] == 2 and studio.get_active_document_id() == loaded_second_doc_id and studio.get_open_documents().size() == 3, "reopening the studio restores open tabs and the last active document")
	studio.close_studio()
	await process_frame
	studio.queue_free()
	await process_frame

	# Final summary and cleanup.
	_remove_dir_recursive("user://test_pack")
	_remove_dir_recursive("user://test_prefabs")
	_remove_dir_recursive("user://test_studio_ui")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_export.zip"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_export_edited.zip"))
	_remove_dir_recursive("user://exports")
	print("[test] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[test] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
