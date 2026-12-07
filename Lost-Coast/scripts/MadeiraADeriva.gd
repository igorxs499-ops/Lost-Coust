extends AnimatableBody3D

const Ocean := preload("res://scripts/Ocean.gd")
const Beach := preload("res://scripts/Beach.gd")

var ocean: Ocean
var beach: Beach
var drift := Vector3.ZERO
var heading := 0.0
var rest_heading := 0.0


func setup(water: Ocean, ground: Beach, point: Vector2, angle: float, length: float) -> void:
	ocean = water
	beach = ground
	heading = angle
	rest_heading = angle
	position = Vector3(point.x, ocean.surface(point), point.y)
	sync_to_physics = false
	# Scenery has terrain constraints without becoming a new climbing target.
	collision_layer = 0
	collision_mask = 1
	var block := BoxMesh.new()
	block.size = Vector3(.20, .105, length)
	var surface := StandardMaterial3D.new()
	surface.albedo_color = Color("#66574c")
	surface.roughness = .91
	block.material = surface
	var appearance := MeshInstance3D.new()
	appearance.mesh = block
	add_child(appearance)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = block.size
	collider.shape = shape
	add_child(collider)


func _physics_process(delta: float) -> void:
	var origin := global_position
	var point := Vector2(origin.x, origin.z)
	var bed := beach.surface(point)
	var flow := ocean.current_at(point, origin.y, bed)
	drift = drift.lerp(flow * .9, 1.0 - exp(-1.45 * delta))
	var ahead := point + Vector2(drift.x, drift.z) * delta
	var bottom := beach.surface(ahead)
	var height := ocean.surface(ahead)
	var motion := drift * delta
	motion.y = (maxf(bottom + .074, height + .018) - origin.y) * (1.0 - exp(-7.0 * delta))
	var collision := move_and_collide(motion)
	if collision:
		drift = drift.slide(collision.get_normal()).slide(Vector3.UP)
	var turning := sin(ocean.clock * .052 + rest_heading) * .31
	heading = lerp_angle(heading, rest_heading + turning, 1.0 - exp(-.7 * delta))
	rotation.y = heading
