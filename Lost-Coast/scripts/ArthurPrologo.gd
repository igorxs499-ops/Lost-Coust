extends Node3D

const Model := preload("res://assets/prologo/arthur-prologo.glb")
const Hair := preload("res://scripts/ArthurCabelo.gd")
const Deformacao := preload("res://scripts/ArthurDeformacao.gd")

var player: AnimationPlayer
var skeleton: Skeleton3D
var hair: Node
var jaw := -1
var jaw_rest := Quaternion.IDENTITY
var jaw_axis := Vector3.RIGHT
var eye_ids := PackedInt32Array()
var eye_bases: Array[Basis] = []
var current_clip := ""
var deformacao: Deformacao
var blend_ids := PackedInt32Array()
var blend_from: Array[Quaternion] = []
var blend_root := Vector3.ZERO
var blend_left := 0.
var root_motion := -1

const BLEND_TIME := .16


func _ready() -> void:
	var model := Model.instantiate()
	model.name = "Modelo"
	add_child(model)
	# A pose deitada sai dos limites da malha em repouso.
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		mesh.extra_cull_margin = 1.45
	player = model.find_child("AnimationPlayer", true, false)
	skeleton = model.find_child("Skeleton3D", true, false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	deformacao = Deformacao.new(skeleton)
	# O crossfade é reservado à base animada. As juntas de detalhe têm seu próprio controle.
	for group: Array in Deformacao.profile.legado.values():
		for bone_name: String in group:
			blend_ids.append(skeleton.find_bone(bone_name))
	root_motion = skeleton.find_bone("root")
	jaw = skeleton.find_bone("jaw")
	if jaw >= 0:
		jaw_rest = skeleton.get_bone_pose_rotation(jaw)
		jaw_axis = (skeleton.get_bone_global_rest(jaw).basis.inverse() * Vector3.RIGHT).normalized()
	for eye_name in ["eye.L","eye.R"]:
		var eye := skeleton.find_bone(eye_name)
		eye_ids.append(eye)
		eye_bases.append(skeleton.get_bone_global_rest(eye).basis.inverse())
	hair = Hair.new()
	hair.modelo_path = NodePath("../Modelo")
	add_child(hair)
	visibility_changed.connect(_update_hair)
	_update_hair()


func _update_hair() -> void:
	hair.set_process(is_visible_in_tree())


func perform(clip: String, seconds: float, voice: float = 0., wind: bool = false, loop: bool = false) -> void:
	if current_clip != clip:
		if not current_clip.is_empty():
			blend_from.resize(blend_ids.size())
			for i in blend_ids.size():
				blend_from[i] = skeleton.get_bone_pose_rotation(blend_ids[i])
			blend_root = skeleton.get_bone_pose_position(root_motion)
			blend_left = BLEND_TIME
		player.play(clip)
		current_clip = clip
	var duration := player.get_animation(clip).length
	var cursor := fposmod(seconds, duration) if loop else clampf(seconds, 0., duration)
	player.seek(cursor, true)
	if blend_left > 0.:
		blend_left = maxf(0., blend_left - get_process_delta_time())
		var weight := smoothstep(0., BLEND_TIME, blend_left)
		for i in blend_ids.size():
			var bone := blend_ids[i]
			var rotation := skeleton.get_bone_pose_rotation(bone)
			skeleton.set_bone_pose_rotation(bone, rotation.slerp(blend_from[i], weight))
		skeleton.set_bone_pose_position(root_motion, skeleton.get_bone_pose_position(root_motion).lerp(blend_root, weight))
	var jaw_open := deformacao.atuar(clip, cursor / duration, voice, wind, get_process_delta_time())
	if jaw >= 0:
		skeleton.set_bone_pose_rotation(jaw, jaw_rest * Quaternion(jaw_axis, -.19 * jaw_open))
	for i in eye_ids.size():
		var eye := eye_ids[i]
		var direction := deformacao.olhar
		var pitch := Quaternion((eye_bases[i]*Vector3.RIGHT).normalized(),direction.y)
		var yaw := Quaternion((eye_bases[i]*Vector3.UP).normalized(),direction.x)
		skeleton.set_bone_pose_rotation(eye,skeleton.get_bone_rest(eye).basis.get_rotation_quaternion()*yaw*pitch)
	hair.vento = wind
	hair.atualiza_couro()


func cut_pose() -> void:
	current_clip = ""
	blend_left = 0.


func wrist(side: String) -> Vector3:
	return landmark("wrist." + side)


func landmark(bone_name: String) -> Vector3:
	var id := skeleton.find_bone(bone_name)
	return skeleton.to_global(skeleton.get_bone_global_pose(id).origin)
