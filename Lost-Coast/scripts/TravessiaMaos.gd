extends Node3D

var upper: Array[MeshInstance3D] = []
var lower: Array[MeshInstance3D] = []
var hands: Array[Node3D] = []
var sleeve_tint := Color("#37423e")
var skin_tint := Color("#966648")


func _ready() -> void:
	var sleeve := pigment(sleeve_tint, .88)
	var cuff := pigment(Color("#202b2a"), .94)
	var skin := pigment(skin_tint, .76)
	for arm in 2:
		upper.append(capsule(.087, sleeve, self))
		lower.append(capsule(.064, sleeve, self))
		var hand := Node3D.new()
		add_child(hand)
		hands.append(hand)

		var end := capsule(.054, cuff, hand)
		end.position = Vector3(0.,0.,.020)
		end.scale.y = .075
		end.rotation.x = PI*.5

		var palm := oval(Vector3(.047,.030,.066), skin, hand)
		palm.position.z = -.052
		for finger in 4:
			var x := (finger-1.5)*.022
			var length := [.053,.061,.060,.043][finger] as float
			var joint := oval(Vector3(.0115,.013,length*.57), skin, hand)
			joint.position = Vector3(x,.003,-.093-length*.32)
			var tip := oval(Vector3(.009,.011,.025), skin, hand)
			tip.position = Vector3(x,-.017,-.096-length*.65)
			tip.rotation.x = -.79
		var thumb := oval(Vector3(.017,.018,.046), skin, hand)
		var sign_ := 1.0 if arm == 0 else -1.0
		thumb.position = Vector3(.055*sign_,-.006,-.048)
		thumb.rotation.y = -.42*sign_
	hide()


func set_pose(left: Vector3, right: Vector3, aim: Vector3) -> void:
	var points := [left,right]
	for i in 2:
		var sign_ := -1.0 if i==0 else 1.0
		var shoulder := Vector3(sign_*.30,-.35,.15)
		var hand: Vector3 = points[i]
		var elbow := shoulder.lerp(hand,.46) + Vector3(.063*sign_,-.14,.075)
		span(upper[i],shoulder,elbow)
		span(lower[i],elbow,hand)
		hands[i].position = hand
		hands[i].basis = Basis.looking_at(aim.normalized(),Vector3.UP).rotated(Vector3.FORWARD,-.17*sign_)


func set_prop_arm(shoulder: Vector3, elbow: Vector3, wrist: Vector3, aim: Vector3) -> void:
	for part in [upper[0], lower[0], hands[0]]:
		part.hide()
	span(upper[1], shoulder, elbow)
	span(lower[1], elbow, wrist)
	hands[1].position = wrist
	hands[1].basis = Basis.looking_at(aim.normalized(), Vector3.UP)


func span(limb: MeshInstance3D, start: Vector3, end: Vector3) -> void:
	var direction := end-start
	var up := direction.normalized()
	var reference := Vector3.RIGHT if absf(up.dot(Vector3.FORWARD)) > .98 else Vector3.FORWARD
	var x := reference.cross(up).normalized()
	limb.position = (start+end)*.5
	limb.basis = Basis(x,up,x.cross(up)).scaled_local(Vector3(1.,direction.length()+.12,1.))


func pigment(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material


func capsule(radius: float, material: Material, parent: Node3D) -> MeshInstance3D:
	var limb := CapsuleMesh.new()
	limb.radius = radius
	limb.height = 1.
	limb.radial_segments = 12
	limb.rings = 8
	limb.material = material
	return add_mesh(limb,parent)


func oval(dims: Vector3, material: Material, parent: Node3D) -> MeshInstance3D:
	var form := SphereMesh.new()
	form.radial_segments = 10
	form.rings = 6
	form.radius = 1.
	form.height = 2.
	form.material = material
	var node := add_mesh(form,parent)
	node.scale = dims
	return node


func add_mesh(resource: Mesh, parent: Node3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = resource
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node
