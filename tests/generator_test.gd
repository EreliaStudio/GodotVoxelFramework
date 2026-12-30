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
	# 5b. Generic prefab buffer: prefabs larger than a chunk, spill/eviction, placement pass.
	# ------------------------------------------------------------------
	var buffer_prefab := {
		"blocks": [
			{"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false},
			{"pos": [7, 1, 7], "id": 8, "turns": 1, "flip": false},
			{"pos": [8, 2, 8], "id": 9, "turns": 2, "flip": true},
			{"pos": [-1, 3, 0], "id": 10, "turns": 3, "flip": false},
			{"pos": [15, 0, 7], "id": 11, "turns": 0, "flip": true},
		],
	}
	var expected_buffer := _edit_cell_map(PrefabRuntime.build_prefab(buffer_prefab, Vector3i.ZERO, 0).edits)
	var buffer := VoxelPrefabBuffer.new()
	buffer.chunk_size = 8
	var buffer_key := buffer.place(buffer_prefab, Vector3i.ZERO, 0, {"key": "multi"})
	var buffer_stats := buffer.stats()
	_check(buffer_key == "multi" and int(buffer_stats.multi_chunk_placements) == 1 and int(buffer_stats.spilled_placements) == 0 and int(buffer_stats.overflow_chunks) >= 3, "prefab buffer splits a prefab larger than a chunk into per-chunk buckets (overflow chunks tracked)")
	var buffer_chunks := [Vector3i(0, 0, 0), Vector3i(1, 0, 1), Vector3i(-1, 0, 0), Vector3i(1, 0, 0)]
	var buffer_gathered: Dictionary = {}
	for coord_variant in buffer_chunks:
		var bcoord: Vector3i = coord_variant
		var bctx := VoxelGenerationContext.new(bcoord, 8, 1)
		buffer.apply_chunk(bctx, buffer_key, bcoord)
		buffer_gathered.merge(_chunk_cells({"ids": bctx.ids, "orientations": bctx.orientations}, bcoord, 8), true)
	_check(buffer_gathered == expected_buffer and buffer_gathered.size() == 5, "prefab buffer buckets across four chunks reassemble the exact prefab built by PrefabRuntime")
	var hits_before := int(buffer.stats().bucket_hits)
	var bctx_hit := VoxelGenerationContext.new(Vector3i(0, 0, 0), 8, 1)
	var hit_applied := buffer.apply_chunk(bctx_hit, buffer_key, Vector3i(0, 0, 0))
	_check(hit_applied == 2 and int(buffer.stats().bucket_hits) == hits_before + 1, "prefab buffer serves an already built chunk bucket from cache")
	var skip_buf := VoxelPrefabBuffer.new()
	skip_buf.chunk_size = 8
	var skip_key := skip_buf.place({"blocks": [
		{"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false},
		{"pos": [1, 0, 0], "id": 8, "turns": 0, "flip": false},
	]}, Vector3i.ZERO, 0, {"key": "skip"})
	var skip_ctx := VoxelGenerationContext.new(Vector3i.ZERO, 8, 1)
	skip_ctx.set_voxel(0, 0, 0, 12)
	skip_buf.apply_chunk(skip_ctx, skip_key, Vector3i.ZERO, {"skip_existing": true})
	_check(skip_ctx.get_voxel(0, 0, 0) == 12 and skip_ctx.get_voxel(1, 0, 0) == 8, "prefab buffer skip_existing preserves cells already present in the chunk")
	var spilled_buf := VoxelPrefabBuffer.new()
	spilled_buf.chunk_size = 8
	spilled_buf.spill_chunk_threshold = 1
	spilled_buf.max_cached_buckets = 2
	var spilled_key := spilled_buf.place(buffer_prefab, Vector3i.ZERO, 0, {"key": "big"})
	var spilled_initial := spilled_buf.stats()
	_check(int(spilled_initial.spilled_placements) == 1 and int(spilled_initial.cached_buckets) == 0, "prefab buffer marks a too-large/multi-chunk prefab as spilled instead of prebuilding all buckets")
	var spilled_gathered: Dictionary = {}
	for coord_variant in buffer_chunks:
		var scoord: Vector3i = coord_variant
		var sctx := VoxelGenerationContext.new(scoord, 8, 1)
		spilled_buf.apply_chunk(sctx, spilled_key, scoord)
		spilled_gathered.merge(_chunk_cells({"ids": sctx.ids, "orientations": sctx.orientations}, scoord, 8), true)
	var spilled_after := spilled_buf.stats()
	_check(spilled_gathered == expected_buffer and int(spilled_after.lazy_bucket_builds) >= 4 and int(spilled_after.cache_evictions) >= 2 and int(spilled_after.cached_buckets) <= 2, "spilled prefab buckets are built lazily, bounded by the bucket cache and still deterministic (%d lazy builds, %d evictions)" % [int(spilled_after.lazy_bucket_builds), int(spilled_after.cache_evictions)])
	var builds_before := int(spilled_after.lazy_bucket_builds)
	var evicted_ctx := VoxelGenerationContext.new(Vector3i(0, 0, 0), 8, 1)
	spilled_buf.apply_chunk(evicted_ctx, spilled_key, Vector3i(0, 0, 0))
	_check(int(spilled_buf.stats().lazy_bucket_builds) == builds_before + 1 and evicted_ctx.get_voxel(0, 0, 0) == 7 and evicted_ctx.get_voxel(7, 1, 7) == 8, "evicted large-prefab buckets are recomputed on demand without losing blocks")
	var eviction_buf := VoxelPrefabBuffer.new()
	eviction_buf.chunk_size = 8
	eviction_buf.max_placements = 1
	eviction_buf.place({"blocks": [{"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false}]}, Vector3i.ZERO, 0, {"key": "one"})
	eviction_buf.place({"blocks": [{"pos": [0, 0, 0], "id": 8, "turns": 0, "flip": false}]}, Vector3i.ZERO, 0, {"key": "two"})
	_check(not eviction_buf.has_placement("one") and eviction_buf.has_placement("two") and int(eviction_buf.stats().placement_evictions) == 1, "prefab buffer bounds resident placements (oldest placement evicted)")
	var placement_prefab := {"blocks": [
		{"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false},
		{"pos": [8, 1, 0], "id": 8, "turns": 1, "flip": true},
	]}
	var placement_pass := VoxelPrefabPlacementPass.new()
	placement_pass.placements = [{"prefab_data": placement_prefab, "origin": Vector3i.ZERO, "turns": 0}]
	var placement_gen := VoxelGenerator.new()
	placement_gen.chunk_size = 8
	placement_gen.add_pass(VoxelEmptyChunkPass.new())
	placement_gen.add_pass(placement_pass)
	var placement_gathered: Dictionary = {}
	for coord_variant in [Vector3i(0, 0, 0), Vector3i(1, 0, 0)]:
		var pcoord: Vector3i = coord_variant
		placement_gathered.merge(_chunk_cells(placement_gen.generate_chunk(pcoord), pcoord, 8), true)
	var placement_expected := _edit_cell_map(PrefabRuntime.build_prefab(placement_prefab, Vector3i.ZERO, 0).edits)
	var placement_stats := placement_gen.prefab_buffer.stats()
	_check(placement_gathered == placement_expected and int(placement_stats.placements) == 1 and int(placement_stats.multi_chunk_placements) == 1, "VoxelPrefabPlacementPass writes explicit prefabs across chunks through the shared buffer (registered once)")

	# ------------------------------------------------------------------
	# 5c. Generic noise/Perlin height pass + height-at integration.
	# ------------------------------------------------------------------
	var noise_pass := VoxelNoiseTerrainPass.new()
	noise_pass.noise_type = FastNoiseLite.TYPE_PERLIN
	noise_pass.seed_salt = 5
	noise_pass.frequency = 0.05
	noise_pass.base_height = 9.0
	noise_pass.amplitude = 4.0
	noise_pass.min_height = 3
	noise_pass.max_height = 14
	noise_pass.surface_id = 3
	noise_pass.subsurface_id = 2
	noise_pass.fill_id = 1
	noise_pass.subsurface_depth = 2
	noise_pass.flat_regions = [{"min_x": -4, "max_x": 4, "min_z": -4, "max_z": 4, "top": 6, "blend": 4}]
	var noise_gen := VoxelGenerator.new()
	noise_gen.chunk_size = 16
	noise_gen.seed = 42
	noise_gen.add_pass(noise_pass)
	var noise_a := noise_gen.generate_chunk(Vector3i.ZERO)
	var noise_b := noise_gen.generate_chunk(Vector3i.ZERO)
	_check(noise_a.ids == noise_b.ids and str(noise_a.hash) == str(noise_b.hash) and noise_pass.provides_height and noise_pass.noise_type == FastNoiseLite.TYPE_PERLIN, "Perlin terrain pass is deterministic and exposes itself as a height provider")
	var flat_ok := true
	for z in range(0, 5):
		for x in range(0, 5):
			if carried_id(noise_a, x, 6, z) != 3 or carried_id(noise_a, x, 7, z) != 0 or carried_id(noise_a, x, 5, z) != 2 or carried_id(noise_a, x, 4, z) != 2 or carried_id(noise_a, x, 3, z) != 1:
				flat_ok = false
	_check(flat_ok, "Perlin terrain pass fills surface/subsurface/fill layers and flattens configured regions to the exact top")
	var heights_ok := true
	var height_values: Dictionary = {}
	for z in [1, 7, 13]:
		for x in [1, 6, 11, 15]:
			var h := noise_gen.sample_height(x, z)
			height_values[h] = true
			if carried_id(noise_a, x, h, z) == 0 or carried_id(noise_a, x, h + 1, z) != 0:
				heights_ok = false
	_check(heights_ok and height_values.size() >= 2, "height provider matches the generated column surface and Perlin heights vary outside the flat region (%d distinct heights)" % height_values.size())
	var neighbor_chunk := noise_gen.generate_chunk(Vector3i(1, 0, 0))
	var seam_ok := true
	for z in [0, 5, 11, 15]:
		var h_seam := noise_gen.sample_height(16, z)
		if carried_id(neighbor_chunk, 0, h_seam, z) != 3 or carried_id(neighbor_chunk, 0, h_seam + 1, z) != 0:
			seam_ok = false
	_check(seam_ok, "adjacent chunks agree on the Perlin height field at the seam")
	var height_scatter := VoxelPrefabScatterPass.new()
	height_scatter.prefab_data = {"blocks": [{"pos": [0, 1, 0], "id": 7, "turns": 0, "flip": false}]}
	height_scatter.spacing = 16
	height_scatter.chance = 1.0
	height_scatter.region_min = Vector2i(0, 0)
	height_scatter.region_max = Vector2i(0, 0)
	height_scatter.fixed_y = -1
	height_scatter.random_turns = false
	height_scatter.seed_salt = 77
	var hs_gen := VoxelGenerator.new()
	hs_gen.chunk_size = 16
	hs_gen.seed = 42
	hs_gen.add_pass(noise_pass)
	hs_gen.add_pass(height_scatter)
	var hs_packet := hs_gen.generate_chunk(Vector3i.ZERO)
	_check(hs_gen.sample_height(0, 0) == 6 and carried_id(hs_packet, 0, 6, 0) == 3 and carried_id(hs_packet, 0, 7, 0) == 0 and carried_id(hs_packet, 0, 8, 0) == 7, "scatter pass places prefabs on the height provider surface through context.height_at (no world needed)")
	height_scatter.exclusion_regions = [{"min_x": 0, "max_x": 0, "min_z": 0, "max_z": 0}]
	hs_gen.clear_prefab_buffer()
	var hs_excluded := hs_gen.generate_chunk(Vector3i.ZERO)
	_check(carried_id(hs_excluded, 0, 8, 0) == 0, "scatter exclusion regions skip prefab anchors inside the configured zone")

	# ------------------------------------------------------------------
	# 5d. Column cache + data-only generation profiles.
	# ------------------------------------------------------------------
	var noise_col_stats := noise_gen.column_stats()
	_check(int(noise_col_stats.cached_columns) == 512 and int(noise_col_stats.column_cache_misses) == 512 and int(noise_col_stats.column_cache_hits) >= 256, "height pass computes each column once and reuses cached columns on repeated chunks %s" % str(noise_col_stats))
	var col_a := noise_gen.get_column(6, 7)
	var col_b := noise_gen.get_column(6, 7)
	_check(col_a == col_b and col_a.has_height and col_a.height == noise_gen.sample_height(6, 7) and int(col_a.data.get("surface_id", 0)) == 3, "cached column exposes height/layer data and returns the same instance per (x,z)")
	var small_col_gen := VoxelGenerator.new()
	small_col_gen.chunk_size = 16
	small_col_gen.seed = 42
	small_col_gen.add_pass(noise_pass)
	small_col_gen.column_cache_limit = 4
	var first_h := small_col_gen.sample_height(0, 2)
	for i in range(1, 6):
		small_col_gen.sample_height(i, 2)
	var first_h_again := small_col_gen.sample_height(0, 2)
	_check(first_h == first_h_again and int(small_col_gen.column_stats().cached_columns) <= 4 and int(small_col_gen.column_stats().column_cache_misses) >= 7, "column cache is bounded (FIFO eviction) and evicted columns recompute deterministically")

	var data_profile := VoxelGenerationData.new()
	var data_profile_ok := data_profile.load_dict({
		"format": 1,
		"id": "test_data",
		"name": "Test Data",
		"fields": {
			"height": {"type": "noise2d", "noise": "perlin", "frequency": 0.04, "octaves": 3, "gain": 0.5, "lacunarity": 2.0, "seed_salt": 5, "base": 9.0, "amplitude": 4.0},
			"temperature": {"type": "constant", "value": 0.8},
			"humidity": {"type": "constant", "value": 0.2},
		},
		"height_field": "height",
		"min_height": 3,
		"max_height": 14,
		"flat_regions": [{"min_x": -4, "max_x": 4, "min_z": -4, "max_z": 4, "top": 6, "blend": 4}],
		"rules": [
			{"id": "desert", "when": {"temperature": {"min": 0.55}, "humidity": {"max": 0.4}}, "surface": "sand", "subsurface": "sand", "fill": "stone", "subsurface_depth": 1},
			{"id": "meadow", "surface": "grass", "subsurface": "dirt", "fill": "stone", "subsurface_depth": 2},
		],
	})
	_check(data_profile_ok and data_profile.is_valid() and data_profile.select_rule({"temperature": 0.8, "humidity": 0.2, "height": 10}).get("id", "") == "desert" and data_profile.select_rule({"temperature": 0.2, "humidity": 0.8, "height": 10}).get("id", "") == "meadow", "VoxelGenerationData loads fields/rules and selects the first matching biome rule")
	var data_pass := VoxelDataTerrainPass.new("data_height")
	data_pass.data = data_profile.raw
	data_pass.pack = pack
	var data_gen := VoxelGenerator.new()
	data_gen.chunk_size = 16
	data_gen.seed = 42
	data_gen.add_pass(data_pass)
	var data_a := data_gen.generate_chunk(Vector3i.ZERO)
	var data_b := data_gen.generate_chunk(Vector3i.ZERO)
	_check(data_a.ids == data_b.ids and str(data_a.hash) == str(data_b.hash), "data-only terrain pass generation is deterministic")
	var data_flat_ok := true
	for z in range(0, 5):
		for x in range(0, 5):
			if carried_id(data_a, x, 6, z) != 6 or carried_id(data_a, x, 7, z) != 0 or carried_id(data_a, x, 5, z) != 6 or carried_id(data_a, x, 4, z) != 1:
				data_flat_ok = false
	_check(data_flat_ok, "data terrain pass resolves voxel names from rules, fills surface/subsurface/fill layers and flattens regions")
	var data_heights := {}
	var data_heights_ok := true
	for z in [1, 7, 13]:
		for x in [6, 11, 15]:
			var data_h := data_gen.sample_height(x, z)
			data_heights[data_h] = true
			if carried_id(data_a, x, data_h, z) == 0 or carried_id(data_a, x, data_h + 1, z) != 0:
				data_heights_ok = false
	_check(data_heights_ok and data_heights.size() >= 2, "data pass height samples match generated columns outside flat regions (%d distinct heights)" % data_heights.size())
	var data_col := data_gen.get_column(6, 7)
	_check(data_col.biome_id() == "desert" and data_col.surface_id() == 6 and data_col.fields.has("temperature") and data_col.fields.has("humidity") and data_col.fields.has("height") and int(data_col.data.get("fill_id", 0)) == 1, "cached column exposes sampled fields, selected biome/rule id and resolved layer ids")
	var mods_profile := VoxelGenerationData.load_file(ProjectSettings.globalize_path("res://mods/mini_minecraft/generation/mini_meadow.json"))
	_check(mods_profile.is_valid() and mods_profile.id == "mini_meadow" and mods_profile.fields.has("height") and mods_profile.rules.size() == 1, "generation data profiles load from data files in the server-only mods folder")
	var profile_file_path := "user://test_generation_profile.json"
	var profile_file := FileAccess.open(profile_file_path, FileAccess.WRITE)
	profile_file.store_string(JSON.stringify(data_profile.raw))
	profile_file.close()
	var loaded_profile := VoxelGenerationData.load_file(ProjectSettings.globalize_path(profile_file_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(profile_file_path))
	_check(loaded_profile.is_valid() and loaded_profile.id == "test_data" and loaded_profile.sample_fields(3, -2, 42) == data_profile.sample_fields(3, -2, 42), "generation data can be supplied as a reusable JSON file with deterministic field sampling")
	var invalid_profile := VoxelGenerationData.new()
	var invalid_profile_ok := invalid_profile.load_dict({"format": 1, "id": "broken", "name": "Broken", "fields": {}, "height_field": "missing", "rules": []})
	_check(not invalid_profile_ok and invalid_profile.errors.size() >= 2, "generation data validation reports missing fields/height_field/default rule")

	# ------------------------------------------------------------------
	# 5e. Scatter filters/variants + generated prefab markers.
	# ------------------------------------------------------------------
	var marker_a := {"id": 1, "tag": "poi", "text": "test", "position": [0.5, 1.0, 0.5]}
	var marker_b := {"id": 1, "tag": "poi", "text": "test", "position": [0.5, 1.0, 0.5]}
	var variant_a := {"blocks": [{"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false}], "markers": [marker_a]}
	var variant_b := {"blocks": [{"pos": [0, 0, 0], "id": 8, "turns": 0, "flip": false}], "markers": [marker_b]}
	var filter_gen := VoxelGenerator.new()
	filter_gen.chunk_size = 16
	filter_gen.seed = 42
	var filter_height := VoxelDataTerrainPass.new("height")
	filter_height.data = data_profile.raw
	filter_height.pack = pack
	filter_gen.add_pass(filter_height)
	var filter_scatter := VoxelPrefabScatterPass.new("scatter")
	filter_scatter.prefab_variants = [{"prefab_data": variant_a, "weight": 1.0}, {"prefab_data": variant_b, "weight": 3.0}]
	filter_scatter.spacing = 16
	filter_scatter.chance = 1.0
	filter_scatter.region_min = Vector2i(0, 0)
	filter_scatter.region_max = Vector2i(0, 0)
	filter_scatter.seed_salt = 91
	filter_scatter.biome_ids = ["desert"]
	filter_scatter.surface_ids = [6]
	filter_scatter.min_height = 6
	filter_scatter.max_height = 6
	filter_scatter.max_slope = 0.0
	filter_gen.add_pass(filter_scatter)
	var filter_a := filter_gen.generate_chunk(Vector3i.ZERO)
	var filter_b := filter_gen.generate_chunk(Vector3i.ZERO)
	var filter_cell := carried_id(filter_a, 0, 7, 0)
	_check((filter_cell == 7 or filter_cell == 8) and filter_a.ids == filter_b.ids, "weighted scatter variants choose deterministic prefabs and pass column filters (%d)" % filter_cell)
	var poi_markers := filter_gen.get_generated_markers("poi")
	_check(poi_markers.size() == 1 and (poi_markers[0].position as Vector3).distance_to(Vector3(0.5, 8.0, 0.5)) < 0.001 and str(poi_markers[0].get("placement_key", "")).begins_with("scatter:"), "prefab markers are registered once by the generator with world-space positions and placement keys")
	filter_scatter.biome_ids = ["meadow"]
	var filtered_biome := filter_gen.generate_chunk(Vector3i.ZERO)
	_check(carried_id(filtered_biome, 0, 7, 0) == 0, "scatter biome filter rejects anchors outside allowed biomes")
	filter_scatter.biome_ids = ["desert"]
	filter_scatter.surface_ids = [3]
	var filtered_surface := filter_gen.generate_chunk(Vector3i.ZERO)
	_check(carried_id(filtered_surface, 0, 7, 0) == 0, "scatter surface filter rejects anchors on disallowed surface voxels")
	filter_scatter.surface_ids = [6]
	filter_scatter.min_height = 7
	var filtered_height := filter_gen.generate_chunk(Vector3i.ZERO)
	_check(carried_id(filtered_height, 0, 7, 0) == 0, "scatter min/max height filters reject anchors outside the height range")
	filter_scatter.min_height = 6
	filter_scatter.max_slope = 0.0
	filter_scatter.jitter = 1
	filter_gen.clear_prefab_buffer()
	filter_gen.clear_generated_markers()
	filter_gen.generate_chunk(Vector3i.ZERO)
	var jitter_markers := filter_gen.get_generated_markers("poi")
	_check(jitter_markers.size() == 1 and absf((jitter_markers[0].position as Vector3).x - 0.5) <= 1.01 and absf((jitter_markers[0].position as Vector3).z - 0.5) <= 1.01, "deterministic scatter jitter offsets anchors within +/-jitter cells")
	filter_gen.clear_generated_markers()
	_check(filter_gen.get_generated_markers().is_empty(), "clear_generated_markers drops the server-side marker registry")

	# ------------------------------------------------------------------
	# 5f. Negative-Y generation (prefabs and data terrain).
	# ------------------------------------------------------------------
	var neg_prefab := {"blocks": [{"pos": [0, 0, 0], "id": 7, "turns": 0, "flip": false}]}
	var neg_placement := VoxelPrefabPlacementPass.new()
	neg_placement.placements = [{"prefab_data": neg_prefab, "origin": Vector3i(0, -8, 0), "turns": 0}]
	var neg_gen := VoxelGenerator.new()
	neg_gen.chunk_size = 8
	neg_gen.add_pass(VoxelEmptyChunkPass.new())
	neg_gen.add_pass(neg_placement)
	var neg_packet := neg_gen.generate_chunk(Vector3i(0, -1, 0))
	_check(neg_packet.coord == Vector3i(0, -1, 0) and neg_packet.ids[0] == 7, "generator passes and prefab placement work in negative-Y chunks")
	var neg_data_pass := VoxelDataTerrainPass.new("negative_height")
	neg_data_pass.min_y = -8
	neg_data_pass.data = {
		"format": 1, "id": "negative_test", "name": "Negative Test",
		"fields": {"height": {"type": "constant", "value": -2}},
		"height_field": "height", "min_height": -4, "max_height": 0,
		"rules": [{"id": "stone_floor", "surface": "stone", "subsurface": "stone", "fill": "stone", "subsurface_depth": 0}],
	}
	neg_data_pass.pack = pack
	var neg_data_gen := VoxelGenerator.new()
	neg_data_gen.chunk_size = 8
	neg_data_gen.add_pass(neg_data_pass)
	var neg_data_packet := neg_data_gen.generate_chunk(Vector3i(0, -1, 0))
	_check(neg_data_packet.ids[6 * 8] == 1 and neg_data_packet.ids[7 * 8] == 0, "data terrain pass fills negative-Y columns down to min_y and stops at the configured height")
	var neg_world := VoxelWorld.new()
	neg_world.set_seed(2026)
	neg_world.set_chunk_size(8)
	neg_world.set_view_distance(0)
	neg_world.set_vertical_radius(0)
	neg_world.set_worker_threads(1)
	neg_world.set_stream_center(Vector3(4.5, -4.5, 4.5))
	neg_world.set_registry(registry)
	neg_gen.attach(neg_world)
	root.add_child(neg_world)
	var neg_loaded := await _wait_until(func(): return neg_world.is_chunk_loaded(Vector3i(0, -1, 0)), 8000)
	_check(neg_loaded and neg_world.get_voxel(Vector3i(0, -8, 0)) == 7, "attached generator streams and meshes negative-Y chunks")
	neg_gen.detach()
	neg_world.queue_free()
	await process_frame
	await process_frame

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
	# 6b. Native multithreaded pass generation (WorkerThreadPool).
	# ------------------------------------------------------------------
	var threaded_world := VoxelWorld.new()
	threaded_world.set_seed(2026)
	threaded_world.set_chunk_size(16)
	threaded_world.set_view_distance(1)
	threaded_world.set_vertical_radius(0)
	threaded_world.set_worker_threads(1)
	threaded_world.set_stream_center(Vector3(0.5, 11.5, 20.5))
	threaded_world.set_registry(registry)
	var threaded_gen := MiniVoxelWorldGenerator.new(pack)
	threaded_gen.worker_threads = 4
	var threaded_marker_events := [0]
	threaded_gen.prefab_markers_generated.connect(func(_markers): threaded_marker_events[0] += 1)
	threaded_gen.attach(threaded_world)
	root.add_child(threaded_world)
	var threaded_loaded := await _wait_until(func():
		var wanted_now: Array = threaded_world.get_wanted_chunks()
		if wanted_now.is_empty():
			return false
		for coord_now in wanted_now:
			if not threaded_world.is_chunk_loaded(coord_now):
				return false
		return int(threaded_world.get_stats().get("queued_chunks", 0)) == 0
	, 15000)
	var threaded_wanted: Array = threaded_world.get_wanted_chunks()
	_check(threaded_loaded and threaded_wanted.size() == 9 and threaded_world.get_loaded_chunks().size() == 9 and threaded_gen.generated_chunks >= 9, "threaded generator (worker_threads=4) streams all wanted chunks asynchronously (%d wanted, %d generated)" % [threaded_wanted.size(), threaded_gen.generated_chunks])
	var threaded_compare := MiniVoxelWorldGenerator.new(pack)
	threaded_compare.worker_threads = 1
	var threaded_coord: Vector3i = threaded_wanted[0]
	var threaded_export: Dictionary = threaded_world.export_chunk_volume(threaded_coord)
	var threaded_expected: Dictionary = threaded_compare.generate_chunk(threaded_coord)
	_check(threaded_export.ids == threaded_expected.ids and threaded_export.orientations == threaded_expected.orientations, "threaded chunk output is identical to synchronous generation (deterministic passes/columns/prefabs)")
	_check(threaded_marker_events[0] >= 1 and threaded_gen.get_generated_markers("spawn").size() == 1, "prefab markers are registered and published on the main thread during threaded generation")
	threaded_gen.detach()
	threaded_world.queue_free()
	await process_frame
	await process_frame

	# ------------------------------------------------------------------
	# 7. MiniVoxelWorldGenerator pipeline (data-only Perlin profile + spawn prefabs + tree/rock prefabs).
	# ------------------------------------------------------------------
	var demo := MiniVoxelWorldGenerator.new(pack)
	_check(demo is VoxelNativeGenerator and demo.get_pass_names() == ["height", "spawn_prefabs", "trees", "rocks"], "demo world generator is the native C++ generator configured with passes in pipeline order")
	_check(str(demo.describe().get("engine", "")) == "native_cpp" and demo.describe().get("passes", []) == ["height", "spawn_prefabs", "trees", "rocks"], "native generator describes its C++ engine and pass list")
	var demo_world := VoxelWorld.new()
	demo_world.set_seed(2026)
	demo_world.set_chunk_size(16)
	demo_world.set_registry(registry)
	demo.attach(demo_world)
	var demo_packet := demo.generate_chunk(Vector3i(2, 0, 1))
	var demo_packet2 := demo.generate_chunk(Vector3i(2, 0, 1))
	var demo_native: Dictionary = demo_world.generate_chunk_volume(Vector3i(2, 0, 1))
	_check(str(demo_packet.hash) == str(demo_packet2.hash) and demo_packet.pass_count == 4 and int(demo_packet.voxel_count) > 0, "demo pipeline generation is deterministic and reports 4 executed passes")
	_check(str(demo_packet.hash) != str(demo_native.hash), "demo pipeline replaces the native terrain profile (Perlin heights + prefabs change the chunk)")
	var spawn_chunk := demo.generate_chunk(Vector3i(0, 0, 0))
	var course_chunk := demo.generate_chunk(Vector3i(0, 0, 1))
	_check(carried_id(spawn_chunk, 5, 10, 8) == 8 and carried_id(course_chunk, 12, 10, 9) == 1 and carried_id(course_chunk, 12, 11, 9) == 21, "spawn room and physics course prefabs are baked into generated chunks near spawn (no server edits/journal)")
	var spawn_leaves := 0
	for v in spawn_chunk.ids:
		if v == 5:
			spawn_leaves += 1
	_check(spawn_leaves == 0, "tree/rock scatter excludes the spawn clearing (no leaf blocks in the spawn chunk)")
	var far_wood := 0
	var far_leaves := 0
	var far_moss := 0
	for coord_variant in [Vector3i(2, 0, 0), Vector3i(2, 0, 2), Vector3i(-2, 0, -2), Vector3i(3, 0, -1)]:
		var far_packet := demo.generate_chunk(coord_variant)
		for v in far_packet.ids:
			if v == 4:
				far_wood += 1
			elif v == 5:
				far_leaves += 1
			elif v == 9:
				far_moss += 1
	_check(far_wood > 0 and far_leaves > 0 and far_moss > 0, "trees and rocks are generated from data-only prefabs outside spawn (%d wood, %d leaves, %d moss stone)" % [far_wood, far_leaves, far_moss])
	var demo_spawn_markers := demo.get_generated_markers("spawn")
	_check(demo_spawn_markers.size() == 1 and (demo_spawn_markers[0].position as Vector3).distance_to(PredefinedRoom.SPAWN_POSITION) < 0.01, "spawn room prefab marker is published once in the generator marker registry near the plateau spawn")
	var demo_buffer: Dictionary = demo.prefab_buffer_stats()
	_check(int(demo_buffer.placements) > 5 and int(demo_buffer.multi_chunk_placements) >= 1 and int(demo_buffer.spilled_placements) == 0 and int(demo_buffer.overflow_chunks) >= 1, "demo passes share the generator prefab buffer (multi-chunk room/course split into chunk buckets, none spilled)")
	demo.detach()

	# ------------------------------------------------------------------
	# 8. Native C++ generator (data profiles, columns, prefabs, markers, passes).
	# ------------------------------------------------------------------
	var native_voxel_map := VoxelGenerationData.voxel_map_from_pack(pack)
	var native_data := VoxelNativeGenerator.new()
	native_data.set_seed(42)
	native_data.set_chunk_size(16)
	native_data.add_data_pass(data_profile.raw, native_voxel_map, "height")
	var native_a := native_data.generate_chunk(Vector3i.ZERO)
	var native_b := native_data.generate_chunk(Vector3i.ZERO)
	_check(str(native_a.hash) == str(native_b.hash) and native_a.ids == native_b.ids and int(native_a.pass_count) == 1 and native_data.get_pass_names() == ["height"], "native C++ generator runs data-only profiles deterministically (sync chunk API)")
	_check(carried_id(native_a, 1, 6, 1) == 6 and carried_id(native_a, 1, 5, 1) == 6 and carried_id(native_a, 1, 4, 1) == 1 and carried_id(native_a, 1, 7, 1) == 0, "native data pass resolves rule voxel names, layers and flat regions")
	var native_col := native_data.get_column_info(6, 7)
	var native_col_stats := native_data.column_stats()
	_check(str(native_col.get("biome_id", "")) == "desert" and int(native_col.get("surface_id", 0)) == 6 and (native_col.get("fields", {}) as Dictionary).has("temperature") and int(native_col_stats.get("cached_columns", 0)) == 256 and int(native_col_stats.get("column_cache_misses", 0)) == 256 and int(native_col_stats.get("column_cache_hits", 0)) >= 256, "native column cache computes columns once, exposes fields/rule ids and reuses hits")
	var native_limit := VoxelNativeGenerator.new()
	native_limit.set_seed(42)
	native_limit.set_column_cache_limit(4)
	native_limit.add_data_pass(data_profile.raw, native_voxel_map, "height")
	var native_h0 := native_limit.sample_height(0, 2)
	for i in range(1, 6):
		native_limit.sample_height(i, 2)
	var native_h0_again := native_limit.sample_height(0, 2)
	_check(native_h0 == native_h0_again and int(native_limit.column_stats().get("cached_columns", 0)) <= 4 and int(native_limit.column_stats().get("column_cache_misses", 0)) >= 7, "native column cache is bounded and recomputes evicted columns deterministically")

	var native_scatter := VoxelNativeGenerator.new()
	native_scatter.set_seed(42)
	native_scatter.set_chunk_size(16)
	native_scatter.add_data_pass(data_profile.raw, native_voxel_map, "height")
	native_scatter.register_prefab("var_a", variant_a)
	native_scatter.register_prefab("var_b", variant_b)
	native_scatter.add_placement({"name": "spawn_prefabs", "placements": [{"prefab_id": "var_a", "origin": Vector3i(2, 7, 2), "turns": 0}]})
	native_scatter.add_scatter({"name": "scatter", "prefab_variants": [{"prefab_id": "var_a", "weight": 1.0}, {"prefab_id": "var_b", "weight": 3.0}], "spacing": 16, "chance": 1.0, "region_min": Vector2i(0, 0), "region_max": Vector2i(0, 0), "seed_salt": 91, "biome_ids": ["desert"], "surface_ids": [6], "min_height": 6, "max_height": 6, "max_slope": 0.0})
	var native_scatter_packet := native_scatter.generate_chunk(Vector3i.ZERO)
	var native_cell_placement := carried_id(native_scatter_packet, 2, 7, 2)
	var native_cell_scatter := carried_id(native_scatter_packet, 0, 7, 0)
	var native_markers := native_scatter.get_generated_markers("poi")
	var native_pstats := native_scatter.prefab_buffer_stats()
	_check(native_cell_placement == 7 and (native_cell_scatter == 7 or native_cell_scatter == 8) and native_markers.size() == 2 and int(native_pstats.get("placements", 0)) == 2 and int(native_pstats.get("cells_written", 0)) >= 2, "native placement/scatter passes share the native prefab buffer and register prefab markers")
	var native_filtered := VoxelNativeGenerator.new()
	native_filtered.set_seed(42)
	native_filtered.set_chunk_size(16)
	native_filtered.add_data_pass(data_profile.raw, native_voxel_map, "height")
	native_filtered.register_prefab("var_a", variant_a)
	native_filtered.add_scatter({"name": "filtered", "prefab_id": "var_a", "spacing": 16, "chance": 1.0, "region_min": Vector2i(0, 0), "region_max": Vector2i(0, 0), "seed_salt": 91, "biome_ids": ["meadow"]})
	var native_filtered_packet := native_filtered.generate_chunk(Vector3i.ZERO)
	_check(carried_id(native_filtered_packet, 0, 7, 0) == 0, "native scatter filters reject anchors outside allowed biomes/surfaces/heights/slopes")

	var native_neg := VoxelNativeGenerator.new()
	native_neg.set_chunk_size(8)
	native_neg.add_data_pass({"format": 1, "id": "native_negative", "name": "Native Negative", "fields": {"height": {"type": "constant", "value": -2}}, "height_field": "height", "min_height": -4, "max_height": 0, "min_y": -8, "rules": [{"id": "stone_floor", "surface": "stone", "subsurface": "stone", "fill": "stone", "subsurface_depth": 0}]}, native_voxel_map, "height")
	var native_neg_packet := native_neg.generate_chunk(Vector3i(0, -1, 0))
	_check(native_neg_packet.ids[6 * 8] == 1 and native_neg_packet.ids[7 * 8] == 0, "native data pass and generator handle negative-Y chunks")

	var native_base := {"format": 1, "id": "native_base", "name": "Native Base", "fields": {"height": {"type": "constant", "value": 15}}, "height_field": "height", "min_height": 0, "max_height": 15, "rules": [{"id": "stone", "surface": "stone", "subsurface": "stone", "fill": "stone", "subsurface_depth": 0}]}
	var native_caves := VoxelNativeGenerator.new()
	native_caves.set_seed(42)
	native_caves.set_chunk_size(16)
	native_caves.add_data_pass(native_base, native_voxel_map, "height")
	native_caves.add_caves({"name": "caves", "threshold": 0.48, "frequency": 0.12, "min_y": 0, "max_y": 15, "surface_margin": 4, "octaves": 2})
	var native_cave_packet := native_caves.generate_chunk(Vector3i.ZERO)
	var native_cave_air := 0
	var native_cave_top_kept := true
	for lz in 16:
		for lx in 16:
			for ly in 16:
				var native_id := carried_id(native_cave_packet, lx, ly, lz)
				if native_id == 0:
					native_cave_air += 1
				if ly >= 12 and native_id != 1:
					native_cave_top_kept = false
	_check(native_cave_air > 20 and native_cave_top_kept, "native CavesPass carves deterministic caves and preserves the top margin (%d carved cells)" % native_cave_air)
	var native_ores := VoxelNativeGenerator.new()
	native_ores.set_seed(77)
	native_ores.set_chunk_size(16)
	native_ores.add_data_pass(native_base, native_voxel_map, "height")
	native_ores.add_ore_veins({"name": "ore_veins", "threshold": 0.55, "frequency": 0.22, "min_y": 0, "max_y": 15, "with_id": 10, "replace_ids": [1]})
	var native_ore_packet := native_ores.generate_chunk(Vector3i.ZERO)
	var native_ore_count := 0
	for v in native_ore_packet.ids:
		if v == 10:
			native_ore_count += 1
	_check(native_ore_count > 10, "native OreVeinsPass replaces host stone with deterministic ore veins (%d ore cells)" % native_ore_count)
	var native_replace := VoxelNativeGenerator.new()
	native_replace.set_seed(77)
	native_replace.set_chunk_size(16)
	native_replace.add_data_pass({"format": 1, "id": "native_sand", "name": "Native Sand", "fields": {"height": {"type": "constant", "value": 2}}, "height_field": "height", "min_height": 0, "max_height": 2, "rules": [{"id": "sand", "surface": "sand", "subsurface": "sand", "fill": "sand", "subsurface_depth": 0}]}, native_voxel_map, "height")
	native_replace.add_replace({"name": "replace", "from_ids": [6], "to_id": 3, "min_y": 0, "max_y": 2, "chance": 1.0})
	var native_replace_packet := native_replace.generate_chunk(Vector3i.ZERO)
	var native_grass_count := 0
	for v in native_replace_packet.ids:
		if v == 3:
			native_grass_count += 1
	_check(native_grass_count == 16 * 3 * 16, "native ReplacePass swaps matching voxel ids over its Y range (%d grass cells)" % native_grass_count)

	print("[gen] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[gen] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)


func carried_id(packet: Dictionary, lx: int, ly: int, lz: int) -> int:
	var ids: PackedInt32Array = packet.get("ids", PackedInt32Array())
	return ids[lx + ly * 16 + lz * 16 * 16]
