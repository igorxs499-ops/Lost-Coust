extends "res://tests/verificar_inclinacoes_arthur.gd"

const Balance := preload("res://scripts/EquilibrioArthur.gd")


func run() -> void:
	root.disable_3d = true
	var light := await encounter(.14, 0.0, 0)
	var frontal := await encounter(.24, 0.0, 1)
	var lateral := await encounter(.18, .79, 1)
	var wall := await encounter(1.20, 0.0, 1)
	var pebble := await encounter(.018, 0.0, 0)
	check(light.kind == Balance.Reaction.LIGHT and light.completed, "contato leve se recupera rapidamente")
	check(frontal.kind == Balance.Reaction.FRONT and frontal.lean > .18, "impacto frontal projeta tronco e cabeça")
	check(lateral.kind == Balance.Reaction.SIDE and lateral.reach > .23, "impacto lateral abre os braços")
	check(light.count == 1 and frontal.count == 1 and lateral.count == 1,
		"o mesmo obstáculo não provoca reações em sequência")
	check(wall.count == 0 and pebble.count == 0, "paredes altas e pedrinhas insignificantes não disparam tropeços")
	check(frontal.length_error < .001 and lateral.length_error < .001
		and maxf(frontal.max_step, lateral.max_step) < .105,
		"a recuperação respeita comprimentos ósseos e o deslocamento físico")
	check(lateral.recovery_cycles > .40 and lateral.shortest_stride < .75 and lateral.supported_ticks > 5,
		"passadas extras reutilizam a marcha e os apoios do Foot IK")
	check(light.control > .68 and light.control < 1.0, "o tropeço leve mantém resposta direcional")

	var rested := Balance.impact_strength(1.65, .12, .9, 0., 1.0)
	var tired := Balance.impact_strength(1.65, .12, .9, 0., .12)
	var descent := Balance.impact_strength(1.65, .12, .9, .4, 1.0)
	check(tired > rested and descent > rested and Balance.impact_strength(4.5, .12, .9, 0., 1.0) > tired,
		"velocidade, descida e resistência alteram a intensidade")
	await unobstructed(0.0)
	await unobstructed(32.0)
	await toe_contact()
	quit(int(failures > 0))


func encounter(height: float, angle: float, pace: int) -> Dictionary:
	await build_stage(0.0)
	actor.desired_yaw = 0.0
	actor.model.rotation.y = 0.0
	actor.pace = pace
	var width := 1.2 if angle > .01 else .52
	ramp_box(Vector3(0.0, LEVEL + height * .5, 3.0), Basis(Vector3.UP, angle), Vector3(width, height, .23))
	var obstacle := stage.get_child(-1) as StaticBody3D
	obstacle.collision_layer = 1
	var balance := actor.ground_balance
	var rig := actor.skeleton
	var kind := Balance.Reaction.NONE
	var previous := kind
	var count := 0
	var completed := false
	var max_step := 0.0
	var length_error := 0.0
	var lean := 0.0
	var reach := 0.0
	var phase := 0.0
	var stride := 1.0
	var control := 1.0
	var supports := 0
	for tick in 220:
		var before := actor.global_position
		var old_phase := actor.gait.step_phase
		await tick_actor(Vector3.BACK)
		var actual := actor.global_position.distance_to(before)
		max_step = maxf(max_step, actual)
		if balance.reaction != Balance.Reaction.NONE:
			kind = balance.reaction
			count += int(previous == Balance.Reaction.NONE)
			var spine := rig.get_bone_global_pose(actor.gait.chest).origin - rig.get_bone_global_pose(actor.gait.hips).origin
			lean = maxf(lean, spine.normalized().z)
			for side_name: String in [".L", ".R"]:
				var arm := rig.get_bone_global_pose(rig.find_bone("UpperArm" + side_name)).origin
				var hand := rig.get_bone_global_pose(rig.find_bone("Hand" + side_name)).origin
				reach = maxf(reach, absf((hand - arm).x))
			for foot in actor.foot_support.feet:
				var upper := rig.get_bone_global_pose(foot.thigh).origin
				var knee := rig.get_bone_global_pose(foot.shin).origin
				var ankle := rig.get_bone_global_pose(foot.ankle).origin
				var thigh_error := absf(knee.distance_to(upper) - foot.thigh_length)
				var shin_error := absf(ankle.distance_to(knee) - foot.shin_length)
				length_error = maxf(length_error, maxf(thigh_error, shin_error))
				if foot.planted and foot.weight >= .94:
					supports += 1
			var right := balance.steer(Vector3.RIGHT, Vector3.UP)
			var left := balance.steer(Vector3.LEFT, Vector3.UP)
			control = minf(control, (right - left).length() * .5)
			if actual > .001:
				phase += fposmod(actor.gait.step_phase - old_phase, 1.0)
			stride = minf(stride, balance.stride_scale())
		elif previous != Balance.Reaction.NONE:
			completed = true
		previous = balance.reaction
	var data := {"kind": kind, "count": count, "completed": completed, "max_step": max_step,
		"length_error": length_error, "lean": lean, "reach": reach, "recovery_cycles": phase,
		"shortest_stride": stride, "control": control, "supported_ticks": supports}
	print("Contato ", height, " / ", angle, " ", data)
	await clear_stage()
	return data


func unobstructed(angle: float) -> void:
	await build_stage(angle)
	actor.pace = 1
	var crossed := false
	for tick in 145:
		await tick_actor(Vector3.BACK)
		crossed = crossed or actor.ground_balance.reaction != Balance.Reaction.NONE
	check(not crossed, "percorrer uma superfície regular de %.0f° não gera tropeços" % angle)
	await clear_stage()


func toe_contact() -> void:
	await build_stage(0.0)
	ramp_box(Vector3(0.45, LEVEL + .075, .14), Basis.IDENTITY, Vector3(.20, .15, .10))
	var obstacle := stage.get_child(-1) as StaticBody3D
	obstacle.collision_layer = 1
	var goal := actor.foot_support
	for foot in goal.feet:
		foot.planted = false
		foot.weight = 0.0
	var foot := goal.feet[0]
	var rig := actor.skeleton
	var balance := actor.ground_balance
	balance.reset()
	for pose: Vector3 in [Vector3(.45, LEVEL + .065, .042), Vector3(.45, LEVEL + .065, .143)]:
		var toe := rig.get_bone_global_pose(foot.toe)
		toe.origin = rig.to_local(pose) - toe.basis * foot.tip_local
		rig.set_bone_global_pose(foot.toe, toe)
		balance.inspect_feet(actor, goal, bed, actor.global_position, Vector3.BACK * 2.9, Vector3.UP, 1.0, DT)
	check(balance.reaction != Balance.Reaction.NONE and not actor.is_on_wall(),
		"a ponta da bota detecta a raiz sem depender de colisão da cápsula")
	actor.enter_water(.80, true)
	check(actor.swimmer.entering and balance.reaction == Balance.Reaction.NONE,
		"entrada na água devolve o controle à transição aquática")
	await clear_stage()


func check(ok: bool, label: String) -> void:
	print("EQUILÍBRIO ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
