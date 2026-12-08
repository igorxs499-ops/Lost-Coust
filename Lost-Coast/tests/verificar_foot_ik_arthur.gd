extends "res://tests/verificar_inclinacoes_arthur.gd"

const Jump := preload("res://scripts/SaltoArthur.gd")
const STEP_HEIGHT := .16
const STEP_CENTER := Vector3(.208, LEVEL, -.015)
const STEP_SIZE := Vector3(.244, STEP_HEIGHT, .68)


func run() -> void:
	root.disable_3d = true
	await build_stage(0.0)
	var tilt := deg_to_rad(12.0)
	var step_normal := Vector3(-sin(tilt), cos(tilt), 0.)
	var step_y := STEP_CENTER + Vector3.UP * STEP_HEIGHT
	place_rock(step_y - step_normal * (STEP_HEIGHT * .5), Basis(Quaternion(Vector3.UP, step_normal)), STEP_SIZE)
	actor.desired_yaw = 0.0
	actor.model.rotation.y = 0.0
	for tick in 80:
		await tick_actor(Vector3.ZERO)
	var feet := actor.foot_support.feet
	var high := feet[0]
	var low := feet[1]
	var rig := actor.skeleton
	var ankle_high := rig.to_global(rig.get_bone_global_pose(high.ankle).origin)
	var ankle_low := rig.to_global(rig.get_bone_global_pose(low.ankle).origin)
	var high_contact := clearance(0, step_y, step_normal)
	var low_contact := clearance(1, step_y, step_normal)
	print("IK apoio alto=", ankle_high, " baixo=", ankle_low, " folgas=", high_contact, "/", low_contact,
		" pés plantados=", high.planted, "/", low.planted, " inclinação=", high.normal)
	check(high.sole.highest_solid() >= 0 and low.sole.highest_solid() < 0,
		"cada bota identifica sua própria superfície")
	check(high.planted and low.planted and ankle_high.y - ankle_low.y > .11,
		"uma bota permanece apoiada acima da outra")
	check(absf(high_contact) < .03 and absf(low_contact) < .03,
		"as solas ficam próximas ao terreno em ambos os níveis")
	check(high.normal.angle_to(step_normal) < deg_to_rad(4.0) and low.normal.angle_to(Vector3.UP) < .02,
		"o tornozelo acompanha a inclinação local da pedra")
	check(is_equal_approx(actor.foot_support.contact_height(high, bed, Vector3(-.23, LEVEL, -.02)), LEVEL),
		"o plano da pedra termina na borda")
	var longest := 0.0
	for tick in 36:
		await tick_actor(Vector3.ZERO)
		longest = maxf(longest, rig.to_global(rig.get_bone_global_pose(high.ankle).origin).distance_to(ankle_high))
		longest = maxf(longest, rig.to_global(rig.get_bone_global_pose(low.ankle).origin).distance_to(ankle_low))
	check(longest < .017, "repouso mantém os apoios sem deriva visível")
	await clear_stage()

	await stop_downhill(16.0, Vector3.FORWARD)
	await stop_downhill(23.0, Vector3.FORWARD)
	await stop_downhill(32.0, Vector3.FORWARD)
	await stop_downhill(46.0, Vector3.FORWARD)
	await stop_downhill(46.0, Vector3(.65, 0., -1.).normalized())

	await track(0, false, "caminhada")
	await track(1, false, "corrida")
	await track(0, true, "agachamento")

	await build_stage(0.0)
	for tick in 75:
		await tick_actor(Vector3.BACK)
	actor.request_jump()
	var preparation := false
	var airborne := false
	var blended_landing := false
	for tick in 210:
		await tick_actor(Vector3.BACK)
		if actor.jump.state == Jump.State.PREPARE:
			preparation = preparation or (actor.foot_support.precise == 0.0)
		if not actor.is_on_floor() and actor.jump.state == Jump.State.AIR:
			airborne = airborne or (actor.foot_support.precise == 0.0)
		if airborne and actor.jump.state == Jump.State.GROUND:
			blended_landing = blended_landing or (actor.foot_support.precise > 0.0 and actor.foot_support.precise < 1.0)
	check(preparation and airborne and blended_landing, "salto usa liberação e retorno progressivos do apoio")
	var ankle_before := actor.skeleton.get_bone_pose_rotation(actor.foot_support.feet[0].ankle)
	actor.enter_water(.80, true)
	check(actor.swimmer.entering and is_equal_approx(actor.swimmer.land_mix, 1.0)
		and actor.foot_support.precise == 0.0
		and ankle_before.is_equal_approx(actor.swimmer.outgoing_rotations[actor.foot_support.feet[0].ankle]),
		"natação recebe a última pose de apoio e esmaece a transição original")
	await clear_stage()
	quit(int(failures > 0))


func stop_downhill(angle: float, heading: Vector3) -> void:
	await build_stage(angle)
	for tick in 80:
		await tick_actor(heading)
	var largest_drop := 0.0
	for tick in 100:
		var before := actor.foot_support.drop
		await tick_actor(Vector3.ZERO)
		largest_drop = maxf(largest_drop, actor.foot_support.drop - before)
	var rig := actor.skeleton
	var separation := 0.0
	var furthest := 0.0
	var closest := INF
	var planted := actor.is_on_floor()
	for foot in actor.foot_support.feet:
		var ankle := rig.get_bone_global_pose(foot.ankle)
		var heel := rig.to_global(ankle * foot.heel_local)
		var toe := rig.to_global(rig.get_bone_global_pose(foot.toe) * foot.tip_local)
		var sole := [heel.y - bed.surface(Vector2(heel.x, heel.z)),
				toe.y - bed.surface(Vector2(toe.x, toe.z))]
		closest = minf(closest, minf(sole[0], sole[1]))
		separation = maxf(separation, minf(sole[0], sole[1]))
		furthest = maxf(furthest, maxf(sole[0], sole[1]))
		planted = planted and foot.planted
	print("IK rampa ", angle, " folga máxima de contato ", separation,
			" folga máxima da sola ", furthest, " ajuste máximo da pelve ", largest_drop)
	check(planted and separation < .025 and furthest < .04 and closest > -.015 and largest_drop < .06,
			"repouso na descida de %.0f° %s apoia ambas as botas" % [angle, heading])
	await clear_stage()


func track(pace: int, low: bool, label: String) -> void:
	await build_stage(0.0)
	var high_plane := LEVEL + .097
	# A faixa lateral está no alcance da sola. O corpo continua sobre o
	# chão plano para isolar o ajuste dos ossos da resolução da cápsula.
	actor.collision_mask = Beach.COLLISION_LAYER
	place_rock(Vector3(.168, high_plane - .045, 4.0), Basis.IDENTITY, Vector3(.19, .09, 24.0))
	actor.desired_yaw = 0.0
	actor.model.rotation.y = 0.0
	actor.crouching = low
	actor.pace = pace
	for tick in 100:
		await tick_actor(Vector3.BACK)
	var seen := 0
	var penetration := 0.0
	var ankle_error := 0.0
	var rig := actor.skeleton
	for tick in 95:
		await tick_actor(Vector3.BACK)
		for foot in actor.foot_support.feet:
			var ankle := rig.get_bone_global_pose(foot.ankle)
			var heel := rig.to_global(ankle * foot.heel_local)
			var toe := rig.to_global(rig.get_bone_global_pose(foot.toe) * foot.tip_local)
			for point: Vector3 in [heel, toe]:
				var ground := high_plane if point.x > .073 and point.x < .263 else LEVEL
				penetration = maxf(penetration, ground - point.y)
			if foot.planted and foot.weight > .9 and foot.sole.has_solid:
				seen += 1
				var error := (rig.to_global(ankle.origin) - foot.target).slide(Vector3.UP).length()
				ankle_error = maxf(ankle_error, error)
	print(label, ": apoios na pedra=", seen, " penetração=", penetration, " desvio=", ankle_error)
	check(seen > 7 and penetration < .04 and ankle_error < .047, label + " adapta os apoios em movimento")
	await clear_stage()


func clearance(index: int, top: Vector3, normal: Vector3) -> float:
	var foot := actor.foot_support.feet[index]
	var rig := actor.skeleton
	var heel := rig.to_global(rig.get_bone_global_pose(foot.ankle) * foot.heel_local)
	var toe := rig.to_global(rig.get_bone_global_pose(foot.toe) * foot.tip_local)
	var result := INF
	for point: Vector3 in [heel, toe]:
		var y := LEVEL
		if absf(point.x - STEP_CENTER.x) < STEP_SIZE.x * .5 and absf(point.z - STEP_CENTER.z) < STEP_SIZE.z * .5:
			y = top.y - normal.x * (point.x - top.x) / normal.y
		result = minf(result, point.y - y)
	return result


func place_rock(point: Vector3, basis: Basis, dimensions: Vector3) -> void:
	ramp_box(point, basis, dimensions)
	var rock := stage.get_child(-1) as StaticBody3D
	rock.collision_layer = 1



func check(ok: bool, label: String) -> void:
	print("FOOT IK ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
