extends RefCounted
## Test-only helper: builds a framework `VoxelGenerator` pipeline with the example game's
## `MiniDataTerrainPass` and a constant-height data profile (flat plateau). `VoxelWorld` has
## no built-in generation; tests attach this generator as the external chunk source.


static func flat_data(top: int = 10, surface: String = "grass", subsurface: String = "dirt", fill: String = "stone", depth: int = 2, min_y: int = 0) -> Dictionary:
	return {
		"format": 1,
		"id": "fixture_flat_%d" % top,
		"name": "Fixture flat terrain",
		"fields": {"height": {"type": "constant", "value": float(top)}},
		"height_field": "height",
		"min_height": min_y,
		"max_height": top,
		"min_y": min_y,
		"rules": [
			{
				"id": "flat",
				"surface": surface,
				"subsurface": subsurface,
				"fill": fill,
				"subsurface_depth": depth,
			},
		],
	}


static func flat_pass(pack: VoxelContentPack, top: int = 10, surface: String = "grass", subsurface: String = "dirt", fill: String = "stone", depth: int = 2, min_y: int = 0) -> MiniDataTerrainPass:
	var terrain := MiniDataTerrainPass.new("terrain")
	terrain.pack = pack
	terrain.data = flat_data(top, surface, subsurface, fill, depth, min_y)
	return terrain


static func flat_generator(pack: VoxelContentPack, top: int = 10, surface: String = "grass", subsurface: String = "dirt", fill: String = "stone", depth: int = 2, min_y: int = 0) -> VoxelGenerator:
	var generator := VoxelGenerator.new()
	generator.add_pass(flat_pass(pack, top, surface, subsurface, fill, depth, min_y))
	return generator


static func attach_flat(world: VoxelWorld, pack: VoxelContentPack, top: int = 10, surface: String = "grass", subsurface: String = "dirt", fill: String = "stone", depth: int = 2, min_y: int = 0) -> VoxelGenerator:
	var generator := flat_generator(pack, top, surface, subsurface, fill, depth, min_y)
	generator.chunk_size = world.get_chunk_size()
	generator.attach(world)
	return generator


## Returns the chunk coordinates intersecting a data-only prefab placed at world origin.
static func prefab_chunk_coords(prefab_path: String, chunk_size: int) -> Array:
	var loaded := PrefabStore.load_file(prefab_path)
	if not bool(loaded.get("ok", false)):
		return []
	var built := PrefabRuntime.build_prefab(loaded.get("data", {}) as Dictionary, Vector3i.ZERO, 0)
	var seen: Dictionary = {}
	for edit_variant in built.get("edits", []):
		if not (edit_variant is Dictionary):
			continue
		var cell: Vector3i = (edit_variant as Dictionary).get("cell", Vector3i.ZERO)
		seen[Vector3i(floori(float(cell.x) / float(chunk_size)), floori(float(cell.y) / float(chunk_size)), floori(float(cell.z) / float(chunk_size)))] = true
	return seen.keys()
