extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Beach := preload("res://scripts/Beach.gd")
const SwimIdle := preload("res://scripts/RepousoAquatico.gd")
const SwimForward := preload("res://scripts/NadoDeSuperficie.gd")
const SwimUnderwater := preload("res://scripts/NadoSubaquatico.gd")
const Dive := preload("res://scripts/MergulhoArthur.gd")
const OceanCurrent := preload("res://scripts/CorrentesMaritimas.gd")
const SURFACE_DRAFT := .82
const SPEED := 3.10
const VERTICAL_SPEED := 2.75
const CAPSULE_HEIGHT := 1.1
const EDGE_MARGIN := .35
const ENTRY_DURATION := .88
const EXIT_DURATION := .94
const RETURN_DURATION := .32

var active := false
var draft := SURFACE_DRAFT
var clock := 0.0
var pitch := 0.0
var gait: Gait
var rig: Skeleton3D
var idle: SwimIdle
var forward: SwimForward
var underwater: SwimUnderwater
var dive: Dive
var dive_button := false
var idle_waterline := 0.0
var limbs: Array[PackedInt32Array] = []
var swim_arm_joints := PackedInt32Array()
var previous_swim_arms: Array[Quaternion] = []
var entry_age := -1.
var entry_speed := 0.
var entry_lead := 0
var entry_weights := PackedFloat32Array()
var exit_age := -1.
var return_age := -1.
var return_land_mix := 0.
var unattended_time := 0.0
var automatic_lift := 0.0
var current_drift := Vector3.ZERO
var current_load := 0.0
var current_lean := 0.0
var land_mix: float:
	get:
		if exiting:
			return smoothstep(0., EXIT_DURATION, exit_age)
		if entering:
			return 1. - smoothstep(0., ENTRY_DURATION, entry_age)
		if active:
			return return_land_mix * (1. - smoothstep(0., RETURN_DURATION, return_age)) if return_age >= 0. else 0.
		return 1.
var entering: bool:
	get: return entry_age >= 0.
var exiting: bool:
	get: return exit_age >= 0.
var first_boot := 0
var outgoing_rotations: Array[Quaternion] = []
var outgoing_positions := PackedVector3Array()
var outgoing_boots: Array[Transform3D] = []
var exit_boot_targets := PackedVector3Array()
var ledge_boots: Array[Transform3D] = []


func _init(controller: Gait, support: Feet) -> void:
	gait = controller
	rig = gait.skeleton
	idle = SwimIdle.new(gait, support)
	forward = SwimForward.new(gait, support)
	underwater = SwimUnderwater.new(gait, support, forward)
	dive = Dive.new(gait, support, forward)
	for arm in forward.arms:
		swim_arm_joints.append_array(PackedInt32Array([arm.collar, arm.upper, arm.lower, arm.hand]))
	previous_swim_arms.resize(swim_arm_joints.size())
	entry_weights.resize(rig.get_bone_count())
	for side in [".L", ".R"]:
		var row := PackedInt32Array()
		for part in ["UpperArm", "Forearm", "Hand", "Thigh", "Shin"]:
			row.append(rig.find_bone(part + side))
		limbs.append(row)


func begin(submersion: float, from_stance: bool, speed: float) -> void:
	forward.reset()
	underwater.reset()
	dive.reset()
	dive_button = false
	unattended_time = 0.0
	automatic_lift = 0.0
	clear_current()
	entry_age = -1.
	if exiting:
		return_land_mix = land_mix
		capture_pose()
		return_age = 0.
	elif from_stance:
		capture_pose()
		entry_age = 0.0
		entry_speed = speed
		entry_lead = 0 if gait.step_phase < .5 else 1
	if not exiting:
		idle.weight = 0.
	exit_age = -1.
	ledge_boots.clear()
	active = true
	draft = SURFACE_DRAFT if entering else maxf(SURFACE_DRAFT, submersion)
	pitch = deg_to_rad(45.)
	clock = PI * float(entry_lead) if entering else 0.0


func capture_pose() -> void:
	outgoing_rotations.resize(rig.get_bone_count())
	for bone in outgoing_rotations.size():
		outgoing_rotations[bone] = rig.get_bone_pose_rotation(bone)
	outgoing_positions = PackedVector3Array([rig.get_bone_pose_position(gait.hips),
			rig.get_bone_pose_position(gait.spine), rig.get_bone_pose_position(gait.chest)])


func begin_exit(support: Feet, from_ledge := false) -> void:
	dive.reset()
	entry_age = -1.
	capture_pose()
	outgoing_boots.clear()
	exit_boot_targets.clear()
	ledge_boots.clear()
	for foot in support.feet:
		var boot := rig.get_bone_global_pose(foot.ankle)
		outgoing_boots.append(boot)
		exit_boot_targets.append(boot.origin)
		if from_ledge:
			ledge_boots.append(rig.global_transform * boot)
	var left := outgoing_boots[0].origin
	var right := outgoing_boots[1].origin
	first_boot = 0 if left.y - .30 * left.z <= right.y - .30 * right.z else 1
	exit_age = 0.
	return_age = -1.


func blend_from_pose(mix: float, weights := PackedFloat32Array()) -> void:
	for bone in outgoing_rotations.size():
		var target := rig.get_bone_pose_rotation(bone)
		var amount := mix if weights.is_empty() else weights[bone]
		rig.set_bone_pose_rotation(bone, outgoing_rotations[bone].slerp(target, amount))
	for i in outgoing_positions.size():
		var bone: int = [gait.hips, gait.spine, gait.chest][i]
		rig.set_bone_pose_position(bone, outgoing_positions[i].lerp(rig.get_bone_pose_position(bone), mix))


func finish_exit_pose(delta: float, grounded: bool, support: Feet, beach: Beach) -> void:
	# While reaching down, wait for support before finishing the rise.
	if grounded:
		exit_age += delta
	elif exit_age < .43:
		exit_age = minf(exit_age + delta, .43)
	if exit_age >= EXIT_DURATION:
		exit_age = -1.
		ledge_boots.clear()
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
	# The chest follows the first planted boot; the shoulders unwind as the weight settles.
	var transfer := smoothstep(.12, .38, exit_age) * (1.0 - smoothstep(.45, .83, exit_age))
	var from_ledge := not ledge_boots.is_empty()
	if from_ledge:
		transfer *= .40
	var lead := support.feet[first_boot].lane
	turn(gait.spine, Basis(Vector3.RIGHT, .15 * transfer))
	turn(gait.chest, Basis(Vector3.BACK, -.055 * lead * transfer))
	turn(gait.head, Basis(Vector3.RIGHT, -.10 * transfer))

	var guide_weight := smoothstep(.02, .23, exit_age) * (1. - smoothstep(.78, EXIT_DURATION, exit_age))
	if from_ledge:
		guide_weight = 1.0 - smoothstep(.43, .76, exit_age)
	var world := rig.global_transform
	for i in support.feet.size():
		var foot := support.feet[i]
		var delay := 0. if i == first_boot else .095
		var tuck := smoothstep(.018 + delay, .40 + delay, exit_age)
		var load := smoothstep(.22 + delay, .62 + delay, exit_age)
		var source := outgoing_boots[i]
		var goal := landing_boots[i]
		var gathered := goal.origin + Vector3(.009 * foot.lane, .12, -.13)
		var target := source.origin.lerp(gathered, tuck).lerp(goal.origin, load)
		var orientation := source.basis.orthonormalized().slerp(goal.basis.orthonormalized(), smoothstep(.02, .72 + delay, exit_age))
		if from_ledge:
			# The first standing pose uses the same footholds as the last frame of the climb.
			var anchored := world.affine_inverse() * ledge_boots[i]
			var release := smoothstep(.15 + delay * .45, .49 + delay, exit_age)
			exit_boot_targets[i] = anchored.origin.lerp(goal.origin, release)
			orientation = anchored.basis.orthonormalized().slerp(goal.basis.orthonormalized(), release)
		else:
			target.x = foot.lane * clampf(target.x * foot.lane, .078, .238)
			exit_boot_targets[i] = exit_boot_targets[i].move_toward(target, delta * (3.9 if grounded else 3.1))
		var ankle := exit_boot_targets[i]
		if grounded:
			var basis := world.basis * orientation
			var toe := rig.get_bone_rest(foot.toe) * foot.tip_local
			var world_ankle := world * ankle
			var floor_y := support.supported_height(foot, beach, world_ankle, basis * foot.heel_local, basis * toe)
			ankle.y += maxf(0., floor_y - world_ankle.y) * smoothstep(.035, .25, exit_age)
		var swimming_rotations: Array[Quaternion] = [rig.get_bone_pose_rotation(foot.thigh),
				rig.get_bone_pose_rotation(foot.shin), rig.get_bone_pose_rotation(foot.ankle)]
		if not from_ledge:
			rig.set_bone_pose_rotation(foot.thigh, walking_rotations[i * 2])
			rig.set_bone_pose_rotation(foot.shin, walking_rotations[i * 2 + 1])
		var knee_hint := Vector3(.105 * foot.lane, .12 * (1. - load), 1.)
		if from_ledge:
			var hip := rig.get_bone_global_pose(foot.thigh).origin
			knee_hint = (ankle - hip).cross(Vector3.RIGHT).normalized()
		support.solve(foot, ankle, orientation, 0., 0., Vector3.ZERO, 0., knee_hint)
		var joints := [foot.thigh, foot.shin, foot.ankle]
		for j in joints.size():
			var joint: int = joints[j]
			rig.set_bone_pose_rotation(joint, swimming_rotations[j].slerp(rig.get_bone_pose_rotation(joint), guide_weight))


func blend_entry_pose(delta: float) -> void:
	entry_age += delta
	if entry_age >= ENTRY_DURATION:
		entry_age = -1.
		return

	var mix := smoothstep(0., ENTRY_DURATION, entry_age)
	var trunk := smoothstep(.01, .78, entry_age)
	entry_weights.fill(mix)
	for bone in [gait.hips, gait.spine, gait.chest]:
		entry_weights[bone] = trunk
	for i in limbs.size():
		var row := limbs[i]
		var delay := .047 if i == entry_lead else 0.
		var push := smoothstep(.074 + delay, .82 + delay, entry_age)
		var reach := smoothstep(.10, .86, entry_age)
		for j in row.size():
			entry_weights[row[j]] = push if j >= 3 else reach
	blend_from_pose(mix, entry_weights)


func move(delta: float, actor: CharacterBody3D, direction: Vector3, lift: float,
		water_level: float, floor_y: float, map_limit: float, wave_speed: float, local_surface: float,
		power := 1.0, flow := Vector3.ZERO) -> void:
	var largest_draft := maxf(SURFACE_DRAFT, water_level - floor_y - .065)
	var down := lift < -.22
	var pressed := (down and not dive_button) or dive.requested
	dive_button = down
	dive.requested = false
	var near_surface := draft <= SURFACE_DRAFT + .175
	if pressed and lift < .15 and near_surface and not dive.active:
		var yaw: float = actor.model.rotation.y
		var heading := Vector3(sin(yaw), 0., cos(yaw))
		if not entering and return_age < 0.0 and actor.dive_clearance(heading, Dive.MIN_COLUMN):
			dive.begin(draft, local_surface - actor.global_position.y, heading)
		else:
			dive.denied = 1.1
	var obstructed: bool = dive.powered and not actor.dive_clearance(dive.heading, Dive.MIN_COLUMN - .18)
	dive.advance(delta, lift > .22 or obstructed)
	if obstructed:
		dive.denied = 1.1
	var can_float := not dive.active and not entering and return_age < 0.0
	var controls_idle := direction.length_squared() < .0144 and absf(lift) < .12
	unattended_time = unattended_time + delta if can_float and controls_idle else 0.0
	if controls_idle:
		var float_goal := .40 * smoothstep(0.0, .34, draft - SURFACE_DRAFT) if unattended_time >= .60 else 0.0
		if unattended_time >= .60 and draft > SURFACE_DRAFT + .015:
			float_goal = maxf(float_goal, .12)
		automatic_lift = move_toward(automatic_lift, float_goal, 1.25 * delta)
		if can_float:
			lift += automatic_lift
	else:
		automatic_lift = 0.0
	if dive.powered:
		draft = minf(largest_draft, maxf(draft, dive.depth_target()))
	elif near_surface and lift < 0.0 and (not dive.active or dive.cancelled):
		lift = 0.0
	else:
		draft = clampf(draft - lift * VERTICAL_SPEED * power * delta, SURFACE_DRAFT, largest_draft)
	if dive.powered:
		lift = 0.0
	var floating := surface_response()
	# The swim controllers work in the moving water's frame of reference.
	var relative_velocity := actor.velocity - current_drift
	current_drift = current_drift.move_toward(flow * (1.0 - land_mix), .46 * delta)
	var horizontal := relative_velocity.slide(Vector3.UP)
	var target_load := OceanCurrent.opposition(direction, current_drift) * (1.0 - land_mix) if not dive.active else 0.0
	current_load = lerpf(current_load, target_load, 1.0 - exp(-4.0 * delta))
	var yaw: float = actor.model.rotation.y
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var cross_flow := current_drift.dot(right) * smoothstep(.08, .65, direction.length())
	current_lean = lerpf(current_lean, clampf(-.10 * cross_flow, -.065, .065), 1.0 - exp(-4.0 * delta))
	var propulsion_power := power * (1.0 - .12 * current_load)
	var momentum := horizontal
	var still := 1. - smoothstep(.08, .53, horizontal.length())
	var at_surface := 1. - smoothstep(.045, .22, draft - SURFACE_DRAFT)
	var resting := direction.length_squared() < .012 and absf(lift) < .12 and not entering and return_age < 0.
	idle.advance(delta, still * at_surface if resting else 0.)
	var stroke_surface := at_surface * (1.0 - smoothstep(.10, .48, -lift)) if not entering and return_age < 0. else 0.
	var propulsion := forward.drive(delta, direction, horizontal, stroke_surface, actor.model.rotation.y, propulsion_power)
	idle_waterline = lerpf(water_level, local_surface, .42)
	var face_offset := rig.to_global(rig.get_bone_global_pose(gait.head).origin).y - actor.global_position.y + .105
	var freeboard_draft := clampf(face_offset - .115, .69, .95)
	# Keep the recovery visible at the surface. The existing spring still follows local waves.
	var stroke_draft := clampf(face_offset + lerpf(-.104, -.224, forward.breath), .48, 1.08)
	freeboard_draft = lerpf(freeboard_draft, stroke_draft, forward.weight)
	var resting_draft := clampf(face_offset - .272, .91, 1.38)
	freeboard_draft = lerpf(freeboard_draft, resting_draft, idle.weight)
	var immersion_goal := lerpf(draft, freeboard_draft, floating)
	var surface_target := lerpf(water_level, local_surface + .13 * wave_speed, .75 * idle.weight)
	surface_target = lerpf(surface_target, lerpf(water_level, local_surface, .43) + .078 * wave_speed,
			forward.weight * (1.0 - idle.weight))
	var local_crest := maxf(0., local_surface - water_level)
	surface_target += idle.weight * minf(.045, local_crest * .34)
	var goal_y := surface_target - immersion_goal
	if dive.powered:
		# During entry use the waterline and hull depth. The head's pose must not lift the physics body.
		var body_weight := smoothstep(0., .17, dive.elapsed) * (1.0 - smoothstep(.90, Dive.HANDOFF, dive.elapsed))
		goal_y = lerpf(goal_y, surface_target - dive.immersion_target(), body_weight)
	goal_y = lerpf(goal_y, maxf(goal_y, floor_y + .025), floating)
	var error := goal_y - actor.global_position.y
	var vertical_limit := VERTICAL_SPEED * lerpf(.30, 1.0, power)
	var desired_vertical := clampf(error * 5.4, -vertical_limit, vertical_limit)
	if dive.powered:
		desired_vertical -= .52 * dive.kick()
	var directed := move_toward(actor.velocity.y, desired_vertical, 9.2 * delta)
	var lift_force := lerpf(24., 40., idle.weight) * error
	var damping := lerpf(7.8, 9.9, idle.weight)
	var wave_lift := lerpf(.71, 1.17, idle.weight) * wave_speed
	var acceleration := clampf(lift_force + damping * (wave_lift - actor.velocity.y), -9.0, 9.0)
	var buoyant := clampf(actor.velocity.y + acceleration * delta, -1.52, 1.52)
	var swim_speed := SPEED
	if entering:
		swim_speed = lerpf(clampf(entry_speed, .48, SPEED), SPEED, smoothstep(0., .69, entry_age))
	horizontal = horizontal.move_toward(direction * swim_speed * propulsion_power,
			(5.4 if not direction.is_zero_approx() else 5.8) * delta)
	horizontal = horizontal.lerp(propulsion, stroke_surface)
	if dive.powered:
		var powered := smoothstep(.13, .42, dive.elapsed)
		var surge := dive.heading * lerpf(.38, 1.53, dive.kick()) * power
		var glide := momentum.move_toward(surge, (1.45 + 3.45 * dive.kick()) * delta)
		horizontal = horizontal.lerp(glide, powered)
	var vertical := lerpf(directed, buoyant, floating)
	if dive.powered:
		underwater.reset()
	else:
		var actual_depth := local_surface - actor.global_position.y - SURFACE_DRAFT
		var depth_mix := smoothstep(.18, .65, draft - SURFACE_DRAFT)
		# During ascent the depth command reaches the surface before the body does.
		var submerged_body := smoothstep(.34, .78, actual_depth) * smoothstep(0.0, .24, underwater.weight)
		var handoff := 1.0 - maxf(dive.weight, dive.arm_weight)
		var swim_mix := maxf(depth_mix, submerged_body) * handoff * (1.0 - land_mix)
		var motion := underwater.drive(delta, swim_mix, direction, lift, desired_vertical,
				relative_velocity, actor.model.rotation.y, propulsion_power)
		horizontal = horizontal.lerp(motion.slide(Vector3.UP), underwater.weight)
		vertical = lerpf(vertical, motion.y, underwater.weight * smoothstep(.13, .60, actual_depth))
	var current := actor.global_position
	var edge := map_limit - EDGE_MARGIN
	var travel := horizontal + current_drift
	if not current_drift.is_zero_approx():
		travel = travel.limit_length(SPEED)
	var next := (current + travel * delta).clamp(Vector3(-edge, -INF, -edge), Vector3(edge, INF, edge))
	actor.velocity.x = (next.x - current.x) / delta
	actor.velocity.z = (next.z - current.z) / delta
	actor.velocity.y = vertical
	actor.move_and_slide()
	# Don't feed a blocked current component back as a false swim stroke.
	for i in actor.get_slide_collision_count():
		var normal := actor.get_slide_collision(i).get_normal().slide(Vector3.UP).normalized()
		if current_drift.dot(normal) < 0.0:
			current_drift = current_drift.slide(normal)
	if absf(next.x) >= edge and next.x * current_drift.x > 0.0:
		current_drift.x = 0.0
	if absf(next.z) >= edge and next.z * current_drift.z > 0.0:
		current_drift.z = 0.0


func clear_current() -> void:
	current_drift = Vector3.ZERO
	current_load = 0.0
	current_lean = 0.0


func drift_unconscious(delta: float, actor: CharacterBody3D, water_level: float,
		flow := Vector3.ZERO, map_limit := INF) -> bool:
	const FLOAT_DRAFT := .53
	var error := water_level - FLOAT_DRAFT - actor.global_position.y
	var drift := actor.velocity.slide(Vector3.UP).lerp(flow, 1.0 - exp(-2.2 * delta))
	var edge := map_limit - EDGE_MARGIN
	var position := actor.global_position
	var next := (position + drift * delta).clamp(Vector3(-edge, -INF, -edge), Vector3(edge, INF, edge))
	drift = (next - position) / delta
	var rise := clampf(error * 2.7, -.67, 1.45)
	actor.velocity = drift + Vector3.UP * move_toward(actor.velocity.y, rise, 2.4 * delta)
	actor.move_and_slide()
	return absf(water_level - FLOAT_DRAFT - actor.global_position.y) <= .15


func surface_response() -> float:
	return 1. - smoothstep(.055, .52, draft - SURFACE_DRAFT)


func pose(delta: float, speed: float, vertical: float, waves := Vector2.ZERO) -> void:
	var arm_blend := maxf(dive.arm_weight, underwater.weight)
	if arm_blend > .02:
		for i in swim_arm_joints.size():
			previous_swim_arms[i] = rig.get_bone_pose_rotation(swim_arm_joints[i])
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
	var floating := surface_response()
	var ascent := dive.recover_at_surface(delta, draft - SURFACE_DRAFT, vertical)
	var face_pitch := pitch - atan(waves.x) * .69 * floating - ascent
	var roll := atan(waves.y) * .72 * floating
	turn(gait.hips, Basis(Vector3.RIGHT, face_pitch) * Basis(Vector3.BACK, roll))
	turn(gait.spine, Basis(Vector3.RIGHT, deg_to_rad(-8.)))
	turn(gait.head, Basis(Vector3.RIGHT, deg_to_rad(-23.)) * Basis(Vector3.BACK, -roll * .50))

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
	forward.pose(delta, idle_waterline, waves, speed)
	idle.pose(idle_waterline, waves, vertical)
	underwater.pose()
	dive.pose()
	if arm_blend > .02:
		# Limit the rare large rotations after combining the dive and swim poses.
		var max_turn := lerpf(TAU * 5.0, TAU * 2.20, arm_blend) * delta
		for i in swim_arm_joints.size():
			var bone := swim_arm_joints[i]
			var target := rig.get_bone_pose_rotation(bone)
			var turn_angle := previous_swim_arms[i].angle_to(target)
			if turn_angle > max_turn:
				rig.set_bone_pose_rotation(bone, previous_swim_arms[i].slerp(target, max_turn / turn_angle))
	if entering:
		blend_entry_pose(delta)
	elif return_age >= 0.:
		return_age += delta
		blend_from_pose(smoothstep(0., RETURN_DURATION, return_age))
		if return_age >= RETURN_DURATION:
			return_age = -1.


func eye_offset() -> float:
	return lerpf(.90, maxf(.90, idle.head_height + .10), idle.weight)


func aim(parent: int, child: int, direction: Vector3) -> void:
	var from := rig.get_bone_global_pose(child).origin - rig.get_bone_global_pose(parent).origin
	turn(parent, Basis(Quaternion(from.normalized(), direction.normalized())))


func turn(bone: int, offset: Basis) -> void:
	var basis := offset * rig.get_bone_global_pose(bone).basis
	var parent := rig.get_bone_parent(bone)
	if parent >= 0:
		basis = rig.get_bone_global_pose(parent).basis.inverse() * basis
	rig.set_bone_pose_rotation(bone, basis.orthonormalized().get_rotation_quaternion())
