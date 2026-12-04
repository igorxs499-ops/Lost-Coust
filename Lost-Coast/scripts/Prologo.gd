extends Node3D

const DockScene := preload("res://PrologoCais.tscn")
const SeaScene := preload("res://Travessia.tscn")
const Dock := preload("res://scripts/PrologoCais.gd")
const Sea := preload("res://scripts/Travessia.gd")
const Captions := preload("res://scripts/PrologoLegendas.gd")
const Controls := preload("res://scripts/CoastControl.gd")
const Audio := preload("res://assets/prologo/prologo-audio.ogg")
const COAST := "res://Enseada.tscn"
const CUE_FILE := "res://assets/prologo/prologo-timeline.json"
const VOICE_FILE := "res://assets/prologo/prologo-envoltoria.json"

@onready var layer: CanvasLayer = $Interface
@onready var loader: Control = $Interface/Carregamento

var dock: Dock
var passage: Sea
var soundtrack := AudioStreamPlayer.new()
var mask := ShaderMaterial.new()
var subtitles := Captions.new()
var skip: Button
var timeline: Dictionary
var voice_samples: Array
var dock_end: float
var sea_offset: float
var length: float
var dock_cues: Array
var time := 0.
var stalled := 0.
var started := false
var suspended := false
var leaving := false


func _ready() -> void:
	timeline = JSON.parse_string(FileAccess.get_file_as_string(CUE_FILE))
	voice_samples = JSON.parse_string(FileAccess.get_file_as_string(VOICE_FILE))
	dock_end = timeline.dock_seconds
	sea_offset = timeline.sea_start
	dock_cues = timeline.dock
	length = Audio.get_length()
	dock = DockScene.instantiate()
	add_child(dock)
	add_child(soundtrack)
	soundtrack.stream = Audio
	prepare_interface()
	render_at(0.)
	begin.call_deferred()


func prepare_interface() -> void:
	var vignette := ColorRect.new()
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mask.shader = preload("res://shaders/travessia_vinheta.gdshader")
	vignette.material = mask
	layer.add_child(vignette)
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(subtitles)
	get_viewport().size_changed.connect(fit_subtitles)
	fit_subtitles()
	subtitles.show()
	skip = Controls.make("continue", "Pular cena")
	skip.name = "PularCena"
	layer.add_child(skip)
	skip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	skip.offset_left = -165.
	skip.offset_right = -25.
	skip.offset_top = 23.
	skip.offset_bottom = 73.
	skip.pressed.connect(open_coast)
	layer.move_child(loader, -1)
	loader.failed.connect(load_failed)


func fit_subtitles() -> void:
	subtitles.fit(get_viewport().get_visible_rect())


func begin() -> void:
	started = true
	soundtrack.play()
	soundtrack.stream_paused = suspended


func _process(delta: float) -> void:
	if not started or suspended or leaving:
		return
	# O relógio do áudio mantém diálogo, legenda e atuação juntos sob carga.
	var audio_time := soundtrack.get_playback_position() + AudioServer.get_time_since_last_mix()
	audio_time -= AudioServer.get_output_latency()
	if not soundtrack.playing and time > length - .25:
		open_coast()
		return
	if audio_time > time:
		stalled = 0.
		time = minf(audio_time, length)
	else:
		stalled += delta
		if stalled > 1.2:
			time += delta
	if time >= length:
		open_coast()
		return
	render_at(time)


func render_at(t: float) -> void:
	subtitles.update_at(t)
	if t < dock_end:
		render_dock(t)
		mask.set_shader_parameter("blackout", 1.-smoothstep(0., .5, t))
		return
	if passage == null:
		passage = SeaScene.instantiate()
		passage.externally_driven = true
		passage.stage = dock.stage
		add_child(passage)
		dock.queue_free()
	var sea_time := t-dock_end+sea_offset
	passage.advance(sea_time, voice_at(t))
	mask.set_shader_parameter("blackout", passage.blackout_at(sea_time))
	mask.set_shader_parameter("wet_lens", smoothstep(33.5,38.5,sea_time)*(1.-smoothstep(41.5,44.5,sea_time)))


func held(t: float, rise_at: float, release_at: float, rise: float = .42, release: float = .60) -> float:
	return smoothstep(rise_at, rise_at+rise, t) * (1.-smoothstep(release_at, release_at+release, t))


func render_dock(t: float) -> void:
	var shot := "geral"
	var speaker := ""
	var voice := 0.
	for cue: Dictionary in dock_cues:
		if t+.13 < float(cue.start):
			break
		shot = cue.plano
		if t >= float(cue.start) and t <= float(cue.end):
			speaker = cue.voz
			voice = voice_at(t)
	var flip_at := float(dock_cues[5].end)-.06
	var key_at := float(dock_cues[12].start)+1.42
	var iara_pose := (.42*held(t, float(dock_cues[0].start)+.27, float(dock_cues[0].start)+1.16)
		+ .36*held(t, float(dock_cues[4].start)+1.84, float(dock_cues[4].start)+2.71)
		+ .52*held(t, float(dock_cues[10].start)+1.67, float(dock_cues[10].start)+3.62))
	var arthur_gesture := -1.
	for start: float in [float(dock_cues[1].start)+.60, float(dock_cues[3].start)+.40,
			float(dock_cues[9].start)+3.55, float(dock_cues[11].start)]:
		if t >= start and t < start+1.75:
			arthur_gesture = t-start
	var reaches := Vector2(held(t,flip_at-.69,flip_at+1.22,.68,.58),
		held(t,key_at-.65,key_at+1.25,.62,.55))
	var departure := smoothstep(dock_end-2.25,dock_end,t)
	var reflection_at := float(dock_cues[8].start)+.15
	var pickup_at := float(dock_cues[12].end)-.17
	if t >= reflection_at and t < reflection_at+6.:
		shot = "pensativo"
	elif t >= pickup_at and t < dock_end-2.25:
		shot = "recolhe_chave"
	if t >= dock_end-2.25:
		shot = "partida"
	dock.render_frame(t,shot,speaker,smoothstep(flip_at,flip_at+1.03,t),
		smoothstep(key_at,key_at+1.07,t),departure,voice,Vector2(iara_pose,0.),reaches,arthur_gesture,
		Vector2(t-reflection_at,t-pickup_at))


func voice_at(t: float) -> float:
	var sample := t*24.
	var i := clampi(floori(sample), 0, voice_samples.size()-1)
	var next := mini(i+1, voice_samples.size()-1)
	return lerpf(float(voice_samples[i]), float(voice_samples[next]), fposmod(sample, 1.))


func open_coast() -> void:
	if leaving:
		return
	leaving = true
	soundtrack.stop()
	skip.disabled = true
	loader.open_scene(COAST, "Enseada", "Carregando a costa")


func load_failed() -> void:
	leaving = false
	started = false
	skip.text = "Tentar novamente"
	skip.disabled = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		open_coast()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		suspended = true
		soundtrack.stream_paused = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		suspended = false
		soundtrack.stream_paused = false
