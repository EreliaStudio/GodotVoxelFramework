class_name MiniVoxelContent
extends RefCounted
## Example of game-defined content: a data-only "biome" content type and its custom creator
## page. Future games do the same in their own scripts: register a content type on the pack
## (folders + validation + optional builder) and register a page (declarative schema page or
## a custom VoxelCreatorPage subclass) on VoxelCreator / VoxelStudio.

const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")

const BIOME_TYPE := "biome"
const BIOME_PAGE_ID := "biomes"
const WEATHER_LABELS := {"clear": "Dégagé", "rain": "Pluie", "snow": "Neige"}


static func install(pack: VoxelContentPack, studio: VoxelStudio = null) -> void:
	if pack == null:
		return
	if not pack.has_content_type(BIOME_TYPE):
		pack.register_content_type(biome_content_schema())
	_seed_biomes(pack)
	MiniVoxelCampfire.install(pack)
	if studio != null:
		studio.register_content_page(biome_page_spec())


static func biome_content_schema() -> Dictionary:
	return {
		"id": BIOME_TYPE,
		"folder": "biomes",
		"label": "Biome",
		"plural": "Biomes",
		"description": "Biome de jeu (exemple de contenu custom data-only).",
		"validate": func(data: Dictionary, pack: VoxelContentPack, _id: String) -> Array:
			return validate_biome(data, pack),
		"build": func(_pack: VoxelContentPack, id: String, data: Dictionary) -> Dictionary:
			return {
				"id": id,
				"name": str(data.get("name", id)),
				"temperature": float(data.get("temperature", 0.0)),
				"humidity": float(data.get("humidity", 0.0)),
				"weather": str(data.get("weather", "clear")),
				"surface_voxel": str(data.get("surface_voxel", "")),
				"grass_tint": data.get("grass_tint", [0.42, 0.72, 0.35, 1.0]),
				"tree_density": int(data.get("tree_density", 0)),
				"hostile": bool(data.get("hostile", false)),
				"description": str(data.get("description", "")),
			},
	}


static func biome_page_spec() -> Dictionary:
	return {
		"id": BIOME_PAGE_ID,
		"title": "Biomes",
		"tooltip": "Contenu custom du jeu de démo : biomes (page déclarative VoxelCreatorSchemaPage)",
		"script": VoxelCreatorSchemaPage,
		"config": {
			"content": biome_content_schema(),
			"fields": [
				{"key": "temperature", "label": "Température (-1..1)", "type": "float", "min": -1.0, "max": 1.0, "step": 0.05, "default": 0.4},
				{"key": "humidity", "label": "Humidité (0..1)", "type": "float", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.5},
				{"key": "weather", "label": "Météo", "type": "option", "choices": [
					{"id": "clear", "label": "Dégagé"},
					{"id": "rain", "label": "Pluie"},
					{"id": "snow", "label": "Neige"},
				], "default": "clear"},
				{"key": "surface_voxel", "label": "Voxel de surface", "type": "content_ref", "content": "voxel", "default": "grass"},
				{"key": "grass_tint", "label": "Teinte de l'herbe", "type": "color", "default": [0.42, 0.72, 0.35, 1.0]},
				{"key": "tree_density", "label": "Densité d'arbres", "type": "int", "min": 0, "max": 64, "default": 12},
				{"key": "hostile", "label": "Hostile", "type": "bool", "default": false},
				{"key": "description", "label": "Description", "type": "text", "default": ""},
			],
			"hint": "Exemple de page custom fournie par le jeu : ajoutez vos propres types de contenu avec VoxelContentPack.register_content_type() puis enregistrez une page sur VoxelCreator / VoxelStudio.",
			"open_tooltip": "Ouvrir un biome",
			"new_tooltip": "Nouveau biome",
			"duplicate_tooltip": "Dupliquer le biome",
			"delete_tooltip": "Supprimer le biome",
			"default_name": "Nouveau biome",
			"id_prefix": "biome",
			"preview": func(page, id: String, data: Dictionary) -> Control:
				return build_biome_preview(page, id, data),
		},
	}


static func validate_biome(data: Dictionary, pack: VoxelContentPack) -> Array:
	var errors: Array = []
	if str(data.get("name", "")).strip_edges() == "":
		errors.append("Le nom est obligatoire.")
	var temperature := float(data.get("temperature", 0.0))
	if temperature < -1.0 or temperature > 1.0:
		errors.append("La température doit être entre -1 et 1.")
	var humidity := float(data.get("humidity", 0.0))
	if humidity < 0.0 or humidity > 1.0:
		errors.append("L'humidité doit être entre 0 et 1.")
	var density := int(data.get("tree_density", 0))
	if density < 0 or density > 64:
		errors.append("La densité d'arbres doit être entre 0 et 64.")
	var surface := str(data.get("surface_voxel", ""))
	if surface != "" and not pack.voxel_defs.has(surface):
		errors.append("Voxel de surface introuvable : %s." % surface)
	var weather := str(data.get("weather", "clear"))
	if not WEATHER_LABELS.has(weather):
		errors.append("Météo invalide : %s." % weather)
	return errors


static func _seed_biomes(pack: VoxelContentPack) -> void:
	if not pack.get_content_defs(BIOME_TYPE).is_empty():
		return
	pack.set_content_def(BIOME_TYPE, "meadow", {
		"name": "Prairie",
		"temperature": 0.4,
		"humidity": 0.55,
		"weather": "clear",
		"surface_voxel": "grass",
		"grass_tint": [0.42, 0.72, 0.35, 1.0],
		"tree_density": 14,
		"hostile": false,
		"description": "Prairie tempérée du plateau de départ, quelques arbres épars.",
	})
	pack.set_content_def(BIOME_TYPE, "forest", {
		"name": "Forêt",
		"temperature": 0.2,
		"humidity": 0.82,
		"weather": "rain",
		"surface_voxel": "grass",
		"grass_tint": [0.24, 0.5, 0.26, 1.0],
		"tree_density": 48,
		"hostile": false,
		"description": "Forêt dense et humide, sous la pluie.",
	})
	pack.set_content_def(BIOME_TYPE, "desert", {
		"name": "Désert",
		"temperature": 0.95,
		"humidity": 0.08,
		"weather": "clear",
		"surface_voxel": "sand",
		"grass_tint": [0.86, 0.74, 0.44, 1.0],
		"tree_density": 0,
		"hostile": true,
		"description": "Étendues de sable brûlantes, aucun couvert végétal.",
	})
	pack.invalidate()


static func build_biome_preview(page, id: String, data: Dictionary) -> Control:
	var root := MarginContainer.new()
	root.add_theme_constant_override("margin_left", 24)
	root.add_theme_constant_override("margin_right", 24)
	root.add_theme_constant_override("margin_top", 58)
	root.add_theme_constant_override("margin_bottom", 24)
	var box := Ui.vbox(10)
	root.add_child(box)
	var swatch := ColorRect.new()
	swatch.color = VoxelContentPack.color_of(data.get("grass_tint", [0.42, 0.72, 0.35, 1.0]))
	swatch.custom_minimum_size = Vector2(0, 170)
	box.add_child(swatch)
	box.add_child(Ui.title(str(data.get("name", id))))
	var surface_id := str(data.get("surface_voxel", ""))
	var surface_name := surface_id
	if page != null and page.pack != null and page.pack.voxel_defs.has(surface_id):
		surface_name = str(page.pack.voxel_defs[surface_id].get("name", surface_id))
	box.add_child(Ui.muted("Surface : %s  ·  Météo : %s" % [surface_name, str(WEATHER_LABELS.get(str(data.get("weather", "clear")), "?"))]))
	box.add_child(Ui.muted("Température %.2f  ·  Humidité %.2f  ·  Arbres %d  ·  %s" % [
		float(data.get("temperature", 0.0)),
		float(data.get("humidity", 0.0)),
		int(data.get("tree_density", 0)),
		"Hostile" if bool(data.get("hostile", false)) else "Paisible",
	]))
	var description := Ui.wrapped_muted(str(data.get("description", "")))
	box.add_child(description)
	box.add_child(Ui.divider())
	box.add_child(Ui.wrapped_muted("Aperçu généré par la fonction `preview` de la page custom (id : %s)." % id))
	return root
