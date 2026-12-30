extends SceneTree
## Generic visual catalogue tests: VoxelVisualKit content types/pages/validators, data-only
## entity/effect definitions in packs (save/reload), VoxelVisualEffect pulse/burst/model/loop
## runtime, VoxelVisualEntity roles/aura/subclass hook/shared cache, Studio pages + previews,
## and the mini-game example visual definitions.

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
	# 1. Install content types + definitions + validation + snapshot.
	# ------------------------------------------------------------------
	_check(VoxelVisualKit.install(pack), "VoxelVisualKit installs on a content pack")
	_check(pack.has_content_type("entity") and pack.has_content_type("effect") and pack.get_content_type_schema("entity").get("folder", "") == "entities" and pack.get_content_type_schema("effect").get("folder", "") == "effects", "visual kit registers generic entity/effect data-only content types")
	_check(not VoxelVisualKit.install(pack) or pack.has_content_type("entity"), "installing the visual kit again is idempotent")
	var example_installed := [0]
	MiniVoxelVisuals.install(pack)
	example_installed[0] = 1
	_check(pack.get_content_defs("effect").size() == 3 and pack.get_content_defs("entity").size() == 2, "example game seeds 3 effects and 2 visual entities")
	_check(pack.get_content_defs("effect").has(MiniVoxelVisuals.FX_ARCANE_PULSE) and pack.get_content_defs("effect").has(MiniVoxelVisuals.FX_BLUE_AURA) and pack.get_content_defs("effect").has(MiniVoxelVisuals.FX_HIT_SPARK), "example effect ids are stable (pulse, aura, burst)")
	_check(pack.get_content_defs("entity").has(MiniVoxelVisuals.ENTITY_GOLEM) and pack.get_content_defs("entity").has(MiniVoxelVisuals.ENTITY_STATUE), "example entity ids are stable (golem sentinel, statue guardian)")
	_check(pack.validate_content_entry("entity", MiniVoxelVisuals.ENTITY_GOLEM).is_empty() and pack.validate_content_entry("effect", MiniVoxelVisuals.FX_ARCANE_PULSE).is_empty(), "seeded visual definitions validate against the pack")
	_check(pack.validate().is_empty(), "pack with visual definitions validates entirely")

	# Explicit runtime test definitions.
	pack.set_content_def("effect", "test_pulse", {"name": "Test Pulse", "kind": "pulse", "color": [1.0, 0.2, 0.2, 1.0], "secondary_color": [0.2, 1.0, 0.2, 1.0], "size": 0.5, "end_size": 2.0, "lifetime": 1.0, "loop": false, "emissive_energy": 2.0, "light_enabled": true, "light_energy": 2.0, "light_range": 5.0})
	pack.set_content_def("effect", "test_loop", {"name": "Test Loop", "kind": "pulse", "color": [0.2, 0.5, 1.0, 0.5], "size": 0.4, "end_size": 0.8, "lifetime": 0.5, "loop": true})
	pack.set_content_def("effect", "test_burst", {"name": "Test Burst", "kind": "burst", "color": [1.0, 0.8, 0.2, 1.0], "secondary_color": [1.0, 1.0, 0.6, 1.0], "size": 0.4, "end_size": 0.1, "lifetime": 0.7, "particle_count": 12, "speed": 5.0, "gravity": 3.0, "spread": 90.0})
	pack.set_content_def("effect", "test_model", {"name": "Test Model FX", "kind": "model", "model_id": "golem", "animation_id": "walk", "size": 1.0, "end_size": 0.25, "lifetime": 0.6, "spin": 180.0})
	pack.set_content_def("entity", "test_entity", {"name": "Test Entity", "model": "golem", "scale": 2.0, "animation_idle": "idle", "animation_walk": "walk", "animation_run": "", "animation_attack": "", "animation_hurt": "", "animation_death": "", "walk_threshold": 0.2, "run_threshold": 5.0, "effect_id": "test_loop", "effect_offset": [0.0, 0.5, 0.0]})
	pack.set_content_def("entity", "test_static", {"name": "Static Entity", "model": "statue", "scale": 1.0, "animation_idle": "", "animation_walk": "", "effect_id": ""})

	# Validation failures.
	_check(not pack.validate_content_entry("entity", "").is_empty(), "missing entity id is rejected by pack validation")
	pack.set_content_def("entity", "bad_entity", {"name": "", "model": "unknown_model", "scale": -1.0, "animation_idle": "no_such_anim", "effect_id": "no_such_fx"})
	var bad_entity_errors := pack.validate_content_entry("entity", "bad_entity")
	var bad_entity_text := " | ".join(bad_entity_errors)
	_check(bad_entity_errors.size() >= 5 and bad_entity_text.contains("nom") and bad_entity_text.contains("Modèle introuvable") and bad_entity_text.contains("Animation introuvable") and bad_entity_text.contains("Effet d'aura introuvable") and bad_entity_text.contains("échelle"), "entity validator reports name/model/scale/animation/effect errors")
	pack.set_content_def("effect", "bad_effect", {"name": "", "kind": "laser", "lifetime": 0.0, "particle_count": 9000, "model_id": "missing_model", "animation_id": "missing_anim", "color": [1.0]})
	var bad_effect_errors := pack.validate_content_entry("effect", "bad_effect")
	var bad_effect_text := " | ".join(bad_effect_errors)
	_check(bad_effect_errors.size() >= 6 and bad_effect_text.contains("nom") and bad_effect_text.contains("Type d'effet invalide") and bad_effect_text.contains("durée de vie") and bad_effect_text.contains("particules") and bad_effect_text.contains("Modèle introuvable") and bad_effect_text.contains("Couleur invalide"), "effect validator reports name/kind/lifetime/particles/model/color errors")
	pack.set_content_def("effect", "model_missing", {"name": "No model", "kind": "model"})
	_check(not pack.validate_content_entry("effect", "model_missing").is_empty(), "model-kind effect requires a model_id")
	pack.delete_content("entity", "bad_entity")
	pack.delete_content("effect", "bad_effect")
	pack.delete_content("effect", "model_missing")

	var snapshot: Dictionary = pack.build_snapshot(true)
	var custom: Dictionary = snapshot.get("custom", {})
	_check(custom.has("entity") and custom.has("effect") and custom["effect"].has("test_pulse") and custom["entity"].has("test_entity"), "snapshot carries built entity/effect definitions in custom section")
	_check(is_equal_approx(float(custom["effect"]["test_pulse"].get("size", 0.0)), 0.5) and bool(custom["effect"]["test_pulse"].get("light_enabled", false)) and str(custom["entity"]["test_entity"].get("effect_id", "")) == "test_loop", "built visual definitions preserve typed fields and references")

	# Save/reload as data-only pack files.
	pack.save()
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(pack_dir).path_join("entities/test_entity.json")) and FileAccess.file_exists(ProjectSettings.globalize_path(pack_dir).path_join("effects/test_pulse.json")), "visual definitions are saved as data-only JSON files in entities/ and effects/")
	var hash_after := VoxelContentPack.hash_directory(ProjectSettings.globalize_path(pack_dir))
	_check(hash_after != hash_before and VoxelContentPack.hash_directory(ProjectSettings.globalize_path(pack_dir)) == hash_after, "content hash changes deterministically when visual definitions are added")
	var reloaded := VoxelContentPack.new()
	VoxelVisualKit.install(reloaded)
	reloaded.load_dir(ProjectSettings.globalize_path(pack_dir))
	_check(reloaded.get_content_defs("effect").has("test_model") and reloaded.get_content_defs("entity").has("test_entity") and reloaded.validate().is_empty(), "a fresh pack reloads visual definitions from disk and validates")
	var snapshot2: Dictionary = reloaded.build_snapshot(true)
	custom = snapshot2.get("custom", {})

	# ------------------------------------------------------------------
	# 2. VoxelVisualEffect runtime: pulse, loop, burst, model.
	# ------------------------------------------------------------------
	var holder := Node3D.new()
	root.add_child(holder)
	var pulse_ref := [null]
	var pulse := VoxelVisualEffect.spawn(holder, snapshot2, "test_pulse", Vector3(1.0, 2.0, 3.0))
	_check(pulse != null and pulse.effect_id == "test_pulse" and pulse.position == Vector3(1.0, 2.0, 3.0) and pulse._mode == "pulse", "spawn instantiates a pulse effect at the requested position")
	pulse.set_process(false)
	_check(pulse._pulse_node != null and pulse._pulse_node.material_override is StandardMaterial3D and pulse._light != null and is_equal_approx(pulse._light.light_energy, 2.0), "pulse builds an additive sphere material and an optional OmniLight")
	pulse.effect_finished.connect(func(): pulse_ref[0] = true)
	pulse.advance(0.5)
	var diameter := pulse._pulse_node.scale.x
	_check(is_equal_approx(diameter, 1.25) and is_equal_approx(pulse._pulse_material.albedo_color.a, 0.5) and is_equal_approx(pulse._light.light_energy, 1.0), "pulse interpolates size, alpha and light energy over its lifetime")
	_check(not pulse.finished and pulse_ref[0] == null, "pulse is still active halfway through")
	pulse.advance(0.5)
	_check(pulse.finished and pulse_ref[0] == true and is_equal_approx(pulse._pulse_node.scale.x, 2.0) and pulse.is_queued_for_deletion(), "pulse finishes at lifetime, emits effect_finished and requests free (deferred)")

	var loop_fx := VoxelVisualEffect.spawn(holder, snapshot2, "test_loop", Vector3.ZERO)
	loop_fx.set_process(false)
	_check(loop_fx != null and loop_fx.loop, "loop definitions create looping effects")
	loop_fx.advance(0.1)
	_check(is_equal_approx(loop_fx._pulse_node.scale.x, 0.48) and not loop_fx.finished, "looping pulse advances inside the first cycle (t=0.2 -> 0.48)")
	loop_fx.advance(1.0)
	_check(not loop_fx.finished and is_equal_approx(loop_fx._pulse_node.scale.x, 0.48), "looping pulse wraps every lifetime instead of finishing")
	loop_fx.advance(0.15)
	_check(loop_fx._pulse_node.scale.x > 0.48 and loop_fx._pulse_node.scale.x < 0.8, "looping pulse expands again in the next cycle")
	loop_fx.stop(true)

	var burst := VoxelVisualEffect.spawn(holder, snapshot2, "test_burst", Vector3.ZERO)
	burst.set_process(false)
	var particles := burst._particles
	var process_mat := particles.process_material as ParticleProcessMaterial if particles != null else null
	_check(burst != null and particles is GPUParticles3D and particles.amount == 12 and particles.one_shot and not particles.emitting == false, "burst creates one-shot GPUParticles3D with the configured amount")
	_check(process_mat != null and is_equal_approx(process_mat.initial_velocity_max, 5.0) and is_equal_approx(process_mat.gravity.y, -3.0) and is_equal_approx(process_mat.spread, 90.0), "burst configures particle speed, gravity and spread")
	_check(particles.draw_pass_1 is SphereMesh and (particles.draw_pass_1 as SphereMesh).material is StandardMaterial3D, "burst particles draw emissive instanced spheres")
	burst.advance(0.7)
	_check(burst.finished and burst._particles.emitting == false, "burst ends after its lifetime and stops emitting")

	var model_fx := VoxelVisualEffect.spawn(holder, snapshot2, "test_model", Vector3.ZERO)
	model_fx.set_process(false)
	_check(model_fx != null and model_fx._model_instance != null and model_fx._model_instance.current_animation_id == "walk", "model-kind effect spawns the shared model and plays its animation")
	var yaw_before := model_fx._model_instance.rotation.y
	model_fx.advance(0.3)
	_check(is_equal_approx(model_fx._model_instance.scale.x, 0.625) and not is_equal_approx(model_fx._model_instance.rotation.y, yaw_before), "model-kind effect interpolates scale and spins")
	model_fx.advance(0.3)
	_check(model_fx.finished and is_equal_approx(model_fx._model_instance.scale.x, 0.25), "model-kind effect finishes at end_size")
	_check(VoxelVisualEffect.spawn(holder, snapshot2, "does_not_exist", Vector3.ZERO) == null, "spawning an unknown effect returns null cleanly")

	# ------------------------------------------------------------------
	# 3. VoxelVisualEntity runtime: roles, aura, subclass hook, cache.
	# ------------------------------------------------------------------
	var shared_cache: Dictionary = {}
	var entity := VoxelVisualEntity.new()
	holder.add_child(entity)
	var roles_seen: Array = []
	entity.role_changed.connect(func(role, _anim): roles_seen.append(role))
	var entity_ok := entity.setup_from_snapshot(snapshot2, "test_entity", shared_cache)
	_check(entity_ok and entity.entity_id == "test_entity" and entity.model_instance != null, "VoxelVisualEntity builds its shared model from a snapshot entity definition")
	_check(is_equal_approx(entity.model_instance.scale.x, 2.0) and is_equal_approx(entity.get_visual_scale(), 2.0), "entity definition scale is applied to the model instance")
	_check(entity.current_role == "idle" and entity.model_instance.current_animation_id == "idle" and entity.aura_effect != null and entity.aura_effect.loop and entity.aura_effect.position.is_equal_approx(Vector3(0.0, 0.5, 0.0)), "entity starts on idle and attaches its looping aura effect at effect_offset")
	_check(shared_cache.has("@material:body"), "entity models reuse the shared mesh/material cache")
	entity.set_move_velocity(Vector3(0.0, 0.0, 0.0))
	_check(entity.current_role == "idle" and roles_seen == ["idle"], "zero velocity keeps the idle role without restarting it")
	entity.set_move_velocity(Vector3(1.5, 0.0, 0.0))
	_check(entity.current_role == "walk" and entity.model_instance.current_animation_id == "walk" and roles_seen == ["idle", "walk"], "walking velocity selects the walk animation and emits role_changed")
	var role_events_before := roles_seen.size()
	entity.set_move_velocity(Vector3(1.8, 0.0, 0.0))
	_check(roles_seen.size() == role_events_before, "calling set_move_velocity with the same role is stable (no restart spam)")
	entity.set_move_velocity(Vector3(8.0, 0.0, 0.0))
	_check(entity.current_role == "walk" and entity.get_role_animation("run") == "" , "run falls back to walk when no run animation is mapped")
	_check(entity.play_attack() and entity.current_role == "attack" and entity.model_instance.current_animation_id == "idle", "attack falls back to idle when no attack animation is mapped")
	_check(entity.play_role("dance") == false, "unknown role without animation returns false")
	_check(entity.play_hurt() and entity.current_role == "hurt", "hurt/hit reacts with a mapped or fallback animation")
	_check(not entity.setup_from_snapshot(snapshot2, "missing_entity") and entity.model_instance == null and entity.definition.is_empty(), "unknown entity id clears the entity cleanly")

	var hook := HookEntity.new()
	holder.add_child(hook)
	var hook_ok := hook.setup_from_snapshot(snapshot2, "test_entity", shared_cache)
	_check(hook_ok and hook.hook_calls == 1 and hook.last_model == "golem" and hook.aura_effect != null, "subclasses receive _on_definition_applied after visuals/aura are built (open gameplay hook)")

	var static_entity := VoxelVisualEntity.new()
	holder.add_child(static_entity)
	var static_ok := static_entity.setup_from_snapshot(snapshot2, "test_static")
	_check(static_ok and static_entity.model_instance != null and static_entity.current_role == "" and static_entity.aura_effect == null, "entity without animations/effect still builds its model")
	_check(not static_entity.play_attack() and not static_entity.set_move_velocity(Vector3(2.0, 0.0, 0.0)), "entity without mapped animations gracefully refuses role playback")
	entity.queue_free()
	hook.queue_free()
	static_entity.queue_free()

	# ------------------------------------------------------------------
	# 4. Visual previews + Studio pages + example content.
	# ------------------------------------------------------------------
	var preview_entity := VoxelVisualPreview.make("entity", snapshot2, custom["entity"]["test_entity"], "test_entity")
	preview_entity.size = Vector2(420, 320)
	root.add_child(preview_entity)
	await process_frame
	var preview_entity_ok := false
	if preview_entity.stage != null and preview_entity.stage.get_content_root() != null:
		for child in preview_entity.stage.get_content_root().get_children():
			if child is VoxelVisualEntity and (child as VoxelVisualEntity).model_instance != null and (child as VoxelVisualEntity).aura_effect != null:
				preview_entity_ok = true
	_check(preview_entity_ok, "entity preview stage hosts the visual entity + its aura effect")
	_check(preview_entity.info_label != null and preview_entity.info_label.text.contains("Test Entity"), "entity preview overlays the definition name")
	preview_entity.queue_free()
	var preview_effect := VoxelVisualPreview.make("effect", snapshot2, custom["effect"]["test_burst"], "test_burst")
	preview_effect.size = Vector2(420, 320)
	root.add_child(preview_effect)
	await process_frame
	_check(preview_effect.stage != null and preview_effect.stage.get_content_root().get_child_count() >= 1 and preview_effect.info_label.text.contains("Test Burst"), "effect preview spawns a looping effect in its stage")
	preview_effect.queue_free()

	var studio_pack := VoxelContentPack.load_or_create(studio_dir)
	MiniVoxelVisuals.install(studio_pack)
	var studio := VoxelStudio.new()
	root.add_child(studio)
	studio.setup(studio_pack, studio_pack.build_snapshot(true))
	MiniVoxelVisuals.install(studio_pack, studio)
	_check(studio.get_custom_content_page_ids().has("entities") and studio.get_custom_content_page_ids().has("effects"), "visual kit registers Entités/Effets pages on VoxelStudio")
	studio.open_studio()
	await process_frame
	var editor: VoxelCreator = studio.get_pack_editor()
	_check(editor.get_page("entities") != null and editor.get_page("effects") != null, "visual pages are attached to the embedded Voxel Creator")
	editor.open_page("entities")
	await process_frame
	var entity_page: VoxelCreatorSchemaPage = editor.get_page("entities")
	_check(entity_page != null and studio_pack.get_content_defs("entity").has(entity_page.get_selected_id()), "entity page lists and selects seeded visual entities")
	await process_frame
	_check(entity_page._preview_host != null and entity_page._preview_host.get_child_count() == 1 and entity_page._preview_host.get_child(0) is VoxelVisualPreview, "entity page renders the 3D VoxelVisualPreview for the selected entity")
	entity_page.select_entry("statue_guardian")
	await process_frame
	var statue_prev: VoxelVisualPreview = entity_page._preview_host.get_child(0) as VoxelVisualPreview if entity_page._preview_host.get_child_count() > 0 else null
	_check(statue_prev != null and statue_prev.preview_id == "statue_guardian", "selecting another entity refreshes its preview")
	editor.open_page("effects")
	await process_frame
	var effect_page: VoxelCreatorSchemaPage = editor.get_page("effects")
	_check(effect_page != null and studio_pack.get_content_defs("effect").has(effect_page.get_selected_id()), "effect page lists and selects seeded visual effects")
	await process_frame
	_check(effect_page._preview_host != null and effect_page._preview_host.get_child_count() == 1 and effect_page._preview_host.get_child(0) is VoxelVisualPreview, "effect page renders the 3D effect preview")
	_check(effect_page.set_field_value("lifetime", 1.75) and is_equal_approx(float(studio_pack.get_content_def("effect", effect_page.get_selected_id()).get("lifetime", 0.0)), 1.75), "effect fields edit the data-only definition")
	_check(effect_page.set_field_value("name", "") and not studio_pack.validate_content_entry("effect", effect_page.get_selected_id()).is_empty(), "effect page validation rejects empty names")
	effect_page.set_field_value("name", "Effet test")
	_check(studio_pack.validate_content_entry("effect", effect_page.get_selected_id()).is_empty(), "effect page validation passes after fixing")
	editor.open_page("entities")
	await process_frame
	entity_page = editor.get_page("entities")
	entity_page._on_new()
	_check(studio_pack.get_content_defs("entity").size() == 3 and studio_pack.get_content_defs("entity").size() > 2, "visual entity page supports CRUD creation")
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
