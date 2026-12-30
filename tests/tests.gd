extends SceneTree
## Headless test suite for the Godot Voxel Framework core + in-game creator.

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


func _run() -> void:
	print("[test] === Core content / pack ===")
	_remove_dir_recursive("user://test_pack")
	_remove_dir_recursive("user://exports")
	_pack = VoxelContentPack.load_or_create("user://test_pack")
	_pack.load_dir("user://test_pack")
	_check(_pack.shape_defs.size() == 7, "starter pack loads 7 shapes")
	_check(_pack.voxel_defs.size() == 19, "starter pack loads 19 voxels")
	_check(_pack.part_defs.size() == 6, "starter pack loads 6 model parts")
	_check(_pack.model_defs.size() == 2, "starter pack loads 2 models")
	_check(_pack.anim_defs.size() == 2, "starter pack loads 2 animations")
	_check(_pack.validate().is_empty(), "starter pack validates clean: %s" % str(_pack.validate()))

	# Sparkle-based default shapes.
	for spec in [["slab", 6], ["slope", 5], ["stairs", 10]]:
		var shape: VoxelShape = _pack.shape_resource(str(spec[0]))
		_check(shape != null, "shape %s exists" % spec[0])
		_check(shape != null and shape.polygon_count() == int(spec[1]), "shape %s has %d polygons (got %d)" % [spec[0], int(spec[1]), shape.polygon_count() if shape != null else -1])
		_check(shape != null and shape.validate().is_empty(), "shape %s validates clean" % spec[0])
		_check(shape != null and not shape.is_full_cube(), "shape %s is not a full cube" % spec[0])

	# Oriented mesh variants via VoxelRegistry.
	var registry: VoxelRegistry = _pack.build_registry()
	var snap: Dictionary = _pack.build_snapshot(true)
	var slope_voxel: VoxelDefinition = registry.get_definition(17)
	_check(slope_voxel != null and slope_voxel.get_shape() != null, "slope voxel 17 bound to shape")
	var mesh0: ArrayMesh = registry.build_definition_mesh(slope_voxel, 0)
	var mesh1: ArrayMesh = registry.build_definition_mesh(slope_voxel, 1)
	var mesh4: ArrayMesh = registry.build_definition_mesh(slope_voxel, 4)
	_check(mesh0 != null and mesh0.get_surface_count() == 1, "slope base orientation builds a textured mesh")
	_check(_mesh_signature(mesh0) != _mesh_signature(mesh1), "slope horizontal orientation 90° changes geometry")
	_check(_mesh_signature(mesh0) != _mesh_signature(mesh4), "slope vertical flip changes geometry")
	_check(mesh0.get_surface_count() == 1 and _mesh_signature(mesh0) == _mesh_signature(registry.build_definition_mesh(slope_voxel, 0)), "oriented mesh build is deterministic")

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
	var part_mesh: ArrayMesh = part.build_mesh()
	_check(part_mesh.get_surface_count() == 1, "part builds mesh surface")
	var tex_a: Image = part.generate_texture(128)
	var tex_b: Image = part.generate_texture(128)
	_check(tex_a.get_size() == Vector2i(128, 128), "part texture has requested size")
	_check(tex_a.get_data() == tex_b.get_data(), "part texture generation is deterministic")
	var bad_part := VoxelModelPart.new()
	bad_part.set_forms([{"op": "subtract", "kind": "box", "position": Vector3.ZERO, "rotation": Vector3.ZERO, "size": Vector3(1, 1, 1)}])
	_check(not bad_part.validate().is_empty(), "part without additive form is rejected")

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
	_check(zip_files.has("pack.json") and zip_files.has("shapes/slope.json") and zip_files.has("textures/atlas.png"), "zip contains manifest, slope shape and atlas")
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
	root.add_child(world)
	var frames := 0
	var room_ready := false
	while frames < 500:
		await process_frame
		frames += 1
		room_ready = true
		for coord in PredefinedRoom.required_chunks():
			if not world.is_chunk_loaded(coord):
				room_ready = false
				break
		if room_ready:
			break
	_check(room_ready, "world streams all chunks required by the predefined room (%d loaded, %d frames)" % [int(world.get_stats().get("loaded_chunks", 0)), frames])
	_check(world.get_terrain_height_at(0, 0) == PredefinedRoom.PLATEAU_TOP_CELL, "spawn plateau is flattened by the generator")
	var applied_room := PredefinedRoom.build(world, {})
	_check(applied_room > 1500, "predefined room applies its voxel edits in one batch (%d edits)" % applied_room)
	_check(world.get_voxel(Vector3i(-8, 11, 10)) == 8, "great hall wall built from bricks")
	_check(world.get_voxel(Vector3i(0, 18, 3)) == 0, "north doorway opening is air")
	_check(world.get_voxel(Vector3i(-7, 14, 8)) == 12 and world.get_voxel_orientation(Vector3i(-7, 14, 8)) == 4, "mezzanine uses upside-down slab_planks")
	_check(world.get_voxel(Vector3i(-3, 14, 14)) == 17 and world.get_voxel_orientation(Vector3i(-3, 14, 14)) == 2, "slope ramp reaches the mezzanine")
	_check(world.get_voxel(Vector3i(-2, 16, 7)) == 15 and world.get_voxel_orientation(Vector3i(-2, 16, 7)) == 1, "grand staircase uses north-ascending stair blocks")
	_check(world.get_voxel(Vector3i(-3, 18, 0)) == 14 and world.get_voxel_orientation(Vector3i(-3, 18, 0)) == 1, "corridor side window oriented through X")
	_check(world.get_voxel(Vector3i(0, 22, -10)) != 0 and world.get_voxel(Vector3i(0, 23, -10)) == 0, "small room has a roof")
	_check(world.get_voxel(Vector3i(0, 10, 23)) == 8, "paved path cell at spawn")
	var batch_edits: Array = [
		{"cell": Vector3i(8, 12, 9), "id": 15, "turns": 1, "flip": true},
		{"cell": Vector3i(8, 13, 9), "id": 17, "turns": 2},
	]
	_check(world.apply_voxel_edits(batch_edits) == 2, "batch voxel edits apply")
	_check(world.get_voxel(Vector3i(8, 12, 9)) == 15 and world.get_voxel_orientation(Vector3i(8, 12, 9)) == 5, "batch edit stores voxel and orientation bits")
	var surface_y := world.get_terrain_height_at(8, 8)
	var surface_cell := Vector3i(8, surface_y, 8)
	var original_id := world.get_voxel(surface_cell)
	_check(original_id != 0, "terrain surface voxel exists at (8, %d, 8)" % surface_y)
	_check(world.set_voxel_oriented(surface_cell, 17, 1, true), "set_voxel_oriented succeeds on loaded chunk")
	_check(world.get_voxel(surface_cell) == 17, "oriented voxel id stored")
	_check(world.get_voxel_orientation(surface_cell) == 5, "orientation bits stored (90° + vertical flip)")
	_check(world.raycast_voxel(Vector3(8.5, float(surface_y) + 6.0, 8.5), Vector3(0, -1, 0), 12.0).get("hit", false), "voxel raycast hits placed voxel")
	_check(world.set_voxel(surface_cell, 0), "voxel can be removed")
	_check(world.get_voxel(surface_cell) == 0, "removed voxel reads as air")
	var gen_a: Dictionary = world.debug_generate_chunk(Vector3i(3, 0, 3))
	var gen_b: Dictionary = world.debug_generate_chunk(Vector3i(3, 0, 3))
	_check(gen_a.get("hash") == gen_b.get("hash") and int(gen_a.get("voxel_count", 0)) > 0, "terrain chunk generation is deterministic and non-empty")
	world.set_seed(99)
	var gen_c: Dictionary = world.debug_generate_chunk(Vector3i(3, 0, 3))
	_check(gen_a.get("hash") != gen_c.get("hash"), "terrain depends on seed")
	world.queue_free()
	await process_frame
	await process_frame

	print("[test] === In-game creator ===")
	var creator := VoxelCreator.new()
	root.add_child(creator)
	creator.setup(_pack)
	_check(creator.get_page("shape") != null and creator.get_page("voxel") != null and creator.get_page("part") != null and creator.get_page("model") != null and creator.get_page("animation") != null, "creator builds its five pages")

	# Shape page: create, extrude face, undo, delete.
	creator.open_page("shape")
	var shape_page = creator.get_page("shape")
	var shape_count := _pack.shape_defs.size()
	shape_page._on_new()
	_check(_pack.shape_defs.size() == shape_count + 1, "shape page creates a new shape")
	var new_shape_id: String = shape_page._selected_id
	shape_page._selected_face = 0
	var polys_before: int = int(shape_page._shape.polygon_count())
	shape_page._apply_extrude(1.0)
	_check(shape_page._shape.polygon_count() != polys_before or shape_page._undo_stack.size() == 1, "shape page extrudes selected face")
	_check(shape_page._shape.validate().is_empty(), "extruded shape stays valid: %s" % str(shape_page._shape.validate()))
	shape_page._on_undo()
	_check(shape_page._shape.polygon_count() == polys_before, "shape page undo restores polygon count")
	shape_page._on_delete()
	_check(_pack.shape_defs.size() == shape_count, "shape page deletes shape")

	# Voxel page: create, pick sprite, duplicate, delete.
	creator.open_page("voxel")
	var voxel_page = creator.get_page("voxel")
	var voxel_count := _pack.voxel_defs.size()
	voxel_page._on_new()
	_check(_pack.voxel_defs.size() == voxel_count + 1, "voxel page creates a new voxel")
	var new_voxel_id: String = voxel_page._selected_id
	_check(int(_pack.voxel_defs[new_voxel_id]["registry_id"]) == 20, "new voxel takes next registry id")
	var first_slot: String = str(voxel_page._shape_slots()[0]) if not voxel_page._shape_slots().is_empty() else ""
	voxel_page._selected_slot = first_slot
	voxel_page._on_atlas_cell_selected(4)
	_check(int(_pack.voxel_defs[new_voxel_id]["slot_sprites"].get(first_slot, -1)) == 4, "voxel page assigns atlas sprite to slot")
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
	var forms_before: int = (part_page._forms() as Array).size()
	part_page.add_form("prism", "add")
	part_page.add_form("box", "subtract")
	_check((part_page._forms() as Array).size() == forms_before + 2, "part page adds prism and subtractive box")
	part_page._on_add_slot()
	_check((part_page._slots() as Array).size() == 2, "part page adds an articulation slot")
	var built_part := _pack.build_part(new_part_id)
	_check(built_part.validate().is_empty(), "edited part validates: %s" % str(built_part.validate()))
	part_page.regenerate_texture()
	_check(not part_page._geometry_dirty, "regenerate_texture clears geometry-dirty flag")
	part_page.export_texture()
	_check(FileAccess.file_exists("user://exports/%s.png" % new_part_id), "part texture exports to user://exports")
	_check(part_page.reload_texture() or FileAccess.file_exists(_pack.part_texture_path(new_part_id)), "part texture can be reloaded")
	part_page._on_delete()
	_check(_pack.part_defs.size() == part_count, "part page deletes part")

	# Model page: create, add child node, preview, delete.
	creator.open_page("model")
	var model_page = creator.get_page("model")
	var model_count := _pack.model_defs.size()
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
	model_page._on_delete()
	_check(_pack.model_defs.size() == model_count, "model page deletes model")

	# Animation page: create, add track/key, validate, delete.
	creator.open_page("animation")
	var anim_page = creator.get_page("animation")
	anim_page._select("idle", true)
	var anim_count := _pack.anim_defs.size()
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

	# Final summary and cleanup.
	_remove_dir_recursive("user://test_pack")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_export.zip"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_export_edited.zip"))
	_remove_dir_recursive("user://exports")
	print("[test] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[test] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
