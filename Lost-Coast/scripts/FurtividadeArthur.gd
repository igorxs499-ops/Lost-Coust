extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Motion := preload("res://assets/personagem/Furtividade.res")
const IDLE_PELVIS_LIFT := .065
const REST_STANCE_LIFT := .026


var hands: RefCounted
var gait: Gait
var enter: Gait.Clip
var idle: Gait.Clip
var walk: Gait.Clip
var rise: Gait.Clip
var idle_time := 0.0
var rest_weight := 0.0
var support_weight := 0.0
var phase := 0.0
var locomotion := 0.0
var last_amount := 0.0
var rise_weight := 0.0
var lowering := true
var was_advancing := false
const STRIDE_SCALE := .85
var posture_drop := 0.0
var mean_hip_y := 0.0
var stride := 0.0
var contact_phases := Vector3.ZERO

func _init(controller: Gait) -> void:
	gait = controller
	hands = preload("res://scripts/ApoioDasMaosArthur.gd").new(gait.skeleton, gait.repose.bone_ids)
	enter = gait.load_clip(Motion.get_animation("StandToCrouch"))
	idle = gait.load_clip(Motion.get_animation("CrouchIdle"))
	walk = gait.load_clip(Motion.get_animation("CrouchWalk"))
	stride = float(walk.animation.get_meta("stride")) * STRIDE_SCALE
	for sample in 64:
		mean_hip_y += gait.hip_at(walk, sample / 64.0).y / 64.0
	contact_phases = Vector3(walk.animation.get_meta("right_contact"),
			walk.animation.get_meta("left_release"), walk.animation.get_meta("right_release"))
	rise = gait.load_clip(Motion.get_animation("CrouchToStand"))

func update(delta: float, amount: float, speed: float, distance: float, look: Vector2, grounded: bool, slope_stride := 1.0) -> void:
	var crouch_curve := smoothstep(.10, .95, amount)
	posture_drop = .082 * crouch_curve
	if amount <= 0.0:
		rest_weight = 0.0
		support_weight = 0.0
		last_amount = 0.0
		rise_weight = 0.0
		locomotion = 0.0
		was_advancing = false
		return
	if amount != last_amount:
		lowering = amount > last_amount
	last_amount = amount
	var advancing := speed > .045
	if advancing and not was_advancing and locomotion < .02:
		# The trailing left boot takes the first step out of the kneel.
		phase = .10
	was_advancing = advancing
	locomotion = move_toward(locomotion, smoothstep(.045, .58, speed), delta * 3.4)
	phase = fposmod(phase + distance / (stride * slope_stride) * smoothstep(0., .65, locomotion), 1.0)
	idle_time = fmod(idle_time + delta, idle.length)
	var idle_phase := idle_time / idle.length
	rise_weight = move_toward(rise_weight, 0.0 if lowering else 1.0, 9.0 * delta)
	var settled := smoothstep(.82, 1.0, amount)
	var influence := smoothstep(0., .27, amount)
	var travel := smoothstep(0.0, 1.0, locomotion)
	# Ease the authored lowering into the last part of the stationary kneel.
	var soften := .45 * (1.0 - rise_weight) * (1.0 - travel)
	var descend := lerpf(amount, smoothstep(0., 1., amount), soften)
	var idle_weight := settled * (1.0 - travel)
	posture_drop -= IDLE_PELVIS_LIFT * idle_weight
	var wants_rest := grounded and not advancing and amount >= .30
	rest_weight = move_toward(rest_weight, float(wants_rest), delta * (1.75 if wants_rest else 2.2))
	support_weight = smoothstep(0.0, 1.0, rest_weight) * (1.0 - travel) * smoothstep(.28, 1.0, amount)
	var skeleton := gait.skeleton
	for bone in skeleton.get_bone_count():
		if walk.rotations[bone] < 0:
			var captured_weight := influence * settled * travel
			skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone).slerp(
					gait.neutral_rotations[bone], captured_weight))
			continue
		var transition := gait.clip_rotation(enter, bone, descend).slerp(
				gait.clip_rotation(rise, bone, 1.0 - amount), rise_weight)
		var target := transition.slerp(gait.clip_rotation(walk, bone, phase), settled * travel)
		var previous := skeleton.get_bone_pose_rotation(bone)
		skeleton.set_bone_pose_rotation(bone, previous.slerp(target, influence))
	var standing := skeleton.get_bone_pose_position(gait.hips)
	var stepping := gait.hip_at(walk, phase)
	stepping.y = lerpf(stepping.y, mean_hip_y, .32)
	var transition_hips := gait.hip_at(enter, descend).lerp(
			gait.hip_at(rise, 1.0 - amount), rise_weight)
	skeleton.set_bone_pose_position(gait.hips, standing.lerp(
			transition_hips.lerp(stepping, settled * travel), influence))
	for bone in [gait.spine, gait.chest]:
		skeleton.set_bone_pose_position(bone, skeleton.get_bone_pose_position(bone).lerp(
				gait.rest[bone], influence * settled * travel))

	# Tuck the pelvis, then flex the lower and upper back in sequence.
	var pelvis := skeleton.get_bone_pose_position(gait.hips)
	pelvis += Vector3(0., -posture_drop, .018 * crouch_curve)
	skeleton.set_bone_pose_position(gait.hips, pelvis)
	var tuck := deg_to_rad(-9.) * crouch_curve
	rotate_in_rig(skeleton, gait.hips, Vector3.RIGHT, tuck)
	for side: String in [".L", ".R"]:
		rotate_in_rig(skeleton, gait.repose.bone_ids["Thigh" + side], Vector3.RIGHT, -tuck)
	rotate_in_rig(skeleton, gait.spine, Vector3.RIGHT, deg_to_rad(14.) * crouch_curve)
	rotate_in_rig(skeleton, gait.chest, Vector3.RIGHT, deg_to_rad(18.) * crouch_curve)
	rotate_in_rig(skeleton, gait.repose.bone_ids["Neck"], Vector3.RIGHT, deg_to_rad(-6.) * crouch_curve)
	refine_pose(skeleton, settled * influence, travel, look)
	if support_weight > .001:
		# Let the authored idle own the settled pose. Foot IK runs afterwards
		# to fit the soles to the terrain.
		for bone in skeleton.get_bone_count():
			var current := skeleton.get_bone_pose_rotation(bone)
			var authored := gait.clip_rotation(idle, bone, idle_phase)
			skeleton.set_bone_pose_rotation(bone, current.slerp(authored, support_weight))
		var current_hips := skeleton.get_bone_pose_position(gait.hips)
		skeleton.set_bone_pose_position(gait.hips, current_hips.lerp(gait.hip_at(idle, idle_phase), support_weight))
		var reach_drop: float = hands.prepare_left_contact(support_weight)
		var balanced := skeleton.get_bone_pose_position(gait.hips)
		var rest_lift := REST_STANCE_LIFT * support_weight
		balanced.y += rest_lift - reach_drop
		balanced.z += .028 * support_weight
		posture_drop += reach_drop - rest_lift
		skeleton.set_bone_pose_position(gait.hips, balanced)
		# When the ground hand reaches downhill, open the space in front of the chest.
		var bank := smoothstep(.076, .15, reach_drop / support_weight) * support_weight
		rotate_in_rig(skeleton, gait.spine, Vector3.RIGHT, deg_to_rad(-8.) * bank)
		rotate_in_rig(skeleton, gait.chest, Vector3.RIGHT, deg_to_rad(-3.) * bank)
		rotate_in_rig(skeleton, gait.spine, Vector3.BACK, deg_to_rad(-12.) * bank)



func refine_pose(rig: Skeleton3D, weight: float, travel: float, look: Vector2) -> void:
	if weight <= 0.0:
		return
	var ids := gait.repose.bone_ids
	var left := rig.get_bone_global_pose(ids["Foot.L"]).origin
	var right := rig.get_bone_global_pose(ids["Foot.R"]).origin
	# Drive the small counter-swing from the feet in the current capture.
	var swing := clampf((left.z - right.z) * .35, -.13, .13) * travel
	var pelvis := rig.get_bone_pose_position(gait.hips)
	pelvis.z += .014 * weight
	rig.set_bone_pose_position(gait.hips, pelvis)
	rotate_in_rig(rig, gait.spine, Vector3.RIGHT, deg_to_rad(5.0) * weight)
	rotate_in_rig(rig, gait.chest, Vector3.RIGHT, deg_to_rad(3.0) * weight)
	rotate_in_rig(rig, ids["Neck"], Vector3.RIGHT, deg_to_rad(-5.5) * weight)
	for side: String in [".L", ".R"]:
		var sign_x := 1.0 if side == ".L" else -1.0
		rotate_in_rig(rig, ids["Thigh" + side], Vector3.BACK, .022 * sign_x * weight)
		rotate_in_rig(rig, ids["Clavicle" + side], Vector3.BACK, -.021 * sign_x * weight)
		rotate_in_rig(rig, ids["UpperArm" + side], Vector3.RIGHT, (swing * sign_x - deg_to_rad(32.)) * weight)
		var hand_swing := swing * sign_x
		rotate_in_rig(rig, ids["Forearm" + side], Vector3.RIGHT, (hand_swing * .35 - deg_to_rad(28.)) * weight)
		rotate_in_rig(rig, ids["Hand" + side], Vector3.RIGHT, -hand_swing * .85 * weight)
		for part: String in ["Fingers", "Fingertips", "Thumb"]:
			var finger: int = ids[part + side]
			rig.set_bone_pose_rotation(finger, rig.get_bone_pose_rotation(finger).slerp(
					gait.repose.rotations[finger], (.64 + 2.0 * hand_swing) * weight))
	var heading := (rig.get_bone_global_pose(gait.head).basis *
			rig.get_bone_global_rest(gait.head).basis.inverse()) * Vector3.BACK
	rotate_in_rig(rig, gait.head, Vector3.UP, (look.x * .42 - atan2(heading.x, heading.z) * .48) * weight)
	rotate_in_rig(rig, gait.head, Vector3.RIGHT, (clampf(asin(clampf(heading.y, -1., 1.)), -.82, .82) * .50 - deg_to_rad(20.) + look.y * .32) * weight)


func rotate_in_rig(rig: Skeleton3D, bone: int, axis: Vector3, radians: float) -> void:
	var parent := rig.get_bone_parent(bone)
	var local_axis := rig.get_bone_global_pose(parent).basis.inverse() * axis
	var q := Quaternion(local_axis.normalized(), radians) * rig.get_bone_pose_rotation(bone)
	rig.set_bone_pose_rotation(bone, q.normalized())
