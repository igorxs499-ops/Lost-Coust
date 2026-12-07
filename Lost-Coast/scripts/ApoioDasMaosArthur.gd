extends RefCounted

const Beach := preload("res://scripts/Beach.gd")

# Offset from the palm pad to the wrist, measured from Arthur's skinned hand.
const PALM_REACH := .052
const PALM_HEIGHT := .024
const LIGHT_HAND_ADVANCE := .034
const LIGHT_HAND_LIFT := .054
const TOUCH_DIRECTION := Vector3(.15, 0., 1.)
const PALM_ROLL := deg_to_rad(78.)
const GROUND_MASK := 3
const REST_SHOULDER := Vector3(.209, .592, .231)
# Contact points on the fingertips and lower palm of Arthur_Meigan, surface 0.
const CONTACT_VERTICES := [934, 1067, 1077, 1107, 1113, 1118, 1145, 1158, 1159, 1160, 1162, 1165,
		18763, 18818, 18819, 18820, 25360, 25362, 25584, 25644, 25817, 25818, 25819, 25820,
		25862]

# Samples of the kneecap fabric and the resting right hand on the same mesh.
const RIGHT_KNEE_VERTICES := [10126, 10132, 10995, 11054, 11056, 11388, 11396, 11797, 11798, 11799,
		11800, 11803, 11806, 12997, 13000, 13001, 13003, 13534, 14351, 14352,
		15483, 15673, 15678, 15684, 21837, 22185, 22189, 22425, 22426, 22429,
		22433, 22436, 22505, 22507, 22508, 22618, 22619, 22621, 22628, 23373,
		23375, 23380, 23851, 23862, 23869, 23921, 23922, 23923, 23924, 32014,
		32976, 32981, 33179, 33180, 33181, 33193, 33204, 33462, 34172, 36012,
		36020, 36024, 36133, 36134, 36135]
const RIGHT_PALM_VERTICES := [17044, 17045, 17046, 17048, 17049, 17050, 17051, 17055, 17056, 17057,
		17060, 17061, 17063, 17169, 17170, 17172, 17173, 17174, 17176, 17178,
		17347, 17348, 17350, 17351, 17356, 17361, 17363, 17457, 17490, 17492,
		17497, 17504, 17536, 17538, 17541, 17543, 17619, 17647, 17649, 17660,
		17671, 17674, 17676, 17677, 17695, 17729, 17731, 17757, 17770, 17803,
		17804, 17806, 17808, 17828, 17829, 17832, 17869, 17878, 17896, 18007,
		18033, 18039, 18194, 18267, 24357, 24358, 24359, 24367, 24368, 24433,
		24437, 24439, 24440, 24507, 24554, 24623, 24676, 37037, 37039, 37046,
		37169, 37173, 37175, 37182, 37187, 37290, 37293, 37297, 37318, 37468,
		37637]

class HandProbe:
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var points := PackedVector3Array()

class Arm:
	var side: float
	var upper: int
	var forearm: int
	var hand: int
	var knee: int
	var digits: PackedInt32Array
	var upper_length: float
	var forearm_length: float
	var palm_frame: Basis
	var has_ground := false
	var planted: Vector3
	var orientation: Basis
	var normal: Vector3

var rig: Skeleton3D
var arms: Array[Arm] = []
var query := PhysicsRayQueryParameters3D.new()
var probes: Array[HandProbe] = []
var right_knee_probes: Array[HandProbe] = []
var right_palm_probes: Array[HandProbe] = []


func _init(skeleton: Skeleton3D, ids: Dictionary) -> void:
	rig = skeleton
	query.collision_mask = GROUND_MASK
	for suffix: String in [".L", ".R"]:
		var arm := Arm.new()
		arm.side = 1.0 if suffix == ".L" else -1.0
		arm.upper = ids["UpperArm" + suffix]
		arm.forearm = ids["Forearm" + suffix]
		arm.hand = ids["Hand" + suffix]
		arm.knee = ids["Shin" + suffix]
		arm.digits = PackedInt32Array([ids["Fingers" + suffix], ids["Fingertips" + suffix],
				ids["Thumb" + suffix], ids["ThumbTip" + suffix]])
		var shoulder := rig.get_bone_global_rest(arm.upper).origin
		var elbow := rig.get_bone_global_rest(arm.forearm).origin
		var wrist := rig.get_bone_global_rest(arm.hand)
		arm.upper_length = shoulder.distance_to(elbow)
		arm.forearm_length = elbow.distance_to(wrist.origin)
		var fingers := wrist.affine_inverse() * rig.get_bone_global_rest(arm.digits[0]).origin
		var thumb := wrist.affine_inverse() * rig.get_bone_global_rest(arm.digits[2]).origin
		arm.palm_frame = palm_basis(fingers, thumb)
		arms.append(arm)


func set_hand_mesh(meshes: Array[MeshInstance3D]) -> void:
	for model in meshes:
		if model.name != &"Arthur_Meigan" or model.skin == null:
			continue
		var data := model.mesh.surface_get_arrays(0)
		probes = make_probes(model.skin, data, CONTACT_VERTICES)
		right_knee_probes = make_probes(model.skin, data, RIGHT_KNEE_VERTICES)
		right_palm_probes = make_probes(model.skin, data, RIGHT_PALM_VERTICES)
		return


func make_probes(skin: Skin, data: Array, vertices: Array) -> Array[HandProbe]:
	var samples: Array[HandProbe] = []
	var positions: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	if vertices.back() >= positions.size():
		return samples
	var bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var count: int = bones.size() / positions.size()
	for vertex: int in vertices:
		var probe := HandProbe.new()
		for influence in count:
			var index := vertex * count + influence
			if weights[index] <= .001:
				continue
			var bind := bones[index]
			var bone := rig.find_bone(skin.get_bind_name(bind))
			if bone < 0:
				bone = skin.get_bind_bone(bind)
			probe.bones.append(bone)
			probe.weights.append(weights[index])
			probe.points.append(skin.get_bind_pose(bind) * positions[vertex])
		samples.append(probe)
	return samples


func skin_point(probe: HandProbe) -> Vector3:
	var point := Vector3.ZERO
	for i in probe.bones.size():
		point += (rig.get_bone_global_pose(probe.bones[i]) * probe.points[i]) * probe.weights[i]
	return point


func hand_clearance(beach: Beach, arm: Arm) -> float:
	var floor_point := rig.to_global(arm.planted)
	var normal := (rig.global_basis * arm.normal).normalized()
	var on_prop := floor_point.y > beach.surface(Vector2(floor_point.x, floor_point.z)) + .008
	var clearance := INF
	for probe in probes:
		var point := rig.to_global(skin_point(probe))
		var plane_height := floor_point.y - (normal.x * (point.x - floor_point.x)
				+ normal.z * (point.z - floor_point.z)) / maxf(.6, normal.y)
		var sand := beach.surface(Vector2(point.x, point.z))
		clearance = minf(clearance, point.y - (maxf(sand, plane_height) if on_prop else sand))
	return clearance


func find_left_contact(arm: Arm, point: Vector3) -> bool:
	var probe := rig.to_global(point)
	query.from = probe + Vector3.UP * .65
	query.to = probe - Vector3.UP * .80
	var hit := rig.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or (hit.normal as Vector3).y < .6:
		return false
	arm.normal = (rig.global_basis.inverse() * Vector3(hit.normal)).normalized()
	arm.planted = rig.to_local(hit.position)
	return true


func prepare_left_contact(weight: float) -> float:
	var arm := arms[0]
	arm.has_ground = find_left_contact(arm, Vector3(.378, 0., .119))
	if not arm.has_ground:
		return 0.
	var forward := TOUCH_DIRECTION.slide(arm.normal).normalized()
	var wrist := arm.planted - forward * PALM_REACH + arm.normal * PALM_HEIGHT
	var span := REST_SHOULDER - wrist
	var reach := arm.upper_length + arm.forearm_length - .016
	var height := sqrt(maxf(0., reach * reach - span.x * span.x - span.z * span.z))
	# Retain the low resting stance when the contact is near the feet.
	return clampf(span.y - height, .04, .22) * weight


func rest_contacts(weight: float, beach: Beach) -> void:
	var arm := arms[0]
	if arm.has_ground:
		# Sample beside the actual knee after the leg solver has placed it.
		var knee := rig.get_bone_global_pose(arm.knee).origin
		var shift := clampf(knee.x + .184 - arm.planted.x, 0., .063) * weight
		if shift > .002:
			find_left_contact(arm, Vector3(arm.planted.x + shift, 0., arm.planted.z))
		var shoulder := rig.get_bone_global_pose(arm.upper).origin
		var distance := shoulder.distance_to(arm.planted + arm.normal * .060)
		if arm.normal.y < .93 and distance > arm.upper_length + arm.forearm_length:
			# A nearby spot uphill keeps the fingers reachable on steeper banks.
			var old_point := arm.planted
			var old_normal := arm.normal
			var uphill := -arm.normal.slide(Vector3.UP).normalized()
			var alternate := arm.planted + uphill * (.15 * weight)
			alternate.x = clampf(alternate.x, maxf(.349, minf(.425, knee.x + .166)), .475)
			alternate.y = 0.
			if find_left_contact(arm, alternate) and shoulder.distance_to(arm.planted + arm.normal * .060) > distance:
				arm.planted = old_point
				arm.normal = old_normal
		var forward := TOUCH_DIRECTION.slide(arm.normal).normalized()
		var pitch := deg_to_rad(-11.)
		var fingers := forward * cos(pitch) + arm.normal * sin(pitch)
		var thumb := forward.cross(arm.normal)
		arm.orientation = Basis(fingers, PALM_ROLL) * palm_basis(fingers, thumb) * arm.palm_frame.inverse()
		var wrist := arm.planted + forward * (LIGHT_HAND_ADVANCE - PALM_REACH)
		wrist += arm.normal * (PALM_HEIGHT + LIGHT_HAND_LIFT)
		solve(arm, wrist, weight)
		if weight > .74 and not probes.is_empty():
			var settle := smoothstep(.74, 1.0, weight)
			for attempt in 2:
				var lift := clampf(.006 - hand_clearance(beach, arm), -.075, .060) * settle
				if absf(lift) < .001:
					break
				wrist += Vector3.UP * lift
				solve(arm, wrist, weight)
	brace_right_knee(weight)


func brace_right_knee(weight: float) -> void:
	if weight <= .001:
		return
	var arm := arms[1]
	var knee := rig.get_bone_global_pose(arm.knee).origin
	var thigh := rig.get_bone_global_pose(rig.get_bone_parent(arm.knee)).origin
	var heading := (knee - thigh).slide(Vector3.UP).normalized()
	var outside := heading.cross(Vector3.UP)
	var shoulder := rig.get_bone_global_pose(arm.upper).origin
	var high_knee := 1.0 - smoothstep(.10, .245, shoulder.y - knee.y)
	var normal := (Vector3.UP * lerpf(.76, .26, high_knee) + outside * .54
			+ heading * lerpf(.48, .87, high_knee)).normalized()
	var fingers := heading.slide(normal).normalized()
	var thumb := -fingers.cross(normal)
	arm.orientation = Basis(fingers, -PALM_ROLL) * palm_basis(fingers, thumb) * arm.palm_frame.inverse()
	var wrist := knee + normal * .094 + outside * .015 - fingers * lerpf(.052, .026, high_knee)
	wrist += (heading * .022 - Vector3.UP * .026) * high_knee
	if weight <= .80 or right_knee_probes.is_empty() or right_palm_probes.is_empty():
		solve(arm, wrist, weight)
		return
	var joints := PackedInt32Array([arm.upper, arm.forearm, arm.hand])
	joints.append_array(arm.digits)
	var rotations: Array[Quaternion] = []
	for bone in joints:
		rotations.append(rig.get_bone_pose_rotation(bone))
	solve(arm, wrist, weight)
	# Match the palm to the posed fabric, which deforms with the knee bend.
	var plane := -INF
	for probe in right_knee_probes:
		plane = maxf(plane, (skin_point(probe) - knee).dot(normal))
	var settle := smoothstep(.80, 1., weight)
	# As the thigh turns out, the palm can sit alongside the raised seam.
	var seam_clearance := .017 * smoothstep(.53, .85, absf(heading.x))
	for attempt in 2:
		var palm := INF
		for probe in right_palm_probes:
			var point := skin_point(probe) - knee
			if point.slide(normal).length_squared() <= .009:
				palm = minf(palm, point.dot(normal))
		if is_inf(palm):
			break
		var shift := clampf(plane + seam_clearance - lerpf(.004, .010, high_knee) - palm, -.026, .038) * settle
		if absf(shift) < .002:
			break
		wrist += normal * shift
		for index in joints.size():
			rig.set_bone_pose_rotation(joints[index], rotations[index])
		solve(arm, wrist, weight)


func lift_left_hand(height: float) -> void:
	if height <= .001:
		return
	var arm := arms[0]
	var hand := rig.get_bone_global_pose(arm.hand)
	arm.orientation = hand.basis.orthonormalized()
	solve(arm, hand.origin + Vector3(.045, 1.0, -.26) * height, 1., false)


func solve(arm: Arm, target: Vector3, weight: float, pose_digits := true,
		elbow_hint := Vector3.ZERO) -> void:
	var upper := rig.get_bone_global_pose(arm.upper)
	var elbow := rig.get_bone_global_pose(arm.forearm).origin
	var hand := rig.get_bone_global_pose(arm.hand)
	var ray := hand.origin.lerp(target, weight) - upper.origin
	if ray.length_squared() < .000001:
		return
	var axis := ray.normalized()
	var reach := clampf(ray.length(), .08, arm.upper_length + arm.forearm_length - .008)
	# Keep the reaching elbow outside the knee and behind the wrist.
	var knee := rig.get_bone_global_pose(arm.knee).origin
	var outward := smoothstep(.255, .35, -knee.x)
	var pole := Vector3(.46, 0., -.70) if arm.side > 0.0 else Vector3(-.66, -.73, lerpf(-1.10, -1.52, outward))
	var guide := (pole if elbow_hint.is_zero_approx() else elbow_hint).slide(axis).normalized()
	var along := (arm.upper_length ** 2 - arm.forearm_length ** 2 + reach ** 2) / (2.0 * reach)
	var bend := sqrt(maxf(0.0, arm.upper_length ** 2 - along ** 2))
	var elbow_center := upper.origin + axis * along
	# Bias the bend away from the knee as the planted arm takes weight.
	var clearance := (elbow_center - knee).slide(axis)
	var clearance_weight := 1.0 - smoothstep(.075, .21, clearance.length())
	var knee_bias := .75 if arm.side > 0.0 else .64
	guide = (guide + clearance.normalized() * clearance_weight * knee_bias).normalized()
	var elbow_target := elbow_center + guide * bend
	var wrist_target := upper.origin + axis * reach
	var turn_upper := Quaternion((elbow - upper.origin).normalized(), (elbow_target - upper.origin).normalized())
	orient(arm.upper, Basis(turn_upper) * upper.basis)
	var lower := rig.get_bone_global_pose(arm.forearm)
	var wrist := rig.get_bone_global_pose(arm.hand)
	var turn_lower := Quaternion((wrist.origin - lower.origin).normalized(), (wrist_target - lower.origin).normalized())
	orient(arm.forearm, Basis(turn_lower) * lower.basis)
	wrist = rig.get_bone_global_pose(arm.hand)
	# Share pronation with the forearm so the rotation does not concentrate at the wrist.
	var forearm_axis := (wrist.origin - lower.origin).normalized()
	var current := wrist.basis * arm.palm_frame.y
	var desired := arm.orientation * arm.palm_frame.y
	var twist_from := current.slide(forearm_axis)
	var twist_to := desired.slide(forearm_axis)
	if minf(twist_from.length_squared(), twist_to.length_squared()) > .01:
		var twist := twist_from.signed_angle_to(twist_to, forearm_axis)
		orient(arm.forearm, Basis(forearm_axis, clampf(twist, -1.3, 1.3) * weight) * rig.get_bone_global_pose(arm.forearm).basis)
	wrist = rig.get_bone_global_pose(arm.hand)
	var hand_orientation := arm.orientation
	if arm.side < 0.0 and pose_digits:
		var fingers := hand_orientation * arm.palm_frame.x
		var angle := forearm_axis.angle_to(fingers)
		var limit := deg_to_rad(34.)
		if angle > limit:
			var limited := forearm_axis.slerp(fingers, limit / angle)
			hand_orientation = Basis(Quaternion(fingers, limited)) * hand_orientation
	orient(arm.hand, wrist.basis.orthonormalized().slerp(hand_orientation, weight))
	if not pose_digits:
		return
	for digit in arm.digits:
		var relaxed := rig.get_bone_pose_rotation(digit)
		var straight := rig.get_bone_rest(digit).basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(digit, relaxed.slerp(straight, weight))

	if arm.side > 0.0:
		var bend_axis := arm.normal.cross(arm.orientation * arm.palm_frame.x).normalized()
		var knuckles := arm.digits[0]
		var curl := Basis(bend_axis, deg_to_rad(5.) * weight)
		orient(knuckles, curl * rig.get_bone_global_pose(knuckles).basis)


func orient(bone: int, basis: Basis) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis.orthonormalized()
	var local := parent.inverse() * basis.orthonormalized()
	rig.set_bone_pose_rotation(bone, local.get_rotation_quaternion().normalized())


func palm_basis(fingers: Vector3, thumb: Vector3) -> Basis:
	var forward := fingers.normalized()
	var sideways := thumb.slide(forward).normalized()
	return Basis(forward, sideways, forward.cross(sideways))
