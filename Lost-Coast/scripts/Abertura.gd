extends Control

const COAST := "res://Enseada.tscn"
const CoastControl := preload("res://scripts/CoastControl.gd")
const LoadingScreen := preload("res://scripts/Carregamento.gd")
const OnlineMenu := preload("res://scripts/CoastOnlineMenu.gd")
const POSTER_RATIO := 16.0 / 9.0

@onready var poster: TextureRect = $QuadroFinal
@onready var footer: Control = $Chamada
@onready var continue_button: Button = $Chamada/Continuar
@onready var loader: LoadingScreen = $Carregamento

var online_menu := OnlineMenu.new()
var loading := false
var loading_online := false


func _ready() -> void:
	CoastControl.apply(continue_button, "continue", true, 27)
	CoastControl.apply($Chamada/Online, "explore", false, 18)
	$Chamada/Online.pressed.connect(online_menu.show)
	add_child(online_menu)
	move_child(online_menu, loader.get_index())
	CoastOnline.joined.connect(_enter_online)
	resized.connect(_layout_poster)
	continue_button.pressed.connect(_enter_game)
	loader.failed.connect(_loading_failed)
	_layout_poster()


func _layout_poster() -> void:
	var poster_size := Vector2(maxf(size.x, size.y * POSTER_RATIO), maxf(size.y, size.x / POSTER_RATIO))
	poster.size = poster_size
	poster.position = (size - poster_size) * Vector2(.5, .36)


func _unhandled_input(event: InputEvent) -> void:
	if online_menu.visible or loading:
		return
	var tapped: bool = event is InputEventScreenTouch and event.pressed
	var clicked: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	if tapped or clicked or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_enter_game()


func _enter_game() -> void:
	if loading or online_menu.visible:
		return
	loading = true
	footer.hide()
	loader.open_scene(COAST, "Enseada", "Carregando a costa")


func _enter_online() -> void:
	if loading:
		return
	loading = true
	loading_online = true
	online_menu.hide()
	footer.hide()
	loader.open_scene(COAST, "Enseada online", "Entrando na sala")


func _loading_failed() -> void:
	loading = false
	footer.show()
	if loading_online:
		loading_online = false
		CoastOnline.leave()
		online_menu.show()
		online_menu.show_error("Não foi possível abrir a Enseada.")
		return
	continue_button.text = "Tentar novamente"
	continue_button.accessibility_name = continue_button.text
