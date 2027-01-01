extends SceneTree
## Multi-observer streaming, priority/radius configuration, external chunk source flow and
## cross-chunk occlusion reconciliation (load, unload, synchronous edits).

const TestTerrain = preload("res://tests/fixtures/test_terrain.gd")

var _passed := 0
var _failed := 0
var _snapshot: Dictionary


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[stream] ok   ", label)
	else:
		_failed += 1
		print("[stream] FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _all_wanted_loaded(world: VoxelWorld) -> bool:
	var wanted: Array = world.get_wanted_chunks()
	if wanted.is_empty():
		return false
	for coord in wanted:
		if not world.is_chunk_loaded(coord):
			return false
	var stats: Dictionary = world.get_stats()
	return int(stats.get("requested_chunks", 0)) == 0 and int(stats.get("pending_remesh", 0)) == 0


func _wait_local_settled(world: VoxelWorld, max_frames: int = 900) -> int:
	for frame in max_frames:
		await process_frame
		if _all_wanted_loaded(world):
			# Confirm convergence: no new remesh job appears right after.
			await process_frame
			if _all_wanted_loaded(world):
				return frame + 2
	return -1


func _wait_workers_idle(world: VoxelWorld, min_remeshed: int = 0, max_frames: int = 240) -> bool:
	for _frame in max_frames:
		await process_frame
		var stats: Dictionary = world.get_stats()
		if int(stats.get("pending_remesh", 0)) == 0 and int(stats.get("remeshed_chunks", 0)) >= min_remeshed:
			return true
	return false


func _zero_ids(count: int) -> PackedInt32Array:
	var ids := PackedInt32Array()
	ids.resize(count)
	ids.fill(0)
	return ids


func _zero_orientations(count: int) -> PackedByteArray:
	var orientations := PackedByteArray()
	orientations.resize(count)
	orientations.fill(0)
	return orientations


func _chunk_coords_from_array(source: Array) -> Dictionary:
	var result: Dictionary = {}
	for coord in source:
		result[coord] = true
	return result


func _run() -> void:
	var pack := VoxelContentPack.new()
	pack.load_dir(ProjectSettings.globalize_path("res://starter_pack"))
	_snapshot = pack.build_snapshot(true)
	var registry: VoxelRegistry = _snapshot["registry"]

	# ------------------------------------------------------------------
	# 1. Multi-observer local streaming (local player + remote players).
	# ------------------------------------------------------------------
	var world := VoxelWorld.new()
	world.set_seed(2026)
	world.set_chunk_size(16)
	world.set_view_distance(0)
	world.set_vertical_radius(0)
	world.set_worker_threads(2)
	world.set_stream_center(Vector3(8.5, 8.5, 8.5))
	world.set_registry(registry)
	var world_gen: VoxelGenerator = TestTerrain.attach_flat(world, pack, 6)
	var unloaded_count := [0]
	world.chunk_unloaded.connect(func(_coord): unloaded_count[0] += 1)
	root.add_child(world)
	var frames := await _wait_local_settled(world)
	_check(frames > 0 and world.get_stats().loaded_chunks == 1 and world.is_chunk_loaded(Vector3i(0, 0, 0)), "local observer streams its single chunk (view radius 0)")
	_check(world.get_observer_chunks(0).size() == 1, "local observer reports its wanted chunk list")

	_check(world.set_stream_observer(101, Vector3(168.5, 8.5, 168.5), 1, 0, 50), "set_stream_observer registers a remote player observer")
	_check(not world.set_stream_observer(0, Vector3.ZERO), "observer id 0 is reserved for the local observer")
	_check(world.set_stream_observer(102, Vector3(328.5, 8.5, 328.5), 0, 0, 0), "second remote observer registers")
	frames = await _wait_local_settled(world)
	var stats: Dictionary = world.get_stats()
	_check(frames > 0 and int(stats.get("stream_observers", 0)) == 3 and int(stats.get("wanted_chunks", 0)) == 11, "streaming unions local (1) + observer 101 (9) + observer 102 (1) chunks")
	_check(int(stats.get("loaded_chunks", 0)) == 11 and world.get_observer_chunks(101).size() == 9 and world.get_observer_chunks(102).size() == 1, "chunks stream around every observer and per-observer chunk lists are exposed")
	var wanted := _chunk_coords_from_array(world.get_wanted_chunks())
	var loaded := _chunk_coords_from_array(world.get_loaded_chunks())
	_check(wanted.size() == 11 and loaded.size() == 11 and world.is_chunk_loaded(Vector3i(10, 0, 10)) and world.is_chunk_loaded(Vector3i(20, 0, 20)), "chunks load far away around remote observers")
	var far_chunk_info: Dictionary = world.get_chunk_info(Vector3i(10, 0, 10))
	_check(bool(far_chunk_info.get("loaded", false)) and int(far_chunk_info.get("triangles", 0)) > 0 and bool(far_chunk_info.get("has_collision", false)), "remote observer chunks are meshed with collision like local chunks")
	var observers: Array = world.get_stream_observers()
	var observer_101: Dictionary = {}
	for entry in observers:
		if int(entry.get("id", -1)) == 101:
			observer_101 = entry
	_check(int(observer_101.get("priority", 0)) == 50 and int(observer_101.get("view_distance", -1)) == 1 and int(observer_101.get("wanted_chunks", 0)) == 9, "observer descriptor exposes radius, priority, center and wanted chunk count")

	# Negative-Y chunks stream like any other vertical chunk.
	_check(world.set_stream_observer(104, Vector3(648.5, -4.0, 648.5), 0, 0, 0), "observer below the world registers")
	await process_frame
	await process_frame
	_check(world.get_observer_chunks(104) == [Vector3i(40, -1, 40)] and world.is_chunk_loaded(Vector3i(40, -1, 40)) and world.get_stats().wanted_chunks == 12, "observers below y=0 stream negative-Y chunks")
	world.remove_stream_observer(104)
	await process_frame
	await process_frame

	# Moving a remote observer unloads its exclusive chunks and loads the new area.
	unloaded_count[0] = 0
	_check(world.set_stream_observer(101, Vector3(488.5, 8.5, 488.5), 1, 0, 5000), "moving observer 101 far away updates its stream center")
	frames = await _wait_local_settled(world)
	stats = world.get_stats()
	var clamped_priority: int = 0
	for entry in world.get_stream_observers():
		if int(entry.get("id", -1)) == 101:
			clamped_priority = int(entry.get("priority", 0))
	_check(frames > 0 and int(stats.get("loaded_chunks", 0)) == 11 and int(stats.get("wanted_chunks", 0)) == 11, "moving an observer keeps the union at 11 loaded chunks")
	_check(not world.is_chunk_loaded(Vector3i(10, 0, 10)) and world.is_chunk_loaded(Vector3i(30, 0, 30)), "old remote-observer chunks unload while new ones load")
	_check(unloaded_count[0] >= 9, "chunk_unloaded fires for every chunk leaving the observer union (%d)" % unloaded_count[0])
	_check(world.is_chunk_loaded(Vector3i(0, 0, 0)) and world.is_chunk_loaded(Vector3i(20, 0, 20)), "chunks wanted by other observers remain loaded")
	_check(clamped_priority == 1000, "observer priority is clamped to the supported range")

	# Overlapping observers share chunks; removing one keeps chunks wanted by another.
	world.set_stream_observer(103, Vector3(8.5, 8.5, 8.5), 0, 0, 0)
	frames = await _wait_local_settled(world)
	_check(int(world.get_stats().get("wanted_chunks", 0)) == 11 and world.get_observer_chunks(103).size() == 1, "overlapping observers share the same chunk in the union")
	world.remove_stream_observer(101)
	frames = await _wait_local_settled(world)
	_check(int(world.get_stats().get("wanted_chunks", 0)) == 2 and int(world.get_stats().get("loaded_chunks", 0)) == 2 and not world.is_chunk_loaded(Vector3i(30, 0, 30)), "removing observer 101 unloads its exclusive area")
	world.remove_stream_observer(103)
	frames = await _wait_local_settled(world)
	_check(world.is_chunk_loaded(Vector3i(0, 0, 0)) and world.is_chunk_loaded(Vector3i(20, 0, 20)) and world.get_stats().loaded_chunks == 2, "removing the overlapping observer keeps the local chunk and other observers' chunks loaded")
	_check(not world.remove_stream_observer(999), "removing an unknown observer returns false")
	world.set_stream_observer(105, Vector3(168.5, 8.5, 168.5), 0, 0, 0)
	frames = await _wait_local_settled(world)
	_check(world.get_stats().loaded_chunks == 3, "extra observer can be added again after removal")
	world.clear_stream_observers()
	frames = await _wait_local_settled(world)
	_check(world.get_stats().stream_observers == 1 and world.get_stats().wanted_chunks == 1 and world.get_stats().loaded_chunks == 1, "clear_stream_observers returns to local-only streaming")
	world_gen.detach()
	world.queue_free()
	await process_frame
	await process_frame

	# ------------------------------------------------------------------
	# 2. Multi-observer node targets (future networked player nodes).
	# ------------------------------------------------------------------
	var target_world := VoxelWorld.new()
	target_world.set_seed(2026)
	target_world.set_chunk_size(8)
	target_world.set_view_distance(0)
	target_world.set_vertical_radius(0)
	target_world.set_worker_threads(1)
	target_world.set_stream_center(Vector3(4.5, 4.5, 4.5))
	target_world.set_registry(registry)
	var target_gen: VoxelGenerator = TestTerrain.attach_flat(target_world, pack, 4)
	root.add_child(target_world)
	var remote_player := Node3D.new()
	remote_player.name = "RemotePlayer"
	root.add_child(remote_player)
	remote_player.global_position = Vector3(20.5, 4.5, 4.5)
	_check(target_world.set_stream_observer_target(7, target_world.get_path_to(remote_player), 0, 0, 0), "observer can follow a scene node")
	frames = await _wait_local_settled(target_world)
	_check(target_world.is_chunk_loaded(Vector3i(2, 0, 0)) and target_world.get_stats().loaded_chunks == 2, "node-targeted observer streams around the node position (chunk 2)")
	remote_player.global_position = Vector3(28.5, 4.5, 4.5)
	frames = await _wait_local_settled(target_world)
	_check(target_world.is_chunk_loaded(Vector3i(3, 0, 0)) and target_world.get_observer_chunks(7) == [Vector3i(3, 0, 0)] and target_world.get_stats().wanted_chunks == 2, "moving the node re-streams its chunks automatically")
	_check(target_world.is_chunk_loaded(Vector3i(2, 0, 0)), "chunks inside the hysteresis margin stay loaded after a small move")
	remote_player.queue_free()
	target_gen.detach()
	target_world.queue_free()
	await process_frame
	await process_frame

	# ------------------------------------------------------------------
	# 3. Server -> client remote chunk source (export / request / supply).
	# ------------------------------------------------------------------
	var server := VoxelWorld.new()
	server.set_seed(2026)
	server.set_chunk_size(8)
	server.set_view_distance(0)
	server.set_vertical_radius(0)
	server.set_worker_threads(1)
	server.set_stream_center(Vector3(4.5, 4.5, 4.5))
	server.set_registry(registry)
	var server_gen: VoxelGenerator = TestTerrain.attach_flat(server, pack, 4)
	root.add_child(server)
	frames = await _wait_local_settled(server)
	_check(server.is_chunk_loaded(Vector3i(0, 0, 0)), "server world generator supplies its authoritative chunk")
	var exported: Dictionary = server.export_chunk_volume(Vector3i(0, 0, 0))
	_check(bool(exported.get("loaded", false)) and exported.size == Vector3i(8, 8, 8) and exported.ids.size() == 512 and exported.orientations.size() == 512 and str(exported.get("hash", "")).length() > 0, "export_chunk_volume returns ids, orientations, size and content hash")
	var missing_export: Dictionary = server.export_chunk_volume(Vector3i(9, 0, 9))
	_check(not bool(missing_export.get("loaded", true)) and not server.supply_chunk_volume(Vector3i(0, 0, 0), exported.ids, exported.orientations), "unloaded export is flagged and loaded chunks refuse duplicate supply")

	var client := VoxelWorld.new()
	client.set_chunk_size(8)
	client.set_view_distance(0)
	client.set_vertical_radius(0)
	client.set_worker_threads(1)
	client.set_stream_center(Vector3(4.5, 4.5, 4.5))
	client.set_registry(registry)
	root.add_child(client)
	var requests: Array = []
	client.chunk_requested.connect(func(coord): requests.append(coord))
	for _frame in 5:
		await process_frame
		if not requests.is_empty():
			break
	var client_stats: Dictionary = client.get_stats()
	_check(requests == [Vector3i(0, 0, 0)] and client.get_stats().loaded_chunks == 0, "world emits chunk_requested for wanted chunks instead of generating locally")
	_check(int(client_stats.get("requested_chunks", 0)) == 1 and int(client_stats.get("loaded_chunks", 0)) == 0 and int(client_stats.get("worker_threads", -1)) == 1, "client tracks pending chunk requests while waiting for supplied volumes")
	_check(client.supply_chunk_volume(Vector3i(0, 0, 0), exported.ids, exported.orientations), "client accepts a supplied chunk volume")
	_check(client.is_chunk_loaded(Vector3i(0, 0, 0)) and client.get_stats().loaded_chunks == 1 and client.get_stats().requested_chunks == 0, "supplied chunk loads and clears its request")
	var client_export: Dictionary = client.export_chunk_volume(Vector3i(0, 0, 0))
	_check(str(client_export.get("hash", "")) == str(exported.get("hash", "")) and client_export.ids == exported.ids and client.get_chunk_info(Vector3i(0, 0, 0)).triangles > 0, "supplied chunk keeps identical volume data and gets meshed")
	_check(not client.supply_chunk_volume(Vector3i(0, 0, 0), exported.ids, exported.orientations), "duplicate chunk supply is rejected")

	# Adding a remote-player observer on the client requests additional chunks; removing it unloads them.
	client.set_stream_observer(201, Vector3(84.5, 4.5, 84.5), 0, 0, 0)
	for _frame in 10:
		await process_frame
		if requests.size() >= 2:
			break
	_check(requests.has(Vector3i(10, 0, 10)) and client.get_stats().requested_chunks == 1, "remote observer adds a chunk request for chunks around another player")
	_check(not client.supply_chunk_volume(Vector3i(10, 0, 10), PackedInt32Array(), PackedByteArray()), "supply with wrong id count is rejected")
	var crafted_ids := _zero_ids(512)
	crafted_ids[0] = 7
	var crafted_orientations := _zero_orientations(512)
	_check(client.supply_chunk_volume(Vector3i(10, 0, 10), crafted_ids, crafted_orientations), "crafted remote chunk is accepted")
	_check(client.get_voxel(Vector3i(80, 0, 80)) == 7 and client.get_chunk_info(Vector3i(10, 0, 10)).triangles == 12, "crafted chunk voxels and mesh are available on the client")
	var client_unloaded := [0]
	client.chunk_unloaded.connect(func(_coord): client_unloaded[0] += 1)
	client.remove_stream_observer(201)
	for _frame in 120:
		await process_frame
		if not client.is_chunk_loaded(Vector3i(10, 0, 10)):
			break
	_check(not client.is_chunk_loaded(Vector3i(10, 0, 10)) and client_unloaded[0] >= 1 and client.is_chunk_loaded(Vector3i(0, 0, 0)), "removing the remote observer unloads its chunk on the client")
	client.queue_free()
	await process_frame
	await process_frame

	# ------------------------------------------------------------------
	# 4. Cross-chunk boundary occlusion + neighbour remesh + cache reuse.
	# ------------------------------------------------------------------
	var edge := VoxelWorld.new()
	edge.set_chunk_size(8)
	edge.set_view_distance(0)
	edge.set_vertical_radius(0)
	edge.set_worker_threads(1)
	edge.set_stream_center(Vector3(4.5, 4.5, 4.5))
	edge.set_registry(registry)
	root.add_child(edge)
	var edge_requests: Array = []
	edge.chunk_requested.connect(func(coord): edge_requests.append(coord))
	edge.set_stream_observer(1, Vector3(12.5, 4.5, 4.5), 0, 0, 0)
	for _frame in 10:
		await process_frame
		if edge_requests.size() >= 2:
			break
	_check(edge_requests.has(Vector3i(0, 0, 0)) and edge_requests.has(Vector3i(1, 0, 0)), "adjacent chunks are requested around local and remote observers")
	var chunk_a_ids := _zero_ids(512)
	chunk_a_ids[7] = 7 # local (7,0,0): +X boundary cell
	var chunk_b_ids := _zero_ids(512)
	chunk_b_ids[0] = 7 # local (0,0,0): -X boundary cell
	var zeros := _zero_orientations(512)
	_check(edge.supply_chunk_volume(Vector3i(0, 0, 0), chunk_a_ids, zeros), "chunk A supplied")
	_check(edge.get_chunk_info(Vector3i(0, 0, 0)).triangles == 12, "single boundary cube in chunk A starts with 6 faces")
	_check(edge.supply_chunk_volume(Vector3i(1, 0, 0), chunk_b_ids, zeros), "chunk B supplied next to chunk A")
	_check(edge.get_chunk_info(Vector3i(1, 0, 0)).triangles == 10, "chunk B is meshed against the already loaded neighbour (5 faces / 10 triangles)")
	_check(await _wait_workers_idle(edge, 1), "remote chunk B triggers a neighbour remesh job for chunk A")
	_check(edge.get_chunk_info(Vector3i(0, 0, 0)).triangles == 10 and edge.get_chunk_info(Vector3i(1, 0, 0)).triangles == 10, "cross-chunk cube/cube shared faces are culled on both sides (10 + 10 triangles)")
	_check(edge.get_stats().loaded_triangles == 20 and int(edge.get_stats().get("remeshed_chunks", 0)) >= 1, "cross-chunk occlusion reduces loaded triangles and records the remesh")

	# Editing chunk B across the border synchronously remeshes both chunks.
	_check(edge.set_voxel(Vector3i(8, 0, 0), 0), "removing the boundary cube in chunk B succeeds")
	_check(edge.get_chunk_info(Vector3i(1, 0, 0)).triangles == 0 and edge.get_chunk_info(Vector3i(0, 0, 0)).triangles == 12, "cross-chunk edit restores chunk A's exposed face immediately (12 triangles)")
	_check(edge.get_stats().loaded_triangles == 12, "loaded triangle count is updated after cross-chunk edit")

	# Partial occlusion across the border with an oriented slab.
	_check(edge.set_voxel_oriented(Vector3i(8, 0, 0), 12, 0, false), "placing a slab at the chunk B boundary succeeds")
	_check(edge.get_chunk_info(Vector3i(0, 0, 0)).triangles == 12 and edge.get_chunk_info(Vector3i(1, 0, 0)).triangles == 10, "slab side face is fully occluded by the neighbouring cube while the cube face stays clipped (12 + 10 triangles)")
	_check(edge.get_stats().loaded_triangles == 22, "cross-chunk occlusion with a custom shape updates the loaded triangle total")
	var cache_entries_before := int(edge.get_stats().get("occlusion_cache_entries", 0))
	edge.set_voxel(Vector3i(8, 0, 0), 0)
	edge.set_voxel_oriented(Vector3i(8, 0, 0), 12, 0, false)
	var edge_stats: Dictionary = edge.get_stats()
	var reuse_count := int(edge_stats.get("occlusion_cache_hits", 0)) + int(edge_stats.get("total_occlusion_local_hits", 0))
	_check(cache_entries_before >= 1 and int(edge_stats.get("occlusion_cache_entries", 0)) == cache_entries_before, "occlusion cache keeps the pair entries across remeshes")
	_check(reuse_count >= 1, "repeated cube/slab remesh reuses cached occlusion results (hits/local=%d)" % reuse_count)
	# Interior edit in chunk A (not touching its +X boundary) must not dirty adjacent chunk B.
	var neighbour_before: Dictionary = edge.get_chunk_info(Vector3i(1, 0, 0))
	edge.set_voxel(Vector3i(3, 0, 0), 7)
	var neighbour_after: Dictionary = edge.get_chunk_info(Vector3i(1, 0, 0))
	_check(edge.get_chunk_info(Vector3i(0, 0, 0)).triangles == 24 and neighbour_after.mesh_version == neighbour_before.mesh_version and neighbour_after.triangles == 10 and edge.get_stats().loaded_triangles == 34, "an interior edit does not rescan borders or remesh a solid-boundary neighbour")
	edge.queue_free()
	server_gen.detach()
	server.queue_free()
	await process_frame
	await process_frame

	# ------------------------------------------------------------------
	# 5. Worker-pool async initial meshing/collision for supplied chunks.
	# ------------------------------------------------------------------
	var async_world := VoxelWorld.new()
	async_world.set_chunk_size(8)
	async_world.set_view_distance(0)
	async_world.set_vertical_radius(0)
	async_world.set_worker_threads(2)
	async_world.set_stream_center(Vector3(4.5, 4.5, 4.5))
	async_world.set_registry(registry)
	root.add_child(async_world)
	var async_requests: Array = []
	async_world.chunk_requested.connect(func(coord): async_requests.append(coord))
	for _frame in 10:
		await process_frame
		if not async_requests.is_empty():
			break
	var async_loaded_signals := [0]
	async_world.chunk_loaded.connect(func(_coord): async_loaded_signals[0] += 1)
	var async_ids := _zero_ids(512)
	async_ids[0] = 7
	var async_ok := async_world.supply_chunk_volume(Vector3i(0, 0, 0), async_ids, _zero_orientations(512))
	var async_immediate: Dictionary = async_world.get_chunk_info(Vector3i(0, 0, 0))
	var async_deferred: bool = async_ok and async_loaded_signals[0] == 1 and bool(async_immediate.get("loaded", false)) and not bool(async_immediate.get("has_mesh", true)) and int(async_world.get_stats().get("pending_remesh", 0)) >= 1
	var async_ready := false
	for _frame in 240:
		await process_frame
		var async_info_now: Dictionary = async_world.get_chunk_info(Vector3i(0, 0, 0))
		if bool(async_info_now.get("has_mesh", false)) and bool(async_info_now.get("collision_built", false)) and int(async_world.get_stats().get("pending_remesh", 0)) == 0:
			async_ready = true
			break
	var async_info: Dictionary = async_world.get_chunk_info(Vector3i(0, 0, 0))
	_check(async_deferred and async_ready and int(async_info.get("triangles", 0)) == 12 and int(async_info.get("collision_boxes", 0)) == 1 and int(async_world.get_stats().get("collision_builds", 0)) == 1, "worker-thread pool meshes and builds collision for a supplied chunk asynchronously while loading its volume immediately")
	async_world.queue_free()
	await process_frame
	await process_frame

	print("[stream] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[stream] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
