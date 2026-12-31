class_name MiniPlayerMotion
extends RefCounted
## Shared movement step for the example game's server-authoritative players: the locally
## predicted player node and the server-side player bodies execute the exact same
## `input -> CharacterBody3D` step. Game-layer code (not part of the framework addon).

const WALK_SPEED := 5.2
const SPRINT_SPEED := 7.8
const JUMP_VELOCITY := 7.4
const STEP_HEIGHT := 0.58
const GRAVITY := 22.0
const PITCH_LIMIT := deg_to_rad(86.0)
const CAPSULE_RADIUS := 0.34
const CAPSULE_HEIGHT := 1.7
const CAPSULE_OFFSET_Y := 0.85
const FLOOR_MAX_ANGLE := deg_to_rad(52.0)
const FLOOR_SNAP_LENGTH := 0.25


static func setup_body(body: CharacterBody3D) -> void:
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = CAPSULE_RADIUS
	capsule.height = CAPSULE_HEIGHT
	collision.shape = capsule
	collision.position = Vector3(0.0, CAPSULE_OFFSET_Y, 0.0)
	body.add_child(collision)
	body.floor_max_angle = FLOOR_MAX_ANGLE
	body.floor_snap_length = FLOOR_SNAP_LENGTH


static func _finite(value: Variant, fallback: float) -> float:
	if value is float or value is int:
		var f := float(value)
		if is_finite(f):
			return f
	return fallback


## Validates/clamps an input command (client-sent or local) before it drives a body: movement
## axes are bounded to the unit disc, angles are finite/clamped, flags are booleans.
static func sanitize_input(input: Dictionary) -> Dictionary:
	var mx := clampf(_finite(input.get("move_x", 0.0), 0.0), -1.0, 1.0)
	var mz := clampf(_finite(input.get("move_z", 0.0), 0.0), -1.0, 1.0)
	var vec := Vector2(mx, mz)
	if vec.length_squared() > 1.0:
		vec = vec.normalized()
	return {
		"move_x": vec.x,
		"move_z": vec.y,
		"jump": bool(input.get("jump", false)),
		"sprint": bool(input.get("sprint", false)),
		"yaw": wrapf(_finite(input.get("yaw", 0.0), 0.0), -PI, PI),
		"pitch": clampf(_finite(input.get("pitch", 0.0), 0.0), -PITCH_LIMIT, PITCH_LIMIT),
		"third_person": bool(input.get("third_person", false)),
	}


static func neutral_input(yaw: float = 0.0, pitch: float = 0.0, third_person: bool = false) -> Dictionary:
	return sanitize_input({"yaw": yaw, "pitch": pitch, "third_person": third_person})


## One fixed physics step driven by an already sanitized input command.
static func apply_movement(body: CharacterBody3D, input: Dictionary, delta: float) -> void:
	var move_x := float(input.get("move_x", 0.0))
	var move_z := float(input.get("move_z", 0.0))
	var wish := Basis(Vector3.UP, float(input.get("yaw", 0.0))) * Vector3(move_x, 0.0, move_z)
	var speed := SPRINT_SPEED if bool(input.get("sprint", false)) else WALK_SPEED
	var target := wish * speed
	var horizontal := Vector2(body.velocity.x, body.velocity.z).move_toward(Vector2(target.x, target.z), (42.0 if body.is_on_floor() else 10.0) * delta)
	body.velocity.x = horizontal.x
	body.velocity.z = horizontal.y
	if not body.is_on_floor():
		body.velocity.y -= GRAVITY * delta
	elif bool(input.get("jump", false)):
		body.velocity.y = JUMP_VELOCITY
	else:
		body.velocity.y = 0.0
	var wanted_direction := wish * speed
	body.move_and_slide()
	if Vector2(move_x, move_z).length_squared() > 0.01 and body.is_on_floor():
		step_up(body, wanted_direction.normalized() * maxf(speed, WALK_SPEED) * delta)


static func step_up(body: CharacterBody3D, motion: Vector3) -> bool:
	if motion.length_squared() < 1.0e-8:
		return false
	var collision := KinematicCollision3D.new()
	if not body.test_move(body.global_transform, motion, collision):
		return false
	if collision.get_normal().y > 0.55:
		return false
	var up := Vector3(0.0, STEP_HEIGHT + 0.02, 0.0)
	if body.test_move(body.global_transform, up):
		return false
	var raised := body.global_transform.translated(up)
	if body.test_move(raised, motion):
		return false
	var forward := raised.translated(motion)
	var down_col := KinematicCollision3D.new()
	if not body.test_move(forward, Vector3(0.0, -(STEP_HEIGHT + 0.06), 0.0), down_col):
		return false
	if down_col.get_normal().y < 0.55:
		return false
	body.global_position = forward.origin + down_col.get_travel()
	body.velocity.y = 0.0
	return true
