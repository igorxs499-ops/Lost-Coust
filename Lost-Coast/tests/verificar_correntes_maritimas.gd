extends SceneTree

const Field := preload("res://scripts/CorrentesMaritimas.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const Swim := preload("res://scripts/NatacaoArthur.gd")
const DT := 1.0 / 60.0
var failures := 0
var coast: Node3D
var actor: CharacterBody3D


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var point := Vector2(-16.0, -33.0)
	var channel := Field.sample(point, 4.0, .8, 12.0)
	var shore := Field.sample(point, .5, .3, 12.0)
	var edge := Field.sample(point + Vector2(.1, 0.0), 4.0, .8, 12.0)
	var offshore := Field.sample(Vector2(-45.0, -100.0), 4.0, .8, 12.0)
	check(channel.length() > .24 and channel.length() <= Field.MAX_SPEED and shore.length() < .04,
			"corrente forte no canal e suave no raso")
	check(channel.normalized().dot(offshore.normalized()) < .85, "regiões têm direções diferentes")
	check(channel.distance_to(edge) < .012, "transição contínua entre amostras")
	check(channel.distance_to(Field.sample(point, 4.0, .8, 65.0)) > .025, "variação gradual com o tempo")
	check(Field.sample(point, 4.0, 7.0, 12.0).length() < channel.length(), "corrente atenua em profundidade")

	root.disable_3d = true
	change_scene_to_file("res://Enseada.tscn")
	await scene_changed
	coast = current_scene
	coast.resume_exploration(coast.station.camera.global_transform, coast.station.profile)
	coast.explorer.set_physics_process(false)
	coast.ocean.set_physics_process(false)
	coast.ocean.clock = 12.0
	actor = coast.arthur
	var flow: Vector3 = coast.ocean.current_at(point, Ocean.LEVEL - Swim.SURFACE_DRAFT, coast.beach.surface(point))
	var along := flow.normalized()
	var wood: Node3D = coast.get_node("Paisagem/MadeiraADeriva1")
	var wood_origin := wood.global_position
	var wood_point := Vector2(wood_origin.x, wood_origin.z)
	var wood_flow: Vector3 = coast.ocean.current_at(wood_point, wood_origin.y, coast.beach.surface(wood_point))
	var idle := await swim(point, Vector3.ZERO)
	var against := await swim(point, -along)
	var aided := await swim(point, along)
	check(idle.travel.dot(along) > .5 and idle.step < .045, "Arthur deriva sem saltos quando flutua parado")
	check(aided.travel.dot(along) > -against.travel.dot(along) + 1.0 and -against.travel.dot(along) > .45,
			"corrente ajuda a favor e Arthur mantém controle contra ela")
	check(aided.step <= (Swim.SPEED + .01) * DT, "corrente não ultrapassa o limite de velocidade")
	var exhausted := await swim(point, -along, 5.0)
	check(-exhausted.travel.dot(along) > .12, "mesmo exausto Arthur ainda consegue avançar contra a corrente")
	check(against.stamina + 1.0 < aided.stamina, "nadar contra o fluxo gasta mais resistência")
	check(against.load > .1 and aided.load < .02, "a postura recebe esforço só contra a corrente")
	check((wood.global_position - wood_origin).dot(wood_flow.normalized()) > .7,
			"madeira flutuante acompanha a corrente da Enseada")
	coast.queue_free()
	await process_frame
	quit(int(failures > 0))


func swim(point: Vector2, direction: Vector3, stamina := 100.0) -> Dictionary:
	actor.set_controlled(false)
	actor.global_position = Vector3(point.x, Ocean.LEVEL - Swim.SURFACE_DRAFT, point.y)
	actor.set_controlled(true)
	actor.breath.reset()
	actor.breath.stamina = stamina
	actor.enter_water(Swim.SURFACE_DRAFT)
	var yaw := atan2(direction.x, direction.z)
	actor.model.rotation.y = yaw
	actor.desired_yaw = yaw
	var start: Vector3 = actor.global_position
	var longest := 0.0
	for i in 240:
		await physics_frame
		var previous: Vector3 = actor.global_position
		actor.step(DT, direction)
		longest = maxf(longest, (actor.global_position - previous).slide(Vector3.UP).length())
	var travel: Vector3 = (actor.global_position - start).slide(Vector3.UP)
	print("Corrente ", direction, " deslocamento=", travel, " resistência=", actor.breath.stamina, " carga=", actor.swimmer.current_load)
	return {"travel": travel, "step": longest, "stamina": actor.breath.stamina, "load": actor.swimmer.current_load}


func check(ok: bool, label: String) -> void:
	print("CORRENTE ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
