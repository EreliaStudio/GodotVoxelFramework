extends SceneTree
## Headless/windowed capture helper for screenshots and smoke tests.
## Usage: godot --path . -s tools/capture.gd -- --out <png> [--page shape|voxel|part|model|animation] [--item <id>] [--frames 90]

var _out := ""
var _page := ""
var _item := ""
var _frames := 90
var _camera := ""
var _yaw := 0.0
var _pitch := 0.0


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
		i += 1
	call_deferred("_run")


func _run() -> void:
	var scene: PackedScene = load("res://game/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	for _i in 30:
		await process_frame
	if _page != "":
		var creator = main.get("creator")
		creator.open_creator(main.get("pack"))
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
		for _i in _frames:
			await process_frame
			if bool(main.get("_spawn_ready")):
				break
		for _i in 12:
			await process_frame
		if _camera != "":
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
					for _i in 10:
						await process_frame
	if _out != "":
		var image := root.get_texture().get_image()
		var err := image.save_png(_out)
		print("[capture] saved ", _out, " err=", err, " size=", image.get_size(), " page=", _page, " item=", _item)
	quit(0)
