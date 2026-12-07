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
	var pant := breath.gasp if breath.breathing else 0.0
	var flow_blend := 1.0 - maxf(swim.dive.weight, swim.land_mix) if swimming else 0.0
	var lean := swim.current_lean * flow_blend
	var brace := swim.current_load * flow_blend
	if maxf(pant, struggle) < .005 and absf(lean) < .002 and brace < .005:
		clock = 0.0
		return
	clock = fposmod(clock + delta * lerpf(4.1, 6.8, maxf(struggle, pant)), TAU)
	var rig := swim.rig
	for i in joints.size():
		base_rotations[i] = rig.get_bone_pose_rotation(joints[i])
	applied = true
	var inhale := .5 + .5 * sin(clock)
	var chest := sin(clock) * .028 * pant - .13 * struggle * inhale + .052 * brace
	swim.turn(swim.gait.spine, Basis(Vector3.RIGHT, chest * .55) * Basis(Vector3.BACK, lean * .58))
	swim.turn(swim.gait.chest, Basis(Vector3.RIGHT, chest) * Basis(Vector3.BACK, lean * .42))
	swim.turn(swim.gait.head, Basis(Vector3.RIGHT, -.14 * struggle - .026 * pant * inhale))
	if struggle <= .005:
		return
	for i in swim.limbs.size():
		var row := swim.limbs[i]
		var side := 1.0 if i == 0 else -1.0
		var sweep := sin(clock + PI * i)
		var lift := .5 + .5 * sweep
		swim.aim(row[0], row[1], Vector3(side * (.56 + .18 * lift), .20 + .73 * lift, .44 - .57 * lift))
		swim.aim(row[1], row[2], Vector3(-side * .24, .35 + .53 * lift, .72 - .65 * lift))
		for slot in [0, 1]:
			var joint: int = row[slot]
			var base := base_rotations[3 + i * 4 + slot]
			rig.set_bone_pose_rotation(joint, base.slerp(rig.get_bone_pose_rotation(joint), struggle * .82))
		swim.turn(row[3], Basis(Vector3.RIGHT, .20 * sweep * struggle))
		swim.turn(row[4], Basis(Vector3.RIGHT, -.26 * maxf(0.0, sweep) * struggle))


func collapsed(swim: Swim, age: float, waves: Vector2) -> void:
	var rig := swim.rig
	var gait := swim.gait
	for bone in rig.get_bone_count():
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var hips := gait.rest[gait.hips]
	hips.y = .52
	rig.set_bone_pose_position(gait.hips, hips)
	for bone in [gait.spine, gait.chest]:
		rig.set_bone_pose_position(bone, gait.rest[bone])
	var roll := .13 + .22 * atan(waves.y)
	swim.turn(gait.hips, Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, 1.08 - .23 * atan(waves.x)))
	swim.turn(gait.spine, Basis(Vector3.RIGHT, .32))
	swim.turn(gait.chest, Basis(Vector3.RIGHT, .29))
	swim.turn(gait.head, Basis(Vector3.RIGHT, .27))
	for i in swim.limbs.size():
		var row := swim.limbs[i]
		var side := 1.0 if i == 0 else -1.0
		var foot := swim.underwater.feet.feet[i]
		swim.aim(row[0], row[1], Vector3(side * .24, -.91, -.11 + .12 * i))
		swim.aim(row[1], row[2], Vector3(side * .07, -.85, .30 - .13 * i))
		swim.aim(foot.thigh, foot.shin, Vector3(side * .12, -.80, -.47 + .16 * i))
		swim.aim(foot.shin, foot.ankle, Vector3(side * .08, -.43, -.88 + .10 * i))
	swim.blend_from_pose(smoothstep(0.0, .85, age))
