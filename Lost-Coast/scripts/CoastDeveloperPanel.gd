extends CanvasLayer

const Controls := preload("res://scripts/CoastControl.gd")
const DISPLAY_FONT := preload("res://assets/abertura/BarlowCondensed-ExtraBold.res")
const PAGES := ["Clima", "Costa", "Cena", "Câmera", "Gráficos"]
const TEXT := Color("#f4ebd6")
const MUTED := Color("#a9c3b9")
const ACCENT := Color("#efcf94")

signal opened_changed(open: bool)
signal page_requested(index: int)

var opener: Button
var close: Button
var overlay: ColorRect
var card: PanelContainer
var scroll: ScrollContainer
var body: VBoxContainer
var status: Label
var telemetry: Label
var tabs: Array[Button] = []
var current_tab := 0
var root: Control
var previous_go_back := true


func _ready() -> void:
	layer = 18
	root = Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	opener = action(root, "settings", "Desenvolvedor", func() -> void: set_open(true))
	opener.name = "AbrirDesenvolvedor"
	opener.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	opener.offset_left = -195
	opener.offset_right = -26
	opener.offset_top = 84
	opener.offset_bottom = 133
	opener.tooltip_text = "Controles de teste • F10"

	overlay = ColorRect.new()
	overlay.color = Color("#08141253")
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card = PanelContainer.new()
	var frame := Controls.border(Color("#10201eef"), Color("#a9bdb0a0"), 2)
	frame.set_border_width_all(1)
	frame.content_margin_left = 15
	frame.content_margin_right = 15
	frame.content_margin_top = 12
	frame.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", frame)
	overlay.add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	card.offset_right = -18
	card.offset_top = 16
	card.offset_bottom = -16
	root.resized.connect(fit_panel)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 9)
	card.add_child(layout)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	layout.add_child(header)
	var title := caption("Desenvolvedor", 32)
	title.add_theme_font_override("font", DISPLAY_FONT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	close = action(header, "close", "Fechar", func() -> void: set_open(false))
	close.name = "FecharDesenvolvedor"

	var navigation := HBoxContainer.new()
	navigation.add_theme_constant_override("separation", 4)
	layout.add_child(navigation)
	var group := ButtonGroup.new()
	for index in PAGES.size():
		var tab := Button.new()
		tab.name = PAGES[index]
		tab.text = PAGES[index]
		tab.toggle_mode = true
		tab.button_group = group
		tab.custom_minimum_size.y = 46
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.add_theme_font_size_override("font_size", 15)
		tab.add_theme_color_override("font_color", MUTED)
		tab.add_theme_color_override("font_hover_color", TEXT)
		tab.add_theme_color_override("font_pressed_color", ACCENT)
		tab.add_theme_stylebox_override("normal", Controls.border(Color("#142725"), Color("#547067"), 1))
		tab.add_theme_stylebox_override("pressed", Controls.border(Color("#2b4034"), ACCENT, 3))
		tab.add_theme_stylebox_override("hover_pressed", Controls.border(Color("#2b4034"), ACCENT, 3))
		navigation.add_child(tab)
		tab.pressed.connect(select_page.bind(index))
		tabs.append(tab)

	scroll = ScrollContainer.new()
	scroll.name = "Controles"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.get_v_scroll_bar().custom_minimum_size.x = 13
	layout.add_child(scroll)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_right", 12)
	scroll.add_child(inset)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 7)
	inset.add_child(body)

	layout.add_child(HSeparator.new())
	status = caption("", 15, MUTED)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.hide()
	layout.add_child(status)
	telemetry = caption("", 15, ACCENT)
	layout.add_child(telemetry)
	fit_panel()
	overlay.hide()


func fit_panel() -> void:
	card.offset_left = -minf(520.0, root.size.x - 34.0) - 18.0


func is_open() -> bool:
	return is_instance_valid(overlay) and overlay.visible


func set_open(open: bool) -> void:
	if open == is_open():
		return
	overlay.visible = open
	opener.visible = not open
	if open:
		previous_go_back = get_tree().quit_on_go_back
		get_tree().quit_on_go_back = false
	else:
		get_tree().quit_on_go_back = previous_go_back
	opened_changed.emit(open)
	if open:
		select_page(current_tab)
		close.grab_focus()
	else:
		opener.grab_focus()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10:
		set_open(not is_open())
		get_viewport().set_input_as_handled()
	elif is_open() and event.is_action_pressed("ui_cancel"):
		var focused := get_viewport().gui_get_focus_owner() as OptionButton
		if focused and focused.get_popup().visible:
			return
		set_open(false)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_open():
		set_open.call_deferred(false)


func _exit_tree() -> void:
	if is_open():
		get_tree().quit_on_go_back = previous_go_back


func select_page(index: int, preserve_scroll := false) -> void:
	var position := scroll.scroll_vertical if preserve_scroll else 0
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	current_tab = index
	tabs[index].set_pressed_no_signal(true)
	set_status("")
	page_requested.emit(index)
	scroll.set_deferred("scroll_vertical", position)


func set_status(message: String) -> void:
	status.text = message
	status.visible = not message.is_empty()


func caption(message: String, size: int = 16, tint: Color = TEXT) -> Label:
	var label := Label.new()
	label.text = message
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", tint)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func section(message: String) -> void:
	var label := caption(message, 19, ACCENT)
	body.add_child(label)


func note(message: String) -> Label:
	var label := caption(message, 15, MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(label)
	return label


func row() -> HBoxContainer:
	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	body.add_child(layout)
	return layout


func action(parent: Control, icon: String, text: String, callback: Callable) -> Button:
	var button := Controls.make(icon, text)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func toggle(text: String, initial: bool, changed: Callable, icon := "settings") -> void:
	var control := CheckButton.new()
	control.text = text
	Controls.apply_switch(control, icon)
	control.button_pressed = initial
	control.toggled.connect(changed)
	body.add_child(control)


func choice(text: String, options: Array, selected: int, changed: Callable) -> OptionButton:
	var control := OptionButton.new()
	Controls.apply(control, "settings", false, 16)
	control.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	control.custom_minimum_size.y = 48
	control.accessibility_name = text
	var popup := control.get_popup()
	popup.add_theme_font_size_override("font_size", 17)
	popup.add_theme_constant_override("v_separation", 16)
	for value in options:
		control.add_item(value)
	control.select(selected)
	control.item_selected.connect(changed)
	body.add_child(caption(text))
	body.add_child(control)
	return control


func slider(text: String, low: float, high: float, step: float, initial: float, changed: Callable, format: String = "%.2f") -> void:
	var header := row()
	var title := caption(text)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var value := caption(format % initial, 16, ACCENT)
	header.add_child(value)
	var control := HSlider.new()
	control.accessibility_name = text
	control.min_value = low
	control.max_value = high
	control.step = step
	control.set_value_no_signal(initial)
	control.custom_minimum_size.y = 33
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	control.value_changed.connect(func(next: float) -> void:
		value.text = format % next
		changed.call(next))
	body.add_child(control)
