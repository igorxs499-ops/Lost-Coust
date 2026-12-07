extends RefCounted
## As pegadas pertencem à geometria física. Uma faixa lisa só oferece a
## borda superior, e apenas se os dois braços realmente puderem alcançá-la.

const Ocean := preload("res://scripts/Ocean.gd")
const HAND_WIDTH := .197
const HANG_OFFSET := .417
const HANG_HEIGHT := 1.83
const MAX_STEP := .43

class Hold:
	var point: Vector3
	var edge: Vector3
	var normal: Vector3

class Station:
	var root: Vector3
	var hands: Array[Hold] = []
	var boots: Array[Hold] = []
	var edge: Vector3

class Deck:
	var root: Vector3
	var outside: Vector3
	var boots: Array[Hold] = []

var heading := Vector3.BACK
var across := Vector3.RIGHT
var wall: RID
var wall_body: StaticBody3D
var ray := PhysicsRayQueryParameters3D.new()
var space: PhysicsDirectSpaceState3D
var sea: Ocean


func configure(actor: CharacterBody3D, ocean: Ocean) -> void:
	space = actor.get_world_3d().direct_space_state
	ray.collision_mask = actor.collision_mask
	ray.exclude = [actor.get_rid()]
	sea = ocean


func acquire(actor: CharacterBody3D, ocean: Ocean, approach: Vector3, airborne: bool) -> Station:
	configure(actor, ocean)
	var origin := actor.global_position
	for level: float in [1.31, 1.60, 1.07, 1.89]:
		var start := origin + Vector3.UP * level
		var hit := cast(start, start + approach * (.81 if not airborne else .70))
		if not wall_face(hit, approach):
			continue
		set_wall(hit)
		var face: Vector3 = hit.position
		var search := Vector2(1.47, 2.01) if airborne else Vector2(1.55, 1.96)
		var grip := pair(face, origin.y + search.x, origin.y + search.y)
		if grip == null and not airborne:
			grip = pair(face, origin.y + 1.92, origin.y + 2.15)
		if grip == null:
			continue
		var rise := grip.root.y - origin.y
		if rise < (-.22 if airborne else -.035) or rise > (.24 if airborne else .38):
			continue
		if actor.global_position.distance_to(grip.root) < .69:
			return grip
	return null


func from_top(actor: CharacterBody3D, ocean: Ocean, outward: Vector3) -> Station:
	configure(actor, ocean)
	var start := actor.global_position
	for distance: float in [.43, .67, .90]:
		var beyond := start + outward * distance - Vector3.UP * .19
		var face := cast(beyond, beyond - outward * .59)
		if not wall_face(face, -outward):
			continue
		set_wall(face)
		var station := pair(face.position, start.y - .11, start.y + .065)
		if station != null and (start - station.edge).dot(heading) >= .29:
			return station
	return null


func set_wall(hit: Dictionary) -> void:
	wall = hit.rid
	wall_body = hit.collider
	var normal: Vector3 = hit.normal
	heading = -normal.slide(Vector3.UP).normalized()
	across = Vector3.UP.cross(heading)


func wall_face(hit: Dictionary, toward: Vector3) -> bool:
	if hit.is_empty() or not hit.collider is StaticBody3D or (hit.collider.collision_layer & 1) == 0:
		return false
	var normal: Vector3 = hit.normal
	return absf(normal.y) < .62 and -normal.slide(Vector3.UP).normalized().dot(toward) >= .68


func pair(center: Vector3, minimum: float, maximum: float) -> Station:
	var station := Station.new()
	for side: float in [1.0, -1.0]:
		var held := ledge_at(center + across * HAND_WIDTH * side, minimum, maximum)
		if held == null:
			return null
		station.hands.append(held)
	var a := station.hands[0].edge
	var b := station.hands[1].edge
	var split := a - b
	if absf(split.y) > .145 or absf(split.dot(heading)) > .16:
		return null
	station.edge = (a + b) * .5
	station.root = station.edge - heading * HANG_OFFSET - Vector3.UP * HANG_HEIGHT
	var ground := ground_under(station.root + Vector3.UP * .105, .42)
	if ground != null and ground.point.y >= station.root.y - .10:
		station.root.y = maxf(ground.point.y + .026, station.root.y)
	if station.edge.y - station.root.y < 1.54 or not dry(station.root):
		return null
	for side: float in [1.0, -1.0]:
		var lane := station.edge + across * .135 * side
		var foothold := ledge_at(lane, station.root.y + .11, station.root.y + .54)
		if foothold != null:
			var patch := foothold.edge + heading * .103
			var supported := cast(patch + Vector3.UP * .055, patch - Vector3.UP * .075)
			if solid_top(supported, .69) and absf(float(supported.position.y) - foothold.point.y) < .045:
				foothold.point = foothold.edge + heading * .043
				station.boots.append(foothold)
				continue
		var floor := ground_under(station.root + across * .135 * side + heading * .127, .19)
		station.boots.append(floor if floor != null and floor.point.y < station.root.y + .12 else null)
	return station


func ledge_at(reference: Vector3, minimum: float, maximum: float) -> Hold:
	for inset: float in [-.14, -.065, .028, .115, .20, .29]:
		var column := reference + heading * inset
		column.y = maximum
		var top := cast(column, Vector3(column.x, minimum, column.z))
		if not solid_top(top, .68):
			continue
		var point: Vector3 = top.position
		var outside := point - heading * .48
		var inside := point + heading * .036
		var face := cast(outside - Vector3.UP * .028, inside - Vector3.UP * .028)
		if not wall_face(face, heading) or face.rid != wall:
			continue
		var edge: Vector3 = face.position
		edge.y = point.y
		var upper := cast(edge - heading * .16 + Vector3.UP * .045, edge + heading * .105 + Vector3.UP * .045)
		if not upper.is_empty():
			continue
		var patch := edge + heading * .079
		var palm := cast(patch + Vector3.UP * .055, patch - Vector3.UP * .065)
		if not solid_top(palm, .69):
			continue
		var hold := Hold.new()
		hold.edge = edge
		hold.point = palm.position
		hold.normal = palm.normal
		if absf(hold.point.y - edge.y) < .043 and dry(hold.point):
			return hold
	return null


func solid_top(hit: Dictionary, minimum_normal: float) -> bool:
	return not hit.is_empty() and hit.rid == wall and hit.normal.y >= minimum_normal


func ground_under(point: Vector3, depth: float) -> Hold:
	var hit := cast(point + Vector3.UP * .095, point - Vector3.UP * depth)
	if hit.is_empty() or hit.normal.y < .76 or not dry(hit.position):
		return null
	var contact := Hold.new()
	contact.point = hit.position
	contact.normal = hit.normal
	contact.edge = hit.position
	return contact


func next_station(current: Station, horizontal: float, vertical: float) -> Station:
	var center := current.edge + across * horizontal
	var y := center.y
	var next: Station
	if absf(horizontal) > .01:
		next = pair(center, y - .125, y + .125)
	elif vertical > 0.0:
		next = pair(center, y + .19, y + MAX_STEP)
	else:
		next = pair(center, y - MAX_STEP - .04, y - .16)
	if next != null and absf(next.root.y - current.root.y) <= MAX_STEP + .065:
		return next
	return null


func deck_at(station: Station, desired := Vector3.INF) -> Deck:
	var result := Deck.new()
	var center := station.edge + heading * .52 if not desired.is_finite() else desired
	var max_y := station.edge.y
	for side: float in [.115, -.115]:
		var ball := center + across * side + heading * (.077 if side > 0.0 else -.06)
		ball.y = station.edge.y + .015
		var boot := ground_under(ball, .115)
		if boot == null or boot.point.y > station.edge.y + .115:
			return null
		for offset: float in [-.144, .134]:
			var boundary := ground_under(ball + heading * offset, .12)
			if boundary == null or absf(boundary.point.y - boot.point.y) > .075:
				return null
		max_y = maxf(max_y, boot.point.y)
		result.boots.append(boot)
	result.root = Vector3(center.x, max_y + .021, center.z)
	result.outside = station.root
	result.outside.y = max_y + .058
	return result


func cast(from: Vector3, to: Vector3) -> Dictionary:
	ray.from = from
	ray.to = to
	return space.intersect_ray(ray)


func dry(point: Vector3) -> bool:
	return sea == null or point.y > sea.surface(Vector2(point.x, point.z)) + .03
