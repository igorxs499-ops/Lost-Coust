extends RefCounted
## Camada de movimento exclusiva da transposição em terra.

const Plan := preload("res://scripts/PlanoTransposicaoArthur.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Hands := preload("res://scripts/ApoioDasMaosArthur.gd")
const LAND_BLEND := .22
const MEDIUM_LAND_BLEND := .30

enum Outcome { CROSSING, LANDED, ABORTED }

var plan := Plan.new()
var active := false
var age := 0.0
var recovery := 0.0
var recovery_duration := LAND_BLEND
var grip_shift := Vector3.ZERO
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
var initial_toes := PackedVector3Array()
var push_toe := Vector3.ZERO
var push_normal := Vector3.UP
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
	initial_boots.clear()
	initial_toes.clear()
	for foot in feet.feet:
		initial_boots.append(world * rig.get_bone_global_pose(foot.ankle))
		initial_toes.append(world * (rig.get_bone_global_pose(foot.toe) * foot.tip_local))
	var front := 0 if (initial_boots[0].origin - initial_boots[1].origin).dot(direction) >= 0.0 else 1
	var lead := front
	if speed >= 2.55:
		# Uma passada em voo ainda precisa de um contato de impulsão.
		# Escolhe o pé que já está no chão ou aquele que desce à frente.
		var planted := initial_toes[front].y - initial_toes[1 - front].y > .078
		lead = front if planted else 1 - front
	if not plan.build(actor, ocean, direction, speed, stamina, lead, body_radius, standing_height):
		return false
	push_toe = initial_toes[1 - plan.lead]
	push_normal = Vector3.UP
	if plan.style == Plan.Style.RUNNING:
		var takeoff := plan.takeoff_surface(actor, ocean, push_toe)
		if takeoff.is_empty():
			return false
		push_toe = takeoff.position
		push_normal = takeoff.normal
	landing_boots.clear()
	wrist_anchors.clear()
	for index in 2:
		landing_boots.append(boot_on(index, plan.boot_points[index], plan.boot_normals[index]))
		var normal := plan.palm_normals[index]
		var along := plan.heading.slide(normal).normalized()
		var contact := plan.palm_points[index]
		wrist_anchors.append(contact - along * .054 + normal * .034 if contact.is_finite() else Vector3.INF)
	capture()
	hand_load.fill(0.0)
	grip_shift = Vector3.ZERO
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


func move(delta: float, actor: CharacterBody3D, input: Vector3, ocean: Ocean) -> Outcome:
	if phase < .16 and input.dot(plan.heading) < -.63:
		finish_pose()
		return Outcome.ABORTED
	var upcoming := minf(plan.duration, age + delta)
	var next_phase := upcoming / plan.duration
	if plan.medium and ((phase < plan.lower_from and next_phase >= plan.lower_from)
			or (age < plan.duration and upcoming >= plan.duration)):
		if not plan.landing_still_supported(actor, ocean):
			finish_pose()
			return Outcome.ABORTED
	age = upcoming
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
	recovery_duration = MEDIUM_LAND_BLEND if plan.medium else LAND_BLEND
	recovery = recovery_duration
	hand_load.fill(0.0)


func blend_landing(delta: float) -> void:
	if recovery <= 0.0:
		return
	recovery = maxf(0.0, recovery - delta)
	var weight := smoothstep(0.0, recovery_duration, recovery)
	for bone in rig.get_bone_count():
		var current := rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, current.slerp(initial_rotations[bone], weight))
	var position_bones := [gait.hips, gait.spine, gait.chest]
	for index in position_bones.size():
		var bone: int = position_bones[index]
		rig.set_bone_pose_position(bone, rig.get_bone_pose_position(bone).lerp(initial_positions[index], weight))


# Inclinação à frente, rotação para o lado livre e inclinação lateral, em graus.
# Impulsão, transferência sobre o obstáculo e recepção têm poses distintas.
const BODY_PHASES := [0.0, .16, .33, .50, .65, .81, 1.0]
const BODIES := [
	[Vector3.ZERO, Vector3(13, -5, 2), Vector3(20, 6, 4), Vector3(12, 9, 6),
		Vector3(8, -7, -3), Vector3(13, -5, -2), Vector3.ZERO],
	[Vector3.ZERO, Vector3(21, -5, -2), Vector3(48, 10, 12), Vector3(49, 19, 14),
		Vector3(33, 16, 8), Vector3(18, 6, 3), Vector3(12, 0, 0)],
	[Vector3.ZERO, Vector3(22, 0, 0), Vector3(61, 0, 0), Vector3(55, 0, 0),
		Vector3(31, 7, 3), Vector3(19, 3, 2), Vector3(4, 0, 0)],
	[Vector3.ZERO, Vector3(29, -8, -5), Vector3(61, 16, 26), Vector3(58, 24, 32),
		Vector3(24, 25, 19), Vector3(21, 6, 5), Vector3(13, 0, 0)],
]
const RUN_WITHOUT_HAND := [
	Vector3(13, 0, 0), Vector3(20, -4, 0), Vector3(26, 7, 3), Vector3(19, 9, 6),
	Vector3(13, -5, -2), Vector3(18, -3, -2), Vector3(13, 0, 0),
]
const HIP_CLEARANCE := [.70, .37, .36, .35]


func body_at(t: float) -> Vector3:
	var free_run := plan.style == Plan.Style.RUNNING and plan.support_hand < 0
	var keys: Array = RUN_WITHOUT_HAND if free_run else BODIES[plan.style]
	for index in range(1, BODY_PHASES.size()):
		if t <= BODY_PHASES[index]:
			var a: Vector3 = keys[index - 1]
			var b: Vector3 = keys[index]
			var before: Vector3 = keys[maxi(0, index - 2)]
			var after: Vector3 = keys[mini(keys.size() - 1, index + 1)]
			return a.cubic_interpolate(b, before, after, inverse_lerp(BODY_PHASES[index - 1], BODY_PHASES[index], t))
	return keys.back()


func pose(delta: float) -> void:
	var t := phase
	var running := plan.style == Plan.Style.RUNNING
	var supported_step := plan.top_step.is_finite()
	var takeover := smoothstep(0.0, .20 if not running else .16, t)
	var side := feet.feet[plan.lead].lane
	var off_hand := -hands.arms[plan.support_hand].side if plan.support_hand >= 0 else side
	var body := body_at(t) * (PI / 180.0)
	body.y *= off_hand
	body.z *= off_hand
	var transfer := smoothstep(.13, .46, t) * (1.0 - smoothstep(.60, .92, t))
	var gather := pulse(.0, .125, .275, t)
	var impact := pulse(.84, .968, 1.10, t)
	if plan.medium:
		# A perna da frente recebe a carga, e o tronco continua a descer após o contato.
		impact = smoothstep(.855 if running else .89, .99, t)

	gait.repose.update(delta)
	for bone in rig.get_bone_count():
		rig.set_bone_pose_rotation(bone, initial_rotations[bone].slerp(gait.repose.rotations[bone], takeover))
	var hip := gait.rest[gait.hips]
	var origin_height := plan.start.y + initial_positions[0].y
	var final_height := plan.landing.y + hip.y - (.076 if running else .080)
	var clearance: float = .68 if running and plan.support_hand < 0 else HIP_CLEARANCE[plan.style]
	var on_top := plan.top + clearance
	var height := lerpf(origin_height, on_top, smoothstep(.15 if not running else .085, .49, t))
	height = lerpf(height, final_height, smoothstep(.63, 1.0, t))
	if plan.support_hand >= 0 and not plan.medium:
		height += .079 * pulse(.49, .64, .84, t)
	elif plan.medium:
		height += .038 * pulse(.48, .63, .84, t)
	hip.y = clampf(height - rig.global_position.y - gather * (.055 if running else .102)
			- impact * (.052 if running else .085), .22, .96)
	# No passo, o peso muda do pé de impulso para o apoio do caixote.
	# Com uma mão, o quadril desloca no sentido das pernas e o ombro pressiona o apoio.
	var lateral := transfer * (.145 if running and plan.support_hand >= 0 else .080)
	hip.x += off_hand * lateral - side * gather * .034
	if supported_step:
		hip.x += side * .045 * pulse(.32, .54, .79, t)
	hip.z += transfer * (.013 if plan.style == Plan.Style.TWO_HANDS else .046) + impact * .039
	if plan.medium:
		var receiver := feet.feet[plan.landing_lead].lane
		hip.x += receiver * .047 * impact
		hip.z += .025 * impact
	rig.set_bone_pose_position(gait.hips, initial_positions[0].lerp(hip, takeover))
	rig.set_bone_pose_position(gait.spine, initial_positions[1].lerp(gait.rest[gait.spine], takeover))
	rig.set_bone_pose_position(gait.chest, initial_positions[2].lerp(gait.rest[gait.chest], takeover))

	gait.rotate_spine(gait.hips, body.x * .36, body.y * .57, body.z * .49)
	gait.rotate_spine(gait.spine, body.x * .40, body.y * .25, body.z * .33)
	gait.rotate_spine(gait.chest, body.x * .24, -body.y * .33, body.z * .15)
	gait.rotate_spine(gait.head, -body.x * .59, -body.y * .32, -body.z * .73)
	adjust_for_grips(t, delta)
	for index in 2:
		solve_sole(index, t, takeover, off_hand)
		solve_arm(index, t, body.x)


static func pulse(start: float, peak: float, end: float, t: float) -> float:
	return smoothstep(start, peak, t) * (1.0 - smoothstep(peak, end, t))


func adjust_for_grips(t: float, delta: float) -> void:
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
	var safe := Vector3.ZERO
	if used > 0:
		safe = (adjust / used).limit_length(.23)
		var hip := rig.get_bone_global_pose(gait.hips).origin
		var world_hip := rig.to_global(hip)
		var along := (world_hip - plan.front).dot(plan.heading)
		if along > -.025 and along < plan.depth + .055:
			safe.y = maxf(safe.y, minf(0.0, plan.top + .17 - world_hip.y))
	if plan.medium:
		# A mão perde a carga progressivamente, inclusive quando sai do alcance.
		var speed := 3.3 if safe.length_squared() > grip_shift.length_squared() else .92
		grip_shift = grip_shift.move_toward(safe, speed * delta)
		safe = grip_shift
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(gait.hips)).basis
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + parent.inverse() * safe)


func grip_weight(index: int, t: float) -> float:
	if not wrist_anchors[index].is_finite():
		return 0.0
	if plan.style != Plan.Style.TWO_HANDS and index != plan.support_hand:
		return 0.0
	var run := plan.style == Plan.Style.RUNNING
	var plant := .285 if run else (.345 if plan.style == Plan.Style.TWO_HANDS else .32)
	var ahead := (rig.global_position - plan.palm_points[index]).dot(plan.heading)
	var press := smoothstep(.105 if run else .13, plant, t) * (1.0 - smoothstep(.57, .75, t))
	return press * (1.0 - smoothstep(.12, .36, ahead))


func solve_arm(index: int, t: float, pitch: float) -> void:
	var arm := hands.arms[index]
	var leading := index == plan.lead
	var drive := pulse(.04, .28 if leading else .37, .70, t)
	var counter := pulse(.46, .68, .95, t)
	var landing := pulse(.70, .88, 1.08, t)
	var sign := -1.0 if leading else 1.0
	var swing := sign * (.47 * drive - .48 * counter) - .14 * landing
	var spread := .13 * drive + (.36 if plan.support_hand >= 0 else .20) * landing
	if plan.medium:
		var release := pulse(.49, .69, .90, t)
		swing += (.32 if index == plan.support_hand else -.17) * release
		spread += (.19 if index == plan.support_hand else .11) * release
	rotate_arm(arm.upper, swing - .21 * pitch, arm.side * spread)
	rotate_arm(arm.forearm, -.36 * drive - .20 * counter, 0.0)

	var hold := grip_weight(index, t)
	if hold <= .001:
		hand_load[index] = 0.0
		return

	var shoulder := rig.get_bone_global_pose(arm.upper).origin
	var reach := rig.to_local(wrist_anchors[index]).distance_to(shoulder)
	var limit := arm.upper_length + arm.forearm_length - .010
	hold *= 1.0 - smoothstep(limit, limit + .080, reach)
	hand_load[index] = hold
	var normal := (rig.global_basis.inverse() * plan.palm_normals[index]).normalized()
	var ahead := (rig.global_basis.inverse() * plan.heading).slide(normal).normalized()
	var thumb := ahead.cross(normal).normalized() * arm.side
	arm.orientation = hands.palm_basis(ahead, thumb) * arm.palm_frame.inverse()
	arm.normal = normal
	var target := wrist_anchors[index] + plan.palm_normals[index] * (.08 * (1.0 - hold))
	hands.solve(arm, rig.to_local(target), smoothstep(0.0, .88, hold), false)
	for digit in arm.digits:
		var straight := rig.get_bone_rest(digit).basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(digit, rig.get_bone_pose_rotation(digit).slerp(straight, hold))


func rotate_arm(bone: int, swing: float, spread: float) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis.orthonormalized().inverse()
	var rotation := Quaternion(parent * Vector3.RIGHT, swing) * Quaternion(parent * Vector3.BACK, spread)
	rig.set_bone_pose_rotation(bone, (rotation * rig.get_bone_pose_rotation(bone)).normalized())


func solve_sole(index: int, t: float, takeover: float, off_hand: float) -> void:
	var foot := feet.feet[index]
	var start := initial_boots[index]
	var finish := landing_boots[index]
	var leading := index == plan.lead
	var receiving := index == plan.landing_lead
	var low := plan.style == Plan.Style.LOW_STEP
	var run := plan.style == Plan.Style.RUNNING
	var two := plan.style == Plan.Style.TWO_HANDS
	var on_top := leading and plan.top_step.is_finite()
	var lift_off := (.045 if low else (.085 if run else .15)) if leading else (.29 if low else (.184 if run else .26))
	var top_phase := .45 if low else .50
	var come_off := .60 if low else .603
	var cross_start := (.088 if receiving else .23) if run else (.29 if leading else (.42 if low else .39))
	var clear_phase := (.655 if run else .75) if receiving else (.75 if run else .84)
	var contact := (.875 if run else .92) if receiving else .985
	var lift := smoothstep(lift_off, cross_start + .095, t)
	var reach := smoothstep(cross_start, clear_phase, t)
	var down := smoothstep(clear_phase - .03, contact, t)
	var ankle_height := (finish.origin - plan.boot_points[index]).dot(plan.boot_normals[index])
	var toe_rel := rig.get_bone_rest(foot.toe) * foot.tip_local
	var rolling := smoothstep(lift_off - (.080 if run else .14), lift_off, t)
	var raised_toe := smoothstep(lift_off, lift_off + .11, t) * (1.0 - smoothstep(clear_phase - .10, contact, t))
	var pitch := -.30 * raised_toe + .24 * pulse(clear_phase, contact - .030, contact + .04, t)
	var start_basis := start.basis.orthonormalized()
	var orientation := start_basis.slerp(finish.basis, lift)
	orientation = Basis(plan.across, pitch) * orientation
	var target := start.origin.lerp(finish.origin, reach)
	var space_above := .085 if on_top else (.14 if two else .12)
	target.y = lerpf(start.origin.y, plan.top + ankle_height + space_above, lift)
	target.y = lerpf(target.y, finish.origin.y, down)
	if not leading:
		var set_down := smoothstep(0.0, .088, t) if run else 1.0
		var surface_basis := boot_on(index, push_toe, push_normal).basis if run else start_basis
		var pushing := Basis(plan.across, .59 * rolling) * start_basis.slerp(surface_basis, set_down)
		var pivot := initial_toes[index].lerp(push_toe, set_down)
		var push_ankle := pivot - pushing * toe_rel
		target = push_ankle.lerp(target, lift)
		orientation = pushing.slerp(orientation, lift).orthonormalized()

	if on_top:
		var step := boot_on(index, plan.top_step, plan.top_step_normal)
		var step_in := smoothstep(lift_off, top_phase, t)
		var release := smoothstep(come_off, .94, t)
		target = start.origin.lerp(step.origin, step_in).lerp(finish.origin, release)
		target.y += (.12 if low else .115) * sin(PI * step_in)
		target.y += .18 * sin(PI * release)
		orientation = start_basis.slerp(step.basis, step_in).slerp(finish.basis, release)
		orientation = Basis(plan.across, -.27 * sin(PI * step_in) - .20 * sin(PI * release)) * orientation

	var scissor := lift * (1.0 - down)
	if run and plan.support_hand >= 0:
		# As pernas passam juntas pelo lado livre, com a de recepção à frente.
		var sweep_out := (.33 if receiving else .20) * scissor
		var drive := pulse(.11 if receiving else .21, .45 if receiving else .50, .73, t)
		target += plan.across * off_hand * sweep_out
		target += plan.heading * drive * (.26 if receiving else .16)
		if not receiving:
			target.y += .062 * drive
		orientation = Basis(Vector3.UP, off_hand * .33 * scissor) * orientation
	elif two:
		target += plan.across * foot.lane * .030 * scissor
	elif plan.style == Plan.Style.ONE_HAND and not on_top:
		target += plan.across * off_hand * .13 * scissor

	if plan.medium and not on_top:
		var landing_lane := plan.across * foot.lane
		var lane := (target - rig.global_position).dot(landing_lane)
		target += landing_lane * maxf(0.0, .069 - lane)
		# O pé livre se estende ao sair, em vez de manter os dois joelhos recolhidos.
		if receiving:
			var extend := pulse(.56, .73, contact, t)
			target += plan.heading * .047 * extend
			target.y -= .047 * extend

	var supported := on_top and t >= top_phase and t <= come_off
	if not supported:
		target = clear_boot(target, orientation, foot, toe_rel)
	var animated := rig.get_bone_global_pose(foot.ankle)
	var inverse := rig.global_transform.affine_inverse()
	var weight := smoothstep(0.0, .083, t)
	var toe_rest := rig.get_bone_rest(foot.toe).basis.get_rotation_quaternion()
	rig.set_bone_pose_rotation(foot.toe, initial_rotations[foot.toe].slerp(toe_rest, takeover))
	var knee_guide := plan.heading + plan.across * (foot.lane * .09 + off_hand * scissor * (.68 if run else .27))
	var knee_lift := (.22 if two else .06) * scissor
	if plan.support_hand >= 0 and not on_top:
		knee_lift += .72 * pulse(.32, .55, .79, t)
	var knee_hint := (inverse.basis * (knee_guide + Vector3.UP * knee_lift)).normalized()
	feet.solve(foot, animated.origin.lerp(inverse * target, weight),
			animated.basis.orthonormalized().slerp((inverse.basis * orientation).orthonormalized(), weight),
			0.0, 0.0, Vector3.ZERO, 0.0, knee_hint)


func clear_boot(target: Vector3, orientation: Basis, foot: Feet.Foot, toe: Vector3) -> Vector3:
	# Evita raspar a quina com o bico ou o calcanhar durante a rotação da bota.
	for point: Vector3 in [orientation * foot.heel_local, orientation * toe]:
		var along := (target + point - plan.front).dot(plan.heading)
		var lateral := (target + point - plan.front).dot(plan.across)
		if (along >= -.019 and along <= plan.depth + .025
				and lateral >= -plan.left_extent - .025 and lateral <= plan.right_extent + .025):
			target.y = maxf(target.y, plan.top - point.y + .012)
	return target


func boot_on(index: int, point: Vector3, normal: Vector3) -> Transform3D:
	var foot := feet.feet[index]
	var ahead := plan.heading.slide(normal).normalized()
	var facing := Basis(normal.cross(ahead).normalized(), normal, ahead)
	var basis := (facing * rig.get_bone_global_rest(foot.ankle).basis).orthonormalized()
	var heel := (basis * foot.heel_local).dot(normal)
	var tip := (basis * (rig.get_bone_rest(foot.toe) * foot.tip_local)).dot(normal)
	return Transform3D(basis, point + normal * (maxf(-heel, -tip) + .008))
