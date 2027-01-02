extends SceneTree
## Integration test for the reusable in-game Voxel Studio: one open call from the game, open
## files bar (content pack + prefab tabs), prefab save/load with markers, tab switching,
## dirty-tab confirmation, pack save reload and clean return to gameplay.

var _passed := 0
var _failed := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[studio] ok   ", label)
	else:
		_failed += 1
		print("[studio] FAIL ", label)


func _remove_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	for sub in dir.get_directories():
		_remove_dir(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _initialize() -> void:
	call_deferred("_run")


func _key(code: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = true
	return ev


func _find_tab_button(studio: VoxelStudio, text_part: String) -> Button:
	for wrap in studio._tabs_box.get_children():
		if wrap is HBoxContainer:
			var button := (wrap as HBoxContainer).get_child(0) as Button
			if button != null and button.text.contains(text_part):
				return button
	return null


func _run() -> void:
	var test_dir := "user://test_studio_main"
	_remove_dir(test_dir)
	var scene: PackedScene = load("res://examples/mini_minecraft/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await process_frame
	var menu: Control = main.get("_main_menu")
	_check(menu != null and menu.visible and str(main.get("_state")) == "main_menu", "cloned project skeleton launches on the main menu (Solo / Multiplayer / Save slots) without auto-spawning")
	_check(main.has_method("start_solo_game") and main.has_method("start_host_game") and main.has_method("load_save_game"), "main menu exposes Solo, player-hosted Multiplayer and load-game entry points")
	main.call("start_solo_game", "")
	var frames := 0
	var wait_start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - wait_start < 30000 and not bool(main.get("_spawn_ready")):
		await process_frame
		frames += 1
	_check(bool(main.get("_spawn_ready")), "main scene spawns through hidden solo multiplayer (local dedicated server + ENet client) and builds room + course (%d frames, %d ms)" % [frames, Time.get_ticks_msec() - wait_start])
	_check(str(main.get("_session_mode")) == "solo", "choosing Solo starts the hidden multiplayer session")
	var solo_client: VoxelClient = main.get("_net_client")
	var solo_launcher: MiniServerLauncher = main.get("_server_launcher")
	var solo_world: VoxelWorld = main.get("world")
	_check(solo_client != null and solo_client.is_joined() and solo_client.get_local_peer_id() > 1, "solo client is a real ENet client connected to a server-assigned peer id")
	_check(solo_launcher != null and solo_launcher.pid > 0 and solo_launcher.port > 0 and solo_client.get_welcome().get("server_name", "") != "", "solo runs a real hidden dedicated server subprocess on loopback (UDP port %d)" % (solo_launcher.port if solo_launcher != null else 0))
	_check(solo_world != null and int(solo_client.get_stats().get("chunks_received", 0)) >= 10, "solo client world receives its terrain chunks from the authoritative server (no local chunk generation)")
	var solo_pid_before := solo_launcher.pid if solo_launcher != null else 0
	_check(int(solo_world.get_stats().get("loaded_chunks", 0)) >= 10 and bool(solo_client.get_stats().get("game_ready", false)), "solo client received game_ready and streamed room chunks from the local server (%d loaded)" % (int(solo_world.get_stats().get("loaded_chunks", 0)) if solo_world != null else 0))
	var main_pack: VoxelContentPack = main.get("pack")
	var hotbar_pages: Array = main.get("_hotbar_pages")
	var hotbar_total := 0
	var hotbar_ids: Array = []
	for page_variant in hotbar_pages:
		for entry_variant in page_variant:
			hotbar_total += 1
			hotbar_ids.append(int((entry_variant as Dictionary).get("registry_id", -1)))
	var expected_ids: Array = []
	for voxel_id in main_pack.voxel_defs:
		expected_ids.append(int(main_pack.voxel_defs[voxel_id].get("registry_id", 0)))
	hotbar_ids.sort()
	expected_ids.sort()
	_check(hotbar_pages.size() >= 3 and hotbar_total == main_pack.voxel_defs.size() and hotbar_ids == expected_ids, "creative hotbar paginates every voxel of the pack (all %d blocks are placeable, not just a hardcoded 10)" % hotbar_total)
	var first_block_id := int(((hotbar_pages[0] as Array)[0] as Dictionary).get("registry_id", 0))
	main.call("_unhandled_input", _key(KEY_PAGEDOWN))
	var second_page_id := int(((main.get("_hotbar_entries") as Array)[0] as Dictionary).get("registry_id", 0))
	_check(int(main.get("_hotbar_page")) == 1 and second_page_id != first_block_id, "Page↓ cycles the creative hotbar to the next page of pack voxels")
	main.call("_unhandled_input", _key(KEY_PAGEUP))
	_check(int(main.get("_hotbar_page")) == 0 and int((((main.get("_hotbar_entries") as Array)[0]) as Dictionary).get("registry_id", 0)) == first_block_id, "Page↑ returns to the previous hotbar page")
	var studio: VoxelStudio = main.get("studio")
	var player = main.get("player")
	var hud: Control = main.get("_hud")
	studio.prefab_dir = test_dir
	var opened_events := [0]
	studio.opened.connect(func(): opened_events[0] += 1)

	# ---- Single open call from the game (F7 -> studio.open_studio()) ----
	main.call("_unhandled_input", _key(KEY_F7))
	await process_frame
	var pack_editor := studio.get_pack_editor()
	_check(studio.is_open() and str(main.get("_state")) == "studio", "F7 opens Voxel Studio through its open function")
	_check(opened_events[0] == 1 and str(studio.get_active_document_id()) == "pack" and pack_editor.visible, "studio opens on the content pack document and emits opened")
	_check(not hud.visible and not bool(player.get("physics_enabled")), "opening the studio hides the game HUD and pauses the player")
	_check(studio._tabs_box.get_child_count() == 1, "open-files bar starts with the content pack tab")
	studio.set_studio_header("Mon Studio", "Sous-titre de test")
	_check(studio._studio_title_label.text == "Mon Studio" and studio._studio_subtitle_label.text == "Sous-titre de test", "studio header title and subtitle are configurable by the host game")
	studio.set_studio_header("Voxel Studio", "Éditeur intégré · fichiers ouverts")
	_check(studio.get_open_documents()[0]["title"].contains("Contenu"), "content tab shows the pack name")
	_check(pack_editor.get_page("material") != null and pack_editor.get_page("shape") != null and pack_editor.get_page("collision_shape") != null and pack_editor.get_page("voxel") != null and pack_editor.get_page("model") != null and pack_editor.get_page("animation") != null, "content document embeds the seven Voxel Creator pages (Materials, Shape, Collision, Voxel, Part, Model, Animation)")
	var light_manager: VoxelLightManager = main.get("_light_manager")
	_check(light_manager != null and light_manager.max_lights == 32 and light_manager.max_shadow_lights == 4 and is_equal_approx(light_manager.max_distance, 64.0), "example wires a VoxelLightManager with default 32/4/64 budget")
	_check(light_manager != null and not light_manager.enabled, "opening the studio pauses voxel light manager pooling")
	_check(studio._masked_lights.size() > 0, "studio isolates its prefab lighting from the game lights while open")
	main.call("_unhandled_input", _key(KEY_F7))
	_check(studio.is_open() and str(main.get("_state")) == "studio", "gameplay shortcuts are ignored while the studio is open")
	studio.call("_input", _key(KEY_ESCAPE))
	await process_frame
	_check(not studio.is_open() and str(main.get("_state")) == "playing", "Escape closes the studio and returns to gameplay")
	_check(hud.visible and bool(player.get("physics_enabled")) and player.camera.current, "closing the studio restores HUD, player controls and camera")
	_check(studio._masked_lights.is_empty(), "closing the studio restores game light masks")
	_check(light_manager != null and light_manager.enabled, "closing the studio re-enables voxel lights")

	# ---- F8 -> new prefab tab directly in the studio ----
	main.call("_unhandled_input", _key(KEY_F8))
	await process_frame
	var editor1: PrefabEditor = studio.get_active_prefab_editor()
	var doc1_id := studio.get_active_document_id()
	_check(studio.is_open() and opened_events[0] == 2 and editor1 != null, "F8 opens the studio on a new prefab document")
	_check(studio._tabs_box.get_child_count() == 2 and editor1.fly_camera.current and not player.camera.current, "new prefab tab is active, owns the camera and sits next to the content tab")
	_check(editor1.get_display_name() == "nouveau_prefab" and editor1.stage.block_count() == 0 and editor1.stage.markers.is_empty(), "new prefab tab starts empty")
	_check(studio._tabs_box.get_child(0) is HBoxContainer, "tabs are rendered in the open-files bar")
	editor1.stage.auto_rebuild = false
	editor1.stage.set_voxel(Vector3i(0, 0, 0), 20, 1, false)
	editor1.stage.set_voxel(Vector3i(0, 1, 0), 22, 0, true)
	editor1.stage.auto_rebuild = true
	editor1.stage._rebuild_blocks()
	editor1.stage.add_marker(Vector3(0.5, 1.0, 0.5), "spawnA", "Spawn joueur")
	editor1.stage.add_marker(Vector3(2.5, 1.0, -1.5), "ChestA", "Coffre de départ")
	editor1._name_edit.text = "maison_test"
	_check(editor1.is_dirty(), "editing blocks, markers or name marks the prefab tab dirty")
	var saved1 := editor1.save_current_prefab()
	_check(bool(saved1.get("ok", false)) and editor1.get_loaded_id() == "maison_test" and not editor1.is_dirty(), "Enregistrer saves the prefab document with markers")
	var file1 := PrefabStore.load_file(test_dir.path_join("maison_test.json"))
	var file1_data: Dictionary = file1.get("data", {})
	_check(bool(file1.get("ok", false)) and (file1_data.get("blocks", []) as Array).size() == 2 and (file1_data.get("markers", []) as Array).size() == 2, "saved prefab JSON contains 2 blocks and 2 markers")
	var tags: Array = []
	for marker_variant in file1_data.get("markers", []):
		tags.append(str((marker_variant as Dictionary).get("tag", "")))
	_check(tags.has("spawnA") and tags.has("ChestA"), "marker tags are saved in the prefab file")
	var tab1 := _find_tab_button(studio, "maison_test")
	_check(tab1 != null and not tab1.text.contains("●"), "tab title follows the saved prefab name")

	# ---- + Prefab creates a second prefab document ----
	studio.call("_on_new_prefab_tab_pressed")
	await process_frame
	var editor2: PrefabEditor = studio.get_active_prefab_editor()
	var doc2_id := studio.get_active_document_id()
	_check(doc2_id != doc1_id and editor2.get_display_name() == "nouveau_prefab" and studio._tabs_box.get_child_count() == 3, "the + Prefab button opens another empty prefab tab")
	editor2.stage.set_voxel(Vector3i(1, 0, 1), 8, 0, false)
	editor2.stage.add_marker(Vector3(1.5, 1.0, 1.5), "anchor", "Point d'entrée")
	editor2._name_edit.text = "atelier"
	var saved2 := editor2.save_current_prefab()
	_check(bool(saved2.get("ok", false)) and PrefabStore.list_prefabs(test_dir).size() == 2, "second prefab document saves under its own name")
	_check(PrefabStore.list_prefabs(test_dir).size() == 2, "prefab list shows both saved documents")

	# ---- Clicking a saved prefab in the editor list opens its tab ----
	editor2.call("_on_prefab_entry_pressed", "maison_test")
	await process_frame
	_check(studio.get_active_document_id() == doc1_id and studio._tabs_box.get_child_count() == 3, "clicking a saved prefab opens or activates its tab")
	_check(editor1.stage.block_count() == 2 and editor1.stage.marker_count() == 2 and not editor2._active, "activating an already open prefab keeps its blocks and markers")
	var atelier_tab := _find_tab_button(studio, "atelier")
	_check(atelier_tab != null, "each open prefab has its own tab button")
	if atelier_tab != null:
		atelier_tab.pressed.emit()
	await process_frame
	_check(studio.get_active_document_id() == doc2_id and editor2.fly_camera.current, "clicking a tab activates its document and camera")

	# ---- Closing a dirty tab asks confirmation, save-and-close persists markers ----
	editor2.stage.add_marker(Vector3(3.5, 0.0, 3.5), "spawnB", "Point B")
	_check(editor2.is_dirty(), "added marker marks the second prefab dirty")
	var atelier_tab_wrap: HBoxContainer = null
	for wrap in studio._tabs_box.get_children():
		if wrap is HBoxContainer and ((wrap as HBoxContainer).get_child(0) as Button).text.contains("atelier"):
			atelier_tab_wrap = wrap as HBoxContainer
	_check(atelier_tab_wrap != null and atelier_tab_wrap.get_child_count() >= 2, "prefab tabs have a close button")
	if atelier_tab_wrap != null:
		(atelier_tab_wrap.get_child(1) as Button).pressed.emit()
	_check(studio._confirm_root.visible and studio._tabs_box.get_child_count() == 3, "closing a dirty tab opens the confirmation dialog")
	studio.call("_on_confirm_save_and_close")
	await process_frame
	_check(not studio._confirm_root.visible and studio._tabs_box.get_child_count() == 2, "Enregistrer et fermer closes the dirty tab")
	var file2 := PrefabStore.load_file(test_dir.path_join("atelier.json"))
	var file2_data: Dictionary = file2.get("data", {})
	_check(bool(file2.get("ok", false)) and (file2_data.get("markers", []) as Array).size() == 2, "save-and-close persisted the new marker")
	_check(studio.get_active_document_id() == doc1_id and editor1._active and editor1.fly_camera.current, "closing the active tab activates the previous prefab tab")

	# ---- Pack save from the content document reloads the game ----
	var pack_saved_events := [0]
	studio.pack_saved.connect(func(_p): pack_saved_events[0] += 1)
	pack_editor.call("notify_changed", "test", true)
	_check(str(studio.get_open_documents()[0]["title"]).contains("●"), "dirty content pack tab shows a dirty marker")
	pack_editor.call("save_pack")
	await process_frame
	_check(pack_saved_events[0] == 1 and not pack_editor.dirty, "saving the content pack emits studio.pack_saved and clears dirty")
	var reload_frames := 0
	var reload_start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - reload_start < 30000 and not bool(main.get("_spawn_ready")):
		await process_frame
		reload_frames += 1
	_check(bool(main.get("_spawn_ready")), "solo session restarts its hidden server, reloads world, room and course after the pack save (%d frames, %d ms)" % [reload_frames, Time.get_ticks_msec() - reload_start])
	_check(str(main.get("_session_mode")) == "solo" and main.get("_net_client") != null and (main.get("_net_client") as VoxelClient).is_joined(), "client is reconnected to the freshly started local server after pack save")
	_check(main.get("_server_launcher") != null and (main.get("_server_launcher") as MiniServerLauncher).pid > 0 and (main.get("_server_launcher") as MiniServerLauncher).pid != solo_pid_before, "a new hidden dedicated server process was launched for the updated pack")
	_check(not MiniServerLauncher.is_process_alive(solo_pid_before), "the previous hidden server process was terminated during the reload")
	_check(studio.is_open() and studio.get_active_document_id() == doc1_id and editor1.stage.block_count() == 2 and editor1.stage.marker_count() == 2, "studio stays open on the same prefab tab with its content after pack reload")
	_check(str(studio.get_open_documents()[0]["title"]).find("●") < 0, "content tab is clean after save")

	# ---- Reopening restores open tabs; pause menu uses the same open call ----
	studio.close_studio()
	await process_frame
	_check(str(main.get("_state")) == "playing" and bool(player.get("physics_enabled")) and player.camera.current, "studio closes cleanly to gameplay")
	main.call("_open_pause")
	await process_frame
	_check(str(main.get("_state")) == "menu" and (main.get("_pause_menu") as Control).visible, "Escape pause menu opens")
	main.call("_open_studio")
	await process_frame
	_check(studio.is_open() and str(main.get("_state")) == "studio" and not (main.get("_pause_menu") as Control).visible, "pause menu open button calls studio.open_studio()")
	_check(studio.get_open_documents().size() == 2 and studio.get_active_document_id() == doc1_id, "reopening the studio restores open tabs and the last active prefab document")
	studio.call("_input", _key(KEY_ESCAPE))
	await process_frame
	main.call("_open_pause")
	await process_frame
	main.call("_unhandled_input", _key(KEY_F7))
	await process_frame
	_check(studio.is_open() and str(main.get("_state")) == "studio", "F7 from the pause menu opens the studio too")
	studio._activate_doc("pack")
	await process_frame
	studio.close_studio()
	await process_frame
	main.call("_unhandled_input", _key(KEY_F7))
	await process_frame
	_check(studio.is_open() and studio.get_active_document_id() == "pack", "studio remembers the last active document (content pack)")
	studio.call("_input", _key(KEY_ESCAPE))
	await process_frame
	_check(str(main.get("_state")) == "playing" and bool(player.get("physics_enabled")), "Escape leaves the studio and resumes gameplay")

	_remove_dir(test_dir)
	main.queue_free()
	await process_frame
	print("[studio] RESULT passed=%d failed=%d" % [_passed, _failed])
	print("[studio] %s" % ("PASS" if _failed == 0 else "FAIL"))
	quit(0 if _failed == 0 else 1)
