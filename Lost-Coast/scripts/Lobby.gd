extends Control

const COAST:= preload("res://Enseada.tscn")
const DESTINATION:= "res://Enseada.tscn"
const LoadingScreen:= preload("res://Carregamento.tscn")
const PIER:= preload("res://scripts/CaisDaEstacao.gd")
const TITLE_FONT:= preload("res://assets/abertura/BarlowCondensed-ExtraBold.res")
const INK:= Color("#0e2125")
const PAPER:= Color("#f8eee0")
const SALT:= Color("#b8cfca")
const COPPER:= Color("#edab71")

var ready_toggle: Button
var embark: Button
var seat_status: Label
var seats: HBoxContainer
var coast: PIER.Coast
var pier: PIER
var route_end: Label
var departing:= false
var ready_blend:= 0.0
var clock:= 0.0


func _ready() -> void :
	coast = COAST.instantiate()
	add_child(coast)
	coast.get_node("Interface").hide()
	coast.set_process(false)
	coast.set_process_unhandled_input(false)
	coast.weather_origin = Vector3(0.19, 0.48, 0.61)
	coast.get_node("Mundo").environment.sky.sky_material.set_shader_parameter("weather_origin", coast.weather_origin)

	pier = PIER.new()
	coast.add_child(pier)
	pier.assemble(coast)
	frame_cais()
	coast.vegetation.refresh_lod(true)

	var screen:= CanvasLayer.new()
	add_child(screen)
	var layout:= Control.new()
	screen.add_child(layout)
	layout.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	layout.mouse_filter = MOUSE_FILTER_IGNORE
	add_shade(layout)
	add_board(layout)


func _process(delta: float) -> void :
	clock += delta
	var target:= 1.0 if ready_toggle.button_pressed else 0.0
	ready_blend = move_toward(ready_blend, target, delta * 0.65)
	frame_cais()


func frame_cais() -> void :
	var camera:= coast.camera
	var drift:= sin(clock * 0.33) * 0.2
	var framing:= smoothstep(0.0, 1.0, ready_blend)
	camera.position = pier.berth + Vector3(-9.6 + framing * 0.86, 2.85, 4.5 + drift)
	camera.look_at(pier.berth + Vector3(0, 0.38, -2.8 + framing * 0.32))
	camera.fov = lerpf(50.0, 48.0, framing)


func add_shade(parent: Control) -> void :
	var fade:= Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.27, 0.49, 0.68, 1.0])
	fade.colors = PackedColorArray([
		Color("#09191efa"), Color("#0e2325ed"), Color("#16303493"), Color("#18333718"), Color("#18333700")
	])
	var mask:= GradientTexture2D.new()
	mask.width = 512
	mask.height = 1
	mask.gradient = fade
	var view:= TextureRect.new()
	parent.add_child(view)
	view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	view.texture = mask
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.mouse_filter = MOUSE_FILTER_IGNORE


func add_board(parent: Control) -> void :
	var board:= VBoxContainer.new()
	parent.add_child(board)
	board.anchor_top = 0.5
	board.anchor_bottom = 0.5
	board.grow_vertical = GROW_DIRECTION_BOTH
	board.offset_left = 48.0
	board.offset_right = 414.0
	board.add_theme_constant_override("separation", 16)
	board.mouse_filter = MOUSE_FILTER_IGNORE

	var logo:= label("L O S T   C O A S T", 16, COPPER)
	logo.add_theme_font_override("font", TITLE_FONT)
	board.add_child(logo)

	var title:= label("Casco aberto", 66, PAPER)
	title.add_theme_font_override("font", TITLE_FONT)
	board.add_child(title)
	var route:= HBoxContainer.new()
	route.add_theme_constant_override("separation", 12)
	board.add_child(route)
	route.add_child(label("Cais", 16, SALT))
	var trace:= ColorRect.new()
	trace.color = Color("#789a92")
	trace.custom_minimum_size = Vector2(42, 1)
	trace.size_flags_vertical = SIZE_SHRINK_CENTER
	trace.mouse_filter = MOUSE_FILTER_IGNORE
	route.add_child(trace)
	route_end = label("Enseada", 16, PAPER)
	route.add_child(route_end)

	var ticket:= PanelContainer.new()
	ticket.add_theme_stylebox_override("panel", skin(Color("#11292beb"), Color("#74958d"), 152, 5))
	board.add_child(ticket)

	var roster:= VBoxContainer.new()
	roster.add_theme_constant_override("separation", 11)
	ticket.add_child(roster)
	var summary:= HBoxContainer.new()
	roster.add_child(summary)
	var group:= label("Tripulação", 17, PAPER)
	group.size_flags_horizontal = SIZE_EXPAND_FILL
	summary.add_child(group)
	summary.add_child(label("Partida local", 14, SALT))

	seats = HBoxContainer.new()
	seats.add_theme_constant_override("separation", 6)
	roster.add_child(seats)
	for index in 4:
		var seat:= PanelContainer.new()
		seat.size_flags_horizontal = SIZE_EXPAND_FILL
		seat.add_theme_stylebox_override("panel", seat_skin(index == 0, false))
		seats.add_child(seat)
		var occupant:= label("Você" if index == 0 else "Vaga", 14, PAPER if index == 0 else SALT)
		occupant.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		seat.add_child(occupant)

	seat_status = label("Em preparação", 14, SALT)
	roster.add_child(seat_status)

	var actions:= HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	board.add_child(actions)
	ready_toggle = button("Estou pronto", false)
	ready_toggle.toggle_mode = true
	ready_toggle.toggled.connect(set_readiness)
	actions.add_child(ready_toggle)
	embark = button("Embarcar  →", true)
	embark.disabled = true
	embark.pressed.connect(launch)
	actions.add_child(embark)


func set_readiness(value: bool) -> void :
	seat_status.text = "Pronto para embarcar" if value else "Em preparação"
	seat_status.add_theme_color_override("font_color", COPPER if value else SALT)
	ready_toggle.text = "Pronto ✓" if value else "Estou pronto"
	embark.disabled = not value
	route_end.add_theme_color_override("font_color", COPPER if value else PAPER)
	seats.get_child(0).add_theme_stylebox_override("panel", seat_skin(true, value))


func launch() -> void :
	if departing or not ready_toggle.button_pressed:
		return
	departing = true
	embark.disabled = true
	ready_toggle.disabled = true
	seat_status.text = "Embarcando"
	var loader:= LoadingScreen.instantiate()
	add_child(loader)
	loader.failed.connect( func() -> void :
		departing = false
		ready_toggle.disabled = false
		set_readiness(true)
		loader.queue_free()
	)
	loader.open_scene(DESTINATION, "Enseada", "Abrindo a rota")


func seat_skin(occupied: bool, confirmed: bool) -> StyleBoxFlat:
	var base:= Color("#694b35") if confirmed else (Color("#345451") if occupied else INK)
	return skin(base, COPPER if occupied else Color("#4f6965"), 42, 3)


func label(content: String, size: int, color: Color) -> Label:
	var node:= Label.new()
	node.text = content
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", color)
	node.mouse_filter = MOUSE_FILTER_IGNORE
	return node


func button(content: String, primary: bool) -> Button:
	var node:= Button.new()
	node.text = content
	node.size_flags_horizontal = SIZE_EXPAND_FILL
	node.custom_minimum_size.y = 52
	node.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	node.add_theme_font_size_override("font_size", 17)
	var base:= COPPER if primary else Color("#213b3d")
	var ink:= INK if primary else PAPER
	node.add_theme_stylebox_override("normal", skin(base, COPPER, 52, 5))
	node.add_theme_stylebox_override("hover", skin(base.lightened(0.12), PAPER, 52, 5))
	node.add_theme_stylebox_override("pressed", skin(base.darkened(0.12), COPPER, 52, 5))
	node.add_theme_stylebox_override("disabled", skin(Color("#263733"), Color("#6e8279"), 52, 5))
	var focus:= skin(Color.TRANSPARENT, Color("#f8d8b2"), 52, 5)
	focus.set_border_width_all(2)
	node.add_theme_stylebox_override("focus", focus)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		node.add_theme_color_override(state, ink)
	node.add_theme_color_override("font_disabled_color", Color("#b8c4b9"))
	return node


func skin(base: Color, edge: Color, height: float, radius: int) -> StyleBoxFlat:
	var box:= StyleBoxFlat.new()
	box.bg_color = base
	box.border_color = edge
	box.set_corner_radius_all(radius)
	box.set_border_width_all(1)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = minf(height * 0.14, 15.0)
	box.content_margin_bottom = box.content_margin_top
	return box
