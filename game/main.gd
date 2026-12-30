extends Node3D
## Simple voxel game demo: streaming chunked world, first-person player, showcase models,
## Escape pause menu and the in-game Voxel Creator (F7).

const PlayerScript = preload("res://game/player.gd")
const ThemeBuilder = preload("res://addons/voxel_framework/runtime/theme.gd")
const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")

const HOTBAR_REGISTRY_IDS := [8, 20, 21, 22, 23, 24, 15, 18, 17, 11]
const HOTBAR_SHORT_NAMES := {8: "Brique", 20: "Mur pierre", 21: "Muret pierre", 22: "Mur bois", 23: "Muret bois", 24: "Escalier pierre", 15: "Escalier bois", 18: "Pente pierre", 17: "Pente bois", 11: "Dalle pierre"}
const INTERACTION_DISTANCE := 6.5

var pack: VoxelContentPack
var snapshot: Dictionary = {}
var world: VoxelWorld
var player: CharacterBody3D
var studio: VoxelStudio
var showcase_root: Node3D
var showcase_mesh_cache: Dictionary = {}

var _hud: Control
var _pause_menu: Control
var _stats_label: Label
var _toast_label: Label
var _hotbar: HBoxContainer
var _hotbar_hint: Label
var _world_info_label: Label
var _hotbar_entries: Array = []
var _selected_slot := 1
var _place_turns := 0
var _place_flip := false
var _state := "playing"
var _spawn_ready := false
var _structure_built := false
var _toast_time := 0.0
var _stats_timer := 0.0
var _mesher_ready := false


func _ready() -> void:
	_build_environment()
	pack = VoxelContentPack.load_or_create()
	snapshot = pack.build_snapshot(true)

	world = VoxelWorld.new()
	world.name = "VoxelWorld"
	world.set_seed(2026)
	world.set_voxel_size(1.0)
	world.set_chunk_size(16)
	world.set_view_distance(3)
	world.set_vertical_radius(2)
	world.set_registry(snapshot["registry"])
	add_child(world)

	player = CharacterBody3D.new()
	player.name = "Player"
	player.set_script(PlayerScript)
	player.position = PredefinedRoom.SPAWN_POSITION
	add_child(player)
	world.set_stream_target(player.get_path())

	showcase_root = Node3D.new()
	showcase_root.name = "ShowcaseModels"
	add_child(showcase_root)
	_spawn_showcase()

	_build_ui()
	_build_hotbar()
	studio = VoxelStudio.new()
	studio.name = "VoxelStudio"
	add_child(studio)
	studio.setup(pack, snapshot)
	studio.pack_saved.connect(_on_pack_saved)
	studio.opened.connect(_on_studio_opened)
	studio.closed.connect(_on_studio_closed)
	# Game-defined content + custom creator page (see docs/EXTENDING_CONTENT.md).
	DemoCustomContent.install(pack, studio)
	_enter_playing()
	_show_toast("Chargement du monde…")


func _build_environment() -> void:
	var environment := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#1B3A6B")
	sky_material.sky_horizon_color = Color("#8FB6DD")
	sky_material.ground_horizon_color = Color("#A7BBD0")
	sky_material.ground_bottom_color = Color("#1B2433")
	sky_material.sun_angle_max = 28.0
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.75
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = true
	environment.fog_light_color = Color("#9FB9D6")
	environment.fog_density = 0.003
	environment.fog_sky_affect = 0.25
	var environment_node := WorldEnvironment.new()
	environment_node.environment = environment
	add_child(environment_node)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_color = Color("#FFF1DC")
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)

	_hud = Control.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.theme = ThemeBuilder.build()
	layer.add_child(_hud)

	var title_panel := PanelContainer.new()
	title_panel.theme_type_variation = "InspectorPanel"
	title_panel.position = Vector2(16, 16)
	title_panel.custom_minimum_size.x = 330
	title_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(title_panel)
	var title_box := Ui.vbox(3)
	title_panel.add_child(title_box)
	title_box.add_child(Ui.title("GODOT VOXEL FRAMEWORK"))
	title_box.add_child(Ui.muted("Shapes · Voxels · Parties · Modèles · Animations"))
	title_box.add_child(Ui.divider())
	var hints := Ui.label("F7  Voxel Studio (contenu + prefabs) · F8  Nouveau prefab · Échap  Pause\nV  Vue FPS / TPS · 1–0  Voxel · R  Tourner · F  Renverser\nClic gauche  Casser · Clic droit  Poser", "BodyLabel")
	hints.add_theme_font_size_override("font_size", 12)
	title_box.add_child(hints)
	_stats_label = Ui.muted("")
	title_box.add_child(_stats_label)

	var cross_layer := CenterContainer.new()
	cross_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cross_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(cross_layer)
	var cross := Control.new()
	cross.custom_minimum_size = Vector2(18, 18)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross_layer.add_child(cross)
	var ch := ColorRect.new()
	ch.color = Color(1, 1, 1, 0.85)
	ch.position = Vector2(0, 8)
	ch.size = Vector2(18, 2)
	ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.add_child(ch)
	var cv := ColorRect.new()
	cv.color = Color(1, 1, 1, 0.85)
	cv.position = Vector2(8, 0)
	cv.size = Vector2(2, 18)
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.add_child(cv)

	var bottom := VBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -196
	bottom.offset_bottom = -28
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override("separation", 6)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(bottom)
	var hotbar_center := CenterContainer.new()
	hotbar_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(hotbar_center)
	_hotbar = Ui.hbox(5)
	_hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hotbar_center.add_child(_hotbar)
	_hotbar_hint = Ui.muted("")
	_hotbar_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hotbar_hint.add_theme_font_size_override("font_size", 12)
	_hotbar_hint.add_theme_color_override("font_color", Color("#A9BCD8"))
	_hotbar_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(_hotbar_hint)

	_toast_label = Ui.label("", "CalloutLabel")
	_toast_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast_label.offset_top = 86
	_toast_label.offset_left = -280
	_toast_label.offset_right = 280
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.modulate.a = 0.0
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_toast_label)

	# ---- Pause menu ----
	_pause_menu = Control.new()
	_pause_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_menu.theme = ThemeBuilder.build()
	_pause_menu.visible = false
	layer.add_child(_pause_menu)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.08, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(500, 0)
	center.add_child(panel)
	var box := Ui.vbox(9)
	panel.add_child(box)
	box.add_child(Ui.title("PAUSE"))
	box.add_child(Ui.muted("Godot Voxel Framework · jeu de démonstration"))
	box.add_child(Ui.divider())
	var resume_btn := Ui.button("Reprendre", true)
	resume_btn.pressed.connect(_resume)
	box.add_child(resume_btn)
	var studio_btn := Ui.button("Ouvrir le Voxel Studio  (F7)")
	studio_btn.tooltip_text = "Éditeur intégré : contenu (formes, voxels, parties, modèles, animations) et prefabs (blocs + marqueurs)"
	studio_btn.pressed.connect(_open_studio)
	box.add_child(studio_btn)
	var prefab_btn := Ui.button("Nouveau prefab dans le studio  (F8)")
	prefab_btn.pressed.connect(_open_new_prefab_in_studio)
	box.add_child(prefab_btn)
	var quit_btn := Ui.button("Quitter", false, true)
	quit_btn.pressed.connect(func(): get_tree().quit())
	box.add_child(quit_btn)
	box.add_child(Ui.divider())
	var help := Ui.muted("F7 ouvre le Voxel Studio : barre de fichiers ouverts en haut (Contenu + onglets Prefab), HUD dédié pour créer formes, voxels, parties, modèles, animations et prefabs (grille 1×1 à y=0, vol créatif, inventaire, blocs orientables R/T, marqueurs taggés à texte caché).\nPrefabs enregistrés en JSON data-only dans user://prefabs (marqueurs compris).\nEn jeu : V bascule la vue FPS / TPS, R tourne le voxel à poser, F le renverse verticalement (escaliers, pentes, dalles).")
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", 12)
	box.add_child(help)


func _enter_playing() -> void:
	_state = "playing"
	if _pause_menu != null:
		_pause_menu.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if player != null:
		if player.camera != null:
			player.camera.current = true
		player.set_playing(_spawn_ready)
		if player.has_method("apply_look"):
			player.apply_look()


func _resume() -> void:
	_enter_playing()


func _open_pause() -> void:
	_state = "menu"
	_pause_menu.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	player.set_playing(false)


func _open_studio() -> void:
	if studio == null:
		return
	studio.open_studio()


func _open_new_prefab_in_studio() -> void:
	if studio == null:
		return
	studio.new_prefab_document("")


func _on_studio_opened() -> void:
	_state = "studio"
	if _pause_menu != null:
		_pause_menu.visible = false
	if _hud != null:
		_hud.visible = false
	if player != null:
		player.set_playing(false)


func _on_studio_closed() -> void:
	_state = "playing"
	if _hud != null:
		_hud.visible = true
	if _pause_menu != null:
		_pause_menu.visible = false
	if player != null:
		player.visible = true
		if player.camera != null:
			player.camera.current = true
	_enter_playing()
	_show_toast("Retour au jeu · F7 : Voxel Studio · F8 : nouveau prefab")


func _on_pack_saved(p_pack: VoxelContentPack) -> void:
	pack = p_pack
	snapshot = pack.build_snapshot(true)
	world.set_registry(snapshot["registry"])
	world.reload_content()
	if studio != null:
		studio.on_pack_reloaded(pack, snapshot)
	showcase_mesh_cache.clear()
	_spawn_showcase()
	_build_hotbar()
	_spawn_ready = false
	_structure_built = false
	if _state == "playing":
		player.set_playing(false)
	_show_toast("Pack rechargé : monde, salle et modèles mis à jour")


func _spawn_showcase() -> void:
	if showcase_root == null:
		return
	for child in showcase_root.get_children():
		showcase_root.remove_child(child)
		child.queue_free()
	if snapshot.is_empty():
		return
	var models: Dictionary = snapshot.get("models", {})
	var parts: Dictionary = snapshot.get("parts", {})
	var animations: Dictionary = snapshot.get("animations", {})
	if not models.has("golem") or not parts.has("body"):
		return
	var model: VoxelModel = models["golem"]
	var entries := [
		{"pos": Vector3(4.8, PredefinedRoom.HALL_FLOOR_TOP + 0.02, 6.8), "yaw": -28.0, "scale": 0.55, "anim": "walk"},
		{"pos": Vector3(2.0, PredefinedRoom.SMALL_FLOOR_TOP + 0.02, -8.8), "yaw": 24.0, "scale": 0.5, "anim": "idle"},
	]
	for entry in entries:
		var pos: Vector3 = entry["pos"]
		var instance := VoxelModelInstance.new()
		instance.setup(model, parts, animations, showcase_mesh_cache)
		instance.position = pos
		instance.rotation_degrees = Vector3(0.0, float(entry["yaw"]), 0.0)
		instance.scale = Vector3.ONE * float(entry["scale"])
		showcase_root.add_child(instance)
		var anim_id := str(entry["anim"])
		if animations.has(anim_id):
			instance.play(anim_id)
	if models.has("statue") and parts.has("anvil"):
		var statue := VoxelModelInstance.new()
		statue.setup(models["statue"], parts, animations, showcase_mesh_cache)
		statue.position = Vector3(6.4, PredefinedRoom.HALL_FLOOR_TOP + 0.02, 13.6)
		statue.rotation_degrees = Vector3(0.0, 205.0, 0.0)
		statue.scale = Vector3.ONE * 0.55
		showcase_root.add_child(statue)


func _build_hotbar() -> void:
	if _hotbar == null:
		return
	_hotbar_entries.clear()
	var by_id: Dictionary = {}
	for id in pack.voxel_defs:
		by_id[int(pack.voxel_defs[id].get("registry_id", 0))] = pack.voxel_defs[id]
	for rid in HOTBAR_REGISTRY_IDS:
		if by_id.has(rid):
			var short_name: String = str(HOTBAR_SHORT_NAMES.get(rid, by_id[rid].get("name", "Voxel")))
			_hotbar_entries.append({"registry_id": rid, "name": short_name, "color": VoxelContentPack.color_of(by_id[rid].get("fallback_color", [0.7, 0.76, 0.86, 1.0]))})
	_selected_slot = clampi(_selected_slot, 0, maxi(0, _hotbar_entries.size() - 1))
	_refresh_hotbar()
	_update_place_hint()


func _hotbar_key_label(index: int) -> String:
	return "0" if index == 9 else str(index + 1)


func _refresh_hotbar() -> void:
	Ui.clear(_hotbar)
	for i in _hotbar_entries.size():
		var entry: Dictionary = _hotbar_entries[i]
		var panel := PanelContainer.new()
		panel.theme_type_variation = "InspectorPanel" if i == _selected_slot else "CalloutPanel"
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.custom_minimum_size = Vector2(112, 0)
		var box := Ui.vbox(2)
		panel.add_child(box)
		var top := Ui.hbox(5)
		var swatch := ColorRect.new()
		swatch.color = entry["color"]
		swatch.custom_minimum_size = Vector2(12, 12)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(swatch)
		var text := Ui.label("%s · %s" % [_hotbar_key_label(i), entry["name"]], "CalloutLabel" if i == _selected_slot else "BodyLabel")
		text.add_theme_font_size_override("font_size", 11)
		text.add_theme_color_override("font_color", Color("#EAF6FF") if i == _selected_slot else Color("#BBCDE4"))
		text.clip_text = true
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.custom_minimum_size.x = 80
		top.add_child(text)
		box.add_child(top)
		_hotbar.add_child(panel)


func _update_place_hint() -> void:
	if _hotbar_hint == null:
		return
	var angles := ["0°", "90°", "180°", "270°"]
	_hotbar_hint.text = "Clic gauche : casser · Clic droit : poser · 1–0 : voxel · R : tourner · F : renverser · V : vue FPS/TPS · F7 : créateur\nPlacement : rotation %s · %s" % [angles[_place_turns], "renversé verticalement" if _place_flip else "sens normal"]


func _selected_voxel_id() -> int:
	if _selected_slot >= 0 and _selected_slot < _hotbar_entries.size():
		return int(_hotbar_entries[_selected_slot]["registry_id"])
	return 1


func _room_chunks_loaded() -> bool:
	for coord in PredefinedRoom.required_chunks():
		if not world.is_chunk_loaded(coord):
			return false
	return true


func _show_toast(text: String) -> void:
	if _toast_label == null:
		return
	_toast_label.text = text
	_toast_label.modulate.a = 1.0
	_toast_time = 3.2


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time < 0.8:
			_toast_label.modulate.a = clampf(_toast_time / 0.8, 0.0, 1.0)
	if not _spawn_ready and world != null and player != null:
		if not _structure_built and _room_chunks_loaded():
			var name_to_id: Dictionary = {}
			for voxel_key in pack.voxel_defs:
				name_to_id[str(voxel_key)] = int(pack.voxel_defs[voxel_key].get("registry_id", 0))
			var applied := PredefinedRoom.build(world, name_to_id)
			var course_edits := PhysicsCourse.build(world, name_to_id)
			_structure_built = true
			print("[room] built predefined room: %d voxel edits applied · physics course: %d edits" % [applied, course_edits])
		if _structure_built:
			player.teleport(PredefinedRoom.SPAWN_POSITION)
			_spawn_ready = true
			if _state == "playing":
				player.set_playing(true)
			_show_toast("Salle et parcours physique prêts · V pour la vue TPS · F7 pour le créateur")

	_stats_timer -= delta
	if _stats_timer <= 0.0:
		_stats_timer = 0.2
		_update_stats()


func _update_stats() -> void:
	if _stats_label == null or world == null:
		return
	var stats: Dictionary = world.get_stats()
	var p: Vector3 = player.global_position if player != null else Vector3.ZERO
	var physics_state := "Génération…"
	if _spawn_ready and player != null:
		var h_speed := Vector2(player.velocity.x, player.velocity.z).length()
		physics_state = "%s · %.1f m/s · %s" % ["Au sol" if player.is_on_floor() else "En l'air", h_speed, "TPS" if player.is_third_person() else "FPS"]
	_stats_label.text = "Chunks %d · Triangles %d · FPS %d\nPosition %.1f, %.1f, %.1f · %s" % [
		int(stats.get("loaded_chunks", 0)), int(stats.get("loaded_triangles", 0)), int(Engine.get_frames_per_second()),
		p.x, p.y, p.z, physics_state]


func _handle_voxel_click(place: bool) -> void:
	if not _spawn_ready or player == null or player.camera == null:
		return
	var origin: Vector3 = player.get_eye_position()
	var direction: Vector3 = -player.camera.global_transform.basis.z
	var hit: Dictionary = world.raycast_voxel(origin, direction, INTERACTION_DISTANCE)
	if not bool(hit.get("hit", false)):
		return
	var cell: Vector3i = hit.get("cell", Vector3i.ZERO)
	if place:
		var normal: Vector3i = hit.get("normal", Vector3i.ZERO)
		if normal == Vector3i.ZERO:
			return
		var target := cell + normal
		var feet := Vector3i(int(floor(player.global_position.x)), int(floor(player.global_position.y)), int(floor(player.global_position.z)))
		if target == feet or target == feet + Vector3i(0, 1, 0) or target == feet + Vector3i(0, 2, 0):
			return
		if world.get_voxel(target) == 0:
			world.set_voxel_oriented(target, _selected_voxel_id(), _place_turns, _place_flip)
	else:
		world.set_voxel(cell, 0)


func _unhandled_input(event: InputEvent) -> void:
	if _state == "studio":
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		match key.physical_keycode:
			KEY_F7:
				if _state == "playing" or _state == "menu":
					_open_studio()
				get_viewport().set_input_as_handled()
			KEY_F8:
				if _state == "playing" or _state == "menu":
					_open_new_prefab_in_studio()
				get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				if _state == "menu":
					_resume()
				elif _state == "playing":
					_open_pause()
				get_viewport().set_input_as_handled()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0:
				if _state == "playing":
					var index := int(key.physical_keycode - KEY_1) if key.physical_keycode != KEY_0 else 9
					if index >= 0 and index < _hotbar_entries.size():
						_selected_slot = index
						_refresh_hotbar()
					get_viewport().set_input_as_handled()
			KEY_V:
				if _state == "playing":
					var third_person: bool = player.toggle_view()
					_show_toast("Vue troisième personne (TPS) · V pour revenir en FPS" if third_person else "Vue première personne (FPS) · V pour passer en TPS")
					get_viewport().set_input_as_handled()
			KEY_R:
				if _state == "playing":
					_place_turns = (_place_turns + 1) % 4
					_update_place_hint()
					_show_toast("Rotation du placement : %d°" % (_place_turns * 90))
					get_viewport().set_input_as_handled()
			KEY_F:
				if _state == "playing":
					_place_flip = not _place_flip
					_update_place_hint()
					_show_toast("Placement %s" % ("renversé verticalement" if _place_flip else "dans le sens normal"))
					get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed or _state != "playing" or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_handle_voxel_click(false)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_handle_voxel_click(true)
			get_viewport().set_input_as_handled()
