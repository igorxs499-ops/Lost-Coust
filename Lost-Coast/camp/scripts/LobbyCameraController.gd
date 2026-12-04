extends Camera3D

const States := preload("res://camp/scripts/LobbyStates.gd")
@export var menu_anchor: Marker3D
@export var portrait_anchor: Marker3D
@export var loadout_anchor: Marker3D
@export var shore_anchor: Marker3D
var look_offset := 0.0
var breathing := true
var elapsed := 0.0
var pose: Transform3D
var destination: Marker3D

func _ready() -> void:
	destination = menu_anchor
	pose = destination.global_transform
	global_transform = pose

func state_changed(mode: int) -> void:
	look_offset = 0.0
	match mode:
		States.Mode.CHARACTER_CUSTOMIZATION: destination = portrait_anchor
		States.Mode.INVENTORY_LOADOUT: destination = loadout_anchor
		States.Mode.LOADING: destination = shore_anchor
		_: destination = menu_anchor

func _process(delta: float) -> void:
	# Mantém a pose interpolada independente do deslocamento respiratório.
	elapsed += delta
	var goal := destination.global_transform.rotated_local(Vector3.UP, look_offset)
	pose = pose.interpolate_with(goal, 1.0-exp(-5.6*delta))
	var offset := Vector3(sin(elapsed*.59)*.012, sin(elapsed*.94)*.009, 0) if breathing else Vector3.ZERO
	global_transform = pose.translated_local(offset)
