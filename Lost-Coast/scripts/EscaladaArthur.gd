extends RefCounted
## A cápsula percorre um caminho validado. Mãos e pés mantêm os contatos no
## mundo durante a transferência de peso, independentemente do avanço da cápsula.

const Holds := preload("res://scripts/ApoiosEscaladaArthur.gd")
const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Hands := preload("res://scripts/ApoioDasMaosArthur.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const Curves := preload("res://scripts/CurvasEscaladaArthur.gd")

const START_ENERGY := .21
const MIN_ENERGY := .065
const RECOVERY := .24
const SHIMMY_WIDTH := .27

enum State { IDLE, GRAB, HANG, REACH, MANTLE, LOWER, STEP_OFF }
enum Result { ACTIVE, GROUND, RELEASE }

var supports := Holds.new()
var state := State.IDLE
var station: Holds.Station
var next: Holds.Station
var deck: Holds.Deck
var origin := Vector3.ZERO
var end := Vector3.ZERO
var hand_first := 0
var time := 0.0
var duration := 1.0
var retry := 0.0
var queued := 0
var queue_time := 0.0
var fatigue_clock := 0.0
var tired := false
var forced_release := false
var recovery := 0.0
var active: bool:
	get:
		return state != State.IDLE

var gait: Gait
var feet: Feet
var hands: Hands
var rig: Skeleton3D
var pose_rotations: Array[Quaternion] = []
var pose_hip := Vector3.ZERO
var from_wrists: Array[Vector3] = []
var from_boots: Array[Transform3D] = []
var deck_boots: Array[Transform3D] = []
var shoulders: Array[int] = []
var hand_load := PackedFloat32Array([0.0, 0.0])
var hand_fixed := PackedFloat32Array([0.0, 0.0])
var hand_target := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var foot_load := PackedFloat32Array([0.0, 0.0])
var torso_offsets := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])


func _init(body_gait: Gait, foot_solver: Feet, hand_solver: Hands) -> void:
	gait = body_gait
	feet = foot_solver
	hands = hand_solver
	rig = gait.skeleton
	shoulders.assign([rig.find_bone("Clavicle.L"), rig.find_bone("Clavicle.R")])


func reset() -> void:
	state = State.IDLE
	recovery = 0.0
	retry = 0.0
	queued = 0
	queue_time = 0.0
	tired = false
	fatigue_clock = 0.0
	forced_release = false
	station = null
	next = null
	deck = null
	hand_load.fill(0.0)
	hand_fixed.fill(0.0)
	foot_load.fill(0.0)


func begin(actor: CharacterBody3D, ocean: Ocean, toward: Vector3, airborne: bool, energy: float) -> bool:
	if energy < START_ENERGY or toward.length_squared() < .90:
		return false
	reset()
	station = supports.acquire(actor, ocean, toward, airborne)
	if station != null and plan_motion(actor, State.GRAB, station.root, .26 if airborne else .39):
		capture()
		return true
	if airborne:
		return false
	station = supports.from_top(actor, ocean, toward)
	if station == null:
		return false
	deck = supports.deck_at(station, actor.global_position)
	if deck == null or not plan_motion(actor, State.LOWER, station.root, 1.44):
		return false
	set_deck_boots()
	capture()
	return true


func plan_motion(actor: CharacterBody3D, action: State, target: Vector3, seconds: float) -> bool:
	origin = actor.global_position
	end = target
	var sweep := actor.global_transform
	for index in range(1, 17):
		var point := motion_at(action, index / 16.0)
		if actor.test_move(sweep, point - sweep.origin, null, .001):
			return false
		sweep.origin = point
	state = action
	time = 0.0
	duration = seconds
	return true


func motion_at(action: State, phase: float) -> Vector3:
	if action == State.MANTLE or action == State.LOWER:
		var t := phase if action == State.MANTLE else 1.0 - phase
		var across_top := smoothstep(.675, .97, t)
		var point := deck.outside.lerp(deck.root, across_top)
		point.y = lerpf(station.root.y, deck.outside.y, smoothstep(.035, .65, t))
		point.y = lerpf(point.y, deck.root.y, smoothstep(.84, 1.0, t))
		point = point.lerp(origin, 1.0 - smoothstep(0.0, .12, phase))
		return point
	return origin.lerp(end, smoothstep(.0, 1.0, phase))


func update(delta: float, actor: CharacterBody3D, input: Vector3, command: int, energy: float) -> Result:
	fatigue_clock += delta
	tired = tired or energy <= MIN_ENERGY
	retry = maxf(0.0, retry - delta)
	queue_time = maxf(0.0, queue_time - delta)
	if command != 0:
		queued = command
		queue_time = .9
	if state == State.HANG:
		if not is_instance_valid(supports.wall_body):
			reset()
			return Result.RELEASE
		if retry <= 0.0:
			var action := queued if queue_time > 0.0 else 0
			queued = 0
			queue_time = 0.0
			choose_motion(actor, input, action)
		if forced_release:
			reset()
			return Result.RELEASE
	if state == State.HANG:
		actor.velocity = Vector3.ZERO
		return Result.ACTIVE
	time = minf(time + delta, duration)
	var motion := motion_at(state, time / duration) - actor.global_position
	var initial := actor.global_position
	var collision := actor.move_and_collide(motion, false, .001)
	actor.velocity = (actor.global_position - initial) / delta
	if collision != null:
		# Uma obstrução adicionada durante o movimento nunca empurra a cápsula
		# para dentro da parede. Só retomamos a suspensão perto dos apoios.
		if actor.global_position.distance_to(station.root) < .048:
			state = State.HANG
			actor.velocity = Vector3.ZERO
			retry = .22
			return Result.ACTIVE
		reset()
		actor.velocity = actor.velocity.slide(collision.get_normal())
		return Result.RELEASE
	if time < duration:
		return Result.ACTIVE
	if state == State.MANTLE or state == State.STEP_OFF:
		return Result.GROUND
	if state == State.REACH:
		station = next
	state = State.HANG
	return Result.ACTIVE


func choose_motion(actor: CharacterBody3D, input: Vector3, command: int) -> void:
	var forward := input.dot(supports.heading)
	var side := input.dot(supports.across)
	var descending := tired or command < 0 or forward < -.42
	if descending:
		if reach(actor, 0.0, -1.0):
			return
		var floor := supports.ground_under(actor.global_position - supports.heading * .15, .37)
		if floor != null and plan_motion(actor, State.STEP_OFF, floor.point + Vector3.UP * .023, .38):
			capture()
			return
		forced_release = tired
	elif command > 0 or forward > .44:
		deck = supports.deck_at(station)
		if deck != null and plan_motion(actor, State.MANTLE, deck.root, 1.30):
			set_deck_boots()
			capture()
			return
		if reach(actor, 0.0, 1.0):
			return
	elif absf(side) > .35:
		if reach(actor, signf(side) * SHIMMY_WIDTH, 0.0):
			return
	retry = .13


func reach(actor: CharacterBody3D, lateral: float, vertical: float) -> bool:
	next = supports.next_station(station, lateral, vertical)
	if next == null or not plan_motion(actor, State.REACH, next.root, .60 if not is_zero_approx(lateral) else .73):
		return false
	if absf(lateral) > .01:
		hand_first = 0 if lateral > 0.0 else 1
	else:
		hand_first = 1 - hand_first
	return true


func effort(delta: float) -> float:
	var arm_load := 1.0 - minf(1.0, (foot_load[0] + foot_load[1]) * .48)
	var rate := lerpf(.027, .081, arm_load)
	var motion_load := .057 if state == State.MANTLE else (.034 if state == State.REACH or state == State.GRAB else 0.0)
	return (rate + motion_load) * delta


func capture() -> void:
	capture_pose()
	from_wrists.clear()
	from_boots.clear()
	for index in 2:
		from_wrists.append(rig.to_global(rig.get_bone_global_pose(hands.arms[index].hand).origin))
		from_boots.append(rig.global_transform * rig.get_bone_global_pose(feet.feet[index].ankle))


func capture_pose() -> void:
	pose_hip = rig.get_bone_pose_position(gait.hips)
	pose_rotations.resize(rig.get_bone_count())
	for bone in rig.get_bone_count():
		pose_rotations[bone] = rig.get_bone_pose_rotation(bone)


func finish_ground() -> void:
	capture_pose()
	state = State.IDLE
	recovery = RECOVERY


func recover_pose(delta: float) -> void:
	if recovery <= 0.0:
		return
	recovery = maxf(0.0, recovery - delta)
	var weight := smoothstep(0.0, RECOVERY, recovery)
	for bone in rig.get_bone_count():
		var rotation := rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, rotation.slerp(pose_rotations[bone], weight))
	var hip := rig.get_bone_pose_position(gait.hips)
	rig.set_bone_pose_position(gait.hips, hip.lerp(pose_hip, weight))


func set_deck_boots() -> void:
	deck_boots.clear()
	for index in 2:
		deck_boots.append(boot_on(index, deck.boots[index], false))


func pose(delta: float, energy: float) -> void:
	var t := clampf(time / duration, 0.0, 1.0)
	var mantle := state == State.MANTLE or state == State.LOWER
	var rise := (t if state == State.MANTLE else 1.0 - t) if mantle else 0.0
	var lead_side := feet.feet[0].lane
	torso_offsets.fill(0.0)
	if state == State.REACH:
		lead_side = hands.arms[hand_first].side
		Curves.sample(Curves.REACH, t, torso_offsets)
	elif mantle:
		Curves.sample(Curves.MANTLE, rise, torso_offsets)
	var fade := smoothstep(0.0, .7, t) if state == State.GRAB else 1.0
	var step_off := smoothstep(.21, 1.0, t) if state == State.STEP_OFF else 0.0
	var tension := fade * (1.0 - smoothstep(.68, .99, rise)) * (1.0 - step_off)

	gait.repose.update(delta)
	for bone in rig.get_bone_count():
		var neutral: Quaternion = gait.repose.rotations[bone]
		rig.set_bone_pose_rotation(bone, pose_rotations[bone].slerp(neutral, fade))
	var hip := gait.rest[gait.hips]
	var fatigued := 1.0 - smoothstep(MIN_ENERGY, .35, energy)
	var leg_clearance := smoothstep(.41, .60, rise) * (1.0 - smoothstep(.77, .94, rise))
	hip.x += torso_offsets[Curves.Channel.SIDE] * lead_side
	hip.y -= tension * .031 * fatigued
	if mantle:
		var hand_height := lerpf(station.root.y + hip.y, station.edge.y + .19, smoothstep(.05, .59, rise))
		hand_height = lerpf(hand_height, deck.root.y + hip.y - .065, smoothstep(.69, 1.0, rise))
		hip.y = clampf(hand_height - rig.global_position.y, .17, .95)
		# Ergue o quadril durante a passagem da bota para a perna
		# dobrar à frente do corpo, com espaço entre a canela e o tronco.
		hip.y += .36 * leg_clearance
		hip.z -= .055 * leg_clearance
	hip.y += torso_offsets[Curves.Channel.HEIGHT]
	hip.z += torso_offsets[Curves.Channel.FORWARD]
	rig.set_bone_pose_position(gait.hips, pose_hip.lerp(hip, fade))
	rig.set_bone_pose_position(gait.spine, gait.rest[gait.spine])
	rig.set_bone_pose_position(gait.chest, gait.rest[gait.chest])
	var breath := sin(fatigue_clock * TAU * lerpf(.29, .66, fatigued)) * lerpf(.004, .014, fatigued) * tension
	var pull := torso_offsets[Curves.Channel.PITCH] + .94 * leg_clearance
	var turn := torso_offsets[Curves.Channel.TURN] * lead_side
	var bank := torso_offsets[Curves.Channel.ROLL] * lead_side
	var look_up := 0.0
	var look_side := 0.0
	if state == State.REACH:
		var height := (next.root - station.root).y
		var glance := band(.0, .23, .65, t)
		look_up = clampf(height * .36, -.14, .095) * glance
		look_side = (next.root - station.root).dot(supports.across) * .31 * glance
	gait.rotate_spine(gait.hips, pull * .29 - tension * .055, turn * .33, bank * .30)
	gait.rotate_spine(gait.spine, pull * .44 + tension * .035, turn * .42, bank * .40 + breath)
	gait.rotate_spine(gait.chest, pull * .39 + tension * .065, turn * .25, bank * .30 + breath)
	gait.rotate_spine(gait.head, -pull * .53 - tension * .18 - look_up, look_side - turn * .30, -bank * .45 - breath)
	for index in 2:
		var shoulder: int = shoulders[index]
		var parent := rig.get_bone_global_pose(rig.get_bone_parent(shoulder)).basis.orthonormalized().inverse()
		var raise := Quaternion(parent * Vector3.BACK, hands.arms[index].side * (.115 * tension + breath))
		rig.set_bone_pose_rotation(shoulder, (raise * rig.get_bone_pose_rotation(shoulder)).normalized())
		plan_hand(index, t, rise, step_off)
	fit_pelvis()
	for index in 2:
		solve_boot(index, t, rise, step_off)
	for index in 2:
		solve_hand(index, rise)


func plan_hand(index: int, t: float, rise: float, step_off: float) -> void:
	var point := wrist(station.hands[index])
	var weight := 1.0
	var planted := 1.0
	match state:
		State.GRAB:
			var transfer := smoothstep(.03 + index * .10, .73 + index * .10, t)
			point = from_wrists[index].lerp(point, transfer) - supports.heading * (.10 * sin(PI * transfer))
			weight = smoothstep(.06, .58, t)
			planted = smoothstep(.96, 1.0, transfer)
		State.REACH:
			var transfer := hand_transfer(index, t)
			point = point.lerp(wrist(next.hands[index]), transfer)
			point -= supports.heading * (.12 * sin(PI * transfer))
			point += Vector3.UP * (.037 * sin(PI * transfer))
			planted = 1.0 - smoothstep(.002, .11, minf(transfer, 1.0 - transfer))
		State.MANTLE, State.LOWER:
			weight = 1.0 - smoothstep(.724 + index * .043, .90 + index * .034, rise)
		State.STEP_OFF:
			weight = 1.0 - step_off
	hand_target[index] = point
	hand_load[index] = weight
	hand_fixed[index] = planted * weight


func wrist(hold: Holds.Hold) -> Vector3:
	return hold.point - supports.heading * .081 + hold.normal * .028


func hand_transfer(index: int, phase: float) -> float:
	var delay := 0.0 if index == hand_first else .39
	return smoothstep(.035 + delay, .49 + delay, phase)


func fit_pelvis() -> void:
	var shoulder_points := PackedVector3Array()
	var anchors := PackedVector3Array()
	var lengths := PackedFloat32Array()
	for index in 2:
		var arm := hands.arms[index]
		shoulder_points.append(rig.get_bone_global_pose(arm.upper).origin)
		anchors.append(rig.to_local(hand_target[index]))
		lengths.append(arm.upper_length + arm.forearm_length - .023)
	# Projeta a pelve no alcance dos braços, dando a última correção à mão que
	# está sustentando o peso. Os ombros compartilham a mesma translação.
	var shift := Vector3.ZERO
	for pass_index in 3:
		for offset in 2:
			var index := offset if hand_fixed[0] <= hand_fixed[1] else 1 - offset
			var drive := hand_load[index] * lerpf(.44, 1.0, hand_fixed[index])
			var reach := anchors[index] - shoulder_points[index] - shift
			var missing := maxf(0.0, reach.length() - lengths[index])
			shift = (shift + reach.normalized() * (missing * drive)).limit_length(.315)
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(gait.hips)).basis
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + parent.inverse() * shift)


func solve_hand(index: int, rise: float) -> void:
	var arm := hands.arms[index]
	var weight := hand_load[index]
	if weight < .001:
		return
	var hold := station.hands[index]
	var surface_normal := hold.normal
	if state == State.REACH:
		surface_normal = surface_normal.slerp(next.hands[index].normal, hand_transfer(index, time / duration))
	var normal := (rig.global_basis.inverse() * surface_normal).normalized()
	var forward := rig.global_basis.inverse() * supports.heading
	var fingers := forward.slide(normal).normalized()
	arm.orientation = hands.palm_basis(fingers, fingers.cross(normal) * arm.side) * arm.palm_frame.inverse()
	arm.normal = normal
	var elbow := Vector3(arm.side * .51, -.68 + .12 * rise, -.43)
	hands.solve(arm, rig.to_local(hand_target[index]), weight, false, elbow)
	for digit in arm.digits:
		var rest := rig.get_bone_rest(digit).basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(digit, rig.get_bone_pose_rotation(digit).slerp(rest, weight * .77))
	var wrap := hand_fixed[index] * (1.0 - smoothstep(.26, .59, rise))
	var bend_axis := normal.cross(fingers)
	if wrap > .001 and bend_axis.length_squared() > .01:
		bend_axis = bend_axis.normalized()
		var knuckles := arm.digits[0]
		var tips := arm.digits[1]
		hands.orient(knuckles, Basis(bend_axis, .12 * wrap) * rig.get_bone_global_pose(knuckles).basis)
		hands.orient(tips, Basis(bend_axis, .19 * wrap) * rig.get_bone_global_pose(tips).basis)


func solve_boot(index: int, t: float, rise: float, step_off: float) -> void:
	var foot := feet.feet[index]
	var contact := station.boots[index]
	var target := hung_boot(index, station, contact)
	var plant := float(contact != null)
	match state:
		State.GRAB:
			var step := smoothstep(.22 + index * .07, .92 + index * .06, t)
			target = from_boots[index].interpolate_with(target, step)
			target.origin += Vector3.UP * (.075 * sin(PI * step))
			plant *= step
		State.REACH:
			var after := next.boots[index]
			var delay := .13 if index != hand_first else .34
			var step := smoothstep(delay, delay + .55, t)
			target = target.interpolate_with(hung_boot(index, next, after), step)
			target.origin += (Vector3.UP * .125 - supports.heading * .115) * sin(PI * step)
			plant = lerpf(plant, float(after != null), step) * (1.0 - sin(PI * step))
		State.LOWER:
			var delay := .0 if index == 0 else .16
			var stretch := smoothstep(.27 + delay, .64 + delay, rise)
			var enter := smoothstep(.64 + delay * .67, .88 + delay * .70, rise)
			var boot := deck_boots[index]
			var knee_room := .23 if index == 0 else .30
			var swing := boot.origin - supports.heading * ((boot.origin - station.edge).dot(supports.heading) + knee_room)
			swing += supports.across * foot.lane * .050 + Vector3.UP * .080
			target.origin = target.origin.lerp(swing, stretch).lerp(boot.origin, enter)
			target.basis = target.basis.slerp(boot.basis, stretch).orthonormalized()
			plant = plant * (1.0 - stretch) + enter
		State.MANTLE:
			var delay := .075 * index
			var lift := smoothstep(.27 + delay, .66 + delay, rise)
			var cross_edge := smoothstep(.66 + delay, .82 + delay, rise)
			var press := smoothstep(.79 + delay, .92 + delay, rise)
			var boot := deck_boots[index]
			# A bota sobe pelo lado de fora, cruza a quina já acima do
			# convés e só então assenta a sola na superfície.
			var outside := boot.origin - supports.heading * ((boot.origin - station.edge).dot(supports.heading) + .25)
			var clearance := .105 if index == 0 else .085
			outside += supports.across * foot.lane * .102 + Vector3.UP * clearance
			target.origin = target.origin.lerp(outside, lift).lerp(boot.origin + Vector3.UP * clearance, cross_edge)
			target.origin = target.origin.lerp(boot.origin, press)
			target.basis = target.basis.slerp(boot.basis, lift).orthonormalized()
			plant = plant * (1.0 - lift) + press
		State.STEP_OFF:
			var landing := end + supports.across * foot.lane * .129 + Vector3.UP * .082
			target.origin = from_boots[index].origin.lerp(landing, step_off)
			plant = step_off
	foot_load[index] = plant
	var inverse := rig.global_transform.affine_inverse()
	var toe_rest := rig.get_bone_rest(foot.toe).basis.get_rotation_quaternion()
	rig.set_bone_pose_rotation(foot.toe, rig.get_bone_pose_rotation(foot.toe).slerp(toe_rest, .86))
	var guide := supports.heading + supports.across * foot.lane * .27 + Vector3.UP * .32
	if state == State.LOWER:
		var clear := smoothstep(.36, .51, rise) * (1.0 - smoothstep(.86, .95, rise))
		var bent := Vector3.UP * 1.45 - supports.heading * .25 + supports.across * foot.lane * .48
		guide = guide.lerp(bent, clear)
	elif state == State.MANTLE:
		var delay := .075 * index
		var transfer := smoothstep(.37 + delay, .63 + delay, rise)
		var planted := smoothstep(.74 + delay, .89 + delay, rise)
		var leading := -supports.heading * .18 + Vector3.UP * 1.18 + supports.across * foot.lane * .20
		var standing := supports.heading + supports.across * foot.lane * .10
		guide = guide.lerp(leading, transfer).lerp(standing, planted)
	var ankle := inverse * target.origin
	var knee := (inverse.basis * guide).normalized()
	if state == State.MANTLE:
		var knee_lane := .133 + .037 * band(.53, .69, .86, rise)
		var constrained := deck_knee(foot, ankle, (inverse.basis * supports.across).normalized(), knee_lane)
		knee = knee.lerp(constrained, smoothstep(.47, .66, rise)).normalized()
	feet.solve(foot, ankle, (inverse.basis * target.basis).orthonormalized(),
			0.0, 0.0, Vector3.ZERO, 0.0, knee)
	if state == State.MANTLE:
		var error := rig.to_global(rig.get_bone_global_pose(foot.ankle).origin).distance_to(target.origin)
		foot_load[index] *= 1.0 - smoothstep(.014, .085, error)


func deck_knee(foot: Feet.Foot, ankle: Vector3, across: Vector3, knee_lane: float) -> Vector3:
	var hip := rig.get_bone_global_pose(gait.hips).origin
	var thigh := rig.get_bone_global_pose(foot.thigh).origin
	var ray := ankle - thigh
	var axis := ray.normalized()
	var length := clampf(ray.length(), .14, foot.thigh_length + foot.shin_length - Feet.REACH_MARGIN)
	var along := (foot.thigh_length ** 2 - foot.shin_length ** 2 + length ** 2) / (2.0 * length)
	var bend := sqrt(maxf(.00001, foot.thigh_length ** 2 - along ** 2))
	var side := across.slide(axis)
	var center := thigh + axis * along
	var signed_offset := (center - hip).dot(across) * foot.lane
	var steer := clampf((knee_lane - signed_offset) / maxf(.001, bend * side.length()), -.79, .79)
	# A coxa fica na faixa da própria bota. O outro componente do
	# plano de flexão continua apontando para a frente do joelho.
	return side.normalized() * steer * foot.lane + axis.cross(side).normalized() * sqrt(1.0 - steer * steer)


func hung_boot(index: int, at: Holds.Station, contact: Holds.Hold) -> Transform3D:
	if contact != null:
		# Na rocha a ponta apoia na borda. No chão, apoia a sola inteira.
		var shelf := contact.point.y > at.root.y + .092
		return boot_on(index, contact, shelf)
	var foot := feet.feet[index]
	var lane := supports.across * (foot.lane * .14)
	var point := at.root + lane + supports.heading * (.025 if index == 0 else -.063)
	point.y += .205 if index == 0 else .29
	var basis := Basis(supports.across, .30) * Basis(supports.across, Vector3.UP, supports.heading)
	return Transform3D(basis * rig.get_bone_global_rest(foot.ankle).basis, point)


func boot_on(index: int, hold: Holds.Hold, toe_only: bool) -> Transform3D:
	var foot := feet.feet[index]
	var normal := hold.normal
	var forward := supports.heading.slide(normal).normalized()
	var basis := Basis(normal.cross(forward).normalized(), normal, forward)
	if toe_only:
		basis = Basis(supports.across, .36) * basis
	basis = (basis * rig.get_bone_global_rest(foot.ankle).basis).orthonormalized()
	var toe := basis * (rig.get_bone_rest(foot.toe) * foot.tip_local)
	var heel := basis * foot.heel_local
	var point := (hold.point - toe) if toe_only else (hold.point + normal * maxf(-toe.dot(normal), -heel.dot(normal)))
	return Transform3D(basis, point + normal * .009)


static func band(start: float, peak: float, finish: float, t: float) -> float:
	return smoothstep(start, peak, t) * (1.0 - smoothstep(peak, finish, t))
