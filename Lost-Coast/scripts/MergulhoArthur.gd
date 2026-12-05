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
var cancelled := false
var requested := false
var denied := 0.0
var initial_draft := 0.0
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
	cancelled = false
	requested = false
	denied = 0.0


func begin(draft: float, direction: Vector3) -> void:
	elapsed = 0.0
	initial_draft = draft
	heading = direction
	weight = 0.0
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
		if weight <= .001:
			elapsed = -1.0
		return
	elapsed += delta
	weight = smoothstep(0., .34, elapsed) * (1.0 - smoothstep(.98, DURATION, elapsed))
	if elapsed >= DURATION:
		elapsed = -1.0


func depth_target() -> float:
	return initial_draft + .97 * smoothstep(.22, HANDOFF, elapsed)


func kick() -> float:
	return smoothstep(.49, .64, elapsed) * (1.0 - smoothstep(.70, .92, elapsed))


func pose() -> void:
	if not active or weight <= .001:
		return
	var fold := smoothstep(.12, .57, elapsed)
	var extend := smoothstep(.53, .90, elapsed)
	var glide := smoothstep(.79, 1.04, elapsed)
	var pitch := deg_to_rad(lerpf(26.0, 131.0, fold) - 30.0 * glide)
	var raise := smoothstep(.12, .43, elapsed) * (1.0 - smoothstep(.47, .82, elapsed))
	for i in joints.size():
		var bone := joints[i]
		from[i] = rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var original_hips := rig.get_bone_pose_position(gait.hips)
	var hips := gait.rest[gait.hips]
	hips.y = lerpf(.80, .65, glide) + .18 * raise
	rig.set_bone_pose_position(gait.hips, hips)
	rotate(gait.hips, Basis(Vector3.RIGHT, pitch))
	rotate(gait.spine, Basis(Vector3.RIGHT, .16 * fold * (1.0 - glide)))
	rotate(gait.chest, Basis(Vector3.RIGHT, .11 * fold - .13 * glide))
	rotate(gait.head, Basis(Vector3.RIGHT, .19 * fold - .27 * glide))
	for i in swim.arms.size():
		var arm := swim.arms[i]
		var side := 1.0 if i == 0 else -1.0
		var reach := smoothstep(.13 + .023 * i, .53 + .023 * i, elapsed)
		var press := Vector3(side * .27, -.18, .21)
		var forward := (Basis(Vector3.RIGHT, pitch + .10 * fold) * Vector3.UP).normalized()
		var aimed := forward * .47 + Vector3(side * .024, -.018, .014)
		place_hand(arm, side, press.lerp(aimed, reach), reach)
	for i in feet.feet.size():
		var foot := feet.feet[i]
		var gather := smoothstep(.26 + .026 * i, .53 + .026 * i, elapsed) * (1.0 - extend)
		rotate(foot.thigh, Basis(Vector3.RIGHT, .20 * raise + .13 * gather - .08 * glide))
		rotate(foot.shin, Basis(Vector3.RIGHT, .09 + .49 * gather))
		rotate(foot.ankle, Basis(Vector3.RIGHT, .39 + .29 * extend - .13 * gather))
	for i in joints.size():
		var bone := joints[i]
		rig.set_bone_pose_rotation(bone, from[i].slerp(rig.get_bone_pose_rotation(bone), weight))
	rig.set_bone_pose_position(gait.hips, original_hips.lerp(hips, weight))


func place_hand(arm: Forward.Arm, side: float, target: Vector3, reach: float) -> void:
	rotate(arm.collar, Basis(Vector3.BACK, side * lerpf(.034, .109, reach)))
	var axis := target.normalized()
	var distance := minf(target.length(), arm.length_upper + arm.length_lower - .017)
	var along := (arm.length_upper ** 2 - arm.length_lower ** 2 + distance ** 2) / (2.0 * distance)
	var bend := sqrt(maxf(0., arm.length_upper ** 2 - along ** 2))
	var outward := Vector3(side, .25, -.19).slide(axis).normalized()
	var elbow := axis * along + outward * bend
	var forearm := (axis * distance - elbow).normalized()
	var hinge := elbow.normalized().cross(forearm).normalized()
	var thumb := hinge.rotated(forearm, arm.neutral_pronation + .22 * side * reach)
	swim.orient(arm.upper, swim.palm_frame(elbow, hinge) * arm.upper_frame.inverse())
	swim.orient(arm.lower, swim.palm_frame(forearm, thumb) * arm.lower_frame.inverse())
	swim.orient(arm.hand, swim.palm_frame(forearm.lerp(axis, .16), thumb) * arm.palm.inverse())


func rotate(bone: int, rotation: Basis) -> void:
	swim.orient(bone, rotation * rig.get_bone_global_pose(bone).basis)
