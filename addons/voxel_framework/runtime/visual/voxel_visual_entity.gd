class_name VoxelVisualEntity
extends Node3D
## Generic visual entity built from a data-only `entity` definition
## (`snapshot["custom"]["entity"][id]`): shared model (`VoxelModelInstance`), scale, role ->
## animation mapping (idle / walk / run / attack / hurt / death) and an optional looping aura
## `VoxelVisualEffect`. It contains **no gameplay** (health, AI, loot, feat board, equipment):
## games either drive it from their own gameplay scripts or subclass it and override
## `_on_definition_applied` / role calls. New enemy/ally visuals can therefore be declared as
## data (model + animations + effect + scale) and reused across Erelia/Vaylora.

signal role_changed(role: String, animation_id: String)
signal animation_finished(animation_id: String)

const ROLE_FIELDS := {
	"idle": "animation_idle",
	"walk": "animation_walk",
	"run": "animation_run",
	"attack": "animation_attack",
	"hurt": "animation_hurt",
	"death": "animation_death",
}

var entity_id: String = ""
var definition: Dictionary = {}
var snapshot: Dictionary = {}
var model_instance: VoxelModelInstance
var aura_effect: VoxelVisualEffect
var current_role: String = ""
var mesh_cache: Dictionary = {}


func _ready() -> void:
	pass


static func _read_vec3(value, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Vector3:
		return value
	if value is Vector3i:
		return Vector3(value)
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


## Looks up `entity_id` in `snapshot["custom"]["entity"]` and builds the visual entity.
func setup_from_snapshot(p_snapshot: Dictionary, p_entity_id: String, p_mesh_cache: Dictionary = {}) -> bool:
	var defs: Dictionary = p_snapshot.get("custom", {}).get("entity", {})
	if not defs.has(p_entity_id):
		clear()
		return false
	return setup_definition(defs[p_entity_id], p_snapshot, p_mesh_cache, p_entity_id)


func setup_definition(p_definition: Dictionary, p_snapshot: Dictionary, p_mesh_cache: Dictionary = {}, p_entity_id: String = "") -> bool:
	clear()
	definition = p_definition.duplicate(true)
	snapshot = p_snapshot if p_snapshot != null else {}
	mesh_cache = p_mesh_cache if p_mesh_cache != null else {}
	entity_id = p_entity_id if p_entity_id != "" else str(definition.get("id", ""))
	var model_id := str(definition.get("model", ""))
	if model_id == "":
		return false
	model_instance = VoxelModelInstance.new()
	model_instance.name = "Model"
	add_child(model_instance)
	if not model_instance.setup_from_snapshot(snapshot, model_id, mesh_cache):
		clear()
		return false
	var scale_value = definition.get("scale", 1.0)
	var scale_factor := maxf(0.001, float(scale_value) if (scale_value is float or scale_value is int) else 1.0)
	model_instance.scale = Vector3.ONE * scale_factor
	if not model_instance.animation_finished.is_connected(_on_model_animation_finished):
		model_instance.animation_finished.connect(_on_model_animation_finished)
	var effect_id := str(definition.get("effect_id", "")).strip_edges()
	if effect_id != "":
		var offset := _read_vec3(definition.get("effect_offset", [0.0, 0.0, 0.0]))
		aura_effect = VoxelVisualEffect.spawn(self, snapshot, effect_id, offset, {"loop": true})
	_on_definition_applied(definition, snapshot)
	if get_role_animation("idle") != "":
		play_role("idle")
	return true


## Virtual hook for subclasses: attach gameplay components, markers, audio, etc.
func _on_definition_applied(_p_definition: Dictionary, _p_snapshot: Dictionary) -> void:
	pass


func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	model_instance = null
	aura_effect = null
	current_role = ""
	definition = {}
	snapshot = {}
	entity_id = ""


## Returns the animation id mapped to a role (`idle`, `walk`, `run`, `attack`, `hurt`,
## `death` or any `animation_<role>` field present in the definition).
func get_role_animation(role: String) -> String:
	var key := str(ROLE_FIELDS.get(role, "animation_" + role))
	return str(definition.get(key, "")).strip_edges()


func get_visual_scale() -> float:
	if model_instance == null:
		return 1.0
	return model_instance.scale.x


## Plays the animation mapped to `role`. Falls back gracefully (run -> walk -> idle, other
## action roles -> idle) and returns false when no usable animation/model exists.
func play_role(role: String, restart: bool = false) -> bool:
	if model_instance == null:
		return false
	var animation_id := get_role_animation(role)
	if animation_id == "" and role == "run":
		animation_id = get_role_animation("walk")
	if animation_id == "" and (role == "walk" or role == "run" or role == "attack" or role == "hurt"):
		animation_id = get_role_animation("idle")
	if animation_id == "":
		return false
	if current_role == role and model_instance.current_animation_id == animation_id and model_instance.playing and not restart:
		return true
	if not model_instance.play(animation_id, true):
		return false
	current_role = role
	role_changed.emit(role, animation_id)
	return true


func play_idle(restart: bool = false) -> bool:
	return play_role("idle", restart)


func play_walk(restart: bool = false) -> bool:
	return play_role("walk", restart)


func play_run(restart: bool = false) -> bool:
	return play_role("run", restart)


func play_attack(restart: bool = false) -> bool:
	return play_role("attack", restart)


func play_hurt(restart: bool = false) -> bool:
	return play_role("hurt", restart)


func play_death(restart: bool = false) -> bool:
	return play_role("death", restart)


## Picks idle / walk / run from a velocity's horizontal speed using definition thresholds
## (`walk_threshold`, `run_threshold`). Safe to call every frame: the same role is not
## restarted.
func set_move_velocity(velocity: Vector3, restart: bool = false) -> bool:
	var speed := Vector2(velocity.x, velocity.z).length()
	var walk_value = definition.get("walk_threshold", 0.15)
	var run_value = definition.get("run_threshold", 4.0)
	var walk_threshold := maxf(0.0, float(walk_value) if (walk_value is float or walk_value is int) else 0.15)
	var run_threshold := maxf(walk_threshold, float(run_value) if (run_value is float or run_value is int) else 4.0)
	if speed <= walk_threshold:
		return play_role("idle", restart)
	if speed >= run_threshold and get_role_animation("run") != "":
		return play_role("run", restart)
	return play_role("walk", restart)


func _on_model_animation_finished(animation_id: String) -> void:
	animation_finished.emit(animation_id)
