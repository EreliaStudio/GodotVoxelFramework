class_name VoxelVisualEffect
extends Node3D
## Generic data-driven visual effect instance (content type `effect`, installed by
## `VoxelVisualKit`). An effect definition describes **what** is played:
##   kind = "pulse"      -> additive sphere from `size` to `end_size`
##   kind = "particles"  -> GPUParticles3D (one-shot burst by default, continuous emission
##                          when `continuous = true`; `burst` is accepted as a legacy alias)
##   kind = "model"      -> spawns a VoxelModelInstance, plays `animation_id`, scales from
##                          `size` to `end_size`, optional `spin` (deg/s)
## Any kind can enable a fading `OmniLight3D`. Nothing is attached automatically to entities:
## game code decides when and how to play an effect.
##
## Playback API (explicit, no implicit attachment):
##   VoxelVisualEffect.spawn(parent, snapshot, effect_id, position, options = {})
##       -> plays the effect at a fixed transform (uses the definition's `duration`).
##   VoxelVisualEffect.play_between(parent, snapshot, effect_id, from_t, to_t, duration = 0.0, options = {})
##       -> moves/interpolates the effect from Transform3D `from_t` to `to_t` over N seconds.
##   VoxelVisualEffect.play(parent, snapshot, effect_id,
##       from_position, from_rotation, from_scale,
##       to_position, to_rotation, to_scale, duration = 0.0, options = {})
##       -> same with explicit position, Euler rotation (radians) and scale for both ends.
## Options: `easing` ("linear"|"smoothstep"|"ease_in"|"ease_out"), `loop` (bool),
## `free_on_finish` (bool), `duration` (float override when calling spawn/setup).
## `duration = 0` (or omitted) uses `definition["duration"]`.
## Signals: `effect_finished`. `advance(delta)` is public for deterministic tests/cutscenes.

signal effect_finished

const KIND_PULSE := "pulse"
const KIND_PARTICLES := "particles"
const KIND_MODEL := "model"
const KIND_BURST_ALIAS := "burst"

var effect_id: String = ""
var definition: Dictionary = {}
var snapshot: Dictionary = {}
var elapsed: float = 0.0
var duration: float = 1.0
var finished: bool = false
var loop: bool = false
var free_on_finish: bool = true
## True when this instance interpolates between a start and an end transform.
var has_motion: bool = false
var motion_from: Transform3D = Transform3D.IDENTITY
var motion_to: Transform3D = Transform3D.IDENTITY
var easing: String = "linear"

var _active: bool = false
var _mode: String = KIND_PULSE
var _start_size: float = 0.5
var _end_size: float = 1.6
var _base_color: Color = Color(0.35, 0.8, 1.0, 1.0)
var _secondary_color: Color = Color(1.0, 1.0, 1.0, 1.0)
var _emissive: float = 1.5
var _spin: float = 0.0
var _light_energy: float = 0.0
var _cycle_index: int = 0
var _from_position: Vector3 = Vector3.ZERO
var _to_position: Vector3 = Vector3.ZERO
var _from_rotation: Quaternion = Quaternion.IDENTITY
var _to_rotation: Quaternion = Quaternion.IDENTITY
var _from_scale: Vector3 = Vector3.ONE
var _to_scale: Vector3 = Vector3.ONE
var _pulse_node: MeshInstance3D
var _pulse_material: StandardMaterial3D
var _particles: GPUParticles3D
var _model_instance: VoxelModelInstance
var _light: OmniLight3D


# ---------------------------------------------------------------------------
# Static playback API
# ---------------------------------------------------------------------------

## Plays `effect_id` at a fixed transform (`position`) using the definition duration or
## `options.duration`. Returns the instance (or null when the effect id is unknown).
static func spawn(parent: Node, p_snapshot: Dictionary, p_effect_id: String, position: Vector3 = Vector3.ZERO, options: Dictionary = {}) -> VoxelVisualEffect:
	if parent == null:
		return null
	var effect := VoxelVisualEffect.new()
	effect.name = "VisualEffect_" + p_effect_id
	parent.add_child(effect)
	effect.position = position
	var merged := options.duplicate(true)
	# A static spawn does not move by default, even if a caller reuses a motion options dict.
	merged.erase("from_transform")
	merged.erase("to_transform")
	if not effect.setup(p_snapshot, p_effect_id, merged):
		effect.queue_free()
		return null
	return effect


## Plays `effect_id` while interpolating from `from_transform` to `to_transform` over
## `p_duration` seconds (position lerp, rotation slerp, scale component lerp). Transforms are
## local to `parent`. Pass `p_duration <= 0` to use `definition["duration"]`.
static func play_between(parent: Node, p_snapshot: Dictionary, p_effect_id: String, from_transform: Transform3D, to_transform: Transform3D, p_duration: float = 0.0, options: Dictionary = {}) -> VoxelVisualEffect:
	if parent == null:
		return null
	var effect := VoxelVisualEffect.new()
	effect.name = "VisualEffect_" + p_effect_id
	parent.add_child(effect)
	var merged := options.duplicate(true)
	merged["from_transform"] = from_transform
	merged["to_transform"] = to_transform
	if p_duration > 0.0:
		merged["duration"] = p_duration
	if not effect.setup(p_snapshot, p_effect_id, merged):
		effect.queue_free()
		return null
	return effect


## Plays `effect_id` from `(from_position, from_rotation, from_scale)` (Euler rotation in
## radians) to `(to_position, to_rotation, to_scale)` over `p_duration` seconds.
## Example:
##   VoxelVisualEffect.play(root, snapshot, "fireball",
##       Vector3(0, 1, 0), Vector3.ZERO, Vector3.ONE,
##       Vector3(8, 1, 0), Vector3(0, PI * 0.5, 0), Vector3.ONE * 0.4, 1.5)
static func play(parent: Node, p_snapshot: Dictionary, p_effect_id: String,
		from_position: Vector3, from_rotation: Vector3, from_scale: Vector3,
		to_position: Vector3, to_rotation: Vector3, to_scale: Vector3,
		p_duration: float = 0.0, options: Dictionary = {}) -> VoxelVisualEffect:
	var from_transform := transform_from_pose(from_position, from_rotation, from_scale)
	var to_transform := transform_from_pose(to_position, to_rotation, to_scale)
	return play_between(parent, p_snapshot, p_effect_id, from_transform, to_transform, p_duration, options)


## Builds a Transform3D from position, Euler rotation (radians) and scale.
static func transform_from_pose(position: Vector3, rotation: Vector3, scale_value: Vector3) -> Transform3D:
	return Transform3D(Basis.from_euler(rotation) * Basis.from_scale(scale_value), position)


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

static func _read_color(value, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is Array and value.size() >= 3:
		return Color(float(value[0]), float(value[1]), float(value[2]), float(value[3]) if value.size() >= 4 else 1.0)
	return fallback


static func _read_vec3(value, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Vector3:
		return value
	if value is Vector3i:
		return Vector3(value)
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


func _def_float(key: String, fallback: float) -> float:
	var value = definition.get(key, fallback)
	return float(value) if (value is float or value is int) else fallback


func _def_int(key: String, fallback: int) -> int:
	var value = definition.get(key, fallback)
	return int(value) if (value is float or value is int) else fallback


func _def_bool(key: String, fallback: bool) -> bool:
	var value = definition.get(key, fallback)
	return bool(value) if value is bool else fallback


## Looks up `effect_id` in `snapshot["custom"]["effect"]` and builds the runtime effect.
## Options may override `duration`, `loop`, `free_on_finish`, `easing` and provide
## `from_transform` / `to_transform` (or the individual from_*/to_* pose fields).
func setup(p_snapshot: Dictionary, p_effect_id: String, options: Dictionary = {}) -> bool:
	snapshot = p_snapshot if p_snapshot != null else {}
	var defs: Dictionary = snapshot.get("custom", {}).get("effect", {})
	if not defs.has(p_effect_id):
		return false
	return setup_definition(defs[p_effect_id], snapshot, options, p_effect_id)


## Builds the effect directly from a definition dictionary (data-only content entry).
func setup_definition(p_definition: Dictionary, p_snapshot: Dictionary = {}, options: Dictionary = {}, p_effect_id: String = "") -> bool:
	_clear_visuals()
	definition = p_definition.duplicate(true)
	snapshot = p_snapshot if p_snapshot != null else {}
	effect_id = p_effect_id if p_effect_id != "" else str(definition.get("id", ""))
	_mode = str(definition.get("kind", KIND_PULSE))
	if _mode == KIND_BURST_ALIAS:
		_mode = KIND_PARTICLES
	if not [KIND_PULSE, KIND_PARTICLES, KIND_MODEL].has(_mode):
		_mode = KIND_PULSE
	var fallback_duration := _def_float("duration", _def_float("lifetime", 1.0))
	var option_duration := float(options.get("duration", 0.0)) if (options.get("duration") is float or options.get("duration") is int) else 0.0
	duration = maxf(0.01, option_duration if option_duration > 0.0 else fallback_duration)
	_start_size = maxf(0.005, _def_float("size", 0.5))
	_end_size = maxf(0.0, _def_float("end_size", 1.6))
	_base_color = _read_color(definition.get("color", null), Color(0.35, 0.8, 1.0, 1.0))
	_secondary_color = _read_color(definition.get("secondary_color", null), Color(1.0, 1.0, 1.0, 1.0))
	_emissive = maxf(0.0, _def_float("emissive_energy", 1.5))
	_spin = _def_float("spin", 90.0)
	loop = bool(options.get("loop", false))
	free_on_finish = bool(options.get("free_on_finish", true))
	easing = str(options.get("easing", "linear"))
	_configure_motion(options)
	_build_visuals()
	restart()
	return true


func _configure_motion(options: Dictionary) -> void:
	has_motion = false
	motion_from = Transform3D.IDENTITY
	motion_to = Transform3D.IDENTITY
	var from_value = options.get("from_transform")
	var to_value = options.get("to_transform")
	if from_value is Transform3D and to_value is Transform3D:
		motion_from = from_value
		motion_to = to_value
		has_motion = true
	elif options.has("from_position") or options.has("to_position") or options.has("from_rotation") or options.has("to_rotation") or options.has("from_scale") or options.has("to_scale"):
		var from_pos: Vector3 = _vec3_option(options, "from_position", Vector3.ZERO)
		var to_pos: Vector3 = _vec3_option(options, "to_position", from_pos)
		var from_rot: Vector3 = _vec3_option(options, "from_rotation", Vector3.ZERO)
		var to_rot: Vector3 = _vec3_option(options, "to_rotation", from_rot)
		var from_scale: Vector3 = _vec3_option(options, "from_scale", Vector3.ONE)
		var to_scale: Vector3 = _vec3_option(options, "to_scale", from_scale)
		motion_from = transform_from_pose(from_pos, from_rot, from_scale)
		motion_to = transform_from_pose(to_pos, to_rot, to_scale)
		has_motion = true
	if has_motion:
		_from_position = motion_from.origin
		_to_position = motion_to.origin
		_from_rotation = motion_from.basis.get_rotation_quaternion()
		_to_rotation = motion_to.basis.get_rotation_quaternion()
		_from_scale = motion_from.basis.get_scale()
		_to_scale = motion_to.basis.get_scale()
		_apply_motion(0.0)


static func _vec3_option(options: Dictionary, key: String, fallback: Vector3) -> Vector3:
	var value = options.get(key)
	if value is Vector3:
		return value
	if value is Vector3i:
		return Vector3(value)
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


func _clear_visuals() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_pulse_node = null
	_pulse_material = null
	_particles = null
	_model_instance = null
	_light = null


func _build_visuals() -> void:
	match _mode:
		KIND_PULSE:
			_build_pulse()
		KIND_PARTICLES:
			_build_particles()
		KIND_MODEL:
			_build_model()
	if _def_bool("light_enabled", false):
		_light = OmniLight3D.new()
		_light.name = "EffectLight"
		_light.light_color = _base_color
		_light.light_energy = maxf(0.0, _def_float("light_energy", 1.5))
		_light.omni_range = maxf(0.5, _def_float("light_range", 4.0))
		_light.shadow_enabled = false
		_light_energy = _light.light_energy
		add_child(_light)


func _build_pulse() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 24
	sphere.rings = 12
	_pulse_material = StandardMaterial3D.new()
	_pulse_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pulse_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pulse_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_pulse_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pulse_material.albedo_color = _base_color
	_pulse_material.emission_enabled = true
	_pulse_material.emission = _base_color
	_pulse_material.emission_energy_multiplier = _emissive
	_pulse_node = MeshInstance3D.new()
	_pulse_node.name = "Pulse"
	_pulse_node.mesh = sphere
	_pulse_node.material_override = _pulse_material
	_pulse_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_pulse_node)


func _build_particles() -> void:
	var continuous := _def_bool("continuous", false)
	_particles = GPUParticles3D.new()
	_particles.name = "Particles"
	_particles.amount = clampi(_def_int("particle_count", 24), 1, 4096)
	_particles.lifetime = duration
	_particles.one_shot = not continuous
	_particles.explosiveness = clampf(_def_float("explosiveness", 0.95 if not continuous else 0.0), 0.0, 1.0)
	_particles.randomness = 0.35
	_particles.visibility_aabb = AABB(Vector3(-60.0, -60.0, -60.0), Vector3(120.0, 120.0, 120.0))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = clampf(_def_float("spread", 70.0), 0.0, 180.0)
	var speed := maxf(0.01, _def_float("speed", 3.0))
	process.initial_velocity_min = speed * 0.45
	process.initial_velocity_max = speed
	process.gravity = Vector3(0.0, -_def_float("gravity", 4.0), 0.0)
	process.scale_min = 0.35
	process.scale_max = 1.0
	process.color = _secondary_color
	_particles.process_material = process
	var drop := SphereMesh.new()
	drop.radius = maxf(0.015, _start_size * 0.08)
	drop.height = drop.radius * 2.0
	drop.radial_segments = 8
	drop.rings = 4
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = _secondary_color
	material.emission_enabled = true
	material.emission = _secondary_color
	material.emission_energy_multiplier = _emissive
	drop.material = material
	_particles.draw_pass_1 = drop
	add_child(_particles)


func _build_model() -> void:
	var model_id := str(definition.get("model_id", ""))
	if model_id == "":
		return
	_model_instance = VoxelModelInstance.new()
	_model_instance.name = "EffectModel"
	add_child(_model_instance)
	if _model_instance.setup_from_snapshot(snapshot, model_id, {}):
		var animation_id := str(definition.get("animation_id", ""))
		if animation_id != "":
			_model_instance.play(animation_id)
	else:
		_model_instance.queue_free()
		_model_instance = null


# ---------------------------------------------------------------------------
# Playback
# ---------------------------------------------------------------------------

## Restarts the effect from t = 0 (keeping its definition, duration and motion).
func restart() -> void:
	elapsed = 0.0
	finished = false
	_active = true
	_cycle_index = 0
	set_process(true)
	if _pulse_node != null:
		_pulse_node.visible = true
	if _particles != null:
		_particles.lifetime = duration
		_particles.emitting = true
		if not loop and _particles.one_shot and is_inside_tree():
			_particles.restart()
	_apply_visual(0.0, 0.0)


## Stops processing; `remove` also frees the node.
func stop(remove: bool = false) -> void:
	_active = false
	if _particles != null:
		_particles.emitting = false
	if remove:
		queue_free()


func _process(delta: float) -> void:
	advance(delta)


## Advances the effect by `delta` seconds (called from `_process`; public for deterministic
## tests, cutscenes or manual ticking).
func advance(delta: float) -> void:
	if not _active or finished:
		return
	elapsed += delta
	if loop:
		var cycle := int(elapsed / duration)
		if cycle != _cycle_index:
			_cycle_index = cycle
			if _particles != null and _particles.one_shot and is_inside_tree():
				_particles.restart()
				_particles.emitting = true
		var t := fposmod(elapsed, duration) / duration
		_apply_visual(t, delta)
		return
	var progress := clampf(elapsed / duration, 0.0, 1.0)
	_apply_visual(progress, delta)
	if elapsed >= duration:
		finished = true
		_active = false
		if _particles != null:
			_particles.emitting = false
		effect_finished.emit()
		if free_on_finish:
			queue_free()


func _eased(progress: float) -> float:
	match easing:
		"smoothstep":
			return progress * progress * (3.0 - 2.0 * progress)
		"ease_in":
			return progress * progress
		"ease_out":
			return 1.0 - (1.0 - progress) * (1.0 - progress)
		_:
			return progress


func _apply_motion(progress: float) -> void:
	if not has_motion:
		return
	var t := _eased(clampf(progress, 0.0, 1.0))
	var position_value := _from_position.lerp(_to_position, t)
	var rotation_value := _from_rotation.slerp(_to_rotation, t)
	var scale_value := _from_scale.lerp(_to_scale, t)
	transform = Transform3D(Basis(rotation_value) * Basis.from_scale(scale_value), position_value)


func _apply_visual(progress: float, delta: float) -> void:
	_apply_motion(progress)
	if _pulse_node != null and _pulse_material != null:
		var diameter := lerpf(_start_size, _end_size, progress)
		_pulse_node.scale = Vector3.ONE * diameter
		var color := _base_color
		color.a = _base_color.a * (1.0 - progress)
		_pulse_material.albedo_color = color
		_pulse_material.emission = color
	if _model_instance != null:
		var scale_value := lerpf(_start_size, maxf(0.001, _end_size), progress)
		_model_instance.scale = Vector3.ONE * scale_value
		if delta > 0.0 and not is_zero_approx(_spin):
			_model_instance.rotate_y(deg_to_rad(_spin) * delta)
	if _light != null:
		_light.light_energy = _light_energy * (1.0 - progress)
