extends Control

const PROLOGUE := "res://Prologo.tscn"
const COAST := "res://Enseada.tscn"
const CoastControl := preload("res://scripts/CoastControl.gd")
const LoadingScreen := preload("res://scripts/Carregamento.gd")
const OnlineMenu := preload("res://scripts/CoastOnlineMenu.gd")
const VIDEO_RATIO := 16.0 / 9.0
const INTRO_DEADLINE := 8.0

enum Phase { INTRO, CONTINUE, LOADING, RETRY }

@onready var video: VideoStreamPlayer = $Filme
@onready var poster: TextureRect = $QuadroFinal
@onready var footer: Control = $Chamada
@onready var continue_button: Button = $Chamada/Continuar
@onready var loader: LoadingScreen = $Carregamento

var phase := Phase.INTRO
var elapsed := 0.0
var suspended := false
var online_menu := OnlineMenu.new()
var loading_online := false


func _ready() -> void:
	CoastControl.apply(continue_button, "continue", true, 27)
	CoastControl.apply($Chamada/Online, "explore", false, 18)
	$Chamada/Online.pressed.connect(online_menu.show)
	add_child(online_menu)
	move_child(online_menu, loader.get_index())
	CoastOnline.joined.connect(_enter_online)
	resized.connect(_layout_video)
	video.finished.connect(_show_continue, CONNECT_DEFERRED)
	continue_button.pressed.connect(_enter_game)
	loader.failed.connect(_loading_failed)
	_layout_video()
	video.play()


func _layout_video() -> void:
	var video_size := Vector2(maxf(size.x, size.y * VIDEO_RATIO), maxf(size.y, size.x / VIDEO_RATIO))
	var origin := (size - video_size) * Vector2(.5, .36)
	video.size = video_size
	video.position = origin
	poster.size = video_size
	poster.position = origin


func _process(delta: float) -> void:
	if suspended:
		return
	elapsed += delta
	if phase == Phase.INTRO and elapsed >= INTRO_DEADLINE:
		_show_continue()


func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_APPLICATION_PAUSED:
		suspended = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		suspended = false
	else:
		return
	if phase == Phase.INTRO:
		video.paused = suspended


func _show_continue() -> void:
	if phase != Phase.INTRO:
		return
	phase = Phase.CONTINUE
	set_process(false)
	video.stop()
	video.stream = null
	video.hide()
	poster.show()
	footer.modulate.a = 0.0
	footer.show()
	continue_button.disabled = false
	var reveal := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	reveal.tween_property(footer, "modulate:a", 1.0, .33)


func _unhandled_input(event: InputEvent) -> void:
	if online_menu.visible or phase not in [Phase.CONTINUE, Phase.RETRY]:
		return
	var tapped: bool = event is InputEventScreenTouch and event.pressed
	var clicked: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	if tapped or clicked or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_enter_game()


func _enter_game() -> void:
	if phase not in [Phase.CONTINUE, Phase.RETRY]:
		return
	var retry := phase == Phase.RETRY
	phase = Phase.LOADING
	continue_button.disabled = true
	footer.hide()
	if retry:
		loader.open_scene(COAST, "Enseada", "Carregando a costa")
	else:
		loader.open_scene(PROLOGUE, "Prólogo", "Preparando a travessia")


func _enter_online() -> void:
	loading_online = true
	phase = Phase.LOADING
	online_menu.hide()
	footer.hide()
	loader.open_scene(COAST, "Enseada online", "Entrando na sala")


func _loading_failed() -> void:
	if loading_online:
		loading_online = false
		CoastOnline.leave()
		phase = Phase.CONTINUE
		footer.show()
		online_menu.show()
		online_menu.show_error("Não foi possível abrir a Enseada.")
		return
	phase = Phase.RETRY
	poster.show()
	footer.show()
	continue_button.text = "Ir para a ilha"
	continue_button.disabled = false
