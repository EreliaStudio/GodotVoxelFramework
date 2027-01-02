extends SceneTree
## Extensibility tests: generic custom content types in VoxelContentPack (storage,
## validation, builders, snapshot, hash/zip, reload), VoxelCreator custom page registry,
## VoxelCreatorPage lifecycle, VoxelCreatorSchemaPage declarative CRUD/field types,
## VoxelStudio.register_content_page and the demo game "Biomes" example.

var _passed := 0
var _failed := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[ext] ok   ", label)
	else:
		_failed += 1
		print("[ext] FAIL ", label)


func _remove_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in dir.get_directories():
		_remove_dir_recursive(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _initialize() -> void:
	call_deferred("_run")


func _biome_schema(validator: Callable, builder: Callable) -> Dictionary:
	return {
		"id": "biome",
		"folder": "biomes",
		"label": "Biome",
		"plural": "Biomes",
		"description": "Test custom content type",
		"validate": validator,
		"build": builder,
	}


func _run() -> void:
	var test_dir := "user://test_pack_ext"
	_remove_dir_recursive(test_dir)
	var pack := VoxelContentPack.load_or_create(test_dir)
	_check(pack.has_content_type("voxel") and pack.get_content_type_schema("voxel").get("folder", "") == "voxels", "built-in content types are exposed through the generic content API")
	_check(pack.get_content_type_ids().slice(0, 7) == ["material", "shape", "collision_shape", "voxel", "part", "model", "animation"], "generic type ids list built-ins before custom types")
	_check(pack.has_content("voxel", "grass") and not pack.get_content_def("voxel", "missing").size() > 0, "generic content lookup works on built-in definitions")
	_check(pack.build_content("shape", "slab") is VoxelShape and pack.build_content("part", "body") is VoxelModelPart, "build_content returns C++ resources for built-in types")
	_check(pack.validate_content_entry("voxel", "grass").is_empty() and pack.validate_content_entry("voxel", "nope").size() == 1, "validate_content_entry works for built-ins")
	_check(pack.validate_content_type("voxel").is_empty() and pack.get_content_defs("unknown").is_empty(), "validate_content_type works for built-ins and unknown types return empty")

	# Generic translation catalog: locale JSON files, auto-added keys, std::format placeholders.
	_remove_dir_recursive("user://test_pack_ext_i18n")
	VoxelTranslations.key_mode = true
	var i18n_pack := VoxelContentPack.load_or_create("user://test_pack_ext_i18n")
	_check(i18n_pack.translations.ensure_keys(["ui.title", "ui.greeting"]) == 4 and FileAccess.file_exists("user://test_pack_ext_i18n/locales/fr.json") and FileAccess.file_exists("user://test_pack_ext_i18n/locales/en.json"), "translation catalog auto-adds missing keys to fr.json and en.json")
	_check(not i18n_pack.translations.ensure_key("ui.title") and i18n_pack.translations.has_key("ui.greeting") and i18n_pack.translations.missing_locales_for("ui.title").is_empty(), "translation catalog does not duplicate existing keys")
	i18n_pack.translations.set_translation("ui.title", "fr", "Bonjour")
	i18n_pack.translations.set_translation("ui.title", "en", "Hello")
	i18n_pack.translations.set_translation("ui.greeting", "fr", "Bonjour {0}, {1} fois")
	i18n_pack.translations.set_translation("ui.greeting", "en", "Hello {0}, {1} times")
	_check(i18n_pack.translations.resolve("ui.title", "fr") == "Bonjour" and i18n_pack.translations.resolve("ui.title", "en") == "Hello" and i18n_pack.translations.resolve("ui.missing", "fr") == "ui.missing", "translation catalog resolves locales and falls back to keys")
	_check(i18n_pack.translations.format_key("ui.greeting", "fr", ["Vaylora", 3]) == "Bonjour Vaylora, 3 fois" and i18n_pack.translations.format_key("ui.greeting", "en", ["Vaylora", 3]) == "Hello Vaylora, 3 times" and VoxelTranslations.format_template("{{literal}} {1}-{0}", ["A", "B"]) == "{literal} B-A", "translation catalog formats std::format-style positional placeholders and escaped braces")
	i18n_pack.voxel_defs["grass"]["name"] = "content.voxel.grass.name"
	i18n_pack.save()
	_check(i18n_pack.translations.has_key("content.voxel.grass.name") and i18n_pack.translations.get_text("content.voxel.grass.name", "fr") == "", "key-mode pack save auto-adds referenced display keys with empty values")
	i18n_pack.translations.set_translation("content.voxel.grass.name", "fr", "Herbe")
	i18n_pack.translations.set_translation("content.voxel.grass.name", "en", "Grass")
	_check(i18n_pack.content_display_name(i18n_pack.voxel_defs["grass"], "grass", "fr") == "Herbe" and i18n_pack.content_display_name(i18n_pack.voxel_defs["grass"], "grass", "en") == "Grass", "content_display_name resolves built-in name keys through the translation catalog per locale")
	var generated_name_key := i18n_pack.make_content_display_name("voxel", "grass_new", "Voxel 2")
	var copied_name_key := i18n_pack.make_content_display_name("voxel", "grass_copy", "Herbe copie", "content.voxel.grass.name")
	_check(generated_name_key == "content.voxel.grass_new.name" and i18n_pack.translations.has_key(generated_name_key) and i18n_pack.translations.get_text(generated_name_key, "fr") == "" and copied_name_key == "content.voxel.grass_copy.name" and i18n_pack.translations.get_text(copied_name_key, "fr") == "Herbe" and i18n_pack.translations.get_text(copied_name_key, "en") == "Grass", "make_content_display_name generates and ensures new keys in key mode and copies translations for duplicates")
	var i18n_reloaded := VoxelContentPack.new()
	i18n_reloaded.load_dir("user://test_pack_ext_i18n")
	_check(i18n_reloaded.translations.get_text("ui.title", "en") == "Hello" and i18n_reloaded.translations.get_text("ui.greeting", "fr") == "Bonjour {0}, {1} fois", "translation catalogs survive reload from locales/*.json")
	VoxelTranslations.key_mode = false
	_remove_dir_recursive("user://test_pack_ext_i18n")

	# ------------------------------------------------------------------
	# 1. Custom content type registration + generic CRUD/validation/build.
	# ------------------------------------------------------------------
	var validator_calls := [0]
	var builder_calls := [0]
	var validate_biome := func(data: Dictionary, p: VoxelContentPack, _id: String) -> Array:
		validator_calls[0] += 1
		var errors: Array = []
		if str(data.get("name", "")).strip_edges() == "":
			errors.append("nom manquant")
		if float(data.get("temperature", 0.0)) > 1.0:
			errors.append("température hors limites")
		var surface := str(data.get("surface_voxel", ""))
		if surface != "" and not p.voxel_defs.has(surface):
			errors.append("voxel de surface inconnu")
		return errors
	var build_biome := func(_p: VoxelContentPack, id: String, data: Dictionary) -> Dictionary:
		builder_calls[0] += 1
		return {"built": id, "temperature": float(data.get("temperature", 0.0))}
	var schema := _biome_schema(validate_biome, build_biome)
	_check(pack.register_content_type(schema), "register_content_type registers a game-defined custom content type")
	_check(pack.has_content_type("biome") and pack.get_content_type_ids().has("biome") and pack.get_content_type_schema("biome").get("folder", "") == "biomes", "custom content type is listed with its folder metadata")
	_check(not pack.register_content_type(schema), "duplicate custom content type registration is rejected")
	_check(not pack.register_content_type({"id": "voxel", "folder": "other"}) and not pack.register_content_type({"id": "bad id", "folder": "bad"}), "built-in ids and invalid type ids cannot be re-registered")
	_check(not pack.register_content_type({"id": "clash", "folder": "voxels"}) and not pack.register_content_type({"id": "evil", "folder": "../evil"}), "built-in folder collision and unsafe folder paths are rejected")
	_check(not pack.register_content_type({"id": "bad1", "folder": "bad1s", "validate": "nope"}) and not pack.register_content_type({"id": "bad2", "folder": "bad2s", "build": 42}), "non-callable validate/build hooks are rejected")

	var created := pack.create_content("biome", "biome", {"name": "Prairie", "temperature": 0.4, "surface_voxel": "grass", "weather": "clear"})
	_check(created == "biome" and pack.has_content("biome", "biome") and pack.get_content_def("biome", "biome").get("name", "") == "Prairie", "create_content stores a new custom definition with default values")
	var second := pack.create_content("biome", "biome", {"name": "Forêt", "temperature": 0.2, "surface_voxel": "grass"})
	var third := pack.create_content("biome", "marsh", {})
	_check(second == "biome_2" and third == "marsh" and pack.get_content_def("biome", "marsh").get("name", "") == "Marsh", "create_content generates unique ids and names unnamed definitions")
	_check(not pack.set_content_def("biome", "", {"name": "x"}) and not pack.set_content_def("unknown", "x", {"name": "x"}), "set_content_def rejects invalid type/id")
	_check(pack.set_content_def("biome", "custom", {"name": "Custom", "temperature": 0.1}) and pack.get_content_def("biome", "custom").get("id", "") == "custom", "set_content_def stores a definition and forces its id")
	var copy_id := pack.duplicate_content("biome", "biome", "copie")
	_check(copy_id == "biome_copie" and pack.get_content_def("biome", copy_id).get("name", "") == "Prairie (copie)" and pack.get_content_def("biome", copy_id).get("id", "") == copy_id, "duplicate_content deep-copies a definition with a new id and name")
	_check(pack.next_content_id("biome", "biome") == "biome_3" and pack.create_content("unknown", "x") == "", "next_content_id and invalid type creation behave consistently")
	_check(pack.get_content_defs("biome").has("biome_2") and pack.get_content_def("biome", "missing").is_empty(), "get_content_defs returns live definitions and missing lookups return empty")

	# Validation hook.
	var biome_errors := pack.validate_content_type("biome")
	_check(biome_errors.is_empty() and validator_calls[0] > 0, "custom validator runs during validate_content_type and passes valid entries")
	pack.set_content_def("biome", "bad", {"name": "", "temperature": 2.0, "surface_voxel": "unknown_voxel"})
	var entry_errors := pack.validate_content_entry("biome", "bad")
	var all_errors := pack.validate()
	_check(entry_errors.size() == 3 and entry_errors.has("nom manquant") and entry_errors.has("température hors limites") and entry_errors.has("voxel de surface inconnu"), "validate_content_entry returns custom validator errors")
	var prefixed_ok := false
	for error in all_errors:
		if str(error) == "Biome bad : nom manquant":
			prefixed_ok = true
	_check(prefixed_ok, "pack.validate() includes prefixed custom content errors")
	var type_errors := pack.validate_content_type("biome")
	_check(type_errors.has("Biome bad : température hors limites") and pack.validate_content_entry("biome", "missing").size() == 1, "validate_content_type prefixes errors and missing entries are reported")
	pack.set_content_def("biome", "bad", {"name": "Valide", "temperature": 0.5})
	_check(pack.validate_content_entry("biome", "bad").is_empty() and pack.validate_content_type("biome").is_empty() and pack.validate().is_empty(), "fixing a custom definition clears its validation errors")

	# Builder + snapshot.
	var built = pack.build_content("biome", "biome")
	_check(built is Dictionary and built.get("built", "") == "biome" and builder_calls[0] >= 1, "build_content uses the registered build callable")
	var snapshot := pack.build_snapshot(true)
	var custom_snapshot: Dictionary = snapshot.get("custom", {})
	_check(custom_snapshot.has("biome") and custom_snapshot["biome"].get("biome", {}).get("built", "") == "biome" and snapshot.has("registry"), "build_snapshot exposes custom content under snapshot.custom")
	_check(pack.delete_content("biome", "bad") and not pack.delete_content("biome", "bad") and not pack.has_content("biome", "bad"), "delete_content removes a definition and reports missing entries")

	# ------------------------------------------------------------------
	# 2. Persistence, hash/zip and generic file helpers.
	# ------------------------------------------------------------------
	pack.save()
	var biome_file := test_dir.path_join("biomes/biome.json")
	var custom_file := test_dir.path_join("biomes/custom.json")
	_check(FileAccess.file_exists(biome_file) and FileAccess.file_exists(custom_file), "custom definitions are persisted in their folder as JSON files")
	pack.delete_content("biome", "custom")
	pack.save()
	_check(not FileAccess.file_exists(custom_file), "saving removes JSON files of deleted custom definitions")
	var hash_before := pack.content_hash()
	pack.set_content_def("biome", "biome", {"name": "Prairie", "temperature": 0.45, "surface_voxel": "grass"})
	pack.save()
	var hash_after := pack.content_hash()
	_check(hash_before != hash_after and hash_after.length() == 64, "custom content participates in the pack content hash")
	var zip_path := "user://test_pack_ext.zip"
	_check(pack.export_zip(zip_path), "pack exports custom content to zip")
	var reader := ZIPReader.new()
	var zip_ok := reader.open(zip_path) == OK
	var zip_files: PackedStringArray = reader.get_files() if zip_ok else PackedStringArray()
	_check(zip_ok and zip_files.has("biomes/biome.json") and zip_files.has("pack.json"), "exported zip contains custom content folders")
	if zip_ok:
		reader.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(zip_path))

	var reloaded := VoxelContentPack.new()
	reloaded.load_dir(test_dir)
	reloaded.register_content_type(schema)
	_check(reloaded.has_content_type("biome") and reloaded.get_content_defs("biome").keys().size() == pack.get_content_defs("biome").keys().size(), "registering a type after load_dir reads its existing folder")
	_check(float(reloaded.get_content_def("biome", "biome").get("temperature", 0.0)) == 0.45 and reloaded.get_content_def("biome", "biome_2").get("name", "") == "Forêt", "reloaded custom definitions keep their data")
	var pre_registered := VoxelContentPack.new()
	_check(pre_registered.register_content_type(schema), "type can be registered before loading a pack")
	pre_registered.load_dir(test_dir)
	_check(pre_registered.get_content_defs("biome").keys().size() == reloaded.get_content_defs("biome").keys().size(), "registering before load_dir also reads the custom folder")

	_check(pack.write_json_file("extra/config.json", {"hello": "world"}) and pack.read_json_file("extra/config.json").get("hello", "") == "world", "generic write_json_file/read_json_file helpers store custom JSON files")
	var png_ok := pack.write_png_file("textures/custom_icon.png", Image.create(4, 4, false, Image.FORMAT_RGBA8))
	_check(png_ok and FileAccess.file_exists(test_dir.path_join("textures/custom_icon.png")), "generic write_png_file helper stores custom images in the pack")
	_check(not pack.write_json_file("../escape.json", {}) and pack.read_json_file("../escape.json").is_empty() and not pack.write_png_file("../escape.png", Image.create(2, 2, false, Image.FORMAT_RGBA8)), "generic file helpers reject unsafe relative paths")
	_check(pack.unregister_content_type("biome") and not pack.has_content_type("biome") and not pack.unregister_content_type("voxel") and not pack.unregister_content_type("biome"), "unregister_content_type removes custom types only")

	# ------------------------------------------------------------------
	# 3. VoxelCreator custom page registry + VoxelCreatorPage lifecycle.
	# ------------------------------------------------------------------
	_remove_dir_recursive("user://test_pack_ext_pages")
	var page_pack := VoxelContentPack.load_or_create("user://test_pack_ext_pages")
	var creator := VoxelCreator.new()
	root.add_child(creator)
	var fixture_script: Script = preload("res://tests/custom_page_fixture.gd")
	_check(creator._nav_row != null and creator._nav_row.name == "PageNav" and creator._page_label != null and creator._nav_row.get_child_count() == 1, "creator header hosts the grouped page navigation bar")
	_check(creator._group_buttons.has("assets") and creator._group_buttons["assets"] is Button and creator._group_buttons["assets"].get_node_or_null("GroupMenu") is PopupMenu and str(creator._group_buttons["assets"].text).begins_with("Visuels"), "built-in pages share the Visuels group rendered as a menu")
	var initial_groups := creator.get_page_groups()
	_check(initial_groups.size() == 1 and str(initial_groups[0]["id"]) == "assets" and str(initial_groups[0]["title"]) == "Visuels" and (initial_groups[0]["pages"] as Array).size() == 7, "get_page_groups exposes the built-in group and its pages")
	_check(creator.register_page({"id": "notes", "title": "Notes du jeu", "script": fixture_script, "config": {"tag": "demo"}, "order": 20}), "register_page accepts a custom VoxelCreatorPage script before setup")
	_check(creator.get_page("notes") != null and creator.get_page_ids().has("notes") and creator._group_buttons.has("game") and creator._group_buttons["game"] is Button and str(creator._group_buttons["game"].text) == "Jeu" and creator._nav_row.get_child_count() == 2, "a custom page without group joins the Jeu single-page group button")
	_check(not creator.register_page({"id": "notes", "script": fixture_script}), "duplicate page ids are rejected")
	_check(not creator.register_page({"id": "shape", "script": fixture_script}), "built-in page ids cannot be overridden")
	_check(not creator.register_page({"id": "", "script": fixture_script}) and not creator.register_page({"id": "no_impl", "title": "X"}), "invalid page descriptors are rejected")
	_check(not creator.register_page({"id": "bad_script", "script": "res://does_not_exist.gd"}) and not creator.register_page({"id": "bad_factory", "factory": 3}), "unloadable scripts and non-callable factories are rejected")
	var notes_page: VoxelCreatorPage = creator.get_page("notes")
	_check(str(notes_page.page_config.get("tag", "")) == "demo" and notes_page.page_id == "notes", "configure() receives the descriptor config and page_id is assigned")
	_check(notes_page.build_count == 0, "page UI is built lazily on first setup")
	creator.setup(page_pack)
	_check(notes_page.prepare_count == 1 and notes_page.build_count == 0, "setup() calls prepare_pack on all registered pages before opening the active page")
	creator.open_page("notes")
	_check(creator.current_page_id == "notes" and creator.get_active_page() == notes_page and notes_page.visible, "open_page activates the custom page")
	_check(notes_page.build_count == 1 and notes_page.shown_count == 1 and notes_page.label.text.contains("Custom notes"), "custom page _build_page/refresh/on_shown run once and receive the pack")
	_check((creator._group_buttons["game"] as Button).button_pressed and str(creator._page_label.text) == "Notes du jeu", "open_page highlights the active group button and shows the active page title")
	var dirty_events: Array = []
	creator.dirty_changed.connect(func(is_dirty): dirty_events.append(is_dirty))
	notes_page.notify_changed("Message custom", true)
	_check(creator.dirty and dirty_events.has(true) and str(creator._message_label.text) == "Message custom", "VoxelCreatorPage.notify_changed marks the creator dirty and shows the message")
	var saved_count := [0]
	creator.pack_saved.connect(func(_p): saved_count[0] += 1)
	_check(creator.save_pack() and saved_count[0] == 1 and not creator.dirty, "save_pack() saves the pack from a custom page context")
	creator.open_page("shape")
	_check(notes_page.hidden_count == 1 and not notes_page.visible, "switching pages hides the custom page via on_hidden")
	creator.open_page("notes")
	_check(notes_page.build_count == 1 and notes_page.shown_count == 2 and notes_page.refresh_count == 2, "reopening a custom page refreshes without rebuilding its UI")

	# Register after setup with a factory callable + ordering + explicit single-page group.
	var factory_calls := [0]
	var factory_page := [null]
	var factory := func(_spec: Dictionary) -> Control:
		factory_calls[0] += 1
		var made := VoxelCreatorPage.new()
		made.add_child(VoxelCreatorUi.label("Factory page", "BodyLabel"))
		factory_page[0] = made
		return made
	_check(creator.register_page({"id": "quick", "title": "Quick", "factory": factory, "order": 10}), "register_page accepts a factory callable after setup")
	_check(factory_calls[0] == 1 and creator.get_page("quick") != null and creator._group_buttons["game"] is Button and creator._group_buttons["game"].get_node_or_null("GroupMenu") is PopupMenu and str(creator._group_buttons["game"].text).begins_with("Jeu") and creator._nav_row.get_child_count() == 2, "factory page is instantiated once and the Jeu group becomes a menu")
	_check(creator.register_page({"id": "home", "title": "Accueil", "script": fixture_script, "order": -10, "group": "home", "group_title": "Accueil", "group_order": 0}), "register_page accepts explicit group metadata (single-page direct group)")
	_check(creator._group_buttons.has("home") and creator._group_buttons["home"] is Button and creator._nav_row.get_child_count() == 3 and creator._nav_row.get_child(0) == creator._group_buttons["home"], "single-page group with lower group_order renders first as a direct button")
	_check(creator.get_page_ids() == ["home", "material", "shape", "collision_shape", "voxel", "part", "model", "animation", "quick", "notes"], "custom pages are sorted by page order around built-ins")
	var group_ids: Array = []
	for group in creator.get_page_groups():
		group_ids.append(str(group["id"]))
	_check(group_ids == ["home", "assets", "game"], "get_page_groups orders groups by group_order then registration")
	var specs := creator.get_page_specs()
	_check(specs.size() == 10 and specs[0]["id"] == "home" and str(specs[0]["group"]) == "home" and bool(specs[1]["builtin"]) and str(specs[1]["group"]) == "assets" and not bool(specs[8]["builtin"]) and str(specs[8]["group"]) == "game", "get_page_specs exposes builtin/custom and group metadata")
	creator.open_page("quick")
	_check(creator.get_active_page() == factory_page[0] and factory_page[0].visible and notes_page.hidden_count == 2, "factory page opens through the same lifecycle")
	_check((creator._group_buttons["game"] as Button).button_pressed and str(creator._page_label.text) == "Quick", "opening a page from a menu group updates the active state")
	var game_popup: PopupMenu = (creator._group_buttons["game"] as Button).get_node("GroupMenu") as PopupMenu
	creator._populate_group_menu("game", game_popup)
	_check(game_popup.item_count == 2 and str(game_popup.get_item_metadata(0)) == "quick" and str(game_popup.get_item_metadata(1)) == "notes" and game_popup.is_item_checked(0) and not game_popup.is_item_checked(1), "group popup lists its pages in page order with the active page checked")
	creator._on_group_menu_pressed(1, game_popup)
	_check(creator.current_page_id == "notes" and str(creator._page_label.text) == "Notes du jeu", "selecting a group popup entry opens that page")
	creator.open_page("quick")
	var quick_group_button := creator._group_buttons["game"] as Button
	quick_group_button.pressed.emit()
	_check(quick_group_button.button_pressed and game_popup.visible, "clicking a multi-page group button opens its popup menu and keeps the group highlighted")
	game_popup.hide()
	creator._sync_nav_state()
	creator.open_page("quick")
	_check(not creator.unregister_page("shape") and creator.unregister_page("notes") and creator.get_page("notes") == null and creator._group_buttons["game"] is Button and creator._nav_row.get_child_count() == 3, "unregister_page removes custom pages but refuses built-ins and keeps remaining group pages")
	var groups_after_unregister := creator.get_page_groups()
	_check(groups_after_unregister.size() == 3 and (groups_after_unregister[2]["pages"] as Array).size() == 1 and str((groups_after_unregister[2]["pages"] as Array)[0]["id"]) == "quick", "removing a page updates its group contents")
	_check(creator.unregister_page("quick") and not creator._group_buttons.has("game") and creator._nav_row.get_child_count() == 2 and creator.current_page_id != "quick" and not creator.unregister_page("quick"), "removing the last page of a group removes the group button and falls back to a built-in page")
	_check(creator.unregister_page("home") and creator._nav_row.get_child_count() == 1 and creator.get_page_groups().size() == 1, "removing the single-page home group restores only the built-in group")
	_check(creator.register_page({"id": "notes", "title": "Notes", "script": fixture_script}), "a removed custom page id can be registered again")
	creator.queue_free()
	await process_frame

	# ------------------------------------------------------------------
	# 4. Declarative VoxelCreatorSchemaPage (all field types + CRUD).
	# ------------------------------------------------------------------
	_remove_dir_recursive("user://test_pack_ext_schema")
	var schema_pack := VoxelContentPack.load_or_create("user://test_pack_ext_schema")
	var schema_creator := VoxelCreator.new()
	root.add_child(schema_creator)
	var preview_calls := [0]
	var quest_validate := func(data: Dictionary, p: VoxelContentPack, _id: String) -> Array:
		var errors: Array = []
		if str(data.get("name", "")).strip_edges() == "":
			errors.append("nom requis")
		if int(data.get("reward", 0)) < 0:
			errors.append("récompense négative")
		var target := str(data.get("target_voxel", ""))
		if target != "" and not p.voxel_defs.has(target):
			errors.append("voxel cible inconnu")
		return errors
	var quest_build := func(_p: VoxelContentPack, id: String, data: Dictionary) -> Dictionary:
		return {"id": id, "reward": int(data.get("reward", 0)), "kind": str(data.get("kind", "gather"))}
	var quest_schema := {
		"id": "quest",
		"folder": "quests",
		"label": "Quête",
		"plural": "Quêtes",
		"validate": quest_validate,
		"build": quest_build,
	}
	var preview_fn := func(_page, _id: String, _data: Dictionary) -> Control:
		preview_calls[0] += 1
		return ColorRect.new()
	var quest_page_spec := {
		"id": "quests",
		"title": "Quêtes",
		"script": VoxelCreatorSchemaPage,
		"config": {
			"content": quest_schema,
			"fields": [
				{"key": "reward", "label": "Récompense", "type": "int", "min": -10, "max": 999, "default": 5},
				{"key": "difficulty", "label": "Difficulté", "type": "float", "min": 0.0, "max": 10.0, "step": 0.5, "default": 1.5},
				{"key": "repeatable", "label": "Répétable", "type": "bool", "default": true},
				{"key": "active", "label": "Active", "type": "bool", "default": false},
				{"key": "tint", "label": "Couleur", "type": "color", "default": [0.2, 0.3, 0.4, 1.0]},
				{"key": "position", "label": "Position", "type": "vec3", "default": [1, 2, 3], "step": 0.5},
				{"key": "target_voxel", "label": "Voxel cible", "type": "content_ref", "content": "voxel", "default": "grass"},
				{"key": "kind", "label": "Type", "type": "option", "choices": [{"id": "gather", "label": "Récolte"}, {"id": "build", "label": "Construction"}], "default": "gather"},
				{"key": "description", "label": "Description", "type": "text", "default": "..."},
			],
			"preview": preview_fn,
			"default_name": "Nouvelle quête",
			"id_prefix": "quest",
		},
	}
	_check(schema_creator.register_page(quest_page_spec), "VoxelCreatorSchemaPage descriptor registers")
	schema_creator.setup(schema_pack)
	_check(schema_pack.has_content_type("quest") and schema_pack.get_content_type_schema("quest").get("folder", "") == "quests", "schema page prepare_pack registers its custom content type on the pack")
	schema_creator.open_page("quests")
	var quest_page: VoxelCreatorSchemaPage = schema_creator.get_page("quests")
	_check(quest_page != null and quest_page.is_built and quest_page.content_type == "quest" and quest_page._field_nodes.size() == 10, "schema page builds all declared fields plus the automatic name field")
	_check(quest_page._field_nodes.has("name") and quest_page._field_nodes["kind"]["type"] == "option" and quest_page._field_nodes["target_voxel"]["type"] == "content_ref", "field descriptors are converted into typed controls")
	var voxel_ref_option: OptionButton = quest_page._field_nodes["target_voxel"]["node"]
	_check(voxel_ref_option.item_count == schema_pack.voxel_defs.size() + 1, "content_ref options list target content definitions plus the empty choice")
	var selection_events: Array = []
	var data_events := [0]
	quest_page.selection_changed.connect(func(id): selection_events.append(id))
	quest_page.data_changed.connect(func(_id, _data): data_events[0] += 1)
	quest_page._on_new()
	var quests: Dictionary = schema_pack.get_content_defs("quest")
	_check(quests.size() == 1 and quests.has("quest") and quest_page.get_selected_id() == "quest", "_on_new creates a definition and selects it")
	var quest: Dictionary = quests.get("quest", {})
	_check(quest.get("name", "") == "Nouvelle quête" and int(quest.get("reward", -1)) == 5 and is_equal_approx(float(quest.get("difficulty", 0.0)), 1.5), "new definition receives field defaults and default name")
	_check(bool(quest.get("repeatable", false)) and not bool(quest.get("active", true)) and quest.get("target_voxel", "") == "grass" and quest.get("kind", "") == "gather" and quest.get("description", "") == "...", "bool, content_ref, option and text defaults are stored")
	_check((quest.get("tint", []) as Array).size() == 4 and is_equal_approx(float(quest["tint"][2]), 0.4) and quest.get("position", []) == [1.0, 2.0, 3.0], "color and vec3 defaults are stored as JSON arrays")
	_check(schema_creator.dirty and schema_creator._status_label.text == "✓ Pack valide" and quest_page._validation_label.text == "✓ Valide", "creating a custom entry marks the creator dirty and validates clean")
	_check(preview_calls[0] >= 1 and quest_page._preview_host.get_child_count() == 1, "schema page preview callable is called and its Control is hosted")
	var quest_popup: PopupMenu = quest_page._document_bar.open_button.get_popup()
	quest_page._document_bar._populate(quest_popup)
	_check(not ("_list_box" in quest_page) and quest_page._document_bar != null and selection_events.has("quest") and quest_popup.item_count == 1 and quest_popup.get_item_text(0) == "Nouvelle quête" and quest_popup.is_item_checked(0), "schema page has no left list; new entry emits selection_changed and appears checked in the Ouvrir menu")

	_check(quest_page.set_field_value("reward", 42.4) and int(quests["quest"]["reward"]) == 42, "int field edit coerces and stores an integer")
	_check(quest_page.set_field_value("difficulty", 2.25) and is_equal_approx(float(quests["quest"]["difficulty"]), 2.25), "float field edit stores a float")
	_check(quest_page.set_field_value("repeatable", false) and not bool(quests["quest"]["repeatable"]), "bool field edit stores a bool")
	var tint_value: Variant = Color(0.5, 0.6, 0.7, 1.0)
	_check(quest_page.set_field_value("tint", tint_value) and is_equal_approx(float(quests["quest"]["tint"][0]), 0.5) and is_equal_approx(float(quests["quest"]["tint"][2]), 0.7), "color field edit stores a JSON RGBA array")
	_check(quest_page.set_field_value("position", Vector3(4, 5, 6)) and quests["quest"]["position"] == [4.0, 5.0, 6.0], "vec3 field edit stores an XYZ array")
	_check(quest_page.set_field_value("kind", "build") and quests["quest"]["kind"] == "build" and quest_page.set_field_value("target_voxel", "stone") and quests["quest"]["target_voxel"] == "stone", "option and content_ref field edits store ids")
	_check(quest_page.set_field_value("description", "Aller au village") and quests["quest"]["description"] == "Aller au village", "text field edit stores multi-line text")
	_check(int((quest_page._field_nodes["reward"]["node"] as SpinBox).value) == 42 and VoxelCreatorUi.option_value(quest_page._field_nodes["kind"]["node"]) == "build", "edited values are reflected in their controls")
	_check(int((quest_page._field_nodes["position"]["spins"][2] as SpinBox).value) == 6, "vec3 controls reflect stored values")
	_check(data_events[0] >= 8 and not quest_page.set_field_value("unknown_field", 1), "field edits emit data_changed and unknown fields are rejected")

	_check(quest_page.set_field_value("name", "") and schema_pack.validate_content_entry("quest", "quest").has("nom requis"), "empty name triggers the custom validator error")
	_check(quest_page._validation_label.text.contains("erreur") and schema_pack.validate().has("Quête quest : nom requis"), "schema page and pack validation report custom errors")
	_check(quest_page.set_field_value("target_voxel", "does_not_exist") and schema_pack.validate_content_entry("quest", "quest").has("voxel cible inconnu"), "stale content_ref values are reported by the validator")
	_check(VoxelCreatorUi.option_value(quest_page._field_nodes["target_voxel"]["node"]) == "does_not_exist", "stale content_ref value stays visible in the option list")
	quest_page.set_field_value("target_voxel", "grass")
	quest_page.set_field_value("name", "Trouver le village")
	_check(schema_pack.validate_content_entry("quest", "quest").is_empty() and quest_page._validation_label.text == "✓ Valide", "fixing custom fields clears validation errors")
	quest_page._document_bar._populate(quest_popup)
	_check(quest_popup.item_count == 1 and quest_popup.get_item_text(0) == "Trouver le village", "renaming updates the document-bar menu entry label")

	quest_page._on_duplicate()
	var duplicate_id := quest_page.get_selected_id()
	_check(duplicate_id == "quest_copie" and quests.size() == 2 and quests[duplicate_id]["name"] == "Trouver le village (copie)" and quests[duplicate_id]["reward"] == 42, "_on_duplicate deep-copies the selected definition and selects the copy")
	quest_page._document_bar._populate(quest_popup)
	_check(preview_calls[0] >= 2 and quest_popup.item_count == 2, "duplicating refreshes the document-bar menu and preview")
	quest_page._on_delete()
	_check(quests.size() == 1 and not quests.has("quest_copie") and quest_page.get_selected_id() == "quest", "_on_delete removes the selected entry and selects the next one")
	quest_page._on_delete()
	_check(schema_pack.get_content_defs("quest").is_empty() and quest_page.get_selected_id() == "" and quest_page._delete_button.disabled, "deleting the last entry leaves an empty disabled state")
	quest_page._on_new()
	schema_pack.build_snapshot(true)
	_check(schema_creator.save_pack() and FileAccess.file_exists("user://test_pack_ext_schema/quests/quest.json"), "saving persists schema-page definitions under the custom folder")
	var quest_built = schema_pack.build_content("quest", "quest")
	_check(quest_built is Dictionary and quest_built.get("reward", -1) == 5, "schema page content uses its registered builder")
	var reloaded_quests := VoxelContentPack.new()
	reloaded_quests.load_dir("user://test_pack_ext_schema")
	reloaded_quests.register_content_type(quest_schema)
	_check(reloaded_quests.get_content_defs("quest").has("quest") and reloaded_quests.get_content_def("quest", "quest").get("name", "") == "Nouvelle quête", "schema page definitions survive save/reload")
	schema_creator.queue_free()
	await process_frame

	# ------------------------------------------------------------------
	# 5. VoxelStudio custom content pages + demo "Biomes" example.
	# ------------------------------------------------------------------
	_remove_dir_recursive("user://test_pack_ext_studio")
	var studio_pack := VoxelContentPack.load_or_create("user://test_pack_ext_studio")
	var studio := VoxelStudio.new()
	root.add_child(studio)
	studio.setup(studio_pack, studio_pack.build_snapshot(true))
	var recipe_validate := func(data: Dictionary, _p: VoxelContentPack, _id: String) -> Array:
		return [] if str(data.get("name", "")).strip_edges() != "" else ["nom requis"]
	var recipe_page_spec := {
		"id": "recipes",
		"title": "Recettes",
		"script": VoxelCreatorSchemaPage,
		"config": {
			"content": {"id": "recipe", "folder": "recipes", "label": "Recette", "plural": "Recettes", "validate": recipe_validate},
			"fields": [{"key": "output", "label": "Sortie", "type": "string", "default": "planks"}],
			"default_name": "Nouvelle recette",
			"id_prefix": "recipe",
		},
	}
	_check(studio.register_content_page(recipe_page_spec), "studio.register_content_page registers a custom page before the content document exists")
	_check(not studio.register_content_page(recipe_page_spec) and not studio.register_content_page({"id": "shape", "script": fixture_script}), "studio rejects duplicate and built-in page ids")
	_check(studio.get_custom_content_page_ids() == ["recipes"] and studio.get_pack_editor() != null, "studio exposes registered custom page ids and builds the content document")
	var studio_editor := studio.get_pack_editor()
	_check(studio_editor.get_page("recipes") != null and studio_pack.has_content_type("recipe") and studio_pack.get_content_type_schema("recipe").get("folder", "") == "recipes", "custom page is attached to the embedded creator and registers its content type on the pack")
	studio_editor.open_page("recipes")
	var recipe_page: VoxelCreatorSchemaPage = studio_editor.get_page("recipes")
	recipe_page._on_new()
	_check(studio_pack.get_content_defs("recipe").size() == 1 and studio_editor.dirty and bool(studio.get_open_documents()[0].get("dirty", false)), "editing custom content marks the studio content tab dirty")
	studio.open_studio()
	await process_frame
	_check(studio.is_open() and studio.get_active_document_id() == "pack" and studio_editor.get_active_page() == recipe_page, "studio opens on the content document with the custom page state kept")
	studio.close_studio()
	await process_frame
	var extra_page := {"id": "recipes_extra", "title": "Recettes +", "script": VoxelCreatorSchemaPage, "config": {"content_type": "recipe", "fields": [{"key": "output", "type": "string"}]}}
	_check(studio.register_content_page(extra_page) and studio_editor.get_page("recipes_extra") != null and studio_editor.get_page_ids().has("recipes_extra"), "studio.register_content_page adds a page after the content document exists")
	_check(studio.unregister_content_page("recipes_extra") and studio_editor.get_page("recipes_extra") == null and not studio.unregister_content_page("recipes_extra"), "studio.unregister_content_page removes the page and clears its tab")
	_check(studio.open_prefab_document("") and studio.get_active_prefab_editor() != null, "custom content pages do not disturb prefab documents in the studio")
	_check(studio.open_content_document() == studio_editor and studio.is_open() and studio.get_active_document_id() == "pack" and studio_editor.visible, "open_content_document switches from a prefab tab back to the content document and returns the pack editor")
	studio.close_studio()
	await process_frame
	studio.queue_free()
	await process_frame

	# Demo game example: custom "biome" type + declarative "Biomes" page.
	_remove_dir_recursive("user://test_pack_ext_demo")
	var demo_pack := VoxelContentPack.load_or_create("user://test_pack_ext_demo")
	var demo_studio := VoxelStudio.new()
	root.add_child(demo_studio)
	demo_studio.setup(demo_pack, demo_pack.build_snapshot(true))
	MiniVoxelContent.install(demo_pack, demo_studio)
	_check(demo_pack.has_content_type("biome") and demo_pack.get_content_defs("biome").size() == 3, "demo custom content registers the biome type and seeds three biomes")
	_check(demo_pack.get_content_defs("biome").has("meadow") and demo_pack.get_content_defs("biome").has("forest") and demo_pack.get_content_defs("biome").has("desert"), "demo biomes use stable ids")
	demo_studio.open_studio()
	await process_frame
	var demo_editor := demo_studio.get_pack_editor()
	_check(demo_editor.get_page("biomes") != null and demo_editor.get_page_ids().has("biomes"), "demo Biomes page is registered in the studio content document")
	demo_editor.open_page("biomes")
	var biomes_page: VoxelCreatorSchemaPage = demo_editor.get_page("biomes")
	_check(biomes_page != null and biomes_page.get_selected_id() == "desert" and biomes_page._preview_host.get_child_count() == 1, "demo Biomes page selects a biome and renders its custom preview")
	biomes_page.select_entry("meadow")
	_check(biomes_page.get_selected_id() == "meadow" and biomes_page._preview_host.get_child_count() == 1, "selecting another biome refreshes the custom preview")
	_check(biomes_page.set_field_value("tree_density", 20) and int(demo_pack.get_content_def("biome", "meadow").get("tree_density", 0)) == 20, "demo biome fields are editable")
	_check(biomes_page.set_field_value("name", "") and not demo_pack.validate_content_entry("biome", "meadow").is_empty(), "demo biome validator flags an empty name")
	biomes_page.set_field_value("name", "Prairie")
	_check(demo_pack.validate_content_entry("biome", "meadow").is_empty() and demo_pack.validate().is_empty(), "demo pack validates after fixing the biome")
	demo_editor.save_pack()
	_check(FileAccess.file_exists("user://test_pack_ext_demo/biomes/meadow.json"), "saving the demo pack persists custom biomes")
	var demo_snapshot := demo_pack.build_snapshot(true)
	_check(demo_snapshot.get("custom", {}).get("biome", {}).get("meadow", {}).get("tree_density", -1) == 20, "demo biome builder appears in the snapshot custom section")
	demo_studio.close_studio()
	await process_frame
	demo_studio.queue_free()
	await process_frame

	# Cleanup test directories.
	_remove_dir_recursive(test_dir)
	_remove_dir_recursive("user://test_pack_ext_pages")
	_remove_dir_recursive("user://test_pack_ext_schema")
	_remove_dir_recursive("user://test_pack_ext_studio")
	_remove_dir_recursive("user://test_pack_ext_demo")

	print("[ext] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[ext] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
