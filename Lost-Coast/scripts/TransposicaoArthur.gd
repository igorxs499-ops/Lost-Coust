extends RefCounted
## Camada de movimento exclusiva da transposição em terra.

const Plan := preload("res://scripts/PlanoTransposicaoArthur.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Hands := preload("res://scripts/ApoioDasMaosArthur.gd")
const LAND_BLEND := .22

enum Outcome { CROSSING, LANDED, ABORTED }

var plan := Plan.new()
var active := false
var age := 0.0
var recovery := 0.0
var phase: float:
	get:
		return clampf(age / plan.duration, 0.0, 1.0)

var gait: Gait
var feet: Feet
var hands: Hands
var rig: Skeleton3D
var initial_rotations: Array[Quaternion] = []
var initial_positions := PackedVector3Array()
var initial_boots: Array[Transform3D] = []
var initial_wrists := PackedVector3Array()
var landing_boots: Array[Transform3D] = []
var wrist_anchors := PackedVector3Array()
var hand_load := PackedFloat32Array([0.0, 0.0])


func _init(controller: Gait, foot_support: Feet, hand_support: Hands) -> void:
	gait = controller
	feet = foot_support
	hands = hand_support
	rig = gait.skeleton


func begin(actor: CharacterBody3D, ocean: Ocean, direction: Vector3, speed: float, stamina: float,
		body_radius: float, standing_height: float) -> bool:
	var world := rig.global_transform
	var left := world * rig.get_bone_global_pose(feet.feet[0].ankle)
	var right := world * rig.get_bone_global_pose(feet.feet[1].ankle)
	var lead := 0 if (left.origin - right.origin).dot(direction) >= 0.0 else 1
	if not plan.build(actor, ocean, direction, speed, stamina, lead, body_radius, standing_height):
		return false
	initial_boots.assign([left, right])
	initial_wrists.clear()
	landing_boots.clear()
	wrist_anchors.clear()
	for index in 2:
		initial_wrists.append(rig.to_global(rig.get_bone_global_pose(hands.arms[index].hand).origin))
		landing_boots.append(boot_on(index, plan.boot_points[index], plan.boot_normals[index]))
		var normal := plan.palm_normals[index]
		var along := plan.heading.slide(normal).normalized()
		var contact := plan.palm_points[index]
		wrist_anchors.append(contact - along * .054 + normal * .034 if contact.is_finite() else Vector3.INF)
	capture()
	hand_load.fill(0.0)
	age = 0.0
	recovery = 0.0
	active = true
	return true


func capture() -> void:
	initial_rotations.resize(rig.get_bone_count())
	for bone in rig.get_bone_count():
		initial_rotations[bone] = rig.get_bone_pose_rotation(bone)
	initial_positions = PackedVector3Array([
		rig.get_bone_pose_position(gait.hips),
		rig.get_bone_pose_position(gait.spine),
		rig.get_bone_pose_position(gait.chest),
	])


func reset() -> void:
	active = false
	recovery = 0.0
	hand_load.fill(0.0)


func move(delta: float, actor: CharacterBody3D, input: Vector3) -> Outcome:
	if phase < .16 and input.dot(plan.heading) < -.63:
		finish_pose()
		return Outcome.ABORTED
	age = minf(plan.duration, age + delta)
	var origin := actor.global_position
	var collision := actor.move_and_collide(plan.position_at(phase) - origin, false, .001)
	actor.velocity = (actor.global_position - origin) / delta
	if collision != null:
		actor.velocity = actor.velocity.slide(collision.get_normal())
		finish_pose()
		return Outcome.ABORTED
	return Outcome.LANDED if phase >= 1.0 else Outcome.CROSSING


func finish_pose() -> void:
	capture()
	active = false
	recovery = LAND_BLEND
	hand_load.fill(0.0)


func blend_landing(delta: float) -> void:
	if recovery <= 0.0:
		return
	recovery = maxf(0.0, recovery - delta)
	var weight := smoothstep(0.0, LAND_BLEND, recovery)
	for bone in rig.get_bone_count():
		var current := rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, current.slerp(initial_rotations[bone], weight))
	var position_bones := [gait.hips, gait.spine, gait.chest]
	for index in position_bones.size():
		var bone: int = position_bones[index]
		rig.set_bone_pose_position(bone, rig.get_bone_pose_position(bone).lerp(initial_positions[index], weight))


func pose(delta: float) -> void:
	var t := phase
	var low := plan.style == Plan.Style.LOW_STEP
	var running := plan.style == Plan.Style.RUNNING
	var two := plan.style == Plan.Style.TWO_HANDS
	var bracing := not low and (two or plan.support_hand >= 0)
	var takeover := smoothstep(0.0, .21, t)
	var tuck := smoothstep(.08, plan.raise_until + .08, t) * (1.0 - smoothstep(.71, .98, t))
	var lean := smoothstep(.045, .26, t) * (1.0 - smoothstep(.64, .96, t))
	var settle := smoothstep(.79, .93, t) * (1.0 - smoothstep(.96, 1.0, t))
	var hand_side := 1.0 if plan.support_hand == 0 else -1.0
	var roll := -.22 * hand_side * lean if bracing and not two else 0.0

	gait.repose.update(delta)
	for bone in rig.get_bone_count():
		rig.set_bone_pose_rotation(bone, initial_rotations[bone].slerp(gait.repose.rotations[bone], takeover))
	var hip := gait.rest[gait.hips]
	var world_hip := lerpf(plan.start.y + hip.y, plan.top + (.57 if not bracing else .335), smoothstep(.035, .50, t))
	world_hip = lerpf(world_hip, plan.landing.y + hip.y - (.070 if running else .043),
			smoothstep(.68, 1.0, t))
	var root_y := rig.global_position.y
	hip.y = clampf(world_hip - root_y - .042 * settle, .20 if bracing else .32, .93)
	hip.x += (.044 * hand_side * lean if bracing and not two else .034 * tuck * feet.feet[plan.lead].lane)
	hip.z += (-.026 if bracing else .047) * lean
	rig.set_bone_pose_position(gait.hips, initial_positions[0].lerp(hip, takeover))
	rig.set_bone_pose_position(gait.spine, initial_positions[1].lerp(gait.rest[gait.spine], takeover))
	rig.set_bone_pose_position(gait.chest, initial_positions[2].lerp(gait.rest[gait.chest], takeover))

	var pitch := (1.25 if two else (1.16 if bracing else .32)) * lean
	gait.rotate_spine(gait.hips, .22 * pitch, -.12 * roll, .26 * roll)
	gait.rotate_spine(gait.spine, .49 * pitch, -.32 * roll, .43 * roll)
	gait.rotate_spine(gait.chest, .35 * pitch, -.38 * roll, .31 * roll)
	gait.rotate_spine(gait.head, -.51 * pitch, .25 * roll, -.55 * roll)
	if bracing:
		adjust_for_grips(t)
	for index in 2:
		solve_sole(index, t, tuck, takeover)
		solve_arm(index, t, lean)


func adjust_for_grips(t: float) -> void:
	var adjust := Vector3.ZERO
	var used := 0
	for index in 2:
		var weight := grip_weight(index, t)
		if weight <= .08:
			continue
		var arm := hands.arms[index]
		var shoulder := rig.get_bone_global_pose(arm.upper).origin
		var reach := rig.to_local(wrist_anchors[index]) - shoulder
		var length := reach.length()
		var comfortable := arm.upper_length + arm.forearm_length - .034
		if length > comfortable:
			adjust += reach.normalized() * (length - comfortable) * weight
		used += 1
	if used > 0:
		var parent := rig.get_bone_global_pose(rig.get_bone_parent(gait.hips)).basis
		var safe := (adjust / used).limit_length(.23)
		var hip := rig.get_bone_global_pose(gait.hips).origin
		var world_hip := rig.to_global(hip)
		var along := (world_hip - plan.front).dot(plan.heading)
		if along > -.025 and along < plan.depth + .055:
			safe.y = maxf(safe.y, minf(0.0, plan.top + .17 - world_hip.y))
		var correction := parent.inverse() * safe
		rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + correction)


func grip_weight(index: int, t: float) -> float:
	if not wrist_anchors[index].is_finite():
		return 0.0
	if plan.style != Plan.Style.TWO_HANDS and index != plan.support_hand:
		return 0.0
	var ahead := (rig.global_position - plan.palm_points[index]).dot(plan.heading)
	var press := smoothstep(.10, .28, t) * (1.0 - smoothstep(.63, .83, t))
	return press * (1.0 - smoothstep(.11, .35, ahead))


func solve_arm(index: int, t: float, lean: float) -> void:
	var arm := hands.arms[index]
	var hold := grip_weight(index, t)
	if hold > .001:
		var shoulder := rig.get_bone_global_pose(arm.upper).origin
		var reach := rig.to_local(wrist_anchors[index]).distance_to(shoulder)
		var limit := arm.upper_length + arm.forearm_length - .012
		hold *= 1.0 - smoothstep(limit, limit + .080, reach)
	hand_load[index] = hold
	if hold <= .001:
		# Braço livre acompanha a perna contrária, sem alterar o clipe de marcha.
		var sign := 1.0 if index == plan.lead else -1.0
		var upper_parent := rig.get_bone_global_pose(rig.get_bone_parent(arm.upper)).basis.orthonormalized().inverse()
		var q := Quaternion(upper_parent * Vector3.RIGHT, sign * .36 * lean) 				* Quaternion(upper_parent * Vector3.BACK, arm.side * .18 * lean)
		rig.set_bone_pose_rotation(arm.upper, (q * rig.get_bone_pose_rotation(arm.upper)).normalized())
		return

	var normal := (rig.global_basis.inverse() * plan.palm_normals[index]).normalized()
	var ahead := (rig.global_basis.inverse() * plan.heading).slide(normal).normalized()
	var thumb := ahead.cross(normal).normalized() * arm.side
	arm.orientation = hands.palm_basis(ahead, thumb) * arm.palm_frame.inverse()
	arm.normal = normal
	var transfer := smoothstep(.075, .240, t)
	var target := initial_wrists[index].lerp(wrist_anchors[index], transfer)
	target += plan.palm_normals[index] * (.095 * sin(PI * transfer))
	hands.solve(arm, rig.to_local(target), smoothstep(0.0, .89, hold), false)
	for digit in arm.digits:
		var straight := rig.get_bone_rest(digit).basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(digit, rig.get_bone_pose_rotation(digit).slerp(straight, hold))


func solve_sole(index: int, t: float, tuck: float, takeover: float) -> void:
	var foot := feet.feet[index]
	var start := initial_boots[index]
	var finish := landing_boots[index]
	var leading := index == plan.lead
	var delay := 0.0 if leading else .102
	var lift := smoothstep(.092 + delay, plan.raise_until + .014 + delay * .46, t)
	var sweep := smoothstep(plan.raise_until - .065 + delay * .60, .79 + delay, t)
	var plant := smoothstep(.73 + delay, .989 + delay * .10, t)
	var orientation := start.basis.orthonormalized().slerp(finish.basis, smoothstep(.12 + delay, .81, t))
	var target := start.origin.lerp(finish.origin, sweep)
	var ankle_height := finish.origin.y - plan.boot_points[index].y
	var clearance := (.071 if plan.style == Plan.Style.LOW_STEP else .112) + .043 * tuck
	target.y = lerpf(start.origin.y, plan.top + ankle_height + clearance, lift)
	target.y = lerpf(target.y, finish.origin.y, plant)
	if leading and plan.top_step.is_finite():
		var step := boot_on(index, plan.top_step, plan.top_step_normal)
		var toward_step := smoothstep(plan.raise_until - .045, .54, t)
		var away := smoothstep(.60, .85, t)
		var loaded := smoothstep(.44, .54, t) * (1.0 - smoothstep(.59, .72, t))
		target = start.origin.lerp(step.origin, toward_step).lerp(finish.origin, away)
		target.y = lerpf(start.origin.y, plan.top + ankle_height + clearance, lift)
		target.y = lerpf(target.y, step.origin.y, loaded)
		target.y = lerpf(target.y, finish.origin.y, plant)
		orientation = orientation.slerp(step.basis, loaded)
	if not leading and plan.support_hand >= 0:
		target += plan.across * foot.lane * (.057 * tuck)
	# Garante espaço sob a sola durante a passagem das duas extremidades.
	var offset := (target - plan.front).dot(plan.heading)
	var stepping := leading and plan.top_step.is_finite() and t >= .44 and t <= .72
	if offset > -.087 and offset < plan.depth + .135 and not stepping:
		target.y = maxf(target.y, plan.top + ankle_height + .035)
	var animated := rig.get_bone_global_pose(foot.ankle)
	var inverse := rig.global_transform.affine_inverse()
	var weight := smoothstep(0.0, .11, t)
	var rest_toe := rig.get_bone_rest(foot.toe).basis.get_rotation_quaternion()
	rig.set_bone_pose_rotation(foot.toe, rig.get_bone_pose_rotation(foot.toe).slerp(rest_toe, takeover))
	var aim := inverse * target
	var toe_axis := (inverse.basis * plan.heading).normalized()
	var knee := toe_axis + Vector3.RIGHT * (foot.lane * .090)
	feet.solve(foot, animated.origin.lerp(aim, weight),
			animated.basis.orthonormalized().slerp((inverse.basis * orientation).orthonormalized(), weight),
			0.0, 0.0, Vector3.ZERO, 0.0, knee)


func boot_on(index: int, point: Vector3, normal: Vector3) -> Transform3D:
	var foot := feet.feet[index]
	var ahead := plan.heading.slide(normal).normalized()
	var facing := Basis(normal.cross(ahead).normalized(), normal, ahead)
	var basis := (facing * rig.get_bone_global_rest(foot.ankle).basis).orthonormalized()
	var heel := (basis * foot.heel_local).dot(normal)
	var tip := (basis * (rig.get_bone_rest(foot.toe) * foot.tip_local)).dot(normal)
	return Transform3D(basis, point + normal * (maxf(-heel, -tip) + .008))
