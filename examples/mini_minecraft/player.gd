extends CharacterBody3D
## Minimal first-person / third-person player: mouse look, WASD, jump, gravity,
## voxel collisions and step-up. `V` (handled by main.gd) toggles FPS / TPS; in TPS a
## SpringArm3D keeps the camera behind the player and pulls it in when a wall is in the way.

const MOUSE_SENSITIVITY := 0.0022
const PITCH_LIMIT := MiniPlayerMotion.PITCH_LIMIT
const CAMERA_HEIGHT := 1.55
const TPS_DEFAULT_DISTANCE := 4.2
const TPS_MIN_DISTANCE := 2.0
const TPS_MAX_DISTANCE := 7.0
const TPS_MIN_BODY_VISIBLE := 0.9
## Server reconciliation: errors below SNAP_DISTANCE are smoothed out progressively, larger
## errors snap the predicted body to the authoritative position.
const SNAP_DISTANCE := 2.5
const CORRECTION_RATE := 12.0

var controls_enabled := false
var physics_enabled := false
## Set by a cutscene/script (server-replicated): movement/jump/sprint inputs are ignored while
## local prediction and look/camera logic keep running.
var input_locked := false
var yaw := 0.0
var pitch := 0.0
var third_person := false
var camera: Camera3D

var _camera_pivot: Node3D
var _spring_arm: SpringArm3D
var _body_visual: Node3D
var _tps_distance := TPS_DEFAULT_DISTANCE
var _correction_offset := Vector3.ZERO


func _ready() -> void:
	MiniPlayerMotion.setup_body(self)
	# Actor layer 3 (value 4): client-predicted players collide with the world (layer 1) only,
	# never with server-side player bodies (layer 2) that may live in the same host process.
	collision_layer = 4
	collision_mask = 1

	_camera_pivot = Node3D.new()
	_camera_pivot.name = "CameraPivot"
	_camera_pivot.position = Vector3(0.0, CAMERA_HEIGHT, 0.0)
	add_child(_camera_pivot)

	_spring_arm = SpringArm3D.new()
	_spring_arm.name = "SpringArm"
	_spring_arm.spring_length = 0.0
	_spring_arm.margin = 0.25
	_spring_arm.collision_mask = 1
	var probe := SphereShape3D.new()
	probe.radius = 0.22
	_spring_arm.shape = probe
	_camera_pivot.add_child(_spring_arm)
	_spring_arm.add_excluded_object(get_rid())

	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 76.0
	camera.near = 0.05
	camera.far = 320.0
	camera.current = true
	_spring_arm.add_child(camera)

	_body_visual = _build_body_visual()
	_body_visual.visible = false
	add_child(_body_visual)

	set_physics_process(false)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.72
	return material


func _mesh_part(mesh: PrimitiveMesh, position: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = position
	instance.material_override = material
	return instance


func _build_body_visual() -> Node3D:
	var visual := Node3D.new()
	visual.name = "BodyVisual"
	var suit := _material(Color("#3C8FD6"))
	var suit_dark := _material(Color("#244A73"))
	var accent := _material(Color("#6FE3FF"))
	var boots := _material(Color("#1A2636"))

	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.27
	torso_mesh.height = 0.98
	torso_mesh.radial_segments = 16
	torso_mesh.rings = 6
	visual.add_child(_mesh_part(torso_mesh, Vector3(0.0, 1.02, 0.0), suit))

	var leg_mesh := CapsuleMesh.new()
	leg_mesh.radius = 0.125
	leg_mesh.height = 0.78
	leg_mesh.radial_segments = 12
	leg_mesh.rings = 4
	visual.add_child(_mesh_part(leg_mesh, Vector3(-0.15, 0.40, 0.0), suit_dark))
	visual.add_child(_mesh_part(leg_mesh, Vector3(0.15, 0.40, 0.0), suit_dark))

	var boot_mesh := BoxMesh.new()
	boot_mesh.size = Vector3(0.24, 0.14, 0.34)
	visual.add_child(_mesh_part(boot_mesh, Vector3(-0.15, 0.07, -0.04), boots))
	visual.add_child(_mesh_part(boot_mesh, Vector3(0.15, 0.07, -0.04), boots))

	var arm_mesh := CapsuleMesh.new()
	arm_mesh.radius = 0.095
	arm_mesh.height = 0.72
	arm_mesh.radial_segments = 10
	arm_mesh.rings = 4
	visual.add_child(_mesh_part(arm_mesh, Vector3(-0.37, 1.02, 0.0), suit_dark))
	visual.add_child(_mesh_part(arm_mesh, Vector3(0.37, 1.02, 0.0), suit_dark))

	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.235
	head_mesh.height = 0.47
	head_mesh.radial_segments = 20
	head_mesh.rings = 10
	visual.add_child(_mesh_part(head_mesh, Vector3(0.0, 1.53, 0.0), suit))

	# Visor (front faces -Z, the camera/player forward direction).
	var visor_mesh := BoxMesh.new()
	visor_mesh.size = Vector3(0.30, 0.10, 0.10)
	visual.add_child(_mesh_part(visor_mesh, Vector3(0.0, 1.55, -0.20), accent))

	var pack_mesh := BoxMesh.new()
	pack_mesh.size = Vector3(0.34, 0.44, 0.16)
	visual.add_child(_mesh_part(pack_mesh, Vector3(0.0, 1.08, 0.25), suit_dark))
	return visual


func teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_correction_offset = Vector3.ZERO


func set_playing(enabled: bool) -> void:
	controls_enabled = enabled
	physics_enabled = enabled
	set_physics_process(enabled)
	if not enabled:
		velocity = Vector3.ZERO


func set_third_person(enabled: bool) -> void:
	third_person = enabled
	if _spring_arm != null:
		_spring_arm.spring_length = _tps_distance if third_person else 0.0
	if _body_visual != null:
		_body_visual.visible = third_person


func toggle_view() -> bool:
	set_third_person(not third_person)
	return third_person


func is_third_person() -> bool:
	return third_person


func get_eye_position() -> Vector3:
	return global_position + Vector3(0.0, CAMERA_HEIGHT, 0.0)


func get_camera_distance() -> float:
	return _spring_arm.get_hit_length() if _spring_arm != null else 0.0


func apply_look() -> void:
	rotation.y = yaw
	if _camera_pivot != null:
		_camera_pivot.rotation.x = pitch


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		yaw -= motion.relative.x * MOUSE_SENSITIVITY
		pitch = clampf(pitch - motion.relative.y * MOUSE_SENSITIVITY, -PITCH_LIMIT, PITCH_LIMIT)
		apply_look()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and third_person and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var wheel := event as InputEventMouseButton
		if not wheel.pressed:
			return
		if wheel.button_index == MOUSE_BUTTON_WHEEL_UP:
			_tps_distance = clampf(_tps_distance - 0.4, TPS_MIN_DISTANCE, TPS_MAX_DISTANCE)
			_spring_arm.spring_length = _tps_distance
			get_viewport().set_input_as_handled()
		elif wheel.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_tps_distance = clampf(_tps_distance + 0.4, TPS_MIN_DISTANCE, TPS_MAX_DISTANCE)
			_spring_arm.spring_length = _tps_distance
			get_viewport().set_input_as_handled()


## Builds the current local input command from the keyboard/mouse state (sanitized).
func get_input_state() -> Dictionary:
	if input_locked:
		return MiniPlayerMotion.sanitize_input({"yaw": yaw, "pitch": pitch, "third_person": third_person})
	var input_2d := Vector2.ZERO
	if Input.is_action_pressed("ui_up") or Input.is_physical_key_pressed(KEY_W):
		input_2d.y -= 1.0
	if Input.is_action_pressed("ui_down") or Input.is_physical_key_pressed(KEY_S):
		input_2d.y += 1.0
	if Input.is_action_pressed("ui_left") or Input.is_physical_key_pressed(KEY_A):
		input_2d.x -= 1.0
	if Input.is_action_pressed("ui_right") or Input.is_physical_key_pressed(KEY_D):
		input_2d.x += 1.0
	if input_2d.length_squared() > 1.0:
		input_2d = input_2d.normalized()
	return MiniPlayerMotion.sanitize_input({
		"move_x": input_2d.x,
		"move_z": input_2d.y,
		"jump": Input.is_physical_key_pressed(KEY_SPACE) or Input.is_action_pressed("ui_accept"),
		"sprint": Input.is_physical_key_pressed(KEY_SHIFT),
		"yaw": yaw,
		"pitch": pitch,
		"third_person": third_person,
	})


## Applies an authoritative server snapshot to the locally predicted body. Small errors are
## smoothed out over the next frames (prediction continues locally); large errors snap.
func apply_server_state(state: Dictionary, snap: bool = false) -> void:
	var pos_value = state.get("position", null)
	if not (pos_value is Vector3):
		return
	var auth_pos: Vector3 = pos_value
	var error: Vector3 = auth_pos - global_position
	if snap or error.length_squared() > SNAP_DISTANCE * SNAP_DISTANCE:
		teleport(auth_pos)
		var vel_value = state.get("velocity", null)
		if vel_value is Vector3:
			velocity = vel_value
		return
	if error.length_squared() < 0.0004:
		_correction_offset = Vector3.ZERO
	else:
		_correction_offset = error


func _apply_server_correction(delta: float) -> void:
	if _correction_offset.length_squared() <= 0.000001:
		return
	var weight := clampf(CORRECTION_RATE * delta, 0.0, 1.0)
	var step := _correction_offset * weight
	global_position += step
	_correction_offset -= step
	if _correction_offset.length_squared() < 0.0001:
		_correction_offset = Vector3.ZERO


func _physics_process(delta: float) -> void:
	if not physics_enabled:
		return
	_apply_server_correction(delta)
	var input := get_input_state()
	MiniPlayerMotion.apply_movement(self, input, delta)
	if _body_visual != null:
		_body_visual.visible = third_person and get_camera_distance() > TPS_MIN_BODY_VISIBLE


func get_look_basis() -> Basis:
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
