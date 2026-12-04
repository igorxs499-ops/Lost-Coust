extends Control

const CODE_CHARACTERS := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
const Style := preload("res://scripts/CoastControl.gd")

var code := LineEdit.new()
var scroll := ScrollContainer.new()
var status := Label.new()
var create_button: Button
var join_button: Button
var back_button: Button
var type_button: Button
var paste_button: Button
var keypad_button: Button
var keypad := VBoxContainer.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color("#061312df")
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.size_flags_horizontal = SIZE_EXPAND_FILL
	center.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.add_child(center)
	var panel := PanelContainer.new()
	var frame := Style.border(Color("#102722"), Color("#91b2a3"), 2)
	frame.content_margin_left = 20.0
	frame.content_margin_right = 20.0
	frame.content_margin_top = 14.0
	frame.content_margin_bottom = 14.0
	panel.add_theme_stylebox_override("panel", frame)
	center.add_child(panel)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 7)
	panel.add_child(fields)

	var title := Label.new()
	title.text = "Jogar online"
	title.add_theme_font_size_override("font_size", 25)
	fields.add_child(title)
	var code_label := Label.new()
	code_label.text = "Código da sala"
	code_label.modulate = Color("#bed3c9")
	fields.add_child(code_label)
	code.placeholder_text = "6 caracteres para entrar"
	code.accessibility_name = code_label.text
	code.custom_minimum_size.y = 40
	code.max_length = 6
	code.virtual_keyboard_enabled = true
	code.virtual_keyboard_show_on_focus = false
	fields.add_child(code)
	code.focus_entered.connect(_request_keyboard.call_deferred)
	code.text_changed.connect(func(_text: String) -> void: _set_busy(false))
	code.text_submitted.connect(func(_text: String) -> void:
		if not join_button.disabled:
			_connect(false)
	)

	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 20
	status.modulate = Color("#ddc79b")
	fields.add_child(status)
	var input_actions := HBoxContainer.new()
	input_actions.add_theme_constant_override("separation", 6)
	fields.add_child(input_actions)
	type_button = Style.make("continue", "Digitar código")
	type_button.pressed.connect(_edit_code)
	input_actions.add_child(type_button)
	paste_button = Style.make("salvage", "Colar")
	paste_button.pressed.connect(_paste_code)
	input_actions.add_child(paste_button)
	keypad_button = Style.make("settings", "Teclado do jogo")
	keypad_button.pressed.connect(_toggle_keypad)
	input_actions.add_child(keypad_button)
	fields.add_child(keypad)
	_build_keypad()

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	fields.add_child(actions)
	create_button = Style.make("explore", "Criar sala", true)
	join_button = Style.make("continue", "Entrar")
	back_button = Style.make("back", "Voltar")
	for button in [create_button, join_button, back_button]:
		actions.add_child(button)
	create_button.pressed.connect(_connect.bind(true))
	join_button.pressed.connect(_connect.bind(false))
	back_button.pressed.connect(_close)
	CoastOnline.failed.connect(show_error)
	set_process(DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD))
	_set_busy(false)
	hide()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not code.editable:
		return
	if event is InputEventScreenTouch and event.pressed and code.get_global_rect().has_point(event.position):
		if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			get_viewport().set_input_as_handled()
			_edit_code.call_deferred()


func _edit_code() -> void:
	if not is_visible_in_tree() or not code.editable:
		return
	keypad.hide()
	var focused := code.has_focus()
	code.grab_focus()
	code.caret_column = code.text.length()
	code.edit()
	if focused:
		_request_keyboard.call_deferred()


func _request_keyboard() -> void:
	if is_visible_in_tree() and code.has_focus() and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_show(code.text, code.get_global_rect(),
				DisplayServer.KEYBOARD_TYPE_DEFAULT, code.max_length, code.caret_column)


func _build_keypad() -> void:
	var keys := GridContainer.new()
	keys.columns = 8
	keypad.add_child(keys)
	for index in CODE_CHARACTERS.length():
		var character := CODE_CHARACTERS[index]
		var key := Button.new()
		key.text = character
		key.custom_minimum_size = Vector2(38, 36)
		key.pressed.connect(_append_code.bind(character))
		keys.add_child(key)
	var erase := Style.make("back", "Apagar")
	erase.pressed.connect(func() -> void:
		if not code.text.is_empty():
			_set_code(code.text.left(code.text.length() - 1))
	)
	keypad.add_child(erase)
	keypad.hide()


func _toggle_keypad() -> void:
	code.release_focus()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()
	keypad.visible = not keypad.visible


func _append_code(character: String) -> void:
	if code.text.length() < code.max_length:
		_set_code(code.text + character)


func _paste_code() -> void:
	var value := DisplayServer.clipboard_get().strip_edges().to_upper()
	if value.length() != code.max_length:
		status.text = "Copie apenas o código de seis caracteres."
		return
	for character in value:
		if not CODE_CHARACTERS.contains(character):
			status.text = "Código inválido."
			return
	_set_code(value)


func _set_code(value: String) -> void:
	code.text = value
	code.caret_column = value.length()
	status.text = ""
	_set_busy(false)


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		var scale := get_viewport().get_stretch_transform().get_scale().y
		scroll.offset_bottom = -DisplayServer.virtual_keyboard_get_height() / scale


func _connect(create: bool) -> void:
	status.text = "Conectando… A primeira entrada pode demorar."
	code.release_focus()
	keypad.hide()
	_set_busy(true)
	CoastOnline.connect_room("" if create else code.text.strip_edges().to_upper())


func _close() -> void:
	CoastOnline.leave()
	status.text = ""
	keypad.hide()
	_set_busy(false)
	hide()


func _set_busy(busy: bool) -> void:
	code.editable = not busy
	type_button.disabled = busy
	paste_button.disabled = busy
	keypad_button.disabled = busy
	create_button.disabled = busy
	join_button.disabled = busy or code.text.strip_edges().length() != 6


func show_error(message: String) -> void:
	status.text = message
	_set_busy(false)
