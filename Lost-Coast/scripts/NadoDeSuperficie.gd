extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const WRIST_TIMES := [0., .15, .33, .50, .61, .75, .90]
# Outward distance from the shoulder, height relative to the water, and fore-aft reach.
const WRIST_PATH := [Vector3(.018, .016, .492), Vector3(.067, -.142, .369),
		Vector3(.088, -.30, .13), Vector3(.101, -.225, -.20), Vector3(.13, -.066, -.35),
		Vector3(.231, .202, -.17), Vector3(.139, .178, .245)]

class Arm:
	var collar: int
	var upper: int
	var lower: int
	var hand: int
	var fingers: int
	var length_upper: float
	var length_lower: float
	var palm: Basis
	var upper_frame: Basis
	var lower_frame: Basis
	var neutral_pronation: float

var gait: Gait
var support: Feet
var rig: Skeleton3D
var arms: Array[Arm] = []
var bones := PackedInt32Array()
var previous: Array[Quaternion] = []
var phase := .24
var last_phase := .24
var weight := 0.0
var bearing := 0.0
var breath := 0.0
var push := 0.0
var steering := 0.0
var waterline := 0.0
var waterline_ready := false
var surface_strokes := PackedVector3Array()


func _init(controller: Gait, feet: Feet) -> void:
	gait = controller
	support = feet
	rig = gait.skeleton
	bones = PackedInt32Array([gait.hips, gait.spine, gait.chest, gait.head])
	for suffix: String in [".L", ".R"]:
		var arm := Arm.new()
		arm.collar = rig.find_bone("Clavicle" + suffix)
		arm.upper = rig.find_bone("UpperArm" + suffix)
		arm.lower = rig.find_bone("Forearm" + suffix)
		arm.hand = rig.find_bone("Hand" + suffix)
		arm.fingers = rig.find_bone("Fingers" + suffix)
		var wrist := rig.get_bone_global_rest(arm.hand)
		var hand_local := wrist.affine_inverse()
		var finger_axis := hand_local * rig.get_bone_global_rest(arm.fingers).origin
		var thumb_axis := hand_local * rig.get_bone_global_rest(rig.find_bone("Thumb" + suffix)).origin
		arm.palm = palm_frame(finger_axis, thumb_axis)
		var shoulder := rig.get_bone_global_rest(arm.upper)
		var elbow := rig.get_bone_global_rest(arm.lower)
		var upper_axis := elbow.origin - shoulder.origin
		var lower_axis := wrist.origin - elbow.origin
		var hinge := upper_axis.normalized().cross(lower_axis.normalized()).normalized()
		var thumb := (wrist.basis * arm.palm.y).slide(lower_axis.normalized()).normalized()
		arm.length_upper = upper_axis.length()
		arm.length_lower = lower_axis.length()
		arm.upper_frame = shoulder.basis.inverse() * palm_frame(upper_axis, hinge)
		arm.lower_frame = elbow.basis.inverse() * palm_frame(lower_axis, thumb)
		arm.neutral_pronation = hinge.signed_angle_to(thumb, lower_axis.normalized())
		arms.append(arm)
		bones.append_array(PackedInt32Array([arm.collar, arm.upper, arm.lower, arm.hand]))
	for foot in support.feet:
		bones.append_array(PackedInt32Array([foot.thigh, foot.shin, foot.ankle, foot.toe]))
	previous.resize(bones.size())


func reset() -> void:
	phase = .24
	last_phase = phase
	weight = 0.
	breath = 0.
	push = 0.
	steering = 0.
	waterline_ready = false
	surface_strokes.clear()


func drive(delta: float, direction: Vector3, motion: Vector3, surface: float, yaw: float, power := 1.0) -> Vector3:
	if surface <= .001:
		reset()
		return motion
	var speed := motion.length()
	var input := direction.length()
	var request := clampf(inverse_lerp(.085, .94, input), 0., 1.)
	var glide := smoothstep(.09, 1.48, speed) * .91
	var target := maxf(request, glide) * surface
	if weight <= .001:
		bearing = yaw
		phase = .24
		waterline_ready = false
	weight = move_toward(weight, target, delta / (.62 if target > weight else .51))
	if target <= .001 and weight <= .001:
		return motion.move_toward(Vector3.ZERO, .6 * delta)
	var difference := 0.0
	if input > .085:
		var wanted := atan2(direction.x, direction.z)
		difference = angle_difference(bearing, wanted)
		bearing = rotate_toward(bearing, wanted, lerpf(4.35, 2.45, smoothstep(.25, 2.65, speed)) * delta)
	steering = lerpf(steering, clampf(difference * .17, -.16, .16), 1. - exp(-6. * delta))
	var heading := Vector3(sin(bearing), 0., cos(bearing))
	var aligned := smoothstep(-.13, .91, heading.dot(direction / maxf(.001, input)))
	var cadence := lerpf(.43, .72, smoothstep(.18, 2.45, speed))
	last_phase = phase
	phase = fposmod(phase + delta * cadence, 3.0)
	var left := fposmod(phase, 1.0)
	var right := fposmod(phase + .5, 1.0)
	push = pressure(left) + pressure(right)
	var load := maxf(.18, request * .68)
	var effort := request * aligned * smoothstep(0., load, weight)
	var drag := .44 * speed + .61 * speed * speed
	var braking := 1.0 - smoothstep(.085, .20, input)
	var drag_force := drag + .69 * braking + 1.5 * request * (1.0 - aligned)
	var slowed := motion.move_toward(Vector3.ZERO, drag_force * delta)
	var along := heading * slowed.dot(heading)
	var lateral := (slowed - along) * exp(-lerpf(.15, 3.5, request) * delta)
	return (along + lateral + heading * (5.75 * effort * push * power * delta)).limit_length(2.82)


func pressure(stroke: float) -> float:
	# The hand loads after the catch and unloads before it leaves the water.
	return smoothstep(.10, .265, stroke) * (1.0 - smoothstep(.51, .65, stroke))


func pose(delta: float, water_height: float, waves: Vector2, speed: float) -> void:
	surface_strokes.clear()
	if weight <= .001:
		breath = 0.
		return
	for i in bones.size():
		var bone := bones[i]
		previous[i] = rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var old_hips := rig.get_bone_pose_position(gait.hips)
	var measure := rig.to_local(Vector3(rig.global_position.x, water_height, rig.global_position.z)).y
	waterline = lerpf(waterline, measure, 1. - exp(-12. * delta)) if waterline_ready else measure
	waterline_ready = true
	var since_breath := fposmod(phase - .755 + .75, 1.5) - .75
	var breath_side := 1.0 if posmod(floori((phase - .755 + .75) / 1.5), 2) == 0 else -1.0
	breath = smoothstep(-.22, -.065, since_breath) * (1.0 - smoothstep(.082, .23, since_breath))
	var rhythmic_roll := sin(TAU * (phase - .52))
	var hip_roll := rhythmic_roll * .090 - steering * .39
	var trim := lerpf(1.23, 1.39, smoothstep(.4, 2.5, speed)) - atan(waves.x) * .29
	var tilt := Basis(Vector3.RIGHT, trim)
	var axis := tilt * Vector3.UP
	var hips := gait.rest[gait.hips]
	hips.y = .71 + .013 * cos(TAU * (phase * 2.0 - .12)) + .021 * breath
	rig.set_bone_pose_position(gait.hips, hips)
	rotate(gait.hips, Basis(Vector3.BACK, atan(waves.y) * .28) * tilt * Basis(Vector3.UP, hip_roll))
	rotate(gait.spine, Basis(axis, rhythmic_roll * .055) * Basis(Vector3.RIGHT, -.072))
	rotate(gait.chest, Basis(axis, rhythmic_roll * .166) * Basis(Vector3.RIGHT, -.049 * breath))
	rotate(gait.head, Basis(Vector3.UP, breath_side * .28 * breath + steering * .74)
			* Basis(axis, breath_side * .53 * breath - rhythmic_roll * .21)
			* Basis(Vector3.RIGHT, -.37 - .25 * breath))
	lift_gaze(deg_to_rad(lerpf(4.0, 1.0, breath)), deg_to_rad(79.0))
	for i in arms.size():
		var stroke := fposmod(phase + .5 * i, 1.0)
		stroke_arm(arms[i], 1.0 if i == 0 else -1.0, stroke)
		# The leading hand breaks the surface before the catch bears load.
		if weight > .67 and speed > .55 and stroke >= .09 and fposmod(last_phase + .5 * i, 1.0) < .09:
			var arm := arms[i]
			var palm := rig.get_bone_global_pose(arm.hand).origin.lerp(rig.get_bone_global_pose(arm.fingers).origin, .60)
			if absf(palm.y - waterline) < .30:
				surface_strokes.append(rig.to_global(palm))
	for i in support.feet.size():
		var foot := support.feet[i]
		var beat := TAU * (phase * 3.0 + .5 * i)
		var accent := .68 + .24 * cos(TAU * (phase + .5 * i - .12))
		rotate(foot.thigh, Basis(Vector3.RIGHT, -.051 + .121 * sin(beat) * accent))
		rotate(foot.shin, Basis(Vector3.RIGHT, .072 + .071 * (.5 + .5 * sin(beat - .83)) * accent))
		rotate(foot.ankle, Basis(Vector3.RIGHT, .60 + .104 * sin(beat - 1.18) * accent))
		rotate(foot.toe, Basis(Vector3.RIGHT, .037 + .034 * sin(beat - 1.30)))
	for i in bones.size():
		var bone := bones[i]
		rig.set_bone_pose_rotation(bone, previous[i].slerp(rig.get_bone_pose_rotation(bone), weight))
	rig.set_bone_pose_position(gait.hips, old_hips.lerp(hips, weight))


func stroke_arm(arm: Arm, side: float, stroke: float) -> void:
	var recovery := smoothstep(.56, .72, stroke) * (1.0 - smoothstep(.88, 1.0, stroke))
	var reach_ahead := cos(TAU * (stroke + .06))
	rotate(arm.collar, Basis(Vector3.UP, side * .088 * reach_ahead)
			* Basis(Vector3.BACK, side * .071 * recovery))
	var shoulder := rig.get_bone_global_pose(arm.upper).origin
	var point := sample_wrist(stroke)
	var height := clampf(waterline - shoulder.y, -.23, .24)
	var pull_depth := smoothstep(.16, .31, stroke) * (1.0 - smoothstep(.47, .62, stroke))
	var target_y := height + point.y
	target_y = lerpf(target_y, minf(target_y, -.259), pull_depth)
	var ray := Vector3(side * point.x, target_y, point.z)
	var axis := ray.normalized()
	var max_reach := arm.length_upper + arm.length_lower - .014
	var soft_start := max_reach - .08
	var reach := maxf(.18, ray.length())
	if reach > soft_start:
		reach = max_reach - .08 * exp(-(reach - soft_start) / .08)
	var along := (arm.length_upper ** 2 - arm.length_lower ** 2 + reach ** 2) / (2.0 * reach)
	var bend := sqrt(maxf(0., arm.length_upper ** 2 - along ** 2))
	var high_elbow := Vector3.UP.slide(axis).normalized()
	var outside := Vector3(side * lerpf(.63, .41, recovery), 0.0, -.17).slide(axis)
	var elbow := axis * along + (high_elbow + outside).normalized() * bend
	var wrist := axis * reach
	var forearm := (wrist - elbow).normalized()
	var hinge := elbow.normalized().cross(forearm).normalized()
	var press := pressure(stroke)
	var fingers := forearm.slerp(Vector3(side * .08, -.16 - .83 * press, 1.0).normalized(), .13 + .09 * recovery)
	# Keep roll relative to the elbow plane so pronation has no angular seam on recovery.
	var pronation := side * (.28 * press - .26 * recovery)
	var forearm_thumb := hinge.rotated(forearm, arm.neutral_pronation + pronation * .74)
	var thumb := forearm_thumb.rotated(forearm, pronation * .26)
	orient(arm.upper, palm_frame(elbow, hinge) * arm.upper_frame.inverse())
	orient(arm.lower, palm_frame(forearm, forearm_thumb) * arm.lower_frame.inverse())
	orient(arm.hand, palm_frame(fingers, thumb) * arm.palm.inverse())


func sample_wrist(stroke: float) -> Vector3:
	var index := WRIST_TIMES.size() - 1
	while WRIST_TIMES[index] > stroke:
		index -= 1
	var size := WRIST_TIMES.size()
	var prior := posmod(index - 1, size)
	var next := (index + 1) % size
	var after := (index + 2) % size
	var start: float = WRIST_TIMES[index]
	var pre_time: float = WRIST_TIMES[prior] - (1.0 if prior > index else 0.) - start
	var end_time: float = WRIST_TIMES[next] + (1.0 if next < index else 0.) - start
	var post_time: float = WRIST_TIMES[after] + (1.0 if after < index else 0.) - start
	return WRIST_PATH[index].cubic_interpolate_in_time(WRIST_PATH[next], WRIST_PATH[prior],
			WRIST_PATH[after], (stroke - start) / end_time, end_time, pre_time, post_time)


func palm_frame(fingers: Vector3, thumb: Vector3) -> Basis:
	var pointing := fingers.normalized()
	var side := thumb.slide(pointing).normalized()
	return Basis(pointing, side, pointing.cross(side))


func rotate(bone: int, adjustment: Basis) -> void:
	orient(bone, adjustment * rig.get_bone_global_pose(bone).basis)


func lift_gaze(target_pitch: float, extension_limit: float) -> void:
	var head := gait.head
	var neck := rig.get_bone_parent(head)
	var face := (rig.get_bone_global_pose(head).basis * rig.get_bone_global_rest(head).basis.inverse()).z
	var neck_forward := (rig.get_bone_global_pose(neck).basis * rig.get_bone_global_rest(neck).basis.inverse()).z
	var pitch := atan2(face.y, face.z)
	# Respect the neck on steep descents and keep the existing turn for breathing.
	var max_pitch := atan2(neck_forward.y, neck_forward.z) + extension_limit
	var correction := maxf(0.0, minf(target_pitch, max_pitch) - pitch)
	rotate(head, Basis(Vector3.RIGHT, -correction))


func orient(bone: int, orientation: Basis) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis
	rig.set_bone_pose_rotation(bone, (parent.inverse() * orientation).orthonormalized().get_rotation_quaternion())
