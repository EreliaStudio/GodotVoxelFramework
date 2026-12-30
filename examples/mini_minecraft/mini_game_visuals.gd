class_name MiniVoxelVisuals
extends RefCounted
## Example game-layer visual catalogue. The framework (`VoxelVisualKit`) provides the generic
## `entity` / `effect` content types and Studio pages; this example game decides which visual
## definitions to seed (a stone sentinel using the shared golem model, a statue guardian, an
## arcane pulse, a looping aura and an impact spark burst). A real game (Erelia, Vaylora...)
## replaces this with its own enemy/equipment/feat visuals and gameplay.

const FX_ARCANE_PULSE := "arcane_pulse"
const FX_BLUE_AURA := "blue_aura"
const FX_HIT_SPARK := "hit_spark"
const ENTITY_GOLEM := "golem_sentinel"
const ENTITY_STATUE := "statue_guardian"


static func install(pack: VoxelContentPack, studio: VoxelStudio = null) -> void:
	if pack == null:
		return
	# Register the content types first, seed the game's definitions, then attach the Studio
	# pages so their lists already contain the seeded entries.
	VoxelVisualKit.install(pack)
	_seed_visuals(pack)
	if studio != null:
		VoxelVisualKit.install(pack, studio)


static func _seed_visuals(pack: VoxelContentPack) -> void:
	if pack.get_content_defs(VoxelVisualKit.EFFECT_TYPE).is_empty():
		pack.set_content_def(VoxelVisualKit.EFFECT_TYPE, FX_ARCANE_PULSE, {
			"name": "Onde arcane",
			"kind": "pulse",
			"color": [0.28, 0.82, 1.0, 0.9],
			"secondary_color": [0.62, 0.42, 1.0, 1.0],
			"size": 0.25,
			"end_size": 2.8,
			"lifetime": 0.9,
			"loop": false,
			"emissive_energy": 2.4,
			"light_enabled": true,
			"light_energy": 2.2,
			"light_range": 6.0,
			"description": "Onde d'énergie cyan/violette avec flash lumineux (exemple pulse).",
		})
		pack.set_content_def(VoxelVisualKit.EFFECT_TYPE, FX_BLUE_AURA, {
			"name": "Aura bleue",
			"kind": "pulse",
			"color": [0.2, 0.52, 1.0, 0.42],
			"secondary_color": [0.6, 0.85, 1.0, 1.0],
			"size": 0.75,
			"end_size": 1.45,
			"lifetime": 2.1,
			"loop": true,
			"emissive_energy": 1.2,
			"light_enabled": true,
			"light_energy": 0.7,
			"light_range": 3.5,
			"description": "Halo en boucle attaché à une entité visuelle (exemple aura).",
		})
		pack.set_content_def(VoxelVisualKit.EFFECT_TYPE, FX_HIT_SPARK, {
			"name": "Étincelles d'impact",
			"kind": "burst",
			"color": [1.0, 0.72, 0.25, 1.0],
			"secondary_color": [1.0, 0.86, 0.45, 1.0],
			"size": 0.35,
			"end_size": 0.1,
			"lifetime": 0.65,
			"loop": false,
			"particle_count": 28,
			"speed": 4.5,
			"gravity": 7.0,
			"spread": 78.0,
			"emissive_energy": 2.0,
			"description": "Burst de particules dorées (exemple burst).",
		})
	if pack.get_content_defs(VoxelVisualKit.ENTITY_TYPE).is_empty():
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
			"effect_id": FX_BLUE_AURA,
			"effect_offset": [0.0, 0.1, 0.0],
			"description": "Exemple d'entité visuelle générique (modèle golem partagé + aura). La gameplay reste au jeu.",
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
			"effect_id": FX_ARCANE_PULSE,
			"effect_offset": [0.0, 0.4, 0.0],
			"description": "Exemple d'entité sans animation mais avec effet d'aura.",
		})
	pack.invalidate()
