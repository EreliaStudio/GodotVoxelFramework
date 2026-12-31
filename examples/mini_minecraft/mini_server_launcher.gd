class_name MiniServerLauncher
extends Node
## Example-game session helper (not part of the framework addon): launches a hidden dedicated
## server process of the current project (`--voxel-server`) on a free loopback UDP port for the
## demo's hidden solo mode. The game then runs as a normal ENet client connected to a real
## server subprocess on 127.0.0.1. The server writes a ready-file once it listens, so startup
## is deterministic (no connect retry guess). The server receives `--parent-pid` and exits by
## itself if this process dies; `stop()` kills it and removes the ready-file.

signal server_exited(exit_code: int)

const READY_TIMEOUT_MS := 20000
const DEFAULT_HOST := "127.0.0.1"

var pid: int = 0
var port: int = 0
var ready_file: String = ""
var scene_path: String = ""
var args: PackedStringArray = PackedStringArray()
var extra_server_args: PackedStringArray = PackedStringArray()
var server_ready: bool = false
var last_error: String = ""
var _exited_emitted: bool = false


func _ready() -> void:
	set_process(true)


func _process(_delta: float) -> void:
	if pid > 0 and not OS.is_process_running(pid):
		if not _exited_emitted:
			_exited_emitted = true
			var code := OS.get_process_exit_code(pid)
			pid = 0
			server_exited.emit(code)

## Portable-enough parent liveness check for the dedicated child: `OS.is_process_running`
## only accepts child pids in Godot, so on Linux we inspect /proc; elsewhere we fall back to
## optimistic true and rely on launcher.stop() / server shutdown instead.
static func is_process_alive(process_id: int) -> bool:
	if process_id <= 0:
		return false
	if DirAccess.dir_exists_absolute("/proc"):
		return DirAccess.dir_exists_absolute("/proc/%d" % process_id)
	return OS.is_process_running(process_id)


static func is_parent_alive(parent_pid: int) -> bool:
	if parent_pid <= 0:
		return true
	return is_process_alive(parent_pid)


static func pick_free_udp_port() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var start := rng.randi_range(27100, 27900)
	for offset in 600:
		var candidate := 27100 + ((start - 27100 + offset) % 600)
		var probe := PacketPeerUDP.new()
		var err := probe.bind(candidate, DEFAULT_HOST)
		if err == OK:
			probe.close()
			return candidate
		probe.close()
	return 0


## Parses `--name value` or `--name=value` from user command-line arguments.
static func get_arg(cmd_args: PackedStringArray, arg_name: String, fallback: String = "") -> String:
	for i in cmd_args.size():
		var arg := cmd_args[i]
		if arg == arg_name:
			if i + 1 < cmd_args.size():
				return cmd_args[i + 1]
			return fallback
		if arg.begins_with(arg_name + "="):
			return arg.substr(arg_name.length() + 1)
	return fallback


static func has_arg(cmd_args: PackedStringArray, arg_name: String) -> bool:
	for arg in cmd_args:
		if arg == arg_name or arg.begins_with(arg_name + "="):
			return true
	return false


func _make_ready_file() -> String:
	var dir := OS.get_user_data_dir()
	if dir.is_empty():
		dir = "/tmp"
	return dir.path_join("voxel_server_%d_%d.ready" % [OS.get_process_id(), Time.get_ticks_usec()])


## Launches the dedicated server process. Returns true when the process was created; call
## `await wait_ready()` (or use `launch_and_wait`) before connecting. Options: `scene_path`,
## `extra_server_args`, `ready_timeout_ms`.
func launch(p_port: int = 0, options: Dictionary = {}) -> bool:
	stop()
	last_error = ""
	server_ready = false
	_exited_emitted = false
	port = p_port if p_port > 0 else pick_free_udp_port()
	if port <= 0:
		last_error = "no_free_port"
		return false
	scene_path = str(options.get("scene_path", scene_path))
	extra_server_args = PackedStringArray(options.get("extra_server_args", extra_server_args))
	ready_file = _make_ready_file()
	if FileAccess.file_exists(ready_file):
		DirAccess.remove_absolute(ready_file)
	var exe := OS.get_executable_path()
	args = PackedStringArray()
	args.append("--headless")
	if OS.has_feature("editor"):
		args.append("--path")
		args.append(ProjectSettings.globalize_path("res://"))
	if scene_path != "":
		args.append(scene_path)
	args.append("--")
	args.append("--voxel-server")
	args.append("--port")
	args.append(str(port))
	args.append("--ready-file")
	args.append(ready_file)
	args.append("--parent-pid")
	args.append(str(OS.get_process_id()))
	for extra in extra_server_args:
		args.append(extra)
	var new_pid := OS.create_process(exe, args)
	if new_pid <= 0:
		last_error = "create_process_failed"
		return false
	pid = new_pid
	return true


## Waits until the ready-file appears or the process exits/times out. Returns a result dict
## `{ok, error, pid, port, ready_file}`. Must be called with `await` from a node in the tree.
func wait_ready(timeout_ms: int = READY_TIMEOUT_MS) -> Dictionary:
	var started := Time.get_ticks_msec()
	if pid <= 0:
		return {"ok": false, "error": last_error if last_error != "" else "not_launched", "pid": 0, "port": port}
	while Time.get_ticks_msec() - started < timeout_ms:
		if FileAccess.file_exists(ready_file):
			server_ready = true
			DirAccess.remove_absolute(ready_file)
			return {"ok": true, "error": "", "pid": pid, "port": port}
		if not OS.is_process_running(pid):
			last_error = "server_exited_early"
			return {"ok": false, "error": last_error, "pid": 0, "port": port}
		var tree := get_tree()
		if tree == null:
			OS.delay_msec(25)
		else:
			await tree.process_frame
	last_error = "ready_timeout"
	return {"ok": false, "error": last_error, "pid": pid, "port": port}


## Launches and awaits readiness in one call.
func launch_and_wait(p_port: int = 0, options: Dictionary = {}) -> Dictionary:
	if not launch(p_port, options):
		return {"ok": false, "error": last_error if last_error != "" else "launch_failed", "pid": 0, "port": port}
	var timeout_ms := int(options.get("ready_timeout_ms", READY_TIMEOUT_MS))
	return await wait_ready(timeout_ms)


func stop() -> void:
	if ready_file != "" and FileAccess.file_exists(ready_file):
		DirAccess.remove_absolute(ready_file)
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
	pid = 0
	server_ready = false
