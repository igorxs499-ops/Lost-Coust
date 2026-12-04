extends RefCounted

var people: Node3D
var wreck: Node3D
var rain := 0.0
var cold := 0.0
var heat := 0.0
var wind := Vector3.ZERO
var threat_point := Vector3.ZERO
var alarm := 0.0
var focus := Vector3.ZERO
var focused := false
var obstacle := 0.0
var obstacle_point := Vector3.ZERO
var look := Vector2.ZERO
var eyes := Vector2.ZERO
var sample_time := 0.0
var query := PhysicsRayQueryParameters3D.new()

func configure(actor: CharacterBody3D) -> void:
	query.exclude = [actor.get_rid()]
	query.collision_mask = actor.collision_mask

func climate(wet: float, breeze: Vector3, daylight: float, season: float, damp: float) -> void:
	rain = wet
	wind = breeze
	# Exposure proxy from this coast's sun, season, wind and wet clothing.
	var warmth := clampf(0.38 + 0.48*daylight + 0.16*season - 0.38*damp - 0.19*breeze.length(),0.0,1.0)
	cold = 1.0 - smoothstep(0.08,0.40,warmth)
	heat = smoothstep(0.60,0.92,warmth)

func notice_strike(point: Vector3) -> void:
	threat_point = point
	alarm = 1.0

func update(actor: CharacterBody3D, model: Node3D, speed: float, delta: float) -> void:
	alarm = move_toward(alarm,0.0,delta*.45)
	sample_time -= delta
	var origin := actor.global_position + Vector3.UP*1.61
	if sample_time <= 0.0:
		sample_time = .13
		query.from = actor.global_position + Vector3.UP*.78
		query.to = query.from + model.global_basis.z * (1.15 + .28*speed)
		var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
		obstacle = 0.0
		if not hit.is_empty() and (hit.normal as Vector3).y < .70:
			obstacle_point = hit.position
			obstacle = 1.0
		var best := 0.0
		focused = false
		for item: Node3D in [people,wreck]:
			if not is_instance_valid(item) or not item.is_visible_in_tree():
				continue
			var point := item.global_position + Vector3.UP*(1.51 if item==people else .78)
			var offset := point-origin
			var score := (1.-smoothstep(2.,12.,offset.length()))*smoothstep(.10,.66,model.global_basis.z.dot(offset.normalized()))
			if score <= best: continue
			query.from = origin
			query.to = point
			var occluder := actor.get_world_3d().direct_space_state.intersect_ray(query)
			if not occluder.is_empty() and (occluder.position as Vector3).distance_to(point)>.55:
				continue
			best = score
			focus = point
			focused = true
	var relative := Vector3.ZERO
	if alarm > .32:
		relative = threat_point-origin
	elif obstacle > .01:
		relative = obstacle_point-origin
	elif focused:
		relative = focus-origin
	var target := Vector2.ZERO
	if relative.length_squared() > .01:
		var dir := model.global_basis.inverse()*relative.normalized()
		target = Vector2(clampf(atan2(dir.x,dir.z),-.80,.80),clampf(-asin(clampf(dir.y,-1.,1.)),-.36,.38))
	eyes = eyes.lerp(target,1.0-exp(-17.*delta))
	look = look.lerp(target*(1.0-.25*smoothstep(1.9,3.24,speed)),1.0-exp(-3.8*delta))
