extends "res://scripts/CoastDeveloperPanel.gd"

const Weather := preload("res://scripts/CoastWeather.gd")
const Cycle := preload("res://scripts/CoastDayCycle.gd")
const Orbit := preload("res://scripts/CoastOrbit.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const Beach := preload("res://scripts/Beach.gd")
const Runoff := preload("res://scripts/RainRunoff.gd")
const Explorer := preload("res://scripts/CameraExploracao.gd")
const Profile := preload("res://camp/scripts/LobbyProfile.gd")
const ITEM_NAMES := {"head": "Cabeça", "pack": "Mochila", "tool": "Ferramenta"}

var coast: Node3D
var weather: Weather
var cycle: Cycle
var ocean: Ocean
var runoff: Runoff
var beach: Beach
var explorer: Explorer
var shapes: Dictionary[String, Node3D] = {}
var original_poses: Dictionary[String, Transform3D] = {}
var object_index := 0
var metrics_elapsed := 0.0
var weather_choice: OptionButton
var fps_limits := [30, 60, 90, 120, 0]
var terrain_modes := ["Desligada", "Escavar", "Aterrar"]


func configure(world: Node3D) -> void:
	coast = world
	weather = world.weather
	cycle = world.day_cycle
	ocean = world.ocean
	runoff = world.runoff
	beach = world.beach
	explorer = world.explorer
	shapes["Barco naufragado"] = world.wreck
	shapes["Mala"] = world.wreck.luggage
	shapes["Sobrevivente"] = world.survivor
	for label in shapes:
		original_poses[label] = shapes[label].transform
	opened_changed.connect(coast.set_developer_input)
	opened_changed.connect(set_process)
	page_requested.connect(build_page)
	set_process(false)


func build_page(index: int) -> void:
	match index:
		0: build_weather()
		1: build_coast()
		2: build_scene()
		3: build_camera()
		4: build_graphics()
	refresh_telemetry()


func _process(delta: float) -> void:
	metrics_elapsed += delta
	if metrics_elapsed >= .4:
		metrics_elapsed = 0.0
		refresh_telemetry()


func refresh_telemetry() -> void:
	var fps := Engine.get_frames_per_second()
	var calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	telemetry.text = "%d FPS  ·  %.1f ms  ·  %d chamadas de desenho" % [fps, 1000.0 / maxi(fps, 1), calls]


func build_weather() -> void:
	section("Atmosfera")
	var options := ["Automático"]
	options.append_array(Weather.NAMES)
	weather_choice = choice("Clima", options, 0 if weather.automatic else weather.target + 1, choose_weather)
	slider("Cobertura de nuvens", 0., 1., .01, weather.profile.x, func(value: float) -> void:
		use_manual_weather()
		weather.cloud_override = value
		weather.apply_conditions(0.)
		cycle.apply_light())
	slider("Intensidade da chuva", 0., 1., .01, weather.precipitation, override_surface.bind(0))
	slider("Densidade da neblina", 0., .03, .0005, weather.fog_density, override_surface.bind(1), "%.4f")
	slider("Força do vento", 0., 1., .01, weather.wind_strength, override_surface.bind(2))
	var tools := row()
	action(tools, "sky", "Sortear nuvens", func() -> void:
		weather.randomize_clouds()
		set_status("Novas formas de nuvem"))
	action(tools, "up", "Disparar raio", func() -> void:
		coast.lightning.strike(get_viewport().get_camera_3d())
		set_status("Raio à frente da câmera"))
	section("Ciclo do dia")
	slider("Hora solar", 0., 23.99, .01, cycle.hour, cycle.set_hour, "%.2f h")
	choice("Estação", Orbit.SEASONS, cycle.current_season, func(index: int) -> void:
		cycle.set_orbital_progress(Orbit.orbital_progress((index + .5) * PI * .5)))
	slider("Velocidade do calendário", 0., 12., .5, cycle.calendar_speed, func(value: float) -> void:
		cycle.calendar_speed = value, "%.1f×")
	slider("Intensidade do sol", 0., 2., .05, cycle.sun_multiplier, func(value: float) -> void:
		cycle.sun_multiplier = value
		cycle.apply_light(), "%.2f×")


func choose_weather(index: int) -> void:
	weather.automatic = index == 0
	weather.clear_override()
	if index > 0:
		weather.set_weather(index - 1, 0.)
	else:
		weather.front_time = weather.transition
	cycle.apply_light()
	select_page(current_tab, true)


func override_surface(value: float, channel: int) -> void:
	use_manual_weather()
	weather.surface_override[channel] = value
	weather.apply_conditions(0.)
	cycle.apply_light()


func use_manual_weather() -> void:
	if weather.automatic:
		weather.automatic = false
		weather_choice.select(weather.target + 1)
		set_status("Clima manual. Selecione Automático para voltar ao ciclo do jogo.")


func build_coast() -> void:
	section("Mar")
	slider("Força das ondas e da arrebentação", 0., 1.45, .05, ocean.target_sea / Ocean.DEFAULT_SWELL, func(value: float) -> void:
		ocean.target_sea = value * Ocean.DEFAULT_SWELL, "%.2f×")
	toggle("Mostrar mar", ocean.visible, func(enabled: bool) -> void: ocean.visible = enabled, "shore")
	toggle("Simular ondas", ocean.is_physics_processing(), ocean.set_physics_process, "shore")
	var waves := row()
	action(waves, "shore", "Criar onda", func() -> void:
		var view := get_viewport().get_camera_3d().global_position
		ocean.disturb(Vector2(view.x, Beach.shore_offset(view.x) - 7.0), -.19, 2.1)
		set_status("Onda gerada no raso à frente da costa"))
	action(waves, "reset", "Limpar ondas de toque", ocean.clear_ripples)
	section("Areia")
	choice("Ferramenta de toque", terrain_modes, 0 if not coast.brush else (1 if coast.brush_amount < 0. else 2), func(index: int) -> void:
		coast.set_terrain_tool(index))
	slider("Raio da ferramenta", 1.1, 3.5, .02, coast.brush_radius, func(value: float) -> void:
		coast.brush_radius = value, "%.2f m")
	slider("Força da ferramenta", .05, .46, .01, absf(coast.brush_amount), func(value: float) -> void:
		coast.brush_amount = value * signf(coast.brush_amount), "%.2f m")
	action(body, "reset", "Restaurar terreno e ondas de toque", func() -> void:
		coast.restore()
		set_status("Relevo original restaurado"))
	section("Chuva no solo")
	toggle("Simular poças e escoamento", runoff.is_physics_processing(), runoff.set_physics_process, "shore")
	toggle("Mostrar poças", runoff.render_enabled, func(enabled: bool) -> void:
		runoff.render_enabled = enabled
		runoff.visible = enabled and runoff.solver.has_water, "shore")
	var pools := row()
	action(pools, "shore", "Criar poça de teste", func() -> void:
		var point: Vector2 = coast.developer_ground_target()
		runoff.pour(point, .23, 1.7)
		set_status("Água adicionada ao ponto de teste"))
	action(pools, "reset", "Secar poças", func() -> void:
		runoff.clear_water()
		set_status("Água acumulada removida"))


func build_scene() -> void:
	section("Elementos da enseada")
	toggle("Vegetação", coast.vegetation.visible, func(enabled: bool) -> void: coast.vegetation.visible = enabled)
	toggle("Superfície da praia", beach.visible, func(enabled: bool) -> void: beach.visible = enabled, "dig")
	toggle("Partículas de chuva", coast.rain.visible, func(enabled: bool) -> void: coast.rain.visible = enabled, "sky")
	section("Objetos")
	var labels := shapes.keys()
	choice("Selecionar objeto", labels, object_index, func(index: int) -> void:
		object_index = index
		select_page(current_tab, true))
	var label: String = labels[object_index]
	var object := shapes[label]
	toggle("Mostrar " + label.to_lower(), object.visible, func(enabled: bool) -> void: object.visible = enabled, "explore")
	axes("Posição em", object.position, -160., 160., .1, "%.1f m", func(axis: int, value: float) -> void:
		object.position[axis] = value
		coast.refresh_wreck_anchor(object))
	axes("Rotação em", object.rotation_degrees, -180., 180., 1., "%.0f°", func(axis: int, value: float) -> void:
		object.rotation_degrees[axis] = value
		coast.refresh_wreck_anchor(object))
	slider("Escala do objeto", .25, 3., .05, object.scale.x / original_poses[label].basis.get_scale().x, func(value: float) -> void:
		object.scale = original_poses[label].basis.get_scale() * value, "%.2f×")
	action(body, "reset", "Restaurar objeto selecionado", func() -> void:
		object.transform = original_poses[label]
		object.show()
		coast.refresh_wreck_anchor(object)
		select_page(current_tab, true))
	section("Figurino do sobrevivente")
	var data: Dictionary = coast.developer_profile()
	for key in ITEM_NAMES:
		choice(ITEM_NAMES[key], Profile.OPTIONS[key], int(data[key]), apply_item.bind(key))


func axes(label: String, vector: Vector3, low: float, high: float, step: float, format: String, changed: Callable) -> void:
	for axis in 3:
		var title := "%s %s" % [label, ["X", "Y", "Z"][axis]]
		slider(title, low, high, step, vector[axis], axis_changed.bind(axis, changed), format)


func axis_changed(value: float, axis: int, changed: Callable) -> void:
	changed.call(axis, value)


func apply_item(index: int, key: String) -> void:
	var saved: bool = coast.set_developer_item(key, index)
	set_status("Figurino salvo no aparelho" if saved else "Figurino alterado. O aparelho não conseguiu salvar a escolha.")


func build_camera() -> void:
	section("Navegação")
	var nearby := row()
	action(nearby, "wreck", "Naufrágio", teleport.bind(0))
	action(nearby, "shore", "Raso", teleport.bind(1))
	var viewpoints := row()
	action(viewpoints, "dig", "Drenagem", teleport.bind(2))
	action(viewpoints, "overlook", "Mirante", teleport.bind(3))
	section("Controles da câmera")
	var camera := get_viewport().get_camera_3d()
	slider("Campo de visão da câmera ativa", 38., 100., 1., camera.fov, func(value: float) -> void:
		camera.fov = value, "%.0f°")
	slider("Velocidade de exploração", .2, 3., .1, explorer.movement_multiplier, func(value: float) -> void:
		explorer.movement_multiplier = value, "%.1f×")
	slider("Sensibilidade de exploração", .25, 2.5, .05, explorer.look_multiplier, func(value: float) -> void:
		explorer.look_multiplier = value, "%.2f×")


func teleport(index: int) -> void:
	coast.developer_teleport(index)
	set_open(false)


func build_graphics() -> void:
	section("Renderização e áudio")
	var view := get_viewport()
	slider("Escala interna de renderização", .45, 1., .05, view.scaling_3d_scale, func(value: float) -> void:
		view.scaling_3d_scale = value, "%.2f×")
	choice("Limite de FPS", ["30 FPS", "60 FPS", "90 FPS", "120 FPS", "Livre"], fps_limits.find(Engine.max_fps), func(index: int) -> void:
		Engine.max_fps = fps_limits[index])
	toggle("Sombras do sol", cycle.sun.shadow_enabled, func(enabled: bool) -> void: cycle.sun.shadow_enabled = enabled, "sky")
	var bus := AudioServer.get_bus_index("Master")
	toggle("Silenciar jogo", AudioServer.is_bus_mute(bus), func(enabled: bool) -> void: AudioServer.set_bus_mute(bus, enabled))
	slider("Volume geral", 0., 1., .05, AudioServer.get_bus_volume_linear(bus), func(value: float) -> void:
		AudioServer.set_bus_volume_linear(bus, maxf(.00001, value)))
	section("Diagnóstico")
	var diagnostics := note("")
	var refresh := func() -> void:
		var camera := get_viewport().get_camera_3d()
		var point := camera.global_position
		var mib := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
		var vram := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
		var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		var video_memory := "%.1f MiB" % vram if vram > 0.0 else "indisponível"
		diagnostics.text = ("Câmera  X %.1f   Y %.1f   Z %.1f\n"
			+ "Nós %d   ·   Primitivas %d\n"
			+ "Memória da engine %.1f MiB   ·   Vídeo %s") % [point.x, point.y, point.z, nodes, primitives, mib, video_memory]
	refresh.call()
	action(body, "reset", "Atualizar diagnóstico", refresh)
