extends Node

const Breath := preload("res://scripts/FolegoArthur.gd")
const PANT := preload("res://assets/audio/folego.ogg")
const HEART := preload("res://assets/audio/pulso.ogg")
const WATER := preload("res://assets/audio/agua-abafada.ogg")

var ambience_bus: StringName
var low_pass := AudioEffectLowPassFilter.new()
var pant := AudioStreamPlayer.new()
var pulse := AudioStreamPlayer.new()
var water := AudioStreamPlayer.new()
var next_breath := 0.0
var next_pulse := 0.0
var immersion := 0.0


func _ready() -> void:
	ambience_bus = StringName("Enseada %d" % get_instance_id())
	var index := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(index, ambience_bus)
	AudioServer.add_bus_effect(index, low_pass)
	low_pass.cutoff_hz = 20000.0
	pant.stream = PANT
	pulse.stream = HEART
	var loop := WATER.duplicate() as AudioStreamOggVorbis
	loop.loop = true
	water.stream = loop
	for player in [pant, pulse, water]:
		add_child(player)


func _exit_tree() -> void:
	var index := AudioServer.get_bus_index(ambience_bus)
	if index > 0:
		AudioServer.remove_bus(index)


func update(delta: float, camera_immersion: float, breath: Breath, playing_arthur: bool) -> void:
	immersion = lerpf(immersion, camera_immersion, 1.0 - exp(-6.0 * delta))
	low_pass.cutoff_hz = lerpf(20000.0, 480.0, pow(immersion, .46))
	water.volume_db = linear_to_db(maxf(.001, immersion)) - 15.0
	if immersion > .025 and not water.playing:
		water.play()
	elif immersion < .008 and water.playing:
		water.stop()
	var gasping := playing_arthur and breath.breathing and breath.health > 0.0 and breath.gasp > .07
	if gasping:
		next_breath -= delta
		pant.volume_db = lerpf(-24.0, -9.0, breath.gasp) - immersion * 9.0
		if next_breath <= 0.0:
			pant.pitch_scale = lerpf(.86, 1.14, breath.gasp)
			pant.play()
			next_breath = lerpf(2.0, 1.08, breath.gasp)
	else:
		next_breath = 0.0
		pant.volume_db = move_toward(pant.volume_db, -50.0, 120.0 * delta)
	var warning := 1.0 - smoothstep(0.0, 30.0, breath.oxygen)
	if playing_arthur and not breath.breathing and breath.health > 0.0 and warning > .015:
		next_pulse -= delta
		pulse.volume_db = lerpf(-27.0, -11.0, warning)
		if next_pulse <= 0.0:
			pulse.play()
			next_pulse = lerpf(1.02, .50, warning)
	else:
		next_pulse = 0.0
