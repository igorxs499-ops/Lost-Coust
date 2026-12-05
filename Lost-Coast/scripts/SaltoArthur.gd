extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const FootSupport := preload("res://scripts/ApoioDosPes.gd")
const Beach := preload("res://scripts/Beach.gd")
const Motion := preload("res://assets/personagem/SaltosArthur.res")
const HEAVY_SPEED := 3.15
const FALL_SPEED := 1.45
const STOPPED_SPEED := .46
const RUNNING_SPEED := 2.55
const WALK_TAKEOFF_BOOST := 1.16

enum State { GROUND, PREPARE, AIR, FALL, LAND, RECOVER }

class JumpTake:
	var clip: Gait.Clip
	var launch: float
	var apex: float
	var contact: float
	var absorption: float
	var contacts: Array[PackedFloat32Array] = []


var state := State.GROUND
var impact_speed := 0.0
var elapsed := 0.0
var requested := false
var gait: Gait
var clip: Gait.Clip
var duration := 0.0
var jumps: Array[JumpTake] = []
var take: JumpTake
var take_style := 0
var take_time := 0.0
var prepare_from := 0.0
var jump_toes := PackedInt32Array()
var launch_speed := 0.0
var water_load := 0.0
var air_time := 0.0
var descent_time := 0.0
var descending := false
var impact_blend := 0.0
var fall: Gait.Clip
var heavy: Gait.Clip
var moving_landings: Array[Gait.Clip] = []
var moving_recoveries: Array[Gait.Clip] = []
var landing_style := 0
var from_rotations: Array[Quaternion] = []
var from_hip := Vector3.ZERO
var stance_windows := PackedInt32Array([-1, -1])
var sole_anchors := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var floor_query := PhysicsRayQueryParameters3D.new()


func _init(controller: Gait, actor: CharacterBody3D) -> void:
	gait = controller
	jump_toes = PackedInt32Array([gait.skeleton.find_bone("Toe.L"), gait.skeleton.find_bone("Toe.R")])
	for name in [&"SaltoParado", &"SaltoCaminhada", &"SaltoCorrida", &"SaltoCorridaEspelhado"]:
		var animation := Motion.get_animation(name)
		var take_data := JumpTake.new()
		take_data.clip = gait.load_clip(animation)
		take_data.launch = float(animation.get_meta(&"launch"))
		take_data.apex = float(animation.get_meta(&"apex"))
		take_data.contact = float(animation.get_meta(&"contact"))
		take_data.absorption = float(animation.get_meta(&"absorption"))
		for foot in [&"contacts_l", &"contacts_r"]:
			take_data.contacts.append(animation.get_meta(foot, PackedFloat32Array()))
		jumps.append(take_data)

	fall = gait.load_clip(Motion.get_animation(&"QuedaLivre"))
	heavy = gait.load_clip(Motion.get_animation(&"AterrissagemPesada"))
	for name in [&"AterrissagemSuave", &"AterrissagemCaminhada", &"AterrissagemCorrida"]:
		moving_landings.append(gait.load_clip(Motion.get_animation(name)))
	for name in [&"Recuperacao", &"RecuperacaoCaminhada", &"RecuperacaoCorrida"]:
		moving_recoveries.append(gait.load_clip(Motion.get_animation(name)))
	floor_query.collision_mask = actor.collision_mask
	floor_query.exclude = [actor.get_rid()]


func style_at(speed: float) -> int:
	if speed < STOPPED_SPEED:
		return 0
	return 1 if speed < RUNNING_SPEED else 2


func clear_contacts() -> void:
	stance_windows.fill(-1)


func reset() -> void:
	state = State.GROUND
	requested = false
	impact_speed = 0.
	water_load = 0.
	take = null
	clear_contacts()


func enter(next: State, motion: Gait.Clip, seconds: float) -> void:
	state = next
	clip = motion
	duration = maxf(seconds, .001)
	elapsed = 0.
	from_rotations.clear()
	for bone in gait.skeleton.get_bone_count():
		from_rotations.append(gait.skeleton.get_bone_pose_rotation(bone))
	from_hip = gait.skeleton.get_bone_pose_position(gait.hips)


func before_move(delta: float, grounded: bool, upright: bool, speed: float, gravity: float,
		immersion := 0.0, water_run := false) -> float:
	elapsed += delta
	if requested and grounded and upright and state == State.GROUND:
		take_style = style_at(speed)
		water_load = smoothstep(.055, 1.08, immersion)
		if water_load > .04 and water_run and speed > .85:
			take_style = 2
		# Both moving jumps use the single-foot plant and forward recovery from the run.
		take = jumps[0] if take_style == 0 else jumps[2]
		prepare_from = 0.
		var preparation_rate := 1.0
		if take_style == 0:
			preparation_rate = 1.42
		else:
			if take_style == 2:
				preparation_rate = clampf(speed / 2.8, 1.0, 1.85)
			# Start later in the captured plant if the current stride is already loaded.
			var left_toe := gait.skeleton.get_bone_global_pose(jump_toes[0]).origin.z
			var right_toe := gait.skeleton.get_bone_global_pose(jump_toes[1]).origin.z
			if right_toe > left_toe:
				take = jumps[3]
			var forward_toe := maxf(left_toe, right_toe)
			prepare_from = take.launch * .47 * (1.0 - smoothstep(-.06, .34, forward_toe))
		# Keep the walking arc lower while using the running take's contact markers.
		var captured_flight := (take.contact - take.launch) * (.94 if take_style == 1 else 1.)
		# The half-tick correction accounts for gravity starting after toe-off.
		preparation_rate *= 1.0 - .24 * water_load
		launch_speed = .5 * gravity * (clampf(captured_flight, .38, .72) - delta) * (1.0 - .21 * water_load)
		take_time = prepare_from
		enter(State.PREPARE, take.clip, (take.launch - prepare_from) / preparation_rate)
		clear_contacts()
	requested = false
	if state != State.PREPARE:
		return 0.
	if not grounded or not upright:
		reset()
		return 0.
	if elapsed < duration:
		take_time = lerpf(prepare_from, take.launch, elapsed / duration)
		return 0.
	state = State.AIR
	take_time = take.launch
	air_time = 0.
	descent_time = 0.
	descending = false
	elapsed = 0.
	clear_contacts()
	return launch_speed


func after_move(delta: float, actor: CharacterBody3D, grounded_before: bool, incoming: float,
		upright: bool, gravity: float, support: FootSupport) -> void:
	var grounded := actor.is_on_floor()
	if not grounded:
		if upright and state != State.AIR and (state == State.FALL or incoming < -FALL_SPEED):
			if state != State.FALL:
				reset()
				enter(State.FALL, fall, .29)
				support.reset()
		if state == State.AIR:
			advance_flight(delta, actor, gravity)
		return
	if state == State.AIR and grounded_before:
		reset()
		return
	if not grounded_before and upright and (state == State.AIR or state == State.FALL or incoming <= -FALL_SPEED):
		impact_speed = maxf(0., -incoming)
		landing_style = style_at(Vector2(actor.velocity.x, actor.velocity.z).length())
		if state == State.AIR:
			# Sudden ledges can collide before the end of the captured descent.
			# Blend only the missed frames, beginning at the real floor collision.
			impact_blend = clampf(take.contact - take_time - delta, 0., .055)
			take_time = take.contact
			enter(State.LAND, take.clip, take.absorption - take.contact)
		else:
			var landing := heavy if impact_speed >= HEAVY_SPEED else moving_landings[landing_style]
			enter(State.LAND, landing, lerpf(.135, .265, smoothstep(1.5, 5.5, impact_speed)))
		support.reset()
		clear_contacts()
	elif state == State.LAND:
		if take != null:
			take_time = lerpf(take.contact, take.absorption, clampf(elapsed / duration, 0., 1.))
		if elapsed >= duration:
			if take != null:
				var speed := Vector2(actor.velocity.x, actor.velocity.z).length()
				var recovery_rate := clampf(speed / 2.35, 1., 2.25)
				enter(State.RECOVER, take.clip, (take.clip.length - take.absorption) / recovery_rate)
				align_recovery_stride(speed)
			else:
				enter(State.RECOVER, moving_recoveries[landing_style],
						lerpf(.24, .40, smoothstep(2.0, 5.5, impact_speed)))
	elif state == State.RECOVER:
		if take != null:
			take_time = lerpf(take.absorption, take.clip.length, clampf(elapsed / duration, 0., 1.))
		if elapsed >= duration:
			var used_gait_support := uses_gait_support()
			reset()
			if not used_gait_support:
				support.reset()


func align_recovery_stride(speed: float) -> void:
	if landing_style == 0:
		return
	var last_contact := -INF
	var lead_foot := 0
	for index in take.contacts.size():
		var times := take.contacts[index]
		for offset in range(0, times.size(), 2):
			var time := times[offset]
			if time >= take.contact - .025 and time <= take.absorption and time > last_contact:
				last_contact = time
				lead_foot = index
	var stride := lerpf(Gait.WALK_STRIDE, Gait.RUN_STRIDE, gait.run_weight)
	var offset := gait.stance_fraction - speed * duration * recovery_handoff() / stride
	gait.step_phase = fposmod(float(lead_foot) * .5 + offset, 1.)


func recovery_handoff() -> float:
	return .52 if take != null and landing_style == 2 else .12


func uses_gait_support() -> bool:
	return take != null and state == State.RECOVER and landing_style != 0


func advance_flight(delta: float, actor: CharacterBody3D, gravity: float) -> void:
	air_time += delta
	var vertical_speed := actor.velocity.y
	var ascending := vertical_speed > 0.0 and not actor.is_on_ceiling()
	if ascending and not descending:
		var up := clampf(1.0 - (vertical_speed - delta * gravity) / launch_speed, 0., 1.)
		take_time = lerpf(take.launch, take.apex, up)
		return
	descending = true
	descent_time += delta
	var remaining := estimate_ground_time(actor, gravity)
	var down := descent_time / maxf(delta, descent_time + remaining)
	var next := lerpf(take.apex, take.contact, minf(.985, down))
	# A changing floor prediction can only advance the recorded descent.
	take_time = move_toward(take_time, maxf(take_time, next), 2.5 * delta)


func estimate_ground_time(actor: CharacterBody3D, gravity: float) -> float:
	var position := actor.global_position
	var horizontal := Vector3(actor.velocity.x, 0., actor.velocity.z)
	floor_query.from = position + Vector3.UP * .05 + horizontal * .025
	floor_query.to = floor_query.from + Vector3.DOWN * 12.
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(floor_query)
	if hit.is_empty() or (hit.normal as Vector3).y < cos(actor.floor_max_angle):
		# Continue moving through the captured descent when the ground is below
		# the probe or the actor crosses the edge of a platform.
		return maxf(.10, 2.0 * launch_speed / gravity - air_time)
	var normal: Vector3 = hit.normal
	var separation := maxf(0., (position - (hit.position as Vector3)).dot(normal) / normal.y)
	var closing_speed := actor.velocity.dot(normal) / normal.y
	return (closing_speed + sqrt(closing_speed * closing_speed + 2.0 * gravity * separation)) / gravity


func steering_weight() -> float:
	if take == null:
		return 1.
	match state:
		State.PREPARE, State.AIR, State.LAND:
			return 0.
		State.RECOVER:
			return smoothstep(0., duration * .65, elapsed)
	return 1.


func pose() -> float:
	if state == State.GROUND:
		return 0.
	var progress := clampf(elapsed / duration, 0., 1.)
	var phase := progress
	var blend := smoothstep(0., minf(.08, duration * .65), elapsed)
	var strength := 1.
	if take != null:
		phase = take_time / clip.length
		if state == State.LAND:
			blend = smoothstep(0., impact_blend, elapsed) if impact_blend > .001 else 1.
		elif state != State.PREPARE:
			blend = 1.
	elif state == State.LAND:
		blend = smoothstep(0., .055, elapsed)
	if state == State.RECOVER:
		strength = 1.0 - smoothstep(recovery_handoff(), 1., progress)

	var rig := gait.skeleton
	var walking_jump := take != null and take_style == 1
	for bone in rig.get_bone_count():
		if clip.rotations[bone] < 0:
			continue
		var sampled := gait.clip_rotation(clip, bone, phase)
		if walking_jump and bone in gait.relaxed_run_bones:
			sampled = sampled.slerp(gait.repose.rotations[bone], .55)
		var target := from_rotations[bone].slerp(sampled, blend)
		rig.set_bone_pose_rotation(bone, rig.get_bone_pose_rotation(bone).slerp(target, strength))
	var hip := from_hip.lerp(gait.hip_at(clip, phase), blend)
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips).lerp(hip, strength))
	if walking_jump:
		bring_in_arms(strength * blend)
	return strength


func bring_in_arms(weight: float) -> void:
	var rig := gait.skeleton
	for i in gait.arms.size():
		var bone := gait.arms[i]
		var side := 1. if i == 0 else -1.
		var hand := gait.repose.bone_ids["Hand.L" if i == 0 else "Hand.R"] as int
		var spread := (rig.get_bone_global_pose(hand).origin.x - rig.get_bone_global_pose(bone).origin.x) * side
		var tuck := deg_to_rad(11.) * smoothstep(.04, .18, spread) * weight
		var parent := rig.get_bone_parent(bone)
		var axis := (rig.get_bone_global_pose(parent).basis.inverse() * Vector3.BACK).normalized()
		var rotation := rig.get_bone_pose_rotation(bone)
		rig.set_bone_pose_rotation(bone, (Quaternion(axis, -side * tuck) * rotation).normalized())


func support_ground(delta: float, speed: float, beach: Beach, support: FootSupport, influence: float) -> void:
	if state != State.PREPARE and state != State.LAND and state != State.RECOVER:
		return
	var rig := gait.skeleton
	var world := rig.global_transform
	var inverse := world.affine_inverse()
	for index in support.feet.size():
		var foot := support.feet[index]
		var ankle := world * rig.get_bone_global_pose(foot.ankle)
		var toe := world * rig.get_bone_global_pose(foot.toe)
		var heel := ankle.basis * foot.heel_local
		var tip := toe * foot.tip_local - ankle.origin
		var target := ankle.origin
		support.sample_prop(foot, beach, target, delta)
		var floor_y := support.supported_height(foot, beach, target, heel, tip)
		var strength := influence
		if take != null:
			var times := take.contacts[index]
			var window := contact_window(times, take_time) if not uses_gait_support() or influence > .82 else -1
			if window < 0:
				stance_windows[index] = -1
				target.y = maxf(target.y, floor_y)
				if target.y > ankle.origin.y + .001:
					support.solve(foot, inverse * target, inverse.basis * ankle.basis, 1.)
				continue
			var pivot := heel.lerp(tip, smoothstep(-.035, .035, heel.y - tip.y))
			var sole := target + pivot
			if stance_windows[index] != window:
				stance_windows[index] = window
				sole_anchors[index] = sole
			var release := clampf((times[window + 1] - take_time) / .035, 0., 1.)
			if state == State.PREPARE:
				strength *= smoothstep(0., .055, elapsed)
			strength *= release
			var hold := (sole_anchors[index] - sole) * Vector3(1., 0., 1.)
			target += hold.limit_length(lerpf(.14, .21, smoothstep(0., Gait.RUN_SPEED, speed))) * strength
			floor_y = support.supported_height(foot, beach, target, heel, tip)
		else:
			strength *= 1.0 - smoothstep(.018, .16, maxf(0., target.y - floor_y))
		target.y = maxf(floor_y, lerpf(target.y, floor_y, strength))
		if target.distance_squared_to(ankle.origin) > .000001:
			support.solve(foot, inverse * target, inverse.basis * ankle.basis, 1.0 if take != null else .74)


func contact_window(times: PackedFloat32Array, time: float) -> int:
	for index in range(0, times.size(), 2):
		if time + .00001 >= times[index] and time <= times[index + 1]:
			return index
	return -1
