extends SceneTree
## Pass-based world generator tests: generation context, ordered/extensible passes,
## native base terrain pass, caves/ores/replace passes, deterministic cross-chunk prefab
## scatter, VoxelWorld attachment (remote-source streaming) and the demo generator pipeline.

var _passed := 0
var _failed := 0


class GenerateAliasPass extends VoxelGenerationPass:
	func _init() -> void:
		pass_name = "alias_pass"

	func generate(context: VoxelGenerationContext) -> void:
		context.state["alias_seen"] = true
		context.set_voxel(1, 1, 1, 6)


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[gen] ok   ", label)
	else:
		_failed += 1
		print("[gen] FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _load_pack() -> VoxelContentPack:
	var pack := VoxelContentPack.new()
	pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	return pack


func _wait_until(predicate: Callable, timeout_ms: int = 15000) -> bool:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < timeout_ms:
		if bool(predicate.call()):
			return true
		await process_frame
	return bool(predicate.call())


func _edit_cell_map(edits: Array) -> Dictionary:
	var result: Dictionary = {}
	for variant in edits:
		if variant is Dictionary:
			var edit: Dictionary = variant
			result[edit["cell"]] = {"id": int(edit.get("id", 0)), "turns": int(edit.get("turns", 0)), "flip": bool(edit.get("flip", false))}
	return result


func _chunk_cells(packet: Dictionary, coord: Vector3i, size: int) -> Dictionary:
	var result: Dictionary = {}
	var ids: PackedInt32Array = packet.get("ids", PackedInt32Array())
	var orientations: PackedByteArray = packet.get("orientations", PackedByteArray())
	var origin := coord * size
	for lz in size:
		for ly in size:
			for lx in size:
				var index := lx + ly * size + lz * size * size
				if ids[index] == 0:
					continue
				var o := int(orientations[index]) & 7
				result[origin + Vector3i(lx, ly, lz)] = {"id": ids[index], "turns": o & 3, "flip": (o & 4) != 0}
	return result


func _run() -> void:
	var pack := _load_pack()
	var snapshot: Dictionary = pack.build_snapshot(true)
	var registry: VoxelRegistry = snapshot["registry"]

	# ------------------------------------------------------------------
	# 1. Generation context: buffer helpers, deterministic hash and noise.
	# ------------------------------------------------------------------
	var ctx := VoxelGenerationContext.new(Vector3i(2, 0, -1), 8, 2026)
	_check(ctx.size == 8 and ctx.origin == Vector3i(16, 0, -8) and ctx.ids.size() == 512 and ctx.orientations.size() == 512, "generation context allocates ids/orientations for the chunk and knows its world origin")
	ctx.set_voxel(3, 4, 5, 12, 2, true)
	_check(ctx.get_voxel(3, 4, 5) == 12 and ctx.get_orientation(3, 4, 5) == 6, "context packs orientation as turns + vertical flip (2 | flip 4 = 6)")
	ctx.set_voxel(9, 0, 0, 7)
	ctx.set_voxel(-1, 0, 0, 7)
	_check(ctx.get_voxel(99, 0, 0) == 0 and ctx.get_voxel(9, 0, 0) == 0 and ctx.get_voxel(-1, 0, 0) == 0, "out-of-chunk cell access is safely ignored")
	ctx.set_voxel(3, 4, 5, 0)
	_check(ctx.get_orientation(3, 4, 5) == 0, "clearing a cell resets its orientation")
	_check(ctx.set_world_voxel(17, 2, -7, 8, 1, false), "set_world_voxel maps world cells into the chunk")
	_check(ctx.get_world_voxel(17, 2, -7) == 8 and ctx.get_voxel(1, 2, 1) == 8, "world/local cell mapping agrees")
	_check(not ctx.set_world_voxel(0, 0, 0, 9), "set_world_voxel ignores cells outside this chunk")
	var filled := ctx.fill_box(Vector3i(-4, 0, 0), Vector3i(1, 1, 1), 3)
	_check(filled == 8 and ctx.get_voxel(0, 0, 0) == 3 and ctx.get_voxel(1, 1, 1) == 3 and ctx.get_voxel(2, 0, 0) == 0, "fill_box clamps to the chunk and writes the requested local box")
	_check(ctx.voxel_count() == 9 and ctx.count_id(3) == 8 and ctx.column_top(0, 0) == 1, "voxel_count/count_id/column_top inspect the working buffer")
	_check(ctx.unit2(4, -7, 11) >= 0.0 and ctx.unit2(4, -7, 11) <= 1.0 and ctx.unit2(4, -7, 11) == ctx.unit2(4, -7, 11), "unit2 hash is uniform and deterministic")
	_check(ctx.unit3(4, 5, -7, 11) >= 0.0 and ctx.unit3(4, 5, -7, 11) <= 1.0 and ctx.unit3(4, 5, -7, 11) != ctx.unit2(4, -7, 11), "unit3 hash is deterministic and distinct from 2D hashing")
	var n1 := ctx.value_noise2(10.5, -3.25, 0.1, 5)
	var ctx2 := VoxelGenerationContext.new(Vector3i(9, 3, 4), 8, 2026)
	var n2 := ctx2.value_noise2(10.5, -3.25, 0.1, 5)
	_check(n1 == n2 and n1 >= 0.0 and n1 <= 1.0 and n1 != ctx.value_noise2(10.5, -3.25, 0.1, 6), "value noise is identical across chunks for a seed+salt and varies with salt")
	var f3 := ctx.fbm3(1.25, 4.5, -9.5, 0.1, 7, 3, 0.5)
	_check(f3 == ctx2.fbm3(1.25, 4.5, -9.5, 0.1, 7, 3, 0.5) and f3 >= 0.0 and f3 <= 1.0001, "3D fbm noise is deterministic across chunks and bounded")

	# ------------------------------------------------------------------
	# 2. Generator pass pipeline: ordering, API, callables and alias.
	# ------------------------------------------------------------------
	var generator := VoxelGenerator.new()
	generator.chunk_size = 8
	generator.seed = 99
	var order: Array = []
	generator.add_callable("first", func(c: VoxelGenerationContext):
		order.append("first")
		c.fill_box(Vector3i.ZERO, Vector3i(7, 7, 7), 1)
	)
	generator.add_callable("second", func(c: VoxelGenerationContext):
		order.append("second:%d" % c.get_voxel(0, 0, 0))
		c.set_voxel(0, 0, 0, 2, 3, true)
	)
	_check(generator.count_passes() == 2 and generator.get_pass_names() == ["first", "second"], "generator stores passes in order and exposes their names")
	var packet_a := generator.generate_chunk(Vector3i.ZERO)
	var packet_b := generator.generate_chunk(Vector3i.ZERO)
	_check(order == ["first", "second:1", "first", "second:1"], "passes run in insertion order and later passes read earlier output")
	_check(packet_a.ids[0] == 2 and int(packet_a.orientations[0]) == 7 and packet_a.voxel_count == 512, "pass edits land in the packet ids/orientations")
	_check(str(packet_a.hash) == str(packet_b.hash) and packet_a.pass_count == 2 and (packet_a.pass_timings as Array).size() == 2 and generator.generated_chunks == 0, "standalone generate_chunk is deterministic and reports per-pass timings")
	_check(generator.last_stats.pass_timings[0].name == "first" and generator.total_generation_ms >= 0.0, "last_stats records pass timings for debugging")
	var callable_third := VoxelCallablePass.new("third", func(c: VoxelGenerationContext): c.set_voxel(2, 0, 0, 6))
	generator.add_pass(callable_third, 1)
	_check(generator.get_pass_names() == ["first", "third", "second"] and generator.get_pass("third") == callable_third and generator.has_pass("second"), "add_pass inserts at an index; get_pass/has_pass find passes")
	_check(generator.move_pass(1, 2) and generator.get_pass_names() == ["first", "second", "third"], "move_pass reorders passes")
	var packet_c := generator.generate_chunk(Vector3i.ZERO)
	_check(packet_c.ids[2] == 6, "moved pass runs at its new position")
	_check(generator.set_pass_enabled("second", false) and generator.generate_chunk(Vector3i.ZERO).ids[0] == 1, "disabled passes are skipped")
	generator.set_pass_enabled("second", true)
	_check(generator.remove_pass("third") and generator.get_pass_names() == ["first", "second"] and not generator.remove_pass("missing"), "remove_pass accepts a name and reports missing passes")
	_check(generator.remove_pass(generator.get_pass("first")) and generator.get_pass_names() == ["second"], "remove_pass accepts a pass instance")
	generator.add_pass(GenerateAliasPass.new())
	generator.prefer_generate_alias = true
	var alias_packet := generator.generate_chunk(Vector3i.ZERO)
	_check(alias_packet.ids[1 + 1 * 8 + 1 * 64] == 6, "prefer_generate_alias invokes generate(context) implementations")
	generator.prefer_generate_alias = false
	generator.clear_passes()
	var empty_packet := generator.generate_chunk(Vector3i.ZERO)
	_check(generator.count_passes() == 0 and empty_packet.voxel_count == 0 and empty_packet.pass_count == 0, "clear_passes leaves a valid empty generator")

	# ------------------------------------------------------------------
	# 3. Native BaseTerrainPass reuses VoxelWorld terrain profile.
	# ------------------------------------------------------------------
	var world := VoxelWorld.new()
	world.set_seed(2026)
	world.set_chunk_size(16)
	world.set_registry(registry)
	var base_generator := VoxelGenerator.new()
	base_generator.add_pass(VoxelBaseTerrainPass.new())
	base_generator.attach(world)
	var base_packet := base_generator.generate_chunk(Vector3i(0, 0, 0))
	var native_packet: Dictionary = world.generate_chunk_volume(Vector3i(0, 0, 0))
	var debug_info: Dictionary = world.debug_generate_chunk(Vector3i(0, 0, 0))
	_check(base_packet.ids == native_packet.ids and base_packet.orientations == native_packet.orientations and int(base_packet.voxel_count) == int(native_packet.voxel_count), "BaseTerrainPass produces exactly the native C++ terrain volume (ids, orientations, voxel count)")
	_check(str(native_packet.hash) == str(debug_info.hash) and int(native_packet.voxel_count) == int(debug_info.voxel_count) and base_packet.ids.size() == 4096 and str(base_packet.hash).length() == 64, "generate_chunk_volume matches debug_generate_chunk native hash and voxel count; generator packets carry their own deterministic SHA-256")
	_check(base_generator.is_attached() and world.get_remote_source() and world.get_stats().remote_source, "attach switches the world to remote-source generation")
	base_generator.detach()
	_check(not base_generator.is_attached(), "detach releases the generator from the world")

	# ------------------------------------------------------------------
	# 4. Caves, ore veins and replace passes.
	# ------------------------------------------------------------------
	var solid_gen := VoxelGenerator.new()
	solid_gen.chunk_size = 16
	solid_gen.seed = 77
	solid_gen.add_pass(VoxelEmptyChunkPass.new())
	solid_gen.add_callable("fill", func(c: VoxelGenerationContext): c.fill_box(Vector3i(0, 0, 0), Vector3i(15, 15, 15), 1))
	var caves := VoxelCavesPass.new()
	caves.threshold = 0.48
	caves.frequency = 0.12
	caves.min_y = 0
	caves.max_y = 31
	caves.surface_margin = 4
	caves.octaves = 2
	solid_gen.add_pass(caves)
	var carved_a := solid_gen.generate_chunk(Vector3i.ZERO)
	var carved_b := solid_gen.generate_chunk(Vector3i.ZERO)
	var carved := 0
	var top_kept := true
	for lz in 16:
		for lx in 16:
			for ly in 16:
				var v := carried_id(carved_a, lx, ly, lz)
				if v == 0:
					carved += 1
				if ly >= 12 and v != 1:
					top_kept = false
	_check(carved > 20 and carved_a.ids == carved_b.ids and str(carved_a.hash) == str(carved_b.hash), "CavesPass carves deterministic underground caves (%d carved cells)" % carved)
	_check(top_kept, "CavesPass preserves the top surface_margin layers so terrain stays solid")

	var ore_gen := VoxelGenerator.new()
	ore_gen.chunk_size = 16
	ore_gen.seed = 77
	ore_gen.add_pass(VoxelEmptyChunkPass.new())
	ore_gen.add_callable("fill", func(c: VoxelGenerationContext): c.fill_box(Vector3i(0, 0, 0), Vector3i(15, 15, 15), 1))
	var ores := VoxelOreVeinsPass.new()
	ores.threshold = 0.55
	ores.frequency = 0.22
	ores.min_y = 0
	ores.max_y = 31
	ores.with_id = 10
	ores.replace_ids = [1]
	ore_gen.add_pass(ores)
	var ore_packet := ore_gen.generate_chunk(Vector3i.ZERO)
	var ore_count := 0
	var ore_only_in_stone := true
	for v in ore_packet.ids:
		if v == 10:
			ore_count += 1
		elif v != 1:
			ore_only_in_stone = false
	_check(ore_count > 10 and ore_only_in_stone, "OreVeinsPass replaces host stone with deterministic ore veins (%d ore cells)" % ore_count)

	var replace_gen := VoxelGenerator.new()
	replace_gen.chunk_size = 16
	replace_gen.seed = 77
	replace_gen.add_pass(VoxelEmptyChunkPass.new())
	replace_gen.add_callable("fill", func(c: VoxelGenerationContext):
		c.fill_box(Vector3i(0, 0, 0), Vector3i(15, 2, 15), 3)
		c.fill_box(Vector3i(0, 3, 0), Vector3i(15, 5, 15), 1)
	)
	var replace := VoxelReplacePass.new()
	replace.from_ids = [3]
	replace.to_id = 6
	replace.min_y = 0
	replace.max_y = 2
	replace.chance = 0.5
	replace.seed_salt = 12
	replace_gen.add_pass(replace)
	var rep_a := replace_gen.generate_chunk(Vector3i.ZERO)
	var rep_b := replace_gen.generate_chunk(Vector3i.ZERO)
	var sand := 0
	var grass := 0
	for v in rep_a.ids:
		if v == 6:
			sand += 1
		elif v == 3:
			grass += 1
	_check(sand > 50 and grass > 50 and sand + grass == 16 * 3 * 16, "ReplacePass swaps a deterministic fraction of matching ids (%d sand / %d grass)" % [sand, grass])
	_check(rep_a.ids == rep_b.ids and rep_a.get("voxel_count", 0) == rep_b.get("voxel_count", 0), "ReplacePass is deterministic")
	replace.chance = 1.0
	var rep_all := replace_gen.generate_chunk(Vector3i.ZERO)
	var all_replaced := true
	for v in rep_all.ids:
		if v == 3:
			all_replaced = false
	_check(all_replaced, "ReplacePass with chance 1 replaces every matching voxel")

	# ------------------------------------------------------------------
	# 5. Prefab scattering is seamless across chunk borders.
	# ------------------------------------------------------------------
	var temp_dir := "user://test_generator_prefabs"
	DirAccess.make_dir_recursive_absolute(temp_dir)
	var prefab_blocks := [
		{"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false},
		{"pos": [1, 1, 1], "id": 8, "turns": 1, "flip": false},
		{"pos": [-2, 2, 1], "id": 11, "turns": 2, "flip": true},
		{"pos": [5, 0, -1], "id": 12, "turns": 0, "flip": false},
	]
	var saved_prefab := PrefabStore.save_prefab("borne_test", prefab_blocks, [{"id": 1, "tag": "spawn", "text": "test", "position": [0.5, 1.0, 0.5]}], temp_dir)
	_check(bool(saved_prefab.get("ok", false)), "test prefab saved as data-only JSON")
	var scatter_gen := VoxelGenerator.new()
	scatter_gen.chunk_size = 16
	scatter_gen.seed = 5
	scatter_gen.add_pass(VoxelEmptyChunkPass.new())
	var scatter := VoxelPrefabScatterPass.new()
	scatter.prefab_id = "borne_test"
	scatter.prefab_dir = temp_dir
	scatter.region_min = Vector2i(16, 16)
	scatter.region_max = Vector2i(16, 16)
	scatter.spacing = 16
	scatter.chance = 1.0
	scatter.fixed_y = 10
	scatter.base_turns = 1
	scatter.random_turns = false
	scatter_gen.add_pass(scatter)
	_check(scatter._compute_reach({"blocks": prefab_blocks}) >= 6, "PrefabScatterPass computes the rotated horizontal reach of the prefab")
	var gathered: Dictionary = {}
	for scatter_coord in [Vector3i(1, 0, 1), Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, 0)]:
		gathered.merge(_chunk_cells(scatter_gen.generate_chunk(scatter_coord), scatter_coord, 16), true)
	var loaded_prefab: Dictionary = PrefabRuntime.load_prefab("borne_test", temp_dir).get("data", {})
	var expected: Dictionary = _edit_cell_map(PrefabRuntime.build_prefab(loaded_prefab, Vector3i(16, 10, 16), 1).edits)
	_check(expected.size() == 4 and gathered.size() == expected.size() and gathered == expected, "scattered prefab blocks are generated identically across chunk borders (rotated, ids/turns/flip preserved)")
	_check(gathered.has(Vector3i(16, 10, 16)) and gathered.has(Vector3i(17, 11, 15)) and gathered.has(Vector3i(17, 12, 18)) and gathered.has(Vector3i(15, 10, 11)), "prefab blocks land on both sides of the chunk border at the expected world cells (chunks x=0/1, z=0/1)")
	scatter.chance = 0.0
	var skipped := scatter_gen.generate_chunk(Vector3i(1, 0, 1))
	_check(int(skipped.get("voxel_count", 0)) == 0, "scatter chance 0 places nothing")
	scatter.chance = 1.0
	scatter.region_min = Vector2i(40, -8)
	scatter.region_max = Vector2i(40, -8)
	scatter.spacing = 16
	var outside := scatter_gen.generate_chunk(Vector3i(1, 0, 1))
	_check(int(outside.get("voxel_count", 0)) == 0, "prefab anchors outside the scatter region are ignored")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_dir.path_join("borne_test.json")))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_dir))

	# ------------------------------------------------------------------
	# 6. Attached generator feeds VoxelWorld remote-source streaming.
	# ------------------------------------------------------------------
	var stream_world := VoxelWorld.new()
	stream_world.set_seed(2026)
	stream_world.set_chunk_size(8)
	stream_world.set_view_distance(0)
	stream_world.set_vertical_radius(0)
	stream_world.set_worker_threads(1)
	stream_world.set_stream_center(Vector3(4.5, 4.5, 4.5))
	stream_world.set_registry(registry)
	var stream_gen := VoxelGenerator.new()
	stream_gen.add_pass(VoxelBaseTerrainPass.new())
	stream_gen.add_callable("marker", func(c: VoxelGenerationContext): c.set_voxel(2, 2, 2, 8, 1, true))
	stream_gen.attach(stream_world)
	root.add_child(stream_world)
	var stream_loaded := await _wait_until(func(): return stream_world.is_chunk_loaded(Vector3i(0, 0, 0)), 8000)
	_check(stream_loaded and stream_world.get_stats().loaded_chunks == 1, "attached generator supplies the requested stream chunk synchronously")
	_check(stream_world.get_voxel(Vector3i(2, 2, 2)) == 8 and stream_world.get_voxel_orientation(Vector3i(2, 2, 2)) == 5 and stream_gen.generated_chunks == 1, "pass output is visible in the live world volume (orientation turns=1+flip)")
	var exported: Dictionary = stream_world.export_chunk_volume(Vector3i(0, 0, 0))
	var regenerated := stream_gen.generate_chunk(Vector3i(0, 0, 0))
	_check(exported.ids == regenerated.ids and exported.orientations == regenerated.orientations and stream_world.get_stats().remote_source and int(stream_world.get_stats().requested_chunks) == 0, "streamed chunk volume matches standalone generator output and is tracked as remote-source")
	_check(stream_world.set_voxel_oriented(Vector3i(2, 2, 2), 9, 0, false) and stream_world.get_voxel(Vector3i(2, 2, 2)) == 9, "normal world edits still work on generator-supplied chunks")
	stream_gen.detach()
	stream_world.queue_free()
	await process_frame
	await process_frame

	# ------------------------------------------------------------------
	# 7. MiniVoxelWorldGenerator pipeline (base + caves + ores + rubble/waystone prefabs).
	# ------------------------------------------------------------------
	var demo := MiniVoxelWorldGenerator.new()
	_check(demo.get_pass_names() == ["base_terrain", "caves", "ore_veins", "prefab_scatter"], "demo world generator registers its passes in pipeline order")
	var demo_world := VoxelWorld.new()
	demo_world.set_seed(2026)
	demo_world.set_chunk_size(16)
	demo_world.set_registry(registry)
	demo.attach(demo_world)
	var demo_packet := demo.generate_chunk(Vector3i(2, 0, 1))
	var demo_packet2 := demo.generate_chunk(Vector3i(2, 0, 1))
	var demo_native: Dictionary = demo_world.generate_chunk_volume(Vector3i(2, 0, 1))
	_check(str(demo_packet.hash) == str(demo_packet2.hash) and demo_packet.pass_count == 4 and int(demo_packet.voxel_count) > 0, "demo pipeline generation is deterministic and reports 4 executed passes")
	_check(str(demo_packet.hash) != str(demo_native.hash), "demo passes add content on top of the native base terrain (caves/ores/ruins change the chunk)")
	demo.detach()

	print("[gen] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[gen] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)


func carried_id(packet: Dictionary, lx: int, ly: int, lz: int) -> int:
	var ids: PackedInt32Array = packet.get("ids", PackedInt32Array())
	return ids[lx + ly * 16 + lz * 16 * 16]
