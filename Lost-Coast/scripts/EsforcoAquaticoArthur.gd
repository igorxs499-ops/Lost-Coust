extends RefCounted

const Swim := preload("res://scripts/NatacaoArthur.gd")
const Breath := preload("res://scripts/FolegoArthur.gd")

var joints := PackedInt32Array()
var base_rotations: Array[Quaternion] = []
var clock := 0.0
var applied := false


func setup(swim: Swim) -> void:
	joints.append_array(PackedInt32Array([swim.gait.spine, swim.gait.chest, swim.gait.head]))
	for limb in swim.limbs:
		joints.append_array(PackedInt32Array([limb[0], limb[1], limb[3], limb[4]]))
	base_rotations.resize(joints.size())


func restore(rig: Skeleton3D) -> void:
	if not applied:
		return
	for i in joints.size():
		rig.set_bone_pose_rotation(joints[i], base_rotations[i])
	applied = false


func pose(delta: float, swim: Swim, breath: Breath, swimming: bool) -> void:
	var struggle := breath.distress if swimming else 0.0
	var limp := breath.limp if swimming else 0.0
	var pant := breath.gasp if breath.breathing else 0.0
	if maxf(pant, maxf(struggle, limp)) < .005:
		clock = 0.0
		return
	clock = fposmod(clock + delta * lerpf(4.1, 6.8, maxf(struggle, pant)), TAU)
	var rig := swim.rig
	for i in joints.size():
		base_rotations[i] = rig.get_bone_pose_rotation(joints[i])
	applied = true
	var inhale := .5 + .5 * sin(clock)
	var chest := sin(clock) * .028 * pant - .13 * struggle * inhale + .17 * limp
	swim.turn(swim.gait.spine, Basis(Vector3.RIGHT, chest * .55))
	swim.turn(swim.gait.chest, Basis(Vector3.RIGHT, chest))
	swim.turn(swim.gait.head, Basis(Vector3.RIGHT, -.095 * struggle - .026 * pant * inhale + .28 * limp))
	if struggle + limp <= .005:
		return
	for i in swim.limbs.size():
		var row := swim.limbs[i]
		var side := 1.0 if i == 0 else -1.0
		var sweep := sin(clock + PI * i)
		var lift := .5 + .5 * sweep
		swim.aim(row[0], row[1], Vector3(side * (.56 + .18 * lift), .20 + .73 * lift, .44 - .57 * lift)
				.lerp(Vector3(side * .18, -.91, -.19), limp))
		swim.aim(row[1], row[2], Vector3(-side * .24, .35 + .53 * lift, .72 - .65 * lift)
				.lerp(Vector3(side * .07, -.97, .19), limp))
		for slot in [0, 1]:
			var joint: int = row[slot]
			var base := base_rotations[3 + i * 4 + slot]
			rig.set_bone_pose_rotation(joint, base.slerp(rig.get_bone_pose_rotation(joint), maxf(struggle * .82, limp)))
		swim.turn(row[3], Basis(Vector3.RIGHT, .20 * sweep * struggle - .22 * limp))
		swim.turn(row[4], Basis(Vector3.RIGHT, -.26 * maxf(0.0, sweep) * struggle - .13 * limp))
