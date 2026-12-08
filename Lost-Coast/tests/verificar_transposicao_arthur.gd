extends "res://tests/verificar_inclinacoes_arthur.gd"

const Plan := preload("res://scripts/PlanoTransposicaoArthur.gd")
const FRONT := .67


func run() -> void:
	root.disable_3d = true
	await traverse(Plan.Style.LOW_STEP, .21, 0)
	await traverse(Plan.Style.ONE_HAND, .37, 1)
	await traverse(Plan.Style.ONE_HAND, .48, 1)
	await traverse(Plan.Style.ONE_HAND, .53, 1)
	await traverse(Plan.Style.ONE_HAND, .61, 1)
	await traverse(Plan.Style.TWO_HANDS, .73, 2)
	await traverse(Plan.Style.RUNNING, .41, 1)
	await traverse(Plan.Style.RUNNING, .21, 0)

	for obstacle: Vector3 in [Vector3(.9, 1.10, .44), Vector3(.95, .61, 1.20), Vector3(.28, .71, .44)]:
		await prepare()
		add_obstacle(FRONT, obstacle)
		await settle()
		check(not await request(), "rejeita geometria fora dos limites %s" % [obstacle])
		await clear_stage()

	await prepare()
	add_obstacle(FRONT, Vector3(.9, .48, .44))
	ramp_box(Vector3(0., LEVEL + 2.17, .92), Basis.IDENTITY, Vector3(2., .18, .9))
	await settle()
	check(not await request(), "teto acima do obstáculo impede a transposição")
	await clear_stage()

	await prepare()
	add_obstacle(FRONT, Vector3(.9, .48, .44))
	stage.get_child(1).queue_free()
	ramp_box(Vector3(0., LEVEL - .18, -3.50), Basis.IDENTITY, Vector3(6., .36, 9.))
	await settle()
	check(not await request(), "uma borda sem piso para aterrissar impede a transposição")
	await clear_stage()

	await prepare()
	add_obstacle(FRONT, Vector3(.95, .73, .48))
	await settle()
	actor.response.stamina = .1
	check(not await request(), "resistência baixa bloqueia apoio alto de duas mãos")
	await clear_stage()

	await prepare()
	add_obstacle(FRONT, Vector3(.9, .48, .44))
	await settle()
	for tick in 12:
		await tick_actor(Vector3.BACK)
	check(not actor.vault.active, "caminhar contra o obstáculo não ativa por conta própria")
	actor.enter_water(.8, true)
	check(not await request() and actor.swimmer.active, "natação mantém a prioridade sobre a transposição")
	await clear_stage()

	await prepare()
	add_obstacle(FRONT, Vector3(.9, .48, .44))
	await settle()
	var started := await request()
	ramp_box(Vector3(0., LEVEL + 1.20, 1.01), Basis.IDENTITY, Vector3(1., 2.4, .16))
	for tick in 70:
		await tick_actor(Vector3.ZERO)
		if not actor.vault.active:
			break
	check(started and not actor.vault.active and actor.position.z < FRONT + .1,
		"novo bloqueio detectado durante o movimento interrompe a passagem")
	await clear_stage()

	await landing_removed()
	quit(int(failures > 0))


func traverse(style: Plan.Style, height: float, contacts: int) -> void:
	await prepare()
	var running := style == Plan.Style.RUNNING
	var face := 4.3 if running else FRONT
	var dimensions := Vector3(.92, height, .46)
	add_obstacle(face, dimensions)
	await settle()
	if running:
		actor.pace = 1
		for tick in 170:
			if actor.position.z >= face - 1.05:
				break
			await tick_actor(Vector3.BACK)
	var started := await request()
	var plan := actor.vault.plan
	var label := Plan.Style.keys()[style] as String
	check(started and plan.style == style and absf(plan.width - dimensions.x) < .03
		and absf(plan.depth - dimensions.z) < .03 and absf(plan.obstacle_height - height) < .025,
		label + " mede o obstáculo e seleciona o movimento")
	var most_hands := 0
	var stable_frames := 0
	var wrist_error := 0.0
	var max_driven_step := 0.0
	var min_forward_step := INF
	var hip := actor.gait.hips
	var last_hip := actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(hip).origin)
	var release_rise := 0.0
	var planted_width := INF
	var sole_penetration := 0.0
	var shin_penetration := 0.0
	var support_ticks := 0
	var toe_off_ticks := 0
	var touchdowns := PackedFloat32Array([2.0, 2.0])
	var push_toe := actor.vault.push_toe
	for tick in 100:
		if not actor.vault.active:
			break
		var before := actor.position
		var hands_down := 0
		for index in 2:
			if actor.vault.hand_load[index] > .90:
				var hand: int = actor.stealth.hands.arms[index].hand
				var point := actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(hand).origin)
				wrist_error = maxf(wrist_error, point.distance_to(actor.vault.wrist_anchors[index]))
				hands_down += 1
			var foot := actor.foot_support.feet[index]
			var ankle := actor.skeleton.get_bone_global_pose(foot.ankle)
			var shin := actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(foot.shin).origin)
			var toe := actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(foot.toe) * foot.tip_local)
			var heel := actor.skeleton.to_global(ankle * foot.heel_local)
			var top_y := LEVEL + height
			for p: Vector3 in [toe, heel]:
				if on_box(p, face, dimensions):
					sole_penetration = maxf(sole_penetration, top_y - p.y)
			for fraction: float in [.05, .25, .50, .75]:
				var point := shin.lerp(actor.skeleton.to_global(ankle.origin), fraction)
				if on_box(point, face + .02, dimensions - Vector3(.04, 0.0, .04)):
					shin_penetration = maxf(shin_penetration, top_y - point.y)
			if index == plan.lead and on_box(toe, face, dimensions) and on_box(heel, face, dimensions):
				if absf(toe.y - top_y) < .025 and absf(heel.y - top_y) < .025:
					support_ticks += 1
			if index == 1 - plan.lead and actor.vault.phase < .29 and toe.distance_to(push_toe) < .023:
				toe_off_ticks += 1
			if minf(toe.z, heel.z) > face + dimensions.z and minf(toe.y, heel.y) < LEVEL + .025:
				touchdowns[index] = minf(touchdowns[index], actor.vault.phase)
		most_hands = maxi(most_hands, hands_down)
		stable_frames += int(hands_down == contacts)
		await tick_actor(Vector3.BACK if running else Vector3.ZERO)
		max_driven_step = maxf(max_driven_step, before.distance_to(actor.position))
		min_forward_step = minf(min_forward_step, actor.position.z - before.z)
		var world_hip := actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(hip).origin)
		if actor.vault.phase > .53 and actor.vault.phase < .79:
			release_rise = maxf(release_rise, world_hip.y - last_hip.y)
		last_hip = world_hip
		if actor.vault.phase > .82:
			var left := actor.skeleton.get_bone_global_pose(actor.foot_support.feet[0].ankle).origin
			var right := actor.skeleton.get_bone_global_pose(actor.foot_support.feet[1].ankle).origin
			planted_width = minf(planted_width, left.x - right.x)
	check(started and not actor.vault.active and actor.position.z >= face + dimensions.z + .2
		and max_driven_step < .12 and sole_penetration < .02 and shin_penetration < .02,
		label + " ultrapassa e aterrissa com deslocamento contínuo e folga nas pernas")
	check(touchdowns[plan.landing_lead] < touchdowns[1 - plan.landing_lead] and touchdowns[1 - plan.landing_lead] < 1.0,
		label + " recebe o peso em uma perna e completa o segundo contato")
	check(most_hands == contacts and stable_frames >= 5 and wrist_error < .03,
		label + " mantém a quantidade e a precisão dos apoios")
	if style == Plan.Style.LOW_STEP or style == Plan.Style.ONE_HAND:
		check(plan.top_step.is_finite() and support_ticks >= 6, label + " fixa o pé no tampo sob carga")
	check(toe_off_ticks >= (4 if running else 8), label + " mantém a ponta do pé de impulso apoiada")
	if running:
		check(actor.velocity.z > 3.0 and min_forward_step > 0.0, "corrida conserva impulso até a saída")
	if style == Plan.Style.ONE_HAND:
		print("Faixa média ", height, " subida por quadro ", release_rise, " separação ", planted_width)
		check(release_rise < .049 and planted_width > .105,
				"altura %.2f solta a mão sem salto do quadril e recebe com os pés separados" % height)
	await clear_stage()


func landing_removed() -> void:
	await prepare()
	stage.get_child(1).queue_free()
	ramp_box(Vector3(0., LEVEL - .18, -3.47), Basis.IDENTITY, Vector3(6., .36, 9.60))
	ramp_box(Vector3(0., LEVEL - .18, 3.0), Basis.IDENTITY, Vector3(6., .36, 3.35))
	var landing := stage.get_child(-1) as StaticBody3D
	add_obstacle(FRONT, Vector3(.87, .53, .49))
	await settle()
	var started := await request()
	for tick in 70:
		if not actor.vault.active or actor.vault.phase >= .57:
			break
		await tick_actor(Vector3.ZERO)
	landing.queue_free()
	for tick in 70:
		if not actor.vault.active:
			break
		await tick_actor(Vector3.ZERO)
	check(started and not actor.vault.active and actor.vault.phase < .84 and actor.fall.active,
			"retirada do piso de recepção durante uma transposição média devolve à queda")
	await clear_stage()


func on_box(point: Vector3, face: float, size: Vector3) -> bool:
	return absf(point.x) < size.x * .5 and point.z > face and point.z < face + size.z


func prepare() -> void:
	await build_stage(0.0)
	actor.desired_yaw = 0.0
	actor.model.rotation.y = 0.0


func add_obstacle(face: float, size: Vector3) -> void:
	ramp_box(Vector3(0., LEVEL + size.y * .5, face + size.z * .5), Basis.IDENTITY, size)
	stage.get_child(-1).collision_layer = 1


func settle() -> void:
	for tick in 5:
		await tick_actor(Vector3.ZERO)


func request() -> bool:
	await physics_frame
	actor.request_vault()
	actor.step(DT, Vector3.BACK)
	return actor.vault.active


func check(ok: bool, label: String) -> void:
	print("TRANSPOSIÇÃO ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
