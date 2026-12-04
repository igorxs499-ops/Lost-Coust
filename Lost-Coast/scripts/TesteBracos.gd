extends Node3D

const Actor := preload("res://scripts/ArthurPrologo.gd")

const FRONT := "CruzarBracosFrente"
const BACK := "CruzarBracosAtras"

@onready var arthur: Actor = $Arthur
@onready var camera: Camera3D = $Camera
@onready var slider: HSlider = $Interface/Margem/Coluna/Trilho/Tempo
@onready var tempo: Label = $Interface/Margem/Coluna/Trilho/Segundos
@onready var front: Button = $Interface/Margem/Coluna/Botoes/Frente
@onready var back: Button = $Interface/Margem/Coluna/Botoes/Atras
@onready var pause: Button = $Interface/Margem/Coluna/Botoes/Pausar

var clip := FRONT
var seconds := 0.0
var duration := 1.0
var playing := true
var target_yaw := .43
var yaw := .43
var target_pitch := .105
var pitch := .105
var distance := 2.78
var dragging := false
var displayed_frame := -1
var needs_exact_seek := true


func _ready() -> void:
	front.pressed.connect(select_clip.bind(FRONT))
	back.pressed.connect(select_clip.bind(BACK))
	$Interface/Margem/Coluna/Botoes/Girar.pressed.connect(turn_quarter)
	pause.pressed.connect(toggle_play)
	slider.value_changed.connect(scrub)
	arthur.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	for name in [FRONT, BACK]:
		arthur.player.get_animation(name).loop_mode = Animation.LOOP_LINEAR
	select_clip(FRONT)
	update_camera(1.)


func select_clip(name: String) -> void:
	var changed := arthur.player.assigned_animation != name
	clip = name
	duration = arthur.player.get_animation(clip).length
	target_yaw = .43 if clip == FRONT else PI+.39
	front.set_pressed_no_signal(clip == FRONT)
	back.set_pressed_no_signal(clip == BACK)
	slider.max_value = duration
	if changed:
		needs_exact_seek = true
		arthur.player.play(clip, .20)
		arthur.player.advance(0.)
	seconds = arthur.player.get_current_animation_position()
	displayed_frame = -1
	update_timeline()
	set_playing(true)


func turn_quarter() -> void:
	target_yaw = wrapf(target_yaw+PI*.5,-PI,PI)


func toggle_play() -> void:
	set_playing(not playing)


func set_playing(value: bool) -> void:
	playing = value
	if playing:
		if not arthur.player.is_playing():
			arthur.player.play(clip)
	else:
		arthur.player.pause()
	pause.text = "Pausar" if playing else "Reproduzir"
	arthur.hair.set_process(playing)


func scrub(value: float) -> void:
	# Descartar o crossfade antes de inspecionar um quadro exato do clipe escolhido.
	if needs_exact_seek:
		arthur.player.stop(true)
		arthur.player.play(clip, 0.)
		arthur.player.advance(0.)
		needs_exact_seek = false
	set_playing(false)
	seconds = clampf(value, 0., duration)
	arthur.player.seek(seconds, true)
	arthur.hair.atualiza_couro()
	displayed_frame = -1
	update_timeline()


func update_timeline() -> void:
	var tick := roundi(seconds * 24.)
	if displayed_frame == tick:
		return
	displayed_frame = tick
	slider.set_value_no_signal(seconds)
	tempo.text = "%.2f / %.2f s" % [seconds, duration]


func _process(delta: float) -> void:
	if playing:
		seconds = arthur.player.get_current_animation_position()
		update_timeline()
	update_camera(delta)


func update_camera(delta: float) -> void:
	var ease := 1.-exp(-delta*11.)
	yaw = lerp_angle(yaw,target_yaw,ease)
	pitch = lerpf(pitch,target_pitch,ease)
	var focal := Vector3(0.,1.12,0.)
	camera.position = focal + Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))*distance
	camera.look_at(focal)


func orbit(delta: Vector2) -> void:
	target_yaw = wrapf(target_yaw-delta.x*.008,-PI,PI)
	target_pitch = clampf(target_pitch+delta.y*.006,-.16,.54)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		orbit(event.relative)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			distance = clampf(distance+(-.26 if event.button_index == MOUSE_BUTTON_WHEEL_UP else .26),2.22,4.90)
	elif event is InputEventMouseMotion and dragging:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			orbit(event.relative)
		else:
			dragging = false
