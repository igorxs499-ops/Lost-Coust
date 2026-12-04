extends Node3D

const Online := preload("res://scripts/CoastOnline.gd")
const ArthurScene := preload("res://scenes/ArthurJogavel.tscn")

var actor: CharacterBody3D
var rig: Skeleton3D
var hips: int
var target: Vector3
var yaw: float
var pelvis: Vector3
var rotations: Array[Quaternion] = []
var ready_pose := false


func _ready() -> void:
	actor = ArthurScene.instantiate()
	actor.collision_layer = 0
	actor.collision_mask = 0
	add_child(actor)
	rig = actor.skeleton
	hips = actor.gait.hips
	rotations.resize(Online.BONE_COUNT)


func receive(packet: PackedByteArray) -> void:
	var decoded := Online.decode_position(packet)
	var received_pelvis := Vector3(packet.decode_float(17), packet.decode_float(21), packet.decode_float(25))
	if not decoded.is_finite() or not received_pelvis.is_finite():
		return
	target = Vector3(decoded.x, decoded.y, decoded.z)
	yaw = decoded.w
	pelvis = received_pelvis
	for bone in rotations.size():
		var offset := Online.HEADER_BYTES + 8 * bone
		var q := Quaternion(packet.decode_s16(offset), packet.decode_s16(offset + 2),
				packet.decode_s16(offset + 4), packet.decode_s16(offset + 6)) / 32767.0
		rotations[bone] = q.normalized() if q.length_squared() > .01 else Quaternion.IDENTITY
	if not ready_pose:
		ready_pose = true
		_apply_pose(1.0)
		actor.show()


func _process(delta: float) -> void:
	if ready_pose:
		_apply_pose(1.0 - exp(-20.0 * delta))


func _apply_pose(weight: float) -> void:
	if actor.global_position.distance_squared_to(target) > 49.0:
		actor.global_position = target
	else:
		actor.global_position = actor.global_position.lerp(target, weight)
	actor.model.rotation.y = lerp_angle(actor.model.rotation.y, yaw, weight)
	rig.set_bone_pose_position(hips, rig.get_bone_pose_position(hips).lerp(pelvis, weight))
	for bone in rotations.size():
		rig.set_bone_pose_rotation(bone, rig.get_bone_pose_rotation(bone).slerp(rotations[bone], weight))
