extends Node3D

const CoastControl := preload("res://scripts/CoastControl.gd")
const RemoteArthur := preload("res://scripts/ArthurRemoto.gd")
var view_controls: Dictionary[String, Button] = {}

const Beach:= preload("res://scripts/Beach.gd")
const Ocean:= preload("res://scripts/Ocean.gd")
const WaterReflection := preload("res://scripts/ReflexoCosteiro.gd")
const Seabed := preload("res://scripts/FundoDoMar.gd")
const Reefs := preload("res://scripts/Recifes.gd")
const Driftwood := preload("res://scripts/MadeiraADeriva.gd")
const Planting:= preload("res://scripts/VegetacaoCosta.gd")
const FreeCamera:= preload("res://scripts/CameraExploracao.gd")
const DryObstacles := preload("res://scripts/ObstaculosCosta.gd")
const PLAYABLE_ARTHUR := preload("res://scenes/ArthurJogavel.tscn")
const Arthur := preload("res://scripts/ArthurJogavel.gd")
const Lobby := preload("res://Lobby.tscn")
const CoastDayCycle := preload("res://scripts/CoastDayCycle.gd")
const CoastWeather := preload("res://scripts/CoastWeather.gd")
const RainRunoff := preload("res://scripts/RainRunoff.gd")
const CoastLightning := preload("res://scripts/CoastLightning.gd")
const CoastDeveloper := preload("res://scripts/CoastDeveloper.gd")
const LobbyProfile := preload("res://camp/scripts/LobbyProfile.gd")
const RAIN_SCENE := preload("res://camp/scenes/ChuvaCosteira.tscn")
const RAIN_AUDIO := preload("res://camp/assets/chuva-costa.ogg")
const Wreck := preload("res://camp/scenes/Derelict.tscn")
var station: Node3D
var wreck: Node3D
var hud: Control
var rain: GPUParticles3D
var rain_streak: QuadMesh
var streak_intensity := -1.0
var rain_audio := AudioStreamPlayer.new()
var water_audio := preload("res://scripts/AudioAquatico.gd").new()
var runoff := RainRunoff.new()
var lightning := CoastLightning.new()
var season_button: Button
var dig_button: Button
var developer: CoastDeveloper

var arthur: Arthur
@onready var beach: Beach = $Areia
@onready var ocean: Ocean = $Agua
@onready var camera: Camera3D = $Camera
@onready var sun: DirectionalLight3D = $Sol
@onready var day_cycle: CoastDayCycle = $CicloDoDia
@onready var weather: CoastWeather = $Tempo
const OVERLOOK_TARGET:= Vector3(0.0, 3.8, 1.0)
const OVERLOOK_YAW:= 2.96
const OVERLOOK_PITCH:= 0.36
const OVERLOOK_DISTANCE:= 134.0

var target:= OVERLOOK_TARGET
var yaw:= OVERLOOK_YAW
var pitch:= OVERLOOK_PITCH
var distance:= OVERLOOK_DISTANCE
var heading_center:= OVERLOOK_YAW
var far_view:= true
var camera_target:= target
var camera_yaw:= yaw
var camera_pitch:= pitch
var camera_distance:= distance
var held:= false
var dragged:= false
var pressed_at:= Vector2.ZERO
var brush:= false
var brush_radius := 1.38
var brush_amount := -.34
var watch_sky:= false
var sky_lift:= 0.0
var instruction: Label
var vegetation: Planting
var explorer:= FreeCamera.new()
var online_match := false
var remote_arthur: RemoteArthur
var room_status: Label
var seabed := Seabed.new()
var underwater: Environment
var sea_surface_material: ShaderMaterial
var underwater_blend := 0.0
var water_filter: MeshInstance3D
var water_optics: ShaderMaterial
var water_reflection := WaterReflection.new()

func _ready() -> void :
	online_match = CoastOnline.slot != 0
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	get_viewport().scaling_3d_scale = 0.8
	ocean.connect_beach(beach)
	seabed.name = "FundoDoMar"
	add_child(seabed)
	seabed.setup(beach)
	day_cycle.register_water(seabed.sand)
	day_cycle.register_water(beach.sand_material)
	var reefs := Reefs.new()
	reefs.name = "Recifes"
	add_child(reefs)
	reefs.setup(beach, camera)
	underwater = $Mundo.environment.duplicate() as Environment
	underwater.fog_enabled = true
	build_ocean()
	add_child(water_reflection)
	build_water_optics()
	arthur = PLAYABLE_ARTHUR.instantiate()
	add_child(arthur)
	var landing_x := -9.0 if CoastOnline.slot == 2 else -11.0
	var landing := Vector2(landing_x, Beach.shore_offset(landing_x) + 7.0)
	arthur.setup(beach, landing)
	arthur.ocean = ocean
	weather.configure($Mundo.environment.sky.sky_material)
	build_ui()
	day_cycle.configure(sun, $Lua, $Mundo.environment, weather)
	arthur.moisture.configure(ocean, beach, weather, day_cycle)
	update_camera(1.0)
	build_coast()
	rain = RAIN_SCENE.instantiate()
	rain_streak = rain.draw_pass_1.duplicate() as QuadMesh
	rain.draw_pass_1 = rain_streak
	add_child(rain)
	rain_audio.stream = RAIN_AUDIO.duplicate()
	(rain_audio.stream as AudioStreamOggVorbis).loop = true
	rain_audio.volume_db = -55.0
	add_child(water_audio)
	rain_audio.bus = water_audio.ambience_bus
	add_child(rain_audio)
	var wreck_site := Vector2(-16.0, Beach.shore_offset(-16.0) + 4.6)
	wreck = Wreck.instantiate()
	add_child(wreck)
	wreck.position = Vector3(wreck_site.x, beach.surface(wreck_site) - .018, wreck_site.y)
	wreck.rotation.y = 1.04
	wreck.ground_luggage(beach.surface)
	arthur.attention.wreck = wreck
	lightning.struck.connect(arthur.attention.notice_strike)
	runoff.name = "Escoamento"
	add_child(runoff)
	runoff.setup(beach, weather, wreck_site)
	day_cycle.register_water(runoff.surface_material)
	lightning.name = "Raios"
	add_child(lightning)
	lightning.thunder.bus = water_audio.ambience_bus
	if online_match:
		start_online()
	else:
		developer = CoastDeveloper.new()
		open_station()
		developer.name = "Desenvolvedor"
		add_child(developer)
		developer.configure(self)


func start_online() -> void:
	far_view = false
	explorer.set_active(true, false, true)
	var group := HBoxContainer.new()
	hud.add_child(group)
	group.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	group.offset_right = -22
	group.offset_top = 20
	group.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var room_button := CoastControl.make("explore", "Copiar sala %s" % CoastOnline.room)
	room_button.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(CoastOnline.room)
		room_button.text = "Sala %s copiada" % CoastOnline.room
	)
	group.add_child(room_button)
	var exit_button := CoastControl.make("exit", "Sair")
	exit_button.pressed.connect(leave_online)
	group.add_child(exit_button)
	room_status = Label.new()
	hud.add_child(room_status)
	room_status.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	room_status.offset_right = -24
	room_status.offset_top = 77
	room_status.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	room_status.add_theme_constant_override("outline_size", 5)
	CoastOnline.pose_received.connect(receive_online_pose)
	CoastOnline.presence_changed.connect(update_online_presence)
	CoastOnline.failed.connect(func(message: String) -> void:
		update_online_presence(0)
		room_status.text = message
		room_button.disabled = true
	)
	update_online_presence(CoastOnline.count)


func update_online_presence(count: int) -> void:
	room_status.text = "2 jogadores conectados" if count > 1 else "Esperando outro jogador"
	if count < 2 and is_instance_valid(remote_arthur):
		remote_arthur.queue_free()
		remote_arthur = null


func receive_online_pose(packet: PackedByteArray) -> void:
	if not is_instance_valid(remote_arthur):
		remote_arthur = RemoteArthur.new()
		add_child(remote_arthur)
		remote_arthur.actor.moisture.configure(ocean, beach, weather, day_cycle)
	remote_arthur.receive(packet)


func leave_online() -> void:
	CoastOnline.leave()
	get_tree().change_scene_to_file("res://Abertura.tscn")


func _physics_process(delta: float) -> void:
	if online_match:
		CoastOnline.send_pose(delta, arthur, arthur.skeleton, arthur.gait.hips, arthur.model.rotation.y)


func instance(mesh: Mesh, mat: Material, p: Vector3, parent: Node) -> MeshInstance3D:
	var node:= MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	parent.add_child(node)
	node.position = p
	return node

func build_ocean() -> void :
	var surface:= water_strip(grid_axis(-162, 162, 2.0), grid_axis(-52, 32, 0.75), 
		preload("res://shaders/surface.gdshader"))
	surface.name = "Superficie"
	sea_surface_material = surface.material_override as ShaderMaterial
	surface.custom_aabb = AABB(Vector3(-1300.0, -4.0, -1300.0), Vector3(2600.0, 9.0, 2600.0))

	# Share the mesh with a near-water screen-reading pass. The main surface
	# keeps writing the offshore surface and the underside before transparencies.
	var lens := MeshInstance3D.new()
	lens.name = "RefracaoCosteira"
	lens.layers = WaterReflection.SKIP_REFLECTION
	lens.mesh = surface.mesh
	lens.custom_aabb = surface.custom_aabb
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lens_material := sea_surface_material.duplicate() as ShaderMaterial
	lens_material.shader = preload("res://shaders/lente_costeira.gdshader")
	lens_material.render_priority = -4
	lens_material.set_shader_parameter("seabed", beach.texture_map)
	lens_material.set_shader_parameter("offshore_bed", seabed.depth_texture)
	lens_material.set_shader_parameter("offshore_enabled", true)
	lens_material.set_shader_parameter("offshore_limit", Seabed.LIMIT)
	lens.material_override = lens_material
	ocean.add_child(lens)
	lens.position = surface.position
	day_cycle.register_water(lens_material)
	ocean.register(lens_material)
	water_reflection.materials.append(lens_material)


	var xs:= PackedFloat32Array()
	var zs:= PackedFloat32Array()
	for x in range(-142, 143, 2):
		xs.append(float(x))
	for row in 14:
		zs.append(-5.8 + float(row) * 0.56)
	var film:= water_strip(xs, zs, preload("res://shaders/lamina_costeira.gdshader"))
	film.name = "LaminaCosteira"
	film.custom_aabb = AABB(Vector3(-143.0, -5.0, -64.0), Vector3(286.0, 12.0, 92.0))

func water_strip(xs: PackedFloat32Array, zs: PackedFloat32Array, shader: Shader) -> MeshInstance3D:
	var width:= xs.size()
	var vertices:= PackedVector3Array()
	var indices:= PackedInt32Array()
	vertices.resize(width * zs.size())
	indices.resize((width - 1) * (zs.size() - 1) * 6)
	for z in zs.size():
		for x in width:
			vertices[z * width + x] = Vector3(xs[x], 0, zs[z])
	var index:= 0
	for z in zs.size() - 1:
		for x in width - 1:
			var i:= z * width + x
			indices[index] = i
			indices[index + 1] = i + 1
			indices[index + 2] = i + width
			indices[index + 3] = i + width
			indices[index + 4] = i + 1
			indices[index + 5] = i + width + 1
			index += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh:= ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var water_mat:= ShaderMaterial.new()
	water_mat.shader = shader
	day_cycle.register_water(water_mat)
	water_mat.set_shader_parameter("seabed", beach.texture_map)
	water_mat.set_shader_parameter("offshore_bed", seabed.depth_texture)
	water_mat.set_shader_parameter("offshore_enabled", true)
	water_mat.set_shader_parameter("offshore_limit", Seabed.LIMIT)
	ocean.register(water_mat)
	water_reflection.materials.append(water_mat)
	var surface:= instance(mesh, water_mat, Vector3(0, Ocean.LEVEL, 0), ocean)
	surface.layers = WaterReflection.SKIP_REFLECTION
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return surface

func grid_axis(first: float, last: float, step: float) -> PackedFloat32Array:
	var axis:= PackedFloat32Array()
	var outer:= step
	var marker:= first
	while marker > -Seabed.LIMIT:
		marker -= outer
		outer *= 1.35
		axis.append(maxf(marker, -Seabed.LIMIT))
	axis.reverse()
	for i in roundi((last - first) / step) + 1:
		axis.append(first + i * step)
	outer = step
	marker = last
	while marker < Seabed.LIMIT:
		marker += outer
		outer *= 1.35
		axis.append(minf(marker, Seabed.LIMIT))
	return axis

func build_coast() -> void :
	vegetation = Planting.new()
	vegetation.name = "VegetacaoCosteira"
	$Paisagem.add_child(vegetation)
	vegetation.setup(beach, camera)
	arthur.foliage.setup(vegetation.undergrowth, arthur)
	var obstacles := DryObstacles.new()
	obstacles.name = "ObstaculosCosteiros"
	$Paisagem.add_child(obstacles)
	obstacles.setup(beach, vegetation)
	for i in 2:
		var wood := Driftwood.new()
		wood.name = "MadeiraADeriva%d" % (i + 1)
		var x := -22.0 + i * 9.0
		var point := Vector2(x, Beach.shore_offset(x) - 21.0 - i * 8.0)
		wood.setup(ocean, beach, point, .78 + i * 1.4, 1.36 - i * .31)
		$Paisagem.add_child(wood)

func panel(color: Color, edge: Color) -> StyleBoxFlat:
	var box:= StyleBoxFlat.new()
	box.bg_color = color
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(9)
	box.content_margin_left = 17
	box.content_margin_right = 17
	box.content_margin_top = 9
	box.content_margin_bottom = 9
	return box

func add_control(row: HBoxContainer, icon: String, caption: String, callback: Callable) -> Button:
	var button := CoastControl.make(icon, caption)
	button.pressed.connect(callback)
	row.add_child(button)
	return button

func build_ui() -> void :
	var layer:= Control.new()
	hud = layer
	$Interface.add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nameplate:= PanelContainer.new()
	layer.add_child(nameplate)
	nameplate.position = Vector2(26, 24)
	nameplate.add_theme_stylebox_override("panel", panel(Color("#102730dc"), Color("#618285")))
	nameplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var heading:= VBoxContainer.new()
	nameplate.add_child(heading)
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title:= Label.new()
	title.text = "Lost Coast"
	title.add_theme_font_size_override("font_size", 30)
	heading.add_child(title)
	var subtitle:= Label.new()
	var weather_label := Label.new()
	var clock_parts := ["06:12", ""]
	var update_clock := func() -> void: subtitle.text = "%s  ·  %s" % clock_parts
	day_cycle.clock_changed.connect(func(time: String) -> void:
		clock_parts[0] = time
		update_clock.call()
	)
	day_cycle.season_changed.connect(func(name: String) -> void:
		clock_parts[1] = name
		update_clock.call()
	)
	subtitle.modulate = Color("#a4c9c1")
	heading.add_child(subtitle)
	weather_label.text = CoastWeather.NAMES[CoastWeather.Conditions.FAIR_SKY]
	weather_label.modulate = Color("#ede4c9")
	weather.conditions_changed.connect(func(caption: String) -> void: weather_label.text = caption)
	heading.add_child(weather_label)

	if online_match:
		add_child(explorer)
		explorer.configure(camera, beach, layer, Callable(), arthur)
		return

	var station_row:= HBoxContainer.new()
	layer.add_child(station_row)
	station_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	station_row.offset_top = 24
	station_row.offset_right = -26
	station_row.offset_left = -430
	station_row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	station_row.alignment = BoxContainer.ALIGNMENT_END
	view_controls["camera"] = add_control(station_row, "camera", "Câmera livre", start_free_camera)
	view_controls["fly"] = add_control(station_row, "up", "Voo livre", start_flying)
	var station:= add_control(station_row, "wreck", "Destroços", open_station)
	station.name = "VoltarEstacao"
	season_button = add_control(station_row, "sky", "Próxima estação", day_cycle.advance_season)
	season_button.hide()
	var footer:= VBoxContainer.new()
	layer.add_child(footer)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	footer.offset_left = -346
	footer.offset_right = 346
	footer.offset_top = -89
	footer.offset_bottom = -13
	var row:= HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 5)
	footer.add_child(row)
	view_controls["explore"] = add_control(row, "explore", "Explorar", start_exploring)
	view_controls["overlook"] = add_control(row, "overlook", "Mirante", select_view.bind(false))
	view_controls["shore"] = add_control(row, "shore", "Beira-mar", select_view.bind(true))
	view_controls["sky"] = add_control(row, "sky", "Céu", look_up)
	for button in view_controls.values():
		button.toggle_mode = true
	dig_button = add_control(row, "dig", "Escavar", toggle_brush)
	dig_button.toggle_mode = true
	add_control(row, "reset", "Restaurar", restore)
	instruction = Label.new()
	instruction.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instruction.add_theme_constant_override("outline_size", 6)
	instruction.add_theme_color_override("font_outline_color", Color("#123039"))
	instruction.text = "Arraste para olhar  ·  Toque na água para criar ondas"
	footer.add_child(instruction)
	add_child(explorer)
	explorer.configure(camera, beach, layer, tap_world, arthur)

func mark_view(active_view: String) -> void:
	for view: String in view_controls:
		view_controls[view].set_pressed_no_signal(view == active_view)
	season_button.visible = active_view == "sky"

func open_station() -> void:
	if is_instance_valid(station):
		return
	explorer.set_active(false)
	held = false
	hud.hide()
	station = Lobby.instantiate()
	station.transform = Transform3D(wreck.basis.orthonormalized(), wreck.position)
	station.salvage = wreck.salvage
	station.embarked.connect(resume_exploration)
	add_child(station)
	station.set_input_suspended(developer.is_open())

func resume_exploration(view: Transform3D, _data: Dictionary) -> void:
	var old_station := station
	station = null
	old_station.queue_free()
	if developer.is_open():
		developer.set_open(false)
	camera.global_transform = view
	camera.make_current()
	hud.show()
	far_view = false
	explorer.set_active(true, false, true)
	mark_view("explore")
	refresh_instruction()

func start_exploring() -> void :
	mark_view("explore")
	if not explorer.grounded:
		explorer.set_active(true, far_view, true)
	refresh_instruction()


func start_flying() -> void:
	if explorer.active and not explorer.grounded and explorer.free_mode == FreeCamera.FreeMode.FLIGHT:
		start_exploring()
		return
	mark_view("fly")
	explorer.set_active(true, far_view, false, FreeCamera.FreeMode.FLIGHT)
	refresh_instruction()


func start_free_camera() -> void:
	if explorer.active and not explorer.grounded and explorer.free_mode == FreeCamera.FreeMode.DETACHED:
		start_exploring()
		return
	mark_view("camera")
	explorer.set_active(true, false, false, FreeCamera.FreeMode.DETACHED)
	refresh_instruction()

func restore() -> void :
	beach.reset()
	ocean.clear_ripples()

func toggle_brush() -> void :
	brush = not brush
	refresh_instruction()

func set_terrain_tool(index: int) -> void:
	brush = index != 0
	if index > 0:
		brush_amount = absf(brush_amount) * (-1.0 if index == 1 else 1.0)
		dig_button.text = "Escavar" if index == 1 else "Aterrar"
	dig_button.set_pressed_no_signal(brush)
	refresh_instruction()

func refresh_instruction() -> void :
	if explorer.active and not explorer.grounded:
		if explorer.free_mode == FreeCamera.FreeMode.FLIGHT:
			instruction.text = "Explorar para pousar aqui  ·  Arraste para olhar"
			return
		if explorer.free_mode == FreeCamera.FreeMode.DETACHED:
			instruction.text = "Explorar para voltar ao Arthur  ·  Arraste para olhar"
			return
	if explorer.active and not brush:
		instruction.text = ("Joystick para andar  ·  Arraste para olhar" if explorer.grounded
			else "Joystick para mover  ·  Arraste para olhar")
		return
	var action := "cavar" if brush_amount < 0.0 else "aterrar"
	instruction.text = ("Toque na areia para %s ou na água para criar ondas" % action
		if brush else "Arraste para olhar  ·  Toque na água para criar ondas")

func set_developer_input(suspended: bool) -> void:
	held = false
	explorer.set_input_suspended(suspended)
	if is_instance_valid(station):
		station.set_input_suspended(suspended)

func developer_profile() -> Dictionary:
	return station.profile.duplicate() if is_instance_valid(station) else LobbyProfile.read()

func set_developer_item(key: String, index: int) -> bool:
	var data := developer_profile()
	data[key] = index
	if is_instance_valid(station):
		station.profile = data
		return station.save_profile()
	return LobbyProfile.write(data) == OK

func refresh_wreck_anchor(object: Node3D) -> void:
	if object == wreck and is_instance_valid(station):
		station.transform = Transform3D(wreck.basis.orthonormalized(), wreck.position)

func developer_ground_target() -> Vector2:
	var view := get_viewport().get_camera_3d()
	var forward := -view.global_basis.z
	if forward.y < -.05:
		for step in range(1, 100):
			var probe := view.global_position + forward * (step * .4)
			var point := Vector2(probe.x, probe.z)
			if beach.contains(point) and beach.surface(point) > 1.85 and probe.y <= beach.surface(point):
				return point
	return Vector2(-11., Beach.shore_offset(-11.) + 6.5)

func developer_teleport(index: int) -> void:
	var wreck_point := Vector2(wreck.position.x, wreck.position.z)
	var starts := [wreck_point + Vector2(3.7, 5.2), Vector2(-5., Beach.shore_offset(-5.) - 3.),
		Vector2(-11., Beach.shore_offset(-11.) + 11.2), Vector2(-32., 43.)]
	var subjects := [wreck_point, Vector2(-5., Beach.shore_offset(-5.) - 13.),
		Vector2(-11., Beach.shore_offset(-11.) + 6.5), Vector2(-7., -9.)]
	var start: Vector2 = starts[index]
	var subject: Vector2 = subjects[index]
	var height := 12.0 if index == 3 else 1.7
	var from := Vector3(start.x, maxf(beach.surface(start), 2.2) + height, start.y)
	var to := Vector3(subject.x, maxf(beach.surface(subject), 1.72) + .06, subject.y)
	var view := Transform3D(Basis.looking_at((to - from).normalized()), from)
	if is_instance_valid(station):
		resume_exploration(view, station.profile)
	camera.global_transform = view
	explorer.set_active(true)
	mark_view("fly")
	refresh_instruction()

func select_view(shore: bool) -> void :
	mark_view("shore" if shore else "overlook")
	explorer.set_active(false)
	refresh_instruction()
	watch_sky = false
	far_view = not shore
	target = Vector3(-3.0, 2.0, -7.4) if shore else OVERLOOK_TARGET
	heading_center = 0.49 if shore else OVERLOOK_YAW
	yaw = heading_center
	pitch = 0.13 if shore else OVERLOOK_PITCH
	distance = 16.0 if shore else OVERLOOK_DISTANCE

func look_up() -> void :
	mark_view("sky")
	explorer.set_active(false)
	refresh_instruction()
	watch_sky = true
	target = Vector3(-4.0, 2.0, -5.0)
	yaw = 0.49
	pitch = 0.08
	distance = 14.0

func update_camera(weight: float) -> void :
	camera_target = camera_target.lerp(target, weight)
	camera_yaw = lerp_angle(camera_yaw, yaw, weight)
	camera_pitch = lerpf(camera_pitch, pitch, weight)
	camera_distance = lerpf(camera_distance, distance, weight)
	var orbit:= Vector3(sin(camera_yaw) * cos(camera_pitch), sin(camera_pitch), cos(camera_yaw) * cos(camera_pitch))
	camera.position = camera_target + orbit * camera_distance
	var ground:= beach.surface(Vector2(camera.position.x, camera.position.z))
	camera.position.y = maxf(camera.position.y, ground + 1.25)
	sky_lift = lerpf(sky_lift, (0.58 + maxf(0.0, 0.18 - camera_pitch)) * camera_distance if watch_sky else 0.0, weight)
	camera.look_at(camera_target + Vector3.UP * sky_lift)

func _process(dt: float) -> void :
	refresh_weather_effects(dt)
	if not explorer.active and not is_instance_valid(station) and (developer == null or not developer.is_open()):
		update_camera(1.0 - exp( - dt * 8.0))
	var active_camera := get_viewport().get_camera_3d()
	water_reflection.follow(active_camera if active_camera == camera else null, dt)

func build_water_optics() -> void:
	water_optics = ShaderMaterial.new()
	water_optics.shader = preload("res://shaders/optica_submersa.gdshader")
	day_cycle.register_water(water_optics)
	water_optics.render_priority = 100
	var screen := QuadMesh.new()
	screen.size = Vector2(2., 2.)
	water_filter = instance(screen, water_optics, Vector3(0., 0., -1.), camera)
	water_filter.name = "OpticaSubmersa"
	water_filter.layers = WaterReflection.SKIP_REFLECTION
	water_filter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water_filter.hide()


func update_underwater(delta: float, view: Camera3D) -> void:
	if view != camera:
		camera.environment = null
		water_filter.hide()
		underwater_blend = 0.0
		return
	var position := view.global_position
	var point := Vector2(position.x, position.z)
	var surface := ocean.surface(point)
	var depth := maxf(0.0, surface - position.y)
	var water := surface > beach.surface(point) + .07
	var dive_view := arthur.swimmer.dive.active or explorer.dive_camera_settling
	var immersion := smoothstep(.015, .38, depth) if water else 0.0
	var adaptation := 13.5
	if dive_view:
		adaptation = 8.0 if immersion > underwater_blend else 6.5
	underwater_blend = lerpf(underwater_blend, immersion, 1.0 - exp(-adaptation * delta))
	if underwater_blend < (.004 if dive_view else .012) and immersion == 0.:
		view.environment = null
		water_filter.hide()
		underwater_blend = 0.0
		return
	var air: Environment = $Mundo.environment
	var bed := beach.surface(point)
	var column := maxf(0.0, surface - bed)
	var deep := smoothstep(3.0, 102.0, depth)
	var coast_sediment := .41 * (1.0 - smoothstep(6.0, 38.0, column))
	var bottom_sediment := .21 * (1.0 - smoothstep(.7, 6.0, position.y - bed))
	var sediment := clampf(.13 + coast_sediment + bottom_sediment + weather.precipitation * .24, 0.0, .92)
	var water_color := Color("#247698").lerp(Color("#558a78"), smoothstep(.18, .65, sediment))
	water_color = water_color.lerp(Color("#14354f"), deep)
	var sunlit := lerpf(.38, 1.0, smoothstep(-.06, .32, day_cycle.solar_direction.y))
	sunlit *= lerpf(1.0, .68, weather.precipitation)
	var available := sunlit * lerpf(1.0, .46, deep)
	underwater.fog_light_color = air.fog_light_color.lerp(water_color, underwater_blend)
	underwater.fog_density = lerpf(air.fog_density, 0.0, underwater_blend)
	underwater.fog_sky_affect = lerpf(air.fog_sky_affect, 0.0, underwater_blend)
	underwater.ambient_light_color = air.ambient_light_color.lerp(Color("#8bbec4"), underwater_blend)
	underwater.ambient_light_energy = lerpf(air.ambient_light_energy, lerpf(.49, .24, deep) * sunlit, underwater_blend)
	sea_surface_material.set_shader_parameter("water_fog_color", underwater.fog_light_color)
	sea_surface_material.set_shader_parameter("water_fog_density", underwater.fog_density)
	water_optics.set_shader_parameter("immersion", underwater_blend)
	water_optics.set_shader_parameter("camera_depth", depth)
	water_optics.set_shader_parameter("water_color", water_color)
	water_optics.set_shader_parameter("suspended_sediment", sediment)
	water_optics.set_shader_parameter("available_light", available)
	water_filter.show()
	view.environment = underwater


func refresh_weather_effects(delta: float) -> void:
	arthur.attention.climate(weather.precipitation, Vector3(weather.wind_direction.x,0.,weather.wind_direction.y)*weather.wind_strength, maxf(0.,day_cycle.solar_direction.y), -sin(day_cycle.longitude), weather.dampness)
	ocean.weather_swell = .96 + .26 * smoothstep(.32, .92, weather.wind_strength) + .08 * weather.precipitation
	beach.sand_material.set_shader_parameter("rain_dampness", weather.dampness)
	vegetation.wind_multiplier = lerpf(.60, 1.75, weather.wind_strength)
	vegetation.wind_direction = weather.wind_direction
	var active_camera := get_viewport().get_camera_3d()
	update_underwater(delta, active_camera)
	water_audio.update(delta, underwater_blend, arthur.breath, explorer.grounded)
	var in_storm := weather.target == CoastWeather.Conditions.STORM and weather.precipitation > .87
	var prior_flash := lightning.flash.light_energy
	lightning.update_storm(delta, in_storm, active_camera)
	if prior_flash > 0.0 or lightning.flash.light_energy > 0.0:
		day_cycle.set_lightning_flash(lightning.flash.light_energy)
	rain.emitting = weather.precipitation > .025 and underwater_blend < .12
	rain_audio.volume_db = linear_to_db(maxf(.001, pow(weather.precipitation, 1.45) * .57)) - 6.0
	var rain_audible := weather.precipitation > .025
	if rain_audible and not rain_audio.playing:
		rain_audio.play()
	elif not rain_audible and rain_audio.playing:
		rain_audio.stop()
	if not rain.emitting:
		return
	if active_camera:
		rain.global_position = active_camera.global_position + Vector3.UP * 6.1
	rain.amount_ratio = weather.precipitation
	if absf(weather.precipitation - streak_intensity) >= .055:
		streak_intensity = weather.precipitation
		rain_streak.size = Vector2(lerpf(.005, .018, streak_intensity), lerpf(.14, .51, streak_intensity))
	var fall := rain.process_material as ParticleProcessMaterial
	var tendency := weather.wind_direction * weather.wind_strength * .68
	fall.direction = Vector3(tendency.x,-1,tendency.y).normalized()

func _unhandled_input(event: InputEvent) -> void :
	if explorer.active or is_instance_valid(station) or (developer != null and developer.is_open()):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			held = true
			dragged = false
			pressed_at = event.position
		elif held:
			held = false
			if not dragged:
				tap_world(event.position)
	elif event is InputEventMouseMotion and held:
		if pressed_at.distance_to(event.position) > 6.0 or dragged:
			dragged = true
			var next_yaw: float = yaw - event.relative.x * 0.006
			yaw = wrapf(next_yaw, - PI, PI) if watch_sky else clampf(next_yaw, heading_center - 1.13, heading_center + 1.13)
			pitch = clampf(pitch + event.relative.y * 0.005, - 0.25 if watch_sky else 0.065, 0.68)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(8.0, distance - 2.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(168.0 if far_view and not watch_sky else 36.0, distance + 2.0)

func _notification(what: int) -> void :
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		held = false

func tap_world(screen: Vector2) -> void :
	var ray:= camera.project_ray_normal(screen)
	var origin:= camera.project_ray_origin(screen)
	if ray.y >= - 0.018:
		return
	var max_travel:= minf(235.0, (origin.y + 1.5) / - ray.y)
	var steps:= ceili(max_travel / 0.48)
	for step in steps + 1:
		var p:= origin + ray * max_travel * step / steps
		var sample:= Vector2(p.x, p.z)
		var ground:= beach.surface(sample)
		var water_level:= ocean.surface(sample)
		if p.y <= maxf(ground, water_level):
			if ground < water_level:
				ocean.disturb(sample, - 0.15, 1.4)
			elif brush:
				beach.sculpt(sample, brush_amount, brush_radius)
			return
