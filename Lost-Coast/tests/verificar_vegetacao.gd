extends SceneTree

const Field := preload("res://scripts/VegetacaoInterativa.gd")
const Arthur := preload("res://scripts/ArthurJogavel.gd")
const DT := 1.0 / 60.0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.disable_3d = true
	change_scene_to_file("res://Enseada.tscn")
	await scene_changed
	var coast := current_scene
	var actor: Arthur = coast.arthur
	var field: Field = coast.vegetation.undergrowth
	check(field.shrubs.size() >= 20 and field.grass_chunks.size() >= 10,
			"grama e arbustos estão instalados na ilha")
	check(actor.foliage.rustles.size() == 9 and actor.foliage.rustles.all(func(stream): return stream != null),
			"três variações de cada tipo de som")
	var shrub := field.shrubs[18]
	var origin := shrub.root.origin
	var branch := field.branch_tip(shrub, 0)
	var approach := origin - Vector3.BACK * .38
	var resistance := 1.0
	for tick in 48:
		field.update(DT, Vector2.ZERO, tick * DT)
		resistance = actor.foliage.sample(DT, approach, Vector3.BACK, Vector3.BACK * 4.2, 0.0)
	check(resistance < .97 and resistance > .80, "arbustos oferecem resistência moderada")
	check(shrub.bend.y > .14 and field.branch_tip(shrub, 0).z > branch.z + .10,
			"galhos cedem gradualmente no sentido de Arthur")
	for tick in 130:
		field.update(DT, Vector2.ZERO, tick * DT)
	check(shrub.bend.length() < .025, "galhos retornam ao soltar o contato")
	var bid := field.branch_tip(shrub, 3)
	field.update(DT, Vector2(.8, 0.0), 1.0)
	check(field.branch_tip(shrub, 3).x > bid.x + .025 and shrub.bend.length() < .025,
			"vento e contato são independentes")
	var grass_point: Vector2 = field.grass_cells.values()[0][0]
	var slot := field.grass_index
	check(field.touch_grass(grass_point, 0.0, 3.0), "grama registra a passagem de Arthur")
	check(field.moving_grass[slot].w > .1, "shader recebe o trajeto do personagem")
	for tick in 95:
		field.update(DT, Vector2.ZERO, tick * DT)
	check(field.moving_grass[slot].w == 0.0, "grama retorna gradualmente")

	actor.model.rotation.y = 0.0
	actor.global_position = origin - Vector3.BACK * .35
	actor.show()
	actor.foliage.nearby = [shrub]
	var rig := actor.skeleton
	var hands := actor.stealth.hands
	var contact := 0.0
	var error := INF
	for tick in 30:
		rig.reset_bone_poses()
		actor.foliage.pose(DT, actor.gait, hands, 0.0, 1.0, true)
		for i in 2:
			var weight: float = actor.foliage.contact_weights[i]
			contact = maxf(contact, weight)
			if weight > .60:
				var arm = hands.arms[i]
				var target: Vector3 = actor.foliage.contact_points[i]
				var wrist := rig.to_global(rig.get_bone_global_pose(arm.hand).origin)
				var fingers: Vector3 = (Vector3.UP + rig.global_basis.x * arm.side * .56 - rig.global_basis.z * .12).normalized()
				var palm := wrist + fingers * .075 + rig.global_basis.z * .018
				error = minf(error, palm.distance_to(target))
	print("IK contato=", contact, " distância palma ao galho=", error)
	check(contact > .70 and error < .12, "mãos encontram galhos alcançáveis no rig original")
	actor.foliage.reset()
	check(actor.foliage.contact_weights == Vector2.ZERO and actor.foliage.density == 0.0,
			"camada de vegetação libera a pose e a velocidade")
	coast.queue_free()
	await process_frame
	quit(int(failures > 0))


func check(ok: bool, label: String) -> void:
	print("VEGETAÇÃO ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
