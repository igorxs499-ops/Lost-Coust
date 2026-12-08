extends RefCounted

const Fall := preload("res://scripts/QuedaArthur.gd")
const AirBody := preload("res://scripts/CorpoEmQuedaArthur.gd")
const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Hands := preload("res://scripts/ApoioDasMaosArthur.gd")
const Curves := preload("res://scripts/CurvasAterrissagemArthur.gd")

enum Mode { NONE, LIGHT, FLEX, HEAVY, HANDS, ROLL, RAGDOLL }
enum Rest { FRONT, BACK }
enum Balance { CENTER, LATERAL, BACKSTEP }

const STAND := 1.77
const DURATIONS := [0.0, 0.0, .63, .95, 1.19, 1.22, 2.78]
const DEPTHS := [0.0, 0.0, .19, .43, .59, .56, .69]
const ROLL_PATH := [
	# Fase, altura da pelve, inclinação da pelve, inclinação da coluna.
	Vector4(0., .90, 0., 0.), Vector4(.11, .69, .26, .26),
	Vector4(.23, .48, 1.19, .79), Vector4(.34, .43, 2.35, 1.10),
	Vector4(.46, .36, 3.68, .73), Vector4(.58, .39, 4.94, .38),
	Vector4(.71, .47, 5.90, .39), Vector4(.84, .69, TAU, .15),
	Vector4(1., .92, TAU, 0.)]
const PRONE_PATH := [
	Vector4(0., .90, .03, 0.), Vector4(.13, .52, .68, .25),
	Vector4(.25, .19, 1.49, .09), Vector4(.39, .20, 1.48, .08),
	Vector4(.52, .33, 1.10, .24), Vector4(.67, .51, .50, .36),
	Vector4(.82, .71, .15, .26), Vector4(1., .92, 0., 0.)]
const SUPINE_PATH := [
	Vector4(0., .90, 0., 0.), Vector4(.14, .49, -.65, .08),
	Vector4(.26, .19, -1.56, .025), Vector4(.40, .21, -1.50, .13),
	Vector4(.54, .26, -.80, .56), Vector4(.68, .46, -.02, .38),
	Vector4(.82, .69, .20, .21), Vector4(1., .92, 0., 0.)]

class Contact:
	var point := Vector3.ZERO
	var normal := Vector3.UP
	var body: WeakRef
	var local_point := Vector3.ZERO
	var local_normal := Vector3.UP

	func _init(hit: Dictionary) -> void:
		point = hit.position
		normal = hit.normal
		if hit.collider is Node3D:
			var node: Node3D = hit.collider
			body = weakref(node)
			local_point = node.to_local(point)
			local_normal = node.global_basis.inverse() * normal

	func update() -> bool:
		if body == null:
			return true
		var node := body.get_ref() as Node3D
		if node == null:
			return false
		point = node.to_global(local_point)
		normal = (node.global_basis * local_normal).normalized()
		return true

var mode := Mode.NONE
var rest := Rest.FRONT
var balance := Balance.CENTER
var active := false
var phase := 0.0
var duration := 1.0
var impairment := 0.0
var impaired_for := 0.0
var normal := Vector3.UP
var forward := Vector3.BACK
var across := Vector3.RIGHT
var drift := Vector3.ZERO
var side := 1.0
var roll_heading := Vector3.BACK
var forward_load := 0.0
var side_load := 0.0
var compression := 0.0
var tight := 1.0
var blocked := false
var critical := false
var previous_hip := Vector3.ZERO
var previous_rotations: Array[Quaternion] = []
var boot_from: Array[Transform3D] = []
var soles: Array[Contact] = [null, null]
var roll_exit_soles: Array[bool] = [false, false]
var palms: Array[Contact] = [null, null]
var palm_load := PackedFloat32Array([0.0, 0.0])
var feet_load := PackedFloat32Array([0.0, 0.0])
var motion_curve: Array
var body_sample := PackedFloat32Array([0., 0., 0., 0., 0.])
var probe := PhysicsRayQueryParameters3D.new()
var shape_probe := PhysicsShapeQueryParameters3D.new()
var clearance_shape := CapsuleShape3D.new()
var corridor_shape := SphereShape3D.new()
var gait: Gait
var feet: Feet
var hands: Hands
var rig: Skeleton3D
var air: AirBody
var head_height := STAND


func _init(controller: Gait, foot_solver: Feet, hand_solver: Hands, fall_body: AirBody, actor: CharacterBody3D) -> void:
	gait = controller
	feet = foot_solver
	hands = hand_solver
	rig = gait.skeleton
	air = fall_body
	probe.collision_mask = actor.collision_mask
	probe.exclude = [actor.get_rid()]
	shape_probe.collision_mask = actor.collision_mask
	shape_probe.exclude = probe.exclude
	clearance_shape.radius = .230
	corridor_shape.radius = .18


func classify(fall: Fall, energy: float, health: float, facing: Vector3, airborne_weight: float) -> Mode:
	var quality := lerpf(1.16, 1.0, clampf(energy, 0.0, 1.0))
	quality *= lerpf(1.10, 1.0, smoothstep(15.0, 86.0, health))
	var firmness := [1.0, .92, 1.055, .98, 1.0]
	var force := fall.floor_speed * quality * float(firmness[fall.floor_surface])
	var tangential := fall.floor_travel.length()
	# O salto capturado continua responsável por impulsão e pouso normais.
	if fall.cause == Fall.Cause.JUMP and fall.height < .85 and force < 4.6:
		return Mode.LIGHT
	if force < 2.75:
		return Mode.LIGHT
	if health <= 0.0 or force >= 10.55 or fall.last_damage >= 47.0 or (force > 9.3 and airborne_weight > .65):
		return Mode.RAGDOLL
	var forward_share := fall.floor_travel.normalized().dot(facing)
	if force >= 6.25 and force <= 10.35 and tangential >= maxf(2.65, fall.floor_speed * .33) and (
			forward_share >= .69 and fall.floor_normal.y > .936 and energy > .27 and health > 19.0):
		return Mode.ROLL
	if force >= 7.15 and forward_share > -.45:
		return Mode.HANDS
	if force >= 5.35:
		return Mode.HEAVY
	return Mode.FLEX


func begin(actor: CharacterBody3D, fall: Fall, facing: Vector3, energy: float, health: float) -> bool:
	if not fall.floor_hit or fall.water_contact:
		return false
	normal = fall.floor_normal
	forward = facing.slide(normal).normalized()
	across = normal.cross(forward).normalized()
	mode = classify(fall, energy, health, forward, air.physics_weight)
	if mode == Mode.LIGHT:
		return false
	forward_load = fall.floor_travel.dot(forward)
	side_load = fall.floor_travel.dot(across)
	side = signf(side_load) if absf(side_load) > .22 else (1.0 if gait.step_phase < .5 else -1.0)
	balance = Balance.CENTER
	if mode == Mode.FLEX or mode == Mode.HEAVY:
		if absf(side_load) >= 1.48 and absf(side_load) > absf(forward_load) * .80:
			balance = Balance.LATERAL
		elif forward_load < -1.42:
			balance = Balance.BACKSTEP
	rest = Rest.BACK if forward_load < -1.0 or fall.hit_normal.dot(forward) > .38 else Rest.FRONT
	var clearance := actor.get_world_3d().direct_space_state
	if mode == Mode.ROLL:
		var travel_direction := fall.floor_travel.slide(Vector3.UP).normalized()
		var distance := clampf(fall.floor_travel.length() * .35, 1.05, 1.77)
		if not corridor(clearance, actor.global_position, travel_direction, distance):
			mode = Mode.HANDS
		else:
			roll_heading = fall.floor_travel.slide(normal).normalized()
	motion_curve = Curves.SOFT if mode == Mode.FLEX else Curves.VERTICAL
	if balance == Balance.LATERAL:
		motion_curve = Curves.LATERAL
	elif balance == Balance.BACKSTEP:
		motion_curve = Curves.BACKSTEP
	elif mode == Mode.HANDS:
		motion_curve = Curves.BRACE
	drift = fall.floor_travel.slide(Vector3.UP).limit_length(6.4)
	active = true
	phase = 0.0
	duration = float(DURATIONS[mode]) * lerpf(1.22, 1.0, clampf(energy, 0.0, 1.0))
	if balance != Balance.CENTER:
		duration += .10
	critical = health <= 0.0
	compression = float(DEPTHS[mode]) * lerpf(.92, 1.05, smoothstep(2.75, 10.5, fall.floor_speed))
	tight = 1.0
	if mode == Mode.RAGDOLL:
		var fall_direction := forward if rest == Rest.FRONT else -forward
		tight = 1.0 if corridor(clearance, actor.global_position, fall_direction, .69) else .40
	blocked = false
	head_height = STAND
	previous_hip = rig.get_bone_pose_position(gait.hips)
	previous_rotations.resize(rig.get_bone_count())
	for bone in rig.get_bone_count():
		previous_rotations[bone] = rig.get_bone_pose_rotation(bone)
	boot_from.clear()
	for foot in feet.feet:
		boot_from.append(rig.global_transform * rig.get_bone_global_pose(foot.ankle))
	soles.fill(null)
	roll_exit_soles.fill(false)
	palms.fill(null)
	palm_load.fill(0.0)
	feet_load.fill(0.0)
	feet.reset()
	return true


func clear() -> void:
	active = false
	mode = Mode.NONE
	balance = Balance.CENTER
	impaired_for = 0.0
	impairment = 0.0
	drift = Vector3.ZERO
	head_height = STAND


func mobility(delta: float) -> float:
	impaired_for = maxf(0.0, impaired_for - delta)
	return 1.0 - impairment * smoothstep(0.0, 2.4, impaired_for)


func finish() -> void:
	active = false
	if mode == Mode.RAGDOLL or mode == Mode.ROLL or mode == Mode.HANDS:
		impaired_for = 3.2 if mode == Mode.RAGDOLL else 1.7
		impairment = .46 if mode == Mode.RAGDOLL else .23
	air.reset()


func step(delta: float, actor: CharacterBody3D, intent: Vector3, pace: float, gravity: float) -> void:
	var space := actor.get_world_3d().direct_space_state
	var next := minf(1.0, phase + delta / duration)
	var target := capsule_height(next)
	blocked = target > head_height + .001 and not fits(space, actor.global_position, target)
	if not blocked:
		phase = next
		head_height = target
	else:
		# Encolher ligeiramente para se mover sob a obstrução sem raspar a cápsula.
		head_height = move_toward(head_height, minf(head_height, .98), delta * .58)
	var rate := 11.5 if mode == Mode.RAGDOLL else 13.0
	if mode == Mode.ROLL:
		rate = 3.1 - 1.8 * window(.08, .22, .57, .75, phase)
		rate += 2.8 * smoothstep(.72, .97, phase)
	drift *= exp(-rate * delta)
	var release_start := .57 if mode == Mode.FLEX else (.81 if mode >= Mode.ROLL else .70)
	var release := smoothstep(release_start, 1.0, phase)
	var desired := intent.slide(normal).slide(Vector3.UP) * pace * release * (.54 if mode >= Mode.HANDS else .82)
	if critical:
		desired = Vector3.ZERO
	elif blocked:
		desired = intent.slide(Vector3.UP) * .62
	var horizontal := drift + desired
	actor.velocity.x = horizontal.x
	actor.velocity.z = horizontal.z
	actor.velocity.y = -.74 if actor.is_on_floor() else actor.velocity.y - gravity * delta
	if mode == Mode.RAGDOLL and tight > .40 and phase < .46:
		var heading := forward if rest == Rest.FRONT else -forward
		if not corridor(space, actor.global_position, heading, .67):
			tight = move_toward(tight, .40, delta * 3.0)


func capsule_height(at: float) -> float:
	var shape := body_path(at)
	var compact := 1.0 - smoothstep(.04, .96, at)
	return clampf(shape.x + lerpf(.85, .48, compact), .63, STAND)


func fits(space: PhysicsDirectSpaceState3D, at: Vector3, height: float) -> bool:
	clearance_shape.height = maxf(.46, height - .024)
	shape_probe.shape = clearance_shape
	shape_probe.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * (height * .5 + .040))
	shape_probe.motion = Vector3.ZERO
	return space.intersect_shape(shape_probe, 1).is_empty()


func corridor(space: PhysicsDirectSpaceState3D, at: Vector3, heading: Vector3, length: float) -> bool:
	var start := at + Vector3.UP * .38
	var end := start + heading * length
	for ratio: float in [.50, 1.0]:
		var support := probe_ground(space, at.lerp(end - Vector3.UP * .38, ratio), .22, .31)
		if support.is_empty() or (support.normal as Vector3).dot(normal) < .91:
			return false
	shape_probe.shape = corridor_shape
	shape_probe.transform = Transform3D(Basis.IDENTITY, start)
	shape_probe.motion = end - start
	var sweep := space.cast_motion(shape_probe)
	return sweep.size() == 2 and sweep[0] >= .998


func probe_ground(space: PhysicsDirectSpaceState3D, at: Vector3, above: float, below: float) -> Dictionary:
	probe.from = at + Vector3.UP * above
	probe.to = at - Vector3.UP * below
	return space.intersect_ray(probe)


func body_path(at: float) -> Vector3:
	if mode == Mode.RAGDOLL:
		return interpolate_path(PRONE_PATH if rest == Rest.FRONT else SUPINE_PATH, minf(at, .37) if critical else at)
	if mode == Mode.ROLL:
		return roll_path(at)
	if motion_curve.is_empty():
		return Vector3(.92, 0.0, 0.0)
	Curves.sample(motion_curve, at, body_sample)
	var pitch := (.28 + 1.09 * compression + clampf(forward_load * .067, -.23, .33))
	if mode == Mode.HANDS:
		pitch += .74
	pitch *= body_sample[Curves.Channel.LEAN]
	var chest_share := body_sample[Curves.Channel.CHEST]
	return Vector3(.92 - compression * body_sample[Curves.Channel.DEPTH],
			pitch * (1.0 - chest_share), pitch * chest_share)


static func interpolate_path(path: Array, at: float) -> Vector3:
	for index in range(1, path.size()):
		var a: Vector4 = path[index - 1]
		var b: Vector4 = path[index]
		if at <= b.x:
			var progress := clampf(inverse_lerp(a.x, b.x, at), 0.0, 1.0)
			# A maior parte das chaves é atravessada com velocidade contínua.
			# O trecho horizontal do ragdoll, por sua vez, tem repouso no chão.
			var t := lerpf(progress, smoothstep(0.0, 1.0, progress), .42)
			return Vector3(a.y, a.z, a.w).lerp(Vector3(b.y, b.z, b.w), t)
	var last: Vector4 = path.back()
	return Vector3(last.y, last.z, last.w)


static func roll_path(at: float) -> Vector3:
	for i in range(1, ROLL_PATH.size()):
		var a: Vector4 = ROLL_PATH[i - 1]
		var b: Vector4 = ROLL_PATH[i]
		if at > b.x:
			continue
		var before: Vector4 = ROLL_PATH[maxi(0, i - 2)]
		var after: Vector4 = ROLL_PATH[mini(i + 1, ROLL_PATH.size() - 1)]
		var t := clampf(inverse_lerp(a.x, b.x, at), 0.0, 1.0)
		var outgoing := (b - before) * ((b.x - a.x) / (b.x - before.x))
		var incoming := (after - a) * ((b.x - a.x) / (after.x - a.x))
		if i == 1:
			outgoing.z = 0.0
		if b.z == TAU:
			incoming.z = 0.0
		if a.z == TAU:
			outgoing.z = 0.0
		var sample := a.lerp(b, smoothstep(0.0, 1.0, t))
		sample += t * (1.0 - t) * ((1.0 - t) * outgoing - t * incoming)
		# O arco da pelve avança uma única volta, mesmo na saída em pé.
		return Vector3(sample.y, clampf(sample.z, a.z, b.z), sample.w)
	return Vector3(.92, TAU, 0.0)


func pose(delta: float, actor: CharacterBody3D, gravity: float) -> void:
	var space := actor.get_world_3d().direct_space_state
	var world := rig.global_transform
	var inverse := world.affine_inverse()
	var rolling := mode == Mode.ROLL
	var control := smoothstep(0.0, .115 if rolling else (.16 if mode == Mode.RAGDOLL else .20), phase)
	var handoff := smoothstep(.84 if rolling else .74, .99, phase) if not critical else 0.0
	var strength := 1.0 - handoff
	var source := body_path(phase)
	var neutral := rig.get_bone_pose_position(gait.hips)
	var low := clampf((.92 - source.x) / .58, 0.0, 1.0)
	var spine_pitch := source.z * tight
	var base_pitch := source.y * tight
	var turn := clampf(side_load * .08, -.29, .29) * low
	var off_back := window(.35, .50, .63, .79, phase) if mode == Mode.RAGDOLL and rest == Rest.BACK else 0.0
	turn -= .20 * side * off_back
	var plane := (inverse.basis * Basis(across, normal, forward)).orthonormalized()
	var pitch_axis := Vector3.RIGHT
	var shoulder_dip := 0.0
	if rolling:
		pitch_axis = (inverse.basis * normal.cross(roll_heading)).normalized()
		shoulder_dip = .40 * side * window(.09, .25, .38, .61, phase)
	var angle := Quaternion(plane.inverse() * pitch_axis if rolling else Vector3.RIGHT, base_pitch)
	if rolling:
		angle = angle * Quaternion(Vector3.BACK, shoulder_dip)
	var frame := plane * Basis(angle)
	var hip_swing := (.06 * low - .15 * off_back) * side + turn * .22
	var directional := balance != Balance.CENTER
	var counterweight := (body_sample[Curves.Channel.WEIGHT] if directional else 0.0) * strength
	var torso_turn := (body_sample[Curves.Channel.TURN] if directional else 0.0) * side * strength
	hip_swing += .054 * counterweight * side
	var rear := -.13 * low if mode <= Mode.HEAVY else -.041 * low
	if balance == Balance.BACKSTEP:
		rear -= .065 * counterweight
	if mode == Mode.HANDS:
		rear = .075 * low
	if mode == Mode.RAGDOLL and rest == Rest.BACK:
		rear = -.11 * low
	if rolling:
		var over_shoulder := window(.13, .31, .46, .72, phase)
		hip_swing = side * (.066 * over_shoulder - .043 * window(.42, .58, .68, .87, phase))
		rear = lerpf(-.058, .115, smoothstep(.10, .46, phase)) * low
	var planted_hip := actor.global_position + normal * (source.x + neutral.y - .92)
	planted_hip += across * hip_swing + forward * (rear + clampf(forward_load * .025, -.091, .11) * low)
	var hips := inverse * planted_hip
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(gait.hips)).affine_inverse()
	rig.set_bone_pose_position(gait.hips, neutral.lerp(parent * hips, strength))
	# Após a volta inteira, a mistura continua a partir de zero. Multiplicar
	# diretamente um ângulo próximo a 2π faria o corpo girar de volta.
	var turn_pitch := wrapf(base_pitch, -PI, PI) if rolling else base_pitch
	air.rotate(gait.hips, pitch_axis, turn_pitch * strength)
	air.rotate(gait.hips, Vector3.BACK, turn * strength)
	var slope_axis := Vector3.UP.cross(plane.y)
	if slope_axis.length_squared() > .00001:
		air.rotate(gait.hips, slope_axis.normalized(), Vector3.UP.angle_to(plane.y) * strength * .84)
	gait.rotate_spine(gait.spine, spine_pitch * .61 * strength, -.21 * turn + torso_turn * .42, -turn * .32)
	gait.rotate_spine(gait.chest, spine_pitch * .39 * strength, .27 * turn + torso_turn * .58, -.39 * turn)
	var rise_through_hips := 0.0
	if mode == Mode.RAGDOLL and not critical:
		rise_through_hips = .17 * window(.52, .67, .76, .94, phase)
	gait.rotate_spine(gait.head, (-spine_pitch * .59 - .14 * low + rise_through_hips) * strength,
			.13 * turn - torso_turn * .46, -.12 * turn)
	if rolling:
		gait.rotate_spine(gait.chest, 0.0, shoulder_dip * .37, shoulder_dip * strength)
		gait.rotate_spine(gait.head, .50 * window(.12, .25, .51, .70, phase), -shoulder_dip * .58, -shoulder_dip * .58)

	for index in 2:
		var arm := hands.arms[index]
		var foot := feet.feet[index]
		var lane := foot.lane
		var shoulder := air.shoulders[index]
		var cuff := .22 + low * .58
		var offset := .21 + .31 * low
		var arm_axis := Vector3(lane * offset, -.78 + .35 * low, .25 + .38 * low)
		var fist := Vector3(lane * .14, .42, .89)
		if directional:
			var openness := counterweight * (.35 if lane == side else .57)
			arm_axis.x += lane * openness
			arm_axis.y += .38 * openness
			if balance == Balance.BACKSTEP:
				arm_axis.z -= .52 * counterweight
		if rolling:
			var gather := window(.16, .27, .52, .72, phase)
			var lead := lane == side
			cuff = lerpf(.40 if lead else .64, 1.70, gather)
			arm_axis = Vector3(lane * (.31 if lead else .48), -.69, .49).lerp(
					Vector3(lane * .25, -.91, .23), gather)
			fist = Vector3(-lane * .57, .49, .56).lerp(Vector3(-lane * .36, .51, -.60), gather)
		elif mode == Mode.RAGDOLL:
			arm_axis = Vector3(lane * (.44 + .08 * side * lane), -.72, .30)
			cuff = .29 + .44 * low
			var push := window(.43, .57, .66, .87, phase)
			cuff -= .14 * push
			if lane == -side:
				arm_axis = arm_axis.lerp(Vector3(lane * .44, -.76, -.43), off_back)
				fist = fist.lerp(Vector3(-lane * .17, -.16, .80), off_back)
		air.rotate(shoulder, Vector3.BACK, lane * low * .095 * strength)
		air.aim_chain(arm.upper, arm.forearm, arm.hand, frame * arm_axis, frame * fist, cuff, strength * control)
		var fold := .20 + .49 * low
		var thigh := Vector3(lane * .13, -.92 + .55 * low, .16 + .40 * low)
		if rolling:
			var late := .045 if lane == side else 0.0
			var tuck := window(.15 + late, .31 + late, .53 + late, .68 + late, phase)
			thigh = Vector3(lane * .19, -.81 + tuck * .68, .30 + tuck * .60)
			fold += 1.20 * tuck
		elif mode == Mode.RAGDOLL:
			var tuck := window(.31, .53, .68, .84, phase) * (.78 if lane == side else .39)
			thigh = Vector3(lane * .12, -.94 + .48 * tuck, .07 + .72 * tuck)
			fold += .73 * tuck
		air.aim_chain(foot.thigh, foot.shin, foot.ankle, frame * thigh, frame * Vector3.FORWARD,
				minf(1.98, fold), strength * control)

	for bone in rig.get_bone_count():
		var procedural := rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, previous_rotations[bone].slerp(procedural, control))
	var current_hip := rig.get_bone_pose_position(gait.hips)
	rig.set_bone_pose_position(gait.hips, previous_hip.lerp(current_hip, control))
	if mode == Mode.RAGDOLL:
		var physical := .59 * window(0.0, .12, .32, .53, phase)
		air.ground_follow(delta, actor, gravity, physical)
	fit_contacts(space, actor.global_position, strength)
	if mode == Mode.ROLL or mode == Mode.RAGDOLL:
		raise_for_surface(space, actor.global_position.y)
	for index in 2:
		plant_foot(space, actor.global_position, index, strength)
		if mode >= Mode.HANDS:
			plant_hand(space, actor.global_position, index, strength)
	if mode == Mode.ROLL or mode == Mode.RAGDOLL:
		clear_knees(space, actor.global_position.y)


func raise_for_surface(space: PhysicsDirectSpaceState3D, ground_y: float) -> void:
	var correction := 0.0
	correction = maxf(correction, marker_clearance(space, gait.head, .165 if mode == Mode.ROLL else .147, ground_y))
	correction = maxf(correction, marker_clearance(space, gait.hips, .125, ground_y))
	correction = maxf(correction, marker_clearance(space, gait.chest, .154, ground_y))
	if mode == Mode.ROLL and phase < .68:
		for index in 2:
			correction = maxf(correction, marker_clearance(space, hands.arms[index].upper, .067, ground_y))
			correction = maxf(correction, marker_clearance(space, hands.arms[index].forearm, .054, ground_y))
	if mode == Mode.ROLL or phase < .77:
		var free_leg := 1.0 - smoothstep(.64, .75, phase) if mode == Mode.ROLL else 1.0
		for foot in feet.feet:
			correction = maxf(correction, marker_clearance(space, foot.shin, .069, ground_y) * free_leg)
			correction = maxf(correction, marker_clearance(space, foot.ankle, .062, ground_y) * free_leg)
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(gait.hips)).basis
	var lift := parent.inverse() * rig.global_basis.inverse() * Vector3.UP * minf(.48, correction)
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + lift)


func marker_clearance(space: PhysicsDirectSpaceState3D, bone: int, radius: float, ground_y: float) -> float:
	var point := rig.to_global(rig.get_bone_global_pose(bone).origin)
	if point.y > ground_y + .55:
		return 0.0
	var sample := Vector3(point.x, ground_y, point.z)
	var hit := probe_ground(space, sample, .95, .46)
	if hit.is_empty():
		return 0.0
	var plane: Vector3 = hit.position
	return maxf(0.0, plane.y + radius - point.y)


func foot_weight(index: int) -> float:
	var lead := feet.feet[index].lane == side
	var start := foot_contact_start(lead)
	var stop := .73 if lead else .82
	if balance != Balance.CENTER:
		stop = .64 if lead else .88
	if mode == Mode.RAGDOLL:
		start = (.37 if lead else .60) if rest == Rest.BACK else (.48 if lead else .66)
		stop = .90
	elif mode == Mode.ROLL:
		var entry := window(.016 if lead else .029, .063, .097, .202 if lead else .165, phase)
		var exit := window(.64 if lead else .72, .75 if lead else .83, .87, .99, phase)
		return entry + exit
	return window(start, start + .13, stop - .06, stop + .10, phase)


func foot_contact_start(lead: bool) -> float:
	if balance != Balance.CENTER:
		return .018 if lead else .25
	return .06 if lead else .17


func sole_contact(space: PhysicsDirectSpaceState3D, at: Vector3, index: int) -> Contact:
	var anchor := soles[index]
	if mode == Mode.ROLL and phase >= .62 and not roll_exit_soles[index]:
		anchor = null
		soles[index] = null
		roll_exit_soles[index] = true
	if anchor != null and anchor.update():
		return anchor
	var foot := feet.feet[index]
	var lead := foot.lane == side
	var stride := (.16 if lead else -.10) * (1.0 if forward_load >= -.70 or mode == Mode.RAGDOLL else -1.0)
	if mode == Mode.RAGDOLL and rest == Rest.BACK and foot.lane == side:
		stride += .075
	var width := .143
	if balance == Balance.LATERAL:
		width = .244 if lead else .146
		stride *= .48
	elif balance == Balance.BACKSTEP:
		stride = -.29 if lead else -.055
	elif mode == Mode.ROLL:
		stride = (.26 if lead else -.05) if phase > .62 else (.11 if lead else -.04)
	var spot := at + across * foot.lane * width + forward * stride + drift * .070
	if mode <= Mode.HANDS:
		var heel := boot_from[index] * foot.heel_local
		var prior := heel - at
		spot += forward * clampf(prior.dot(forward) * .33, -.07, .09)
	var hit := probe_ground(space, spot, .31, .29)
	if hit.is_empty() or (hit.normal as Vector3).dot(normal) < .74:
		return null
	anchor = Contact.new(hit)
	soles[index] = anchor
	return anchor


func plant_foot(space: PhysicsDirectSpaceState3D, at: Vector3, index: int, strength: float) -> void:
	var foot := feet.feet[index]
	var weight := strength * foot_weight(index)
	feet_load[index] = 0.0
	if weight <= .001 or critical:
		return
	var anchor := sole_contact(space, at, index)
	if anchor == null:
		return
	var axis := forward.slide(anchor.normal).normalized()
	var lateral_axis := anchor.normal.cross(axis).normalized()
	var aligned := (Basis(lateral_axis, anchor.normal, axis) *
			rig.get_bone_global_rest(foot.ankle).basis).orthonormalized()
	if mode == Mode.FLEX or mode == Mode.HEAVY or (mode == Mode.ROLL and phase < .23):
		var lead := foot.lane == side
		var contact_start := foot_contact_start(lead)
		var ankle_settle := smoothstep(contact_start, contact_start + .16, phase)
		var heel_raise := .19 * (1.0 - ankle_settle)
		if balance == Balance.BACKSTEP and lead:
			heel_raise *= -.65
		aligned = Basis(lateral_axis, heel_raise) * aligned
	var world := rig.global_transform
	var inv := world.affine_inverse()
	var ankle := world * rig.get_bone_global_pose(foot.ankle)
	var toe := rig.get_bone_rest(foot.toe) * foot.tip_local
	var settle := clampf(weight * 1.15, 0.0, 1.0)
	var planted := anchor.point + anchor.normal * (maxf(-(aligned * toe).dot(anchor.normal),
			-(aligned * foot.heel_local).dot(anchor.normal)) + .009)
	var basis := ankle.basis.orthonormalized().slerp(aligned, settle)
	var target := ankle.origin.lerp(planted, settle)
	var sole := maxf(-(basis * toe).dot(anchor.normal), -(basis * foot.heel_local).dot(anchor.normal))
	target += anchor.normal * maxf(0.0, sole + .005 - (target - anchor.point).dot(anchor.normal))
	var guide := forward + across * foot.lane * .15 + normal * (.20 if mode == Mode.RAGDOLL else .08)
	if mode == Mode.ROLL:
		guide = roll_heading + across * foot.lane * .32 + normal * .20
	feet.solve(foot, inv * target, (inv.basis * basis).orthonormalized(), 0., 0., Vector3.ZERO,
			0.0, (inv.basis * guide).normalized(), knee_reach(foot))
	var toe_rest := rig.get_bone_rest(foot.toe).basis.get_rotation_quaternion()
	rig.set_bone_pose_rotation(foot.toe, rig.get_bone_pose_rotation(foot.toe).slerp(toe_rest, settle))
	feet_load[index] = settle


func palm_weight(index: int) -> float:
	if mode == Mode.ROLL:
		return .72 * window(.10, .178, .235, .32, phase) if hands.arms[index].side == side else 0.0
	if mode != Mode.HANDS and (mode != Mode.RAGDOLL or tight < .67 or critical):
		return 0.0
	var start := .16 + .033 * index
	var finish := .66 - .025 * index
	if mode == Mode.RAGDOLL:
		start = .35 + .032 * index
		finish = .70 + .024 * index
		if rest == Rest.BACK and hands.arms[index].side == -side:
			start = .37
			finish = .75
	return window(start, start + .13, finish - .13, finish, phase)


func palm_contact(space: PhysicsDirectSpaceState3D, at: Vector3, index: int) -> Contact:
	var anchor := palms[index]
	if anchor != null and anchor.update():
		return anchor
	var arm := hands.arms[index]
	var shoulder := rig.to_global(rig.get_bone_global_pose(arm.upper).origin)
	var shoulder_from_root := shoulder - at
	var reach := .49 if rest == Rest.FRONT else -.36
	if mode == Mode.HANDS:
		reach = clampf(shoulder_from_root.dot(forward) + .135, .45, .88)
	if mode == Mode.RAGDOLL and rest == Rest.BACK:
		reach = clampf(shoulder_from_root.dot(forward) - .09, -.53, -.18)
	var width := clampf(absf(shoulder_from_root.dot(across)) + .045, .245, .36)
	var hit := probe_ground(space, at + forward * reach + across * arm.side * width, .45, .30)
	if hit.is_empty() or (hit.normal as Vector3).dot(normal) < .80:
		return null
	anchor = Contact.new(hit)
	if shoulder.distance_to(wrist_at(anchor)) > arm.upper_length + arm.forearm_length + .09:
		return null
	palms[index] = anchor
	return anchor


func wrist_at(anchor: Contact) -> Vector3:
	var facing := forward.slide(anchor.normal).normalized()
	if mode == Mode.RAGDOLL and rest == Rest.BACK:
		facing = -facing
	return anchor.point + anchor.normal * .031 - facing * .063


func fit_contacts(space: PhysicsDirectSpaceState3D, at: Vector3, strength: float) -> void:
	if critical:
		return
	var shift := Vector3.ZERO
	for index in 2:
		var weight := palm_weight(index) * strength
		if weight <= .01:
			continue
		var anchor := palm_contact(space, at, index)
		if anchor == null:
			continue
		var arm := hands.arms[index]
		var shoulder := rig.to_global(rig.get_bone_global_pose(arm.upper).origin)
		var reach := wrist_at(anchor) - shoulder - shift
		var slack := arm.upper_length + arm.forearm_length - .025
		shift += reach.normalized() * maxf(0.0, reach.length() - slack) * weight
	shift = shift.limit_length(.17)
	var lift := 0.0
	for index in 2:
		var weight := foot_weight(index) * strength
		if weight <= .01:
			continue
		var anchor := sole_contact(space, at, index)
		if anchor == null:
			continue
		var foot := feet.feet[index]
		var thigh := rig.to_global(rig.get_bone_global_pose(foot.thigh).origin)
		var ray := thigh + shift - (anchor.point + anchor.normal * .094)
		var minimum := knee_reach(foot)
		var rise := sqrt(maxf(0.0, minimum * minimum - ray.slide(normal).length_squared()))
		lift = maxf(lift, (rise - ray.dot(normal)) * clampf(weight * 1.5, 0.0, 1.0))
	shift += normal * minf(lift, .24)
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(gait.hips)).basis
	var local := parent.inverse() * rig.global_basis.inverse() * shift
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + local)


func plant_hand(space: PhysicsDirectSpaceState3D, at: Vector3, index: int, strength: float) -> void:
	palm_load[index] = 0.0
	var arm := hands.arms[index]
	var weight := strength * palm_weight(index)
	if weight <= .001:
		return
	var anchor := palm_contact(space, at, index)
	if anchor == null:
		return
	var inv := rig.global_transform.affine_inverse()
	var up := (inv.basis * anchor.normal).normalized()
	var along := (inv.basis * forward).slide(up).normalized()
	var fingers := -along if mode == Mode.RAGDOLL and rest == Rest.BACK else along
	var palm_basis := hands.palm_basis(fingers, fingers.cross(up) * arm.side)
	var wrist := wrist_at(anchor)
	var shoulder := rig.get_bone_global_pose(arm.upper).origin
	var target := inv * wrist
	var missing := target.distance_to(shoulder) - arm.upper_length - arm.forearm_length
	weight *= 1.0 - smoothstep(.009, .080, missing)
	if weight < .001:
		return
	var drive := lerpf(weight, 1.0, smoothstep(.74, .94, weight))
	var old_orientation := arm.orientation
	var old_normal := arm.normal
	arm.orientation = palm_basis * arm.palm_frame.inverse()
	arm.normal = up
	hands.solve(arm, target, drive, true, Vector3(arm.side * .28, -.56, -.73))
	arm.normal = old_normal
	arm.orientation = old_orientation
	palm_load[index] = weight


func knee_reach(foot: Feet.Foot) -> float:
	return sqrt(foot.thigh_length ** 2 + foot.shin_length ** 2 +
			2.0 * foot.thigh_length * foot.shin_length * cos(2.32))


func clear_knees(space: PhysicsDirectSpaceState3D, ground_y: float) -> void:
	for foot in feet.feet:
		var correction := marker_clearance(space, foot.shin, .065, ground_y)
		if correction < .012:
			continue
		var ankle := rig.get_bone_global_pose(foot.ankle)
		var knee := rig.get_bone_global_pose(foot.shin).origin
		var thigh := rig.get_bone_global_pose(foot.thigh).origin
		var guide := (knee - thigh) + rig.global_basis.inverse() * Vector3.UP * minf(.32, correction * 2.4)
		feet.solve(foot, ankle.origin, ankle.basis, 0., 0., Vector3.ZERO, 0., guide.normalized(), knee_reach(foot))


static func window(start: float, enter: float, hold: float, end: float, at: float) -> float:
	return smoothstep(start, enter, at) * (1.0 - smoothstep(hold, end, at))
