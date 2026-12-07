extends SceneTree

const Breath := preload("res://scripts/FolegoArthur.gd")
const Arthur := preload("res://scripts/ArthurJogavel.gd")
const DT := 1.0 / 60.0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var model := Breath.new()
	model.update_airway(.05, -.15, -.15)
	check(model.breathing, "onda breve não corta a respiração")
	model.update_airway(.13, -.20, .05)
	check(model.breathing, "pode respirar com nariz livre e boca coberta")
	model.update_airway(.13, .04, -.20)
	check(model.breathing, "pode respirar com boca livre e nariz coberto")
	model.update_airway(.13, -.04, -.03)
	check(not model.breathing, "boca e nariz cobertos")
	advance(model, 59.0, 0.0)
	check(absf(model.oxygen - 100.0 / 60.0) < .01 and is_equal_approx(model.health, 100.0), "repouso: oxigênio dura 60 s")
	advance(model, 1.0, 0.0)
	check(model.oxygen < .001 and is_equal_approx(model.health, 100.0), "dano começa após zerar oxigênio")
	advance(model, 4.0, 0.0)
	check(absf(model.health - 80.0) < .01, "afogamento: 5 HP por segundo")
	model.update_airway(.11, -.02, .04)
	advance(model, 3.0, 0.0)
	check(absf(model.oxygen - 37.5) < .01 and absf(model.health - 80.0) < .01 and model.gasp > .4,
			"recuperação parcial, ofegante e sem dano na superfície")
	advance(model, 5.0, 0.0)
	check(absf(model.oxygen - 100.0) < .01, "oxigênio volta a 100 em 8 s")
	model.reset()
	model.update_airway(.13, -.20, -.20)
	advance(model, 39.0, 1.0)
	check(absf(model.oxygen - 2.5) < .01 and model.stamina < 20.0 and model.power() < .6,
			"nado: consumo de oxigênio e redução de potência por exaustão")
	advance(model, 1.0, 1.0)
	check(model.oxygen < .001 and absf(model.health - 100.0) < .01, "nado: oxigênio dura 40 s")
	model.reset()
	advance(model, 32.0, 1.0)
	var tired := model.stamina
	var panting := model.gasp
	advance(model, 4.0, 0.0)
	check(tired < 50.0 and model.stamina > tired and panting > .15, "nado na superfície cansa e pausa recupera")

	await check_scene()
	quit(int(failures > 0))


func check_scene() -> void:
	root.disable_3d = true
	change_scene_to_file("res://Enseada.tscn")
	await scene_changed
	var scene := current_scene
	scene.resume_exploration(scene.station.camera.global_transform, scene.station.profile)
	scene.explorer.set_physics_process(false)
	var actor: Arthur = scene.arthur
	var point := Vector2(-15.0, -40.0)
	actor.global_position = Vector3(point.x, actor.water_level(point) - .82, point.y)
	actor.enter_water(.82)
	actor.breath.oxygen = 65.0
	for i in 260:
		await physics_frame
		actor.step(DT, Vector3.ZERO)
	check(actor.swimmer.active and actor.breath.breathing and actor.breath.oxygen > 96.0,
			"cena: recupera oxigênio flutuando na onda")
	actor.global_position = Vector3(point.x, actor.water_level(point) - 3.4, point.y)
	actor.enter_water(3.4)
	for i in 74:
		await physics_frame
		actor.step(DT, Vector3.ZERO)
	check(actor.swimmer.automatic_lift > .29 and actor.get_real_velocity().y > .35
			and actor.swimmer.underwater.stroke_blend > .12, "cena: sobe e dá braçadas ao soltar os controles")
	await physics_frame
	actor.step(DT, Vector3.ZERO, -1.0)
	check(actor.swimmer.automatic_lift == 0.0, "cena: comando manual cancela a subida")
	for i in 225:
		await physics_frame
		actor.step(DT, Vector3.ZERO)
	check(actor.swimmer.active and actor.breath.breathing and actor.swimmer.draft < 1.0,
			"cena: a subida automática termina em repouso na superfície")
	actor.global_position = Vector3(point.x, actor.water_level(point) - 2.0, point.y)
	actor.enter_water(2.0)
	for i in 24:
		await physics_frame
		actor.step(DT, Vector3.ZERO)
	check(actor.swimmer.active and not actor.breath.breathing and actor.breath.oxygen < 100.0,
			"cena: a boca e o nariz no rig ficam sob a onda")
	actor.breath.oxygen = .2
	actor.breath.health = 1.0
	for i in 45:
		await physics_frame
		actor.step(DT, Vector3.ZERO, -1.0)
		if actor.breath.health <= 0.0:
			break
	var collapse_y := actor.global_position.y
	for i in 85:
		await physics_frame
		actor.step(DT, Vector3.ZERO, -1.0)
	check(actor.breath.health == 0.0 and actor.breath.unconscious_time > .85
			and actor.global_position.y > collapse_y + .25,
			"cena: perde saúde e sobe sem propulsão mesmo com o botão de mergulho pressionado")
	var spine := actor.skeleton.get_bone_global_pose(actor.gait.spine).basis
	var chest := actor.skeleton.get_bone_global_pose(actor.gait.chest).basis
	check(spine.y.angle_to(chest.y) > .17, "cena: o tronco fica curvado durante a subida passiva")
	scene.explorer.water_meters.update(actor.breath, true)
	check(scene.explorer.water_meters.visible and scene.explorer.water_meters.health_bar.value == 0.0,
			"cena: HUD mostra o estado de saúde")
	scene.water_audio.update(.25, 1.0, actor.breath, true)
	check(scene.water_audio.low_pass.cutoff_hz < 8000.0 and scene.water_audio.water.playing,
			"cena: câmera submersa aciona filtro e som da água")
	var exposed := false
	for i in 420:
		await physics_frame
		actor.step(DT, Vector3.ZERO)
		exposed = exposed or actor.passive_float_time > .4
		if actor.breath.health == 100.0:
			break
	check(exposed, "cena: Arthur flutua antes de retornar à praia")
	check(not actor.swimmer.active and actor.breath.health == 100.0 and actor.breath.oxygen == 100.0
			and actor.global_position.distance_to(actor.spawn) < .35, "cena: volta à praia com saúde e fôlego")


func advance(model: Breath, seconds: float, effort: float) -> void:
	for i in roundi(seconds / DT):
		model.update(DT, true, effort)


func check(ok: bool, label: String) -> void:
	print("FÔLEGO ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
