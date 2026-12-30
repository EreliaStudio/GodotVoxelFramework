extends SceneTree
## Headless/windowed capture helper for screenshots and smoke tests.
## Usage: godot --path . -s tools/capture.gd -- --out <png>
##   [--page shape|voxel|part|model|animation] [--item <id>] [--frames 90]
##   [--camera "x,y,z" --yaw deg --pitch deg --tps]  (in-game view)
##   [--prefab [--prefab-demo] [--inventory] [--marker-dialog] --camera "x,y,z" --yaw deg --pitch deg]

var _out := ""
var _page := ""
var _item := ""
var _frames := 90
var _camera := ""
var _yaw := 0.0
var _pitch := 0.0
var _tps := false
var _prefab := false
var _prefab_demo := false
var _open_inventory := false
var _marker_dialog := false
var _menu := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--out":
				i += 1
				_out = args[i] if i < args.size() else ""
			"--page":
				i += 1
				_page = args[i] if i < args.size() else ""
			"--item":
				i += 1
				_item = args[i] if i < args.size() else ""
			"--frames":
				i += 1
				_frames = int(args[i]) if i < args.size() else 90
			"--camera":
				i += 1
				_camera = args[i] if i < args.size() else ""
			"--yaw":
				i += 1
				_yaw = float(args[i]) if i < args.size() else 0.0
			"--pitch":
				i += 1
				_pitch = float(args[i]) if i < args.size() else 0.0
			"--tps":
				_tps = true
			"--prefab":
				_prefab = true
			"--prefab-demo":
				_prefab_demo = true
			"--inventory":
				_open_inventory = true
			"--marker-dialog":
				_marker_dialog = true
			"--menu":
				_menu = true
		i += 1
	call_deferred("_run")


func _run() -> void:
	var scene: PackedScene = load("res://examples/mini_minecraft/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await process_frame
	if not _menu and main.has_method("start_solo_game"):
		main.call("start_solo_game", "")
	if _menu:
		for _i in 20:
			await process_frame
	elif _page == "":
		# Solo launches a hidden local dedicated server subprocess + ENet client; wait for the
		# real handshake/streaming instead of a fixed frame count.
		var wait_start := Time.get_ticks_msec()
		while Time.get_ticks_msec() - wait_start < 20000 and not bool(main.get("_spawn_ready")):
			await process_frame
		for _i in 8:
			await process_frame
	else:
		for _i in 30:
			await process_frame
	if _page != "":
		var studio: VoxelStudio = main.get("studio")
		studio.open_studio()
		await process_frame
		var creator: VoxelCreator = studio.get_pack_editor()
		creator.open_page(_page)
		for _i in 8:
			await process_frame
		var page = creator.get_page(_page)
		if page != null and _item != "" and page.has_method("_select"):
			page._select(_item, true)
			for _i in 8:
				await process_frame
		if _page == "animation" and page != null and page.has_method("_on_timeline_changed"):
			page._on_timeline_changed(0.5)
			for _i in 4:
				await process_frame
		for _i in 30:
			await process_frame
	else:
		for _i in maxi(2, _frames):
			await process_frame
			if bool(main.get("_spawn_ready")):
				break
		for _i in 12:
			await process_frame
		if _prefab:
			await _capture_prefab(main)
		elif _camera != "":
			var parts := _camera.split(",")
			if parts.size() >= 3:
				var cam := Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
				var player = main.get("player")
				if player != null:
					player.call("set_playing", false)
					player.global_position = cam - Vector3(0.0, 1.55, 0.0)
					player.set("yaw", deg_to_rad(_yaw))
					player.set("pitch", deg_to_rad(_pitch))
					player.call("apply_look")
					if _tps:
						player.call("set_third_person", true)
					for _i in 12:
						await process_frame
	if _out != "":
		var image := root.get_texture().get_image()
		var err := image.save_png(_out)
		print("[capture] saved ", _out, " err=", err, " size=", image.get_size(), " page=", _page, " item=", _item)
	quit(0)


func _capture_prefab(main: Node) -> void:
	var studio: VoxelStudio = main.get("studio")
	if _prefab_demo:
		studio.new_prefab_document("")
		await process_frame
		var editor: PrefabEditor = studio.get_active_prefab_editor()
		_populate_prefab_demo(editor)
		editor._set_name_text("maison_demo")
		await process_frame
		editor.save_current_prefab()
		for _i in 6:
			await process_frame
	else:
		var opened := studio.open_prefab_document("maison_demo")
		if not bool(opened.get("ok", false)):
			studio.new_prefab_document("")
		await process_frame
	var active_editor: PrefabEditor = studio.get_active_prefab_editor()
	if active_editor == null:
		return
	if _camera != "":
		var parts := _camera.split(",")
		if parts.size() >= 3:
			var cam := Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
			active_editor.fly_camera.call("set_view", cam, deg_to_rad(_yaw), deg_to_rad(_pitch))
			active_editor.set("_camera_initialized", true)
		for _i in 12:
			await process_frame
	if _marker_dialog:
		var stage: PrefabStage = active_editor.stage
		if not stage.markers.is_empty():
			active_editor.call("_open_marker_dialog_for_id", int(stage.markers[0]["id"]))
			for _i in 8:
				await process_frame
	elif _open_inventory:
		active_editor.call("_open_inventory")
		for _i in 8:
			await process_frame


func _populate_prefab_demo(editor: PrefabEditor) -> void:
	var stage: PrefabStage = editor.stage
	stage.auto_rebuild = false
	stage.clear_all()
	for z in range(-3, 4):
		for x in range(-3, 4):
			stage.set_voxel(Vector3i(x, 0, z), 7)
	for sx in [-3, 3]:
		for sz in [-3, 3]:
			for y in range(1, 5):
				stage.set_voxel(Vector3i(sx, y, sz), 8)
			stage.set_voxel(Vector3i(sx, 5, sz), 10)
	for x in range(-2, 3):
		for y in range(1, 4):
			stage.set_voxel(Vector3i(x, y, -3), 20, 0, false)
	stage.set_voxel(Vector3i(0, 2, -3), 14, 0, false)
	for x in [-2, -1, 1, 2]:
		for y in range(1, 4):
			stage.set_voxel(Vector3i(x, y, 3), 20, 0, false)
	stage.set_voxel(Vector3i(0, 3, 3), 20, 0, false)
	for sx in [-3, 3]:
		for z in range(-2, 3):
			for y in range(1, 4):
				stage.set_voxel(Vector3i(sx, y, z), 20, 1, false)
		stage.set_voxel(Vector3i(sx, 2, 0), 14, 1, false)
	stage.set_voxel(Vector3i(-2, 1, -2), 13)
	stage.set_voxel(Vector3i(-2, 2, -2), 12, 0, false)
	stage.set_voxel(Vector3i(0, 0, 4), 24, 1, false)
	for x in [-3, -2, -1, 1, 2, 3]:
		stage.set_voxel(Vector3i(x, 0, 5), 23, 0, false)
	stage.auto_rebuild = true
	stage._rebuild_blocks()
	stage._rebuild_markers()
	stage.changed.emit()
	stage.add_marker(Vector3(0.5, 1.0, 0.5), "spawnA", "Spawn du joueur — regarde la porte (sud)")
	stage.add_marker(Vector3(0.5, 0.0, 6.4), "anchor", "Point d'entrée du prefab")
	stage.add_marker(Vector3(2.5, 1.0, -2.5), "ChestA", "Coffre de départ — butin niveau 1")
	stage.add_marker(Vector3(1.5, 2.5, -2.375), "connection", "Vers le niveau suivant")
	editor._set_name_text("maison_demo")
