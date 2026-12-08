extends RefCounted

const Beach := preload("res://scripts/Beach.gd")
const SlopeMotion := preload("res://scripts/TerrenoInclinadoArthur.gd")
const Sole := preload("res://scripts/SolaArthur.gd")
const WALK_SUPPORT := 0.61
const CROUCH_SUPPORT := 0.68
const SOLE_MARGIN := 0.004
const REACH_MARGIN := 0.007
const MAX_DROP := 0.12
# Samples around the kneecap and nearby fabric of Arthur_Meigan, surface 0.
const KNEE_CONTACT_VERTICES := [1279, 3219, 3220, 3221, 3839, 4040, 4041, 4796, 4798, 4799, 5169, 5171,
		18916, 19445, 20242, 20325, 20326, 20327, 20329, 20330, 20331, 20439, 20827, 20828,
		26572, 27110, 27111, 27112, 27113, 28141, 28748, 28749, 28754, 28757, 28760, 28779,
		28780, 28781, 28787, 29041, 29042, 29044]

class KneeProbe:
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var positions := PackedVector3Array()

class Foot:
	var thigh := -1
	var shin := -1
	var ankle := -1
	var toe := -1
	var lane := 0.0
	var thigh_length := 0.0
	var shin_length := 0.0
	var heel_local := Vector3.ZERO
	var lateral_local := Vector3.ZERO
	var sole := Sole.new()
	var tip_local := Vector3.ZERO
	var heel_z := 0.0
	var tip_z := 0.0
	var planted := false
	var anchor := Vector3.ZERO
	var anchor_yaw := 0.0
	var weight := 0.0
	var target := Vector3.ZERO
	var orientation := Basis.IDENTITY
	var normal := Vector3.UP
	var recovery := 0.0
	var sample_due := 0.0
	var on_prop := false
	var plane_origin := Vector3.ZERO
	var plane_normal := Vector3.UP
	var resting := false
	var resting_basis := Basis.IDENTITY
	var resting_point := Vector3.ZERO
	var crouch_pole := Vector3.ZERO
	var previous_crouch_contact := Transform3D.IDENTITY
	var has_crouch_contact := false

var query := PhysicsRayQueryParameters3D.new()
var skeleton: Skeleton3D
var hips: int
var feet: Array[Foot] = []
var drop := 0.0
var precise := 0.0
var recovery_release := 0.0
var crouch_height := 0.0
var departure_boots: Array[Transform3D] = []
var departure_time := 0.0
var knee_probes: Array[KneeProbe] = []


func _init(rig: Skeleton3D) -> void:
	query.collision_mask = 1
	skeleton = rig
	hips = rig.find_bone("Hips")
	for side: String in [".L", ".R"]:
		var foot := Foot.new()
		foot.thigh = rig.find_bone("Thigh" + side)
		foot.shin = rig.find_bone("Shin" + side)
		foot.ankle = rig.find_bone("Foot" + side)
		foot.toe = rig.find_bone("Toe" + side)
		var thigh_rest := rig.get_bone_global_rest(foot.thigh)
		var shin_rest := rig.get_bone_global_rest(foot.shin)
		var ankle_rest := rig.get_bone_global_rest(foot.ankle)
		var toe_rest := rig.get_bone_global_rest(foot.toe)
		foot.lane = signf(thigh_rest.origin.x)
		foot.thigh_length = thigh_rest.origin.distance_to(shin_rest.origin)
		foot.shin_length = shin_rest.origin.distance_to(ankle_rest.origin)
		# Endpoints of the original boots, measured in the bind pose.
		var heel_world := Vector3(ankle_rest.origin.x, 0.002, -0.148 if side == ".L" else -0.143)
		var tip_world := Vector3(ankle_rest.origin.x, 0.010, 0.131 if side == ".L" else 0.134)
		foot.heel_z = heel_world.z - ankle_rest.origin.z
		foot.tip_z = tip_world.z - ankle_rest.origin.z
		foot.heel_local = ankle_rest.affine_inverse() * heel_world
		foot.lateral_local = ankle_rest.basis.inverse() * Vector3.RIGHT * Sole.HALF_WIDTH
		foot.tip_local = toe_rest.affine_inverse() * tip_world
		feet.append(foot)


func set_knee_mesh(meshes: Array[MeshInstance3D]) -> void:
	for model in meshes:
		if model.name != &"Arthur_Meigan" or model.skin == null:
			continue
		var arrays := model.mesh.surface_get_arrays(0)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var influences: int = bones.size() / positions.size()
		if KNEE_CONTACT_VERTICES.back() >= positions.size():
			return
		for vertex: int in KNEE_CONTACT_VERTICES:
			var probe := KneeProbe.new()
			for entry in influences:
				var index := vertex * influences + entry
				if weights[index] <= .001:
					continue
				var bind := bones[index]
				var bone := skeleton.find_bone(model.skin.get_bind_name(bind))
				if bone < 0:
					bone = model.skin.get_bind_bone(bind)
				probe.bones.append(bone)
				probe.weights.append(weights[index])
				probe.positions.append(model.skin.get_bind_pose(bind) * positions[vertex])
			knee_probes.append(probe)
		return


func knee_clearance(foot: Foot, beach: Beach) -> float:
	var clearance := INF
	for probe in knee_probes:
		var point := Vector3.ZERO
		for entry in probe.bones.size():
			point += (skeleton.get_bone_global_pose(probe.bones[entry]) *
					probe.positions[entry]) * probe.weights[entry]
		point = skeleton.to_global(point)
		clearance = minf(clearance, point.y - contact_height(foot, beach, point))
	return clearance


func begin_crouch_step() -> void:
	if not departure_boots.is_empty():
		return
	departure_time = 0.0
	for foot in feet:
		departure_boots.append(skeleton.global_transform * skeleton.get_bone_global_pose(foot.ankle))
		foot.planted = false


func reset() -> void:
	departure_boots.clear()
	drop = 0.0
	precise = 0.0
	recovery_release = 0.0
	crouch_height = 0.0
	for foot in feet:
		foot.planted = false
		foot.resting = false
		foot.on_prop = false
		foot.sample_due = 0.0
		foot.weight = 0.0
		foot.recovery = 0.0
		foot.normal = Vector3.UP
		foot.crouch_pole = Vector3.ZERO
		foot.has_crouch_contact = false
		foot.sole.reset()


func set_precision(enabled: bool, delta: float) -> void:
	if enabled:
		precise = minf(1.0, precise + delta * 8.0)
		return
	if precise > 0.0:
		for foot in feet:
			foot.sole.reset()
			foot.sample_due = 0.0
	precise = 0.0
	recovery_release = 0.0
	crouch_height = 0.0


func terrain_height(beach: Beach, point: Vector3) -> float:
	return beach.surface(Vector2(point.x, point.z))


func terrain_normal(beach: Beach, point: Vector3, slope_weight := 0.0) -> Vector3:
	const SAMPLE := 0.12
	var x := terrain_height(beach, point + Vector3.RIGHT * SAMPLE) - terrain_height(beach, point - Vector3.RIGHT * SAMPLE)
	var z := terrain_height(beach, point + Vector3.BACK * SAMPLE) - terrain_height(beach, point - Vector3.BACK * SAMPLE)
	if slope_weight <= 0.0:
		return Vector3(-clampf(x / (2.0 * SAMPLE), -.55, .55), 1.0,
				-clampf(z / (2.0 * SAMPLE), -.55, .55)).normalized()
	var grade := (Vector2(x, z) / (2.0 * SAMPLE)).limit_length(
		lerpf(.55, tan(SlopeMotion.MAX_ANGLE), smoothstep(0.0, .65, slope_weight)))
	return Vector3(-grade.x, 1.0, -grade.y).normalized()


# The height field handles sand. Sample separate solid props at a lower rate
# and use their contact plane for both ends of the boot between samples.
func contact_height(foot: Foot, beach: Beach, point: Vector3) -> float:
	var sand := terrain_height(beach,point)
	if precise > 0.0 and foot.sole.sampled:
		return foot.sole.height(point, sand)
	if not foot.on_prop:
		return sand
	var d := point-foot.plane_origin
	return maxf(sand,foot.plane_origin.y-(d.x*foot.plane_normal.x+d.z*foot.plane_normal.z)/foot.plane_normal.y)

func sample_prop(foot: Foot, beach: Beach, point: Vector3, delta: float, slope_weight := 0.0) -> void:
	foot.sample_due -= delta
	if foot.sample_due > 0.: return
	foot.sample_due = .075
	query.from = point+Vector3.UP*.21
	query.to = point-Vector3.UP*.42
	var hit := skeleton.get_world_3d().direct_space_state.intersect_ray(query)
	foot.on_prop = not hit.is_empty() and (hit.normal as Vector3).y > lerpf(.72, SlopeMotion.MIN_FLOOR_Y, slope_weight)
	if foot.on_prop:
		foot.plane_origin = hit.position
		foot.plane_normal = hit.normal
		foot.on_prop = foot.plane_origin.y > terrain_height(beach,point)+.004

func sample_sole(foot: Foot, beach: Beach, point: Vector3, yaw: float, delta: float, slope_weight: float) -> void:
	if precise <= 0.0:
		sample_prop(foot, beach, point, delta, slope_weight)
		return
	var space := skeleton.get_world_3d().direct_space_state
	if foot.sole.update(space, query, beach, point, yaw, foot.heel_z, foot.tip_z, delta, foot.planted):
		foot.on_prop = foot.sole.solid[0] != 0
		if foot.on_prop:
			foot.plane_origin = foot.sole.points[0]
			foot.plane_normal = foot.sole.normals[0]


func sole_influence(foot: Foot) -> float:
	return foot.sole.weight * precise


func support_normal(foot: Foot, beach: Beach, point: Vector3, slope_weight: float) -> Vector3:
	var foundation := foot.plane_normal if foot.on_prop else terrain_normal(beach, point, slope_weight)
	return foundation.slerp(foot.sole.normal, sole_influence(foot)).normalized()


func supported_height(foot: Foot, beach: Beach, origin: Vector3, heel: Vector3, tip: Vector3,
		side := Vector3.ZERO) -> float:
	var middle := (heel + tip) * 0.5
	var center := contact_height(foot, beach, origin + middle) - middle.y
	var back := contact_height(foot, beach, origin + heel) - heel.y
	var front := contact_height(foot, beach, origin + tip) - tip.y
	var height := maxf(center, maxf(back, front))
	if precise > 0.0 and foot.sole.target_weight > .0 and not side.is_zero_approx():
		for edge: Vector3 in [heel - side, heel + side, tip - side, tip + side]:
			height = maxf(height, contact_height(foot, beach, origin + edge) - edge.y)
	return height + SOLE_MARGIN


func edge_clearance(foot: Foot, beach: Beach, target: Vector3, heel: Vector3, tip: Vector3) -> float:
	if precise <= 0.0 or not foot.sole.has_solid:
		return target.y
	# Em apoio misto, confirme a altura real nos pivôs que a bota
	# efetivamente ocupa. A borda pode cair dentro da distância de duas sondas.
	var space := skeleton.get_world_3d().direct_space_state
	var high := target.y
	for offset: Vector3 in [heel, tip]:
		var point := target + offset
		query.from = point + Vector3.UP * .22
		query.to = point - Vector3.UP * .045
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and (hit.normal as Vector3).y >= SlopeMotion.MIN_FLOOR_Y:
			var y: float = hit.position.y
			if y > terrain_height(beach, point) + .005:
				high = maxf(high, y - offset.y + SOLE_MARGIN)
	return high


func update(delta: float, beach: Beach, phase: float, crouch: float, movement: float,
		run_mix: float, grounded: bool, settle: bool, body_height: float, stance_fraction: float, fast: float, captured_run := 0.0,
		slope_stride := 1.0, slope_weight := 0.0, resting_slope := 0.0,
		recovery_steps := PackedVector4Array()) -> void:
	if not grounded:
		reset()
		return
	var world := skeleton.global_transform
	var inverse := world.affine_inverse()
	var yaw := world.basis.get_euler().y
	var stance_end := lerpf(stance_fraction,CROUCH_SUPPORT,crouch)
	var influence := 1.0 - 0.48*smoothstep(0.28, 0.90, run_mix)
	influence = lerpf(influence, 1.0, slope_weight)
	var recovering := not recovery_steps.is_empty()
	const RELEASE_TIME := .14
	recovery_release = RELEASE_TIME if recovering else maxf(0.0, recovery_release - delta)
	var recovery_blend := smoothstep(0.0, RELEASE_TIME, recovery_release)
	var preserve_run_flight := not recovering and captured_run > .995 and slope_weight <= .002
	for index in feet.size():
		var foot := feet[index]
		var local_phase := fposmod(phase + float(index) * 0.5, 1.0)
		var other := feet[1 - index]
		var can_replant := other.planted and other.weight > .72 and other.recovery <= 0.
		var step := recovery_steps[index] if recovering else Vector4.ZERO
		prepare(foot, delta, beach, world, yaw, local_phase, stance_end, movement, settle,
				body_height, influence, can_replant, fast, captured_run, crouch, slope_stride,
				slope_weight, resting_slope, recovery_blend, step)

	var irregular := maxf(sole_influence(feet[0]), sole_influence(feet[1]))
	var ground_blend := maxf(resting_slope, maxf(irregular, smoothstep(0.0, .25, slope_weight)))
	var adjust := maxf(resting_slope, maxf(irregular, smoothstep(0.0, .55, slope_weight)))
	var max_drop := MAX_DROP + .17 * adjust
	var expected_drop := -0.10
	var max_drop_for_bend := max_drop
	for foot in feet:
		if captured_run > .995 and not foot.planted:
			continue
		var hip := world * skeleton.get_bone_global_pose(foot.thigh).origin
		var target_delta := hip - foot.target
		var reserve := lerpf(REACH_MARGIN, REACH_MARGIN + .020 * captured_run, adjust)
		var reach := foot.thigh_length + foot.shin_length - reserve
		var distance_xz := Vector2(target_delta.x, target_delta.z).length_squared()
		var vertical := sqrt(maxf(0.01, reach * reach - distance_xz))
		var loaded := smoothstep(0., .84, foot.weight) if foot.planted else 0.0
		var reach_weight := lerpf(influence, loaded, ground_blend)
		expected_drop = maxf(expected_drop, (target_delta.y - vertical) * reach_weight)
		var original_limit := lerpf(lerpf(58.0,98.0,run_mix), 124.0, crouch)
		var limit := lerpf(original_limit, maxf(105.0, original_limit), adjust)
		var shortest := foot.thigh_length ** 2 + foot.shin_length ** 2 + 2.0 * foot.thigh_length * foot.shin_length * cos(deg_to_rad(limit))
		var min_vertical := sqrt(maxf(0.0, shortest - distance_xz))
		var bend_limit := target_delta.y - min_vertical
		if not foot.planted and ground_blend > 0.0:
			bend_limit = lerpf(bend_limit, max_drop, ground_blend)
		max_drop_for_bend = minf(max_drop_for_bend, bend_limit)
	expected_drop = clampf(minf(maxf(expected_drop, 0.0), max_drop_for_bend), -.10, max_drop)
	if resting_slope > 0.0:
		# Let the knees take the load progressively as both boots settle.
		drop = move_toward(drop, expected_drop, .85 * delta)
	else:
		# Apply the drop in the same tick as the foot crosses an uphill edge.
		drop = maxf(expected_drop, move_toward(drop, expected_drop, .55 * delta))
	var parent := skeleton.get_bone_parent(hips)
	var parent_basis := skeleton.get_bone_global_pose(parent).basis
	var correction := parent_basis.inverse() * (inverse.basis * (Vector3.DOWN * drop))
	skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) + correction)

	for foot in feet:
		if preserve_run_flight and not foot.planted and sole_influence(foot) <= .001:
			continue
		solve(foot, inverse * foot.target, inverse.basis * foot.orientation, maxf(captured_run,crouch))


func prepare(foot: Foot, delta: float, beach: Beach, world: Transform3D, yaw: float,
		phase: float, stance_end: float, movement: float, settle: bool,
		body_height: float, influence: float, can_replant: bool, fast: float, captured_run: float,
		crouch_weight: float, slope_stride: float, slope_weight: float, resting_slope: float, recovery_blend: float,
		step: Vector4) -> void:
	var previous_target := foot.target
	var ankle := world * skeleton.get_bone_global_pose(foot.ankle)
	var toe := world * skeleton.get_bone_global_pose(foot.toe)
	if slope_stride < 1.0:
		var hip := world * skeleton.get_bone_global_pose(foot.thigh).origin
		var shortening := world.basis.z * (hip - ankle.origin).dot(world.basis.z) * (1.0 - slope_stride)
		ankle.origin += shortening
		toe.origin += shortening
	if step.x != 0.0 or step.z != 0.0:
		var target := world.affine_inverse() * (ankle.origin + Vector3(step.x, 0.0, step.z))
		target.x = foot.lane * clampf(target.x * foot.lane, .055, .43)
		var offset := (world * target - ankle.origin).slide(Vector3.UP)
		ankle.origin += offset
		toe.origin += offset
	var heel := ankle.basis * foot.heel_local
	var tip := toe * foot.tip_local - ankle.origin
	var flat := Basis(Vector3.UP, yaw)
	var roll := lerpf(0.5, 0.5 * smoothstep(0.01, 0.14, phase) +
			0.5 * smoothstep(stance_end - 0.23, stance_end - 0.04, phase), movement)
	if settle:
		roll = lerpf(0.5, roll, movement)

	var current_pivot := heel.lerp(tip, roll)
	var neutral_pivot := Vector3(0., 0., lerpf(foot.heel_z, foot.tip_z, roll))
	var datum := ankle.origin + current_pivot - flat * neutral_pivot
	var probe_point := foot.anchor if foot.planted else datum
	probe_point.y = foot.target.y if foot.planted else ankle.origin.y
	sample_sole(foot, beach, probe_point if precise > 0.0 else ankle.origin,
			foot.anchor_yaw if foot.planted else yaw, delta, slope_weight)
	var detail := sole_influence(foot)
	var support_slope := maxf(slope_weight, resting_slope)
	# Release a stale contact before the planted ankle crosses the body in a turn.
	var anchor_local := world.affine_inverse() * foot.anchor
	if foot.planted and (anchor_local.x * foot.lane < 0.045 or absf(angle_difference(foot.anchor_yaw, yaw)) > 0.55):
		foot.planted = false
		foot.recovery = 0.10
	var wants_support := settle or phase < stance_end
	if absf(step.w) >= .48:
		wants_support = step.w > 0.0
	foot.recovery = maxf(0.0, foot.recovery - delta)
	if foot.planted and wants_support and not settle and can_replant:
		var drift := Vector2(datum.x - foot.anchor.x, datum.z - foot.anchor.z).length()
		if drift > 0.265 or absf(angle_difference(foot.anchor_yaw, yaw)) > 0.93:
			foot.planted = false
			foot.recovery = 0.115
	wants_support = wants_support and foot.recovery <= 0.0
	if wants_support and not foot.planted:
		var seated := datum + foot.sole.seat_offset * precise
		var lane_point := world.affine_inverse() * seated
		lane_point.x = foot.lane * maxf(0.07, lane_point.x * foot.lane)
		foot.anchor = world * lane_point
		foot.anchor.y = terrain_height(beach, datum)
		foot.anchor_yaw = yaw
		foot.normal = support_normal(foot, beach, datum, support_slope)
		foot.planted = true
	elif not wants_support:
		foot.planted = false
	elif detail > .0 or resting_slope > 0.0:
		foot.normal = foot.normal.slerp(support_normal(foot, beach, foot.anchor, support_slope),
				1.0 - exp(-12.0 * delta)).normalized()

	var target_weight := 1.0 if wants_support else 0.0
	var contact_time := lerpf((0.065 if wants_support else 0.09),(.025 if wants_support else .055),fast)
	contact_time = lerpf(contact_time, .012 if wants_support else .055, captured_run)
	foot.weight = move_toward(foot.weight, target_weight, delta / contact_time)
	var toe_release := smoothstep(stance_end - .065, stance_end, phase) * (1.0 - maxf(0.0, step.w))
	var support := smoothstep(0., 1., foot.weight) * (1.0 - captured_run * toe_release)
	var corrected_yaw := Basis(Vector3.UP, angle_difference(yaw, foot.anchor_yaw))
	var surface_turn := Basis(Quaternion(Vector3.UP, foot.normal))
	var held_basis := (surface_turn * corrected_yaw * ankle.basis).orthonormalized()
	var boot_basis := ankle.basis.orthonormalized().slerp(held_basis, support * influence)
	var plane_fit := maxf(detail, resting_slope)
	if plane_fit > .0:
		var bind := skeleton.get_bone_global_rest(foot.ankle).basis.orthonormalized()
		var loaded := smoothstep(.015, .13, phase) * (1.0 - smoothstep(stance_end - .13, stance_end, phase))
		var fitted := surface_turn * Basis(Vector3.UP, foot.anchor_yaw) * bind
		boot_basis = boot_basis.slerp(fitted.orthonormalized(), plane_fit * support * lerpf(loaded, 1.0, float(settle)))
	var boot_turn := boot_basis * ankle.basis.inverse()
	heel = boot_turn * heel
	tip = boot_turn * tip

	var rock_offset := Basis(Vector3.UP, foot.anchor_yaw) * neutral_pivot - heel.lerp(tip, roll)
	var hold := foot.anchor + rock_offset
	var swing := ankle.origin
	var flat_separation := minf((swing + heel).y, (swing + tip).y) - body_height
	var lateral := boot_basis * foot.lateral_local
	var low_ground := supported_height(foot, beach, swing, heel, tip, lateral)
	# Keep the lift baked into the swing, relative to the actual terrain under it.
	swing.y = low_ground + clampf(flat_separation, 0.0, 0.18)
	if foot.recovery > 0.0:
		swing.y += sin(PI * (foot.recovery / 0.115)) * 0.045
	hold.y = supported_height(foot, beach, hold, heel, tip, lateral)
	# Preserve swing clearance while limiting shortening of the free leg.
	var hip := world * skeleton.get_bone_global_pose(foot.thigh).origin
	var min_reach := sqrt(foot.thigh_length ** 2 + foot.shin_length ** 2 +
			2.0 * foot.thigh_length * foot.shin_length * cos(deg_to_rad(56.0)))
	var horizontal := Vector2(swing.x - hip.x, swing.z - hip.z)
	var swing_ceiling := hip.y - sqrt(maxf(0.0, min_reach ** 2 - horizontal.length_squared()))
	swing.y = maxf(low_ground, minf(swing.y, swing_ceiling))
	var swing_influence := maxf(detail * .78, influence * (1.0 - fast) * (1.0 - crouch_weight))
	var free := ankle.origin.lerp(swing, swing_influence)
	free.y = maxf(free.y,low_ground)
	if step.y > .0:
		# Target the lifted boot with the ordinary two-bone solver, keeping the other sole planted.
		free.y = maxf(free.y, low_ground + step.y)
	foot.target = free.lerp(hold,support)
	if detail > .0:
		foot.target.y = maxf(foot.target.y,
				supported_height(foot, beach, foot.target, heel, tip, lateral))
	foot.orientation = boot_basis

	# Once settled, hold a complete sole transform. Counter-rotation in the
	# pelvis must not roll a planted boot from heel to toe.
	if settle and movement < 0.015 and foot.planted and foot.weight >= 1.0:
		if not foot.resting:
			foot.resting_point = foot.target
			foot.resting_basis = foot.orientation
			foot.resting = true
		foot.target.x = foot.resting_point.x
		foot.target.z = foot.resting_point.z
		if plane_fit > 0.0:
			foot.resting_basis = foot.resting_basis.slerp(boot_basis, plane_fit * (1.0 - exp(-11.0 * delta)))
		foot.orientation = foot.resting_basis
		heel = foot.orientation * foot.heel_local
		tip = foot.orientation * ankle.basis.inverse() * (toe * foot.tip_local - ankle.origin)
		foot.target.y = supported_height(foot, beach, foot.target, heel, tip,
				foot.orientation * foot.lateral_local)
	else:
		foot.resting = false
	if recovery_blend > 0.0:
		# Releasing an anchor during a rescue step must not jump straight to the running pose.
		var travel := previous_target.move_toward(foot.target, delta * lerpf(3.4, 5.7, fast))
		var lane_point := world.affine_inverse() * travel
		lane_point.x = foot.lane * maxf(lane_point.x * foot.lane, .055)
		foot.target = foot.target.lerp(world * lane_point, recovery_blend)
		foot.target.y = maxf(foot.target.y, supported_height(foot, beach, foot.target, heel, tip, lateral))
	foot.target.y = edge_clearance(foot, beach, foot.target, heel, tip)


func orient(bone: int, basis: Basis) -> void:
	var parent := skeleton.get_bone_parent(bone)
	var rotation := skeleton.get_bone_global_pose(parent).basis.orthonormalized().inverse() * basis.orthonormalized()
	skeleton.set_bone_pose_rotation(bone, rotation.get_rotation_quaternion().normalized())


func solve(foot: Foot, target: Vector3, orientation: Basis, captured_run: float, deep_rest := 0.0, rest_knee := Vector3.ZERO,
		crouch_delta := 0.0, knee_hint := Vector3.ZERO, minimum_reach := .14) -> void:
	var upper := skeleton.get_bone_global_pose(foot.thigh)
	var lower := skeleton.get_bone_global_pose(foot.shin)
	var ray := target - upper.origin
	if ray.length_squared() < 0.00001:
		return
	var axis := ray.normalized()
	var reach := clampf(ray.length(), minimum_reach, foot.thigh_length + foot.shin_length - REACH_MARGIN)
	# Ease into the extension limit under load while preserving the captured swing.
	var max_reach := foot.thigh_length + foot.shin_length - REACH_MARGIN
	var softness := .021
	var extension := maxf(0.0, ray.length() - (max_reach - softness))
	if extension > 0.0 and captured_run > 0.0:
		var soft_reach := max_reach - softness * exp(-extension / softness)
		reach = lerpf(reach, soft_reach, captured_run)
	var knee_direction := lower.origin - upper.origin
	# Project the anatomical forward direction onto the bend plane.
	var foot_forward := orientation * skeleton.get_bone_global_rest(foot.ankle).basis.inverse() * Vector3.BACK
	var guide := Vector3(foot.lane*.055+clampf(foot_forward.x,-.22,.22)*.50,0.,1.)
	if not knee_hint.is_zero_approx():
		guide = knee_hint
	if deep_rest > 0.0:
		var rest_guide := (rest_knee - upper.origin).normalized()
		if foot.lane > 0.0:
			rest_guide.x += .45 * sin(PI * deep_rest)
		guide = guide.lerp(rest_guide, deep_rest)
	var pole := guide.slide(axis).normalized()
	var measured_pole := knee_direction.slide(axis)
	if measured_pole.length_squared() > .00001:
		pole = pole.slerp(measured_pole.normalized(), captured_run).normalized()
	var advance := (foot.thigh_length ** 2 - foot.shin_length ** 2 + reach ** 2) / (2.0 * reach)
	var height := sqrt(maxf(0.0, foot.thigh_length ** 2 - advance ** 2))

	var knee_center := upper.origin + axis * advance
	if deep_rest > .001 and foot.lane > 0.0 and height > .001:
		var lift := Vector3.UP.slide(axis).normalized()
		var floor_component := (rest_knee.y - knee_center.y) / maxf(.001, height * lift.y)
		var current_component := pole.dot(lift)
		var settle := smoothstep(.47, 1.0, deep_rest)
		if floor_component > current_component:
			settle = smoothstep(.10, .67, deep_rest)
		var safe_component := lerpf(current_component, clampf(floor_component, -.98, .98), settle)
		var around := pole.slide(lift).normalized()
		pole = around * sqrt(maxf(0., 1. - safe_component * safe_component)) + lift * safe_component
	if deep_rest > .001 and foot.lane < 0.0 and height > .001:
		# Keep an uphill knee from folding up against the torso and bracing arm.
		var vertical := Vector3.UP.slide(axis).normalized()
		var seat_height := skeleton.get_bone_global_pose(hips).origin.y
		var knee_travel := lerpf(.279, .182, smoothstep(.178, .277, seat_height))
		var limit := (upper.origin.y + knee_travel - knee_center.y) / maxf(.001, height * vertical.y)
		var component := pole.dot(vertical)
		if component > limit:
			var eased := lerpf(component, clampf(limit, -.98, .98), smoothstep(.55, 1., deep_rest))
			pole = pole.slide(vertical).normalized() * sqrt(maxf(0., 1. - eased * eased)) + vertical * eased
	if crouch_delta > 0.0:
		var previous := foot.crouch_pole.slide(axis)
		if previous.length_squared() > .01:
			var angle := previous.signed_angle_to(pole, axis)
			var turn_limit := lerpf(7.7, 4.4, deep_rest) * crouch_delta
			pole = previous.normalized().rotated(axis, clampf(angle, -turn_limit, turn_limit))
	if crouch_delta > 0.0:
		foot.crouch_pole = pole
	var knee := knee_center + pole * height
	var target_ankle := upper.origin + axis * reach

	var align_upper := Quaternion(knee_direction.normalized(), (knee - upper.origin).normalized())
	orient(foot.thigh, Basis(align_upper) * upper.basis)
	var updated_shin := skeleton.get_bone_global_pose(foot.shin)
	var updated_ankle := skeleton.get_bone_global_pose(foot.ankle)
	var align_lower := Quaternion((updated_ankle.origin - updated_shin.origin).normalized(),
			(target_ankle - updated_shin.origin).normalized())
	orient(foot.shin, Basis(align_lower) * updated_shin.basis)
	orient(foot.ankle, orientation)


func update_stealth(delta: float, beach: Beach, phase: float, movement: float,
		grounded: bool, stance: float, contacts: Vector3, stride_scale: float, posture_drop: float,
		deep_rest: float, entering: bool, slope_weight := 0.0) -> void:
	if not grounded:
		reset()
		return
	var world := skeleton.global_transform
	var inverse := world.affine_inverse()
	var yaw := world.basis.get_euler().y
	adjust_crouch_height(beach, delta, movement, deep_rest)
	if not departure_boots.is_empty():
		departure_time += delta
		if departure_time >= .58:
			departure_boots.clear()
	for i in feet.size():
		var foot := feet[i]
		var ankle := world * skeleton.get_bone_global_pose(foot.ankle)
		var toe := world * skeleton.get_bone_global_pose(foot.toe)
		# Scale the captured ankle excursion before acquiring the ground anchor.
		var thigh := skeleton.get_bone_global_pose(foot.thigh).origin
		var local_ankle := inverse * ankle.origin
		var shortening := (thigh.z - local_ankle.z) * (1.0 - stride_scale) * movement * stance
		var offset_world := world.basis.z * shortening + world.basis.y * posture_drop
		ankle.origin += offset_world
		toe.origin += offset_world
		var heel := ankle.basis * foot.heel_local
		var tip := toe * foot.tip_local - ankle.origin
		var local_phase := fposmod(phase - (contacts.x if i == 1 else 0.0), 1.0)
		var release := contacts.y if i == 0 else contacts.z
		var wants_support := movement < .14 or local_phase < release
		var pivot_roll := smoothstep(.012, .23, heel.y - tip.y)
		var offset := heel.lerp(tip, pivot_roll)
		# Track the neutral sole origin so heel-to-toe roll keeps its
		# longitudinal contact travel within the length of the boot.
		var sole_pivot := Vector3(0., 0., lerpf(foot.heel_z, foot.tip_z, pivot_roll))
		var point := ankle.origin + offset - Basis(Vector3.UP, yaw) * sole_pivot
		var prop_point := world * (Vector3(.212, 0., -.146) if foot.lane > 0.0 else Vector3(-.181, 0., .320))
		if foot.lane < 0.0 and deep_rest > .001:
			# Give the shin room to fold without splaying when the boot lands uphill.
			var rise := terrain_height(beach, prop_point) - world.origin.y
			prop_point += world.basis.z * (.024 * smoothstep(.07, .20, rise))
		var probe_point := point.lerp(prop_point, deep_rest)
		if precise > 0.0 and foot.planted and deep_rest < .12:
			probe_point = foot.anchor
			probe_point.y = ankle.origin.y
		sample_sole(foot, beach, probe_point, foot.anchor_yaw if foot.planted else yaw, delta, slope_weight)
		var stale := absf(angle_difference(foot.anchor_yaw, yaw)) > .60
		var lateral := (inverse * foot.anchor).x * foot.lane
		if foot.planted and (stale or lateral < .022):
			foot.planted = false
			foot.recovery = .07
		foot.recovery = maxf(0.0, foot.recovery - delta)
		wants_support = wants_support and foot.recovery <= 0.0
		if wants_support and not foot.planted:
			foot.anchor = point + foot.sole.seat_offset * precise * (1.0 - deep_rest)
			foot.anchor_yaw = yaw
			foot.normal = support_normal(foot, beach, point, slope_weight)
		elif wants_support and sole_influence(foot) > .0:
			foot.normal = foot.normal.slerp(support_normal(foot, beach, foot.anchor, slope_weight),
					1.0 - exp(-12.0 * delta)).normalized()
		foot.planted = wants_support
		foot.weight = move_toward(foot.weight, float(wants_support), delta / (.047 if wants_support else .067))
		var support := smoothstep(0.0, 1.0, foot.weight) * smoothstep(0.0, .20, stance)
		var correction := Basis(Quaternion(Vector3.UP, foot.normal)) * Basis(
				Vector3.UP, angle_difference(yaw, foot.anchor_yaw))
		var bind_basis := skeleton.get_bone_global_rest(foot.ankle).basis.orthonormalized()
		var heading_vector := (ankle.basis * bind_basis.inverse()) * Vector3.BACK
		var heading := atan2(heading_vector.x, heading_vector.z)
		var sole_flat := Basis(Vector3.UP, heading) * bind_basis
		# Load the whole sole after landing. Fade the correction before toe-off
		# to preserve the captured heel rise.
		var load := smoothstep(0.0, .12, local_phase)
		var roll_off := smoothstep(release - .24, release - .03, local_phase)
		var flat_amount := .92 * load * (1.0 - roll_off)
		var loaded := ankle.basis.orthonormalized().slerp(sole_flat, flat_amount)
		foot.orientation = ankle.basis.orthonormalized().slerp(
				(correction * loaded).orthonormalized(), support)
		var still := movement < .14 and foot.planted
		if still and not foot.resting:
			var forward := foot.orientation * bind_basis.inverse() * Vector3.BACK
			var rest_heading := atan2(forward.x, forward.z)
			foot.resting_basis = Basis(Quaternion(Vector3.UP, foot.normal)) * Basis(Vector3.UP, rest_heading) * bind_basis
		foot.resting = still
		var stationary_weight := support * (1.0 - smoothstep(.03, .14, movement)) if still else 0.0
		foot.orientation = Basis(foot.orientation.get_rotation_quaternion().slerp(foot.resting_basis.get_rotation_quaternion(), stationary_weight))
		var orientation_delta := foot.orientation * ankle.basis.inverse()
		heel = orientation_delta * heel
		var toe_rest := skeleton.get_bone_rest(foot.toe).basis
		var toe_flat := maxf(stationary_weight, support * flat_amount)
		var toe_rotation := skeleton.get_bone_pose_rotation(foot.toe).slerp(
				toe_rest.get_rotation_quaternion(), toe_flat)
		tip = foot.orientation * (skeleton.get_bone_pose_position(foot.toe) + toe_rotation * foot.tip_local)
		pivot_roll = lerpf(pivot_roll, .5, toe_flat)
		sole_pivot.z = lerpf(foot.heel_z, foot.tip_z, pivot_roll)
		var pinned := foot.anchor + Basis(Vector3.UP, foot.anchor_yaw) * sole_pivot - heel.lerp(tip, pivot_roll)
		var side := foot.orientation * foot.lateral_local
		pinned.y = supported_height(foot, beach, pinned, heel, tip, side)
		var swing := ankle.origin
		swing.y = maxf(swing.y, supported_height(foot, beach, swing, heel, tip, side))
		foot.target = swing.lerp(pinned, support)
		var rest_knee := Vector3.ZERO
		if deep_rest > .001:
			var trails := foot.lane > 0.0
			var placement := prop_point
			var ground := foot.plane_normal if foot.on_prop else terrain_normal(beach, placement)
			var tilt := deg_to_rad(52.) if trails else 0.
			var rest_orientation := Basis(Quaternion(Vector3.UP, ground)) * Basis(
					Vector3.UP, yaw + foot.lane * .08) * Basis(Vector3.RIGHT, tilt) * bind_basis
			foot.orientation = foot.orientation.slerp(rest_orientation, deep_rest)
			toe_rotation = toe_rotation.slerp(toe_rest.get_rotation_quaternion(), deep_rest)
			var rest_heel := rest_orientation * foot.heel_local
			var rest_tip := rest_orientation * (skeleton.get_bone_pose_position(foot.toe) + toe_rotation * foot.tip_local)
			placement.y = supported_height(foot, beach, placement, rest_heel, rest_tip) + (.007 if trails else .001)
			foot.target = foot.target.lerp(placement, deep_rest)
			# The rear boot clears the sand as Arthur slides it back and folds the knee.
			foot.target.y += sin(PI * deep_rest) * (.090 if trails else .048)
			var knee_point := world * Vector3(foot.lane * (.17 if trails else .226), 0., .237 if trails else .423)
			var clearance := .018 if trails else .225
			knee_point.y = supported_height(foot, beach, knee_point, Vector3.ZERO, Vector3.ZERO) + clearance
			rest_knee = inverse * knee_point
		if not departure_boots.is_empty():
			var rear := foot.lane > 0.0
			var release_weight := smoothstep(.045, .40, departure_time) if rear else smoothstep(.16, .58, departure_time)
			var takeoff := departure_boots[i]
			foot.target = takeoff.origin.lerp(foot.target, release_weight)
			foot.orientation = takeoff.basis.orthonormalized().slerp(foot.orientation, release_weight)
			var departure_heel := foot.orientation * foot.heel_local
			var departure_tip := foot.orientation * (skeleton.get_bone_pose_position(foot.toe) + toe_rotation * foot.tip_local)
			foot.target.y = maxf(foot.target.y, supported_height(foot, beach, foot.target, departure_heel, departure_tip))
			foot.target.y += sin(PI * release_weight) * (.048 if rear else .025)

		# Releasing or replanting an anchor must not teleport the boot in a single frame.
		if foot.has_crouch_contact:
			var prior := foot.previous_crouch_contact
			foot.target = prior.origin.move_toward(foot.target, delta * 2.15)
			var difference := prior.basis.get_rotation_quaternion().angle_to(
					foot.orientation.get_rotation_quaternion())
			foot.orientation = prior.basis.slerp(foot.orientation, minf(1.0, delta * 9.0 / maxf(.001, difference)))
		var moving_heel := foot.orientation * foot.heel_local
		var moving_tip := foot.orientation * (skeleton.get_bone_pose_position(foot.toe) + toe_rotation * foot.tip_local)
		foot.target.y = maxf(foot.target.y, supported_height(foot, beach, foot.target, moving_heel,
				moving_tip, foot.orientation * foot.lateral_local))
		foot.target.y = edge_clearance(foot, beach, foot.target, moving_heel, moving_tip)
		foot.previous_crouch_contact = Transform3D(foot.orientation, foot.target)
		foot.has_crouch_contact = true

		var pole_weight := lerpf(.82, .40, support) * (1.0 - deep_rest)
		# Feather the first frames so the standing and crouch foot solvers hand off continuously.
		var contact_blend := smoothstep(0., .22, stance) if entering else 1.0
		var starting: Array[Quaternion] = []
		var joints := [foot.thigh, foot.shin, foot.ankle, foot.toe]
		if contact_blend < 1.0:
			for joint: int in joints:
				starting.append(skeleton.get_bone_pose_rotation(joint))
		solve(foot, inverse * foot.target, inverse.basis * foot.orientation, pole_weight, deep_rest, rest_knee, delta)
		skeleton.set_bone_pose_rotation(foot.toe, toe_rotation)
		if foot.lane > 0.0 and deep_rest > .86 and not knee_probes.is_empty():
			var fit := smoothstep(.86, 1., deep_rest)
			for attempt in 3:
				var height_delta := clampf(.003 - knee_clearance(foot, beach), -.048, .048) * fit
				if absf(height_delta) < .0007:
					break
				rest_knee.y += height_delta * .78
				solve(foot, inverse * foot.target, inverse.basis * foot.orientation, pole_weight, deep_rest, rest_knee)

		for i_joint in starting.size():
			var joint: int = joints[i_joint]
			skeleton.set_bone_pose_rotation(joint, starting[i_joint].slerp(
					skeleton.get_bone_pose_rotation(joint), contact_blend))



func adjust_crouch_height(beach: Beach, delta: float, movement: float, deep_rest: float) -> void:
	if precise <= 0.0:
		return
	var total := 0.0
	var height := 0.0
	for foot in feet:
		if foot.planted and foot.has_crouch_contact:
			var load := sole_influence(foot) * foot.weight
			var point := foot.target
			height += (contact_height(foot, beach, point) - terrain_height(beach, point)) * load
			total += load
	var target := clampf(height * .37 / maxf(1.0, total), 0.0, .095)
	target *= smoothstep(.15, .58, movement) * (1.0 - deep_rest)
	crouch_height = lerpf(crouch_height, target, 1.0 - exp(-10.0 * delta))
	if crouch_height > .0001:
		var world_up := skeleton.global_basis.inverse() * Vector3.UP
		var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(hips)).basis
		skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) +
				parent.inverse() * world_up * crouch_height)
