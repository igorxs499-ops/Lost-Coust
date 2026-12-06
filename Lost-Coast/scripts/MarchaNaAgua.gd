extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Support := preload("res://scripts/ApoioDosPes.gd")
const Beach := preload("res://scripts/Beach.gd")
const Ocean := preload("res://scripts/Ocean.gd")

# Waterline above the standing sole, in metres.
const DEPTH := [0.0, .12, .34, .57, .84, 1.08]
const SPEED := [1.0, .95, .85, .70, .55, .40]
const MIN_WET := .025
const MASS := 86.0
const DRAG_COEFFICIENT := 1.05

class Step:
	var anchor := Vector3.ZERO
	var departure := Vector3.ZERO
	var landing := Vector3.ZERO
	var heading := 0.0
	var normal := Vector3.UP
	var previous_phase := 0.0
	var initialized := false
	var splashed := false
	var previous_sole := Vector3.ZERO
	var has_sole := false

var gait: Gait
var feet: Support
var rig: Skeleton3D
var steps: Array[Step] = [Step.new(), Step.new()]
var arm_bones := PackedInt32Array()
var arm_axes: Array[Basis] = []
var depth := 0.0
var weight := 0.0
var phase := 0.0
var stride := 1.30
var duty := .63
var drop := 0.0
var run_blend := 0.0


func _init(base: Gait, support: Support) -> void:
	gait = base
	feet = support
	rig = gait.skeleton
	for side in [".L", ".R"]:
		for part in ["Clavicle", "UpperArm", "Forearm", "Hand"]:
			var bone := rig.find_bone(part + side)
			arm_bones.append(bone)
			arm_axes.append(rig.get_bone_global_rest(bone).basis.orthonormalized().inverse())


func reset() -> void:
	depth = 0.0
	weight = 0.0
	drop = 0.0
	run_blend = 0.0
	clear_steps()


func clear_steps() -> void:
	for step in steps:
		step.initialized = false
		step.has_sole = false
		step.normal = Vector3.UP


static func speed_fraction(immersion: float) -> float:
	for i in range(1, DEPTH.size()):
		if immersion <= DEPTH[i]:
			var t := inverse_lerp(float(DEPTH[i - 1]), float(DEPTH[i]), maxf(0., immersion))
			return lerpf(SPEED[i - 1], SPEED[i], t)
	return SPEED.back()


func sample(delta: float, immersion: float, sprinting := false) -> void:
	depth = lerpf(depth, clampf(immersion, 0., 1.16), 1.0 - exp(-delta * 9.))
	run_blend = lerpf(run_blend, 1.0 if sprinting else 0.0, 1.0 - exp(-delta * 5.5))
	if depth < .002 and immersion <= 0.:
		depth = 0.


func regulate_speed(dry_speed: float) -> float:
	var run_bonus := lerpf(.80, .65, smoothstep(.15, 1.04, depth))
	var wet_pace := Gait.WALK_SPEED * (1.0 + run_bonus * run_blend)
	return lerpf(dry_speed, wet_pace, smoothstep(MIN_WET, .16, depth)) * speed_fraction(depth)


# The submerged legs present a growing frontal area. Integrate quadratic
# drag relative to the current with a stable implicit step.
func resistance(horizontal: Vector3, target: Vector3, current: Vector3, delta: float) -> Vector3:
	var wet := smoothstep(MIN_WET, .18, depth)
	var frontal_area := (.27 * depth + .18 * maxf(0., depth - .48)) * wet
	var drag := .5 * Ocean.DENSITY * DRAG_COEFFICIENT * frontal_area / MASS
	var flow := current.slide(Vector3.UP) * .23
	var relative := horizontal - flow
	var target_relative := target - flow
	# Forward effort balances the drag at the requested pace. At release only
	# drag and ground braking remain, so a wave cannot start a walking cycle.
	var effort := target_relative * (drag * target_relative.length()) if not target.is_zero_approx() else Vector3.ZERO
	var driven := relative + effort * delta
	var drag_step := drag * delta * driven.length()
	var result := flow + driven * (2. / (1. + sqrt(1. + 4. * drag_step)))
	if target.is_zero_approx():
		result = result.limit_length(horizontal.length())
	return result


func traction_scale() -> float:
	return 1.0 - .34 * smoothstep(.055, 1.06, depth)


func advance_cycle(delta: float, travel: float, speed: float) -> bool:
	var requested := smoothstep(MIN_WET, .16, depth) * smoothstep(.035, .24, speed)
	var entering := weight <= .002
	weight = lerpf(weight, requested, 1. - exp(-delta * (10. if requested > weight else 8.)))
	if weight <= .002:
		drop = 0.
		clear_steps()
		return false

	var effort := smoothstep(.09, 1.08, depth)
	var blend := smoothstep(.002, .96, weight)
	var river_stride := lerpf(1.31, .91, effort) * lerpf(.52, 1., smoothstep(.12, .65, speed))
	var wet_run := run_blend * (1.0 - .25 * effort) * smoothstep(.20, .85, speed)
	river_stride *= 1.0 - .08 * wet_run
	var ground_stride := lerpf(.70, Gait.WALK_STRIDE, smoothstep(.10, 1.10, speed))
	stride = lerpf(ground_stride, river_stride, blend)
	duty = lerpf(Gait.WALK_SUPPORT, lerpf(.60, .66, effort) - .09 * wet_run, blend)
	if entering:
		phase = gait.step_phase
	phase = fposmod(phase + travel / stride, 1.)
	return true


func share_ground_contacts(beach: Beach) -> void:
	if depth > .20:
		return
	var world := rig.global_transform
	var inverse := world.affine_inverse()
	var yaw := world.basis.get_euler().y
	for i in steps.size():
		var step := steps[i]
		var foot := feet.feet[i]
		var p := fposmod(phase + .5 * i, 1.)
		if not step.initialized or p >= duty or p < step.previous_phase or step.previous_phase >= duty:
			continue
		if (inverse * step.anchor).x * foot.lane < .063 or absf(angle_difference(step.heading, yaw)) > .46:
			continue
		# The land solver inherits the planted contact for this step. Let it
		# release the boot at the normal phase instead of planting it again.
		foot.anchor = step.anchor
		foot.anchor.y = feet.terrain_height(beach, step.anchor)
		foot.anchor_yaw = step.heading
		foot.normal = step.normal
		foot.planted = true
		foot.recovery = 0.
		foot.weight = maxf(foot.weight, smoothstep(0., .095, p))


func pose(delta: float, velocity: Vector3, beach: Beach, ocean: Ocean) -> void:
	var speed := velocity.slide(Vector3.UP).length()
	var effort := smoothstep(.09, 1.08, depth)
	var wet_weight := smoothstep(.002, .96, weight)
	pose_torso(effort, wet_weight, speed)

	var world := rig.global_transform
	var inverse := world.affine_inverse()
	var yaw := world.basis.get_euler().y
	var root_position := world.origin
	ocean.wading_wake(Vector2(root_position.x, root_position.z), velocity, depth, weight)
	var targets: Array[Transform3D] = []
	var required_drop := 0.
	for i in steps.size():
		var foot := feet.feet[i]
		var ankle := world * rig.get_bone_global_pose(foot.ankle)
		var p := fposmod(phase + .5 * i, 1.)
		var target := foot_target(i, p, effort, speed, yaw, root_position, ankle, beach, delta)
		var mixed_ankle := inverse * ankle.origin.lerp(target.origin, wet_weight)
		var lane_limit := lerpf(.047, .071, wet_weight)
		mixed_ankle.x = foot.lane * maxf(lane_limit, mixed_ankle.x * foot.lane)
		targets.append(Transform3D(ankle.basis.orthonormalized().slerp(target.basis, wet_weight), world * mixed_ankle))
		var hip := world * rig.get_bone_global_pose(foot.thigh).origin
		var gap := hip - targets[i].origin
		var reach := foot.thigh_length + foot.shin_length - .012
		var vertical := sqrt(maxf(.03, reach * reach - gap.x * gap.x - gap.z * gap.z))
		required_drop = maxf(required_drop, gap.y - vertical)

	drop = maxf(required_drop, move_toward(drop, required_drop, delta * .32))
	move_pelvis(inverse.basis * Vector3.DOWN * minf(.11, drop) * wet_weight)
	for i in steps.size():
		var foot := feet.feet[i]
		var target := targets[i]
		feet.solve(foot, inverse * target.origin, inverse.basis * target.basis, 1. - wet_weight)
		var toes := rig.get_bone_rest(foot.toe).basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(foot.toe, rig.get_bone_pose_rotation(foot.toe).slerp(toes, wet_weight))


func emit_steps(delta: float, velocity: Vector3, beach: Beach, ocean: Ocean) -> void:
	for i in steps.size():
		step_effect(i, delta, velocity, beach, ocean)


func move_pelvis(offset: Vector3) -> void:
	var parent := rig.get_bone_parent(gait.hips)
	var correction := rig.get_bone_global_pose(parent).basis.inverse() * offset
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + correction)


func support_load(p: float) -> float:
	return smoothstep(.015, .23, p) * (1. - smoothstep(duty - .21, duty - .025, p))


func pose_torso(effort: float, blend: float, speed: float) -> void:
	# Shift onto the stance foot, then let the rib cage follow. This keeps
	# the upper body in time with the same contacts used by the leg solver.
	var load_side := support_load(phase) - support_load(fposmod(phase + .5, 1.))
	var chest_phase := fposmod(phase - .062, 1.)
	var chest_side := support_load(chest_phase) - support_load(fposmod(chest_phase + .5, 1.))
	var step_time := fposmod(phase, .5)
	# Absorb the landing and unroll through the stance without a flat hold
	# between the two. The peak moves later than the instant of contact.
	var receive := .5 + .5 * cos(2. * TAU * (step_time - .085))
	var push := .5 + .5 * cos(2. * TAU * (step_time - .335))
	var movement := smoothstep(.055, .49, speed)
	var rhythm := movement * blend
	var run_effort := run_blend * smoothstep(.20, .85, speed)
	var hip_turn := cos(TAU * (phase - .075))
	var shoulder_turn := cos(TAU * (phase - .14))
	var standing := gait.rest[gait.hips]
	var height := .036 + .016 * effort + movement * (.016 * receive - .009 * push)
	var lateral := lerpf(.030, .039, effort) * load_side * movement
	var advance := .015 + .013 * effort + movement * (.009 * receive - .006 * push)
	var water_pelvis := standing + Vector3(lateral, -height, advance)
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips).lerp(water_pelvis, blend))

	for bone in [gait.hips, gait.spine, gait.chest, gait.head]:
		rig.set_bone_pose_rotation(bone, rig.get_bone_pose_rotation(bone).slerp(gait.repose.rotations[bone], blend))
	var flex := (.035 * receive - .021 * push) * rhythm
	gait.rotate_spine(gait.hips, -.013 * receive * rhythm, .057 * hip_turn * rhythm, -.020 * load_side * rhythm)
	gait.rotate_spine(gait.spine, deg_to_rad(4. + 6.2 * effort + 3.2 * run_effort) * blend + .59 * flex,
			-.039 * shoulder_turn * rhythm, -.025 * chest_side * rhythm)
	gait.rotate_spine(gait.chest, deg_to_rad(1.7 + 2.8 * effort) * blend + .58 * flex,
			-.133 * shoulder_turn * rhythm, -.029 * chest_side * rhythm)
	gait.rotate_spine(gait.head, deg_to_rad(-3.5 - 2.8 * effort) * blend - .53 * flex,
			.062 * shoulder_turn * rhythm, .039 * chest_side * rhythm)

	for i in arm_bones.size():
		var bone := arm_bones[i]
		var side := 1. if i < 4 else -1.
		var joint := i % 4
		var cycle := TAU * phase - .14 - .29 * joint
		var swing := side * (cos(cycle) + .08 * sin(cycle * 2. + .4)) * movement
		var degrees := Vector3.ZERO
		match joint:
			0: degrees = Vector3(.9 * swing, -1.9 * side * swing, side * (1.3 - 1.5 * swing))
			1: degrees = Vector3(-3.2 + swing * (lerpf(16., 12., effort) + 6.1 * run_effort), side * .7, side * (4.1 + 2.9 * effort + 1.7 * swing))
			2: degrees = Vector3(-8.0 - 7.8 * effort - 6.2 * swing - 7.7 * run_effort, side * (1.8 + .7 * swing), 0.)
			3: degrees = Vector3(1.2 + 2.2 * swing, side * 1.0, -side * 1.6)
		var axes := arm_axes[i]
		var offset := axes * Basis.from_euler(degrees * (PI / 180.)) * axes.inverse()
		# Retain a little of the recorded elbow and shoulder follow-through.
		var recorded := gait.clip_rotation(gait.walk, bone, phase).slerp(
				gait.clip_rotation(gait.run, bone, phase), .70 * run_effort)
		var relaxed := gait.repose.rotations[bone].slerp(recorded,
				lerpf(.24, .52, run_effort) * movement * (1. - .33 * effort))
		var water_arm := relaxed * offset.get_rotation_quaternion()
		rig.set_bone_pose_rotation(bone, rig.get_bone_pose_rotation(bone).slerp(water_arm, blend))


func foot_target(index: int, p: float, effort: float, speed: float, yaw: float,
		root_position: Vector3, ankle: Transform3D, beach: Beach, delta: float) -> Transform3D:
	var foot := feet.feet[index]
	var step := steps[index]
	var facing := Basis(Vector3.UP, yaw)
	var lane := Vector3(foot.lane * (.113 + .023 * effort), 0., 0.)
	var lead := stride * duty * .5 + .018
	var moving := p >= duty
	var progressed := clampf((p - duty) / (1. - duty), 0., 1.)
	# Placement is predicted at the end of swing. Follow steering during
	# swing and hold the anchor in world space throughout weight bearing.
	var landing := root_position + facing * (lane + Vector3.BACK * (lead + (1. - progressed) * stride * (1. - duty)))
	if not step.initialized:
		step.initialized = true
		step.previous_phase = p
		step.anchor = ankle.origin
		step.departure = ankle.origin
		step.landing = landing
		step.heading = yaw
		step.has_sole = false
		step.splashed = true
	elif moving and step.previous_phase < duty:
		step.departure = step.anchor
		step.landing = landing
		step.splashed = false
	elif p < step.previous_phase:
		step.anchor = step.landing
		step.heading = yaw
	if moving:
		step.landing = step.landing.lerp(landing, 1.0 - exp(-delta * 15.))

	var pitch_off := lerpf(.28, .19, effort)
	var pitch_on := lerpf(-.115, -.063, effort)
	var pitch := pitch_on * (1. - smoothstep(0., .16, p)) + pitch_off * smoothstep(duty - .19, duty, p)
	var heel_pivot := 1. - smoothstep(0., .18, p)
	var toe_pivot := smoothstep(duty - .19, duty, p)
	var lift := 0.
	var point := step.anchor
	if moving:
		var sweep := smoothstep(0., 1., progressed)
		var arc := sin(PI * progressed)
		point = step.departure.lerp(step.landing, sweep)
		point += facing.x * (.021 * foot.lane * arc * arc)
		lift = arc * arc * (lerpf(.041, .066, effort) + .02 * run_blend) * smoothstep(.045, .49, speed)
		pitch = lerpf(pitch_off, pitch_on, smoothstep(.025, .87, progressed))
		toe_pivot = 1. - smoothstep(0., .24, progressed)
		heel_pivot = smoothstep(.76, 1., progressed)

	# On a turn, keep the boots in their own lanes and ease the free boot
	# from the old planted heading into the direction of its next contact.
	var local := facing.inverse() * (point - root_position)
	local.x = foot.lane * clampf(local.x * foot.lane, .072, .245)
	local.z = clampf(local.z, -.43, .46)
	point = root_position + facing * local
	feet.sample_prop(foot, beach, point, delta)
	var normal := foot.plane_normal if foot.on_prop else feet.terrain_normal(beach, point)
	step.normal = step.normal.slerp(normal, 1. - exp(-17. * delta))
	var heading_lock := 1. - smoothstep(0., .58, absf(angle_difference(yaw, step.heading)))
	if moving:
		heading_lock *= 1. - smoothstep(.04, .78, progressed)
	var heading := lerp_angle(yaw, step.heading, heading_lock)
	var rest := rig.get_bone_global_rest(foot.ankle).basis.orthonormalized()
	var sole := Basis(Quaternion(Vector3.UP, step.normal)) * Basis(Vector3.UP, heading + .065 * foot.lane)
	var rotation := sole * Basis(Vector3.RIGHT, pitch) * rest
	var toe := rig.get_bone_rest(foot.toe) * foot.tip_local
	# Roll around the part of the sole that still bears weight. In particular
	# the toe stays planted as the heel comes up on the last part of support.
	var flat := sole * rest
	var pivot := foot.heel_local * heel_pivot + toe * toe_pivot
	var correction := flat * pivot - rotation * pivot
	point.x += correction.x
	point.z += correction.z
	point.y = feet.supported_height(foot, beach, point, rotation * foot.heel_local, rotation * toe) + lift
	step.previous_phase = p
	return Transform3D(rotation, point)


func step_effect(index: int, delta: float, velocity: Vector3, beach: Beach, ocean: Ocean) -> void:
	var step := steps[index]
	var foot := feet.feet[index]
	var world := rig.global_transform
	var toe := (world * rig.get_bone_global_pose(foot.toe)) * foot.tip_local
	var heel := (world * rig.get_bone_global_pose(foot.ankle)) * foot.heel_local
	var sole := heel.lerp(toe, .55)
	sole.y = minf(heel.y, toe.y)
	var prior := step.previous_sole
	step.previous_sole = sole
	if not step.has_sole:
		step.has_sole = true
		return
	if step.splashed or weight < .16 or velocity.slide(Vector3.UP).length_squared() < .0324:
		return

	var p := step.previous_phase
	var planting := p < .13
	var descending := p >= lerpf(duty, 1., .53) and prior.y > sole.y + .001
	if not planting and not descending:
		return
	var point := Vector2(sole.x, sole.z)
	var surface := ocean.surface(point)
	var column := surface - beach.surface(point)
	var crossing := descending and prior.y >= surface and sole.y <= surface
	var loading := planting and sole.y < surface + .008
	if column > MIN_WET and (crossing or loading):
		var foot_velocity := (sole - prior) / delta
		foot_velocity.y = maxf(-.76, foot_velocity.y)
		ocean.foot_impact(point, velocity, column, foot_velocity)
		step.splashed = true
