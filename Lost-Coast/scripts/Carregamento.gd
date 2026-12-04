extends Control

signal failed

@onready var status: Label = $Detalhes/Status
@onready var title: Label = $Detalhes/Local
@onready var pulse: ColorRect = $Detalhes/Trilho/Pulso
var pulse_animation: Tween


func open_scene(path: String, destination_name: String, loading_message: String) -> void :
	title.text = destination_name
	status.text = loading_message
	modulate.a = 0.0
	show()
	pulse.position.x = 0.0
	pulse_animation = create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse_animation.tween_property(pulse, "position:x", 238.0, 0.62)
	pulse_animation.tween_property(pulse, "position:x", 0.0, 0.62)
	await create_tween().tween_property(self, "modulate:a", 1.0, 0.18).finished


	var tree:= get_tree()
	await tree.process_frame
	var destination:= load(path) as PackedScene
	if destination == null:
		_abort()
		return
	await tree.process_frame


	var original_parent:= get_parent()
	var overlay:= CanvasLayer.new()
	overlay.layer = 50
	tree.root.add_child(overlay)
	reparent(overlay, false)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if tree.change_scene_to_packed(destination) != OK:
		reparent(original_parent, false)
		overlay.queue_free()
		_abort()
		return
	await tree.scene_changed
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	else:
		await tree.process_frame
	await create_tween().tween_property(self, "modulate:a", 0.0, 0.24).finished
	overlay.queue_free()


func _input(_event: InputEvent) -> void :
	if is_visible_in_tree():
		get_viewport().set_input_as_handled()


func _abort() -> void :
	pulse_animation.kill()
	hide()
	failed.emit()
