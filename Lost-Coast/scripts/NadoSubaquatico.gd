extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const SurfaceStroke := preload("res://scripts/NadoDeSuperficie.gd")

var gait: Gait
var feet: Feet
var strokes: SurfaceStroke
var rig: Skeleton3D
var joints := PackedInt32Array()
var previous: Array[Quaternion] = []
var weight := 0.0
var bearing := 0.0
var trim := PI * .5
var bank := 0.0
var effort := 0.0
var phase := .08
var bubble_delay := .36


func _init(controller: Gait, support: Feet, surface_strokes: SurfaceStroke) -> void:
	gait = controller
	feet = support
	strokes = surface_strokes
	rig = controller.skeleton
	joints = surface_strokes.bones
	previous.resize(joints.size())


func reset() -> void:
	weight = 0.0
	effort = 0.0
	bank = 0.0
	trim = PI * .5
	phase = .08
	bubble_delay = .36


func drive(delta: float, blend: float, planar: Vector3, lift: float, depth_velocity: float,
		velocity: Vector3, yaw: float) -> Vector3:
	if weight <= .001:
		if blend <= .001:
			return velocity
		bearing = yaw
	weight = lerpf(weight, blend, 1.0 - exp(-7.0 * delta))
	if blend <= .001 and weight < .001:
		reset()
		return velocity
	var input_strength := planar.length()
	var yaw_error := 0.0
	if input_strength > .04:
		var target_bearing := atan2(planar.x, planar.z)
		yaw_error = angle_difference(bearing, target_bearing)
		bearing = rotate_toward(bearing, target_bearing, 2.65 * delta)
	var turn := clampf(yaw_error * .26, -.27, .27) * input_strength
	bank = lerpf(bank, turn, 1.0 - exp(-5.5 * delta))
	var depth_input := lift * clampf(depth_velocity * signf(lift) / .72, 0.0, 1.0)
	var forward := Vector3(sin(bearing), 0.0, cos(bearing))
	var demand := Vector3(forward.x * input_strength, depth_input, forward.z * input_strength).limit_length()
	var amount := demand.length()
	effort = lerpf(effort, amount, 1.0 - exp(-5.2 * delta))
	phase = fposmod(phase + delta * lerpf(.51, 1.14, effort), 1.0)
	var speed := velocity.length()
	var drag := .48 + .37 * speed
	var aligned := lerpf(.45 + .55 * maxf(0.0, cos(yaw_error)), 1.0, absf(demand.y))
	# Keep moving between power strokes. Drag and the lower recovery force carry the glide.
	var kick := absf(sin(TAU * phase * 2.0))
	var thrust := (2.05 + 4.15 * arm_pressure(phase) + 1.8 * kick * kick) * effort * aligned
	var result := velocity * exp(-drag * delta) + demand * thrust * delta
	var hold := 1.0 - smoothstep(.06, .58, absf(depth_input))
	result.y += ((depth_velocity - velocity.y) * 3.1 * hold + .20 * absf(depth_input)) * delta
	var horizontal_speed := velocity.slide(Vector3.UP).length()
	var path_pitch := atan2(demand.y * .73 + velocity.y * .22, .88 + horizontal_speed * .30)
	trim = lerpf(trim, clampf(PI * .5 - path_pitch, .75, 2.28), 1.0 - exp(-5.1 * delta))
	return result


func pose() -> void:
	if weight <= .001:
		return
	for i in joints.size():
		var bone := joints[i]
		previous[i] = rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var previous_hips := rig.get_bone_pose_position(gait.hips)
	var press := arm_pressure(phase) * effort
	var hips := previous_hips
	hips.y += .025 * (press - .22 * effort)
	rig.set_bone_pose_position(gait.hips, hips)
	var body := Basis(Vector3.RIGHT, trim)
	var forward := body * Vector3.UP
	var dorsal := forward.cross(Vector3.RIGHT)
	rotate(gait.hips, Basis(forward, bank) * body)
	rotate(gait.spine, Basis(Vector3.RIGHT, -.035 - .095 * press))
	rotate(gait.chest, Basis(forward, -.32 * bank) * Basis(Vector3.RIGHT, -.06 * press))
	rotate(gait.head, Basis(Vector3.RIGHT, -.17 - .08 * press))
	for i in strokes.arms.size():
		var side := 1.0 if i == 0 else -1.0
		var cycle := fposmod(phase - .028 * i, 1.0)
		stroke_arm(strokes.arms[i], side, cycle, forward, dorsal)
	for i in feet.feet.size():
		var foot := feet.feet[i]
		var beat := TAU * phase * 2.0 + i * PI
		var amplitude := lerpf(.045, .235, effort)
		var knee := smoothstep(-.48, .91, -sin(beat - .53))
		# The thigh leads; knee bend and the ankle follow the kick with a delay.
		rotate(foot.thigh, Basis(Vector3.RIGHT, -.055 + amplitude * sin(beat)))
		rotate(foot.shin, Basis(Vector3.RIGHT, .08 + (.10 + .24 * effort) * knee))
		rotate(foot.ankle, Basis(Vector3.RIGHT, .36 + .19 * effort * sin(beat - 1.05)))
		rotate(foot.toe, Basis(Vector3.RIGHT, .05 * effort * sin(beat - 1.23)))
	for i in joints.size():
		var bone := joints[i]
		rig.set_bone_pose_rotation(bone, previous[i].slerp(rig.get_bone_pose_rotation(bone), weight))
	rig.set_bone_pose_position(gait.hips, previous_hips.lerp(hips, weight))


func stroke_arm(arm: SurfaceStroke.Arm, side: float, cycle: float, forward: Vector3, dorsal: Vector3) -> void:
	var catch := smoothstep(.08, .30, cycle)
	var pull := smoothstep(.27, .58, cycle)
	var recovery := smoothstep(.61, 1.0, cycle)
	var pressure := arm_pressure(cycle) * effort
	var reach := forward * .45 + Vector3.RIGHT * side * .042 - dorsal * .072
	var loaded := forward * .28 + Vector3.RIGHT * side * .25 - dorsal * .15
	var sweep := forward * -.31 + Vector3.RIGHT * side * .16 - dorsal * .088
	var scull := forward * .14 + Vector3.RIGHT * side * (.23 + .034 * sin(TAU * cycle)) - dorsal * .29
	var wrist := reach.lerp(loaded, catch).lerp(sweep, pull).lerp(reach, recovery)
	wrist -= dorsal * (.11 * sin(PI * recovery))
	wrist = scull.lerp(wrist, smoothstep(.06, .79, effort))
	rotate(arm.collar, Basis(forward, side * (.055 + .09 * pressure)))
	var axis := wrist.normalized()
	var reach_limit := arm.length_upper + arm.length_lower - .014
	var distance := clampf(wrist.length(), .18, reach_limit)
	var along := (arm.length_upper ** 2 - arm.length_lower ** 2 + distance ** 2) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, arm.length_upper ** 2 - along ** 2))
	var elbow_plane := (Vector3.RIGHT * side + dorsal * .56 - forward * .22).slide(axis).normalized()
	var elbow := axis * along + elbow_plane * bend
	var forearm := (axis * distance - elbow).normalized()
	var hinge := elbow.normalized().cross(forearm).normalized()
	var thumb := hinge.rotated(forearm, arm.neutral_pronation + side * .28 * pressure)
	strokes.orient(arm.upper, strokes.palm_frame(elbow, hinge) * arm.upper_frame.inverse())
	strokes.orient(arm.lower, strokes.palm_frame(forearm, thumb) * arm.lower_frame.inverse())
	strokes.orient(arm.hand, strokes.palm_frame(forearm.lerp(-dorsal, .12 * pressure), thumb) * arm.palm.inverse())


func arm_pressure(cycle: float) -> float:
	return smoothstep(.22, .40, cycle) * (1.0 - smoothstep(.48, .63, cycle))


func take_bubble(delta: float) -> bool:
	if weight < .65 or effort < .24:
		return false
	bubble_delay -= delta
	if bubble_delay > 0.0 or arm_pressure(phase) < .5:
		return false
	bubble_delay = .82
	return true


func rotate(bone: int, rotation: Basis) -> void:
	strokes.orient(bone, rotation * rig.get_bone_global_pose(bone).basis)
