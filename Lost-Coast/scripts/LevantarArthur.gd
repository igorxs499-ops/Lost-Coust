extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const FootSupport := preload("res://scripts/ApoioDosPes.gd")
const HandSupport := preload("res://scripts/ApoioDasMaosArthur.gd")
const Beach := preload("res://scripts/Beach.gd")
const DURATION := 1.65

var gait: Gait
var feet: FootSupport
var hands: HandSupport
var active := false
var progress := 0.0
var start_rotation: Array[Quaternion] = []
var start_hips := Vector3.ZERO
var start_boots: Array[Transform3D] = []


func _init(controller: Gait, foot_support: FootSupport, hand_support: HandSupport) -> void:
	gait = controller
	feet = foot_support
	hands = hand_support


func begin() -> void:
	var rig := gait.skeleton
	active = true
	progress = 0.0
	start_hips = rig.get_bone_pose_position(gait.hips)
	start_rotation.clear()
	start_boots.clear()
	for bone in rig.get_bone_count():
		start_rotation.append(rig.get_bone_pose_rotation(bone))
	for foot in feet.feet:
		start_boots.append(rig.global_transform * rig.get_bone_global_pose(foot.ankle))
	feet.reset()


func advance(delta: float) -> float:
	progress = minf(1.0, progress + delta / DURATION)
	return 1.0 - smoothstep(.12, 1.0, progress)


func pose(beach: Beach, delta: float) -> void:
	if progress >= 1.0:
		active = false
		return

	var rig := gait.skeleton
	var inverse := rig.global_transform.affine_inverse()
	var body := smoothstep(.13, .96, progress)
	var load := smoothstep(0., .19, progress) * (1.0 - smoothstep(.36, .70, progress))
	var end_boots: Array[Transform3D] = []
	for foot in feet.feet:
		end_boots.append(rig.global_transform * rig.get_bone_global_pose(foot.ankle))

	for bone in rig.get_bone_count():
		rig.set_bone_pose_rotation(bone, start_rotation[bone].slerp(rig.get_bone_pose_rotation(bone), body))
	var hips := start_hips.lerp(rig.get_bone_pose_position(gait.hips), body)
	rig.set_bone_pose_position(gait.hips, hips + Vector3(-.030, .008, .075) * load)
	lean(gait.spine, deg_to_rad(8.) * load)
	lean(gait.chest, deg_to_rad(5.) * load)

	for i in feet.feet.size():
		var foot := feet.feet[i]
		var rear := foot.lane > 0.0
		# The front boot bears weight until the rear boot comes forward.
		var step := smoothstep(.25, .61, progress) if rear else smoothstep(.58, .91, progress)
		var origin := start_boots[i].origin.lerp(end_boots[i].origin, step)
		var basis := start_boots[i].basis.orthonormalized().slerp(end_boots[i].basis.orthonormalized(), step)
		var heel: Vector3 = basis * foot.heel_local
		var toe: Vector3 = basis * (rig.get_bone_pose_position(foot.toe) +
				rig.get_bone_pose_rotation(foot.toe) * foot.tip_local)
		origin.y = maxf(origin.y, feet.supported_height(foot, beach, origin, heel, toe))
		origin.y += sin(PI * step) * (.034 if rear else .024)
		var local_origin := inverse * origin
		var local_basis := inverse.basis * basis
		feet.solve(foot, local_origin, local_basis, 1.0, 0.0, Vector3.ZERO, delta)
		if rear and progress < .45 and not feet.knee_probes.is_empty():
			for attempt in 3:
				var margin := lerpf(.003, .012, smoothstep(0., .15, progress))
				var lift := margin - feet.knee_clearance(foot, beach)
				if lift <= .0007:
					break
				var knee := rig.get_bone_global_pose(foot.shin).origin
				knee.y += minf(.045, lift * .87)
				feet.solve(foot, local_origin, local_basis, 1.0, 1.0, knee)

	var push := (1.0 - smoothstep(.31, .69, progress)) * smoothstep(0., .12, progress)
	hands.brace_right_knee(push)
	var release := smoothstep(.015, .18, progress) * (1.0 - smoothstep(.23, .55, progress))
	hands.lift_left_hand(.108 * release)


func lean(bone: int, angle: float) -> void:
	var rig := gait.skeleton
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis.orthonormalized()
	var axis := parent.inverse() * Vector3.RIGHT
	var current := rig.get_bone_pose_rotation(bone)
	rig.set_bone_pose_rotation(bone, (Quaternion(axis.normalized(), angle) * current).normalized())
