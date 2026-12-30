class_name VoxelVisualEffect
extends Node3D
## Generic data-driven visual effect instance (content type `effect`, installed by
## `VoxelVisualKit`). Definitions are data-only pack entries:
##   kind = "pulse"  -> expanding/fading emissive sphere from `size` to `end_size`
##   kind = "burst"  -> one-shot GPUParticles burst (amount, speed, gravity, spread, size)
##   kind = "model"  -> spawns a VoxelModelInstance, plays `animation_id`, scales from
##                      `size` to `end_size` and optionally spins (`spin` deg/s)
## Any kind can enable a fading `OmniLight3D` (`light_enabled`) and loop (`loop`). The effect is
## purely visual and framework-generic: games decide when/where to spawn it (hit sparks,
## spawn aura, projectile trail, ...). `spawn(parent, snapshot, effect_id, position, options)`
## is the usual entry point; subclass and override hooks if a game needs custom motion.

signal effect_finished

const KIND_PULSE := "pulse"
const KIND_BURST := "burst"
const KIND_MODEL := "model"

var effect_id: String = ""
var definition: Dictionary = {}
var snapshot: Dictionary = {}
var elapsed: float = 0.0
var finished: bool = false
var loop: bool = false
var free_on_finish: bool = true

var _active: bool = false
var _mode: String = KIND_PULSE
var _lifetime: float = 1.0
var _start_size: float = 0.5
var _end_size: float = 1.6
var _base_color: Color = Color(0.35, 0.8, 1.0, 1.0)
var _secondary_color: Color = Color(1.0, 1.0, 1.0, 1.0)
var _emissive: float = 1.5
var _spin: float = 0.0
var _light_energy: float = 0.0
var _cycle_index: int = 0
var _pulse_node: MeshInstance3D
var _pulse_material: StandardMaterial3D
var _particles: GPUParticles3D
var _model_instance: VoxelModelInstance
var _light: OmniLight3D


static func spawn(parent: Node, p_snapshot: Dictionary, p_effect_id: String, position: Vector3 = Vector3.ZERO, options: Dictionary = {}) -> VoxelVisualEffect:
	if parent == null:
		return null
	var effect := VoxelVisualEffect.new()
	effect.name = "VisualEffect_" + p_effect_id
	parent.add_child(effect)
	effect.position = position
	if not effect.setup(p_snapshot, p_effect_id, options):
		effect.queue_free()
		return null
	return effect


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
	if not [KIND_PULSE, KIND_BURST, KIND_MODEL].has(_mode):
		_mode = KIND_PULSE
	_lifetime = maxf(0.05, _def_float("lifetime", 1.0))
	_start_size = maxf(0.005, _def_float("size", 0.5))
	_end_size = maxf(0.0, _def_float("end_size", 1.6))
	_base_color = _read_color(definition.get("color", null), Color(0.35, 0.8, 1.0, 1.0))
	_secondary_color = _read_color(definition.get("secondary_color", null), Color(1.0, 1.0, 1.0, 1.0))
	_emissive = maxf(0.0, _def_float("emissive_energy", 1.5))
	_spin = _def_float("spin", 90.0)
	loop = bool(options.get("loop", _def_bool("loop", false)))
	free_on_finish = bool(options.get("free_on_finish", true))
	_build_visuals()
	play()
	return true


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
		KIND_BURST:
			_build_burst()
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


func _build_burst() -> void:
	_particles = GPUParticles3D.new()
	_particles.name = "Burst"
	_particles.amount = clampi(_def_int("particle_count", 24), 1, 4096)
	_particles.lifetime = _lifetime
	_particles.one_shot = not loop
	_particles.explosiveness = 0.95
	_particles.randomness = 0.35
	_particles.visibility_aabb = AABB(Vector3(-40.0, -40.0, -40.0), Vector3(80.0, 80.0, 80.0))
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


## Restarts the effect from t = 0.
func play() -> void:
	elapsed = 0.0
	finished = false
	_active = true
	_cycle_index = 0
	set_process(true)
	if _pulse_node != null:
		_pulse_node.visible = true
	if _particles != null:
		_particles.emitting = true
		if not loop and is_inside_tree():
			_particles.restart()
	_apply_visual(0.0, 0.0)


func restart() -> void:
	play()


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
		var cycle := int(elapsed / _lifetime)
		if cycle != _cycle_index:
			_cycle_index = cycle
			if _particles != null and _mode == KIND_BURST and is_inside_tree():
				_particles.restart()
				_particles.emitting = true
		var t := fposmod(elapsed, _lifetime) / _lifetime
		_apply_visual(t, delta)
		return
	var progress := clampf(elapsed / _lifetime, 0.0, 1.0)
	_apply_visual(progress, delta)
	if elapsed >= _lifetime:
		finished = true
		_active = false
		if _particles != null:
			_particles.emitting = false
		effect_finished.emit()
		if free_on_finish:
			queue_free()


func _apply_visual(progress: float, delta: float) -> void:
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
