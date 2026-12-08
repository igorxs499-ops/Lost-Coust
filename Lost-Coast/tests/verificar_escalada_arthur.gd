extends "res://tests/verificar_inclinacoes_arthur.gd"

const Props := preload("res://scripts/ObstaculosCosta.gd")
const Climb := preload("res://scripts/EscaladaArthur.gd")
const Jump := preload("res://scripts/SaltoArthur.gd")
const Fall := preload("res://scripts/QuedaArthur.gd")

var greatest_grip_error := 0.0
var greatest_motion := 0.0
var deepest_leg_clip := 0.0
var closest_shin_to_torso := INF
var least_knee_gap := INF
var greatest_knee_gap := 0.0
var end_boot_error := 0.0
var states: Dictionary = {}
var alternating_ticks := 0


func run() -> void:
	root.disable_3d = true
	await fixture()
	actor.request_climb()
	await sample(36)
	check(actor.climb.state == Climb.State.HANG and states.has(Climb.State.GRAB)
			and actor.climb.foot_load[0] > .95, "agarra a primeira borda e usa o apoio para a bota")
	var first := actor.position
	var supported_cost := actor.climb.effort(1.0)
	await sample(44, Vector3.RIGHT, 14)
	check(actor.climb.state == Climb.State.HANG and actor.position.x > first.x + .24
			and absf(actor.position.y - first.y) < .025 and alternating_ticks >= 8,
		"percorre lateralmente uma pegada por vez")
	var energy := actor.response.stamina
	actor.request_climb()
	await sample(52)
	var next_rise := actor.position.y - first.y
	actor.request_climb()
	await sample(54)
	check(next_rise > .18 and actor.position.y > first.y + .57 and actor.response.stamina < energy - .075,
		"alcança duas fileiras sucessivas e consome resistência")
	actor.request_climb()
	await sample(96)
	check(not actor.climb.active and actor.position.y > LEVEL + 2.40 and actor.is_on_floor()
			and states.has(Climb.State.MANTLE), "ultrapassa a borda e volta à locomoção no topo")
	actor.desired_yaw = PI
	actor.model.rotation.y = PI
	actor.request_climb()
	await sample(90, Vector3.FORWARD, 1)
	check(states.has(Climb.State.LOWER) and actor.climb.state == Climb.State.HANG
			and actor.position.y < LEVEL + .69, "retorna do topo à suspensão com descida contínua")
	actor.request_climb_down()
	await sample(55)
	check(actor.climb.state == Climb.State.HANG and actor.position.y < LEVEL + .31,
		"desce para os apoios inferiores sob comando")
	actor.response.stamina = .055
	await sample(200, Vector3.BACK)
	check(not actor.climb.active and actor.is_on_floor() and actor.position.y < LEVEL + .09,
		"exaurido desce ao chão mesmo com o comando de subir pressionado")
	check(greatest_grip_error < .033 and greatest_motion < .093,
		"as mãos sustentadas ficam nos apoios e a cápsula percorre o trajeto sem saltos")
	check(deepest_leg_clip < .031, "joelhos e solas passam pela borda com folga")
	check(closest_shin_to_torso > .165, "canelas mantêm folga em relação ao tronco na subida e na descida")
	check(least_knee_gap > .19 and greatest_knee_gap < .36 and end_boot_error < .035,
		"joelhos seguem em faixas separadas e as duas botas se encaixam no fim da subida")
	await clear_stage()

	await fixture()
	actor.request_climb()
	await sample(36)
	actor.request_climb()
	await sample(52)
	actor.request_climb()
	await sample(54)
	actor.climb.forced_release = true
	await sample(4)
	check(not actor.climb.active and actor.fall.active and actor.fall.cause == Fall.Cause.CLIMB,
		"perder a pegada devolve a cápsula à gravidade e registra a origem da queda")
	await clear_stage()

	await fixture()
	actor.pace = 1
	actor.toggle_crouch()
	check(not actor.crouching and actor.crouch_blocked_by_run(), "corrida bloqueia o comando de agachar")
	actor.pace = 0
	actor.toggle_crouch()
	check(actor.crouching, "o agachamento aprovado permanece acessível ao andar")
	await clear_stage()

	await build_stage(0.0)
	face_player()
	build_wall(3.05)
	await sample(14)
	actor.request_climb()
	await sample(26)
	check(not actor.climb.active, "parede lisa sem borda ao alcance recusa escalada")
	await clear_stage()

	await build_stage(0.0)
	face_player()
	build_wall(2.34)
	await sample(12)
	actor.request_climb()
	await sample(23)
	check(not actor.climb.active, "da posição em pé não alcança a borda alta")
	actor.request_jump()
	for tick in 90:
		await sample(1)
		if actor.jump.state == Jump.State.AIR and actor.position.y > LEVEL + .35:
			actor.request_climb()
			break
	await sample(38)
	check(actor.climb.state == Climb.State.HANG and actor.position.y > LEVEL + .42,
		"captura a borda durante um salto real")
	check(actor.climb.effort(1.0) > supported_cost * 1.75,
		"suspensão sem apoios para os pés aumenta o esforço")
	await clear_stage()

	await fixture()
	actor.enter_water(.8, true)
	actor.request_climb()
	await sample(3)
	check(actor.swimmer.active and not actor.climb.active, "entrada aquática mantém o controle de natação")
	await clear_stage()
	quit(int(failures > 0))


func fixture() -> void:
	await build_stage(0.0)
	face_player()
	var props := Props.new()
	stage.add_child(props)
	props.build_climbing_rock(Vector3(0.0, LEVEL, 1.39))
	await sample(30, Vector3.BACK)


func face_player() -> void:
	actor.desired_yaw = 0.0
	actor.model.rotation.y = 0.0


func build_wall(height: float) -> void:
	ramp_box(Vector3(0.0, LEVEL + height * .5, 1.15), Basis.IDENTITY, Vector3(2.7, height, 1.08))
	stage.get_child(-1).collision_layer = 1


func sample(frames: int, input := Vector3.ZERO, driven_frames := -1) -> void:
	for tick in frames:
		var previous := actor.position
		await tick_actor(input if driven_frames < 0 or tick < driven_frames else Vector3.ZERO)
		var climb := actor.climb
		states[climb.state] = true
		if not climb.active:
			continue
		greatest_motion = maxf(greatest_motion, actor.position.distance_to(previous))
		if climb.state == Climb.State.REACH:
			alternating_ticks += int(maxf(climb.hand_fixed[0], climb.hand_fixed[1]) > .96
					and minf(climb.hand_fixed[0], climb.hand_fixed[1]) < .60)
		if climb.state == Climb.State.MANTLE or climb.state == Climb.State.LOWER:
			var rig := actor.skeleton
			var hip := rig.to_global(rig.get_bone_global_pose(actor.gait.hips).origin)
			var spine := rig.to_global(rig.get_bone_global_pose(actor.gait.spine).origin)
			var waist := hip.lerp(spine, .45)
			var chest := rig.to_global(rig.get_bone_global_pose(actor.gait.chest).origin)
			for foot in actor.foot_support.feet:
				var knee := rig.to_global(rig.get_bone_global_pose(foot.shin).origin)
				var ankle := rig.get_bone_global_pose(foot.ankle)
				var heel := rig.to_global(ankle * foot.heel_local)
				var toe := rig.to_global(rig.get_bone_global_pose(foot.toe) * foot.tip_local)
				var closest := Geometry3D.get_closest_points_between_segments(
						waist, chest, knee, rig.to_global(ankle.origin))
				closest_shin_to_torso = minf(closest_shin_to_torso, closest[0].distance_to(closest[1]))
				for point in [knee, knee.lerp(heel, .45), heel, toe]:
					var relative: Vector3 = point - climb.station.edge
					var inside := relative.dot(climb.supports.heading)
					deepest_leg_clip = maxf(deepest_leg_clip, minf(inside, -relative.y))
		if climb.state == Climb.State.MANTLE and climb.time / climb.duration > .66:
			var left := actor.foot_support.feet[0]
			var right := actor.foot_support.feet[1]
			var rig := actor.skeleton
			var gap := rig.to_global(rig.get_bone_global_pose(left.shin).origin)
			gap -= rig.to_global(rig.get_bone_global_pose(right.shin).origin)
			var width := gap.dot(climb.supports.across)
			least_knee_gap = minf(least_knee_gap, width)
			greatest_knee_gap = maxf(greatest_knee_gap, width)
			if climb.time >= climb.duration - DT:
				for index in 2:
					var foot := actor.foot_support.feet[index]
					var ankle := rig.to_global(rig.get_bone_global_pose(foot.ankle).origin)
					end_boot_error = maxf(end_boot_error, ankle.distance_to(climb.deck_boots[index].origin))
		for index in 2:
			if climb.hand_fixed[index] < .985:
				continue
			var bone: int = actor.stealth.hands.arms[index].hand
			var wrist := actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(bone).origin)
			greatest_grip_error = maxf(greatest_grip_error, wrist.distance_to(climb.hand_target[index]))


func check(ok: bool, label: String) -> void:
	print("ESCALADA ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
