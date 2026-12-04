extends RefCounted

# Lateral load (metres), head yaw and pitch (degrees), shoulder counter-roll.
const POSES := [
	Vector4(0.001, 0.5, 0.1, 0.0),     # listening straight ahead
	Vector4(0.018, 3.7, 0.6, -1.1),    # resting on the left leg
	Vector4(-0.020, -2.8, 0.3, 1.1),   # settling back on the right
	Vector4(0.008, -6.4, -2.2, -0.4),  # scanning the horizon
	Vector4(-0.006, 4.5, 3.4, 0.5),    # checking the ground nearby
]
var rng := RandomNumberGenerator.new()
var bag: Array[int] = []
var variant := 0
var pose: Vector4 = POSES[0]
var start_pose := pose
var age := 0.0
var hold := 4.0
var fade := 1.8
var breath_phase := 0.0
var breath_period := 4.6
var exertion := 0.0
var inhale := 0.0
var gaze := Vector2.ZERO
var gaze_from := Vector2.ZERO
var gaze_to := Vector2.ZERO
var gaze_age := 0.0
var gaze_hold := 2.4
var blink_wait := 2.7
var blink_time := 1.0
var blink := 0.0
var bone_ids := {}
var rotations: Array[Quaternion] = []
var rest: Array[Quaternion] = []
var axes: Array[Basis] = []
var eyelids: MeshInstance3D
var lid_material := ShaderMaterial.new()

func _init(s: Skeleton3D) -> void:
	rng.randomize()
	for i in s.get_bone_count():
		bone_ids[String(s.get_bone_name(i))] = i
		rest.append(s.get_bone_rest(i).basis.orthonormalized().get_rotation_quaternion())
		axes.append(s.get_bone_global_rest(i).basis.orthonormalized().inverse())
	rotations = rest.duplicate()
	for side in [".L",".R"]:
		var sign_x := 1.0 if side == ".L" else -1.0
		angle("UpperArm"+side, Vector3(5.0, 0.0, -1.1*sign_x))
		angle("Forearm"+side, Vector3(-9.5, 1.2*sign_x, 1.7*sign_x))
		angle("Hand"+side, Vector3(3.0, 4.0*sign_x, 0.0))
		angle("Fingers"+side, Vector3(1.0, 0.0, -12.0*sign_x))
		angle("Fingertips"+side, Vector3(1.0, 0.0, -13.0*sign_x))
		angle("Thumb"+side, Vector3(-2.5, 3.0*sign_x, 2.0*sign_x))
		angle("Thigh"+side, Vector3(-2.5, 3.0*sign_x, -1.5*sign_x))
		angle("Shin"+side, Vector3(4.0, 0.0, 0.0))
		angle("Foot"+side, Vector3(-1.5, 0.0, 0.0))
	var socket := BoneAttachment3D.new()
	s.add_child(socket)
	socket.bone_name = "Head"
	eyelids = MeshInstance3D.new()
	socket.add_child(eyelids)
	eyelids.mesh = preload("res://assets/personagem/Palpebras.res")
	eyelids.transform = s.get_bone_global_rest(bone_ids["Head"]).affine_inverse()
	lid_material.shader = preload("res://shaders/Palpebras.gdshader")
	lid_material.set_shader_parameter("pele",preload("res://assets/personagem/Arthur-Jogavel_albedo.webp"))
	eyelids.material_override = lid_material
	eyelids.hide()

func angle(bone: String, degrees: Vector3) -> void:
	var i: int = bone_ids[bone]
	var basis := Basis.from_euler(degrees * (PI/180.0))
	var local := axes[i] * basis * axes[i].inverse()
	rotations[i] = (rest[i] * local.get_rotation_quaternion()).normalized()

func next_pose() -> void:
	if bag.is_empty():
		bag.assign([0,1,2,3,4])
		for i in range(4,0,-1):
			var j := rng.randi_range(0,i)
			var tmp := bag[i]
			bag[i] = bag[j]
			bag[j] = tmp
		if bag.back() == variant:
			var tmp := bag[0]
			bag[0] = bag[4]
			bag[4] = tmp
	start_pose = pose
	variant = bag.pop_back()
	age = 0.0
	fade = rng.randf_range(1.5,2.4)
	hold = fade + rng.randf_range(4.0,9.0)

func update(delta: float) -> void:
	age += delta
	if age >= hold:
		next_pose()
	pose = start_pose.lerp(POSES[variant], smoothstep(0.0,fade,age))
	breath_phase += delta * (1.+1.23*exertion) / breath_period
	if breath_phase >= 1.0:
		breath_phase -= 1.0
		breath_period = rng.randf_range(3.9,5.4)
	var t := breath_phase / .42 if breath_phase < .42 else (1.0-breath_phase)/.58
	inhale = smoothstep(0.0,1.0,t)
	gaze_age += delta
	if gaze_age >= gaze_hold:
		gaze_from = gaze
		gaze_to = Vector2(rng.randf_range(-1.8,1.8),rng.randf_range(-0.8,0.8))
		gaze_age = 0.0
		gaze_hold = rng.randf_range(1.8,5.4)
	gaze = gaze_from.lerp(gaze_to,smoothstep(0.0,.64,gaze_age))
	blink_wait -= delta
	blink_time += delta
	if blink_wait <= 0.0:
		blink_time = 0.0
		blink_wait = rng.randf_range(2.4,6.6)
	blink = smoothstep(0.0,.077,blink_time) * (1.0-smoothstep(.091,.235,blink_time))
	eyelids.visible = blink > .002
	if eyelids.visible:
		lid_material.set_shader_parameter("fechamento",blink)
	var yaw := pose.y + gaze.x
	var nod := pose.z + gaze.y
	angle("Hips",Vector3(0,0,-pose.w*.7))
	angle("Spine",Vector3(-.55*inhale,.10*yaw,pose.w*.45))
	angle("Chest",Vector3(-.65*inhale,.17*yaw,pose.w*.48))
	angle("Neck",Vector3(.33*nod,.25*yaw,-pose.w*.15))
	angle("Head",Vector3(.67*nod+.32*inhale,.48*yaw,-pose.w*.33))
	angle("Clavicle.L",Vector3(0,1.6,-3.1+.45*inhale))
	angle("Clavicle.R",Vector3(0,-1.8,3.4-.39*inhale))
