extends SceneTree

const PROFILY := preload("res://addons/profily/profily.tscn")
const ENSEADA := "res://Enseada.tscn"

var _overlay: ProfilyManager


func _initialize() -> void:
	_open_cove.call_deferred()


func _open_cove() -> void:
	var result := change_scene_to_file(ENSEADA)
	if result != OK:
		push_error("Falha ao abrir a Enseada: %s" % error_string(result))
		quit(1)
		return
	await scene_changed

	var cove := current_scene
	cove.resume_exploration(cove.station.camera.global_transform, cove.station.profile)

	_overlay = PROFILY.instantiate() as ProfilyManager
	_overlay.settings_source = ProfilyTypes.SettingsSource.INSPECTOR
	_overlay.profily_mode = ProfilyTypes.Mode.LIGHT
	_overlay.audio_module_state = ProfilyTypes.ModuleState.OFF
	_overlay.advanced_module_state = ProfilyTypes.ModuleState.OFF
	_overlay.ram_module_state = ProfilyTypes.ModuleState.TEXT
	_overlay.scene_module_state = ProfilyTypes.ModuleState.TEXT
	_overlay.graph_modules_position = ProfilyTypes.ModulePosition.TOP_LEFT
	_overlay.graph_modules_offset = Vector2(0, 214)
	root.add_child(_overlay)
