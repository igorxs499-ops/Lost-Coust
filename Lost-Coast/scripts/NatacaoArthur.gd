extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Beach := preload("res://scripts/Beach.gd")
const SURFACE_DRAFT := .82
const SPEED := 3.10
const VERTICAL_SPEED := 2.75
const CAPSULE_HEIGHT := 1.1
const EDGE_MARGIN := .35
const EXIT_DEPTH := 1.04
const EXIT_DURATION := .94
const RETURN_DURATION := .32

var active := false
var draft := SURFACE_DRAFT
var clock := 0.0
var pitch := 0.0
var gait: Gait
var rig: Skeleton3D
var limbs: Array[PackedInt32Array] = []
var exit_age := -1.
var return_age := -1.
var return_land_mix := 0.
var land_mix: float:
	get:
		if exiting:
			return smoothstep(0., EXIT_DURATION, exit_age)
		if active:
			return return_land_mix * (1. - smoothstep(0., RETURN_DURATION, return_age)) if return_age >= 0. else 0.
		return 1.
var exiting: bool:
	get: return exit_age >= 0.
var first_boot := 0
var outgoing_rotations: Array[Quaternion] = []
var outgoing_positions := PackedVector3Array()
var outgoing_boots: Array[Transform3D] = []
var exit_boot_targets := PackedVector3Array()


func _init(controller: Gait) -> void:
	gait = controller
	rig = gait.skeleton
	for side in [".L", ".R"]:
		var row := PackedInt32Array()
		for part in ["UpperArm", "Forearm", "Hand", "Thigh", "Shin"]:
			row.append(rig.find_bone(part + side))
		limbs.append(row)


func begin(submersion: float) -> void:
	if exiting:
		return_land_mix = land_mix
		capture_pose()
		return_age = 0.
	exit_age = -1.
	active = true
	draft = maxf(SURFACE_DRAFT, submersion)
	pitch = deg_to_rad(45.)
	clock = 0.0


func capture_pose() -> void:
	outgoing_rotations.resize(rig.get_bone_count())
	for bone in outgoing_rotations.size():
		outgoing_rotations[bone] = rig.get_bone_pose_rotation(bone)
	outgoing_positions = PackedVector3Array([rig.get_bone_pose_position(gait.hips),
			rig.get_bone_pose_position(gait.spine), rig.get_bone_pose_position(gait.chest)])


func begin_exit(support: Feet) -> void:
	capture_pose()
	outgoing_boots.clear()
	exit_boot_targets.clear()
	for foot in support.feet:
		var boot := rig.get_bone_global_pose(foot.ankle)
		outgoing_boots.append(boot)
		exit_boot_targets.append(boot.origin)
	var left := outgoing_boots[0].origin
	var right := outgoing_boots[1].origin
	first_boot = 0 if left.y - .30 * left.z <= right.y - .30 * right.z else 1
	exit_age = 0.
	return_age = -1.


func blend_from_pose(mix: float) -> void:
	for bone in outgoing_rotations.size():
		var target := rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, outgoing_rotations[bone].slerp(target, mix))
	for i in outgoing_positions.size():
		var bone: int = [gait.hips, gait.spine, gait.chest][i]
		rig.set_bone_pose_position(bone, outgoing_positions[i].lerp(rig.get_bone_pose_position(bone), mix))


func finish_exit_pose(delta: float, grounded: bool, support: Feet, beach: Beach) -> void:
	exit_age += delta
	if exit_age >= EXIT_DURATION:
		exit_age = -1.
		return

	# Keep the outgoing weight shift, but guide each boot under its own hip
	# before transferring it to the normal terrain contact.
	var landing_boots: Array[Transform3D] = []
	var walking_rotations: Array[Quaternion] = []
	for foot in support.feet:
		landing_boots.append(rig.get_bone_global_pose(foot.ankle))
		walking_rotations.append(rig.get_bone_pose_rotation(foot.thigh))
		walking_rotations.append(rig.get_bone_pose_rotation(foot.shin))
	blend_from_pose(land_mix)

	var guide_weight := smoothstep(.02, .23, exit_age) * (1. - smoothstep(.78, EXIT_DURATION, exit_age))
	for i in support.feet.size():
		var foot := support.feet[i]
		var delay := 0. if i == first_boot else .095
		var tuck := smoothstep(.018 + delay, .40 + delay, exit_age)
		var load := smoothstep(.22 + delay, .62 + delay, exit_age)
		var source := outgoing_boots[i]
		var goal := landing_boots[i]
		var gathered := goal.origin + Vector3(.009 * foot.lane, .12, -.13)
		var target := source.origin.lerp(gathered, tuck).lerp(goal.origin, load)
		target.x = foot.lane * clampf(target.x * foot.lane, .078, .238)
		exit_boot_targets[i] = exit_boot_targets[i].move_toward(target, delta * (3.9 if grounded else 3.1))

		var orientation := source.basis.orthonormalized().slerp(goal.basis.orthonormalized(), smoothstep(.02, .72 + delay, exit_age))
		var ankle := exit_boot_targets[i]
		if grounded:
			var world := rig.global_transform
			var basis := world.basis * orientation
			var toe := rig.get_bone_rest(foot.toe) * foot.tip_local
			var world_ankle := world * ankle
			var floor_y := support.supported_height(foot, beach, world_ankle, basis * foot.heel_local, basis * toe)
			ankle.y += maxf(0., floor_y - world_ankle.y) * smoothstep(.035, .25, exit_age)
		var swimming_rotations: Array[Quaternion] = [rig.get_bone_pose_rotation(foot.thigh),
				rig.get_bone_pose_rotation(foot.shin), rig.get_bone_pose_rotation(foot.ankle)]
		rig.set_bone_pose_rotation(foot.thigh, walking_rotations[i * 2])
		rig.set_bone_pose_rotation(foot.shin, walking_rotations[i * 2 + 1])
		var knee_hint := Vector3(.105 * foot.lane, .12 * (1. - load), 1.)
		support.solve(foot, ankle, orientation, 0., 0., Vector3.ZERO, 0., knee_hint)
		var joints := [foot.thigh, foot.shin, foot.ankle]
		for j in joints.size():
			var joint: int = joints[j]
			rig.set_bone_pose_rotation(joint, swimming_rotations[j].slerp(rig.get_bone_pose_rotation(joint), guide_weight))


func move(delta: float, actor: CharacterBody3D, direction: Vector3, lift: float,
		water_level: float, floor_y: float, map_limit: float) -> void:
	var largest_draft := maxf(SURFACE_DRAFT, water_level - floor_y - .065)
	draft = clampf(draft - lift * VERTICAL_SPEED * delta, SURFACE_DRAFT, largest_draft)
	var goal_y := water_level - draft
	var vertical := clampf((goal_y - actor.global_position.y) * 5.4, -VERTICAL_SPEED, VERTICAL_SPEED)
	var horizontal := actor.velocity.slide(Vector3.UP)
	horizontal = horizontal.move_toward(direction * SPEED, (5.4 if not direction.is_zero_approx() else 5.8) * delta)
	var current := actor.global_position
	var edge := map_limit - EDGE_MARGIN
	var next := (current + horizontal * delta).clamp(Vector3(-edge, -INF, -edge), Vector3(edge, INF, edge))
	actor.velocity.x = (next.x - current.x) / delta
	actor.velocity.z = (next.z - current.z) / delta
	actor.velocity.y = move_toward(actor.velocity.y, vertical, 9.2 * delta)
	actor.move_and_slide()


func pose(delta: float, speed: float, vertical: float) -> void:
	var travel := smoothstep(.05, SPEED, speed)
	var submerged := smoothstep(.15, .75, draft - SURFACE_DRAFT)
	clock += delta * lerpf(3.2, 6.8, travel)
	gait.repose.update(delta)
	for bone in rig.get_bone_count():
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	for bone in [gait.spine, gait.chest]:
		rig.set_bone_pose_position(bone, gait.rest[bone])
	var nominal := lerpf(38., 78., maxf(travel, submerged))
	var slope := clampf(vertical * 8.0, -24.0, 19.0) * submerged
	pitch = lerpf(pitch, deg_to_rad(nominal - slope), 1.0 - exp(-7.0 * delta))
	var bob := sin(clock * 2.) * .026
	var hip := gait.rest[gait.hips]
	hip.y = lerpf(.68, .54, submerged) + bob
	rig.set_bone_pose_position(gait.hips, hip)
	turn(gait.hips, Basis(Vector3.RIGHT, pitch))
	turn(gait.spine, Basis(Vector3.RIGHT, deg_to_rad(-8.)))
	turn(gait.head, Basis(Vector3.RIGHT, deg_to_rad(-23.)))

	for i in limbs.size():
		var row := limbs[i]
		var side := 1.0 if i == 0 else -1.0
		var phase := clock + i * PI
		var reach := cos(phase)
		var recover := maxf(0.0, sin(phase))
		var pull := minf(0.0, sin(phase))
		var shoulder_dir := Vector3(side * lerpf(.38, .22, travel), -.13 + lerpf(.46, .19, submerged) * recover + .36 * pull,
				lerpf(.22, .42, travel) + .74 * reach * travel)
		var forearm_dir := Vector3(-side * .24, -.28 + lerpf(.56, .23, submerged) * recover,
				.68 + .37 * reach - .59 * pull)
		aim(row[0], row[1], shoulder_dir)
		aim(row[1], row[2], forearm_dir)
		turn(row[3], Basis(Vector3.RIGHT, sin(phase * 2.0 + i * PI) * lerpf(.17, .34, travel)))
		turn(row[4], Basis(Vector3.RIGHT, -.15 - maxf(0.0, sin(phase * 2.0 + i * PI)) * .36))
	if return_age >= 0.:
		return_age += delta
		blend_from_pose(smoothstep(0., RETURN_DURATION, return_age))
		if return_age >= RETURN_DURATION:
			return_age = -1.


func aim(parent: int, child: int, direction: Vector3) -> void:
	var from := rig.get_bone_global_pose(child).origin - rig.get_bone_global_pose(parent).origin
	turn(parent, Basis(Quaternion(from.normalized(), direction.normalized())))


func turn(bone: int, offset: Basis) -> void:
	var basis := offset * rig.get_bone_global_pose(bone).basis
	var parent := rig.get_bone_parent(bone)
	if parent >= 0:
		basis = rig.get_bone_global_pose(parent).basis.inverse() * basis
	rig.set_bone_pose_rotation(bone, basis.orthonormalized().get_rotation_quaternion())
