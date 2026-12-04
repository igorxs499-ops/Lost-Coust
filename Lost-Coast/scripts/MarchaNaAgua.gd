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
	var previous_phase := 0.0
	var initialized := false
	var splashed := false
	var previous_sole := INF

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


func _init(base: Gait, support: Support) -> void:
	gait = base
	feet = support
	rig = gait.skeleton
	for side in [".L", ".R"]:
		for part in ["UpperArm", "Forearm", "Hand"]:
			var bone := rig.find_bone(part + side)
			arm_bones.append(bone)
			arm_axes.append(rig.get_bone_global_rest(bone).basis.orthonormalized().inverse())


func reset() -> void:
	depth = 0.0
	weight = 0.0
	drop = 0.0
	clear_steps()


func clear_steps() -> void:
	for step in steps:
		step.initialized = false
		step.previous_sole = INF


static func speed_fraction(immersion: float) -> float:
	for i in range(1, DEPTH.size()):
		if immersion <= DEPTH[i]:
			var t := inverse_lerp(float(DEPTH[i - 1]), float(DEPTH[i]), maxf(0., immersion))
			return lerpf(SPEED[i - 1], SPEED[i], t)
	return SPEED.back()


func sample(delta: float, immersion: float) -> void:
	depth = lerpf(depth, clampf(immersion, 0., 1.16), 1.0 - exp(-delta * 9.))
	if depth < .002 and immersion <= 0.:
		depth = 0.


func regulate_speed(dry_speed: float) -> float:
	var walk := lerpf(dry_speed, Gait.WALK_SPEED, smoothstep(MIN_WET, .16, depth))
	return walk * speed_fraction(depth)


# The submerged legs present a growing frontal area. Integrate quadratic
# drag relative to the current with a stable implicit step.
func resistance(horizontal: Vector3, target: Vector3, current: Vector3, delta: float) -> Vector3:
	var wet := smoothstep(MIN_WET, .18, depth)
	var frontal_area := (.24 * depth + .12 * maxf(0., depth - .55)) * wet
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


func pose(delta: float, travel: float, velocity: Vector3, beach: Beach, ocean: Ocean) -> void:
	var speed := velocity.slide(Vector3.UP).length()
	var requested := smoothstep(MIN_WET, .16, depth) * smoothstep(.035, .24, speed)
	var entering := weight <= .002
	weight = lerpf(weight, requested, 1. - exp(-delta * (10. if requested > weight else 8.)))
	if weight <= .002:
		drop = 0.
		clear_steps()
		return

	var effort := smoothstep(.09, 1.08, depth)
	var wet_weight := smoothstep(.002, .96, weight)
	stride = lerpf(1.31, .91, effort) * lerpf(.52, 1., smoothstep(.12, .65, speed))
	duty = lerpf(.61, .69, effort)
	if entering:
		phase = gait.step_phase
	phase = fposmod(phase + travel / stride, 1.)
	pose_torso(effort, wet_weight)

	var world := rig.global_transform
	var inverse := world.affine_inverse()
	var yaw := world.basis.get_euler().y
	var root_position := world.origin
	var targets: Array[Transform3D] = []
	var required_drop := 0.
	for i in steps.size():
		var foot := feet.feet[i]
		var ankle := world * rig.get_bone_global_pose(foot.ankle)
		var p := fposmod(phase + .5 * i, 1.)
		var target := foot_target(i, p, effort, speed, yaw, root_position, ankle, beach, delta)
		targets.append(Transform3D(ankle.basis.orthonormalized().slerp(target.basis, wet_weight),
				ankle.origin.lerp(target.origin, wet_weight)))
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
		step_effect(i, velocity, weight, beach, ocean)


func move_pelvis(offset: Vector3) -> void:
	var parent := rig.get_bone_parent(gait.hips)
	var correction := rig.get_bone_global_pose(parent).basis.inverse() * offset
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + correction)


func pose_torso(effort: float, blend: float) -> void:
	var balance := sin(TAU * phase - .42)
	var compression := .5 + .5 * cos(2. * TAU * (phase - .045))
	var standing := gait.rest[gait.hips]
	var height := .023 + .017 * effort + .013 * compression
	var lateral := .026 * balance
	var water_pelvis := standing + Vector3(lateral, -height, .012 + .014 * effort)
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips).lerp(water_pelvis, blend))

	for bone in [gait.spine, gait.chest, gait.head]:
		rig.set_bone_pose_rotation(bone, rig.get_bone_pose_rotation(bone).slerp(gait.repose.rotations[bone], blend))
	gait.rotate_spine(gait.spine, deg_to_rad(4. + 5. * effort) * blend, balance * .030 * blend, -balance * .025 * blend)
	gait.rotate_spine(gait.chest, deg_to_rad(2. + 2. * effort) * blend, -balance * .095 * blend, balance * .030 * blend)
	gait.rotate_spine(gait.head, deg_to_rad(-4. - 2. * effort) * blend, balance * .02 * blend, 0.)
	for i in arm_bones.size():
		var bone := arm_bones[i]
		var side := 1. if i < 3 else -1.
		var swing := side * sin(TAU * phase + .42)
		var degrees := Vector3.ZERO
		match i % 3:
			0: degrees = Vector3(-4. + swing * lerpf(15., 10., effort), 0., side * (6. + 5. * effort))
			1: degrees = Vector3(-10. - 12. * effort - 6. * swing, side * 3., 0.)
			2: degrees = Vector3(2. + 4. * swing, side * 2., -side * 3.)
		var axes := arm_axes[i]
		var offset := axes * Basis.from_euler(degrees * (PI / 180.)) * axes.inverse()
		var water_arm := gait.repose.rotations[bone] * offset.get_rotation_quaternion()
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
		step.previous_sole = INF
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

	var pitch := 0.
	var lift := 0.
	var point := step.anchor
	if moving:
		var sweep := smoothstep(0., 1., progressed)
		point = step.departure.lerp(step.landing, sweep)
		lift = pow(sin(PI * progressed), 1.5) * lerpf(.085, .245, effort) * smoothstep(.045, .50, speed)
		pitch = lerpf(.22, -.17, smoothstep(.02, .76, progressed)) + .15 * smoothstep(.83, 1., progressed)
	else:
		pitch = -.02 * (1. - smoothstep(0., .13, p)) + .22 * smoothstep(duty - .13, duty, p)

	# Cross-steps during sharp turns would twist the knee. Keep a planted
	# contact until it reaches the inside edge of its own leg's lane.
	var local := facing.inverse() * (point - root_position)
	local.x = foot.lane * clampf(local.x * foot.lane, .072, .245)
	local.z = clampf(local.z, -.43, .46)
	point = root_position + facing * local
	feet.sample_prop(foot, beach, point, delta)
	var normal := foot.plane_normal if foot.on_prop else feet.terrain_normal(beach, point)
	var heading := lerp_angle(yaw, step.heading, (1. - smoothstep(0., .58, absf(angle_difference(yaw, step.heading)))) * float(not moving))
	var rest := rig.get_bone_global_rest(foot.ankle).basis.orthonormalized()
	var sole := Basis(Quaternion(Vector3.UP, normal)) * Basis(Vector3.UP, heading + .065 * foot.lane)
	var rotation := sole * Basis(Vector3.RIGHT, pitch) * rest
	var heel := rotation * foot.heel_local
	var toe := rig.get_bone_rest(foot.toe) * foot.tip_local
	point.y = feet.supported_height(foot, beach, point, heel, rotation * toe) + lift
	step.previous_phase = p
	return Transform3D(rotation, point)


func step_effect(index: int, velocity: Vector3, blend: float, beach: Beach, ocean: Ocean) -> void:
	var step := steps[index]
	var foot := feet.feet[index]
	var world := rig.global_transform
	var ankle := world * rig.get_bone_global_pose(foot.ankle)
	var toe := (world * rig.get_bone_global_pose(foot.toe)) * foot.tip_local
	var heel := ankle * foot.heel_local
	var point := Vector2(ankle.origin.x, ankle.origin.z)
	var surface := ocean.surface(point)
	var cover := surface - minf(toe.y, heel.y)
	var water_column := surface - beach.surface(point)
	var entry := step.previous_sole < 0. and cover >= 0.
	var plant := step.previous_phase < .12 and cover > -.012
	if not step.splashed and blend > .25 and water_column > MIN_WET and velocity.slide(Vector3.UP).length_squared() > .0484 and (entry or plant):
		var down := clampf((cover - step.previous_sole) * Engine.physics_ticks_per_second, 0., 1.7)
		ocean.foot_impact(point, velocity, water_column, down)
		step.splashed = true
	step.previous_sole = cover
