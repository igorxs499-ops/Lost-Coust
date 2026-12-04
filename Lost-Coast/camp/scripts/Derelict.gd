extends Node3D

@onready var luggage: Node3D = $Mala
@onready var salvage: Marker3D = $Mala/Salvados

func ground_luggage(terrain: Callable) -> void:
	var world_position := luggage.global_position
	world_position.y = terrain.call(Vector2(world_position.x, world_position.z))
	luggage.global_position = world_position
