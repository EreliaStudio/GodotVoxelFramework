class_name MiniVoxelVisuals
extends RefCounted
## Example game-layer visual entity catalogue. The framework (`VoxelVisualKit`) provides the
## generic `entity` content type and its Studio page; this example game decides which visual
## entities to seed (a stone sentinel using the shared golem model and a statue guardian).
## A visual-effects system is intentionally not part of the framework for now.

const ENTITY_GOLEM := "golem_sentinel"
const ENTITY_STATUE := "statue_guardian"


static func install(pack: VoxelContentPack, studio: VoxelStudio = null) -> void:
	if pack == null:
		return
	# Register the content type first, seed the game's definitions, then attach the Studio
	# page so its list already contains the seeded entries.
	VoxelVisualKit.install(pack)
	_seed_visuals(pack)
	if studio != null:
		VoxelVisualKit.install(pack, studio)


static func _seed_visuals(pack: VoxelContentPack) -> void:
	if not pack.get_content_defs(VoxelVisualKit.ENTITY_TYPE).is_empty():
		return
	pack.set_content_def(VoxelVisualKit.ENTITY_TYPE, ENTITY_GOLEM, {
		"name": "Sentinelle de pierre",
		"model": "golem",
		"scale": 0.55,
		"animation_idle": "idle",
		"animation_walk": "walk",
		"animation_run": "walk",
		"animation_attack": "walk",
		"animation_hurt": "",
		"animation_death": "",
		"walk_threshold": 0.15,
		"run_threshold": 99.0,
		"description": "Exemple d'entité visuelle générique (modèle golem partagé + rôles d'animation). La gameplay reste au jeu.",
	})
	pack.set_content_def(VoxelVisualKit.ENTITY_TYPE, ENTITY_STATUE, {
		"name": "Gardien de pierre",
		"model": "statue",
		"scale": 0.55,
		"animation_idle": "",
		"animation_walk": "",
		"animation_run": "",
		"animation_attack": "",
		"animation_hurt": "",
		"animation_death": "",
		"walk_threshold": 0.15,
		"run_threshold": 4.0,
		"description": "Exemple d'entité visuelle sans animation.",
	})
	pack.invalidate()
