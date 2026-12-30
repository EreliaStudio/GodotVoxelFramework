class_name VoxelRemotePlayerProxy
extends Node3D
## Lightweight visual proxy for a networked player in the demo / addon examples. Games can use
## it directly or replace it with their own avatar: `apply_state(info)` reads `position`,
## `yaw`, `third_person`, `name` from the replicated player dictionary.

var peer_id: int = 0
var player_name: String = ""
var _body: MeshInstance3D
var _head: MeshInstance3D
var _visor: MeshInstance3D
var _label: Label3D
var _color: Color = Color("#4FB3FF")
var _target_position: Vector3
var _target_yaw: float = 0.0
var _has_target: bool = false


func _ready() -> void:
	_ensure_nodes()


func _ensure_nodes() -> void:
	if _body != null:
		return
	var material := StandardMaterial3D.new()
	material.albedo_color = _color
	material.roughness = 0.7
	_body = MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.30
	capsule.height = 1.15
	_body.mesh = capsule
	_body.position = Vector3(0.0, 0.85, 0.0)
	_body.material_override = material
	add_child(_body)
	_head = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.23
	sphere.height = 0.46
	_head.mesh = sphere
	_head.position = Vector3(0.0, 1.55, 0.0)
	_head.material_override = material
	add_child(_head)
	_visor = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.30, 0.10, 0.10)
	_visor.mesh = box
	_visor.position = Vector3(0.0, 1.58, -0.20)
	var visor_material := StandardMaterial3D.new()
	visor_material.albedo_color = Color("#D8F6FF")
	visor_material.emission_enabled = true
	visor_material.emission = Color("#8FE4FF")
	_visor.material_override = visor_material
	add_child(_visor)
	_label = Label3D.new()
	_label.position = Vector3(0.0, 2.15, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 36
	_label.pixel_size = 0.006
	_label.modulate = Color("#EAF6FF")
	_label.outline_size = 8
	add_child(_label)


func setup(info: Dictionary, tint: Color = Color("#4FB3FF")) -> void:
	_ensure_nodes()
	_color = tint
	peer_id = int(info.get("id", 0))
	apply_state(info, true)


func apply_state(info: Dictionary, snap: bool = false) -> void:
	_ensure_nodes()
	peer_id = int(info.get("id", peer_id))
	player_name = str(info.get("name", player_name))
	if _label != null:
		_label.text = player_name if player_name != "" else "Joueur %d" % peer_id
	var position_value = info.get("position")
	if position_value is Vector3:
		_target_position = position_value
		_has_target = true
		if snap or global_position.distance_squared_to(_target_position) > 64.0:
			global_position = _target_position
	if info.has("yaw"):
		_target_yaw = float(info["yaw"])
		if snap:
			rotation.y = _target_yaw
	# Re-tint when the color changed (deterministic from peer id when no tint provided).
	var material := _body.material_override as StandardMaterial3D
	if material != null and material.albedo_color != _color:
		material.albedo_color = _color


func _process(delta: float) -> void:
	if not _has_target:
		return
	var weight := clampf(delta * 14.0, 0.0, 1.0)
	global_position = global_position.lerp(_target_position, weight)
	rotation.y = lerp_angle(rotation.y, _target_yaw, weight)
