extends CharacterBody3D
## Minimal first-person player: mouse look, WASD, jump, gravity and voxel collisions.

const WALK_SPEED := 5.2
const SPRINT_SPEED := 7.8
const JUMP_VELOCITY := 7.4
const STEP_HEIGHT := 0.58
const GRAVITY := 22.0
const MOUSE_SENSITIVITY := 0.0022
const PITCH_LIMIT := deg_to_rad(86.0)

var controls_enabled := false
var physics_enabled := false
var yaw := 0.0
var pitch := 0.0
var camera: Camera3D


func _ready() -> void:
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.7
	collision.shape = capsule
	collision.position = Vector3(0.0, 0.85, 0.0)
	add_child(collision)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.position = Vector3(0.0, 1.55, 0.0)
	camera.fov = 76.0
	camera.near = 0.05
	camera.far = 320.0
	camera.current = true
	add_child(camera)
	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.25
	set_physics_process(false)


func teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO


func set_playing(enabled: bool) -> void:
	controls_enabled = enabled
	physics_enabled = enabled
	set_physics_process(enabled)
	if not enabled:
		velocity = Vector3.ZERO


func apply_look() -> void:
	rotation.y = yaw
	if camera != null:
		camera.rotation.x = pitch


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		yaw -= motion.relative.x * MOUSE_SENSITIVITY
		pitch = clampf(pitch - motion.relative.y * MOUSE_SENSITIVITY, -PITCH_LIMIT, PITCH_LIMIT)
		apply_look()
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if not physics_enabled:
		return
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
	var wish := Basis(Vector3.UP, yaw) * Vector3(input_2d.x, 0.0, input_2d.y)
	var speed := SPRINT_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else WALK_SPEED
	var target := wish * speed
	var horizontal := Vector2(velocity.x, velocity.z).move_toward(Vector2(target.x, target.z), (42.0 if is_on_floor() else 10.0) * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.y
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif Input.is_physical_key_pressed(KEY_SPACE):
		velocity.y = JUMP_VELOCITY
	else:
		velocity.y = 0.0
	var wanted_direction := wish * speed
	move_and_slide()
	if input_2d.length_squared() > 0.01 and is_on_floor():
		_try_step_up(wanted_direction.normalized() * maxf(speed, WALK_SPEED) * delta)


func _try_step_up(motion: Vector3) -> bool:
	if motion.length_squared() < 1.0e-8:
		return false
	var collision := KinematicCollision3D.new()
	if not test_move(global_transform, motion, collision):
		return false
	if collision.get_normal().y > 0.55:
		return false
	var up := Vector3(0.0, STEP_HEIGHT + 0.02, 0.0)
	if test_move(global_transform, up):
		return false
	var raised := global_transform.translated(up)
	if test_move(raised, motion):
		return false
	var forward := raised.translated(motion)
	var down_col := KinematicCollision3D.new()
	if not test_move(forward, Vector3(0.0, -(STEP_HEIGHT + 0.06), 0.0), down_col):
		return false
	if down_col.get_normal().y < 0.55:
		return false
	global_position = forward.origin + down_col.get_travel()
	velocity.y = 0.0
	return true


func get_look_basis() -> Basis:
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
