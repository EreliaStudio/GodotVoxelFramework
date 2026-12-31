class_name MiniServerPlayer
extends CharacterBody3D
## Server-side authoritative player body (example game layer). It has no camera, visuals or
## local input: `MiniServerPlayers` drives it from sanitized client input commands using the
## shared `MiniPlayerMotion` step, against the authoritative `VoxelWorld` collisions.

var peer_id: int = 0
var yaw: float = 0.0
var pitch: float = 0.0
var third_person: bool = false


func _ready() -> void:
	MiniPlayerMotion.setup_body(self)
	# Dedicated actor layer: server bodies collide with the world (layer 1) but never with the
	# host's locally predicted player or other player bodies in the same process.
	collision_layer = 2
	collision_mask = 1


func apply_input(input: Dictionary, delta: float) -> void:
	yaw = float(input.get("yaw", yaw))
	pitch = float(input.get("pitch", pitch))
	third_person = bool(input.get("third_person", third_person))
	MiniPlayerMotion.apply_movement(self, input, delta)
