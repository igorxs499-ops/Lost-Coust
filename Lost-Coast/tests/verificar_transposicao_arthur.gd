extends "res://tests/verificar_inclinacoes_arthur.gd"

const Plan := preload("res://scripts/PlanoTransposicaoArthur.gd")
const FRONT := .67


func run() -> void:
	root.disable_3d = true
	await traverse(Plan.Style.LOW_STEP, .21, 0)
	await traverse(Plan.Style.ONE_HAND, .48, 1)
	await traverse(Plan.Style.TWO_HANDS, .73, 2)
	await traverse(Plan.Style.RUNNING, .41, 1)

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
	var sole_penetration := 0.0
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
			var tip := actor.skeleton.get_bone_global_pose(foot.toe) * foot.tip_local
			var heel := actor.skeleton.get_bone_global_pose(foot.ankle) * foot.heel_local
			for p: Vector3 in [actor.skeleton.to_global(tip), actor.skeleton.to_global(heel)]:
				if absf(p.x) < dimensions.x * .5 and p.z > face and p.z < face + dimensions.z:
					sole_penetration = maxf(sole_penetration, LEVEL + height - p.y)
		most_hands = maxi(most_hands, hands_down)
		stable_frames += int(hands_down == contacts)
		await tick_actor(Vector3.BACK if running else Vector3.ZERO)
		max_driven_step = maxf(max_driven_step, before.distance_to(actor.position))
		min_forward_step = minf(min_forward_step, actor.position.z - before.z)
	check(started and not actor.vault.active and actor.position.z >= face + dimensions.z + .2
		and max_driven_step < .12 and sole_penetration < .02,
		label + " ultrapassa e aterrissa com deslocamento contínuo e folga nas solas")
	check(most_hands == contacts and stable_frames >= 5 and wrist_error < .03,
		label + " mantém a quantidade e a precisão dos apoios")
	if style == Plan.Style.LOW_STEP:
		check(plan.top_step.is_finite(), "passo baixo encontra apoio para a sola inteira")
	if running:
		check(actor.velocity.z > 3.0 and min_forward_step > 0.0, "corrida conserva impulso até a saída")
	await clear_stage()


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
