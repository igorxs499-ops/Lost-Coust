extends RefCounted
## Recuperação procedural da marcha após contato baixo ou perda brusca de apoio.

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Beach := preload("res://scripts/Beach.gd")
const MIN_HEIGHT := .042
const MAX_HEIGHT := .265
const MIN_SPEED := .92

enum Reaction { NONE, LIGHT, FRONT, SIDE }
enum Recovery { NONE, CLEAR_OBSTACLE, QUICK_PLANT, SIDE_STEP, LOST_SUPPORT }

var reaction := Reaction.NONE
var recovery := Recovery.NONE
var contact_foot := 0
var step_height := 0.0
## Deslocamento no mundo em X/Z, altura da sola em Y e pedido de apoio em W.
var steps := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])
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
var hands := PackedInt32Array()
var query := PhysicsRayQueryParameters3D.new()


func setup(actor: CharacterBody3D, rig: Skeleton3D) -> void:
	query.collision_mask = actor.collision_mask
	query.exclude = [actor.get_rid()]
	for suffix in [".L", ".R"]:
		forearms.append(rig.find_bone("Forearm" + suffix))
		hands.append(rig.find_bone("Hand" + suffix))


func reset() -> void:
	reaction = Reaction.NONE
	recovery = Recovery.NONE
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
		recovery = Recovery.NONE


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
	var authority := .21 if reaction == Reaction.LIGHT else .52
	var original := intent * (1.0 - authority * brace)
	# A tentativa de recuperar o apoio passa pela aceleração e pelas colisões normais.
	var reach := pulse(t, .13, .39, .59, .92)
	var rescue := correction
	if floor_normal.y < .88:
		# Em rampas, reduza só a passada corretiva no sentido da descida.
		var down := floor_normal.slide(Vector3.UP).normalized()
		rescue -= down * maxf(0.0, rescue.dot(down)) * .65
	if intent.dot(direction) < -.08:
		reach *= .34
	return original + rescue * (reach * lerpf(.23, .90, severity))


func stride_scale() -> float:
	return 1.0 - lerpf(.21, .40, severity) * envelope()


func extra_support() -> float:
	return .047 * envelope()


func facing_yaw(motion_yaw: float, intent: Vector3) -> float:
	if reaction == Reaction.NONE:
		return motion_yaw
	if not intent.is_zero_approx() and intent.normalized().dot(direction) < .58:
		return motion_yaw
	var original_yaw := atan2(direction.x, direction.z)
	# A recovery step can travel sideways before the shoulders turn.
	var limit := lerpf(PI, .37, envelope())
	return original_yaw + clampf(angle_difference(original_yaw, motion_yaw), -limit, limit)


func inspect_body(actor: CharacterBody3D, gait: Gait, beach: Beach, origin: Vector3,
		momentum: Vector3, floor_normal: Vector3, stamina: float) -> void:
	if reaction != Reaction.NONE or cooldown > 0.0 or momentum.length_squared() < MIN_SPEED * MIN_SPEED:
		return
	var heading := momentum.normalized()
	# Sem contato direto da ponta, use a perna mais adiantada na fase aérea.
	var left := swing_progress(gait, 0)
	var right := swing_progress(gait, 1)
	var foot := 0 if left >= right else 1
	for index in actor.get_slide_collision_count():
		var contact := actor.get_slide_collision(index)
		if try_face(actor, beach, origin, momentum, heading, floor_normal, stamina,
				contact.get_position(), contact.get_normal(), contact.get_collider_rid(), foot,
				maxf(left, right)):
			return


static func swing_progress(gait: Gait, foot: int) -> float:
	var phase := fposmod(gait.step_phase + foot * .5, 1.0)
	return inverse_lerp(gait.stance_fraction, 1.0, phase) if phase >= gait.stance_fraction else -1.0


func inspect_feet(actor: CharacterBody3D, gait: Gait, goal: Feet, beach: Beach, origin: Vector3, momentum: Vector3,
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
				stamina, hit.position, hit.normal, hit.rid, index, swing_progress(gait, index)):
			can_detect = false
	has_history = true


func try_face(actor: CharacterBody3D, beach: Beach, origin: Vector3, momentum: Vector3,
		heading: Vector3, floor_normal: Vector3, stamina: float, point: Vector3, normal: Vector3,
		collider: RID, foot: int, swing: float) -> bool:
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
	if absf(bias) < .01:
		bias = 1.0 if foot == 0 else -1.0
	# Eng, Winter & Patla (1994), doi:10.1007/BF00227520.
	var action := Recovery.CLEAR_OBSTACLE if swing >= 0.0 and swing < .53 else Recovery.QUICK_PLANT
	if incidence < .79 and effort >= .56:
		action = Recovery.SIDE_STEP
	start_event(point, heading, barrier, bias, effort, action, foot, height)
	return true


func inspect_ground(beach: Beach, origin: Vector3, actual: Vector3, floor_normal: Vector3,
		current_normal: Vector3, momentum: Vector3, stamina: float, delta: float) -> void:
	if reaction != Reaction.NONE or cooldown > 0.0 or momentum.length_squared() < 1.85 * 1.85:
		return
	var travel := actual * delta
	var tangent := -(floor_normal.x * travel.x + floor_normal.z * travel.z) / maxf(.6, floor_normal.y)
	var drop := tangent - travel.y
	var deviation := absf(drop)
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
	if absf(lean) < .065 and drop < .083:
		return
	var power := impact_strength(momentum.length(), deviation + .025, .56, current_normal.dot(heading), stamina)
	if power >= .28:
		var bias := 1.0 if lean < 0.0 else -1.0
		start_event(point, heading, right * bias, bias, power, Recovery.LOST_SUPPORT,
				1 if bias > 0.0 else 0, deviation)


static func impact_strength(speed: float, height: float, incidence: float, grade: float, stamina: float) -> float:
	var speed_load := smoothstep(.80, 4.55, speed)
	var step_load := smoothstep(.039, .235, height)
	var downhill := clampf(grade * 1.8, 0.0, 1.0)
	return clampf((.12 + .43 * speed_load + .45 * step_load) * lerpf(.69, 1.0, incidence)
			+ .09 * downhill + .13 * (1.0 - stamina), 0.0, 1.0)


func start_event(point: Vector3, heading: Vector3, barrier: Vector3, bias: float,
		effort: float, action: Recovery, foot: int, height: float) -> void:
	last_point = point
	severity = effort
	direction = heading
	var right := Vector3.UP.cross(heading)
	side = signf(bias) if absf(bias) > .01 else 1.0
	recovery = action
	contact_foot = foot
	step_height = height
	steps.fill(Vector4.ZERO)
	reaction = Reaction.LIGHT
	if severity >= .56:
		reaction = Reaction.SIDE if action in [Recovery.SIDE_STEP, Recovery.LOST_SUPPORT] else Reaction.FRONT
	var lateral_reach := .72 if action == Recovery.SIDE_STEP or action == Recovery.LOST_SUPPORT else .46
	var step := right * side * lateral_reach + heading * .32
	# Remova apenas a parte corretiva orientada para dentro do obstáculo.
	correction = step - barrier * minf(0.0, step.dot(barrier))
	if reaction == Reaction.FRONT:
		correction += barrier * .24
	age = 0.0
	duration = lerpf(.53, 1.04, severity)
	cooldown = duration + .36


static func pulse(t: float, start: float, rise: float, fall: float, end: float) -> float:
	return smoothstep(start, rise, t) * (1.0 - smoothstep(fall, end, t))


func prepare_steps(t: float) -> void:
	steps.fill(Vector4.ZERO)
	var across := Vector3.UP.cross(direction) * side
	var amount := lerpf(.5, 1.0, severity)
	if recovery == Recovery.CLEAR_OBSTACLE:
		var lift := pulse(t, .015, .29, .34, .63)
		var ahead := pulse(t, .16, .40, .54, .79)
		var height := clampf(step_height + .075, .115, .28)
		write_step(contact_foot, direction * (.17 * ahead) + across * (.032 * lift),
				height * lift * amount, -pulse(t, .015, .16, .49, .63))
		write_step(1 - contact_foot, Vector3.ZERO, 0.0, pulse(t, .01, .18, .40, .64))
	elif recovery == Recovery.QUICK_PLANT:
		var catch_weight := pulse(t, .06, .20, .29, .47)
		var reach := pulse(t, .23, .44, .53, .77)
		write_step(contact_foot, -direction * (.09 * catch_weight), 0.0, catch_weight)
		write_step(1 - contact_foot, (direction * .22 + across * .06) * reach * amount,
				.075 * reach * amount, -pulse(t, .18, .34, .57, .73))
	else:
		var outer := 0 if side > 0.0 else 1
		var reach := pulse(t, .08, .35, .48, .76)
		var plant := pulse(t, .02, .15, .39, .58)
		if recovery == Recovery.LOST_SUPPORT:
			outer = 1 - contact_foot
			reach = pulse(t, .03, .26, .42, .73)
		write_step(outer, (across * .215 + direction * .11) * reach * amount,
				.088 * reach * amount, -pulse(t, .06, .22, .46, .65))
		write_step(1 - outer, Vector3.ZERO, 0.0, plant)


func write_step(foot: int, travel: Vector3, height: float, support: float) -> void:
	steps[foot] = Vector4(travel.x, height, travel.z, support)


func pose(gait: Gait, model: Node3D) -> void:
	if reaction == Reaction.NONE or age <= 0.0:
		return
	var t := age / duration
	prepare_steps(t)
	var cue := envelope()
	var early := recovery == Recovery.CLEAR_OBSTACLE
	var sideways := recovery == Recovery.SIDE_STEP or recovery == Recovery.LOST_SUPPORT
	var pitch_peak := pulse(t, .01, .22 if early else .28, .31, .66)
	var settle := pulse(t, .32, .56, .68, 1.0)
	var front := .40 if sideways else (1.0 if reaction == Reaction.FRONT else .55)
	var lateral := 1.0 if sideways else .36
	var local_direction := model.global_basis.inverse() * direction
	var local_side := model.global_basis.inverse() * Vector3.UP.cross(direction) * side
	var pitch := (.21 + .41 * severity) * front * pitch_peak - .086 * settle * severity
	var roll := -local_side.x * lateral * (.10 + .29 * severity) * cue
	var yaw := local_side.x * .14 * severity * pulse(t, .08, .32, .47, .78)
	var pelvis := local_direction * (.054 * severity * pitch_peak) + local_side * (.082 * severity * cue)
	pelvis.y -= (.018 + .081 * severity) * cue + .034 * settle
	var rig := gait.skeleton
	var root := rig.get_bone_global_pose(rig.get_bone_parent(gait.hips)).basis
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + root.inverse() * pelvis)
	gait.rotate_spine(gait.hips, .19 * pitch, -.13 * roll, .36 * roll)
	gait.rotate_spine(gait.spine, .47 * pitch, -.22 * roll + .38 * yaw, .36 * roll)
	gait.rotate_spine(gait.chest, .34 * pitch, -.44 * roll + .62 * yaw, .28 * roll)
	var head_lag := pulse(t, .055, .28, .44, .84)
	gait.rotate_spine(gait.head, -.43 * pitch - .11 * severity * head_lag, .35 * roll, -.68 * roll)

	for index in gait.arms.size():
		var arm_side := 1.0 if index == 0 else -1.0
		var opposite := index != contact_foot
		var counter := pulse(t, .015, .16, .29, .66) if opposite else pulse(t, .065, .24, .33, .74)
		var arm_weight := lerpf(.43, 1.0, severity)
		var drive := (-.84 if opposite else .40) * front * counter
		drive -= settle * (.25 if opposite else .51) * front
		var spread := arm_side * (.24 + .64 * lateral) * counter * (1.0 if opposite else .78)
		turn_joint(rig, gait.arms[index], drive * arm_weight, spread * arm_weight)
		if forearms[index] >= 0:
			var brace := pulse(t, .11, .39, .53, .84)
			turn_joint(rig, forearms[index], -(.31 * counter + .39 * brace) * arm_weight, 0.0)
			if hands[index] >= 0:
				var wrist := pulse(t, .12, .37, .51, .82)
				turn_joint(rig, hands[index], .16 * wrist * arm_weight, arm_side * .09 * wrist)


static func turn_joint(rig: Skeleton3D, joint: int, pitch: float, roll: float) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(joint)).basis.orthonormalized().inverse()
	var offset := Quaternion(parent * Vector3.RIGHT, pitch) * Quaternion(parent * Vector3.BACK, roll)
	rig.set_bone_pose_rotation(joint, (offset * rig.get_bone_pose_rotation(joint)).normalized())
