extends Node3D

const States := preload("res://camp/scripts/LobbyStates.gd")
const Profile := preload("res://camp/scripts/LobbyProfile.gd")
const Preview := preload("res://camp/scripts/CharacterPreview.gd")
const Camera := preload("res://camp/scripts/LobbyCameraController.gd")
const UI := preload("res://camp/scripts/LobbyUI.gd")
signal state_changed(mode: int)
signal profile_changed(data: Dictionary)
signal embarked(view: Transform3D, data: Dictionary)
var salvage: Marker3D
@onready var ui: UI = $HUD/LobbyUI
@onready var camera: Camera = $Camera
@onready var character: Preview = $CharacterPreview
var mode := States.Mode.MAIN_MENU
var profile := Profile.read()
var finger := -1
var mouse_drag := false
var loading := false
var input_suspended := false

func _ready() -> void:
	state_changed.connect(camera.state_changed)
	state_changed.connect(func(next: int) -> void:
		character.visible = next in [States.Mode.CHARACTER_CUSTOMIZATION, States.Mode.INVENTORY_LOADOUT]
	)
	state_changed.connect(ui.show_state)
	profile_changed.connect(character.apply_profile)
	profile_changed.connect(ui.show_profile)
	ui.navigation_requested.connect(navigate)
	ui.item_requested.connect(change_item)
	ui.breathing_requested.connect(change_breathing)
	ui.exit_requested.connect(func() -> void: get_tree().quit())
	camera.breathing = profile.breathing
	profile_changed.emit(profile)
	state_changed.emit(mode)
	camera.make_current()

func _process(_delta: float) -> void:
	if mode == States.Mode.MAIN_MENU:
		var point := salvage.global_position
		ui.place_salvage(camera.unproject_position(point), not camera.is_position_behind(point))

func navigate(next: int) -> void:
	if loading or next == mode or not States.Mode.values().has(next):
		return
	finger = -1
	mouse_drag = false
	mode = next
	state_changed.emit(mode)
	if mode == States.Mode.LOADING:
		begin_loading()

func change_item(key: String) -> void:
	if loading or not Profile.OPTIONS.has(key):
		return
	profile[key] = (int(profile[key])+1) % Profile.OPTIONS[key].size()
	save_profile()

func change_breathing(enabled: bool) -> void:
	profile.breathing = enabled
	camera.breathing = enabled
	save_profile()

func save_profile() -> bool:
	# Atualiza a prévia mesmo se o armazenamento do aparelho estiver cheio.
	profile_changed.emit(profile)
	if Profile.write(profile) != OK:
		ui.report_error("Não foi possível salvar neste aparelho.")
		return false
	ui.report_error("")
	return true

func begin_loading() -> void:
	if not save_profile():
		navigate(States.Mode.MAIN_MENU)
		return
	loading = true
	await create_tween().tween_property($Ressaca, "volume_db", -54.0, .69).finished
	embarked.emit(camera.global_transform, profile)

func set_input_suspended(suspended: bool) -> void:
	input_suspended = suspended
	finger = -1
	mouse_drag = false

func _unhandled_input(event: InputEvent) -> void:
	if loading or input_suspended:
		return
	if ui.quit_dialog.visible:
		if event.is_action_pressed("ui_cancel"):
			ui.close_quit_dialog()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and mode != States.Mode.MAIN_MENU:
		navigate(States.Mode.MAIN_MENU)
		get_viewport().set_input_as_handled()
		return
	if mode not in [States.Mode.MAIN_MENU, States.Mode.CHARACTER_CUSTOMIZATION, States.Mode.INVENTORY_LOADOUT]:
		return
	# O painel consome seus toques. Somente o fundo começa um giro.
	if event is InputEventScreenTouch and event.pressed and finger < 0:
		finger = event.index
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and event.device != InputEvent.DEVICE_ID_EMULATION:
		mouse_drag = true

func _input(event: InputEvent) -> void:
	if input_suspended:
		return
	# Acompanha o dedo que começou no cenário, mesmo quando termina sobre a UI.
	if event is InputEventScreenTouch and event.index == finger and not event.pressed:
		finger = -1
	elif event is InputEventScreenDrag and event.index == finger and finger >= 0:
		drag_view(event.relative.x)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		mouse_drag = false
	elif event is InputEventMouseMotion and mouse_drag and event.device != InputEvent.DEVICE_ID_EMULATION:
		drag_view(event.relative.x)


func drag_view(horizontal: float) -> void:
	if mode == States.Mode.MAIN_MENU:
		camera.look_offset = clampf(camera.look_offset - horizontal * .0025, -.28, .28)
	else:
		character.rotate_preview(horizontal)
