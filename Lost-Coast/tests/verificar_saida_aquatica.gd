extends SceneTree

# godot --headless --fixed-fps 60 --path . --script res://tests/verificar_saida_aquatica.gd

const DT := 1.0 / 60.0
const Ocean := preload("res://scripts/Ocean.gd")
const Beach := preload("res://scripts/Beach.gd")
const TestSupports := preload("res://tests/ApoiosDeTeste.gd")
var coast: Node3D
var actor: CharacterBody3D
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.disable_3d = true
	change_scene_to_file("res://Enseada.tscn")
	await scene_changed
	coast = current_scene
	coast.resume_exploration(coast.station.camera.global_transform, coast.station.profile)
	coast.explorer.set_physics_process(false)
	coast.weather.set_process(false)
	actor = coast.arthur
	check(not coast.has_node("Paisagem/ApoiosDaEnseada") and not coast.has_node("Sobrevivente"),
			"enseada de produção sem suportes de teste nem personagem parado")
	var supports := TestSupports.new()
	coast.get_node("Paisagem").add_child(supports)
	supports.setup(coast.beach)
	await physics_frame
	var rock: Node3D = supports.get_node("PedraDaMargem")
	var deck: Node3D = supports.get_node("PlataformaDeMadeira")
	await climb(rock, .94, false)
	await climb(deck, .85, true, "--alternate-lead" in OS.get_cmdline_user_args())
	await beach_exit()
	await interrupted(deck)
	await rejected(Vector3(-66., Ocean.LEVEL, -77.), "alto", Vector3(1.8, 2.0, 1.5), 1.0, false)
	await rejected(Vector3(-70., Ocean.LEVEL, -77.), "estreito", Vector3(1.8, 1.4, .32), .40, false)
	await rejected(Vector3(-74., Ocean.LEVEL, -77.), "teto", Vector3(1.8, 1.4, 1.7), .40, true)
	quit(int(failures > 0))

func climb(prop: Node3D, lip: float, platform: bool, switch_lead := false) -> void:
	var start := prop.global_position - Vector3.BACK * (lip + .45)
	await place(start)
	var started := false
	var push_started := false
	var hand_error := 0.0
	var hand_samples := 0
	var climb_ticks := 0
	var recovery_slip := 0.0
	var clearance_time := 0.0
	var planted := false
	var early_plant := false
	var max_step := 0.0
	var knee_width := 0.0
	var knee_flex := 0.0
	var knee_drift := 0.0
	var ankle_gap := INF
	var knee_gap := INF
	var deck_penetration := 0.0
	var drip := false
	for frame in 305:
		await physics_frame
		var prev := actor.global_position
		actor.step(DT, Vector3.BACK if frame < 123 else Vector3.ZERO)
		max_step = maxf(max_step, prev.distance_to(actor.global_position))
		var ledge = actor.water_ledge
		if ledge.active:
			if not started and switch_lead:
				ledge.lead_foot = 1 - ledge.lead_foot
			started = true
			climb_ticks += 1
			push_started = push_started or ledge.high == platform
			var phase: float = ledge.age / ledge.duration
			if phase >= .25:
				var across: Vector3 = Vector3.UP.cross(ledge.heading)
				var edge: Vector3 = ledge.lip_edge
				var knees := PackedVector3Array()
				var ankles := PackedVector3Array()
				for foot in actor.foot_support.feet:
					var knee: Vector3 = actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(foot.shin).origin)
					var boot: Transform3D = actor.skeleton.global_transform * actor.skeleton.get_bone_global_pose(foot.ankle)
					knees.append(knee)
					ankles.append(boot.origin)
					if platform:
						var toe: Vector3 = boot * (actor.skeleton.get_bone_rest(foot.toe) * foot.tip_local)
						var heel: Vector3 = boot * foot.heel_local
						for point: Vector3 in [toe, heel, boot.origin, knee, knee.lerp(boot.origin, .5)]:
							if (point - edge).dot(ledge.heading) > .025:
								deck_penetration = maxf(deck_penetration, ledge.top - point.y)
				var lane: float = actor.foot_support.feet[0].lane
				ankle_gap = minf(ankle_gap, (ankles[0] - ankles[1]).dot(across) * lane)
				knee_gap = minf(knee_gap, (knees[0] - knees[1]).dot(across) * lane)
			if phase >= .33 and phase <= .96:
				var knees := PackedFloat32Array()
				for foot in actor.foot_support.feet:
					var hip: Vector3 = actor.skeleton.get_bone_global_pose(foot.thigh).origin
					var knee: Vector3 = actor.skeleton.get_bone_global_pose(foot.shin).origin
					var ankle: Vector3 = actor.skeleton.get_bone_global_pose(foot.ankle).origin
					knees.append(knee.x)
					knee_flex = maxf(knee_flex, rad_to_deg(PI - (hip - knee).angle_to(ankle - knee)))
					knee_drift = maxf(knee_drift, absf(knee.x - clampf(knee.x, minf(hip.x, ankle.x), maxf(hip.x, ankle.x))))
				knee_width = maxf(knee_width, absf(knees[0] - knees[1]))
			if phase >= .35 and phase <= .65:
				for i in actor.swimmer.forward.arms.size():
					var arm: int = actor.swimmer.forward.arms[i].hand
					var wrist: Vector3 = actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(arm).origin)
					var target: Vector3 = ledge.wrist_anchors[i]
					hand_error = maxf(hand_error, wrist.distance_to(target))
					hand_samples += 1
			if phase > .92:
				var foot = actor.foot_support.feet[0]
				var boot: Transform3D = actor.skeleton.global_transform * actor.skeleton.get_bone_global_pose(foot.ankle)
				var heel := boot * (foot.heel_local as Vector3)
				planted = planted or absf(heel.y - ledge.boot_points[0].y) < .09
			if phase >= .80 and phase <= .86:
				var lead: int = ledge.lead_foot
				var foot = actor.foot_support.feet[lead]
				var boot: Transform3D = actor.skeleton.global_transform * actor.skeleton.get_bone_global_pose(foot.ankle)
				var heel := boot * (foot.heel_local as Vector3)
				early_plant = early_plant or absf(heel.y - ledge.boot_points[lead].y) < .046
		elif actor.swimmer.exiting and not actor.swimmer.ledge_boots.is_empty():
			clearance_time = ledge.duration
			if actor.swimmer.exit_age > .0 and actor.swimmer.exit_age < .15:
				for i in actor.foot_support.feet.size():
					var foot = actor.foot_support.feet[i]
					var boot: Vector3 = actor.skeleton.to_global(actor.skeleton.get_bone_global_pose(foot.ankle).origin)
					var anchor: Vector3 = actor.swimmer.ledge_boots[i].origin
					recovery_slip = maxf(recovery_slip, (boot - anchor).slide(Vector3.UP).length())
		if coast.ocean.foot_spray != null:
			drip = drip or coast.ocean.foot_spray.drops.any(func(d): return not is_inf(d.solid_floor))
		if started and not ledge.active and not actor.swimmer.active and not actor.swimmer.exiting:
			break
	check(started and push_started, prop.name + ": modo de subida")
	print("Sonda ", prop.name, " início ", start, " final ", actor.global_position, " chão=", actor.is_on_floor(),
			" mãos=", hand_error, " pé=", planted, " passo=", max_step, " gotas=", drip,
			" duração=", climb_ticks * DT, " deslizamento=", recovery_slip,
			" joelhos=", knee_width, " flexão=", knee_flex, " desvio lateral=", knee_drift,
			" distância tornozelos=", ankle_gap, " distância joelhos=", knee_gap, " penetração=", deck_penetration)
	check(started and not actor.swimmer.active and not actor.swimmer.exiting and actor.is_on_floor(), prop.name + ": recuperação no chão")
	var expected_time := (1.48 if platform else 1.19) / .90
	check(absf(expected_time - clearance_time) < .001 and absf(climb_ticks * DT - clearance_time) <= DT,
			prop.name + ": animação e deslocamento a 90%")
	check(hand_samples > 20 and hand_error < .020 and recovery_slip < .02 and early_plant and planted and max_step < .09 and drip,
			prop.name + ": apoios e movimento")
	check(knee_width < .37 and knee_flex < 142.0 and knee_drift < .024,
			prop.name + ": joelhos alinhados durante o passo")
	check(started and ankle_gap > .20 and knee_gap > .19, prop.name + ": pernas mantêm lados distintos durante a subida")
	if platform:
		check(deck_penetration < .012, prop.name + ": pernas e botas passam acima da borda")

func beach_exit() -> void:
	var x := -6.0
	var z := Beach.shore_offset(x) - 4.1
	for i in 180:
		if coast.beach.surface(Vector2(x,z)) < Ocean.LEVEL - 1.13:
			break
		z -= .20
	await place(Vector3(x, Ocean.LEVEL, z))
	var exit_seen := false
	var climb_seen := false
	for i in 530:
		await physics_frame
		actor.step(DT, Vector3.BACK)
		exit_seen = exit_seen or actor.swimmer.exiting
		climb_seen = climb_seen or actor.water_ledge.active
	check(exit_seen and not climb_seen and actor.walking and not actor.swimmer.active, "praia: recupera marcha")
	for i in 100:
		await physics_frame
		actor.step(DT, Vector3.ZERO)
	check(actor.is_on_floor() and not actor.walking and actor.velocity.length() < .05, "praia: recupera o repouso")


func interrupted(deck: Node3D) -> void:
	await place(deck.global_position - Vector3.BACK * 1.29)
	var obstruction: StaticBody3D
	var cancelled := false
	for i in 110:
		await physics_frame
		actor.step(DT, Vector3.BACK if obstruction == null else Vector3.ZERO)
		var ledge = actor.water_ledge
		if ledge.active and obstruction == null and ledge.age / ledge.duration > .23:
			var position: Vector3 = ledge.approach
			position.y = ledge.top + .72
			obstruction = box(position, Vector3(.7, .20, .75))
		if obstruction != null and not ledge.active:
			cancelled = actor.swimmer.active and actor.swimmer.return_age >= 0.
			break
	check(cancelled, "obstrução durante a subida: volta a nadar")
	if obstruction != null:
		obstruction.queue_free()

func rejected(location: Vector3, name: String, size: Vector3, rise: float, ceiling: bool) -> void:
	var block := box(location + Vector3.UP * (rise - size.y * .5), size)
	var roof: StaticBody3D
	if ceiling:
		roof = box(location + Vector3.UP * (rise + 1.12), Vector3(2.2, .20, 2.2))
	await place(location - Vector3.BACK * (size.z * .5 + .43))
	var climbed := false
	for i in 130:
		await physics_frame
		actor.step(DT, Vector3.BACK)
		climbed = climbed or actor.water_ledge.active
	check(not climbed and actor.swimmer.active, "rejeita obstáculo " + name)
	block.queue_free()
	if roof != null:
		roof.queue_free()

func box(center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var bounds := BoxShape3D.new()
	bounds.size = size
	collision.shape = bounds
	body.add_child(collision)
	coast.add_child(body)
	body.global_position = center
	return body

func place(point: Vector3) -> void:
	actor.set_controlled(false)
	actor.global_position = Vector3(point.x, Ocean.LEVEL - .82, point.z)
	actor.desired_yaw = 0.0
	actor.model.rotation.y = 0.0
	actor.set_controlled(true)
	actor.enter_water(.82)
	for i in 20:
		await physics_frame
		actor.step(DT, Vector3.ZERO)

func check(ok: bool, label: String) -> void:
	print("SAIDA ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
