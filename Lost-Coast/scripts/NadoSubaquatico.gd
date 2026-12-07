extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const SurfaceStroke := preload("res://scripts/NadoDeSuperficie.gd")

# Wrist relative to the shoulder: outward, below the torso, and forward.
# Reach, open, catch, sweep inward, gather below the chest, and reach forward.
const WRIST_PATH := [
	Vector3(-.065, .082, .462),
	Vector3(.108, .109, .427),
	Vector3(.264, .184, .284),
	Vector3(.179, .248, .133),
	Vector3(-.059, .188, .172),
	Vector3(-.093, .119, .352),
]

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
var stroke_blend := 0.0
var hover_clock := 0.0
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
	stroke_blend = 0.0
	hover_clock = 0.0
	bubble_delay = .36


func drive(delta: float, blend: float, planar: Vector3, lift: float, depth_velocity: float,
		velocity: Vector3, yaw: float, power := 1.0) -> Vector3:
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
		var turn_speed := minf(2.65, 4.2 * absf(yaw_error))
		bearing = rotate_toward(bearing, target_bearing, turn_speed * delta)
	var turn := clampf(yaw_error * .26, -.27, .27) * input_strength
	bank = lerpf(bank, turn, 1.0 - exp(-5.5 * delta))
	var depth_input := lift * clampf(depth_velocity * signf(lift) / .72, 0.0, 1.0)
	var forward := Vector3(sin(bearing), 0.0, cos(bearing))
	var demand := Vector3(forward.x * input_strength, depth_input, forward.z * input_strength).limit_length()
	var amount := demand.length()
	effort = lerpf(effort, amount, 1.0 - exp(-5.2 * delta))
	phase = fposmod(phase + delta * lerpf(.53, .94, effort), 1.0)
	var speed := velocity.length()
	# Let the stroke finish while the swimmer still has momentum after releasing input.
	var carry := .58 * smoothstep(.18, 1.60, speed)
	var stroke_target := smoothstep(.04, .82, maxf(effort, carry))
	var transition_rate := 5.4 if stroke_target > stroke_blend else 3.5
	stroke_blend = lerpf(stroke_blend, stroke_target, 1.0 - exp(-transition_rate * delta))
	hover_clock = fposmod(hover_clock + 2.25 * delta, TAU)
	var drag := .48 + .37 * speed
	var aligned := lerpf(.45 + .55 * maxf(0.0, cos(yaw_error)), 1.0, absf(demand.y))
	var press := arm_pressure(phase)
	var kick := sin(TAU * phase * 2.0)
	var thrust := (2.55 + 3.45 * press + 1.2 * kick * kick) * effort * aligned * power
	var result := velocity * exp(-drag * delta) + demand * thrust * delta
	var hold := 1.0 - smoothstep(.06, .58, absf(depth_input))
	result.y += ((depth_velocity - velocity.y) * 3.1 * hold + .20 * absf(depth_input)) * delta
	var horizontal_speed := velocity.slide(Vector3.UP).length()
	var path_pitch := atan2(demand.y * .73 + velocity.y * .22, .88 + horizontal_speed * .30)
	trim = lerpf(trim, clampf(PI * .5 - path_pitch, .75, 2.28), 1.0 - exp(-5.1 * delta))
	# Keep the approved underwater speed ceiling while the stroke timing changes.
	return result.limit_length(3.0)


func pose() -> void:
	if weight <= .001:
		return
	for i in joints.size():
		var bone := joints[i]
		previous[i] = rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var previous_hips := rig.get_bone_pose_position(gait.hips)
	var press := arm_pressure(phase) * effort
	var glide := glide_weight(phase)
	var flutter := sin(TAU * phase * 2.0) * effort
	var hover := 1.0 - stroke_blend
	var sway := sin(hover_clock) * hover
	var float_cycle := cos(hover_clock) * hover
	var hips := previous_hips
	hips.y += .025 * (press - .22 * effort) + .008 * flutter + .020 * float_cycle
	hips.x += .013 * sway
	rig.set_bone_pose_position(gait.hips, hips)
	var body := Basis(Vector3.RIGHT, trim - .48 * hover + .047 * sway)
	var forward := body * Vector3.UP
	var dorsal := forward.cross(Vector3.RIGHT)
	rotate(gait.hips, Basis(forward, bank + .027 * flutter + .062 * float_cycle) * body)
	rotate(gait.spine, Basis(Vector3.RIGHT, -.035 - .105 * press + .032 * glide * effort - .040 * float_cycle))
	rotate(gait.chest, Basis(forward, -.38 * bank - .020 * flutter - .046 * float_cycle)
			* Basis(Vector3.RIGHT, -.083 * press + .038 * sway))
	rotate(gait.head, Basis(Vector3.RIGHT, -.17 - .08 * press - .041 * sway))
	strokes.lift_gaze(deg_to_rad(2.0), deg_to_rad(88.0))
	for i in strokes.arms.size():
		var side := 1.0 if i == 0 else -1.0
		var cycle := fposmod(phase - .028 * i, 1.0)
		stroke_arm(strokes.arms[i], side, cycle, hover_clock + .90 * i, forward, dorsal)
	for i in feet.feet.size():
		var foot := feet.feet[i]
		# The stronger kick follows the arm pull; the foot relaxes through the glide.
		var beat := TAU * (phase * 2.0 - .07) + i * PI
		var kick_load := .90 + .10 * arm_pressure(fposmod(phase - .035, 1.0))
		var amplitude := lerpf(.045, .177, effort) * kick_load * (1.0 - .17 * glide)
		var knee := smoothstep(-.64, .94, -sin(beat - .64))
		var ankle_extension := smoothstep(-.8, .87, -sin(beat - 1.10))
		var balance_kick := hover_clock * 2.0 + i * PI
		# The thigh leads; knee bend and the ankle follow the kick with a delay.
		var thigh := lerpf(-.09 + .18 * sin(balance_kick), -.055 + amplitude * sin(beat), stroke_blend)
		var shin := lerpf(.25 + .14 * sin(balance_kick - .70), .067 + (.11 + .19 * effort) * knee, stroke_blend)
		var ankle := lerpf(.32 + .085 * sin(balance_kick - 1.13),
				.20 + (.21 + .17 * effort) * kick_load * ankle_extension, stroke_blend)
		var toe := lerpf(.024 * sin(balance_kick - 1.35), -.042 * effort * sin(beat - 1.33), stroke_blend)
		rotate(foot.thigh, Basis(Vector3.RIGHT, thigh))
		rotate(foot.shin, Basis(Vector3.RIGHT, shin))
		rotate(foot.ankle, Basis(Vector3.RIGHT, ankle))
		rotate(foot.toe, Basis(Vector3.RIGHT, toe))
	for i in joints.size():
		var bone := joints[i]
		rig.set_bone_pose_rotation(bone, previous[i].slerp(rig.get_bone_pose_rotation(bone), weight))
	rig.set_bone_pose_position(gait.hips, previous_hips.lerp(hips, weight))


func stroke_arm(arm: SurfaceStroke.Arm, side: float, cycle: float, balance: float,
		forward: Vector3, dorsal: Vector3) -> void:
	var pressure := arm_pressure(cycle) * effort
	var point := sample_wrist(cycle)
	var scull := Vector3(.259 + .116 * sin(balance), .284 + .061 * sin(balance - .73),
			.153 + .108 * cos(balance))
	point = scull.lerp(point, stroke_blend)
	var wrist := forward * point.z + Vector3.RIGHT * side * point.x - dorsal * point.y
	var balance_shoulder := .048 * sin(balance - .38) * (1.0 - stroke_blend)
	rotate(arm.collar, Basis(forward, side * (.055 + .09 * pressure + balance_shoulder)))
	var axis := wrist.normalized()
	var reach_limit := arm.length_upper + arm.length_lower - .014
	var soft_reach := reach_limit - .04
	var distance := maxf(.18, wrist.length())
	if distance > soft_reach:
		distance = reach_limit - .04 * exp(-(distance - soft_reach) / .04)
	var along := (arm.length_upper ** 2 - arm.length_lower ** 2 + distance ** 2) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, arm.length_upper ** 2 - along ** 2))
	# The elbows stay high at the catch, then close in front of the shoulders.
	var gather := smoothstep(.36, .64, cycle) * (1.0 - smoothstep(.74, .95, cycle)) * stroke_blend
	var elbow_pole := Vector3.RIGHT * side * lerpf(1.0, .48, gather)
	elbow_pole += dorsal * lerpf(.64, .35, gather) + forward * .23 * stroke_blend
	var elbow_plane := elbow_pole.slide(axis).normalized()
	var elbow := axis * along + elbow_plane * bend
	var forearm := (axis * distance - elbow).normalized()
	var hinge := elbow.normalized().cross(forearm).normalized()
	var thumb := hinge.rotated(forearm, arm.neutral_pronation + side * .28 * pressure)
	strokes.orient(arm.upper, strokes.palm_frame(elbow, hinge) * arm.upper_frame.inverse())
	strokes.orient(arm.lower, strokes.palm_frame(forearm, thumb) * arm.lower_frame.inverse())
	var fingers := forearm.lerp(-dorsal, .15 * pressure).normalized()
	var palm_normal := fingers.cross(thumb.slide(fingers).normalized()) * side
	# Turn the palm toward the rear during the pull, with a bounded twist around the fingers.
	var scull_twist := .29 * side * sin(balance + .55) * (1.0 - stroke_blend)
	var recover := smoothstep(.55, .73, cycle) * (1.0 - smoothstep(.87, 1.0, cycle)) * stroke_blend
	var wrist_twist := palm_normal.cross(-forward).dot(fingers) * .64 * pressure
	wrist_twist += palm_normal.cross(-dorsal).dot(fingers) * .34 * recover + scull_twist
	strokes.orient(arm.hand, strokes.palm_frame(fingers, thumb.rotated(fingers, wrist_twist)) * arm.palm.inverse())


func sample_wrist(cycle: float) -> Vector3:
	var count := WRIST_PATH.size()
	var position := cycle * count
	var index := floori(position) % count
	var current: Vector3 = WRIST_PATH[index]
	return current.cubic_interpolate(WRIST_PATH[(index + 1) % count],
			WRIST_PATH[posmod(index - 1, count)], WRIST_PATH[(index + 2) % count], fposmod(position, 1.0))


func arm_pressure(cycle: float) -> float:
	return smoothstep(.15, .31, cycle) * (1.0 - smoothstep(.43, .59, cycle))


func glide_weight(cycle: float) -> float:
	return smoothstep(.82, .96, cycle) + 1.0 - smoothstep(.04, .16, cycle)


func take_bubble(delta: float) -> bool:
	if weight < .65 or effort < .20:
		return false
	bubble_delay -= delta
	if bubble_delay > 0.0 or phase < .54 or phase > .72:
		return false
	bubble_delay = .92
	return true


func rotate(bone: int, rotation: Basis) -> void:
	strokes.orient(bone, rotation * rig.get_bone_global_pose(bone).basis)
