extends Control

const S := preload("res://camp/scripts/LobbyStates.gd")
const Profile := preload("res://camp/scripts/LobbyProfile.gd")
const CoastControl := preload("res://scripts/CoastControl.gd")
const WORDMARK := preload("res://assets/abertura/BarlowCondensed-ExtraBold.res")
const PAPER := CoastControl.PAPER
const ITEM_ICONS := {
	"head": ["head", "hat", "hood"],
	"pack": ["no_pack", "gear"],
	"tool": ["lantern", "axe"],
}

signal navigation_requested(mode: int)
signal item_requested(key: String)
signal breathing_requested(enabled: bool)
signal exit_requested

var home := Control.new()
var cabinet := VBoxContainer.new()
var stage := VBoxContainer.new()
var error_label := Label.new()
var salvage_button: Button
var quit_dialog := CenterContainer.new()
var quit_cancel: Button
var quit_opener: Button
var motion_check := CheckButton.new()
var values: Dictionary[String, Button] = {}
var data: Dictionary = {}
var mode := -1

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	add_fade(self)
	add_child(home)
	home.mouse_filter = MOUSE_FILTER_IGNORE
	home.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	var brand := caption("LOST COAST", 36, true)
	home.add_child(brand)
	brand.position = Vector2(42, 23)

	var go := button("land", "Entrar na enseada", choose.bind(S.Mode.LOADING), true)
	put_corner(home, go, PRESET_BOTTOM_LEFT, Vector2(42,-88), Vector2(224,54))
	var settings := button("settings", "Configurações", choose.bind(S.Mode.SETTINGS))
	put_corner(home, settings, PRESET_BOTTOM_RIGHT, Vector2(-216,-88), Vector2(174,54))

	salvage_button = button("salvage", "Conferir salvados", choose.bind(S.Mode.INVENTORY_LOADOUT))
	home.add_child(salvage_button)
	salvage_button.add_theme_font_size_override("font_size", 15)
	salvage_button.custom_minimum_size = Vector2(172, 50)
	salvage_button.size = salvage_button.custom_minimum_size

	add_child(stage)
	stage.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT)
	stage.offset_left = -375
	stage.offset_right = -42
	stage.grow_vertical = GROW_DIRECTION_BOTH
	stage.add_child(cabinet)
	cabinet.add_theme_constant_override("separation", 12)

	build_quit_dialog()
	motion_check.text = "Movimento suave da câmera"
	CoastControl.apply_switch(motion_check, "camera")
	motion_check.custom_minimum_size.y = 52
	motion_check.toggled.connect(func(on: bool) -> void: breathing_requested.emit(on))
	error_label.modulate = Color("#ffd3a2")
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	home.add_child(error_label)
	error_label.position = Vector2(42,74)
	error_label.size = Vector2(380, 55)

func build_quit_dialog() -> void:
	add_child(quit_dialog)
	quit_dialog.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	quit_dialog.mouse_filter = MOUSE_FILTER_STOP
	quit_dialog.draw.connect(func() -> void:
		quit_dialog.draw_rect(Rect2(Vector2.ZERO, quit_dialog.size), Color("#08130eb8")))
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 352
	var frame := CoastControl.border(Color("#13251f"), CoastControl.LINE, 1)
	frame.content_margin_left = 18
	frame.content_margin_right = 18
	frame.content_margin_top = 14
	frame.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", frame)
	quit_dialog.add_child(card)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",15)
	card.add_child(layout)
	var header := HBoxContainer.new()
	layout.add_child(header)
	var question := caption("Sair de Lost Coast?", 29, true)
	question.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(question)
	var close := button("close", "", close_quit_dialog)
	close.custom_minimum_size.x = 49
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.accessibility_name = "Fechar confirmação"
	header.add_child(close)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",10)
	layout.add_child(actions)
	quit_cancel = button("back", "Voltar", close_quit_dialog)
	var confirm := button("exit", "Sair", func() -> void: exit_requested.emit(), true)
	for action in [quit_cancel, confirm]:
		action.size_flags_horizontal = SIZE_EXPAND_FILL
		actions.add_child(action)
	var focus_order := [close, quit_cancel, confirm]
	for index in focus_order.size():
		var control: Button = focus_order[index]
		var next: NodePath = control.get_path_to(focus_order[(index + 1) % focus_order.size()])
		var previous: NodePath = control.get_path_to(focus_order[index - 1])
		control.focus_next = next
		control.focus_previous = previous
		control.set_focus_neighbor(SIDE_RIGHT, next)
		control.set_focus_neighbor(SIDE_LEFT, previous)
		control.set_focus_neighbor(SIDE_BOTTOM, next)
		control.set_focus_neighbor(SIDE_TOP, previous)
	quit_dialog.hide()

func open_quit_dialog() -> void:
	quit_dialog.show()
	quit_cancel.grab_focus()

func close_quit_dialog() -> void:
	quit_dialog.hide()
	if is_instance_valid(quit_opener):
		quit_opener.grab_focus()

func add_fade(parent: Control) -> void:
	var fade := TextureRect.new()
	var ramp := GradientTexture2D.new()
	ramp.fill_from = Vector2(0,.64)
	ramp.fill_to = Vector2.DOWN
	ramp.gradient = Gradient.new()
	ramp.gradient.colors = PackedColorArray([Color.TRANSPARENT, Color("#08141194")])
	ramp.width = 2
	ramp.height = 192
	fade.texture = ramp
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(fade)
	fade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func put_corner(parent: Control, node: Control, preset: int, inset: Vector2, dims: Vector2) -> void:
	parent.add_child(node)
	node.set_anchors_and_offsets_preset(preset)
	node.offset_left = inset.x
	node.offset_top = inset.y
	node.offset_right = inset.x + dims.x
	node.offset_bottom = inset.y + dims.y

func choose(next: int) -> void:
	navigation_requested.emit(next)

func caption(message: String, pixels: int, display := false) -> Label:
	var label := Label.new()
	label.text = message
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",PAPER)
	label.add_theme_color_override("font_shadow_color", Color("#15231ee0"))
	label.add_theme_constant_override("shadow_offset_y",2)
	if display:
		label.add_theme_font_override("font",WORDMARK)
	return label

func button(mark: String, message: String, trigger: Callable, primary := false) -> Button:
	var b := CoastControl.make(mark, message, primary, 18)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 52
	b.pressed.connect(trigger)
	return b

func place_salvage(point: Vector2, in_front: bool) -> void:
	salvage_button.visible = in_front and Rect2(Vector2(16,30),size - Vector2(32,120)).has_point(point)
	salvage_button.position = Vector2(clampf(point.x - 23.0, 14.0, maxf(14.0,size.x - salvage_button.size.x - 14.0)), point.y - 49.0)

func show_state(next: int) -> void:
	mode = next
	for child in cabinet.get_children():
		cabinet.remove_child(child)
		if child != motion_check:
			child.queue_free()
	values.clear()
	home.visible = mode == S.Mode.MAIN_MENU
	stage.visible = not home.visible and mode != S.Mode.LOADING
	if not stage.visible:
		return
	cabinet.add_child(button("back", "Voltar à praia", choose.bind(S.Mode.MAIN_MENU)))
	match mode:
		S.Mode.CHARACTER_CUSTOMIZATION:
			cabinet.add_child(caption("Vestuário", 40, true))
			add_item("head", "Cabeça")
			cabinet.add_child(button("gear", "Ver equipamento", choose.bind(S.Mode.INVENTORY_LOADOUT)))
		S.Mode.INVENTORY_LOADOUT:
			cabinet.add_child(caption("Itens resgatados", 40, true))
			add_item("pack","Costas")
			add_item("tool","Na mão")
			cabinet.add_child(button("clothes", "Ver vestuário", choose.bind(S.Mode.CHARACTER_CUSTOMIZATION)))
		S.Mode.SETTINGS:
			cabinet.add_child(caption("Configurações", 40, true))
			cabinet.add_child(motion_check)
			quit_opener = button("exit", "Sair do jogo", open_quit_dialog)
			cabinet.add_child(quit_opener)
	show_profile(data)
	stage.modulate.a = 0.0
	create_tween().tween_property(stage,"modulate:a",1.0,.20)

func add_item(key: String, label: String) -> void:
	var b := button(ITEM_ICONS[key][0], "", func() -> void: item_requested.emit(key))
	b.set_meta("caption",label)
	values[key] = b
	cabinet.add_child(b)

func show_profile(profile: Dictionary) -> void:
	data = profile
	if data.is_empty():
		return
	for key: String in values:
		var selected: int = data[key]
		var selection: String = Profile.OPTIONS[key][selected]
		values[key].text = "%s · %s" % [values[key].get_meta("caption"), selection]
		values[key].icon = CoastControl.texture(ITEM_ICONS[key][selected])
		values[key].tooltip_text = "Toque para trocar"
	motion_check.set_pressed_no_signal(data.breathing)

func report_error(message: String) -> void:
	error_label.text = message
	error_label.visible = not message.is_empty()

func _exit_tree() -> void:
	if is_instance_valid(motion_check) and motion_check.get_parent() == null:
		motion_check.free()
