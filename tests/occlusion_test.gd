extends SceneTree
## Headless occlusion mesher tests: exact clipping, orientations, inner shells / closed
## cells, isolated fast path, cross-volume occlusion, multi-surface material grouping,
## alpha_blend rules, determinism and flipbook custom data.

const CUBE_STONE := 1
const CUBE_PLANKS := 7
const SLAB_PLANKS := 12
const SLOPE_PLANKS := 17
const WALL_STONE := 20
const MURET_STONE := 21
const STAIRS_PLANKS := 15

var _passed := 0
var _failed := 0
var _registry: VoxelRegistry


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[occ] ok   ", label)
	else:
		_failed += 1
		print("[occ] FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _volume(ids: Array, orientations: Array = [], size := Vector3i.ZERO) -> Dictionary:
	var volume_size := size
	if volume_size == Vector3i.ZERO:
		volume_size = Vector3i(ids.size(), 1, 1)
	var packed_ids := PackedInt32Array()
	for value in ids:
		packed_ids.append(int(value))
	var data := {"size": volume_size, "ids": packed_ids}
	if not orientations.is_empty():
		var packed_orientations := PackedByteArray()
		for value in orientations:
			packed_orientations.append(int(value) & 7)
		data["orientations"] = packed_orientations
	return data


func _single(id: int, orientation: int = 0) -> Dictionary:
	return _volume([id], [orientation], Vector3i(1, 1, 1))


func _grid3(center_id: int, center_orientation: int = 0) -> Dictionary:
	var ids: Array = []
	var orientations: Array = []
	for z in 3:
		for y in 3:
			for x in 3:
				var center := x == 1 and y == 1 and z == 1
				ids.append(center_id if center else CUBE_STONE)
				orientations.append(center_orientation if center else 0)
	return _volume(ids, orientations, Vector3i(3, 3, 3))


func _surfaces(mesh: Dictionary) -> Array:
	return mesh.get("surfaces", [])


func _all_vertices(mesh: Dictionary) -> PackedVector3Array:
	var result := PackedVector3Array()
	for surface_variant in _surfaces(mesh):
		result.append_array((surface_variant as Dictionary).get("vertices", PackedVector3Array()))
	return result


func _area(mesh: Dictionary) -> float:
	var vertices := _all_vertices(mesh)
	var total := 0.0
	for index in range(0, vertices.size(), 3):
		total += 0.5 * (vertices[index + 1] - vertices[index]).cross(vertices[index + 2] - vertices[index]).length()
	return total


func _mesh(data: Dictionary, neighbours: Dictionary = {}) -> Dictionary:
	return _registry.debug_mesh_volume(data, neighbours)


func _close(a: float, b: float, tolerance: float = 0.001) -> bool:
	return absf(a - b) <= tolerance


func _run() -> void:
	var pack := VoxelContentPack.new()
	pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	var snap: Dictionary = pack.build_snapshot(true)
	_registry = snap["registry"]

	# --- Single shapes: base surfaces, inner shells. --------------------------------
	var cube := _mesh(_single(CUBE_PLANKS))
	_check(cube.triangles == 12 and _close(_area(cube), 6.0), "single cube emits 12 triangles / unit surface area 6")
	_check(cube.stats.outer_faces_emitted == 6 and cube.stats.inner_emitted == 0 and cube.stats.outer_faces_clipped == 0, "single cube emits all 6 boundary faces without clipping")
	var cube_surface: Dictionary = _surfaces(cube)[0]
	var cube_vertices: PackedVector3Array = cube_surface.vertices
	_check((cube_surface.normals as PackedVector3Array).size() == cube_vertices.size() and (cube_surface.uvs as PackedVector2Array).size() == cube_vertices.size() and (cube_surface.flipbook as PackedFloat32Array).size() == cube_vertices.size() * 4, "mesh carries interleaved normals, UVs and flipbook attributes")
	var atlas_ok := true
	for uv in cube_surface.uvs:
		if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
			atlas_ok = false
	_check(atlas_ok, "atlas UVs stay in [0,1]")
	_check(_surfaces(cube).size() == 1 and int(cube_surface.group) == 0 and not bool(cube_surface.alpha_blend), "single-material cube emits one opaque surface for its render group")
	var slab := _mesh(_single(SLAB_PLANKS))
	_check(slab.triangles == 12 and _close(_area(slab), 4.0), "single slab emits 12 triangles / area 4 with inner top")
	_check(slab.stats.outer_faces_emitted == 5 and slab.stats.inner_emitted == 1 and slab.stats.inner_skipped_closed == 0, "isolated slab emits 5 boundary faces plus its inner shell")
	var wall := _mesh(_single(WALL_STONE))
	var muret := _mesh(_single(MURET_STONE))
	_check(wall.triangles > 0 and muret.triangles > 0 and _area(wall) > 0.4 and _area(muret) > 0.4, "wall and muret CSG shapes produce non empty occlusion meshes")

	# --- Exact partial clipping and full occlusion against cube/slab. ---------------
	var cube_with_slab := _mesh(_single(CUBE_PLANKS), {"px": _single(SLAB_PLANKS)})
	_check(_close(_area(cube_with_slab), 5.5), "cube face is exact-clipped to half area by an adjacent slab (area 5.5)")
	_check(cube_with_slab.stats.outer_faces_clipped == 1 and cube_with_slab.stats.outer_faces_fully_occluded == 0 and cube_with_slab.triangles == 12, "cube vs slab reports one clipped face and still 2 clipped triangles")
	var slab_with_cube := _mesh(_single(SLAB_PLANKS), {"nx": _single(CUBE_PLANKS)})
	_check(_close(_area(slab_with_cube), 3.5), "slab side face is fully hidden behind an adjacent full cube (area 3.5)")
	_check(slab_with_cube.stats.outer_faces_fully_occluded == 1 and slab_with_cube.stats.outer_faces_clipped == 0, "slab vs cube reports one fully occluded face")
	var cube_with_cube := _mesh(_single(CUBE_PLANKS), {"px": _single(CUBE_PLANKS)})
	_check(cube_with_cube.triangles == 10 and _close(_area(cube_with_cube), 5.0) and cube_with_cube.stats.outer_faces_fully_occluded == 1, "cube vs cube culls the shared face entirely (10 triangles / area 5)")

	# --- Orientation aware occlusion (horizontal turns + vertical flip). ------------
	var expected_cube_slope_areas := [6.0, 5.5, 5.0, 5.5, 6.0, 5.5, 5.0, 5.5]
	var expected_pair_triangles := [20, 18, 16, 18, 20, 18, 16, 18]
	var orientation_areas_ok := true
	var orientation_triangles_ok := true
	var cross_volume_ok := true
	var orientation_clip_ok := true
	for orientation in 8:
		var slope := _single(SLOPE_PLANKS, orientation)
		var against_cube := _mesh(_single(CUBE_PLANKS), {"px": slope})
		if not _close(_area(against_cube), expected_cube_slope_areas[orientation]):
			orientation_areas_ok = false
		if orientation == 1 or orientation == 3 or orientation == 5 or orientation == 7:
			if against_cube.stats.outer_faces_clipped != 1 or against_cube.triangles != 11:
				orientation_clip_ok = false
		if orientation == 0 or orientation == 2 or orientation == 4 or orientation == 6:
			if against_cube.stats.outer_faces_clipped != 0:
				orientation_clip_ok = false
		var pair := _mesh(_volume([CUBE_PLANKS, SLOPE_PLANKS], [0, orientation], Vector3i(2, 1, 1)))
		var slope_vs_cube := _mesh(slope, {"nx": _single(CUBE_PLANKS)})
		var combined_area := _area(against_cube) + _area(slope_vs_cube)
		if not _close(_area(pair), combined_area, 0.0005) or pair.triangles != against_cube.triangles + slope_vs_cube.triangles:
			cross_volume_ok = false
		if pair.triangles != expected_pair_triangles[orientation]:
			orientation_triangles_ok = false
	_check(orientation_areas_ok, "slope orientations produce the expected clipped cube areas (turns 0-3 and vertical flips 4-7)")
	_check(orientation_clip_ok, "slope orientations 1/3/5/7 clip the cube face with a diagonal (11 triangles, 1 face clipped)")
	_check(orientation_triangles_ok, "cube + slope pair emits the expected triangle counts per orientation (20/18/16/18/20/18/16/18)")
	_check(cross_volume_ok, "in-volume and cross-volume neighbour meshing are identical for all 8 slope orientations")

	var mesh_a := _mesh(_volume([CUBE_PLANKS, SLOPE_PLANKS], [0, 3], Vector3i(2, 1, 1)))
	var mesh_b := _mesh(_volume([CUBE_PLANKS, SLOPE_PLANKS], [0, 3], Vector3i(2, 1, 1)))
	_check(mesh_a.surfaces == mesh_b.surfaces and mesh_a.stats == mesh_b.stats, "occlusion meshing is deterministic (identical surfaces, flipbook data and stats)")

	# --- Solid interior culling, hollow cavities and closed inner shells. -----------
	var solid := _mesh(_grid3(CUBE_STONE))
	_check(solid.triangles == 108 and _close(_area(solid), 54.0), "3x3x3 solid cube emits only its outer shell (108 triangles / area 54)")
	_check(solid.stats.outer_faces_emitted == 54 and solid.stats.outer_faces_fully_occluded == 108, "3x3x3 solid cube records 108 fully occluded internal faces")
	var hollow_ids: Array = []
	for index in 27:
		hollow_ids.append(0 if index == 13 else CUBE_STONE)
	var hollow := _mesh(_volume(hollow_ids, [], Vector3i(3, 3, 3)))
	_check(hollow.triangles == 120 and _close(_area(hollow), 60.0), "3x3x3 hollow cavity emits outer (108) + cavity (12) triangles / area 60")
	var centered_slab := _mesh(_grid3(SLAB_PLANKS))
	_check(centered_slab.stats.inner_skipped_closed == 1 and centered_slab.stats.inner_emitted == 0, "slab fully surrounded by 6 full cubes is closed and skips its inner shell")
	var isolated_ids: Array = []
	for index in 27:
		isolated_ids.append(SLAB_PLANKS if index == 13 else 0)
	var isolated_slab := _mesh(_volume(isolated_ids, [], Vector3i(3, 3, 3)))
	_check(isolated_slab.stats.isolated_cells == 1 and isolated_slab.stats.outer_faces_emitted == 0 and isolated_slab.stats.inner_emitted == 0, "isolated interior cell uses the prebuilt fast path")
	_check(isolated_slab.triangles == slab.triangles and _close(_area(isolated_slab), _area(slab)), "isolated fast path emits the same surface as the single shape")
	var isolated_vertices_ok: bool = _all_vertices(isolated_slab).size() == _all_vertices(slab).size()
	if isolated_vertices_ok:
		var isolated_vertices := _all_vertices(isolated_slab)
		var slab_vertices := _all_vertices(slab)
		var offset := Vector3(1, 1, 1)
		for index in slab_vertices.size():
			if not isolated_vertices[index].is_equal_approx(slab_vertices[index] + offset):
				isolated_vertices_ok = false
				break
	_check(isolated_vertices_ok, "isolated fast path translates the cached surface to the cell origin")

	# --- All voxel definitions still build valid oriented preview meshes. -----------
	var all_orientations_ok := true
	for id in [CUBE_STONE, CUBE_PLANKS, SLAB_PLANKS, SLOPE_PLANKS, WALL_STONE, MURET_STONE, STAIRS_PLANKS]:
		for orientation in 8:
			var preview: ArrayMesh = _registry.build_definition_mesh(_registry.get_definition(id), orientation)
			if preview == null or preview.get_surface_count() != 1:
				all_orientations_ok = false
				break
	_check(all_orientations_ok, "registry preview mesh builds for cube, slab, slope, wall, muret and stairs across all 8 orientations")
	var stairs_0: PackedVector3Array = _all_vertices(_mesh(_single(STAIRS_PLANKS, 0)))
	var stairs_1: PackedVector3Array = _all_vertices(_mesh(_single(STAIRS_PLANKS, 1)))
	var stairs_4: PackedVector3Array = _all_vertices(_mesh(_single(STAIRS_PLANKS, 4)))
	_check(stairs_0 != stairs_1 and stairs_0 != stairs_4, "stairs horizontal turn and vertical flip change emitted vertex geometry")

	# --- Alpha-blend voxels: separate surface group and occlusion rules. ------------
	var glass_material := VoxelMaterial.new()
	glass_material.set_material_id("glass")
	glass_material.set_atlas_texture(pack.material_texture("starter"))
	glass_material.set_atlas_columns(4)
	glass_material.set_atlas_rows(4)
	glass_material.set_alpha_mode("alpha_blend")
	glass_material.set_cull_mode("disabled")
	var starter_material := pack.material_resource("starter")
	var glass_def := VoxelDefinition.new()
	glass_def.set_registry_id(100)
	glass_def.set_display_name("Glass")
	glass_def.set_render_shape(_registry.get_definition(CUBE_STONE).get_render_shape())
	glass_def.set_material_id("glass")
	glass_def.set_slots({"bottom": {"tile": 0}, "side": {"tile": 0}, "top": {"tile": 0}})
	var all_defs: Array = _registry.get_definitions().duplicate()
	all_defs.append(glass_def)
	var glass_registry := VoxelRegistry.new()
	glass_registry.set_materials([starter_material, glass_material])
	glass_registry.set_definitions(all_defs)
	var opaque_registry := _registry
	_registry = glass_registry
	var glass := _mesh(_single(100))
	var glass_surfaces := _surfaces(glass)
	_check(glass_surfaces.size() == 1 and bool((glass_surfaces[0] as Dictionary).alpha_blend) and int((glass_surfaces[0] as Dictionary).triangles) == 12 and _close(_area(glass), 6.0), "alpha_blend cube is emitted on a flagged translucent surface (12 triangles, area 6)")
	var glass_pair := _mesh(_volume([100, 100], [], Vector3i(2, 1, 1)))
	_check(glass_pair.triangles == 20 and _close(_area(glass_pair), 10.0) and int(glass_pair.stats.alpha_blend_triangles) == 20, "adjacent alpha_blend cubes cull their shared face (10 faces / 20 triangles)")
	var stone_glass := _mesh(_volume([CUBE_STONE, 100], [], Vector3i(2, 1, 1)))
	var stone_glass_surfaces := _surfaces(stone_glass)
	_check(stone_glass_surfaces.size() == 2 and int((stone_glass_surfaces[0] as Dictionary).triangles) == 12 and int((stone_glass_surfaces[1] as Dictionary).triangles) == 10, "alpha_blend neighbour does not occlude opaque faces (stone keeps 6 faces) and keeps 5 visible faces itself")
	_check(_close(_area({"surfaces": [_merge_surfaces(stone_glass_surfaces, false)]}), 6.0) and _close(_area({"surfaces": [_merge_surfaces(stone_glass_surfaces, true)]}), 5.0), "opaque and alpha_blend surfaces carry their own expected areas (6.0 and 5.0)")
	_check(not bool((stone_glass_surfaces[0] as Dictionary).alpha_blend) and bool((stone_glass_surfaces[1] as Dictionary).alpha_blend), "opaque surfaces sort before alpha_blend surfaces in the same chunk mesh")

	var trans_world := VoxelWorld.new()
	trans_world.set_seed(2026)
	trans_world.set_chunk_size(8)
	trans_world.set_view_distance(0)
	trans_world.set_vertical_radius(0)
	trans_world.set_worker_threads(1)
	trans_world.set_stream_center(Vector3(4.5, 4.5, 4.5))
	trans_world.set_registry(glass_registry)
	var trans_gen := VoxelGenerator.new()
	trans_gen.add_pass(MiniEmptyChunkPass.new())
	trans_gen.attach(trans_world)
	root.add_child(trans_world)
	for _i in 600:
		await process_frame
		if trans_world.is_chunk_loaded(Vector3i.ZERO):
			break
	trans_world.set_voxel(Vector3i(1, 1, 1), CUBE_STONE)
	trans_world.set_voxel(Vector3i(2, 1, 1), 100)
	var trans_info: Dictionary = trans_world.get_chunk_info(Vector3i.ZERO)
	_check(int(trans_info.get("alpha_blend_triangles", 0)) == 10 and int(trans_info.get("surfaces", 0)) == 2, "VoxelWorld builds one chunk mesh with separate opaque and alpha_blend surfaces")
	_check(int(trans_info.get("triangles", 0)) == 22 and bool(trans_info.get("has_mesh", false)) and not trans_info.has("has_translucent_mesh"), "world chunk mesh contains opaque + alpha_blend triangles (12 stone + 10 glass) with no legacy translucent stats")
	trans_gen.detach()
	trans_world.queue_free()
	await process_frame
	await process_frame
	_registry = opaque_registry

	print("[occ] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[occ] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)


func _merge_surfaces(surfaces: Array, blend: bool) -> Dictionary:
	var vertices := PackedVector3Array()
	for surface_variant in surfaces:
		var surface: Dictionary = surface_variant
		if bool(surface.get("alpha_blend", false)) == blend:
			vertices.append_array(surface.get("vertices", PackedVector3Array()))
	return {"vertices": vertices}
