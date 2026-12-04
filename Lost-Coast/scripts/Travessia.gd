extends Node3D

const Stage := preload("res://scripts/TravessiaCenario.gd")
const Controls := preload("res://scripts/CoastControl.gd")
const SOUND := preload("res://assets/prologo/travessia.ogg")
const NEXT := "res://Enseada.tscn"
const LENGTH := 52.0
const BREAK := 33.64
const LAND := 43.5
const FLASHES := [28.3, 31.6, 33.4, 37.8]
const CAPTIONS := [
	[13.20, 16.99, "Rajadas no litoral... Esse jornal já tem dois dias."],
	[19.90, 23.25, "Todas na direção do cais... Iara vai me matar."],
	[24.10, 25.52, "Só até o banco."],
	[31.25, 32.88, "Vamos... pega, pega!"],
	[39.25, 41.05, "Aguenta... não larga."],
	[47.55, 49.42, "A mala... Cadê o cais?"],
]

@onready var loader: Control = $Interface/Carregamento

var stage: Stage
var externally_driven := false
var scratch_at := 6.50
var swat_at := 9.18
var rng := RandomNumberGenerator.new()
var shore_origin := Vector3.ZERO
var shore_basis := Basis.IDENTITY
var fly: MeshInstance3D
var soundtrack: AudioStreamPlayer
var mask := ShaderMaterial.new()
var subtitle: Label
var chapter: Label
var time := 0.0
var flash_index := 0
var started := false
var finished := false
var suspended := false
var shard_origins: Array[Vector3] = []


func _ready() -> void:
	rng.randomize()
	scratch_at = rng.randf_range(6.25, 6.65)
	swat_at = rng.randf_range(8.94, 9.58)
	if stage == null:
		stage = Stage.new()
		add_child(stage)
		stage.prepare()
	else:
		stage.reparent(self, false)
	stage.sunlight.rotation_degrees = Vector3(-37., -42., 0.)
	stage.sea_material.set_shader_parameter("swell_scale", 1.)
	stage.actor.show()
	var insect := SphereMesh.new()
	insect.radius = .004
	insect.height = .012
	insect.radial_segments = 5
	insect.rings = 2
	insect.material = stage.matte(Color("#2b2922"), .75)
	fly = stage.mesh_node(insect, stage.actor, Vector3.ZERO)
	fly.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fly.hide()
	for plank in stage.shards:
		shard_origins.append(plank.position)
	if externally_driven:
		return
	build_interface()
	soundtrack = AudioStreamPlayer.new()
	add_child(soundtrack)
	soundtrack.stream = SOUND
	soundtrack.volume_db = -2.
	loader.failed.connect(load_failed)
	advance(0.)
	begin.call_deferred()


func begin() -> void:
	started = true
	soundtrack.play()


func build_interface() -> void:
	var layer := $Interface as CanvasLayer
	var vignette := ColorRect.new()
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mask.shader = preload("res://shaders/travessia_vinheta.gdshader")
	vignette.material = mask
	layer.add_child(vignette)
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	margin.offset_left = -395
	margin.offset_right = 395
	margin.offset_top = -120
	margin.offset_bottom = -34
	subtitle = Label.new()
	subtitle.add_theme_font_size_override("font_size", 24)
	subtitle.add_theme_color_override("font_color", Color("#f8ecd4"))
	subtitle.add_theme_color_override("font_outline_color", Color("#131b20"))
	subtitle.add_theme_constant_override("outline_size", 7)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(subtitle)
	chapter = Label.new()
	chapter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chapter.add_theme_font_override("font", preload("res://assets/abertura/BarlowCondensed-ExtraBold.res"))
	chapter.add_theme_font_size_override("font_size", 37)
	chapter.add_theme_color_override("font_color", Color("#f8ebd3"))
	chapter.add_theme_color_override("font_outline_color", Color("#10212a"))
	chapter.add_theme_constant_override("outline_size", 7)
	chapter.text = "Arthur Meigan  /  32 anos"
	layer.add_child(chapter)
	chapter.position = Vector2(34.,24.)
	var skip := Controls.make("continue", "Pular cena")
	skip.name = "PularCena"
	layer.add_child(skip)
	skip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	skip.offset_left = -165.
	skip.offset_right = -25.
	skip.offset_top = 23.
	skip.offset_bottom = 73.
	skip.pressed.connect(end_scene)
	# A sobreposição de carregamento permanece acima dos controles do filme.
	layer.move_child(loader, -1)


func _process(delta: float) -> void:
	if not started or finished or suspended:
		return
	time += delta
	if time >= LENGTH:
		end_scene()
		return
	advance(time)


func advance(t: float, voice: float = 0.) -> void:
	var heading := -maxf(0.,minf(t, BREAK)-5.7)*.73
	var storm := smoothstep(23.7,31.3,t)
	var intensity := .21+storm*.88
	var sinking := smoothstep(BREAK+.5,37.3,t)
	var separation := maxf(0.,t-BREAK)
	var drift := smoothstep(0.,3.6,separation)
	var afloat := t < LAND
	var flash := 0.
	stage.boat.visible = afloat
	if afloat:
		stage.boat.position = Vector3(sin(t*.79)*.18, .16 + sin(t*1.47+.6)*intensity*.48, heading)
		stage.boat.rotation = Vector3(sin(t*1.43)*intensity*.122, 0., .23*sin(t*1.04)*intensity)
		stage.stern.position = Vector3(-.9*sinking,-1.5*sinking,.8*sinking)
		stage.stern.rotation = Vector3(-.51*sinking,-.20*sinking,.42*sinking)
		stage.bow.position = Vector3(1.15*drift,.23*drift,-2.12*drift)
		stage.bow.rotation = Vector3(.17*drift,-.36*drift,-.46*drift)
		animate_arthur(t, voice)
		animate_fracture(separation)
		stage.animate_birds(t,heading)
		sea_camera(t, storm)
	else:
		stage.flock.hide()
		if not is_instance_valid(stage.shore):
			stage.create_shore()
		stage.sea.position.y = 1.72
		animate_shore(t, voice)
		shore_camera(t)
	if flash_index < FLASHES.size() and t >= FLASHES[flash_index]:
		if afloat and t - FLASHES[flash_index] < .32:
			stage.lightning.strike(stage.camera)
		flash_index += 1
	stage.lightning.update_storm(get_process_delta_time(),false,stage.camera)
	for strike in FLASHES:
		if t >= strike and t - strike < .50:
			flash += exp(-(t-strike)*22.)*.73
	stage.set_weather(t,storm if afloat else 0., .93 if not afloat else 0., flash)
	if not externally_driven:
		update_interface(t)


func animate_fracture(separation: float) -> void:
	for i in stage.shards.size():
		var plank := stage.shards[i]
		plank.visible = separation > 0. and separation < 4.
		if not plank.visible:
			continue
		var span := separation * (.55+i*.16)
		plank.position = shard_origins[i] + Vector3(span*(.67-.18*i),
			span*(.72+i*.09)-span*span*.56,-span*.26)
		plank.rotation = Vector3(span*(.7+i*.19),span*1.8,span*-1.24)


func look(from: Vector3, target: Vector3, fov: float, roll: float = 0.) -> void:
	stage.camera.fov = fov
	stage.camera.global_position = from
	stage.camera.look_at(target)
	stage.camera.rotate_object_local(Vector3.FORWARD, roll)


func animate_arthur(t: float, voice: float) -> void:
	var arthur := stage.actor
	stage.paper.visible = t >= 12.46 and t < 19.05
	var flight := t - swat_at
	fly.visible = flight >= -.34 and flight < 1.27
	if fly.visible:
		var dropped := maxf(0., flight-.69)
		fly.position = Vector3(-.31-.22*maxf(0.,flight)+.037*sin(flight*28.),
			1.27+.056*cos(flight*19.)-1.8*dropped*dropped, .34+.058*cos(flight*21.))
	arthur.visible = t >= 5.7 and t < 42.75
	if not arthur.visible:
		return
	if t >= 36.55:
		if arthur.get_parent() != stage.bow:
			arthur.reparent(stage.bow, false)
			arthur.cut_pose()
			arthur.rotation = Vector3(0., PI, 0.)
		var afloat_motion := 1.-smoothstep(37.42,39.10,t)
		arthur.position = Vector3(0., -.94 + .05*sin(t*2.7)*afloat_motion, -2.62)
		arthur.perform("AgarraProa", t-36.55, voice, true)
		return
	if t >= 33.25:
		arthur.perform("Quebra", t-33.25, voice, true)
	elif t >= 27.20:
		arthur.perform("Temporal", t-27.20, voice, true, true)
	elif t >= 25.04:
		arthur.perform("ConferirMala", t-25.04, voice, true)
	elif t >= 24.05:
		arthur.perform("Ajuste", t-24.05, voice, true)
	elif t >= 19.05:
		arthur.perform("Cegonhas", t-19.05, voice, true)
	elif t >= 12.2:
		arthur.perform("Jornal", t-12.2, voice, true, true)
		var left := arthur.to_local(arthur.landmark("finger2-1.L"))
		var right := arthur.to_local(arthur.landmark("finger2-1.R"))
		var horizontal := (right-left).normalized()
		var up_hint := Vector3(0.,.89,.46).normalized()
		var toward := horizontal.cross(up_hint).normalized()
		var up := toward.cross(horizontal)
		stage.paper.basis = Basis(horizontal,up,toward)
		stage.paper.position = (left+right)*.5 + up*.132 + Vector3(0.,0.,.025)
	elif t >= scratch_at and t < scratch_at+2.25:
		arthur.perform("CocarPerna", t-scratch_at, voice, true)
	elif t >= swat_at and t < swat_at+1.75:
		arthur.perform("Mosca", t-swat_at, voice, true)
	else:
		arthur.perform("BarcoCalmo", t, voice, true, true)


func animate_shore(t: float, voice: float) -> void:
	var arthur := stage.actor
	stage.paper.hide()
	if arthur.get_parent() != stage.shore:
		arthur.reparent(stage.shore, false)
		arthur.cut_pose()
		var bag: Vector3 = stage.shore_wreck.luggage.global_position
		shore_origin = bag + Vector3(1.31, 0., 1.43)
		var beach := stage.shore_beach
		var center := Vector2(shore_origin.x, shore_origin.z)
		shore_origin.y = beach.surface(center)+.012
		var dx := Vector2(.65, 0.)
		var dz := Vector2(0., .65)
		var up := Vector3(beach.surface(center-dx)-beach.surface(center+dx), 1.30,
			beach.surface(center-dz)-beach.surface(center+dz)).normalized()
		var facing := Basis(Vector3.UP, -2.49).z
		var right := up.cross(facing).normalized()
		shore_basis = Basis(right, up, right.cross(up))
	arthur.visible = true
	arthur.position = shore_origin
	arthur.basis = shore_basis
	arthur.perform("Desperta", (t-43.96)*.88, voice, false)


func sea_camera(t: float, storm: float) -> void:
	var boat := stage.boat
	var actor := stage.actor
	if t < 5.7:
		var s := t/5.7
		look(boat.to_global(Vector3(-.38+.34*s,1.34-.18*s,-3.66+.15*s)),
			boat.to_global(Vector3(.12,.56,-3.66)), 44.,-.045)
	elif t < 12.2:
		var s := (t-5.7)/6.5
		look(actor.to_global(Vector3(-1.70+.41*s,1.26,.94+.15*s)),
			actor.to_global(Vector3(0.,.74,.16)),52.,-.032)
	elif t < 19.05:
		look(actor.to_global(Vector3(-.93,1.47,.91)),
			actor.to_global(Vector3(.02,.99,.25)), 56.,sin(t*1.1)*.014)
	elif t < 21.75:
		var bird := stage.birds[2]
		var from := boat.to_global(Vector3(-.20,1.74,1.25))
		var target := bird.position.lerp(boat.position+Vector3(-2.8,4.9,-12.0),.42)
		if target.distance_to(from) < 4.:
			target.z = from.z-6.
		look(from,target,66.,sin(t*1.87)*.024)
	elif t < 27.20:
		var detail := smoothstep(24.85,25.81,t)
		look(actor.to_global(Vector3(-.97,1.50,.91)),
			actor.to_global(Vector3(-.17*detail,1.10-.31*detail,.08+.20*detail)),48.,-.018)
	elif t < 29.50:
		look(boat.position+Vector3(-7.0,1.75+.20*sin(t*2.1),-6.0),boat.position+Vector3(0.,.83,-.5),56.,.08)
	elif t < 33.25:
		look(actor.to_global(Vector3(.92,1.31,.93)),
			actor.to_global(Vector3(.04,.98,.06)),55.,sin(t*3.1)*.075)
	elif t < 36.55:
		var s := smoothstep(33.25,36.55,t)
		look(boat.position+Vector3(6.6+1.45*s,2.38+.14*cos(t*4.5),-.9),
			boat.position+Vector3(.25,.52,-.78-1.1*s),54.,sin(t*2.8)*.073)
	else:
		var reach := smoothstep(36.55,39.25,t)
		var from := stage.bow.to_global(Vector3(-2.10+.28*reach,1.66,-2.35+.46*reach))
		from.y = maxf(.96, from.y)
		look(from,actor.to_global(Vector3(0.,1.40,.27)),57.,storm*.087*sin(t*2.2))


func shore_camera(t: float) -> void:
	var wreck := stage.shore_wreck
	var bag: Vector3 = wreck.luggage.global_position
	var actor := stage.actor
	if t < 48.00:
		var wake := smoothstep(44., 48., t)
		look(actor.to_global(Vector3(-1.02,.40+.24*wake,1.12)),
			actor.to_global(Vector3(-.01,.21+.12*wake,.56)),55.,-.066)
	else:
		var away := smoothstep(48.,52.,t)
		var from := bag+Vector3(2.16+2.1*away,1.19+.92*away,2.25+2.50*away)
		var target := (bag+Vector3(0.,.15,0.)).lerp(wreck.global_position+Vector3(0.,.77,0.),away*.81)
		look(from,target,62.,-.09+.08*away)


func blackout_at(t: float) -> float:
	var darkness := smoothstep(41.5,42.7,t)*(1.-smoothstep(44.0,45.32,t))
	darkness = maxf(darkness, smoothstep(51.1,52.,t))
	if t >= 45.45 and t < 46.08:
		darkness = maxf(darkness,maxf(0.,.72-absf(t-45.72)*3.2))
	return darkness


func update_interface(t: float) -> void:
	var caption := ""
	for cue in CAPTIONS:
		if t >= cue[0] and t < cue[1]:
			caption = cue[2]
			break
	if subtitle.text != caption:
		subtitle.text = caption
	chapter.visible = t >= 1.2 and t < 5.35
	mask.set_shader_parameter("blackout",maxf(1.-smoothstep(0.,.95,t), blackout_at(t)))
	mask.set_shader_parameter("wet_lens",smoothstep(33.5,38.5,t)*(1.-smoothstep(41.5,44.5,t)))


func end_scene() -> void:
	if finished:
		return
	finished = true
	soundtrack.stop()
	stage.rain.emitting = false
	loader.open_scene(NEXT,"Enseada","Carregando a costa")


func load_failed() -> void:
	finished = false
	time = minf(time,LENGTH-1.0)


func _unhandled_input(event: InputEvent) -> void:
	if not externally_driven and event.is_action_pressed("ui_cancel"):
		end_scene()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if soundtrack == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED:
		suspended = true
		soundtrack.stream_paused = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		suspended = false
		soundtrack.stream_paused = false
