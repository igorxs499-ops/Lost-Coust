extends RefCounted
## Geometria e trajetória validada para cruzar de um lado do obstáculo ao outro.

const Ocean := preload("res://scripts/Ocean.gd")
const LOW := .33
const MEDIUM := .63
const MIN_RISE := .09
const MAX_RISE := .87
const MAX_DEPTH := .94
const FLOOR_NORMAL := .77
const LANES := [.12, .24, .38, .52, .68]

enum Style { LOW_STEP, ONE_HAND, TWO_HANDS, RUNNING }

var style := Style.LOW_STEP
var start := Vector3.ZERO
var front := Vector3.ZERO
var landing := Vector3.ZERO
var heading := Vector3.BACK
var across := Vector3.RIGHT
var obstacle_id := RID()
var obstacle_height := 0.0
var medium: bool:
	get: return obstacle_height > LOW and obstacle_height <= MEDIUM
var top := 0.0
var width := 0.0
var left_extent := 0.0
var right_extent := 0.0
var depth := 0.0
var front_distance := 0.0
var landing_normal := Vector3.UP
var palm_points := PackedVector3Array()
var palm_normals := PackedVector3Array()
var boot_points := PackedVector3Array()
var boot_normals := PackedVector3Array()
var top_step := Vector3.INF
var top_step_normal := Vector3.UP
var lead := 0
var landing_lead := 0
var support_hand := -1
var pace := 0.0
var duration := 1.0
var radius := .23
var traverse_start := 0.0
var traverse_end := 0.0
var raise_until := .34
var lower_from := .77
var cruise_height := 0.0
var exit_speed := 0.0
var distance := 0.0
var ray := PhysicsRayQueryParameters3D.new()
var overlap := PhysicsShapeQueryParameters3D.new()
var capsule := CapsuleShape3D.new()


func build(actor: CharacterBody3D, ocean: Ocean, desired: Vector3, speed: float, stamina: float,
		lead_foot: int, body_radius: float, height: float) -> bool:
	start = actor.global_position
	heading = desired.slide(Vector3.UP).normalized()
	if heading.is_zero_approx():
		return false
	across = Vector3.UP.cross(heading)
	lead = lead_foot
	pace = speed
	radius = body_radius
	ray.collision_mask = actor.collision_mask
	ray.exclude = [actor.get_rid()]
	var space := actor.get_world_3d().direct_space_state
	if not measure_obstacle(space, speed):
		return false

	style = Style.LOW_STEP
	if obstacle_height > LOW:
		style = Style.TWO_HANDS if obstacle_height > MEDIUM else Style.ONE_HAND
	# Uma corrida precisa de espaço para a impulsão, e a passada de apoio
	# único precisa ficar dentro do alcance do braço em movimento.
	var run_in := speed >= 2.55 and stamina >= .27 and front_distance >= radius + .30
	if run_in and obstacle_height <= MEDIUM and depth <= .72:
		style = Style.RUNNING
	if style == Style.TWO_HANDS and stamina < .22:
		return false
	if not find_palms(space):
		return false
	find_top_step(space)
	landing_lead = 1 - lead if top_step.is_finite() else lead
	if not find_landing(space, ocean):
		return false
	set_timing(stamina)

	capsule.radius = body_radius
	capsule.height = height
	overlap.shape = capsule
	overlap.collision_mask = actor.collision_mask
	overlap.exclude = ray.exclude
	overlap.transform = Transform3D(Basis.IDENTITY, landing + Vector3.UP * (height * .5 + .005))
	if not space.intersect_shape(overlap, 1).is_empty():
		return false
	# Teste a mesma cápsula ao longo do arco, incluindo teto, face oposta
	# e a descida. Durante a execução os testes são repetidos a cada tick.
	var sweep := actor.global_transform
	for index in range(1, 23):
		var next := position_at(index / 22.0)
		if actor.test_move(sweep, next - sweep.origin, null, .001):
			return false
		sweep.origin = next
	return true


func measure_obstacle(space: PhysicsDirectSpaceState3D, speed: float) -> bool:
	var reach := lerpf(.79, 1.22, smoothstep(1.4, 4.4, speed))
	var face := {}
	for level: float in [.11, .25, .47, .68, .83]:
		var origin := start + Vector3.UP * level
		var hit := cast(space, origin, origin + heading * reach)
		if not hit.is_empty() and hit.collider is StaticBody3D and (int(hit.collider.collision_layer) & 1) != 0:
			var normal: Vector3 = hit.normal
			if normal.y < .66 and -normal.slide(Vector3.UP).normalized().dot(heading) >= .57:
				face = hit
				break
	if face.is_empty():
		return false
	front = face.position
	front_distance = (front - start).dot(heading)
	obstacle_id = face.rid
	var first := surface(space, front + heading * .085)
	if not is_obstacle_top(first):
		first = surface(space, front + heading * .16)
	if not is_obstacle_top(first):
		return false
	top = (first.position as Vector3).y
	obstacle_height = top - start.y
	if obstacle_height < MIN_RISE or obstacle_height > MAX_RISE:
		return false

	var inside := .085
	var outside := 0.0
	for segment in range(1, 12):
		var next := .085 + segment * .09
		var hit := surface(space, front + heading * next)
		if not is_obstacle_top(hit):
			outside = next
			break
		inside = next
		top = maxf(top, (hit.position as Vector3).y)
	if outside <= 0.0:
		return false
	for index in 3:
		var middle := (inside + outside) * .5
		if is_obstacle_top(surface(space, front + heading * middle)):
			inside = middle
		else:
			outside = middle
	depth = (inside + outside) * .5
	obstacle_height = top - start.y
	if depth > MAX_DEPTH or obstacle_height > MAX_RISE:
		return false
	var cross_section := front + heading * minf(.20, depth * .5)
	right_extent = side_extent(space, cross_section, 1.0)
	left_extent = side_extent(space, cross_section, -1.0)
	width = right_extent + left_extent
	return width >= .15


func side_extent(space: PhysicsDirectSpaceState3D, point: Vector3, side: float) -> float:
	var nearest := 0.0
	for offset: float in LANES:
		if not is_obstacle_top(surface(space, point + across * offset * side)):
			var outside := offset
			for index in 3:
				var mid := (nearest + outside) * .5
				if is_obstacle_top(surface(space, point + across * mid * side)):
					nearest = mid
				else:
					outside = mid
			return nearest
		nearest = offset
	return nearest


func find_palms(space: PhysicsDirectSpaceState3D) -> bool:
	palm_points = PackedVector3Array([Vector3.INF, Vector3.INF])
	palm_normals = PackedVector3Array([Vector3.UP, Vector3.UP])
	support_hand = -1
	if style == Style.LOW_STEP or (style == Style.RUNNING and obstacle_height <= LOW):
		return true
	var offset := minf(.125, depth * .55)
	for index in 2:
		var sign := 1.0 if index == 0 else -1.0
		var contact := surface(space, front + heading * offset + across * (.192 * sign))
		if is_obstacle_top(contact) and (contact.normal as Vector3).y >= .72:
			var patch := (contact.position as Vector3) + heading * .055
			var edge := surface(space, patch)
			if is_obstacle_top(edge) and absf((edge.position as Vector3).y - (contact.position as Vector3).y) < .065:
				palm_points[index] = contact.position
				palm_normals[index] = contact.normal
	if style == Style.TWO_HANDS:
		return (width >= .46 and palm_points[0].is_finite() and palm_points[1].is_finite()
				and absf(palm_points[0].y - palm_points[1].y) < .115)
	support_hand = 1 - lead
	if not palm_points[support_hand].is_finite():
		support_hand = lead
	return palm_points[support_hand].is_finite()


func find_top_step(space: PhysicsDirectSpaceState3D) -> void:
	top_step = Vector3.INF
	if (style != Style.LOW_STEP and style != Style.ONE_HAND) or depth < .36:
		return
	var step_foot := lead if style == Style.LOW_STEP else 1 - support_hand
	var candidate := front + heading * (depth * .51) + across * (.148 if step_foot == 0 else -.148)
	var hit := surface(space, candidate)
	if not is_obstacle_top(hit):
		return
	for offset: float in [-.127, .130]:
		var sole_end := surface(space, candidate + heading * offset)
		if not is_obstacle_top(sole_end) or absf((sole_end.position as Vector3).y - (hit.position as Vector3).y) > .085:
			return
	lead = step_foot
	top_step = hit.position
	top_step_normal = hit.normal


func find_landing(space: PhysicsDirectSpaceState3D, ocean: Ocean) -> bool:
	var run_out := .32 if style == Style.RUNNING else .16
	landing = front + heading * (depth + radius + run_out)
	var ground := surface(space, landing)
	if not is_landing(ground, ocean):
		return false
	var ground_height := (ground.position as Vector3).y
	if ground_height < start.y - .32 or ground_height > start.y + .30:
		return false
	landing_normal = ground.normal
	var highest := ground_height
	for lane: float in [-.157, .157]:
		var edge := surface(space, landing + across * lane)
		if not matches_landing(edge, ground_height, ocean):
			return false
		highest = maxf(highest, (edge.position as Vector3).y)

	boot_points.clear()
	boot_normals.clear()
	for index in 2:
		var lane := .132 if index == 0 else -.132
		var stagger := .14 if index == landing_lead else -.082
		var spot := landing + across * lane + heading * stagger
		var ankle := surface(space, spot)
		if not matches_landing(ankle, ground_height, ocean):
			return false
		for offset: float in [-.132, .136]:
			var sole_end := surface(space, spot + heading * offset)
			if not matches_landing(sole_end, ground_height, ocean):
				return false
		boot_points.append(ankle.position)
		boot_normals.append(ankle.normal)
	landing.y = highest + .026
	return true


func takeoff_surface(actor: CharacterBody3D, ocean: Ocean, toe: Vector3) -> Dictionary:
	var hit := surface(actor.get_world_3d().direct_space_state, toe)
	if not matches_landing(hit, start.y, ocean) or (toe - front).dot(heading) >= -.085:
		return {}
	return hit


func matches_landing(hit: Dictionary, ground_height: float, ocean: Ocean) -> bool:
	return is_landing(hit, ocean) and absf((hit.position as Vector3).y - ground_height) < .104


func landing_still_supported(actor: CharacterBody3D, ocean: Ocean) -> bool:
	var space := actor.get_world_3d().direct_space_state
	var ground := surface(space, landing)
	if not matches_landing(ground, landing.y - .026, ocean):
		return false
	for boot in boot_points:
		for offset: float in [-.132, 0.0, .136]:
			if not matches_landing(surface(space, boot + heading * offset), boot.y, ocean):
				return false
	return true


func is_landing(hit: Dictionary, ocean: Ocean) -> bool:
	if hit.is_empty() or hit.rid == obstacle_id or (hit.normal as Vector3).y < FLOOR_NORMAL:
		return false
	var point: Vector3 = hit.position
	return ocean == null or point.y > ocean.surface(Vector2(point.x, point.z)) + .028


func is_obstacle_top(hit: Dictionary) -> bool:
	return not hit.is_empty() and hit.rid == obstacle_id and (hit.normal as Vector3).y >= .36 			and (hit.position as Vector3).y >= start.y + MIN_RISE - .009


func surface(space: PhysicsDirectSpaceState3D, point: Vector3) -> Dictionary:
	var column := Vector3(point.x, start.y, point.z)
	return cast(space, column + Vector3.UP * (MAX_RISE + .145), column - Vector3.UP * .51)


func cast(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	ray.from = from
	ray.to = to
	return space.intersect_ray(ray)


func set_timing(stamina: float) -> void:
	var running := style == Style.RUNNING
	distance = (landing - start).dot(heading)
	traverse_start = maxf(0.0, front_distance - radius - .046)
	traverse_end = minf(distance - .021, front_distance + depth + radius + .040)
	cruise_height = maxf(top + .046, landing.y + .050)
	match style:
		Style.LOW_STEP:
			duration = clampf(.58 + distance * .21, .70, 1.02)
			raise_until = .33
		Style.ONE_HAND:
			duration = clampf(.73 + distance * .20, .86, 1.13)
			raise_until = .39
		Style.TWO_HANDS:
			duration = clampf(.88 + distance * .21, 1.04, 1.27)
			raise_until = .43
		Style.RUNNING:
			duration = clampf(distance / maxf(2.2, pace * .88) + .19, .59, .87)
			raise_until = clampf(traverse_start / distance * .94, .20, .33)
	duration *= lerpf(1.14, 1.0, stamina)
	lower_from = .75 if running else .76
	exit_speed = minf(pace * .79, 4.3) if running else minf(pace * .58, 1.33)


func position_at(phase: float) -> Vector3:
	var t := clampf(phase, 0.0, 1.0)
	var first := traverse_start / raise_until
	var middle := (traverse_end - traverse_start) / (lower_from - raise_until)
	var last := (distance - traverse_end) / (1.0 - lower_from)
	var join_a := minf(first, middle) * .86
	var join_b := minf(middle, last) * .94
	var x: float
	if t < raise_until:
		x = hermite(0.0, traverse_start, minf(pace * duration, first * 1.65), join_a, 0.0, raise_until, t)
	elif t < lower_from:
		x = hermite(traverse_start, traverse_end, join_a, join_b, raise_until, lower_from, t)
	else:
		x = hermite(traverse_end, distance, join_b, minf(exit_speed * duration, last * 1.65), lower_from, 1.0, t)
	var point := start + heading * x
	var jump_start := lerpf(.105, .068, smoothstep(.38, .63, obstacle_height)) if style == Style.RUNNING else 0.0
	point.y = lerpf(start.y, cruise_height, smoothstep(jump_start, raise_until, t))
	point.y = lerpf(point.y, landing.y, smoothstep(lower_from, 1.0, t))
	# Ponto mais alto depois da impulsão, antes de o pé de recepção se estender.
	var flight := smoothstep(raise_until * .50, raise_until + .13, t)
	flight *= 1.0 - smoothstep(raise_until + .13, lower_from + .06, t)
	var rise := .016 if top_step.is_finite() else (.061 if style == Style.RUNNING else .035)
	point.y += flight * rise
	return point


static func hermite(a: float, b: float, tangent_a: float, tangent_b: float, start_t: float, end_t: float, t: float) -> float:
	var span := end_t - start_t
	var u := clampf((t - start_t) / span, 0.0, 1.0)
	var u2 := u * u
	var eased := u2 * (3.0 - 2.0 * u)
	return lerpf(a, b, eased) + (u2 * (u - 2.0) + u) * tangent_a * span + u2 * (u - 1.0) * tangent_b * span
