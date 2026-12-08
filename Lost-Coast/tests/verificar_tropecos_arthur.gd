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
	await toe_contact(0, .24, Balance.Recovery.CLEAR_OBSTACLE)
	await toe_contact(1, .78, Balance.Recovery.QUICK_PLANT)
	await lost_support()
	await recovery_pose(Balance.Recovery.CLEAR_OBSTACLE, 0, 1.0)
	await recovery_pose(Balance.Recovery.QUICK_PLANT, 0, -1.0)
	await recovery_pose(Balance.Recovery.SIDE_STEP, 1, -1.0)
	await recovery_pose(Balance.Recovery.LOST_SUPPORT, 1, 1.0)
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


func toe_contact(index: int, swing: float, expected: Balance.Recovery) -> void:
	await build_stage(0.0)
	var lane := .45 if index == 0 else -.45
	ramp_box(Vector3(lane, LEVEL + .075, .14), Basis.IDENTITY, Vector3(.20, .15, .10))
	var obstacle := stage.get_child(-1) as StaticBody3D
	obstacle.collision_layer = 1
	var goal := actor.foot_support
	for foot in goal.feet:
		foot.planted = false
		foot.weight = 0.0
	var foot := goal.feet[index]
	var rig := actor.skeleton
	var balance := actor.ground_balance
	balance.reset()
	var gait := actor.gait
	gait.step_phase = fposmod(lerpf(gait.stance_fraction, 1.0, swing) - index * .5, 1.0)
	for pose: Vector3 in [Vector3(lane, LEVEL + .065, .042), Vector3(lane, LEVEL + .065, .143)]:
		var toe := rig.get_bone_global_pose(foot.toe)
		toe.origin = rig.to_local(pose) - toe.basis * foot.tip_local
		rig.set_bone_global_pose(foot.toe, toe)
		balance.inspect_feet(actor, actor.gait, goal, bed, actor.global_position, Vector3.BACK * 2.9, Vector3.UP, 1.0, DT)
	check(balance.recovery == expected and balance.contact_foot == index and not actor.is_on_wall(),
		"contato da ponta identifica o pé %d e o momento da passada %.2f" % [index, swing])
	actor.enter_water(.80, true)
	check(actor.swimmer.entering and balance.reaction == Balance.Reaction.NONE,
		"entrada na água devolve o controle à transição aquática")
	await clear_stage()


func lost_support() -> void:
	await build_stage(0.0)
	var balance := actor.ground_balance
	var floor_normal := Vector3.UP
	var bank := Vector3(.70, .71, .05).normalized()
	balance.inspect_ground(bed, actor.global_position, Vector3(0.0, -5.8, 2.65),
			floor_normal, bank, Vector3.BACK * 2.65, 1.0, DT)
	check(balance.recovery == Balance.Recovery.LOST_SUPPORT, "queda curta seleciona recuperação de apoio")
	await clear_stage()


func recovery_pose(action: Balance.Recovery, contact: int, lateral: float) -> void:
	await build_stage(0.0)
	actor.desired_yaw = 0.0
	actor.model.rotation.y = 0.0
	for tick in 60:
		await tick_actor(Vector3.BACK)
	var rig := actor.skeleton
	var balance := actor.ground_balance
	balance.start_event(actor.global_position, Vector3.BACK, Vector3.FORWARD, lateral,
			.76, action, contact, .17)
	var feet := actor.foot_support.feet
	var minimum_width := INF
	var minimum_height := INF
	var maximum_width := 0.0
	var maximum_lift := 0.0
	var support_frames := 0
	var early_contacts := 0
	var followup_contacts := 0
	var previous := PackedVector3Array()
	var largest_step := 0.0
	var expected_foot := contact if action == Balance.Recovery.CLEAR_OBSTACLE else 1 - contact
	if action == Balance.Recovery.SIDE_STEP:
		expected_foot = 0 if lateral > .0 else 1
	for tick in ceili(balance.duration / DT):
		await tick_actor(Vector3.BACK)
		if balance.reaction == Balance.Reaction.NONE:
			break
		var t := balance.age / balance.duration
		var ankles := PackedVector3Array()
		var loaded := false
		for index in feet.size():
			var foot := feet[index]
			var ankle := rig.get_bone_global_pose(foot.ankle)
			ankles.append(ankle.origin)
			var heel := rig.to_global(ankle * foot.heel_local)
			var toe := rig.to_global(rig.get_bone_global_pose(foot.toe) * foot.tip_local)
			var clearance := minf(heel.y, toe.y) - LEVEL
			minimum_height = minf(minimum_height, clearance)
			if index == expected_foot and t > .20 and t < .49:
				maximum_lift = maxf(maximum_lift, clearance)
			if index == contact and t > .20 and t < .33 and absf(clearance) < .04:
				early_contacts += 1
			if foot.planted and foot.weight > .85 and absf(clearance) < .045:
				loaded = true
				if index == expected_foot and t > .64:
					followup_contacts += 1
			if not previous.is_empty():
				largest_step = maxf(largest_step, ankles[index].distance_to(previous[index]))
		previous = ankles
		var width := ankles[0].x - ankles[1].x
		minimum_width = minf(minimum_width, width)
		maximum_width = maxf(maximum_width, width)
		support_frames += int(loaded)
	print("Pose ", Balance.Recovery.keys()[action], " largura ", minimum_width, "–", maximum_width,
			", sola ", minimum_height, "–", maximum_lift, ", apoios ", support_frames,
			", movimento máximo por quadro ", largest_step)
	check(minimum_width > .065 and minimum_height > -.027 and largest_step < .125 and support_frames > 12,
			"%s mantém apoio, separação das pernas e continuidade" % Balance.Recovery.keys()[action])
	match action:
		Balance.Recovery.CLEAR_OBSTACLE:
			check(maximum_lift > .14, "tropeço cedo levanta a bota atingida")
		Balance.Recovery.QUICK_PLANT:
			check(early_contacts >= 3 and maximum_lift > .052 and followup_contacts > 1,
					"tropeço tardio pousa a bota atingida e alcança apoio com a outra")
		Balance.Recovery.SIDE_STEP, Balance.Recovery.LOST_SUPPORT:
			check(maximum_width > .29, "passo lateral e perda de apoio alargam a base")
	await clear_stage()


func check(ok: bool, label: String) -> void:
	print("EQUILÍBRIO ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
