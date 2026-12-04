extends Node3D

const Actor := preload("res://scripts/ArthurPrologo.gd")

const ENTER := "Cross_Arms_Enter"
const IDLE := "Cross_Arms_Idle"
const EXIT := "Cross_Arms_Exit"
const CLIPS := [ENTER, IDLE, EXIT]

@onready var arthur: Actor = $Arthur
@onready var camera: Camera3D = $Camera
@onready var slider: HSlider = $Interface/Margem/Coluna/Trilho/Tempo
@onready var tempo: Label = $Interface/Margem/Coluna/Trilho/Segundos
@onready var controls: HBoxContainer = $Interface/Margem/Coluna/Botoes
@onready var phase_buttons: Array[Button] = [controls.get_node("Entrada"), controls.get_node("Permanencia"), controls.get_node("Saida")]
@onready var pause: Button = $Interface/Margem/Coluna/Botoes/Pausar

var clip := ENTER
var sequence := false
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


func _ready() -> void:
	for i in CLIPS.size():
		phase_buttons[i].pressed.connect(select_clip.bind(CLIPS[i]))
	controls.get_node("Sequencia").pressed.connect(play_sequence)
	controls.get_node("Girar").pressed.connect(turn_quarter)
	pause.pressed.connect(toggle_play)
	slider.value_changed.connect(scrub)
	arthur.player.animation_finished.connect(on_finished)
	arthur.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	arthur.player.get_animation(IDLE).loop_mode = Animation.LOOP_LINEAR
	play_sequence()
	update_camera(1.)


func select_clip(name: String) -> void:
	sequence = false
	open_clip(name)


func play_sequence() -> void:
	sequence = true
	open_clip(ENTER)


func open_clip(name: String) -> void:
	clip = name
	duration = arthur.player.get_animation(clip).length
	for i in CLIPS.size():
		phase_buttons[i].set_pressed_no_signal(CLIPS[i] == clip)
	slider.max_value = duration
	arthur.player.stop(true)
	arthur.player.play(clip, 0.)
	arthur.player.seek(0., true)
	seconds = 0.
	displayed_frame = -1
	update_timeline()
	set_playing(true)


func on_finished(name: StringName) -> void:
	if name == ENTER and sequence:
		open_clip.call_deferred(IDLE)
	else:
		playing = false
		pause.text = "Reproduzir"
		arthur.hair.set_process(false)
		seconds = duration
		update_timeline()


func turn_quarter() -> void:
	target_yaw = wrapf(target_yaw+PI*.5,-PI,PI)


func toggle_play() -> void:
	set_playing(not playing)


func set_playing(value: bool) -> void:
	playing = value
	if playing:
		if seconds >= duration:
			arthur.player.stop(true)
			seconds = 0.
		if not arthur.player.is_playing():
			arthur.player.play(clip)
	else:
		arthur.player.pause()
	pause.text = "Pausar" if playing else "Reproduzir"
	arthur.hair.set_process(playing)


func scrub(value: float) -> void:
	sequence = false
	if arthur.player.assigned_animation != clip:
		arthur.player.play(clip, 0.)
		arthur.player.advance(0.)
	set_playing(false)
	seconds = clampf(value, 0., duration)
	arthur.player.seek(seconds, true)
	arthur.hair.atualiza_couro()
	displayed_frame = -1
	update_timeline()


func update_timeline() -> void:
	var tick := roundi(seconds * 60.)
	if displayed_frame == tick:
		return
	displayed_frame = tick
	slider.set_value_no_signal(seconds)
	tempo.text = "%.2f / %.2f s" % [seconds, duration]


func _process(delta: float) -> void:
	if playing:
		var clock := arthur.player.get_current_animation_position()
		if sequence and clip == IDLE and clock < seconds:
			open_clip(EXIT)
		else:
			seconds = clock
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
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_LEFT:
			scrub(float(roundi(seconds * 60.) - 1) / 60.)
		elif event.keycode == KEY_RIGHT:
			scrub(float(roundi(seconds * 60.) + 1) / 60.)
	elif event is InputEventScreenDrag:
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
