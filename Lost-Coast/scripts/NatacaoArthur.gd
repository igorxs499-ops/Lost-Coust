extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const SURFACE_DRAFT := .82
const SPEED := 3.10
const VERTICAL_SPEED := 2.75
const CAPSULE_HEIGHT := 1.1
const EDGE_MARGIN := .35

var active := false
var draft := SURFACE_DRAFT
var clock := 0.0
var pitch := 0.0
var gait: Gait
var rig: Skeleton3D
var limbs: Array[PackedInt32Array] = []


func _init(controller: Gait) -> void:
	gait = controller
	rig = gait.skeleton
	for side in [".L", ".R"]:
		var row := PackedInt32Array()
		for part in ["UpperArm", "Forearm", "Hand", "Thigh", "Shin"]:
			row.append(rig.find_bone(part + side))
		limbs.append(row)


func begin(submersion: float) -> void:
	active = true
	draft = maxf(SURFACE_DRAFT, submersion)
	pitch = deg_to_rad(45.)
	clock = 0.0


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


func aim(parent: int, child: int, direction: Vector3) -> void:
	var from := rig.get_bone_global_pose(child).origin - rig.get_bone_global_pose(parent).origin
	turn(parent, Basis(Quaternion(from.normalized(), direction.normalized())))


func turn(bone: int, offset: Basis) -> void:
	var basis := offset * rig.get_bone_global_pose(bone).basis
	var parent := rig.get_bone_parent(bone)
	if parent >= 0:
		basis = rig.get_bone_global_pose(parent).basis.inverse() * basis
	rig.set_bone_pose_rotation(bone, basis.orthonormalized().get_rotation_quaternion())
