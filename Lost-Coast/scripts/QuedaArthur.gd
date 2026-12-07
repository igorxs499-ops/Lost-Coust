extends RefCounted

const Beach := preload("res://scripts/Beach.gd")
const Breath := preload("res://scripts/FolegoArthur.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const SAFE_HEIGHT := .5
const HEIGHTS := [.5, 1.5, 3.0, 5.0, 8.0, 11.0]
const DAMAGE := [0.0, 2.0, 11.0, 34.0, 78.0, 125.0]
const SURFACE_LOAD := [1.0, .74, 1.20, .86, .34]

enum Cause { EDGE, JUMP, STUMBLE, CLIMB, VAULT }
enum Surface { SOIL, SAND, ROCK, WOOD, WATER }

var active := false
var cause := Cause.EDGE
var peak := 0.0
var takeoff_y := 0.0
var age := 0.0
var height := 0.0
var speed := 0.0
var travel := Vector3.ZERO
var heading := Vector3.ZERO
var water_contact := false
var hit_normal := Vector3.ZERO
var hit_weight := 0.0
var intermediate_hits := 0
var last_impact_height := 0.0
var last_impact_speed := 0.0
var last_surface := Surface.SOIL
var last_damage := 0.0
var recent_contacts: Dictionary[RID, float] = {}
var floor_hit := false
var floor_normal := Vector3.UP
var floor_point := Vector3.ZERO
var floor_speed := 0.0
var floor_travel := Vector3.ZERO
var floor_surface := Surface.SOIL


func reset() -> void:
	active = false
	cause = Cause.EDGE
	age = 0.0
	height = 0.0
	speed = 0.0
	travel = Vector3.ZERO
	heading = Vector3.ZERO
	water_contact = false
	hit_normal = Vector3.ZERO
	hit_weight = 0.0
	intermediate_hits = 0
	last_damage = 0.0
	last_impact_height = 0.0
	last_impact_speed = 0.0
	last_surface = Surface.SOIL
	floor_hit = false
	recent_contacts.clear()


func begin(source: Cause, y: float, incoming: Vector3) -> void:
	reset()
	active = true
	cause = source
	peak = y
	takeoff_y = y
	set_travel(incoming)


func set_travel(incoming: Vector3) -> void:
	speed = maxf(0.0, -incoming.y)
	travel = incoming.slide(Vector3.UP)
	if travel.length_squared() > .03:
		heading = travel.normalized()


func observe(delta: float, actor: CharacterBody3D, from: Vector3, incoming: Vector3,
		grounded_before: bool, launched: bool, source: Cause, beach: Beach, ocean: Ocean,
		health: Breath, gravity: float) -> void:
	floor_hit = false
	var landed := actor.is_on_floor()
	if launched or (not active and not landed):
		begin(Cause.JUMP if launched else source, from.y, incoming)
	if not active:
		return
	if grounded_before and landed and not launched:
		active = false
		return

	var point := actor.global_position
	peak = maxf(peak, maxf(from.y, point.y))
	height = maxf(0.0, peak - point.y)
	age += delta
	set_travel(incoming)
	hit_weight = maxf(0.0, hit_weight - delta * 2.7)

	var cushion := 1.0
	if ocean != null:
		var sample := Vector2(point.x, point.z)
		var level := ocean.surface(sample)
		var column := level - beach.surface(sample)
		if column > .07 and point.y < level:
			cushion = lerpf(1.0, .64, smoothstep(.07, 1.08, column))
		# A profundidade média filtra a espuma costeira. A superfície móvel
		# decide quando houve contato. A flutuação continua no nadador.
		var deep := Ocean.LEVEL - beach.surface(sample) >= .88
		if not water_contact and deep and point.y <= level - .08 and incoming.y < 0.0:
			water_contact = true
			var crossing_speed := maxf(0.0, speed - gravity * delta)
			if peak > level + SAFE_HEIGHT:
				apply_impact(health, crossing_speed, peak - level, Surface.WATER, 1.0, gravity)

	var impact_velocity := incoming
	for index in actor.get_slide_collision_count():
		var contact := actor.get_slide_collision(index)
		var normal := contact.get_normal()
		var relative := impact_velocity - contact.get_collider_velocity()
		var closing := maxf(0.0, -relative.dot(normal))
		var is_floor := landed and normal.dot(actor.up_direction) >= cos(actor.floor_max_angle) - .001
		if is_floor:
			floor_hit = not grounded_before and age > .035
			floor_normal = normal
			floor_point = contact.get_position()
			floor_speed = minf(closing, maxf(0.0, -relative.y) + 1.5)
			floor_travel = relative.slide(normal)
			floor_surface = surface_at(contact.get_collider(), beach, floor_point, normal)
			var drop := height
			if cause == Cause.JUMP and point.y >= takeoff_y - SAFE_HEIGHT:
				drop = 0.0
			if drop > SAFE_HEIGHT and (not water_contact or depth_at(ocean, floor_point) < 1.18):
				var load := cushion * (.58 if water_contact else 1.0)
				apply_impact(health, floor_speed, drop, floor_surface, load, gravity)
			break
		if height > SAFE_HEIGHT and closing >= 3.25 and age >= float(recent_contacts.get(contact.get_collider_rid(), 0.0)):
			recent_contacts[contact.get_collider_rid()] = age + .24
			intermediate_hits += 1
			hit_normal = normal
			hit_weight = maxf(hit_weight, smoothstep(2.8, 8.0, closing))
			apply_impact(health, closing, height,
					surface_at(contact.get_collider(), beach, contact.get_position(), normal), .67, gravity)
		if closing > 0.0:
			impact_velocity += normal * closing
	active = not landed


func depth_at(ocean: Ocean, point: Vector3) -> float:
	if ocean == null:
		return 0.0
	var sample := Vector2(point.x, point.z)
	return ocean.surface(sample) - point.y


func transfer_to_water() -> void:
	active = false
	water_contact = false


func motion_weight() -> float:
	if not active or water_contact:
		return 0.0
	if cause == Cause.JUMP:
		return smoothstep(.45, 1.25, takeoff_y - (peak - height)) * smoothstep(2.7, 5.0, speed)
	return smoothstep(.015, .20, age) * smoothstep(.42, 2.25, speed)


func apply_impact(health: Breath, normal_speed: float, drop: float, surface: Surface,
		load: float, gravity: float) -> void:
	var effective := minf(drop, normal_speed * normal_speed / (2.0 * gravity))
	if effective <= SAFE_HEIGHT:
		return
	last_impact_height = drop
	last_impact_speed = normal_speed
	last_surface = surface
	var damage := 0.0
	for index in range(1, HEIGHTS.size()):
		var blend := clampf(inverse_lerp(HEIGHTS[index - 1], HEIGHTS[index], effective), 0.0, 1.0)
		damage = lerpf(DAMAGE[index - 1], DAMAGE[index], blend)
		if blend < 1.0:
			break
	damage += maxf(0.0, effective - float(HEIGHTS.back())) * 18.0
	damage *= SURFACE_LOAD[surface] * load
	if damage < .5:
		return
	health.apply_impact_damage(damage)
	last_damage += damage


func surface_at(collider: Object, beach: Beach, point: Vector3, normal: Vector3) -> Surface:
	if collider is Node:
		match collider.get_meta(&"impact_surface", &""):
			&"sand": return Surface.SAND
			&"soil": return Surface.SOIL
			&"rock": return Surface.ROCK
			&"wood": return Surface.WOOD
	if collider is CollisionObject3D and (collider.collision_layer & Beach.COLLISION_LAYER) != 0:
		var local := beach.local_point(Vector2(point.x, point.z))
		var inland := local.y - Beach.shore_offset(local.x) + 4.1
		return Surface.SOIL if inland > 29.0 or (inland > 20.0 and normal.y < .83) else Surface.SAND
	return Surface.ROCK
