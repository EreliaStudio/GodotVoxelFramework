extends SceneTree
## Generic visual entity catalogue tests (visual effects are not part of the framework for
## now): VoxelVisualKit entity content type/validator/builder/page, data-only save/reload,
## pure VoxelVisualEntity runtime (free key -> animation dictionary, velocity mapping,
## strict missing-key error, shared cache, subclass hook, no attached effects), 3D preview,
## Studio page CRUD and the mini-game example entities.

var _passed := 0
var _failed := 0


class HookEntity extends VoxelVisualEntity:
	var hook_calls: int = 0
	var last_model: String = ""

	func _on_definition_applied(p_def: Dictionary, _p_snapshot: Dictionary) -> void:
		hook_calls += 1
		last_model = str(p_def.get("model", ""))


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[visual] ok   ", label)
	else:
		_failed += 1
		print("[visual] FAIL ", label)


func _initialize() -> void:
	call_deferred("_run")


func _remove_dir(path: String) -> void:
	var abs_path := ProjectSettings.globalize_path(path)
	var dir := DirAccess.open(abs_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(abs_path.path_join(file_name))
	for sub in dir.get_directories():
		_remove_dir(path.path_join(sub))
	DirAccess.remove_absolute(abs_path)


func _run() -> void:
	var pack_dir := "user://test_visual_pack"
	var studio_dir := "user://test_visual_studio"
	_remove_dir(pack_dir)
	_remove_dir(studio_dir)
	var pack := VoxelContentPack.load_or_create(pack_dir)
	var hash_before := VoxelContentPack.hash_directory(ProjectSettings.globalize_path(pack_dir))

	# ------------------------------------------------------------------
	# 1. Entity catalogue: types, example seeds, validation, snapshot, pack IO.
	# ------------------------------------------------------------------
	_check(VoxelVisualKit.install(pack), "VoxelVisualKit installs on a content pack")
	_check(pack.has_content_type("entity") and pack.get_content_type_schema("entity").get("folder", "") == "entities", "visual kit registers the generic entity data-only content type")
	_check(not pack.has_content_type("effect") and not pack.get_content_type_schema("effect").size() > 0, "visual effects are not registered anymore")
	_check(not ResourceLoader.exists("res://addons/voxel_framework/runtime/visual/voxel_visual_effect.gd"), "the VoxelVisualEffect runtime/file was removed from the framework")
	MiniVoxelVisuals.install(pack)
	_check(pack.get_content_defs("entity").size() == 2 and pack.get_content_defs("entity").has(MiniVoxelVisuals.ENTITY_GOLEM) and pack.get_content_defs("entity").has(MiniVoxelVisuals.ENTITY_STATUE), "example game seeds 2 pure visual entities with stable ids")
	var golem_def: Dictionary = pack.get_content_defs("entity")[MiniVoxelVisuals.ENTITY_GOLEM]
	var golem_anims: Dictionary = golem_def.get("animations", {})
	_check(not golem_def.has("effect_id") and not golem_def.has("effect_offset") and not golem_def.has("aura"), "entities carry no pre-attached effect/aura fields")
	_check(golem_anims.get("idle", "") == "idle" and golem_anims.get("walk", "") == "walk" and golem_anims.get("run", "") == "walk" and not golem_def.has("animation_idle") and not golem_def.has("animation_walk"), "seeded entity animations use a free key -> animation dictionary (no hardcoded animation fields)")
	_check(pack.validate_content_entry("entity", MiniVoxelVisuals.ENTITY_GOLEM).is_empty() and pack.validate_content_entry("entity", MiniVoxelVisuals.ENTITY_STATUE).is_empty() and pack.validate().is_empty(), "seeded entities and the whole pack validate")

	# Explicit runtime test definitions.
	pack.set_content_def("entity", "test_entity", {"name": "Test Entity", "model": "golem", "scale": 2.0, "animations": {"idle": "idle", "walk": "walk", "danse": "walk"}, "walk_threshold": 0.2, "run_threshold": 5.0})
	pack.set_content_def("entity", "test_static", {"name": "Static Entity", "model": "statue", "scale": 1.0, "animations": {}})

	# Validation failures.
	_check(not pack.validate_content_entry("entity", "").is_empty(), "missing entity id is rejected by pack validation")
	pack.set_content_def("entity", "bad_entity", {"name": "", "model": "unknown_model", "scale": -1.0, "animations": {"idle": "no_such_anim", "": "walk", "broken": ""}, "effect_id": "legacy_field"})
	var bad_entity_errors := pack.validate_content_entry("entity", "bad_entity")
	var bad_entity_text := " | ".join(bad_entity_errors)
	_check(bad_entity_errors.size() >= 6 and bad_entity_text.contains("nom") and bad_entity_text.contains("Modèle introuvable") and bad_entity_text.contains("Animation introuvable") and bad_entity_text.contains("Clé d'animation vide") and bad_entity_text.contains("Animation manquante") and bad_entity_text.contains("échelle"), "entity validator reports name/model/scale/map key/animation errors")
	_check(not bad_entity_text.contains("effet") and not bad_entity_text.contains("aura") and not bad_entity_text.contains("legacy_field"), "entity validator ignores legacy effect fields (no effect feature)")
	pack.delete_content("entity", "bad_entity")

	var snapshot: Dictionary = pack.build_snapshot(true)
	var custom: Dictionary = snapshot.get("custom", {})
	_check(custom.has("entity") and custom["entity"].has("test_entity") and not custom.has("effect"), "snapshot carries entity definitions in custom section and no effect section")
	_check(str(custom["entity"]["test_entity"].get("model", "")) == "golem" and is_equal_approx(float(custom["entity"]["test_entity"].get("scale", 0.0)), 2.0) and not custom["entity"]["test_entity"].has("effect_id"), "built entity definitions contain model/scale/animations only")
	_check(custom["entity"]["test_entity"].get("animations", {}) is Dictionary and custom["entity"]["test_entity"]["animations"].get("idle", "") == "idle" and custom["entity"]["test_entity"]["animations"].get("danse", "") == "walk", "built entity keeps the typed key -> animation dictionary")
	var legacy_fields_removed := true
	for legacy_field in ["animation_idle", "animation_walk", "animation_run", "animation_attack", "animation_hurt", "animation_death"]:
		if custom["entity"]["test_entity"].has(legacy_field) or custom["entity"]["test_entity"].has(legacy_field):
			legacy_fields_removed = false
	_check(legacy_fields_removed, "built entity drops all legacy hardcoded animation fields")

	# Save/reload as data-only pack files.
	pack.save()
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(pack_dir).path_join("entities/test_entity.json")) and not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(pack_dir).path_join("effects")), "entities are saved as data-only JSON in entities/ and no effects folder is created")
	var hash_after := VoxelContentPack.hash_directory(ProjectSettings.globalize_path(pack_dir))
	_check(hash_after != hash_before and VoxelContentPack.hash_directory(ProjectSettings.globalize_path(pack_dir)) == hash_after, "content hash changes deterministically when entities are added")
	var reloaded := VoxelContentPack.new()
	VoxelVisualKit.install(reloaded)
	reloaded.load_dir(ProjectSettings.globalize_path(pack_dir))
	_check(reloaded.get_content_defs("entity").has("test_entity") and reloaded.validate().is_empty() and not reloaded.has_content_type("effect"), "a fresh pack reloads entities from disk and validates")
	var snapshot2: Dictionary = reloaded.build_snapshot(true)
	custom = snapshot2.get("custom", {})

	# ------------------------------------------------------------------
	# 2. VoxelVisualEntity runtime: pure visual, free animation keys, hook, cache.
	# ------------------------------------------------------------------
	var holder := Node3D.new()
	root.add_child(holder)
	var shared_cache: Dictionary = {}
	var entity := VoxelVisualEntity.new()
	holder.add_child(entity)
	var keys_seen: Array = []
	entity.animation_changed.connect(func(key, _anim): keys_seen.append(key))
	var entity_ok := entity.setup_from_snapshot(snapshot2, "test_entity", shared_cache)
	_check(entity_ok and entity.entity_id == "test_entity" and entity.model_instance != null, "VoxelVisualEntity builds its shared model from a snapshot entity definition")
	_check(is_equal_approx(entity.model_instance.scale.x, 2.0) and is_equal_approx(entity.get_visual_scale(), 2.0), "entity definition scale is applied to the model instance")
	_check(entity.current_animation_key == "idle" and entity.model_instance.current_animation_id == "idle" and entity.has_animation("danse"), "entity auto-plays the idle key and exposes the free animation keys")
	_check(entity.get("aura_effect") == null and entity.get_child_count() == 1, "visual entity owns only its model child (no attached effect)")
	_check(shared_cache.has("@material:body"), "entity models reuse the shared mesh/material cache")
	entity.set_move_velocity(Vector3(0.0, 0.0, 0.0))
	_check(entity.current_animation_key == "idle" and keys_seen == ["idle"], "zero velocity keeps the idle key without restarting it")
	entity.set_move_velocity(Vector3(1.5, 0.0, 0.0))
	_check(entity.current_animation_key == "walk" and entity.model_instance.current_animation_id == "walk" and keys_seen == ["idle", "walk"], "walking velocity selects the walk key and emits animation_changed")
	var key_events_before := keys_seen.size()
	entity.set_move_velocity(Vector3(1.8, 0.0, 0.0))
	_check(keys_seen.size() == key_events_before, "same key updates are stable (no restart spam)")
	entity.set_move_velocity(Vector3(8.0, 0.0, 0.0))
	_check(entity.current_animation_key == "walk" and not entity.has_animation("run"), "run falls back to walk when no run key is mapped")
	_check(entity.play_animation("danse") and entity.current_animation_key == "danse" and entity.model_instance.current_animation_id == "walk" and keys_seen == ["idle", "walk", "danse"], "custom animation keys play their mapped animation and emit animation_changed")
	_check(not entity.play_animation("attack"), "missing animation key logs an error and returns false")
	_check(entity.get_animation_id("danse") == "walk" and entity.get_animation_id("missing") == "", "animation id lookup resolves keys and returns empty for unknown keys")
	_check(not entity.setup_from_snapshot(snapshot2, "missing_entity") and entity.model_instance == null and entity.definition.is_empty(), "unknown entity id clears the entity cleanly")

	var hook := HookEntity.new()
	holder.add_child(hook)
	var hook_ok := hook.setup_from_snapshot(snapshot2, "test_entity", shared_cache)
	_check(hook_ok and hook.hook_calls == 1 and hook.last_model == "golem" and hook.get_child_count() == 1, "subclasses receive _on_definition_applied after the model is built, with no hidden effect node")

	var static_entity := VoxelVisualEntity.new()
	holder.add_child(static_entity)
	var static_ok := static_entity.setup_from_snapshot(snapshot2, "test_static")
	_check(static_ok and static_entity.model_instance != null and static_entity.current_animation_key == "" and not static_entity.has_animation("idle"), "entity without animations still builds its model")
	_check(not static_entity.set_move_velocity(Vector3(2.0, 0.0, 0.0)), "entity without mapped animations gracefully refuses velocity playback")
	entity.queue_free()
	hook.queue_free()
	static_entity.queue_free()

	# ------------------------------------------------------------------
	# 3. Visual preview + Studio Entités page + example content.
	# ------------------------------------------------------------------
	var preview_entity := VoxelVisualPreview.make("entity", snapshot2, custom["entity"]["test_entity"], "test_entity")
	preview_entity.size = Vector2(420, 320)
	root.add_child(preview_entity)
	await process_frame
	var preview_entity_ok := false
	if preview_entity.stage != null and preview_entity.stage.get_content_root() != null and preview_entity.stage.get_content_root().get_child_count() == 1:
		for child in preview_entity.stage.get_content_root().get_children():
			if child is VoxelVisualEntity and (child as VoxelVisualEntity).model_instance != null and (child as VoxelVisualEntity).get_child_count() == 1:
				preview_entity_ok = true
	_check(preview_entity_ok, "entity preview stage hosts only the visual entity/model (no hidden effect)")
	_check(preview_entity.info_label != null and preview_entity.info_label.text.contains("Test Entity") and not preview_entity.info_label.text.contains("effet"), "entity preview overlays the definition name without any effect label")
	preview_entity.queue_free()

	var studio_pack := VoxelContentPack.load_or_create(studio_dir)
	MiniVoxelVisuals.install(studio_pack)
	var studio := VoxelStudio.new()
	root.add_child(studio)
	studio.setup(studio_pack, studio_pack.build_snapshot(true))
	MiniVoxelVisuals.install(studio_pack, studio)
	_check(studio.get_custom_content_page_ids() == ["entities"], "visual kit registers only the Entités page on VoxelStudio (no Effets page)")
	studio.open_studio()
	await process_frame
	var editor: VoxelCreator = studio.get_pack_editor()
	_check(editor.get_page("entities") != null and editor.get_page("effects") == null, "embedded creator exposes Entités and no Effets page")
	editor.open_page("entities")
	await process_frame
	var entity_page: VoxelCreatorSchemaPage = editor.get_page("entities")
	_check(entity_page != null and studio_pack.get_content_defs("entity").has(entity_page.get_selected_id()), "entity page lists and selects seeded visual entities")
	_check(not ("_list_box" in entity_page) and entity_page._document_bar != null and entity_page._document_bar.open_button.tooltip_text == "Ouvrir une entité", "entity page has no left list and opens entities from the document bar")
	var entity_popup: PopupMenu = entity_page._document_bar.open_button.get_popup()
	entity_page._document_bar._populate(entity_popup)
	_check(entity_popup.item_count == 2 and entity_popup.get_item_text(0) == "Sentinelle de pierre" and entity_popup.get_item_text(1) == "Gardien de pierre", "Ouvrir une entité menu lists the entity definitions")
	_check(not entity_page._field_nodes.has("effect_id") and not entity_page._field_nodes.has("effect_offset"), "entity page has no effect/aura fields")
	_check(entity_page._field_nodes.has("animations") and entity_page._field_nodes["animations"]["type"] == "map" and not entity_page._field_nodes.has("animation_idle") and not entity_page._field_nodes.has("animation_walk"), "entity page edits animations through a generic key -> animation map field")
	await process_frame
	_check(entity_page._preview_host != null and entity_page._preview_host.get_child_count() == 1 and entity_page._preview_host.get_child(0) is VoxelVisualPreview, "entity page renders the 3D VoxelVisualPreview for the selected entity")
	entity_page.select_entry("statue_guardian")
	await process_frame
	var statue_prev: VoxelVisualPreview = entity_page._preview_host.get_child(0) as VoxelVisualPreview if entity_page._preview_host.get_child_count() > 0 else null
	_check(statue_prev != null and statue_prev.preview_id == "statue_guardian", "selecting another entity refreshes its preview")
	_check(entity_page.set_field_value("scale", 0.8) and is_equal_approx(float(studio_pack.get_content_def("entity", "statue_guardian").get("scale", 0.0)), 0.8), "entity fields edit the data-only definition")
	_check(entity_page.set_field_value("animations", {"idle": "idle", "danse": "walk"}) and (studio_pack.get_content_def("entity", "statue_guardian").get("animations", {}) as Dictionary).get("danse", "") == "walk", "animation map edits store a free key -> animation dictionary")
	var map_row_buttons_ok := true
	for row_variant in entity_page._field_nodes["animations"]["rows"]:
		var remove_button: Button = (row_variant as Dictionary).get("remove_button", null)
		if remove_button == null or remove_button.text != "" or remove_button.icon == null or remove_button.tooltip_text != "Retirer":
			map_row_buttons_ok = false
	_check(entity_page._field_nodes["animations"]["rows"].size() == 2 and map_row_buttons_ok, "map field rebuilds one editor row per animation key with icon-only trash remove buttons")
	entity_page._on_map_add("animations")
	_check((studio_pack.get_content_def("entity", "statue_guardian").get("animations", {}) as Dictionary).has("cle"), "map field add button inserts a new key row")
	_check(not studio_pack.validate_content_entry("entity", "statue_guardian").is_empty(), "entity validation rejects an empty animation value in the map")
	entity_page.set_field_value("animations", {})
	_check(studio_pack.validate_content_entry("entity", "statue_guardian").is_empty(), "entity validation accepts an empty animations dictionary")
	_check(entity_page.set_field_value("name", "") and not studio_pack.validate_content_entry("entity", "statue_guardian").is_empty(), "entity page validation rejects empty names")
	entity_page.set_field_value("name", "Gardien de pierre")
	_check(studio_pack.validate_content_entry("entity", "statue_guardian").is_empty(), "entity page validation passes after fixing")
	entity_page._on_new()
	_check(studio_pack.get_content_defs("entity").size() == 3, "visual entity page supports CRUD creation")
	studio.close_studio()
	await process_frame
	studio.queue_free()
	holder.queue_free()
	await process_frame
	_remove_dir(pack_dir)
	_remove_dir(studio_dir)

	print("[visual] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[visual] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
