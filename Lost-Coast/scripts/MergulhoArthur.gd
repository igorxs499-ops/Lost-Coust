extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Forward := preload("res://scripts/NadoDeSuperficie.gd")
const MIN_COLUMN := 2.65
const HANDOFF := 1.04
const DURATION := 1.40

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
	splashed = false
	next_bubbles = .04


func advance(delta: float, abort: bool) -> void:
	denied = maxf(0.0, denied - delta)
	if not active:
		return
	cancelled = cancelled or abort
	if cancelled:
		weight = move_toward(weight, 0.0, delta * 3.65)
		arm_weight = move_toward(arm_weight, 0.0, delta * 3.65)
		if maxf(weight, arm_weight) <= .001:
			elapsed = -1.0
		return
	elapsed += delta
	var handoff := 1.0 - smoothstep(.99, DURATION, elapsed)
	weight = smoothstep(.10, .32, elapsed) * handoff
	arm_weight = smoothstep(0., .18, elapsed) * handoff
	if elapsed >= DURATION:
		elapsed = -1.0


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
	var fold := smoothstep(.16, .51, elapsed)
	var glide := smoothstep(.60, .88, elapsed)
	var pitch := lerpf(initial_pitch, deg_to_rad(80.0 + 8.0 * glide), fold)
	var raise := smoothstep(.22, .46, elapsed) * (1.0 - smoothstep(.49, .81, elapsed))
	var trunk_flex := fold * (1.0 - glide)
	for i in joints.size():
		var bone := joints[i]
		from[i] = rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var original_hips := rig.get_bone_pose_position(gait.hips)
	var hips := gait.rest[gait.hips]
	hips.y = lerpf(initial_hip_height, .63, glide) + .154 * raise
	hips.z -= .044 * raise
	rig.set_bone_pose_position(gait.hips, hips)
	rotate(gait.hips, Basis(Vector3.RIGHT, pitch))
	rotate(gait.spine, Basis(Vector3.RIGHT, .24 * trunk_flex))
	rotate(gait.chest, Basis(Vector3.RIGHT, .18 * trunk_flex - .018 * glide))
	rotate(gait.head, Basis(Vector3.RIGHT, .12 * trunk_flex - .21 * glide))
	for i in swim.arms.size():
		var arm := swim.arms[i]
		var side := 1.0 if i == 0 else -1.0
		var time := elapsed - .022 * i
		var catch := smoothstep(.11, .245, time)
		var pull := smoothstep(.21, .53, time)
		var recover := smoothstep(.55, .95, time)
		var front := Vector3(side * .061, -.023, .462)
		var loaded := Vector3(side * .139, -.174, .352)
		var sweep := Vector3(side * .243, -.222, -.246)
		var stream := (Basis(Vector3.RIGHT, pitch) * Vector3.UP) * .461 + Vector3(side * .017, -.019, .011)
		# Recover around the outside of the rib cage before extending into the glide.
		var arc := Vector3(side * .105, -.092, .036) * sin(PI * recover)
		var target := front.lerp(loaded, catch).lerp(sweep, pull).lerp(stream, recover) + arc
		place_hand(arm, side, target, pull, recover)
	for i in feet.feet.size():
		var foot := feet.feet[i]
		var time := elapsed - .027 * i
		var extend := smoothstep(.52, .72, time)
		var gather := smoothstep(.28, .51, time) * (1.0 - extend)
		var swing := smoothstep(.44, .66, time) * (1.0 - smoothstep(.67, .85, time))
		rotate(foot.thigh, Basis(Vector3.RIGHT, -.21 * gather + .17 * swing - .064 * glide))
		rotate(foot.shin, Basis(Vector3.RIGHT, .067 + .53 * gather - .048 * extend))
		rotate(foot.ankle, Basis(Vector3.RIGHT, .32 + .29 * extend - .19 * gather))
	for i in joints.size():
		var bone := joints[i]
		var mix := arm_weight if i >= 4 and i < 4 + 4 * swim.arms.size() else weight
		rig.set_bone_pose_rotation(bone, from[i].slerp(rig.get_bone_pose_rotation(bone), mix))
	rig.set_bone_pose_position(gait.hips, original_hips.lerp(hips, weight))


func place_hand(arm: Forward.Arm, side: float, target: Vector3, pull: float, reach: float) -> void:
	rotate(arm.collar, Basis(Vector3.BACK, side * (.056 - .029 * pull + .057 * reach)))
	var axis := target.normalized()
	var distance := clampf(target.length(), .21, arm.length_upper + arm.length_lower - .017)
	var along := (arm.length_upper ** 2 - arm.length_lower ** 2 + distance ** 2) / (2.0 * distance)
	var bend := sqrt(maxf(0., arm.length_upper ** 2 - along ** 2))
	var outward := Vector3(side, .25, -.19).slide(axis).normalized()
	var elbow := axis * along + outward * bend
	var forearm := (axis * distance - elbow).normalized()
	var hinge := elbow.normalized().cross(forearm).normalized()
	var thumb := hinge.rotated(forearm, arm.neutral_pronation + side * (.27 * pull - .09 * reach))
	swim.orient(arm.upper, swim.palm_frame(elbow, hinge) * arm.upper_frame.inverse())
	swim.orient(arm.lower, swim.palm_frame(forearm, thumb) * arm.lower_frame.inverse())
	swim.orient(arm.hand, swim.palm_frame(forearm.lerp(axis, .16), thumb) * arm.palm.inverse())


func rotate(bone: int, rotation: Basis) -> void:
	swim.orient(bone, rotation * rig.get_bone_global_pose(bone).basis)
