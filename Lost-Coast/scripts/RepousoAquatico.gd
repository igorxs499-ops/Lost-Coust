extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")

class Arm:
	var collar: int
	var upper: int
	var lower: int
	var hand: int
	var fingers: int
	var tips: int
	var upper_length: float
	var lower_length: float
	var palm: Basis
	var previous_sweep := 0.0

var rig: Skeleton3D
var gait: Gait
var support: Feet
var arms: Array[Arm] = []
var joints := PackedInt32Array()
var source: Array[Quaternion] = []
var surface_strokes := PackedVector3Array()
var weight := 0.0
var clock := 0.0
var head_height := .90
var scull_waterline := INF
var scull_surface_response := 0.0


func _init(controller: Gait, feet: Feet) -> void:
	gait = controller
	rig = gait.skeleton
	support = feet
	joints = PackedInt32Array([gait.hips, gait.spine, gait.chest, gait.head])
	for suffix: String in [".L", ".R"]:
		var arm := Arm.new()
		arm.collar = rig.find_bone("Clavicle" + suffix)
		arm.upper = rig.find_bone("UpperArm" + suffix)
		arm.lower = rig.find_bone("Forearm" + suffix)
		arm.hand = rig.find_bone("Hand" + suffix)
		arm.fingers = rig.find_bone("Fingers" + suffix)
		arm.tips = rig.find_bone("Fingertips" + suffix)
		var hand := rig.get_bone_global_rest(arm.hand)
		var fingertips := hand.affine_inverse() * rig.get_bone_global_rest(arm.fingers).origin
		var thumb := hand.affine_inverse() * rig.get_bone_global_rest(rig.find_bone("Thumb" + suffix)).origin
		arm.palm = palm_basis(fingertips, thumb)
		var elbow := rig.get_bone_global_rest(arm.lower).origin
		arm.upper_length = elbow.distance_to(rig.get_bone_global_rest(arm.upper).origin)
		arm.lower_length = elbow.distance_to(hand.origin)
		arms.append(arm)
		joints.append_array(PackedInt32Array([arm.collar, arm.upper, arm.lower, arm.hand, arm.fingers, arm.tips]))
	for foot in support.feet:
		joints.append_array(PackedInt32Array([foot.thigh, foot.shin, foot.ankle]))
	source.resize(joints.size())


func advance(delta: float, blend: float) -> void:
	if weight <= .001:
		scull_waterline = INF
	weight = move_toward(weight, blend, delta / (.63 if blend > weight else .29))
	clock = fmod(clock + delta, 120.0 * TAU)
	scull_surface_response = 1.0 - exp(-8.0 * delta)


func pose(water_height: float, waves: Vector2, vertical_speed: float) -> void:
	surface_strokes.clear()
	if weight <= .001:
		return
	for index in joints.size():
		var bone := joints[index]
		source[index] = rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var source_hips := rig.get_bone_pose_position(gait.hips)
	var inhale := sin(clock * 1.51 + .12 * sin(clock * .74))
	var balance := sin(clock * 3.13)
	var lean := .20 - .31 * atan(waves.x) + .017 * balance - .031 * clampf(vertical_speed, -1., 1.)
	var roll := .38 * atan(waves.y) + .019 * sin(clock * 3.57)
	var low_back := gait.rest[gait.hips]
	low_back.y = .84 + .009 * inhale + .007 * balance
	low_back.x += .013 * balance
	rig.set_bone_pose_position(gait.hips, low_back)
	rotate(gait.hips, Basis(Vector3.RIGHT, lean) * Basis(Vector3.BACK, roll))
	rotate(gait.spine, Basis(Vector3.RIGHT, -.046 + .016 * inhale))
	rotate(gait.chest, Basis(Vector3.RIGHT, -.013 * inhale) * Basis(Vector3.UP, .026 * balance))
	rotate(gait.head, Basis(Vector3.RIGHT, -.68 * lean - .023) * Basis(Vector3.BACK, -.71 * roll))

	var waterline := rig.to_local(Vector3(rig.global_position.x, water_height, rig.global_position.z)).y
	# Filter only the hands' target height so the sweep carries through small waves.
	scull_waterline = waterline if is_inf(scull_waterline) else lerpf(scull_waterline, waterline, scull_surface_response)
	for i in arms.size():
		var arm := arms[i]
		var side := 1.0 if i == 0 else -1.0
		var phase := clock * 3.10 + i * 2.38 + .17 * sin(clock * .82)
		var sweep := sin(phase)
		scull(arm, side, phase, scull_waterline)
		if weight > .62 and sweep >= .63 and arm.previous_sweep < .63:
			var wrist := rig.get_bone_global_pose(arm.hand).origin
			if wrist.y > waterline - .38 and wrist.y < waterline + .10:
				var center := wrist.lerp(rig.get_bone_global_pose(arm.fingers).origin, .56)
				surface_strokes.append(rig.to_global(center))
		arm.previous_sweep = sweep

	for i in support.feet.size():
		var foot := support.feet[i]
		var phase := clock * 4.13 + i * PI + .14 * sin(clock * .93)
		var sweep := sin(phase)
		var recover := cos(phase)
		var hip := rig.get_bone_global_pose(foot.thigh).origin
		# Keep the opposite circles compact, with the toes turning just after the leg.
		var ankle := hip + Vector3(foot.lane * (.073 + .054 * sweep),
				-.58 + .066 * recover, .035 + .096 * sweep - .044 * recover)
		var knee := Vector3(foot.lane * (.35 + .10 * sweep), .08, 1.0)
		var ankle_angle := Basis(Vector3.UP, foot.lane * (.18 + .15 * sin(phase - .14)))
		ankle_angle *= Basis(Vector3.RIGHT, .17 - .19 * cos(phase - .18))
		support.solve(foot, ankle, ankle_angle * rig.get_bone_global_rest(foot.ankle).basis, 0., 0., Vector3.ZERO, 0., knee)

	for i in joints.size():
		var bone := joints[i]
		rig.set_bone_pose_rotation(bone, source[i].slerp(rig.get_bone_pose_rotation(bone), weight))
	rig.set_bone_pose_position(gait.hips, source_hips.lerp(low_back, weight))
	head_height = rig.to_global(rig.get_bone_global_pose(gait.head).origin).y - rig.global_position.y


func scull(arm: Arm, side: float, phase: float, waterline: float) -> void:
	var sweep := sin(phase)
	var press := cos(phase - .12)
	rotate(arm.collar, Basis(Vector3.BACK, side * (.045 + .019 * sweep)))
	var shoulder := rig.get_bone_global_pose(arm.upper).origin
	var water_depth := clampf(waterline - shoulder.y, -.25, .14)
	var target := shoulder + Vector3(side * (.231 + .105 * sweep),
			clampf(water_depth - .097, -.34, -.105) - .028 * press, .245 + .073 * press)
	var ray := target - shoulder
	var axis := ray.normalized()
	var reach := minf(ray.length(), arm.upper_length + arm.lower_length - .039)
	var along := (arm.upper_length ** 2 - arm.lower_length ** 2 + reach ** 2) / (2.0 * reach)
	var bend := sqrt(maxf(0.0, arm.upper_length ** 2 - along ** 2))
	var pole := Vector3(.67 * side, -.60, -.69).slide(axis).normalized()
	var elbow := shoulder + axis * along + pole * bend
	var wrist := shoulder + axis * reach
	aim(arm.upper, arm.lower, elbow - shoulder)
	aim(arm.lower, arm.hand, wrist - elbow)

	# Tilt the palms with the sweep. Rotate the forearm first to share the wrist load.
	var forearm := (wrist - elbow).normalized()
	var palm_press := cos(phase - .26)
	var relaxed := Vector3(side * (.32 + .25 * sweep), -.07 - .19 * palm_press, 1.0).normalized()
	var finger_angle := forearm.angle_to(relaxed)
	var fingers := forearm.slerp(relaxed, minf(1., .29 / maxf(finger_angle, .001)))
	var thumb := Vector3(-side, .25 * palm_press, .04)
	var target_basis := palm_basis(fingers, thumb) * arm.palm.inverse()
	var current := (rig.get_bone_global_pose(arm.hand).basis * arm.palm.y).slide(forearm)
	var desired := (target_basis * arm.palm.y).slide(forearm)
	if minf(current.length_squared(), desired.length_squared()) > .001:
		var twist := clampf(current.signed_angle_to(desired, forearm) * .74, -1.2, 1.2)
		rotate(arm.lower, Basis(forearm, twist))
	orient(arm.hand, target_basis)
	for bone: int in [arm.fingers, arm.tips]:
		var straight := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
		var open := .63 + .12 * palm_press
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone].slerp(straight, open))


func palm_basis(fingers: Vector3, thumb: Vector3) -> Basis:
	var forward := fingers.normalized()
	var side := thumb.slide(forward).normalized()
	return Basis(forward, side, forward.cross(side))


func aim(bone: int, child: int, heading: Vector3) -> void:
	var current := rig.get_bone_global_pose(child).origin - rig.get_bone_global_pose(bone).origin
	rotate(bone, Basis(Quaternion(current.normalized(), heading.normalized())))


func rotate(bone: int, rotation: Basis) -> void:
	orient(bone, rotation * rig.get_bone_global_pose(bone).basis)


func orient(bone: int, orientation: Basis) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis
	rig.set_bone_pose_rotation(bone, (parent.inverse() * orientation).orthonormalized().get_rotation_quaternion())
