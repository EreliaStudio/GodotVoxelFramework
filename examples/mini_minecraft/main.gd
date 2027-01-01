extends Node3D
## Simple voxel game demo: streaming chunked world, first-person player, showcase models,
## Escape pause menu and the in-game Voxel Creator (F7).

const PlayerScript = preload("res://examples/mini_minecraft/player.gd")
const ThemeBuilder = preload("res://addons/voxel_framework/runtime/theme.gd")
const Ui = preload("res://addons/voxel_framework/runtime/creator/ui_helpers.gd")

const HOTBAR_REGISTRY_IDS := [8, 20, 21, 22, 23, 24, 15, 18, 17, 11]
const HOTBAR_SHORT_NAMES := {8: "Brique", 20: "Mur pierre", 21: "Muret pierre", 22: "Mur bois", 23: "Muret bois", 24: "Escalier pierre", 15: "Escalier bois", 18: "Pente pierre", 17: "Pente bois", 11: "Dalle pierre"}
const HOTBAR_PAGE_SIZE := 10
const INTERACTION_DISTANCE := 6.5
# Visual showcase props anchored to the spawn-room prefab layout (demo visuals only).
const SHOWCASE_HALL_FLOOR_Y := 11.02
const SHOWCASE_SMALL_FLOOR_Y := 17.02

var pack: VoxelContentPack
var snapshot: Dictionary = {}
var world: VoxelWorld
var player: CharacterBody3D
var _light_manager: VoxelLightManager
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
var _hotbar_pages: Array = []
var _hotbar_page := 0
var _selected_slot := 1
var _place_turns := 0
var _place_flip := false
var _state := "playing"
var _spawn_ready := false
var _structure_built := false
var _toast_time := 0.0
var _stats_timer := 0.0
var _mesher_ready := false

# ---- Multiplayer/session state (default: hidden solo = local dedicated server) ----
const DEFAULT_HOST_PORT := 7777
const SERVER_ANCHOR_OBSERVER_ID := 1000000
const PLAYER_INPUT_INTERVAL := 0.05

var _cli_args: PackedStringArray = PackedStringArray()
var _session_mode := "solo"
var _pack_hash := ""
var _player_name := "Joueur"
var _is_dedicated := false
var _dedicated_port := 7777
var _dedicated_ready_file := ""
var _dedicated_parent_pid := 0
var _ready_file_written := false
var _net_client: VoxelClient
var _net_server: VoxelServer
var _server_launcher: MiniServerLauncher
var _server_players: MiniServerPlayers
var _server_scripts: MiniServerScripts
var _cutscene_director: MiniCutsceneDirector
var _world_generator: MiniVoxelWorldGenerator
var _server_ready := false
var _spawn_position: Vector3 = Vector3.ZERO
var _spawn_chunks_cache: Array = []
var _client_spawn: Vector3 = Vector3.ZERO
var _teleported_once := false
var _join_host := "127.0.0.1"
var _join_port := 7777
var _join_world_id := "default"
var _host_port := DEFAULT_HOST_PORT
var _player_input_timer := 0.0
var _remote_players_root: Node3D
var _remote_proxies: Dictionary = {}
var _pause_address_edit: LineEdit
var _pause_save_edit: LineEdit
var _session_info_label: Label
var _reconnect_token := 0
var _main_menu: Control
var _main_menu_saves_box: VBoxContainer
var _main_menu_address_edit: LineEdit
var _load_slot := ""
var _local_server_extra_args: PackedStringArray = PackedStringArray()
var _host_refresh_delay := 0


func _ready() -> void:
	_cli_args = OS.get_cmdline_user_args()
	if _cli_args.has("--voxel-server"):
		call_deferred("_run_dedicated")
		return
	_parse_cli_session()
	_build_environment()
	pack = VoxelContentPack.load_or_create()
	# Game-layer content extensions/types are installed before the snapshot/hash so the
	# generic framework catalog (entities/effects) and game definitions are visible to runtime.
	MiniVoxelContent.install(pack)
	MiniVoxelVisuals.install(pack)
	snapshot = pack.build_snapshot(true)
	_pack_hash = VoxelContentPack.hash_directory(pack.pack_dir)
	_player_name = "Joueur %d" % (randi() % 900 + 100)
	_spawn_position = _resolve_spawn_position()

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
	player.position = _spawn_position
	add_child(player)
	world.set_stream_target(player.get_path())
	_light_manager = VoxelLightManager.new()
	_light_manager.name = "VoxelLightManager"
	add_child(_light_manager)
	_light_manager.world = world
	var player_camera = player.get("camera")
	if player_camera is Camera3D:
		_light_manager.camera = player_camera
	_cutscene_director = MiniCutsceneDirector.new()
	_cutscene_director.name = "CutsceneDirector"
	add_child(_cutscene_director)
	_cutscene_director.setup(player)

	showcase_root = Node3D.new()
	showcase_root.name = "ShowcaseModels"
	add_child(showcase_root)
	_spawn_showcase()
	_remote_players_root = Node3D.new()
	_remote_players_root.name = "RemotePlayers"
	add_child(_remote_players_root)

	_build_ui()
	_build_hotbar()
	studio = VoxelStudio.new()
	studio.name = "VoxelStudio"
	add_child(studio)
	studio.setup(pack, snapshot)
	studio.pack_saved.connect(_on_pack_saved)
	studio.opened.connect(_on_studio_opened)
	studio.closed.connect(_on_studio_closed)
	# Game-defined content + custom creator pages (see docs/EXTENDING_CONTENT.md & VISUAL_CONTENT.md).
	MiniVoxelContent.install(pack, studio)
	MiniVoxelVisuals.install(pack, studio)
	_build_main_menu()
	if _session_mode == "menu":
		world.set_local_observer_enabled(false)
		_enter_main_menu()
		return
	_enter_playing()
	match _session_mode:
		"host":
			_show_toast("Hébergement de la partie sur le port %d…" % _host_port)
		"client":
			_show_toast("Connexion à %s:%d…" % [_join_host, _join_port])
		_:
			_show_toast("Démarrage du serveur local (solo = multijoueur caché)…")
	call_deferred("_boot_session")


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
	environment.glow_enabled = true
	environment.glow_intensity = 0.45
	environment.glow_bloom = 0.08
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
	var hints := Ui.label("F7  Voxel Studio (contenu + prefabs) · F8  Nouveau prefab · Échap  Pause\nV  Vue FPS / TPS · 1–0  Voxel · Page↑/Page↓  Page de blocs · R  Tourner · F  Renverser\nClic gauche  Casser · Clic droit  Poser", "BodyLabel")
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
	box.add_child(Ui.divider())
	_session_info_label = Ui.muted("")
	_session_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_session_info_label.add_theme_font_size_override("font_size", 12)
	box.add_child(_session_info_label)
	_pause_address_edit = LineEdit.new()
	_pause_address_edit.text = "127.0.0.1:%d" % DEFAULT_HOST_PORT
	_pause_address_edit.placeholder_text = "hote:port (ex. 127.0.0.1:7777)"
	_pause_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_pause_address_edit)
	var net_row := Ui.hbox(8)
	box.add_child(net_row)
	var host_btn := Ui.button("Héberger sur ce port")
	host_btn.tooltip_text = "Serveur autoritaire hébergé par ce joueur (les amis se connectent à votre adresse)"
	host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_btn.pressed.connect(_on_host_button_pressed)
	net_row.add_child(host_btn)
	var join_btn := Ui.button("Rejoindre l'adresse")
	join_btn.tooltip_text = "Rejoindre une partie hébergée par un joueur ou un serveur dédié"
	join_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_btn.pressed.connect(_on_join_button_pressed)
	net_row.add_child(join_btn)
	var save_row := Ui.hbox(8)
	box.add_child(save_row)
	_pause_save_edit = LineEdit.new()
	_pause_save_edit.text = "slot1"
	_pause_save_edit.placeholder_text = "nom du slot de sauvegarde"
	_pause_save_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_row.add_child(_pause_save_edit)
	var save_btn := Ui.button("Sauvegarder")
	save_btn.tooltip_text = "Sauvegarde autoritaire (monde, joueur, journal des éditions) dans user://saves/"
	save_btn.pressed.connect(_on_save_button_pressed)
	save_row.add_child(save_btn)
	var load_btn := Ui.button("Charger")
	load_btn.tooltip_text = "Recharge le slot depuis un nouveau serveur local (solo)"
	load_btn.pressed.connect(_on_load_button_pressed)
	save_row.add_child(load_btn)
	var menu_btn := Ui.button("Menu principal")
	menu_btn.pressed.connect(_on_main_menu_button_pressed)
	box.add_child(menu_btn)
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
	if _session_info_label != null:
		_session_info_label.text = _session_description()


func _session_description() -> String:
	match _session_mode:
		"host":
			return "Session : serveur hébergé par ce joueur (port UDP %d) · %d joueur(s) connecté(s) · hash %s" % [_host_port, maxi(0, _net_server.get_players().size() - 1) if _net_server != null else 0, _pack_hash.left(12)]
		"client":
			var status := "connecté" if _net_client != null and _net_client.is_joined() else "connexion…"
			return "Session : client de %s:%d (%s) · %d joueur(s) · hash %s" % [_join_host, _join_port, status, _net_client.get_players().size() + 1 if _net_client != null else 1, _pack_hash.left(12)]
		"dedicated":
			return "Session : programme serveur dédié (port UDP %d) · hash %s" % [_dedicated_port, _pack_hash.left(12)]
		_:
			var host := "127.0.0.1:%d" % _join_port if _join_port > 0 else "serveur local"
			return "Session : solo = serveur dédié local caché (%s) · client ENet réel · hash %s" % [host, _pack_hash.left(12)]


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
	if _light_manager != null:
		_light_manager.enabled = false
	if _pause_menu != null:
		_pause_menu.visible = false
	if _hud != null:
		_hud.visible = false
	if player != null:
		player.set_playing(false)


func _on_studio_closed() -> void:
	_state = "playing"
	if _light_manager != null:
		_light_manager.enabled = true
		_light_manager.refresh()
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
	_pack_hash = VoxelContentPack.hash_directory(pack.pack_dir)
	if studio != null:
		studio.on_pack_reloaded(pack, snapshot)
	showcase_mesh_cache.clear()
	_spawn_showcase()
	_build_hotbar()
	if _is_dedicated:
		return
	if _session_mode == "host":
		if _world_generator != null:
			_world_generator.clear_column_cache()
		world.set_registry(snapshot["registry"])
		if _net_server != null:
			_net_server.reset_journal()
			_net_server.pack_hash = _pack_hash
		world.reload_content()
		_spawn_ready = false
		_structure_built = false
		_server_ready = false
		_teleported_once = false
		_host_refresh_delay = 2
		if player != null:
			player.set_playing(false)
		_show_toast("Pack rechargé : salle et parcours reconstruits (les clients doivent recharger le pack)")
		return
	# Clients and hidden-solo mode: reconnect to an authoritative server that loads the new
	# pack from disk (solo launches a fresh hidden local server subprocess).
	_load_slot = ""
	world.set_registry(snapshot["registry"])
	if player != null:
		player.set_playing(false)
	_reset_session_state()
	_shutdown_network_session()
	if _session_mode == "client":
		_show_toast("Pack rechargé : reconnexion à %s:%d…" % [_join_host, _join_port])
		call_deferred("_reconnect_after_pack_save")
	else:
		_show_toast("Pack rechargé : redémarrage du serveur local…")
		call_deferred("_restart_solo_after_pack_save")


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
	var custom: Dictionary = snapshot.get("custom", {})
	var has_entities := custom.has(MiniVoxelVisuals.ENTITY_GOLEM) or custom.has(MiniVoxelVisuals.ENTITY_STATUE)
	if has_entities:
		# Generic framework visual entities (see docs/VISUAL_CONTENT.md). Gameplay systems
		# (AI, health, equipment...) and future visual effects live in game scripts/subclasses.
		var sentinel := VoxelVisualEntity.new()
		showcase_root.add_child(sentinel)
		if sentinel.setup_from_snapshot(snapshot, MiniVoxelVisuals.ENTITY_GOLEM, showcase_mesh_cache):
			sentinel.position = Vector3(3.6, SHOWCASE_HALL_FLOOR_Y, 6.8)
			sentinel.rotation_degrees = Vector3(0.0, -28.0, 0.0)
			if not sentinel.play_animation("walk"):
				sentinel.play_animation("idle")
		else:
			sentinel.queue_free()
		var idle_sentinel := VoxelVisualEntity.new()
		showcase_root.add_child(idle_sentinel)
		if idle_sentinel.setup_from_snapshot(snapshot, MiniVoxelVisuals.ENTITY_GOLEM, showcase_mesh_cache):
			idle_sentinel.position = Vector3(2.0, SHOWCASE_SMALL_FLOOR_Y, -8.8)
			idle_sentinel.rotation_degrees = Vector3(0.0, 24.0, 0.0)
			idle_sentinel.play_animation("idle")
		else:
			idle_sentinel.queue_free()
		var guardian := VoxelVisualEntity.new()
		showcase_root.add_child(guardian)
		if guardian.setup_from_snapshot(snapshot, MiniVoxelVisuals.ENTITY_STATUE, showcase_mesh_cache):
			guardian.position = Vector3(6.4, SHOWCASE_HALL_FLOOR_Y, 13.6)
			guardian.rotation_degrees = Vector3(0.0, 205.0, 0.0)
		else:
			guardian.queue_free()
		return
	# Fallback when the game-layer visual definitions are absent (e.g. stripped pack).
	var model: VoxelModel = models["golem"]
	var entries := [
		{"pos": Vector3(4.8, SHOWCASE_HALL_FLOOR_Y, 6.8), "yaw": -28.0, "scale": 0.55, "anim": "walk"},
		{"pos": Vector3(2.0, SHOWCASE_SMALL_FLOOR_Y, -8.8), "yaw": 24.0, "scale": 0.5, "anim": "idle"},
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
		statue.position = Vector3(6.4, SHOWCASE_HALL_FLOOR_Y, 13.6)
		statue.rotation_degrees = Vector3(0.0, 205.0, 0.0)
		statue.scale = Vector3.ONE * 0.55
		showcase_root.add_child(statue)


func _build_hotbar() -> void:
	if _hotbar == null:
		return
	# Every voxel of the pack is available in the creative hotbar: preferred blocks first
	# (keys 1-0 on the first page), then all remaining voxels sorted by registry id on extra
	# pages (Page↑/Page↓). Blocks authored in Voxel Studio therefore become placeable as soon
	# as the pack is saved/reloaded, without editing this script.
	var by_id: Dictionary = {}
	for id in pack.voxel_defs:
		by_id[int(pack.voxel_defs[id].get("registry_id", 0))] = pack.voxel_defs[id]
	var ordered_ids: Array = []
	for rid in HOTBAR_REGISTRY_IDS:
		if by_id.has(rid) and not ordered_ids.has(rid):
			ordered_ids.append(rid)
	var extra_ids: Array = []
	for rid in by_id:
		if int(rid) > 0 and not ordered_ids.has(rid):
			extra_ids.append(int(rid))
	extra_ids.sort()
	ordered_ids.append_array(extra_ids)
	var all_entries: Array = []
	for rid in ordered_ids:
		var def: Dictionary = by_id[rid]
		all_entries.append({
			"registry_id": int(rid),
			"name": str(HOTBAR_SHORT_NAMES.get(rid, def.get("name", "Voxel"))),
			"color": VoxelContentPack.color_of(def.get("fallback_color", [0.7, 0.76, 0.86, 1.0])),
		})
	_hotbar_pages.clear()
	for i in range(0, all_entries.size(), HOTBAR_PAGE_SIZE):
		_hotbar_pages.append(all_entries.slice(i, mini(i + HOTBAR_PAGE_SIZE, all_entries.size())))
	if _hotbar_pages.is_empty():
		_hotbar_pages.append([])
	_hotbar_page = clampi(_hotbar_page, 0, _hotbar_pages.size() - 1)
	_hotbar_entries = _hotbar_pages[_hotbar_page]
	_selected_slot = clampi(_selected_slot, 0, maxi(0, _hotbar_entries.size() - 1))
	_refresh_hotbar()
	_update_place_hint()


func _change_hotbar_page(delta: int) -> void:
	if _hotbar_pages.size() <= 1:
		return
	_hotbar_page = posmod(_hotbar_page + delta, _hotbar_pages.size())
	_hotbar_entries = _hotbar_pages[_hotbar_page]
	_selected_slot = 0
	_refresh_hotbar()
	_update_place_hint()
	_show_toast("Blocs · page %d/%d" % [_hotbar_page + 1, _hotbar_pages.size()])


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
	var page_info := "Page %d/%d (Page↑/Page↓)" % [_hotbar_page + 1, maxi(1, _hotbar_pages.size())]
	_hotbar_hint.text = "Clic gauche : casser · Clic droit : poser · 1–0 : voxel · %s · R : tourner · F : renverser · V : vue FPS/TPS · F7 : créateur\nPlacement : rotation %s · %s" % [page_info, angles[_place_turns], "renversé verticalement" if _place_flip else "sens normal"]


func _selected_voxel_id() -> int:
	if _selected_slot >= 0 and _selected_slot < _hotbar_entries.size():
		return int(_hotbar_entries[_selected_slot]["registry_id"])
	return 1


## Resolves the spawn marker of the spawn-room prefab placed at world origin.
func _resolve_spawn_position() -> Vector3:
	var loaded := PrefabRuntime.load_prefab(MiniVoxelWorldGenerator.SPAWN_PREFAB_ID, MiniVoxelWorldGenerator.PREFAB_DIR)
	if not bool(loaded.get("ok", false)):
		push_warning("spawn prefab introuvable : %s" % str(loaded.get("error", "")))
		return Vector3.ZERO
	var built := PrefabRuntime.build_prefab(loaded.get("data", {}) as Dictionary, Vector3i.ZERO, 0)
	var marker := PrefabRuntime.find_marker(built.get("markers", []) as Array, MiniVoxelWorldGenerator.SPAWN_MARKER_TAG)
	var pos = marker.get("position", Vector3.ZERO)
	return pos if pos is Vector3 else Vector3.ZERO


## Waits for every chunk intersecting the spawn prefabs inserted at world origin.
func _spawn_chunks_loaded() -> bool:
	if world == null:
		return false
	if _spawn_chunks_cache.is_empty():
		var chunk_size := world.get_chunk_size()
		var seen: Dictionary = {}
		for prefab_id in MiniVoxelWorldGenerator.SPAWNED_PREFABS:
			var loaded := PrefabRuntime.load_prefab(str(prefab_id), MiniVoxelWorldGenerator.PREFAB_DIR)
			if not bool(loaded.get("ok", false)):
				continue
			var built := PrefabRuntime.build_prefab(loaded.get("data", {}) as Dictionary, Vector3i.ZERO, 0)
			for edit_variant in built.get("edits", []):
				if not (edit_variant is Dictionary):
					continue
				var cell: Vector3i = (edit_variant as Dictionary).get("cell", Vector3i.ZERO)
				seen[Vector3i(floori(float(cell.x) / float(chunk_size)), floori(float(cell.y) / float(chunk_size)), floori(float(cell.z) / float(chunk_size)))] = true
		_spawn_chunks_cache = seen.keys()
	if _spawn_chunks_cache.is_empty():
		return false
	for coord in _spawn_chunks_cache:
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
	if _is_dedicated:
		_process_dedicated()
		return
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time < 0.8:
			_toast_label.modulate.a = clampf(_toast_time / 0.8, 0.0, 1.0)
	_update_player_input(delta)
	if not _spawn_ready and world != null and player != null:
		if _session_mode == "host":
			if _host_refresh_delay > 0:
				_host_refresh_delay -= 1
			elif not _structure_built and _spawn_chunks_loaded():
				_server_build_structure()
		elif not _structure_built and _server_ready and _spawn_chunks_loaded():
			_structure_built = true
			if not _teleported_once:
				player.teleport(_client_spawn)
				_teleported_once = true
			player.velocity = Vector3.ZERO
			_spawn_ready = true
			if _state == "playing":
				player.set_playing(true)
			if _session_mode == "client":
				_show_toast("Connecté à %s:%d · salle et parcours prêts" % [_join_host, _join_port])
			else:
				_show_toast("Salle et parcours prêts (serveur local caché) · V TPS · F7 créateur")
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
			if _net_client != null and _net_client.is_joined():
				_net_client.request_voxel_edit(target, _selected_voxel_id(), _place_turns, _place_flip)
			else:
				world.set_voxel_oriented(target, _selected_voxel_id(), _place_turns, _place_flip)
	else:
		if _net_client != null and _net_client.is_joined():
			_net_client.request_voxel_edit(cell, 0, 0, false)
		else:
			world.set_voxel(cell, 0)


func _unhandled_input(event: InputEvent) -> void:
	if _state == "studio" or _state == "main_menu":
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
						_update_place_hint()
					get_viewport().set_input_as_handled()
			KEY_PAGEUP:
				if _state == "playing":
					_change_hotbar_page(-1)
					get_viewport().set_input_as_handled()
			KEY_PAGEDOWN:
				if _state == "playing":
					_change_hotbar_page(1)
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


# ===========================================================================
# Multiplayer session layer (authoritative ENet server / network client)
# ===========================================================================

func _exit_tree() -> void:
	if _server_launcher != null:
		_server_launcher.stop()
	if _net_client != null:
		_net_client.stop()
	if _net_server != null:
		_net_server.stop()


func _parse_address(text: String, fallback_host: String = "127.0.0.1", fallback_port: int = DEFAULT_HOST_PORT) -> Dictionary:
	var clean := text.strip_edges()
	if clean == "":
		return {"host": fallback_host, "port": fallback_port}
	if clean.is_valid_int():
		return {"host": fallback_host, "port": int(clean)}
	var colon := clean.rfind(":")
	if colon > 0 and colon < clean.length() - 1:
		var host := clean.substr(0, colon).strip_edges()
		var port_text := clean.substr(colon + 1).strip_edges()
		if port_text.is_valid_int():
			return {"host": host if host != "" else fallback_host, "port": int(port_text)}
	return {"host": clean, "port": fallback_port}


func _parse_cli_session() -> void:
	if MiniServerLauncher.has_arg(_cli_args, "--host"):
		_session_mode = "host"
		var raw := MiniServerLauncher.get_arg(_cli_args, "--host", str(DEFAULT_HOST_PORT))
		if raw.begins_with("--"):
			raw = str(DEFAULT_HOST_PORT)
		_host_port = int(_parse_address(raw, "0.0.0.0", DEFAULT_HOST_PORT).port)
	elif MiniServerLauncher.has_arg(_cli_args, "--join"):
		_session_mode = "client"
		var target := MiniServerLauncher.get_arg(_cli_args, "--join", "127.0.0.1:%d" % DEFAULT_HOST_PORT)
		if target.begins_with("--"):
			target = "127.0.0.1:%d" % DEFAULT_HOST_PORT
		var parsed := _parse_address(target, "127.0.0.1", DEFAULT_HOST_PORT)
		_join_host = str(parsed.host)
		_join_port = int(parsed.port)
	elif MiniServerLauncher.has_arg(_cli_args, "--load-save") or MiniServerLauncher.has_arg(_cli_args, "--solo"):
		_session_mode = "solo"
		var slot_arg := MiniServerLauncher.get_arg(_cli_args, "--load-save", "")
		if slot_arg != "" and not slot_arg.begins_with("--"):
			_load_slot = slot_arg
	else:
		_session_mode = "menu"
	if MiniServerLauncher.has_arg(_cli_args, "--world"):
		var world_arg := MiniServerLauncher.get_arg(_cli_args, "--world", "default")
		if world_arg != "" and not world_arg.begins_with("--"):
			_join_world_id = world_arg
	if MiniServerLauncher.has_arg(_cli_args, "--port"):
		var p_raw := MiniServerLauncher.get_arg(_cli_args, "--port", str(DEFAULT_HOST_PORT))
		if not p_raw.begins_with("--") and p_raw.is_valid_int():
			if _session_mode == "host":
				_host_port = int(p_raw)
			_join_port = int(p_raw) if _session_mode == "client" else _join_port


func _run_dedicated() -> void:
	_is_dedicated = true
	_session_mode = "dedicated"
	_dedicated_port = int(MiniServerLauncher.get_arg(_cli_args, "--port", "7777"))
	_dedicated_ready_file = MiniServerLauncher.get_arg(_cli_args, "--ready-file", "")
	var parent_text := MiniServerLauncher.get_arg(_cli_args, "--parent-pid", "0")
	_dedicated_parent_pid = int(parent_text) if parent_text.is_valid_int() else 0
	pack = VoxelContentPack.load_or_create()
	MiniVoxelContent.install(pack)
	MiniVoxelVisuals.install(pack)
	snapshot = pack.build_snapshot(true)
	_pack_hash = VoxelContentPack.hash_directory(pack.pack_dir)
	_spawn_position = _resolve_spawn_position()
	var load_slot := MiniServerLauncher.get_arg(_cli_args, "--load-save", "")
	var save_data: Dictionary = {}
	var spawn := _spawn_position
	if load_slot != "":
		save_data = VoxelSaveStore.read_slot(load_slot)
		if not VoxelSaveStore.is_compatible(save_data, _pack_hash):
			print("[voxel-server] cannot load save '%s' (missing, invalid or pack mismatch)" % load_slot)
			get_tree().quit(3)
			return
		var saved_player: Dictionary = VoxelSaveStore.decode_player(save_data.get("player", {}))
		var saved_pos = saved_player.get("position", _spawn_position)
		if saved_pos is Vector3:
			spawn = saved_pos
	world = VoxelWorld.new()
	world.name = "DedicatedWorld"
	world.set_seed(2026)
	world.set_voxel_size(1.0)
	world.set_chunk_size(16)
	world.set_view_distance(3)
	world.set_vertical_radius(2)
	var saved_world: Dictionary = save_data.get("world", {})
	if not saved_world.is_empty():
		world.set_seed(int(saved_world.get("seed", 2026)))
		world.set_voxel_size(float(saved_world.get("voxel_size", 1.0)))
		world.set_chunk_size(int(saved_world.get("chunk_size", 16)))
		world.set_view_distance(int(saved_world.get("view_distance", 3)))
		world.set_vertical_radius(int(saved_world.get("vertical_radius", 2)))
	world.set_worker_threads(clampi(OS.get_processor_count(), 2, 4))
	world.set_registry(snapshot["registry"])
	world.set_local_observer_enabled(false)
	world.set_stream_center(spawn)
	_world_generator = MiniVoxelWorldGenerator.new(pack)
	_world_generator.attach(world)
	add_child(world)
	# Persistent anchor around the spawn/saved position: keeps the lobby/room/course area
	# resident before the first player connects and while the server is empty.
	world.set_stream_observer(SERVER_ANCHOR_OBSERVER_ID, spawn, 2, 1, -500)
	_net_server = VoxelServer.new()
	_net_server.name = "VoxelServer"
	_net_server.world = world
	_net_server.pack_hash = _pack_hash
	_net_server.default_spawn = spawn
	_net_server.server_name = "Godot Voxel Framework — serveur dédié" if load_slot == "" else "Godot Voxel Framework — sauvegarde %s" % load_slot
	_net_server.server_authoritative_players = true
	add_child(_net_server)
	_net_server.event_received.connect(_on_network_event)
	_net_server.message_received.connect(_on_server_client_message)
	_ensure_server_players()
	_ensure_server_scripts()
	var started := _net_server.start(_dedicated_port, {"pack_hash": _pack_hash, "chunks_per_tick": 4, "allow_remote_interest": true})
	if not started:
		print("[voxel-server] failed to listen on UDP %d" % _dedicated_port)
		get_tree().quit(2)
		return
	if not save_data.is_empty():
		var imported := _net_server.import_journal_edits(save_data.get("edits", []))
		var meta: Dictionary = save_data.get("meta", {})
		_structure_built = bool(meta.get("structure_built", true))
		_server_ready = _structure_built
		if _structure_built:
			_net_server.mark_game_ready({"loaded_save": load_slot, "room": true, "course": true, "pack_hash": _pack_hash, "spawn": spawn})
			_ready_file_written = true
			_write_dedicated_ready_file()
		print("[voxel-server] loaded save '%s': %d edits restored, spawn %s" % [load_slot, imported, str(spawn)])
	print("[voxel-server] listening on UDP %d · pack %s" % [_dedicated_port, _pack_hash.left(12)])


func _write_dedicated_ready_file() -> void:
	if _dedicated_ready_file == "":
		return
	var file := FileAccess.open(_dedicated_ready_file, FileAccess.WRITE)
	if file != null:
		file.store_string("ready %d\n" % _dedicated_port)


func _process_dedicated() -> void:
	if _dedicated_parent_pid > 0 and not MiniServerLauncher.is_parent_alive(_dedicated_parent_pid):
		print("[voxel-server] parent process ended, shutting down")
		if _net_server != null:
			_net_server.stop()
		get_tree().quit(0)
		return
	if not _structure_built and world != null and _spawn_chunks_loaded():
		_server_build_structure()
	if _structure_built and not _ready_file_written:
		_ready_file_written = true
		_write_dedicated_ready_file()


## Dedicated server game-side message handler: clients request authoritative saves (the file
## is written on the server's filesystem, then all clients receive a `save_result` event).
func _on_server_client_message(peer_id: int, kind: String, data: Variant) -> void:
	if kind == "save_game":
		var slot := "slot1"
		if data is Dictionary and data.has("slot"):
			slot = VoxelSaveStore.sanitize_slot(str(data["slot"]))
		var primary := _net_server.get_player(peer_id)
		if primary.is_empty():
			primary = VoxelSaveStore.decode_player(VoxelSaveStore.read_slot(_load_slot).get("player", {})) if _load_slot != "" else {"name": "Joueur", "position": _spawn_position}
		if not (primary.get("position") is Vector3):
			primary["position"] = _spawn_position
		var result := _write_authoritative_save(slot, primary, {"structure_built": _structure_built})
		print("[voxel-server] save '%s' requested by peer %d: %s edits, player %s at %s" % [slot, peer_id, str(result.get("edits", 0)), str(primary.get("name", "?")), str(primary.get("position", "?"))])
		_net_server.broadcast_event("save_result", {"ok": bool(result.get("ok", false)), "slot": slot, "error": str(result.get("error", "")), "edits": int(result.get("edits", 0))}, 0)


func _write_authoritative_save(slot: String, primary_player: Dictionary, extra: Dictionary = {}) -> Dictionary:
	if _net_server == null or _net_server.world == null or not _net_server.is_running():
		return {"ok": false, "slot": slot, "error": "no_authoritative_server", "edits": 0}
	if not extra.has("structure_built"):
		extra["structure_built"] = _structure_built
	var data := VoxelSaveStore.capture(_net_server, primary_player, extra)
	return VoxelSaveStore.write_slot(slot, data)


## Spawn prefabs (room + physics course) are baked into chunks by MiniVoxelWorldGenerator
## (`height` → `spawn_prefabs`), so there are no structure edits to journal. Once the spawn
## chunks are resident, mark the session game-ready for connected/late clients.
func _server_build_structure() -> bool:
	if _structure_built or world == null:
		return false
	_structure_built = true
	_server_ready = true
	print("[spawn] generator prefab chunks ready near spawn (room + physics course + trees/rocks)")
	if _net_server != null:
		_net_server.mark_game_ready({"room": true, "course": true, "pack_hash": _pack_hash, "spawn": _spawn_position})
	if not _is_dedicated and player != null:
		player.teleport(_spawn_position)
		player.velocity = Vector3.ZERO
		if _server_players != null:
			_server_players.teleport_player(VoxelServer.LOCAL_PLAYER_ID, _spawn_position, 0.0)
		_spawn_ready = true
		_teleported_once = true
		if _state == "playing":
			player.set_playing(true)
		_show_toast("Partie hébergée sur le port %d · salle et parcours prêts" % _host_port)
	return true


func _boot_session() -> void:
	match _session_mode:
		"host":
			_start_host(_host_port)
		"client":
			_connect_client(_join_host, _join_port)
		_:
			await _start_solo(_load_slot)


func _reset_session_state() -> void:
	_spawn_ready = false
	_structure_built = false
	_server_ready = false
	_teleported_once = false
	_host_refresh_delay = 0
	_spawn_chunks_cache.clear()
	_client_spawn = _spawn_position
	_player_input_timer = 0.0
	if _cutscene_director != null:
		_cutscene_director.reset()
	_clear_remote_proxies()
	if player != null:
		player.set_playing(false)
		player.velocity = Vector3.ZERO


func _shutdown_network_session() -> void:
	_reconnect_token += 1
	if _net_client != null:
		_net_client.stop()
	if _server_launcher != null:
		_server_launcher.stop()
	if _net_server != null:
		_net_server.stop()
	if _server_scripts != null:
		_server_scripts.stop_all()
	if _server_players != null:
		_server_players.clear()
	if _cutscene_director != null:
		_cutscene_director.reset()
	_clear_remote_proxies()
	if _world_generator != null and _world_generator.is_attached():
		_world_generator.detach()
	if world != null:
		world.clear_stream_observers()
		world.set_local_observer_enabled(true)


func _show_session_error(text: String) -> void:
	print("[network] ", text)
	_show_toast("Réseau : " + text)


func _start_solo(slot: String = "") -> void:
	_session_mode = "solo"
	_load_slot = slot
	_shutdown_network_session()
	_local_server_extra_args = PackedStringArray()
	if slot != "":
		_local_server_extra_args.append("--load-save")
		_local_server_extra_args.append(slot)
	world.set_local_observer_enabled(true)
	world.set_registry(snapshot["registry"])
	world.clear_stream_observers()
	world.reload_content()
	world.set_stream_target(player.get_path())
	player.teleport(_spawn_position)
	_reset_session_state()
	_show_toast("Chargement de la sauvegarde « %s »…" % slot if slot != "" else "Démarrage du serveur local (multijoueur caché)…")
	if _server_launcher == null:
		_server_launcher = MiniServerLauncher.new()
		_server_launcher.name = "LocalServerLauncher"
		add_child(_server_launcher)
	var token := _reconnect_token
	var options: Dictionary = {}
	if not _local_server_extra_args.is_empty():
		options["extra_server_args"] = _local_server_extra_args
	var result: Dictionary = await _server_launcher.launch_and_wait(0, options)
	if token != _reconnect_token:
		return
	if not bool(result.get("ok", false)):
		_show_session_error("serveur local indisponible (%s)" % str(result.get("error", "?")))
		return
	_connect_client("127.0.0.1", int(result["port"]))


func _connect_client(host: String, port: int) -> void:
	_join_host = host
	_join_port = port
	if _world_generator != null and _world_generator.is_attached():
		_world_generator.detach()
	if _net_client == null:
		_net_client = VoxelClient.new()
		_net_client.name = "VoxelClient"
		add_child(_net_client)
		_net_client.joined.connect(_on_client_joined)
		_net_client.rejected.connect(_on_client_rejected)
		_net_client.disconnected.connect(_on_client_disconnected)
		_net_client.connection_failed.connect(_on_client_connection_failed)
		_net_client.game_ready.connect(_on_client_game_ready)
		_net_client.event_received.connect(_on_network_event)
		_net_client.players_changed.connect(func(_players): _sync_remote_proxies_from_network())
		_net_client.player_joined.connect(func(_info): _sync_remote_proxies_from_network())
		_net_client.player_left.connect(func(_id): _sync_remote_proxies_from_network())
		_net_client.player_updated.connect(func(_info): _sync_remote_proxies_from_network())
		_net_client.local_player_state_updated.connect(_on_local_player_state_updated)
		_net_client.message_received.connect(_on_client_message)
	_net_client.stop()
	world.set_local_observer_enabled(true)
	world.clear_stream_observers()
	world.set_registry(snapshot["registry"])
	world.reload_content()
	world.set_stream_target(player.get_path())
	player.teleport(_spawn_position)
	_reset_session_state()
	_net_client.world = world
	_net_client.pack_hash = _pack_hash
	_net_client.player_name = _player_name
	_net_client.auto_remote_observers = true
	_show_toast("Connexion à %s:%d…" % [host, port])
	var started: bool = _net_client.start(host, port, {
		"pack_hash": _pack_hash,
		"name": _player_name,
		"join_data": {"yaw": 0.0, "world_id": _join_world_id},
	})
	if not started:
		_show_session_error("connexion impossible à %s:%d" % [host, port])


func _start_host(port: int) -> void:
	_shutdown_network_session()
	_session_mode = "host"
	_host_port = port
	world.set_local_observer_enabled(true)
	world.set_registry(snapshot["registry"])
	world.clear_stream_observers()
	if _world_generator == null:
		_world_generator = MiniVoxelWorldGenerator.new(pack)
	_world_generator.attach(world)
	world.reload_content()
	world.set_stream_target(player.get_path())
	player.teleport(_spawn_position)
	_reset_session_state()
	# World reload happens on its next _process; wait two frames so the generator/streaming
	# starts on the freshly loaded registry before checking spawn prefab chunks.
	_host_refresh_delay = 2
	if _net_server == null:
		_net_server = VoxelServer.new()
		_net_server.name = "VoxelServer"
		add_child(_net_server)
		_net_server.event_received.connect(_on_network_event)
		_net_server.peer_joined.connect(func(_id, _info): _sync_remote_proxies_from_network())
		_net_server.peer_left.connect(func(_id): _sync_remote_proxies_from_network())
		_net_server.player_state_updated.connect(_on_server_player_state_updated)
		_net_server.message_received.connect(_on_server_client_message)
	_net_server.world = world
	_net_server.pack_hash = _pack_hash
	_net_server.default_spawn = _spawn_position
	_net_server.server_name = "%s — partie hébergée" % _player_name
	_net_server.server_authoritative_players = true
	_ensure_server_players()
	_ensure_server_scripts()
	if _cutscene_director != null:
		_cutscene_director.local_peer_id = VoxelServer.LOCAL_PLAYER_ID
	var started: bool = _net_server.start(port, {"pack_hash": _pack_hash, "chunks_per_tick": 4, "allow_remote_interest": true})
	if not started:
		_show_session_error("port UDP %d indisponible pour l'hébergement" % port)
		return
	_net_server.register_local_player({"name": _player_name, "position": _spawn_position, "yaw": 0.0, "third_person": false})
	if _server_players != null:
		_server_players.add_player(VoxelServer.LOCAL_PLAYER_ID, _net_server.get_player(VoxelServer.LOCAL_PLAYER_ID))
	_show_toast("Serveur hébergé sur le port %d · en attente de joueurs" % port)


func _on_client_joined(_info: Dictionary) -> void:
	if _net_client == null:
		return
	if _cutscene_director != null:
		_cutscene_director.local_peer_id = _net_client.get_local_peer_id()
	_client_spawn = _net_client.get_spawn()
	_server_ready = false
	_structure_built = false
	_spawn_ready = false
	_teleported_once = true
	player.teleport(_client_spawn)
	world.set_stream_target(player.get_path())
	_sync_remote_proxies_from_network()


func _on_client_game_ready(_meta: Dictionary) -> void:
	_server_ready = true
	_sync_remote_proxies_from_network()


func _on_client_rejected(info: Dictionary) -> void:
	_show_session_error("connexion refusée (%s)" % str(info.get("reason", "inconnu")))
	if str(info.get("reason", "")) == "pack_hash_mismatch":
		_show_toast("Pack différent du serveur : %s… (serveur %s…)" % [_pack_hash.left(8), str(info.get("server_hash", "")).left(8)])


func _on_client_disconnected(reason: String) -> void:
	_server_ready = false
	if _spawn_ready:
		_show_session_error("déconnecté (%s)" % reason)


func _on_client_connection_failed() -> void:
	_show_session_error("connexion à %s:%d impossible" % [_join_host, _join_port])


func _on_network_event(event_name: String, data: Variant, sender_peer: int) -> void:
	print("[event] %s from peer %d: %s" % [event_name, sender_peer, str(data)])
	if event_name == "save_result" and data is Dictionary:
		var info: Dictionary = data
		if bool(info.get("ok", false)):
			_show_toast("Partie sauvegardée : « %s » (%d éditions)" % [str(info.get("slot", "?")), int(info.get("edits", 0))])
		else:
			_show_session_error("sauvegarde impossible (%s)" % str(info.get("error", "?")))
		if _main_menu != null and _main_menu.visible:
			_refresh_main_menu_saves()
	elif event_name == "toast" and data != null:
		_show_toast(str(data))


func _ensure_server_players() -> MiniServerPlayers:
	if _server_players == null:
		_server_players = MiniServerPlayers.new()
		_server_players.name = "ServerPlayers"
		add_child(_server_players)
	_server_players.setup(world, _net_server)
	return _server_players


## Sends the local player's input command (never its position) to the authoritative server.
## Host sessions feed the in-process server simulation directly; clients use an unreliable
## custom message handled by `MiniServerPlayers` on the server process.
func _ensure_server_scripts() -> MiniServerScripts:
	if _server_scripts == null:
		_server_scripts = MiniServerScripts.new()
		_server_scripts.name = "ServerScripts"
		add_child(_server_scripts)
		_server_scripts.script_message.connect(_on_script_message)
	_server_scripts.setup(world, _net_server, _server_players)
	return _server_scripts


## Runs a data-only server-side script (from `mods/mini_minecraft/scripts/`); callable from
## game/server logic (events, triggers, admin commands, tests). Returns the runner id or 0.
func run_server_script(script_id: String, context: Dictionary = {}) -> int:
	if _server_scripts == null:
		return 0
	return _server_scripts.run_script(script_id, context)


## Host local visual side of server scripts (camera/lock); remote clients get the same
## payloads through `VoxelClient.message_received("voxel_script", ...)`.
func _on_script_message(payload: Dictionary) -> void:
	if _session_mode == "host" and _cutscene_director != null:
		_cutscene_director.handle_message(payload)


func _on_client_message(kind: String, data: Variant) -> void:
	if kind == "voxel_script" and data is Dictionary and _cutscene_director != null:
		_cutscene_director.handle_message(data)


func _update_player_input(delta: float) -> void:
	if player == null or world == null:
		return
	_player_input_timer -= delta
	if _player_input_timer > 0.0:
		return
	_player_input_timer = PLAYER_INPUT_INTERVAL
	if not _spawn_ready:
		return
	var input: Dictionary = player.get_input_state()
	if _session_mode == "host" and _net_server != null and _net_server.is_running() and _server_players != null:
		_server_players.submit_input(VoxelServer.LOCAL_PLAYER_ID, input)
	elif _net_client != null and _net_client.is_joined():
		_net_client.send_message("player_input", input, false)


## Authoritative state pushed by the in-process server for the local host player.
func _on_server_player_state_updated(peer_id: int, state: Dictionary) -> void:
	_sync_remote_proxies_from_network()
	if peer_id == VoxelServer.LOCAL_PLAYER_ID and player != null and _spawn_ready:
		player.apply_server_state(state)


## Authoritative state pushed by the server for this client's own player.
func _on_local_player_state_updated(state: Dictionary) -> void:
	if player != null and _spawn_ready:
		player.apply_server_state(state)


func _proxy_color(peer_id: int) -> Color:
	var palette := [Color("#4FB3FF"), Color("#FF8A5B"), Color("#7BE08A"), Color("#E58CFF"), Color("#FFD166"), Color("#63E6E2")]
	return palette[absi(peer_id) % palette.size()]


func _sync_remote_proxies_from_network() -> void:
	if _remote_players_root == null:
		return
	var players: Dictionary = {}
	var local_id := 0
	if _session_mode == "host" and _net_server != null and _net_server.is_running():
		players = _net_server.get_players()
		local_id = 1
	elif _net_client != null and _net_client.is_joined():
		players = _net_client.get_players()
		local_id = _net_client.get_local_peer_id()
	_update_remote_proxies(players, local_id)


func _update_remote_proxies(players: Dictionary, local_id: int) -> void:
	var seen: Dictionary = {}
	for key in players:
		var peer_id := int(key)
		if peer_id == local_id or peer_id <= 0:
			continue
		var info: Dictionary = players[key]
		if not (info.get("position") is Vector3):
			continue
		seen[peer_id] = true
		var proxy: MiniRemotePlayerProxy = _remote_proxies.get(peer_id)
		if proxy == null:
			proxy = MiniRemotePlayerProxy.new()
			proxy.name = "Remote_%d" % peer_id
			_remote_players_root.add_child(proxy)
			proxy.setup(info, _proxy_color(peer_id))
			_remote_proxies[peer_id] = proxy
		else:
			proxy.apply_state(info)
	for existing in _remote_proxies.keys():
		if not seen.has(int(existing)):
			var old: Node = _remote_proxies[existing]
			_remote_proxies.erase(existing)
			if old != null:
				old.queue_free()


func _clear_remote_proxies() -> void:
	for key in _remote_proxies.keys():
		var node: Node = _remote_proxies[key]
		if node != null:
			node.queue_free()
	_remote_proxies.clear()


func _reconnect_after_pack_save() -> void:
	var token := _reconnect_token
	await get_tree().process_frame
	if token != _reconnect_token:
		return
	_connect_client(_join_host, _join_port)


func _restart_solo_after_pack_save() -> void:
	var token := _reconnect_token
	if _server_launcher == null:
		_server_launcher = MiniServerLauncher.new()
		_server_launcher.name = "LocalServerLauncher"
		add_child(_server_launcher)
	var options: Dictionary = {}
	if not _local_server_extra_args.is_empty():
		options["extra_server_args"] = _local_server_extra_args
	var result: Dictionary = await _server_launcher.launch_and_wait(0, options)
	if token != _reconnect_token:
		return
	if not bool(result.get("ok", false)):
		_show_session_error("serveur local indisponible (%s)" % str(result.get("error", "?")))
		return
	_connect_client("127.0.0.1", int(result["port"]))


# ---- Pause menu multiplayer controls ----

func _on_host_button_pressed() -> void:
	if _pause_address_edit == null or _is_dedicated:
		return
	var parsed := _parse_address(_pause_address_edit.text, "0.0.0.0", DEFAULT_HOST_PORT)
	_resume()
	_start_host(int(parsed["port"]))


func _on_join_button_pressed() -> void:
	if _pause_address_edit == null or _is_dedicated:
		return
	var parsed := _parse_address(_pause_address_edit.text, "127.0.0.1", DEFAULT_HOST_PORT)
	_resume()
	_shutdown_network_session()
	_session_mode = "client"
	_join_host = str(parsed["host"])
	_join_port = int(parsed["port"])
	_connect_client(_join_host, _join_port)


# ===========================================================================
# Project skeleton main menu (Solo / Multiplayer host+join / Save slots)
# ===========================================================================

func _build_main_menu() -> void:
	var layer := CanvasLayer.new()
	layer.name = "MainMenuLayer"
	layer.layer = 30
	add_child(layer)
	_main_menu = Control.new()
	_main_menu.name = "MainMenu"
	_main_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_main_menu.theme = ThemeBuilder.build()
	layer.add_child(_main_menu)
	var dim := ColorRect.new()
	dim.color = Color(0.025, 0.045, 0.08, 0.90)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main_menu.add_child(dim)
	var backdrop := ColorRect.new()
	backdrop.color = Color("#10233F")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main_menu.add_child(backdrop)
	_main_menu.move_child(backdrop, 0)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main_menu.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(720, 0)
	center.add_child(panel)
	var box := Ui.vbox(10)
	panel.add_child(box)
	box.add_child(Ui.title("MINI MINECRAFT"))
	box.add_child(Ui.muted("Jeu d'exemple construit sur le framework (addons/voxel_framework) · solo = serveur local caché · multi hébergé ou dédié"))
	box.add_child(Ui.divider())
	var solo_btn := Ui.button("Solo  (multijoueur local caché)", true)
	solo_btn.tooltip_text = "Lance un vrai serveur dédié local sur 127.0.0.1 et se connecte en client ENet : même code que le multi."
	solo_btn.pressed.connect(func(): start_solo_game(""))
	box.add_child(solo_btn)
	box.add_child(Ui.divider())
	box.add_child(Ui.muted("MULTIJOUEUR"))
	_main_menu_address_edit = LineEdit.new()
	_main_menu_address_edit.text = "127.0.0.1:%d" % DEFAULT_HOST_PORT
	_main_menu_address_edit.placeholder_text = "hote:port (ex. 192.168.1.20:7777)"
	box.add_child(_main_menu_address_edit)
	var net_row := Ui.hbox(8)
	box.add_child(net_row)
	var host_btn := Ui.button("Héberger la partie")
	host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_btn.tooltip_text = "Serveur autoritaire dans ce processus : les autres joueurs se connectent à votre adresse."
	host_btn.pressed.connect(_on_main_menu_host_pressed)
	net_row.add_child(host_btn)
	var join_btn := Ui.button("Rejoindre")
	join_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_btn.tooltip_text = "Se connecter en client ENet à un joueur hôte ou à un serveur dédié."
	join_btn.pressed.connect(_on_main_menu_join_pressed)
	net_row.add_child(join_btn)
	var dedicated_hint := Ui.muted("Serveur dédié headless : godot --headless --path . -- --voxel-server --port 7777")
	dedicated_hint.add_theme_font_size_override("font_size", 11)
	box.add_child(dedicated_hint)
	box.add_child(Ui.divider())
	box.add_child(Ui.muted("CHARGER UNE PARTIE  (user://saves)"))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 128)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_main_menu_saves_box = VBoxContainer.new()
	_main_menu_saves_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_menu_saves_box.add_theme_constant_override("separation", 5)
	scroll.add_child(_main_menu_saves_box)
	var quit_btn := Ui.button("Quitter", false, true)
	quit_btn.pressed.connect(func(): get_tree().quit())
	box.add_child(quit_btn)
	_refresh_main_menu_saves()


func _format_save_time(saved_at: int) -> String:
	if saved_at <= 0:
		return "date inconnue"
	var d := Time.get_datetime_dict_from_unix_time(saved_at)
	return "%04d-%02d-%02d %02d:%02d" % [int(d.get("year", 1970)), int(d.get("month", 1)), int(d.get("day", 1)), int(d.get("hour", 0)), int(d.get("minute", 0))]


func _refresh_main_menu_saves() -> void:
	if _main_menu_saves_box == null:
		return
	Ui.clear(_main_menu_saves_box)
	var saves: Array = VoxelSaveStore.list_slots()
	if saves.is_empty():
		_main_menu_saves_box.add_child(Ui.muted("Aucune sauvegarde pour l'instant (Échap en jeu → Sauvegarder)."))
		return
	for entry_variant in saves:
		var entry: Dictionary = entry_variant
		var slot := str(entry.get("slot", "slot"))
		var compatible := VoxelSaveStore.is_compatible(VoxelSaveStore.read_slot(slot), _pack_hash)
		var text := "Charger « %s » · %s · %d éditions" % [slot, _format_save_time(int(entry.get("saved_at", 0))), int(entry.get("edits", 0))]
		if not compatible:
			text += " · pack différent"
		var button := Ui.button(text)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.disabled = not compatible
		button.pressed.connect(func(): load_save_game(slot))
		_main_menu_saves_box.add_child(button)


func _enter_main_menu() -> void:
	_state = "main_menu"
	if _main_menu != null:
		_main_menu.visible = true
	if _hud != null:
		_hud.visible = false
	if _pause_menu != null:
		_pause_menu.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if player != null:
		player.set_playing(false)
	_refresh_main_menu_saves()


func _close_main_menu_for_game() -> void:
	if _main_menu != null:
		_main_menu.visible = false
	if _hud != null:
		_hud.visible = true
	_state = "playing"
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if player != null:
		if player.camera != null:
			player.camera.current = true
		player.set_playing(false)


func _on_main_menu_host_pressed() -> void:
	var parsed := _parse_address(_main_menu_address_edit.text if _main_menu_address_edit != null else "", "0.0.0.0", DEFAULT_HOST_PORT)
	start_host_game(int(parsed["port"]))


func _on_main_menu_join_pressed() -> void:
	var parsed := _parse_address(_main_menu_address_edit.text if _main_menu_address_edit != null else "", "127.0.0.1", DEFAULT_HOST_PORT)
	start_client_game(str(parsed["host"]), int(parsed["port"]))


func start_solo_game(slot: String = "") -> void:
	_close_main_menu_for_game()
	_load_slot = slot
	_start_solo(slot)


func start_host_game(port: int) -> void:
	_close_main_menu_for_game()
	_start_host(port)


func start_client_game(host: String, port: int) -> void:
	_close_main_menu_for_game()
	_shutdown_network_session()
	_session_mode = "client"
	_join_host = host
	_join_port = port
	_connect_client(host, port)


## Loads a save slot into a fresh hidden local authoritative server (solo mode).
func load_save_game(slot: String) -> bool:
	var clean := VoxelSaveStore.sanitize_slot(slot)
	var data := VoxelSaveStore.read_slot(clean)
	if data.is_empty():
		_show_session_error("sauvegarde « %s » introuvable" % clean)
		return false
	if not VoxelSaveStore.is_compatible(data, _pack_hash):
		_show_session_error("sauvegarde « %s » incompatible avec le pack de contenu actuel" % clean)
		return false
	start_solo_game(clean)
	return true


## Requests an authoritative save. Host saves locally; clients ask the server through
## `save_game` and receive `save_result` (the file lives on the authoritative server).
func request_save_game(slot: String) -> bool:
	var clean := VoxelSaveStore.sanitize_slot(slot)
	if _session_mode == "host" and _net_server != null and _net_server.is_running():
		var primary := _net_server.get_player(VoxelServer.LOCAL_PLAYER_ID)
		var result := _write_authoritative_save(clean, primary, {"structure_built": _structure_built, "host_name": _player_name})
		if bool(result.get("ok", false)):
			_show_toast("Partie sauvegardée : « %s » (%d éditions)" % [clean, int(result.get("edits", 0))])
		else:
			_show_session_error("sauvegarde impossible (%s)" % str(result.get("error", "?")))
		return bool(result.get("ok", false))
	if _net_client != null and _net_client.is_joined():
		if _net_client.send_message("save_game", {"slot": clean}):
			_show_toast("Sauvegarde demandée au serveur : « %s »…" % clean)
			return true
	_show_session_error("aucun serveur autoritaire actif pour sauvegarder")
	return false


func _on_save_button_pressed() -> void:
	if _pause_save_edit == null:
		return
	request_save_game(_pause_save_edit.text)


func _on_load_button_pressed() -> void:
	if _pause_save_edit == null:
		return
	var slot := _pause_save_edit.text
	_resume()
	load_save_game(slot)


func _on_main_menu_button_pressed() -> void:
	if _pause_menu != null:
		_pause_menu.visible = false
	_reset_session_state()
	_shutdown_network_session()
	_session_mode = "menu"
	_load_slot = ""
	if world != null:
		world.set_local_observer_enabled(false)
	_enter_main_menu()
