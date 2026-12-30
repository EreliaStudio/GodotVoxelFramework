extends SceneTree
## Generic visual catalogue tests: VoxelVisualKit content types/pages/validators, data-only
## entity/effect definitions (save/reload), pure visual entities (no auto-attached effects),
## explicit effect playback API (spawn, play_between, play from pose P/R/S to P2/R2/S2 over N
## seconds, pulse/particles burst+continuous/model, light, loop, easing), 3D previews, Studio
## pages and the mini-game example visual definitions.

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
	MiniVoxelVisuals.install(pack)
	_check(pack.get_content_defs("effect").size() == 3 and pack.get_content_defs("entity").size() == 2, "example game seeds 3 effects and 2 visual entities")
	_check(pack.get_content_defs("effect").has(MiniVoxelVisuals.FX_ARCANE_PULSE) and pack.get_content_defs("effect").has(MiniVoxelVisuals.FX_HIT_SPARK) and pack.get_content_defs("effect").has(MiniVoxelVisuals.FX_ARCANE_TRAIL), "example effect ids are stable (pulse, particle burst, continuous trail)")
	_check(pack.get_content_defs("entity").has(MiniVoxelVisuals.ENTITY_GOLEM) and pack.get_content_defs("entity").has(MiniVoxelVisuals.ENTITY_STATUE), "example entity ids are stable (golem sentinel, statue guardian)")
	var golem_def: Dictionary = pack.get_content_defs("entity")[MiniVoxelVisuals.ENTITY_GOLEM]
	_check(not golem_def.has("effect_id") and not golem_def.has("effect_offset"), "visual entities have no pre-attached effect/aura fields")
	_check(pack.validate_content_entry("entity", MiniVoxelVisuals.ENTITY_GOLEM).is_empty() and pack.validate_content_entry("effect", MiniVoxelVisuals.FX_ARCANE_PULSE).is_empty(), "seeded visual definitions validate against the pack")
	_check(pack.validate().is_empty(), "pack with visual definitions validates entirely")

	# Explicit runtime test definitions.
	pack.set_content_def("effect", "test_pulse", {"name": "Test Pulse", "kind": "pulse", "color": [1.0, 0.2, 0.2, 1.0], "secondary_color": [0.2, 1.0, 0.2, 1.0], "size": 0.5, "end_size": 2.0, "duration": 1.0, "emissive_energy": 2.0, "light_enabled": true, "light_energy": 2.0, "light_range": 5.0})
	pack.set_content_def("effect", "test_loop", {"name": "Test Loop", "kind": "pulse", "color": [0.2, 0.5, 1.0, 0.5], "size": 0.4, "end_size": 0.8, "duration": 0.5})
	pack.set_content_def("effect", "test_burst", {"name": "Test Burst", "kind": "particles", "color": [1.0, 0.8, 0.2, 1.0], "secondary_color": [1.0, 1.0, 0.6, 1.0], "size": 0.4, "end_size": 0.1, "duration": 0.7, "particle_count": 12, "continuous": false, "explosiveness": 0.9, "speed": 5.0, "gravity": 3.0, "spread": 90.0})
	pack.set_content_def("effect", "test_stream", {"name": "Test Stream", "kind": "particles", "color": [0.4, 0.8, 1.0, 1.0], "secondary_color": [0.7, 0.95, 1.0, 1.0], "size": 0.3, "duration": 0.8, "particle_count": 8, "continuous": true, "speed": 0.4, "gravity": 0.0, "spread": 30.0})
	pack.set_content_def("effect", "test_model", {"name": "Test Model FX", "kind": "model", "model_id": "golem", "animation_id": "walk", "size": 1.0, "end_size": 0.25, "duration": 0.6, "spin": 180.0})
	pack.set_content_def("entity", "test_entity", {"name": "Test Entity", "model": "golem", "scale": 2.0, "animation_idle": "idle", "animation_walk": "walk", "animation_run": "", "animation_attack": "", "animation_hurt": "", "animation_death": "", "walk_threshold": 0.2, "run_threshold": 5.0})
	pack.set_content_def("entity", "test_static", {"name": "Static Entity", "model": "statue", "scale": 1.0, "animation_idle": "", "animation_walk": ""})

	# Validation failures.
	_check(not pack.validate_content_entry("entity", "").is_empty(), "missing entity id is rejected by pack validation")
	pack.set_content_def("entity", "bad_entity", {"name": "", "model": "unknown_model", "scale": -1.0, "animation_idle": "no_such_anim"})
	var bad_entity_errors := pack.validate_content_entry("entity", "bad_entity")
	var bad_entity_text := " | ".join(bad_entity_errors)
	_check(bad_entity_errors.size() >= 4 and bad_entity_text.contains("nom") and bad_entity_text.contains("Modèle introuvable") and bad_entity_text.contains("Animation introuvable") and bad_entity_text.contains("échelle"), "entity validator reports name/model/scale/animation errors")
	_check(not bad_entity_text.contains("aura") and not bad_entity_text.contains("Effet"), "entity validator no longer knows about aura/pre-attached effects")
	pack.set_content_def("effect", "bad_effect", {"name": "", "kind": "laser", "duration": 0.0, "particle_count": 9000, "model_id": "missing_model", "animation_id": "missing_anim", "color": [1.0]})
	var bad_effect_errors := pack.validate_content_entry("effect", "bad_effect")
	var bad_effect_text := " | ".join(bad_effect_errors)
	_check(bad_effect_errors.size() >= 6 and bad_effect_text.contains("nom") and bad_effect_text.contains("Type d'effet invalide") and bad_effect_text.contains("durée") and bad_effect_text.contains("particules") and bad_effect_text.contains("Modèle introuvable") and bad_effect_text.contains("Couleur invalide"), "effect validator reports name/kind/duration/particles/model/color errors")
	pack.set_content_def("effect", "model_missing", {"name": "No model", "kind": "model"})
	_check(not pack.validate_content_entry("effect", "model_missing").is_empty(), "model-kind effect requires a model_id")
	pack.set_content_def("effect", "legacy_burst", {"name": "Legacy", "kind": "burst", "duration": 0.5, "particle_count": 4})
	_check(pack.validate_content_entry("effect", "legacy_burst").is_empty() and str(pack.build_content("effect", "legacy_burst").get("kind", "")) == "particles", "legacy burst kind is accepted and normalized to particles")
	pack.delete_content("entity", "bad_entity")
	pack.delete_content("effect", "bad_effect")
	pack.delete_content("effect", "model_missing")
	pack.delete_content("effect", "legacy_burst")

	var snapshot: Dictionary = pack.build_snapshot(true)
	var custom: Dictionary = snapshot.get("custom", {})
	_check(custom.has("entity") and custom.has("effect") and custom["effect"].has("test_pulse") and custom["entity"].has("test_entity"), "snapshot carries built entity/effect definitions in custom section")
	_check(is_equal_approx(float(custom["effect"]["test_pulse"].get("duration", 0.0)), 1.0) and bool(custom["effect"]["test_pulse"].get("light_enabled", false)) and not custom["effect"]["test_pulse"].has("loop") and not custom["entity"]["test_entity"].has("effect_id"), "built visual definitions use duration/continuous and entities carry no effect attachment")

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
	# 2. VoxelVisualEffect runtime: static pulse, loop, particles, model.
	# ------------------------------------------------------------------
	var holder := Node3D.new()
	root.add_child(holder)
	var pulse_ref := [null]
	var pulse := VoxelVisualEffect.spawn(holder, snapshot2, "test_pulse", Vector3(1.0, 2.0, 3.0))
	_check(pulse != null and pulse.effect_id == "test_pulse" and pulse.position == Vector3(1.0, 2.0, 3.0) and pulse._mode == "pulse" and is_equal_approx(pulse.duration, 1.0), "spawn instantiates a pulse effect at the requested position with the definition duration")
	pulse.set_process(false)
	_check(pulse._pulse_node != null and pulse._pulse_node.material_override is StandardMaterial3D and pulse._light != null and is_equal_approx(pulse._light.light_energy, 2.0), "pulse builds an additive sphere material and an optional OmniLight")
	pulse.effect_finished.connect(func(): pulse_ref[0] = true)
	pulse.advance(0.5)
	_check(is_equal_approx(pulse._pulse_node.scale.x, 1.25) and is_equal_approx(pulse._pulse_material.albedo_color.a, 0.5) and is_equal_approx(pulse._light.light_energy, 1.0), "pulse interpolates size, alpha and light energy over its duration")
	_check(not pulse.finished and pulse_ref[0] == null, "pulse is still active halfway through")
	pulse.advance(0.5)
	_check(pulse.finished and pulse_ref[0] == true and is_equal_approx(pulse._pulse_node.scale.x, 2.0) and pulse.is_queued_for_deletion(), "pulse finishes at duration, emits effect_finished and requests free (deferred)")

	var loop_fx := VoxelVisualEffect.spawn(holder, snapshot2, "test_loop", Vector3.ZERO, {"loop": true})
	loop_fx.set_process(false)
	_check(loop_fx != null and loop_fx.loop and is_equal_approx(loop_fx.duration, 0.5), "loop is a playback option, not part of the effect definition")
	loop_fx.advance(0.1)
	_check(is_equal_approx(loop_fx._pulse_node.scale.x, 0.48) and not loop_fx.finished, "looping pulse advances inside the first cycle (t=0.2 -> 0.48)")
	loop_fx.advance(1.0)
	_check(not loop_fx.finished and is_equal_approx(loop_fx._pulse_node.scale.x, 0.48), "looping pulse wraps every duration instead of finishing")
	loop_fx.advance(0.15)
	_check(loop_fx._pulse_node.scale.x > 0.48 and loop_fx._pulse_node.scale.x < 0.8, "looping pulse expands again in the next cycle")
	loop_fx.stop(true)

	var burst := VoxelVisualEffect.spawn(holder, snapshot2, "test_burst", Vector3.ZERO)
	burst.set_process(false)
	var particles := burst._particles
	var process_mat := particles.process_material as ParticleProcessMaterial if particles != null else null
	_check(burst != null and particles is GPUParticles3D and particles.amount == 12 and particles.one_shot and particles.emitting, "particle burst creates one-shot GPUParticles3D with the configured amount and starts emitting")
	_check(process_mat != null and is_equal_approx(process_mat.initial_velocity_max, 5.0) and is_equal_approx(process_mat.gravity.y, -3.0) and is_equal_approx(process_mat.spread, 90.0), "particle burst configures speed, gravity and spread")
	_check(particles.draw_pass_1 is SphereMesh and (particles.draw_pass_1 as SphereMesh).material is StandardMaterial3D, "particles draw emissive instanced spheres")
	burst.advance(0.7)
	_check(burst.finished and burst._particles.emitting == false, "particle burst ends after its duration and stops emitting")

	var stream := VoxelVisualEffect.spawn(holder, snapshot2, "test_stream", Vector3.ZERO)
	stream.set_process(false)
	_check(stream != null and stream._particles != null and not stream._particles.one_shot and stream._particles.emitting and stream._particles.amount == 8, "continuous particle effect emits over time instead of a one-shot burst")
	stream.advance(0.4)
	_check(not stream.finished and stream._particles.emitting, "continuous particle effect is still emitting halfway")
	stream.advance(0.4)
	_check(stream.finished and not stream._particles.emitting, "continuous particle effect stops when its playback duration ends")

	var model_fx := VoxelVisualEffect.spawn(holder, snapshot2, "test_model", Vector3.ZERO)
	model_fx.set_process(false)
	_check(model_fx != null and model_fx._model_instance != null and model_fx._model_instance.current_animation_id == "walk", "model-kind effect spawns the shared model and plays its animation")
	var yaw_before := model_fx._model_instance.rotation.y
	model_fx.advance(0.3)
	_check(is_equal_approx(model_fx._model_instance.scale.x, 0.625) and not is_equal_approx(model_fx._model_instance.rotation.y, yaw_before), "model-kind effect interpolates its internal size and spins")
	model_fx.advance(0.3)
	_check(model_fx.finished and is_equal_approx(model_fx._model_instance.scale.x, 0.25), "model-kind effect finishes at end_size")
	_check(VoxelVisualEffect.spawn(holder, snapshot2, "does_not_exist", Vector3.ZERO) == null, "spawning an unknown effect returns null cleanly")

	# ------------------------------------------------------------------
	# 3. Explicit motion playback: P,R,S -> P2,R2,S2 over N seconds.
	# ------------------------------------------------------------------
	var moving := VoxelVisualEffect.play(holder, snapshot2, "test_model",
		Vector3(1.0, 2.0, 3.0), Vector3.ZERO, Vector3.ONE,
		Vector3(5.0, 2.0, 9.0), Vector3(0.0, PI * 0.5, 0.0), Vector3.ONE * 2.0,
		2.0)
	_check(moving != null and moving.has_motion and is_equal_approx(moving.duration, 2.0), "play() creates an explicit motion effect with the requested N-second duration")
	moving.set_process(false)
	_check(moving.position.is_equal_approx(Vector3(1.0, 2.0, 3.0)) and moving.rotation.is_equal_approx(Vector3.ZERO) and moving.scale.is_equal_approx(Vector3.ONE), "motion effect starts exactly at (P, R, S)")
	moving.advance(1.0)
	var mid_pos := moving.position
	var mid_yaw := moving.rotation.y
	var mid_scale := moving.scale
	_check(mid_pos.is_equal_approx(Vector3(3.0, 2.0, 6.0)) and absf(mid_yaw - PI * 0.25) < 0.001 and mid_scale.is_equal_approx(Vector3.ONE * 1.5), "motion effect interpolates position, rotation (slerp) and scale at mid-duration")
	_check(not moving.finished and is_equal_approx(moving._model_instance.scale.x, 0.625), "internal model effect animation/size still runs while the root transform moves")
	moving.advance(1.0)
	_check(moving.finished and moving.position.is_equal_approx(Vector3(5.0, 2.0, 9.0)) and absf(moving.rotation.y - PI * 0.5) < 0.001 and moving.scale.is_equal_approx(Vector3.ONE * 2.0), "motion effect ends exactly at (P2, R2, S2) and finishes")
	_check(moving.is_queued_for_deletion() and is_equal_approx(moving._model_instance.scale.x, 0.25), "motion effect frees itself at the end (default free_on_finish)")

	var from_t := VoxelVisualEffect.transform_from_pose(Vector3(0.0, 0.0, 0.0), Vector3.ZERO, Vector3.ONE)
	var to_t := VoxelVisualEffect.transform_from_pose(Vector3(8.0, 4.0, 0.0), Vector3(0.0, PI, 0.0), Vector3.ONE * 0.5)
	var eased := VoxelVisualEffect.play_between(holder, snapshot2, "test_pulse", from_t, to_t, 1.0, {"easing": "smoothstep"})
	eased.set_process(false)
	eased.advance(0.25)
	var smooth_t := 0.25 * 0.25 * (3.0 - 2.0 * 0.25)
	_check(absf(eased.position.x - 8.0 * smooth_t) < 0.001 and absf(eased.position.y - 4.0 * smooth_t) < 0.001 and is_equal_approx(eased.scale.x, lerpf(1.0, 0.5, smooth_t)), "play_between() accepts Transform3D endpoints and applies easing options (smoothstep at t=0.25)")
	eased.advance(0.75)
	_check(eased.finished and eased.position.is_equal_approx(Vector3(8.0, 4.0, 0.0)) and eased.scale.is_equal_approx(Vector3.ONE * 0.5) and eased.basis.is_equal_approx(to_t.basis), "eased motion finishes at the exact end transform")

	var default_duration_fx := VoxelVisualEffect.play(holder, snapshot2, "test_pulse",
		Vector3.ZERO, Vector3.ZERO, Vector3.ONE, Vector3(2.0, 0.0, 0.0), Vector3.ZERO, Vector3.ONE, 0.0)
	default_duration_fx.set_process(false)
	_check(is_equal_approx(default_duration_fx.duration, 1.0), "duration 0 in play() falls back to the effect definition duration")
	default_duration_fx.advance(0.5)
	_check(default_duration_fx.position.is_equal_approx(Vector3(1.0, 0.0, 0.0)) and not default_duration_fx.finished, "default-duration motion reaches halfway after 0.5s")
	default_duration_fx.advance(0.5)
	_check(default_duration_fx.finished, "default-duration motion finishes after definition duration")

	var static_fx := VoxelVisualEffect.spawn(holder, snapshot2, "test_pulse", Vector3(3.0, 4.0, 5.0), {"duration": 0.3, "free_on_finish": false})
	static_fx.set_process(false)
	_check(static_fx != null and not static_fx.has_motion and static_fx.position.is_equal_approx(Vector3(3.0, 4.0, 5.0)) and is_equal_approx(static_fx.duration, 0.3), "spawn() stays static at its position and accepts a duration override")
	static_fx.advance(0.3)
	_check(static_fx.finished and not static_fx.is_queued_for_deletion(), "free_on_finish=false keeps a finished effect node alive for reuse")
	static_fx.restart()
	_check(not static_fx.finished and static_fx.elapsed == 0.0, "restart() replays a finished effect from t=0")

	# ------------------------------------------------------------------
	# 4. VoxelVisualEntity runtime: roles, no effect attachment, hook, cache.
	# ------------------------------------------------------------------
	var shared_cache: Dictionary = {}
	var entity := VoxelVisualEntity.new()
	holder.add_child(entity)
	var roles_seen: Array = []
	entity.role_changed.connect(func(role, _anim): roles_seen.append(role))
	var entity_ok := entity.setup_from_snapshot(snapshot2, "test_entity", shared_cache)
	_check(entity_ok and entity.entity_id == "test_entity" and entity.model_instance != null, "VoxelVisualEntity builds its shared model from a snapshot entity definition")
	_check(is_equal_approx(entity.model_instance.scale.x, 2.0) and is_equal_approx(entity.get_visual_scale(), 2.0), "entity definition scale is applied to the model instance")
	_check(entity.current_role == "idle" and entity.model_instance.current_animation_id == "idle", "entity starts on idle when an idle animation is mapped")
	_check(entity.get("aura_effect") == null and entity.get_child_count() == 1, "visual entity attaches no aura/effect automatically: only its model child exists")
	_check(shared_cache.has("@material:body"), "entity models reuse the shared mesh/material cache")
	entity.set_move_velocity(Vector3(0.0, 0.0, 0.0))
	_check(entity.current_role == "idle" and roles_seen == ["idle"], "zero velocity keeps the idle role without restarting it")
	entity.set_move_velocity(Vector3(1.5, 0.0, 0.0))
	_check(entity.current_role == "walk" and entity.model_instance.current_animation_id == "walk" and roles_seen == ["idle", "walk"], "walking velocity selects the walk animation and emits role_changed")
	var role_events_before := roles_seen.size()
	entity.set_move_velocity(Vector3(1.8, 0.0, 0.0))
	_check(roles_seen.size() == role_events_before, "calling set_move_velocity with the same role is stable (no restart spam)")
	entity.set_move_velocity(Vector3(8.0, 0.0, 0.0))
	_check(entity.current_role == "walk" and entity.get_role_animation("run") == "", "run falls back to walk when no run animation is mapped")
	_check(entity.play_attack() and entity.current_role == "attack" and entity.model_instance.current_animation_id == "idle", "attack falls back to idle when no attack animation is mapped")
	_check(entity.play_role("dance") == false, "unknown role without animation returns false")
	_check(entity.play_hurt() and entity.current_role == "hurt", "hurt reacts with a mapped or fallback animation")
	_check(not entity.setup_from_snapshot(snapshot2, "missing_entity") and entity.model_instance == null and entity.definition.is_empty(), "unknown entity id clears the entity cleanly")

	var hook := HookEntity.new()
	holder.add_child(hook)
	var hook_ok := hook.setup_from_snapshot(snapshot2, "test_entity", shared_cache)
	_check(hook_ok and hook.hook_calls == 1 and hook.last_model == "golem" and hook.get_child_count() == 1, "subclasses receive _on_definition_applied after the model is built, with no hidden effect node (open gameplay hook)")

	var static_entity := VoxelVisualEntity.new()
	holder.add_child(static_entity)
	var static_ok := static_entity.setup_from_snapshot(snapshot2, "test_static")
	_check(static_ok and static_entity.model_instance != null and static_entity.current_role == "", "entity without animations still builds its model")
	_check(not static_entity.play_attack() and not static_entity.set_move_velocity(Vector3(2.0, 0.0, 0.0)), "entity without mapped animations gracefully refuses role playback")
	entity.queue_free()
	hook.queue_free()
	static_entity.queue_free()

	# ------------------------------------------------------------------
	# 5. Visual previews + Studio pages + example content.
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
	_check(preview_entity_ok, "entity preview stage hosts only the visual entity/model (no hidden aura/effect)")
	_check(preview_entity.info_label != null and preview_entity.info_label.text.contains("Test Entity") and not preview_entity.info_label.text.contains("effet"), "entity preview overlays the definition name without any effect label")
	preview_entity.queue_free()
	var preview_effect := VoxelVisualPreview.make("effect", snapshot2, custom["effect"]["test_burst"], "test_burst")
	preview_effect.size = Vector2(420, 320)
	root.add_child(preview_effect)
	await process_frame
	_check(preview_effect.stage != null and preview_effect.stage.get_content_root().get_child_count() >= 1 and preview_effect.info_label.text.contains("Test Burst") and preview_effect.info_label.text.contains("particules"), "effect preview spawns a looping preview effect and labels its kind/duration")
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
	_check(not entity_page._field_nodes.has("effect_id") and not entity_page._field_nodes.has("effect_offset"), "entity page has no effect/aura fields anymore")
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
	_check(effect_page._field_nodes.has("duration") and effect_page._field_nodes.has("continuous") and not effect_page._field_nodes.has("loop"), "effect page edits duration and continuous emission (no aura loop flag)")
	_check(effect_page.set_field_value("duration", 1.75) and is_equal_approx(float(studio_pack.get_content_def("effect", effect_page.get_selected_id()).get("duration", 0.0)), 1.75), "effect fields edit the data-only definition")
	_check(effect_page.set_field_value("name", "") and not studio_pack.validate_content_entry("effect", effect_page.get_selected_id()).is_empty(), "effect page validation rejects empty names")
	effect_page.set_field_value("name", "Effet test")
	_check(studio_pack.validate_content_entry("effect", effect_page.get_selected_id()).is_empty(), "effect page validation passes after fixing")
	editor.open_page("entities")
	await process_frame
	entity_page = editor.get_page("entities")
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
