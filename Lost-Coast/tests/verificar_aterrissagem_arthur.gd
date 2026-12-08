extends "res://tests/verificar_inclinacoes_arthur.gd"

const Land := preload("res://scripts/AterrissagemArthur.gd")
const Jump := preload("res://scripts/SaltoArthur.gd")


func run() -> void:
	root.disable_3d = true
	await build_stage(0.0)
	for tick in 20:
		await tick_actor(Vector3.ZERO)
	actor.request_jump()
	var used_take := false
	for tick in 110:
		await tick_actor(Vector3.ZERO)
		used_take = used_take or (actor.jump.state == Jump.State.LAND and actor.jump.take != null)
	check(used_take and actor.landing.mode == Land.Mode.LIGHT and not actor.landing.active,
			"salto baixo conserva a aterrissagem leve da captura")
	await clear_stage()

	var flex := await scenario_drop(.90)
	var heavy := await scenario_drop(1.95)
	var brace := await scenario_drop(3.75)
	check(flex.mode == Land.Mode.FLEX and heavy.mode == Land.Mode.HEAVY and heavy.hip < flex.hip - .12
			and heavy.knee > flex.knee + .26, "flexão moderada e agachamento profundo distribuem o impacto")
	check(brace.mode == Land.Mode.HANDS and brace.palm > .83 and brace.palm_error < .060
			and brace.stance_error < .065 and brace.tangent_error < .075, "mãos e sola da bota sustentam o peso e mantêm a posição")
	var lateral := await scenario_drop(1.75, 0.0, 0.0, true, false, 2.70)
	var mirrored := await scenario_drop(1.75, 0.0, 0.0, true, false, -2.70)
	var backstep := await scenario_drop(1.75, -2.70, 0.0, true)
	check(lateral.balance == Land.Balance.LATERAL and mirrored.balance == Land.Balance.LATERAL
			and lateral.side > 0.0 and mirrored.side < 0.0 and lateral.boot_reach > .20 and mirrored.boot_reach > .20
			and lateral.returned and mirrored.returned, "passo lateral apoia a bota do lado do impulso, nos dois sentidos")
	check(backstep.balance == Land.Balance.BACKSTEP and backstep.boot_reach > .20 and backstep.returned
			and backstep.max_bone_error < .004, "impulso para trás recebe passo de correção próprio")
	var roll := await scenario_drop(3.65, 4.2)
	check(roll.mode == Land.Mode.ROLL and roll.inverted and roll.upright and roll.distance > .36 and roll.max_step < .104,
			"rolamento efetivo redistribui o impulso horizontal sem deslocar a cápsula por teletransporte")
	check(roll.entry_feet > .70 and roll.palm > .50 and roll.exit_feet > .90
			and roll.min_clearance > .06 and roll.arm_clearance > -.015,
			"rolamento carrega as botas na entrada, passa pelo ombro e reassenta os pés na saída")
	var diagonal := await scenario_drop(3.65, 4.2, 0.0, true, false, -1.35)
	check(diagonal.mode == Land.Mode.ROLL and diagonal.side < 0.0 and diagonal.travel.x < -.30
			and diagonal.upright and diagonal.exit_feet > .90,
			"rolamento acompanha o impulso diagonal e espelha o ombro de entrada")
	var continuous := true
	var last_angle := 0.0
	for tick in range(1, 121):
		var angle := Land.roll_path(tick / 120.0).y
		continuous = continuous and angle >= last_angle - .0001 and angle - last_angle < .15
		last_angle = angle
	check(continuous and is_equal_approx(last_angle, TAU), "a pelve completa um giro contínuo sem girar para trás")
	var wall := await scenario_drop(3.65, 4.2, 0.0, false, true)
	check(wall.mode != Land.Mode.ROLL, "um obstáculo na trajetória impede o rolamento")
	var slope := await scenario_drop(3.9, 3.3, 24.0)
	check(slope.mode != Land.Mode.ROLL and slope.normal.y < .95 and slope.returned and slope.min_clearance > -.025,
			"inclinação real do chão orienta a recuperação e recusa rolar na rampa íngreme")
	var down_slope := await scenario_drop(6.8, 0.0, 22.0)
	check(down_slope.mode == Land.Mode.RAGDOLL and down_slope.returned and down_slope.normal.y < .95
			and down_slope.min_clearance > -.02, "levantada do ragdoll respeita a superfície inclinada")
	var front := await scenario_drop(6.6)
	var back := await scenario_drop(6.6, -1.7, 0.0, true)
	check(front.mode == Land.Mode.RAGDOLL and front.rest == Land.Rest.FRONT and front.face > .55
			and back.mode == Land.Mode.RAGDOLL and back.rest == Land.Rest.BACK and back.face < -.55,
			"queda grave produz posturas de repouso distintas de bruços e de costas")
	check(front.returned and back.returned and front.impairment > .35 and back.impairment > .35
			and front.physical > .08 and back.physical > .08 and minf(front.min_clearance, back.min_clearance) > -.02
			and maxf(front.knee, back.knee) < 2.42,
			"massas do ragdoll existente acompanham o chão, depois Arthur se levanta com mobilidade reduzida")
	check(roll.max_bone_error < .004 and back.max_bone_error < .004 and front.max_bone_error < .004,
			"as pernas e os braços conservam os comprimentos durante a recuperação")
	await headroom_fixture()
	quit(int(failures > 0))


func scenario_drop(drop: float, motion := 0.0, angle := 0.0, face_forward := false, wall := false,
		lateral_motion := 0.0) -> Dictionary:
	await build_stage(angle)
	actor.position.y += drop
	actor.model.rotation.y = 0.0
	actor.desired_yaw = 0.0
	await tick_actor(Vector3.ZERO)
	actor.velocity.z = motion
	actor.velocity.x = lateral_motion
	if wall:
		var distance := motion * sqrt(2.0 * drop / Arthur.GRAVITY)
		ramp_box(Vector3(0.0, LEVEL + .65, distance + .58), Basis.IDENTITY, Vector3(2.0, 1.3, .13))
	var landed := false
	var finished := false
	var hit := Vector3.ZERO
	var last := actor.global_position
	var wear := 0.0
	var hip := INF
	var lowest := INF
	var longest := 0.0
	var knee := 0.0
	var palm := 0.0
	var palm_error := 0.0
	var tangent_error := 0.0
	var max_foot_error := 0.0
	var anatomical := 0.0
	var physics_applied := 0.0
	var inverted := false
	var resting_face := 0.0
	var upright_after_roll := true
	var actual_normal := Vector3.UP
	var last_phase := -1.0
	var boot_reach := 0.0
	var entry_feet := 0.0
	var exit_feet := 0.0
	var arm_clearance := INF
	for tick in 380:
		if face_forward and not landed:
			actor.model.rotation.y = 0.0
			actor.desired_yaw = 0.0
			actor.yaw_rate = 0.0
		await tick_actor(Vector3.ZERO)
		var recovery := actor.landing
		if not landed and recovery.active:
			landed = true
			hit = actor.global_position
			last = hit
			actual_normal = recovery.normal
		if not landed:
			continue
		if not recovery.active:
			wear = recovery.impairment
			finished = actor.is_on_floor()
			break
		last_phase = recovery.phase
		var rig := actor.skeleton
		var pelvis := rig.to_global(rig.get_bone_global_pose(actor.gait.hips).origin)
		var head := rig.to_global(rig.get_bone_global_pose(actor.gait.head).origin)
		var chest := rig.to_global(rig.get_bone_global_pose(actor.gait.chest).origin)
		var spine := (chest - pelvis).normalized()
		var head_height := head.y - bed.surface(Vector2(head.x, head.z))
		lowest = minf(lowest, head_height - .094)
		hip = minf(hip, pelvis.y - bed.surface(Vector2(pelvis.x, pelvis.z)))
		longest = maxf(longest, actor.global_position.distance_to(last))
		last = actor.global_position
		inverted = inverted or spine.dot(actual_normal) < -.36
		if recovery.mode == Land.Mode.ROLL and recovery.phase > .75:
			upright_after_roll = upright_after_roll and spine.dot(actual_normal) > .44
		if recovery.phase > .27 and recovery.phase < .40:
			resting_face = spine.dot(recovery.forward)
		palm = maxf(palm, maxf(recovery.palm_load[0], recovery.palm_load[1]))
		for index in 2:
			var arm: Land.Hands.Arm = actor.stealth.hands.arms[index]
			var foot := actor.foot_support.feet[index]
			var thigh := rig.get_bone_global_pose(foot.thigh).origin
			var shin := rig.get_bone_global_pose(foot.shin).origin
			var ankle := rig.get_bone_global_pose(foot.ankle)
			var upper := rig.get_bone_global_pose(arm.upper).origin
			var forearm := rig.get_bone_global_pose(arm.forearm).origin
			var wrist := rig.get_bone_global_pose(arm.hand).origin
			knee = maxf(knee, (shin - thigh).angle_to(ankle.origin - shin))
			anatomical = maxf(anatomical, absf(thigh.distance_to(shin) - foot.thigh_length))
			anatomical = maxf(anatomical, absf(ankle.origin.distance_to(shin) - foot.shin_length))
			anatomical = maxf(anatomical, absf(upper.distance_to(forearm) - arm.upper_length))
			anatomical = maxf(anatomical, absf(wrist.distance_to(forearm) - arm.forearm_length))
			if recovery.mode == Land.Mode.ROLL:
				if recovery.phase < .21:
					entry_feet = maxf(entry_feet, recovery.feet_load[index])
				elif recovery.phase > .70:
					exit_feet = maxf(exit_feet, recovery.feet_load[index])
				for joint in [wrist, forearm]:
					var point := rig.to_global(joint)
					arm_clearance = minf(arm_clearance, point.y - bed.surface(Vector2(point.x, point.z)))
			if recovery.palm_load[index] > .83:
				var anchor: Land.Contact = recovery.palms[index]
				var hand := rig.to_global(wrist)
				var wrist_error := hand - recovery.wrist_at(anchor)
				palm_error = maxf(palm_error, absf(wrist_error.dot(anchor.normal)))
				tangent_error = maxf(tangent_error, wrist_error.slide(anchor.normal).length())
			if recovery.feet_load[index] > .97:
				var anchor: Land.Contact = recovery.soles[index]
				if foot.lane == recovery.side:
					var relative := anchor.point - actor.global_position
					if recovery.balance == Land.Balance.LATERAL:
						boot_reach = maxf(boot_reach, relative.dot(recovery.across) * foot.lane)
					elif recovery.balance == Land.Balance.BACKSTEP:
						boot_reach = maxf(boot_reach, -relative.dot(recovery.forward))
				var heel := rig.to_global(ankle * foot.heel_local)
				var tip := rig.to_global(rig.get_bone_global_pose(foot.toe) * foot.tip_local)
				max_foot_error = maxf(max_foot_error, absf(minf((heel - anchor.point).dot(anchor.normal),
						(tip - anchor.point).dot(anchor.normal)) - .009))
			if recovery.mode == Land.Mode.RAGDOLL and recovery.phase > .07 and recovery.phase < .30:
				physics_applied = maxf(physics_applied, actor.fall_body.masses[index].velocity.length())
	var out := {"mode": actor.landing.mode, "rest": actor.landing.rest, "returned": landed and finished,
			"entry_feet": entry_feet, "exit_feet": exit_feet, "arm_clearance": arm_clearance,
			"balance": actor.landing.balance, "side": actor.landing.side, "boot_reach": boot_reach,
			"travel": actor.global_position - hit,
			"normal": actual_normal, "phase": last_phase, "hip": hip, "knee": knee, "palm": palm,
			"palm_error": palm_error, "tangent_error": tangent_error, "stance_error": max_foot_error, "distance": hit.distance_to(actor.global_position),
			"max_step": longest, "min_clearance": lowest, "impairment": wear,
			"max_bone_error": anatomical, "inverted": inverted, "upright": upright_after_roll, "face": resting_face, "physical": physics_applied}
	print("ATERRISSAGEM queda ", drop, " / ", motion, " / ", angle, " ", out)
	await clear_stage()
	return out


func headroom_fixture() -> void:
	await build_stage(0.0)
	actor.position.y += 3.65
	for tick in 160:
		await tick_actor(Vector3.ZERO)
		if actor.landing.active and actor.landing.phase >= .35:
			break
	ramp_box(Vector3(0.0, LEVEL + 1.39, 0.0), Basis.IDENTITY, Vector3(1.38, .19, 2.0))
	for tick in 85:
		await tick_actor(Vector3.ZERO)
	check(actor.landing.active and actor.landing.blocked and actor.landing.head_height < 1.33,
			"teto baixo segura a recuperação na altura que cabe")
	for tick in 210:
		await tick_actor(Vector3.RIGHT)
	check(not actor.landing.active and actor.global_position.x > .95 and actor.is_on_floor(),
			"Arthur se afasta do teto e completa a recuperação sem atravessá-lo")
	await clear_stage()


func check(ok: bool, label: String) -> void:
	print("ATERRISSAGEM ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
