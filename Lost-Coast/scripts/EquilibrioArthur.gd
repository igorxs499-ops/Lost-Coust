extends RefCounted
## Recuperação procedural da marcha após contato baixo ou perda brusca de apoio.

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Beach := preload("res://scripts/Beach.gd")
const MIN_HEIGHT := .042
const MAX_HEIGHT := .265
const MIN_SPEED := .92

enum Reaction { NONE, LIGHT, FRONT, SIDE }

var reaction := Reaction.NONE
var age := 0.0
var duration := 0.0
var severity := 0.0
var cooldown := 0.0
var last_point := Vector3.INF
var direction := Vector3.ZERO
var correction := Vector3.ZERO
var side := 0.0
var toe_history := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var swinging := PackedByteArray([0, 0])
var has_history := false
var forearms := PackedInt32Array()
var query := PhysicsRayQueryParameters3D.new()


func setup(actor: CharacterBody3D, rig: Skeleton3D) -> void:
	query.collision_mask = actor.collision_mask
	query.exclude = [actor.get_rid()]
	for bone in [&"Forearm.L", &"Forearm.R"]:
		forearms.append(rig.find_bone(bone))


func reset() -> void:
	reaction = Reaction.NONE
	cooldown = 0.0
	last_point = Vector3.INF
	has_history = false


func advance(delta: float, enabled: bool, position: Vector3) -> void:
	if not enabled:
		reset()
		return
	cooldown = maxf(0.0, cooldown - delta)
	if cooldown <= 0.0 and last_point.is_finite() and position.distance_squared_to(last_point) > 1.05 * 1.05:
		last_point = Vector3.INF
	if reaction == Reaction.NONE:
		return
	age += delta
	if age >= duration:
		reaction = Reaction.NONE


func envelope() -> float:
	if reaction == Reaction.NONE:
		return 0.0
	var t := age / duration
	return smoothstep(0.0, .12, t) * (1.0 - smoothstep(.54, 1.0, t))


func steer(intent: Vector3, floor_normal: Vector3) -> Vector3:
	if reaction == Reaction.NONE:
		return intent
	var t := age / duration
	var brace := envelope()
	var authority := .23 if reaction == Reaction.LIGHT else .64
	var original := intent * (1.0 - authority * brace)
	# A tentativa de recuperar o apoio passa pela aceleração e pelas colisões normais.
	var reach := smoothstep(.13, .43, t) * (1.0 - smoothstep(.66, 1.0, t))
	var rescue := correction
	if floor_normal.y < .88:
		# Em rampas, reduza só a passada corretiva no sentido da descida.
		var down := floor_normal.slide(Vector3.UP).normalized()
		rescue -= down * maxf(0.0, rescue.dot(down)) * .65
	return original + rescue * (reach * lerpf(.31, 1.02, severity))


func stride_scale() -> float:
	return 1.0 - lerpf(.21, .40, severity) * envelope()


func extra_support() -> float:
	return .047 * envelope()


func inspect_body(actor: CharacterBody3D, beach: Beach, origin: Vector3,
		momentum: Vector3, floor_normal: Vector3, stamina: float) -> void:
	if reaction != Reaction.NONE or cooldown > 0.0 or momentum.length_squared() < MIN_SPEED * MIN_SPEED:
		return
	var heading := momentum.normalized()
	for index in actor.get_slide_collision_count():
		var contact := actor.get_slide_collision(index)
		if try_face(actor, beach, origin, momentum, heading, floor_normal, stamina,
				contact.get_position(), contact.get_normal(), contact.get_collider_rid()):
			return


func inspect_feet(actor: CharacterBody3D, goal: Feet, beach: Beach, origin: Vector3, momentum: Vector3,
		floor_normal: Vector3, stamina: float, delta: float) -> void:
	var speed := momentum.length()
	if reaction != Reaction.NONE or cooldown > 0.0 or speed < MIN_SPEED:
		has_history = false
		return
	var heading := momentum / speed
	var can_detect := has_history
	var rig := goal.skeleton
	for index in goal.feet.size():
		var foot := goal.feet[index]
		var toe := rig.to_global(rig.get_bone_global_pose(foot.toe) * foot.tip_local)
		var last := toe_history[index]
		var moving := not foot.planted and foot.weight < .38
		var was_moving := swinging[index] != 0
		toe_history[index] = toe
		swinging[index] = int(moving)
		if not can_detect or not moving or not was_moving:
			continue
		var sweep := toe - last
		if sweep.dot(heading) < .44 * delta or sweep.length_squared() > .29 * .29:
			continue
		var ground := beach.surface(Vector2(toe.x, toe.z))
		if toe.y - ground > .29:
			continue
		query.from = last + Vector3.UP * .026
		query.to = toe + Vector3.UP * .026 + heading * .020
		var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and try_face(actor, beach, origin, momentum, heading, floor_normal,
				stamina, hit.position, hit.normal, hit.rid):
			can_detect = false
	has_history = true


func try_face(actor: CharacterBody3D, beach: Beach, origin: Vector3, momentum: Vector3,
		heading: Vector3, floor_normal: Vector3, stamina: float, point: Vector3, normal: Vector3,
		collider: RID) -> bool:
	if normal.y > .66 or normal.y < -.15:
		return false
	var barrier := normal.slide(Vector3.UP).normalized()
	var incidence := -heading.dot(barrier)
	if incidence < .25 or momentum.length() * incidence < .64:
		return false
	if last_point.distance_squared_to(point) < .48 * .48:
		return false
	var approach := point + barrier * .073
	var floor_y := beach.surface(Vector2(approach.x, approach.z))
	var offset := approach - origin
	var reference := origin.y - (floor_normal.x * offset.x + floor_normal.z * offset.z) / maxf(.60, floor_normal.y)
	var base := maxf(floor_y, reference - .062)
	if point.y < base + .012 or point.y > base + MAX_HEIGHT:
		return false
	var inside := point - barrier * .034
	query.from = Vector3(inside.x, base + MAX_HEIGHT + .022, inside.z)
	query.to = Vector3(inside.x, base + MIN_HEIGHT - .004, inside.z)
	var cap := actor.get_world_3d().direct_space_state.intersect_ray(query)
	if cap.is_empty() or cap.rid != collider or (cap.normal as Vector3).y < .49:
		return false
	var height := (cap.position as Vector3).y - base
	if height < MIN_HEIGHT or height > MAX_HEIGHT:
		return false
	var effort := impact_strength(momentum.length(), height, incidence, floor_normal.dot(heading), stamina)
	if effort < .21:
		return false
	var right := Vector3.UP.cross(heading)
	var lateral := right.dot(barrier)
	var body_side := right.dot(point - origin)
	var bias := lateral if absf(lateral) > .20 else -body_side
	start_event(point, heading, barrier, bias, effort, incidence)
	return true


func inspect_ground(beach: Beach, origin: Vector3, actual: Vector3, floor_normal: Vector3,
		current_normal: Vector3, momentum: Vector3, stamina: float, delta: float) -> void:
	if reaction != Reaction.NONE or cooldown > 0.0 or momentum.length_squared() < 1.85 * 1.85:
		return
	var travel := actual * delta
	var tangent := -(floor_normal.x * travel.x + floor_normal.z * travel.z) / maxf(.6, floor_normal.y)
	var deviation := absf(travel.y - tangent)
	if deviation < .047 or deviation > .16 or floor_normal.dot(current_normal) > .94:
		return
	var heading := momentum.normalized()
	var right := Vector3.UP.cross(heading)
	var point := origin + travel
	if last_point.distance_squared_to(point) < .48 * .48:
		return
	var left_point := point - right * .13
	var right_point := point + right * .13
	var lean := beach.surface(Vector2(left_point.x, left_point.z)) - beach.surface(Vector2(right_point.x, right_point.z))
	if absf(lean) < .065:
		return
	var power := impact_strength(momentum.length(), deviation + .025, .56, current_normal.dot(heading), stamina)
	if power >= .28:
		start_event(point, heading, right * signf(lean), lean, power, .55)


static func impact_strength(speed: float, height: float, incidence: float, grade: float, stamina: float) -> float:
	var speed_load := smoothstep(.80, 4.55, speed)
	var step_load := smoothstep(.039, .235, height)
	var downhill := clampf(grade * 1.8, 0.0, 1.0)
	return clampf((.12 + .43 * speed_load + .45 * step_load) * lerpf(.69, 1.0, incidence)
			+ .09 * downhill + .13 * (1.0 - stamina), 0.0, 1.0)


func start_event(point: Vector3, heading: Vector3, barrier: Vector3, bias: float,
		effort: float, incidence: float) -> void:
	last_point = point
	severity = effort
	direction = heading
	var right := Vector3.UP.cross(heading)
	side = signf(bias) if absf(bias) > .01 else 1.0
	reaction = Reaction.LIGHT
	if severity >= .56:
		reaction = Reaction.FRONT if incidence >= .79 else Reaction.SIDE
	var step := right * side * (.46 if reaction == Reaction.FRONT else .69) + heading * .34
	# Remova apenas a parte corretiva orientada para dentro do obstáculo.
	correction = step - barrier * minf(0.0, step.dot(barrier))
	if reaction == Reaction.FRONT:
		correction += barrier * .24
	age = 0.0
	duration = lerpf(.49, .96, severity)
	cooldown = duration + .36


func pose(gait: Gait, model: Node3D) -> void:
	if reaction == Reaction.NONE or age <= 0.0:
		return
	var t := age / duration
	var cue := envelope()
	var pitch_peak := sin(PI * smoothstep(0.0, .49, t)) if t < .49 else 0.0
	var settle := smoothstep(.37, .56, t) * (1.0 - smoothstep(.64, .96, t))
	var front := 1.0 if reaction == Reaction.FRONT else (.52 if reaction == Reaction.LIGHT else .34)
	var lateral := 1.0 if reaction == Reaction.SIDE else .40
	var local_direction := model.global_basis.inverse() * direction
	var local_side := model.global_basis.inverse() * Vector3.UP.cross(direction) * side
	var pitch := (.18 + .39 * severity) * front * pitch_peak - .095 * settle * severity
	var roll := -local_side.x * lateral * (.10 + .29 * severity) * cue
	var pelvis := local_direction * (.054 * severity * pitch_peak) + local_side * (.082 * severity * cue)
	pelvis.y -= (.023 + .091 * severity) * cue + .023 * settle
	var rig := gait.skeleton
	var root := rig.get_bone_global_pose(rig.get_bone_parent(gait.hips)).basis
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + root.inverse() * pelvis)
	gait.rotate_spine(gait.hips, .19 * pitch, -.13 * roll, .36 * roll)
	gait.rotate_spine(gait.spine, .47 * pitch, -.22 * roll, .36 * roll)
	gait.rotate_spine(gait.chest, .34 * pitch, -.44 * roll, .28 * roll)
	gait.rotate_spine(gait.head, -.58 * pitch, .35 * roll, -.68 * roll)

	for index in gait.arms.size():
		var arm_side := 1.0 if index == 0 else -1.0
		var reach := 1.0 + arm_side * local_side.x * .26
		var snap := (.25 + .50 * severity) * front * pitch_peak
		turn_joint(rig, gait.arms[index], -snap * reach, arm_side * (.15 + .54 * lateral) * cue * reach)
		if forearms[index] >= 0:
			turn_joint(rig, forearms[index], -(.28 + .41 * severity) * cue * reach, 0.0)


static func turn_joint(rig: Skeleton3D, joint: int, pitch: float, roll: float) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(joint)).basis.orthonormalized().inverse()
	var offset := Quaternion(parent * Vector3.RIGHT, pitch) * Quaternion(parent * Vector3.BACK, roll)
	rig.set_bone_pose_rotation(joint, (offset * rig.get_bone_pose_rotation(joint)).normalized())
