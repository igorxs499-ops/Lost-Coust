extends RefCounted
## Amostra a área de apoio de uma bota sem prolongar o plano de uma pedra além da sua borda.

const Beach := preload("res://scripts/Beach.gd")
const Slope := preload("res://scripts/TerrenoInclinadoArthur.gd")
const HALF_WIDTH := .047
const INTERVAL := .074
const MAX_SAMPLE_DRIFT := .105

# Centro e os quatro cantos da sola, no espaço da bota.
var points := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var normals := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
var solid := PackedByteArray([0, 0, 0, 0, 0])
var origin := Vector3.ZERO
var yaw := 0.0
var due := 0.0
var sampled := false
var has_solid := false
var weight := 0.0
var target_weight := 0.0
var normal := Vector3.UP
var seat_offset := Vector3.ZERO


func reset() -> void:
	sampled = false
	has_solid = false
	weight = 0.0
	target_weight = 0.0
	normal = Vector3.UP
	seat_offset = Vector3.ZERO
	due = 0.0


func update(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D,
		beach: Beach, point: Vector3, angle: float, heel: float, tip: float,
		delta: float, planted: bool) -> bool:
	due -= delta
	var travel := Vector2(point.x - origin.x, point.z - origin.z).length_squared()
	var refresh := not sampled or due <= 0.0 or travel > MAX_SAMPLE_DRIFT * MAX_SAMPLE_DRIFT 			or absf(angle_difference(yaw, angle)) > .24
	if refresh:
		var heading := Basis(Vector3.UP, angle)
		var middle := (heel + tip) * .5
		origin = point
		yaw = angle
		due = .113 if planted else INTERVAL
		sampled = true
		probe(space, query, beach, 0, point + heading.z * middle)
		var left := heading.x * HALF_WIDTH
		probe(space, query, beach, 1, point + heading.z * heel - left)
		probe(space, query, beach, 2, point + heading.z * heel + left)
		probe(space, query, beach, 3, point + heading.z * tip - left)
		probe(space, query, beach, 4, point + heading.z * tip + left)
		has_solid = solid[0] != 0 or solid[1] != 0 or solid[2] != 0 or solid[3] != 0 or solid[4] != 0
		var back := (points[1].y + points[2].y) * .5
		var front := (points[3].y + points[4].y) * .5
		var center_bump := absf(points[0].y - (back + front) * .5)
		var twist := absf((points[2].y - points[1].y) - (points[4].y - points[3].y)) * .5
		target_weight = 1.0 if has_solid else smoothstep(.010, .056, maxf(center_bump, twist))
		var forward_grade := (front - back) / maxf(.01, tip - heel)
		var side_grade := (points[2].y + points[4].y - points[1].y - points[3].y) / (4.0 * HALF_WIDTH)
		var grade := Vector2(side_grade, forward_grade).limit_length(tan(Slope.MAX_ANGLE))
		normal = (heading * Vector3(-grade.x, 1.0, -grade.y)).normalized()
		seat_offset = Vector3.ZERO
		if has_solid:
			var support := highest_solid()
			var plane := normals[support]
			# Quando a sola atravessa um degrau, use a face apoiada; a reta
			# entre os dois níveis não é uma superfície em que o pé possa assentar.
			var gap := 0.0
			for index in points.size():
				var difference := points[index] - points[support]
				gap = maxf(gap, absf(plane.dot(difference)))
			var edge_weight := smoothstep(.014, .070, gap)
			normal = normal.slerp(plane, edge_weight)
			# Ao adquirir o apoio, aproxime a sola da área útil da pedra.
			var count := 0
			var center := Vector3.ZERO
			for index in points.size():
				if solid[index] != 0 and absf(plane.dot(points[index] - points[support])) < .026:
					center += points[index]
					count += 1
			if count > 0 and count < points.size():
				seat_offset = (center / count - points[0]).slide(Vector3.UP).limit_length(.045) * edge_weight
	weight = move_toward(weight, target_weight, delta * 11.0)
	return refresh


func probe(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D,
		beach: Beach, index: int, point: Vector3) -> void:
	var terrain := beach.surface(Vector2(point.x, point.z))
	points[index] = Vector3(point.x, terrain, point.z)
	solid[index] = 0
	normals[index] = Vector3.UP
	query.from = point + Vector3.UP * .31
	query.to = point - Vector3.UP * .49
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return
	var hit_point: Vector3 = hit.position
	var hit_normal: Vector3 = hit.normal
	if hit_normal.y >= Slope.MIN_FLOOR_Y and hit_point.y > terrain + .005:
		solid[index] = 1
		points[index] = hit_point
		normals[index] = hit_normal


func highest_solid() -> int:
	var found := -1
	for index in points.size():
		if solid[index] != 0 and (found < 0 or points[index].y > points[found].y):
			found = index
	return found


func height(point: Vector3, terrain: float) -> float:
	if not has_solid:
		return terrain
	# Uma amostra de areia também participa da escolha da amostra mais próxima.
	# Assim o plano do objeto não invade a região vizinha ao descer da pedra.
	var nearest := -1
	var distance := .112 * .112
	for index in points.size():
		var sample := points[index]
		var square := Vector2(point.x - sample.x, point.z - sample.z).length_squared()
		if square < distance:
			nearest = index
			distance = square
	if nearest < 0 or solid[nearest] == 0:
		return terrain
	var normal_at_point := normals[nearest]
	var offset := point - points[nearest]
	var surface := points[nearest].y - (offset.x * normal_at_point.x + offset.z * normal_at_point.z) / normal_at_point.y
	return maxf(terrain, surface)
