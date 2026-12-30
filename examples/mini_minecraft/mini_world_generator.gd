class_name MiniVoxelWorldGenerator
extends VoxelGenerator
## Demo pipeline for the generic pass-based world generator:
##   1. BaseTerrainPass  — native C++ terrain profile (height octaves, layers, trees, plateau)
##   2. CavesPass        — deterministic 3D-noise caves below the surface (kept clear of spawn)
##   3. OreVeinsPass     — ore veins inside stone
##   4. PrefabScatterPass — data-only waystone ruins scattered east of the spawn plateau
## Games build their own pipelines with the same API (`VoxelGenerator.add_pass`) and can mix
## built-in passes with custom `VoxelGenerationPass` subclasses or callables.

const RUIN_PREFAB := {
	"name": "ruine_waystone",
	"blocks": [
		{"pos": [-2, 0, -2], "id": 13, "turns": 0, "flip": false},
		{"pos": [-2, 1, -2], "id": 13, "turns": 0, "flip": false},
		{"pos": [-2, 2, -2], "id": 13, "turns": 0, "flip": false},
		{"pos": [2, 0, -2], "id": 13, "turns": 0, "flip": false},
		{"pos": [2, 1, -2], "id": 13, "turns": 0, "flip": false},
		{"pos": [2, 2, -2], "id": 13, "turns": 0, "flip": false},
		{"pos": [-2, 0, 2], "id": 13, "turns": 0, "flip": false},
		{"pos": [-2, 1, 2], "id": 13, "turns": 0, "flip": false},
		{"pos": [-2, 2, 2], "id": 13, "turns": 0, "flip": false},
		{"pos": [2, 0, 2], "id": 13, "turns": 0, "flip": false},
		{"pos": [2, 1, 2], "id": 13, "turns": 0, "flip": false},
		{"pos": [2, 2, 2], "id": 13, "turns": 0, "flip": false},
		{"pos": [-1, 3, -1], "id": 12, "turns": 0, "flip": true},
		{"pos": [0, 3, -1], "id": 12, "turns": 0, "flip": true},
		{"pos": [1, 3, -1], "id": 12, "turns": 0, "flip": true},
		{"pos": [-1, 3, 0], "id": 12, "turns": 0, "flip": true},
		{"pos": [0, 3, 0], "id": 12, "turns": 0, "flip": true},
		{"pos": [1, 3, 0], "id": 12, "turns": 0, "flip": true},
		{"pos": [-1, 3, 1], "id": 12, "turns": 0, "flip": true},
		{"pos": [0, 3, 1], "id": 12, "turns": 0, "flip": true},
		{"pos": [1, 3, 1], "id": 12, "turns": 0, "flip": true},
		{"pos": [0, 1, 0], "id": 14, "turns": 0, "flip": false},
		{"pos": [0, 0, 0], "id": 9, "turns": 0, "flip": false},
	],
	"markers": [],
}


func _init() -> void:
	_build_pipeline()


func _build_pipeline() -> void:
	var base := VoxelBaseTerrainPass.new()
	add_pass(base)
	var caves := VoxelCavesPass.new()
	caves.threshold = 0.66
	caves.frequency = 0.072
	caves.min_y = 2
	caves.max_y = 24
	caves.surface_margin = 4
	caves.seed_salt = 911
	add_pass(caves)
	var ores := VoxelOreVeinsPass.new()
	ores.threshold = 0.7
	ores.frequency = 0.19
	ores.min_y = 1
	ores.max_y = 28
	ores.seed_salt = 733
	ores.with_id = 10
	ores.replace_ids = [1]
	add_pass(ores)
	var ruins := VoxelPrefabScatterPass.new()
	ruins.prefab_data = RUIN_PREFAB
	ruins.region_min = Vector2i(24, -24)
	ruins.region_max = Vector2i(56, 40)
	ruins.spacing = 10
	ruins.chance = 0.6
	ruins.seed_salt = 4242
	add_pass(ruins)
