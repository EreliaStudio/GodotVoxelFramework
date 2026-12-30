class_name MiniVoxelVisuals
extends RefCounted
## Example game-layer visual catalogue. The framework (`VoxelVisualKit`) provides the generic
## `entity` / `effect` content types and Studio pages; this example game decides which visual
## definitions to seed. Entities are pure visuals (shared model + animations, no attached
## effect); effects are played explicitly by game code, e.g. a moving arcane wisp/trail via
## `VoxelVisualEffect.play(...)`, an impact particle burst or a one-shot pulse.

const FX_ARCANE_PULSE := "arcane_pulse"
const FX_HIT_SPARK := "hit_spark"
const FX_ARCANE_TRAIL := "arcane_trail"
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
			"duration": 0.9,
			"emissive_energy": 2.4,
			"light_enabled": true,
			"light_energy": 2.2,
			"light_range": 6.0,
			"description": "Onde d'énergie cyan/violette avec flash lumineux (exemple pulse one-shot).",
		})
		pack.set_content_def(VoxelVisualKit.EFFECT_TYPE, FX_HIT_SPARK, {
			"name": "Étincelles d'impact",
			"kind": "particles",
			"color": [1.0, 0.72, 0.25, 1.0],
			"secondary_color": [1.0, 0.86, 0.45, 1.0],
			"size": 0.35,
			"end_size": 0.1,
			"duration": 0.65,
			"particle_count": 28,
			"continuous": false,
			"explosiveness": 0.95,
			"speed": 4.5,
			"gravity": 7.0,
			"spread": 78.0,
			"emissive_energy": 2.0,
			"description": "Burst de particules dorées (exemple effet de particules ponctuel).",
		})
		pack.set_content_def(VoxelVisualKit.EFFECT_TYPE, FX_ARCANE_TRAIL, {
			"name": "Traînée de wisp arcanique",
			"kind": "particles",
			"color": [0.3, 0.8, 1.0, 1.0],
			"secondary_color": [0.45, 0.92, 1.0, 1.0],
			"size": 0.22,
			"end_size": 0.08,
			"duration": 1.8,
			"particle_count": 36,
			"continuous": true,
			"explosiveness": 0.0,
			"speed": 0.35,
			"gravity": 0.0,
			"spread": 35.0,
			"emissive_energy": 2.2,
			"light_enabled": true,
			"light_energy": 1.2,
			"light_range": 3.5,
			"description": "Émission continue de particules : jouée en déplacement de P à P2 via VoxelVisualEffect.play(...).",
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
			"description": "Exemple d'entité visuelle sans animation : le jeu peut jouer un effet à sa position quand il le souhaite.",
		})
	pack.invalidate()
