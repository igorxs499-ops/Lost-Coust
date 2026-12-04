extends AudioStreamPlayer

func _ready() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		play()

func _exit_tree() -> void:
	stop()
	stream = null
