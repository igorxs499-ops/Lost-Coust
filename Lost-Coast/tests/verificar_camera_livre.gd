extends SceneTree

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.disable_3d = true
	var coast: Node3D = load("res://Enseada.tscn").instantiate()
	root.add_child(coast)
	coast.resume_exploration(coast.camera.global_transform, {})
	for tick in 30:
		await physics_frame
	var explorer = coast.explorer
	var actor: CharacterBody3D = coast.arthur
	explorer.toggle_perspective()
	coast.view_controls["camera"].pressed.emit()
	var actor_before := actor.global_position
	var camera_before: Vector3 = coast.camera.global_position
	explorer.stick_axis = Vector2(1.0, -.45)
	explorer.lift_axis = 1.0
	for tick in 30:
		await process_frame
	check(actor.visible and actor.global_position.is_equal_approx(actor_before)
			and coast.camera.global_position.distance_to(camera_before) > 1.0
			and coast.camera.global_position.y > camera_before.y + .5,
			"câmera livre desloca a visão e mantém Arthur visível no lugar")
	check(actor.model_meshes[0].cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
			"Arthur aparece na câmera livre quando sai da primeira pessoa")
	coast.view_controls["camera"].pressed.emit()
	await process_frame
	check(explorer.grounded and explorer.first_person
			and coast.camera.global_position.distance_to(actor.global_position) < 1.8,
			"o mesmo botão devolve a câmera ao Arthur e restaura a perspectiva")

	explorer.toggle_perspective()
	coast.view_controls["fly"].pressed.emit()
	check(not actor.visible and not explorer.grounded, "Arthur desaparece durante o voo")
	var land := Vector2(5.0, 13.0)
	var height: float = coast.beach.surface(land)
	coast.camera.global_position = Vector3(land.x, height + 12.0, land.y)
	coast.view_controls["fly"].pressed.emit()
	for tick in 25:
		await physics_frame
	check(actor.visible and explorer.grounded and actor.is_on_floor()
			and Vector2(actor.global_position.x, actor.global_position.z).distance_to(land) < .08
			and absf(actor.global_position.y - height) < .28,
			"encerrar o voo aterrissa Arthur nas coordenadas escolhidas")

	coast.view_controls["fly"].pressed.emit()
	var sea := Vector2(10.0, -53.0)
	var waterline: float = coast.ocean.surface(sea)
	coast.camera.global_position = Vector3(sea.x, waterline + 9.0, sea.y)
	coast.view_controls["explore"].pressed.emit()
	await physics_frame
	await process_frame
	check(actor.visible and explorer.grounded and actor.swimmer.active
			and Vector2(actor.global_position.x, actor.global_position.z).distance_to(sea) < .08
			and absf(actor.global_position.y - waterline) < 1.5,
			"voo sobre o oceano retorna à natação na altura da água")

	coast.view_controls["fly"].pressed.emit()
	var below_water := waterline - 3.0
	coast.camera.global_position = Vector3(sea.x, below_water, sea.y)
	coast.view_controls["camera"].pressed.emit()
	await physics_frame
	await process_frame
	check(actor.visible and not explorer.grounded and actor.swimmer.active
			and absf(actor.global_position.y - below_water) < .15,
			"trocar voo submerso por câmera livre devolve Arthur à profundidade escolhida")
	coast.set_process(false)
	coast.water_audio.water.stop()
	await process_frame
	coast.queue_free()
	await process_frame
	quit(int(failures > 0))


func check(ok: bool, label: String) -> void:
	print("CÂMERA ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
