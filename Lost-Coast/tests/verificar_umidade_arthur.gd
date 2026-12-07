extends SceneTree

const BodyMoisture := preload("res://scripts/UmidadeArthur.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const Beach := preload("res://scripts/Beach.gd")
const Weather := preload("res://scripts/CoastWeather.gd")
const DayCycle := preload("res://scripts/CoastDayCycle.gd")
const Arthur := preload("res://scripts/ArthurJogavel.gd")
const ARTHUR_SCENE := preload("res://scenes/ArthurJogavel.tscn")
const DT := BodyMoisture.INTERVAL

var failures := 0


class DryGround extends Beach:
	func surface(_point: Vector2) -> float:
		return Ocean.LEVEL + .5


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var ocean := Ocean.new()
	ocean.sea = 0.0
	var weather := Weather.new()
	var daylight := DayCycle.new()
	var actor := ARTHUR_SCENE.instantiate() as Arthur
	root.add_child(ocean)
	root.add_child(weather)
	root.add_child(daylight)
	root.add_child(actor)
	ocean.set_physics_process(false)
	actor.set_physics_process(false)
	var water := actor.moisture
	water.configure(ocean, null, weather, daylight)
	var base := water.mesh.get_active_material(0)
	actor.position.y = Ocean.LEVEL - .37
	var first_frame := 1.0 / 60.0
	water.step(first_frame, true)
	check(water.mesh.get_active_material(0) == water.wet_material
		and water.wet_material.get_shader_parameter(&"water_present")
		and is_equal_approx(water.wet_material.get_shader_parameter(&"water_middle").y, Ocean.LEVEL)
		and water.moisture[BodyMoisture.Region.LEFT_SHIN] == 0.0,
		"a faixa de contato aparece no primeiro quadro, antes da absorção")
	water.step(DT, true)
	check(water.moisture[BodyMoisture.Region.LEFT_SHIN] > 0.0
		and water.moisture[BodyMoisture.Region.LEFT_SHIN] < .80, "absorção progressiva na canela")
	for frame in 24:
		water.step(DT, true)
	check(water.moisture[BodyMoisture.Region.LEFT_FOOT] > .90
		and water.moisture[BodyMoisture.Region.LEFT_THIGH] == 0.0
		and water.hair_water() == 0.0, "água rasa molha apenas as regiões atingidas")
	check(water.mesh.get_active_material(0) == water.wet_material, "material molhado aplicado à malha do Arthur")
	check(water.moisture[BodyMoisture.Region.LEFT_FOOT] > water.moisture[BodyMoisture.Region.LEFT_SHIN],
		"contato parcial da onda produz umidades diferentes")

	actor.position.y = Ocean.LEVEL + 1.0
	water.step(first_frame, true)
	check(not water.wet_material.get_shader_parameter(&"water_present")
		and water.mesh.get_active_material(0) == water.wet_material,
		"a marca retida continua após a onda recuar")
	actor.position.y = Ocean.LEVEL - .37

	ocean.sea = 1.0
	var low := INF
	var high := -INF
	for time in 48:
		ocean.clock = time * .2
		var sample := water.water_contact(Vector3(0.0, Ocean.LEVEL, 0.0))
		low = minf(low, sample)
		high = maxf(high, sample)
	check(high > .8 and low < .1, "as cristas e os vales mudam o contato")
	ocean.sea = 0.0

	var hand := actor.skeleton.find_bone("Hand.L")
	var original := actor.skeleton.get_bone_global_pose(hand)
	var lowered := original
	lowered.origin.y -= 1.0
	actor.skeleton.set_bone_global_pose(hand, lowered)
	for frame in 12:
		water.step(DT, true)
	check(water.moisture[BodyMoisture.Region.LEFT_HAND] > .5
		and water.moisture[BodyMoisture.Region.RIGHT_HAND] == 0.0, "cada lado acompanha sua própria pose")
	actor.skeleton.set_bone_global_pose(hand, original)

	actor.position.y = Ocean.LEVEL - 2.0
	for frame in 36:
		water.step(DT, true)
	check(water.hair_water() > .95 and water.moisture[BodyMoisture.Region.CHEST] > .95,
		"mergulho molha cabelo e regata")
	actor.position.y = Ocean.LEVEL + 1.0
	for frame in 180:
		water.step(DT, true)
	check(water.moisture[BodyMoisture.Region.FACE] < water.hair_water()
		and water.moisture[BodyMoisture.Region.CHEST] < water.moisture[BodyMoisture.Region.LEFT_THIGH],
		"pele, cabelo e tecidos secam em ritmos independentes")
	var calm := water.moisture[BodyMoisture.Region.CHEST]
	water.moisture[BodyMoisture.Region.CHEST] = 1.0
	weather.wind_strength = 1.0
	daylight.longitude = -PI * .5
	for frame in 180:
		water.step(DT, true)
	check(water.moisture[BodyMoisture.Region.CHEST] < calm, "vento e estação quente aceleram a secagem")
	var shade := water.moisture[BodyMoisture.Region.CHEST]
	water.moisture[BodyMoisture.Region.CHEST] = 1.0
	daylight.sun = DirectionalLight3D.new()
	daylight.sun.light_energy = 1.0
	root.add_child(daylight.sun)
	for frame in 180:
		water.step(DT, true)
	check(water.moisture[BodyMoisture.Region.CHEST] < shade, "a luz solar direta acelera a secagem")

	water.step(250.0, true)
	check(water.hair_water() == 0.0 and water.mesh.get_active_material(0) == base,
		"secagem completa recupera o material original")
	var ground := DryGround.new()
	water.beach = ground
	check(water.water_contact(Vector3(0.0, Ocean.LEVEL - .20, 0.0)) == 0.0,
		"não há contato com o mar onde o terreno fica acima da onda")
	water.beach = null
	ground.free()
	weather.precipitation = 1.0
	for frame in 60:
		water.step(DT, true)
	check(water.hair_water() > water.moisture[BodyMoisture.Region.LEFT_THIGH],
		"chuva molha primeiro as regiões mais expostas")
	var one_step := BodyMoisture.evolve(.2, .8, .03, 1.0)
	var half_steps := BodyMoisture.evolve(BodyMoisture.evolve(.2, .8, .03, .5), .8, .03, .5)
	check(is_equal_approx(one_step, half_steps), "absorção consistente com diferentes intervalos")

	actor.queue_free()
	ocean.queue_free()
	weather.queue_free()
	daylight.sun.queue_free()
	daylight.queue_free()
	await process_frame
	quit(int(failures > 0))


func check(ok: bool, label: String) -> void:
	print("UMIDADE ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
