extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Forward := preload("res://scripts/NadoDeSuperficie.gd")
const MIN_COLUMN := 2.65
const HANDOFF := 1.04
const DURATION := 1.44
const CANCEL_DURATION := .30

var gait: Gait
var rig: Skeleton3D
var feet: Feet
var swim: Forward
var joints := PackedInt32Array()
var from: Array[Quaternion] = []
var elapsed := -1.0
var weight := 0.0
var arm_weight := 0.0
var cancelled := false
var cancel_age := 0.0
var surface_recovery := false
var ascent_trim := 0.0
var requested := false
var denied := 0.0
var initial_draft := 0.0
var initial_immersion := 0.0
var initial_pitch := 0.0
var initial_hip_height := 0.0
var heading := Vector3.BACK
var splashed := false
var next_bubbles := 0.0
var active: bool:
	get: return elapsed >= 0.0
var powered: bool:
	get: return active and not cancelled and elapsed < HANDOFF


func _init(controller: Gait, support: Feet, stroke: Forward) -> void:
	gait = controller
	rig = gait.skeleton
	feet = support
	swim = stroke
	joints = PackedInt32Array([gait.hips, gait.spine, gait.chest, gait.head])
	for arm in swim.arms:
		joints.append_array(PackedInt32Array([arm.collar, arm.upper, arm.lower, arm.hand]))
	for foot in feet.feet:
		joints.append_array(PackedInt32Array([foot.thigh, foot.shin, foot.ankle]))
	from.resize(joints.size())


func reset() -> void:
	elapsed = -1.0
	weight = 0.0
	arm_weight = 0.0
	cancelled = false
	surface_recovery = false
	ascent_trim = 0.0
	requested = false
	denied = 0.0


func begin(draft: float, immersion: float, direction: Vector3) -> void:
	elapsed = 0.0
	initial_draft = draft
	initial_immersion = immersion
	var hip := rig.get_bone_global_pose(gait.hips)
	var up := (hip.basis * rig.get_bone_global_rest(gait.hips).basis.inverse()).y
	initial_pitch = atan2(up.z, up.y)
	initial_hip_height = rig.get_bone_pose_position(gait.hips).y
	heading = direction
	weight = 0.0
	arm_weight = 0.0
	cancelled = false
	cancel_age = 0.0
	surface_recovery = true
	splashed = false
	next_bubbles = .04


func advance(delta: float, abort: bool) -> void:
	denied = maxf(0.0, denied - delta)
	if not active:
		return
	cancelled = cancelled or abort
	if cancelled:
		cancel_age += delta
		if cancel_age >= CANCEL_DURATION or maxf(weight, arm_weight) <= .001:
			elapsed = -1.0
	else:
		elapsed += delta
		if elapsed >= DURATION:
			elapsed = -1.0
	if not active:
		weight = 0.0
		arm_weight = 0.0
		return
	var handoff := (1.0 - smoothstep(.94, DURATION, elapsed)) * (1.0 - smoothstep(0., CANCEL_DURATION, cancel_age))
	weight = smoothstep(.035, .28, elapsed) * handoff
	arm_weight = smoothstep(0., .22, elapsed) * handoff


func recover_at_surface(delta: float, depth: float, vertical: float) -> float:
	if not surface_recovery:
		return 0.0
	# Lift the chest while ascending, then release the trim before reaching the surface pose.
	var lift := smoothstep(.12, 1.2, vertical) * smoothstep(.09, .52, depth)
	var target := .12 * lift if not powered else 0.0
	ascent_trim = lerpf(ascent_trim, target, 1.0 - exp(-5.5 * delta))
	if not active and depth <= .09 and ascent_trim < .001:
		ascent_trim = 0.0
		surface_recovery = false
	return ascent_trim


func depth_target() -> float:
	return initial_draft + .97 * smoothstep(.25, HANDOFF, elapsed)


func immersion_target() -> float:
	var descend := smoothstep(.23, .96, elapsed)
	var lift_hips := smoothstep(.16, .35, elapsed) * (1.0 - smoothstep(.36, .53, elapsed))
	return lerpf(initial_immersion, initial_draft + .97, descend) - .042 * lift_hips


func kick() -> float:
	return smoothstep(.51, .65, elapsed) * (1.0 - smoothstep(.68, .86, elapsed))


func pose() -> void:
	if not active:
		return
	var tip_pelvis := smoothstep(.16, .57, elapsed)
	var level_out := smoothstep(.53, 1.02, elapsed)
	var pitch := lerpf(initial_pitch, deg_to_rad(118.0), tip_pelvis)
	pitch = lerpf(pitch, deg_to_rad(88.0), level_out)
	# The trunk folds first, then the pelvis follows.
	var fold := smoothstep(.08, .35, elapsed) * (1.0 - smoothstep(.38, .75, elapsed))
	var raise := smoothstep(.14, .44, elapsed) * (1.0 - smoothstep(.44, .83, elapsed))
	var spine_pitch := deg_to_rad(23.0) * fold
	var chest_pitch := deg_to_rad(15.0) * fold
	var trunk_direction := Basis(Vector3.RIGHT, pitch + spine_pitch + chest_pitch) * Vector3.UP
	var dorsal := trunk_direction.cross(Vector3.RIGHT)
	for i in joints.size():
		var bone := joints[i]
		from[i] = rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var original_hips := rig.get_bone_pose_position(gait.hips)
	var hips := gait.rest[gait.hips]
	hips.y = lerpf(initial_hip_height, .63, level_out) + .23 * raise
	hips.z -= .076 * raise
	rig.set_bone_pose_position(gait.hips, hips)
	rotate(gait.hips, Basis(Vector3.RIGHT, pitch))
	rotate(gait.spine, Basis(Vector3.RIGHT, spine_pitch))
	rotate(gait.chest, Basis(Vector3.RIGHT, chest_pitch - .018 * level_out))
	var tuck_chin := smoothstep(.06, .30, elapsed) * (1.0 - smoothstep(.36, .69, elapsed))
	rotate(gait.head, Basis(Vector3.RIGHT, .18 * tuck_chin - .21 * level_out))
	# Follow the entry while the body tips, then look ahead as it levels out.
	swim.lift_gaze(deg_to_rad(lerpf(-42.0, 2.0, level_out)), deg_to_rad(lerpf(62.0, 86.0, level_out)))
	for i in swim.arms.size():
		var arm := swim.arms[i]
		var side := 1.0 if i == 0 else -1.0
		var time := elapsed - .022 * i
		var drop := smoothstep(.12, .38, time)
		var catch := smoothstep(.35, .48, time)
		var pull := smoothstep(.41, .69, time)
		var pressure := smoothstep(.36, .49, time) * (1.0 - smoothstep(.56, .71, time))
		var fold_arms := smoothstep(.68, .85, time)
		var reach := smoothstep(.77, 1.05, time)
		var outside := Vector3.RIGHT * side
		var front := Vector3.BACK * .464 + outside * .045 - Vector3.UP * .025
		var stream := trunk_direction * .471 - outside * .048 - dorsal * .072
		var loaded := trunk_direction * .305 + outside * .152 - dorsal * .138
		var finish := -trunk_direction * .379 + outside * .073 - dorsal * .069
		var under_chest := trunk_direction * .13 + outside * .064 - dorsal * .232
		# Enter narrow, sweep to the thighs once, then fold the arms beneath the chest.
		var target := front.lerp(stream, drop).lerp(loaded, catch)
		target = target.lerp(finish, pull) + (outside * .057 - dorsal * .054) * sin(PI * pull)
		target = target.lerp(under_chest, fold_arms).lerp(stream, reach)
		place_hand(arm, side, target, pressure, reach, trunk_direction, dorsal)
	for i in feet.feet.size():
		var foot := feet.feet[i]
		var time := elapsed - .038 * i
		var gather := smoothstep(.15, .37, time)
		var trail := smoothstep(.31, .51, time) * (1.0 - smoothstep(.59, .88, time))
		var extend := smoothstep(.39, .66, time)
		var point := smoothstep(.47, .72, time)
		var relax := smoothstep(.73, 1.09, time)
		# Keep the thighs trailing while the torso tips, so the boots stay close to the water.
		rotate(foot.thigh, Basis(Vector3.RIGHT, -.38 * gather * (1.0 - extend)
				- .32 * trail - .064 * level_out))
		rotate(foot.shin, Basis(Vector3.RIGHT, .08 + .34 * gather * (1.0 - extend) - .045 * extend * (1.0 - relax)))
		var ankle := .30 - .18 * gather * (1.0 - point) + .27 * point - .10 * relax
		rotate(foot.ankle, Basis(Vector3.RIGHT, ankle))
	for i in joints.size():
		var bone := joints[i]
		var mix := arm_weight if i >= 4 and i < 4 + 4 * swim.arms.size() else weight
		rig.set_bone_pose_rotation(bone, from[i].slerp(rig.get_bone_pose_rotation(bone), mix))
	rig.set_bone_pose_position(gait.hips, original_hips.lerp(hips, weight))


func place_hand(arm: Forward.Arm, side: float, target: Vector3, pressure: float, reach: float,
		trunk_direction: Vector3, dorsal: Vector3) -> void:
	rotate(arm.collar, Basis(Vector3.UP, side * (.036 * reach - .045 * pressure))
			* Basis(Vector3.BACK, side * (.056 - .029 * pressure + .057 * reach)))
	var axis := target.normalized()
	var limit := arm.length_upper + arm.length_lower - .017
	var soft_start := limit - .045
	var distance := maxf(.21, target.length())
	if distance > soft_start:
		distance = limit - .045 * exp(-(distance - soft_start) / .045)
	var along := (arm.length_upper ** 2 - arm.length_lower ** 2 + distance ** 2) / (2.0 * distance)
	var bend := sqrt(maxf(0., arm.length_upper ** 2 - along ** 2))
	var outward := (Vector3.RIGHT * side + dorsal * .52 + trunk_direction * .16).slide(axis).normalized()
	var elbow := axis * along + outward * bend
	var forearm := (axis * distance - elbow).normalized()
	var hinge := elbow.normalized().cross(forearm).normalized()
	var thumb := hinge.rotated(forearm, arm.neutral_pronation + side * (.29 * pressure - .09 * reach))
	swim.orient(arm.upper, swim.palm_frame(elbow, hinge) * arm.upper_frame.inverse())
	swim.orient(arm.lower, swim.palm_frame(forearm, thumb) * arm.lower_frame.inverse())
	var fingers := forearm.lerp(axis, .16).lerp(-dorsal, .12 * pressure)
	swim.orient(arm.hand, swim.palm_frame(fingers, thumb) * arm.palm.inverse())


func rotate(bone: int, rotation: Basis) -> void:
	swim.orient(bone, rotation * rig.get_bone_global_pose(bone).basis)
