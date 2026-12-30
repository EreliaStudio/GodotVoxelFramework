class_name VoxelVisualKit
extends RefCounted
## Installs the framework's generic visual catalogue into a data-only content pack and
## Voxel Studio:
##   * content type `entity`  (folder `entities/`) — generic visual entity: shared model id,
##     scale, role -> animation mapping (idle/walk/run/attack/hurt/death), thresholds. No
##     gameplay stats and **no automatically attached effect**: games call
##     `VoxelVisualEffect.play(...)` explicitly when they want an effect. Erelia/Vaylora/game
##     modules add their own content types (`monster`, `feat`, `equipment`, ...) or extend the
##     runtime.
##   * content type `effect`  (folder `effects/`) — generic visual effect recipe: pulse sphere,
##     particle burst/continuous emission or animated model, color/emissive/light/duration...
##   * Two declarative VoxelCreatorSchemaPage pages (`entities`, `effects`) with live 3D
##     previews (`VoxelVisualPreview`) when a VoxelStudio is passed.
## Nothing is seeded by the framework itself: games decide which visual definitions to add
## (`pack.set_content_def`) and can ship/share them in their content packs. The example game
## seeds a golem/statue entity and three effects in `examples/mini_minecraft`.

const ENTITY_TYPE := "entity"
const EFFECT_TYPE := "effect"
const ENTITY_PAGE_ID := "entities"
const EFFECT_PAGE_ID := "effects"
const EFFECT_KINDS := ["pulse", "particles", "model"]
const EFFECT_KIND_LABELS := {"pulse": "Sphère additive (onde / flash)", "particles": "Particules (burst ou continu)", "model": "Modèle animé"}


## Registers the `entity`/`effect` content types on `pack` and (when `studio != null`) their
## creator pages. Safe to call again after Studio setup: existing types/pages are kept.
static func install(pack: VoxelContentPack, studio: VoxelStudio = null) -> bool:
	if pack == null:
		return false
	if not pack.has_content_type(ENTITY_TYPE):
		pack.register_content_type(entity_content_schema())
	if not pack.has_content_type(EFFECT_TYPE):
		pack.register_content_type(effect_content_schema())
	if studio != null:
		var existing: Array = studio.get_custom_content_page_ids()
		if not existing.has(ENTITY_PAGE_ID):
			studio.register_content_page(entity_page_spec())
		if not existing.has(EFFECT_PAGE_ID):
			studio.register_content_page(effect_page_spec())
	return true


static func _is_number(value) -> bool:
	return value is int or value is float


# ---------------------------------------------------------------------------
# Content type schemas / validators / builders
# ---------------------------------------------------------------------------

static func entity_content_schema() -> Dictionary:
	return {
		"id": ENTITY_TYPE,
		"folder": "entities",
		"label": "Entité visuelle",
		"plural": "Entités visuelles",
		"description": "Entité visuelle générique : modèle, échelle et animations par rôle. Aucun effet attaché automatiquement ; la gameplay reste dans le jeu.",
		"validate": func(data: Dictionary, pack: VoxelContentPack, _id: String) -> Array:
			return validate_entity(data, pack),
		"build": func(_pack: VoxelContentPack, id: String, data: Dictionary) -> Dictionary:
			return build_entity(id, data),
	}


static func effect_content_schema() -> Dictionary:
	return {
		"id": EFFECT_TYPE,
		"folder": "effects",
		"label": "Effet visuel",
		"plural": "Effets visuels",
		"description": "Effet visuel générique data-only : sphère pulse, particules burst/continues ou modèle animé, avec lumière optionnelle. Joué explicitement par le jeu.",
		"validate": func(data: Dictionary, pack: VoxelContentPack, _id: String) -> Array:
			return validate_effect(data, pack),
		"build": func(_pack: VoxelContentPack, id: String, data: Dictionary) -> Dictionary:
			return build_effect(id, data),
	}


static func validate_entity(data: Dictionary, pack: VoxelContentPack) -> Array:
	var errors: Array = []
	if str(data.get("name", "")).strip_edges() == "":
		errors.append("Le nom est obligatoire.")
	var model_id := str(data.get("model", "")).strip_edges()
	if model_id == "":
		errors.append("Un modèle est obligatoire.")
	elif pack != null and not pack.model_defs.has(model_id):
		errors.append("Modèle introuvable : %s." % model_id)
	var scale_value = data.get("scale", 1.0)
	if not _is_number(scale_value) or float(scale_value) <= 0.0:
		errors.append("L'échelle doit être un nombre strictement positif.")
	for field in ["animation_idle", "animation_walk", "animation_run", "animation_attack", "animation_hurt", "animation_death"]:
		var animation_id := str(data.get(field, "")).strip_edges()
		if animation_id != "" and pack != null and not pack.anim_defs.has(animation_id):
			errors.append("Animation introuvable (%s) : %s." % [field, animation_id])
	for field in ["walk_threshold", "run_threshold"]:
		if data.has(field) and (not _is_number(data[field]) or float(data[field]) < 0.0):
			errors.append("Seuil invalide (%s)." % field)
	return errors


static func validate_effect(data: Dictionary, pack: VoxelContentPack) -> Array:
	var errors: Array = []
	if str(data.get("name", "")).strip_edges() == "":
		errors.append("Le nom est obligatoire.")
	var kind := str(data.get("kind", "pulse"))
	if not EFFECT_KINDS.has(kind) and kind != "burst":
		errors.append("Type d'effet invalide : %s (attendu pulse, particles ou model)." % kind)
	var duration_value = data.get("duration", data.get("lifetime", 1.0))
	if not _is_number(duration_value) or float(duration_value) <= 0.0:
		errors.append("La durée doit être strictement positive.")
	for field in ["size", "end_size", "speed", "gravity", "spread", "emissive_energy", "light_energy", "light_range", "explosiveness"]:
		if data.has(field) and not _is_number(data[field]):
			errors.append("Valeur numérique invalide (%s)." % field)
	if data.has("explosiveness") and _is_number(data["explosiveness"]) and (float(data["explosiveness"]) < 0.0 or float(data["explosiveness"]) > 1.0):
		errors.append("L'explosivité doit être entre 0 et 1.")
	if data.has("particle_count"):
		var count_value = data["particle_count"]
		if not _is_number(count_value) or int(count_value) < 1 or int(count_value) > 4096:
			errors.append("Le nombre de particules doit être entre 1 et 4096.")
	var model_id := str(data.get("model_id", "")).strip_edges()
	if kind == "model" and model_id == "":
		errors.append("Un effet de type model requiert un model_id.")
	if model_id != "" and pack != null and not pack.model_defs.has(model_id):
		errors.append("Modèle introuvable : %s." % model_id)
	var animation_id := str(data.get("animation_id", "")).strip_edges()
	if animation_id != "" and pack != null and not pack.anim_defs.has(animation_id):
		errors.append("Animation introuvable : %s." % animation_id)
	for field in ["color", "secondary_color"]:
		if data.has(field) and not _valid_color(data[field]):
			errors.append("Couleur invalide (%s) : attendu [r,g,b] ou [r,g,b,a]." % field)
	return errors


static func _valid_color(value) -> bool:
	if value is Color:
		return true
	if not (value is Array) or value.size() < 3 or value.size() > 4:
		return false
	for component in value:
		if not _is_number(component):
			return false
	return true


static func build_entity(id: String, data: Dictionary) -> Dictionary:
	var result := data.duplicate(true)
	result["id"] = id
	result["name"] = str(data.get("name", id))
	result["model"] = str(data.get("model", ""))
	result["scale"] = float(data.get("scale", 1.0))
	for field in ["animation_idle", "animation_walk", "animation_run", "animation_attack", "animation_hurt", "animation_death"]:
		result[field] = str(data.get(field, "idle" if field == "animation_idle" else ""))
	result["walk_threshold"] = float(data.get("walk_threshold", 0.15))
	result["run_threshold"] = float(data.get("run_threshold", 4.0))
	result["description"] = str(data.get("description", ""))
	return result


static func build_effect(id: String, data: Dictionary) -> Dictionary:
	var result := data.duplicate(true)
	result["id"] = id
	result["name"] = str(data.get("name", id))
	var kind := str(data.get("kind", "pulse"))
	result["kind"] = "particles" if kind == "burst" else kind
	result["color"] = data.get("color", [0.35, 0.8, 1.0, 1.0])
	result["secondary_color"] = data.get("secondary_color", [1.0, 1.0, 1.0, 1.0])
	result["size"] = float(data.get("size", 0.5))
	result["end_size"] = float(data.get("end_size", 1.6))
	result["duration"] = float(data.get("duration", data.get("lifetime", 1.0)))
	result.erase("lifetime")
	result.erase("loop")
	result["particle_count"] = int(data.get("particle_count", 24))
	result["continuous"] = bool(data.get("continuous", false))
	result["explosiveness"] = float(data.get("explosiveness", 0.95))
	result["speed"] = float(data.get("speed", 3.0))
	result["gravity"] = float(data.get("gravity", 4.0))
	result["spread"] = float(data.get("spread", 70.0))
	result["emissive_energy"] = float(data.get("emissive_energy", 1.5))
	result["light_enabled"] = bool(data.get("light_enabled", false))
	result["light_energy"] = float(data.get("light_energy", 1.5))
	result["light_range"] = float(data.get("light_range", 4.0))
	result["model_id"] = str(data.get("model_id", ""))
	result["animation_id"] = str(data.get("animation_id", ""))
	result["spin"] = float(data.get("spin", 90.0))
	result["description"] = str(data.get("description", ""))
	return result


# ---------------------------------------------------------------------------
# Creator pages (declarative schema pages + live 3D previews)
# ---------------------------------------------------------------------------

static func entity_page_spec() -> Dictionary:
	return {
		"id": ENTITY_PAGE_ID,
		"title": "Entités",
		"tooltip": "Catalogue visuel générique : entités (modèle + échelle + animations par rôle)",
		"script": VoxelCreatorSchemaPage,
		"config": {
			"content_type": ENTITY_TYPE,
			"fields": [
				{"key": "model", "label": "Modèle", "type": "content_ref", "content": "model", "default": "golem", "section": "Visuel"},
				{"key": "scale", "label": "Échelle", "type": "float", "min": 0.05, "max": 10.0, "step": 0.05, "default": 1.0},
				{"key": "animation_idle", "label": "Animation — repos", "type": "content_ref", "content": "animation", "default": "idle", "empty_label": "(aucune)", "section": "Animations par rôle"},
				{"key": "animation_walk", "label": "Animation — marche", "type": "content_ref", "content": "animation", "default": "walk", "empty_label": "(aucune)"},
				{"key": "animation_run", "label": "Animation — course", "type": "content_ref", "content": "animation", "default": "", "empty_label": "(aucune)"},
				{"key": "animation_attack", "label": "Animation — attaque", "type": "content_ref", "content": "animation", "default": "", "empty_label": "(aucune)"},
				{"key": "animation_hurt", "label": "Animation — blessure", "type": "content_ref", "content": "animation", "default": "", "empty_label": "(aucune)"},
				{"key": "animation_death", "label": "Animation — mort", "type": "content_ref", "content": "animation", "default": "", "empty_label": "(aucune)"},
				{"key": "walk_threshold", "label": "Seuil marche (vitesse)", "type": "float", "min": 0.0, "max": 20.0, "step": 0.05, "default": 0.15, "section": "Déplacements"},
				{"key": "run_threshold", "label": "Seuil course (vitesse)", "type": "float", "min": 0.0, "max": 40.0, "step": 0.1, "default": 4.0},
				{"key": "description", "label": "Description", "type": "text", "default": "", "section": "Note"},
			],
			"hint": "Une entité visuelle = modèle partagé + échelle + animations par rôle. Aucun effet n'est attaché automatiquement : le jeu joue ses effets explicitement avec VoxelVisualEffect.play(...). La gameplay (PV, IA, équipement, feat board) s'ajoute dans le jeu, pas ici.",
			"default_name": "Nouvelle entité",
			"id_prefix": "entity",
			"preview": func(page, id: String, data: Dictionary) -> Control:
				return build_visual_preview(page, ENTITY_TYPE, id, data),
		},
	}


static func effect_page_spec() -> Dictionary:
	var kind_choices: Array = []
	for kind in EFFECT_KINDS:
		kind_choices.append({"id": kind, "label": str(EFFECT_KIND_LABELS.get(kind, kind))})
	return {
		"id": EFFECT_PAGE_ID,
		"title": "Effets",
		"tooltip": "Catalogue visuel générique : effets (pulse, particules burst/continues, modèle animé)",
		"script": VoxelCreatorSchemaPage,
		"config": {
			"content_type": EFFECT_TYPE,
			"fields": [
				{"key": "kind", "label": "Type d'effet", "type": "option", "choices": kind_choices, "default": "pulse", "section": "Forme"},
				{"key": "color", "label": "Couleur principale", "type": "color", "default": [0.35, 0.8, 1.0, 1.0]},
				{"key": "secondary_color", "label": "Couleur secondaire (particules)", "type": "color", "default": [1.0, 1.0, 1.0, 1.0]},
				{"key": "size", "label": "Taille initiale", "type": "float", "min": 0.01, "max": 20.0, "step": 0.05, "default": 0.5},
				{"key": "end_size", "label": "Taille finale", "type": "float", "min": 0.0, "max": 30.0, "step": 0.05, "default": 1.6},
				{"key": "duration", "label": "Durée par défaut (s)", "type": "float", "min": 0.05, "max": 30.0, "step": 0.05, "default": 1.0},
				{"key": "emissive_energy", "label": "Émission lumineuse", "type": "float", "min": 0.0, "max": 10.0, "step": 0.1, "default": 1.5, "section": "Rendu"},
				{"key": "particle_count", "label": "Particules", "type": "int", "min": 1, "max": 4096, "step": 1, "default": 24, "section": "Particules"},
				{"key": "continuous", "label": "Émission continue (sinon burst unique)", "type": "bool", "default": false},
				{"key": "explosiveness", "label": "Explosivité (burst, 0..1)", "type": "float", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.95},
				{"key": "speed", "label": "Vitesse", "type": "float", "min": 0.01, "max": 40.0, "step": 0.1, "default": 3.0},
				{"key": "gravity", "label": "Gravité", "type": "float", "min": -20.0, "max": 40.0, "step": 0.1, "default": 4.0},
				{"key": "spread", "label": "Ouverture (degrés)", "type": "float", "min": 0.0, "max": 180.0, "step": 1.0, "default": 70.0},
				{"key": "model_id", "label": "Modèle (type model)", "type": "content_ref", "content": "model", "default": "", "empty_label": "(aucun)"},
				{"key": "animation_id", "label": "Animation (type model)", "type": "content_ref", "content": "animation", "default": "", "empty_label": "(aucune)"},
				{"key": "spin", "label": "Rotation (deg/s, type model)", "type": "float", "min": -720.0, "max": 720.0, "step": 5.0, "default": 90.0},
				{"key": "light_enabled", "label": "Lumière dynamique", "type": "bool", "default": false, "section": "Lumière"},
				{"key": "light_energy", "label": "Énergie lumineuse", "type": "float", "min": 0.0, "max": 16.0, "step": 0.1, "default": 1.5},
				{"key": "light_range", "label": "Portée lumineuse", "type": "float", "min": 0.5, "max": 30.0, "step": 0.5, "default": 4.0},
				{"key": "description", "label": "Description", "type": "text", "default": "", "section": "Note"},
			],
			"hint": "Recettes visuelles déclaratives, jamais attachées automatiquement : le jeu appelle VoxelVisualEffect.play(parent, snapshot, id, P, R, S, P2, R2, S2, N) ou play_between(...) / spawn(...).",
			"default_name": "Nouvel effet",
			"id_prefix": "fx",
			"preview": func(page, id: String, data: Dictionary) -> Control:
				return build_visual_preview(page, EFFECT_TYPE, id, data),
		},
	}


static func build_visual_preview(page, content_type: String, id: String, data: Dictionary) -> Control:
	if page == null or page.pack == null:
		return Control.new()
	var snapshot: Dictionary = page.pack.build_snapshot(false)
	return VoxelVisualPreview.make("effect" if content_type == EFFECT_TYPE else "entity", snapshot, data, id)
