extends Node3D

const Stage := preload("res://scripts/TravessiaCenario.gd")
const PropArm := preload("res://scripts/TravessiaMaos.gd")
const Arthur := preload("res://scripts/ArthurPrologo.gd")
const Iara := preload("res://assets/prologo/iara-cinema.glb")
const PALM := preload("res://assets/vegetacao/coqueiro_longe.glb")
const PALM_COLOR := preload("res://assets/vegetacao/coqueiro_cor.webp")
const CHART := preload("res://assets/prologo/carta.webp")
const REVERSE := preload("res://assets/prologo/carta-verso.webp")
const WEATHERED_OAK := preload("res://camp/models/naufragio_Carvalho escurecido Base Color.png")

var stage := Stage.new()
var iara: Node3D
var arthur: Arthur
var iara_body: MeshInstance3D
var chart := Node3D.new()
var key := Node3D.new()
var deck := Node3D.new()
var lamp := OmniLight3D.new()
var prop_arm := PropArm.new()
var base_lumber: StandardMaterial3D
var boards: Array[StandardMaterial3D] = []
var table_y := 1.098


func _ready() -> void:
	add_child(stage)
	stage.prepare()
	stage.rain.emitting = false
	stage.sea_material.set_shader_parameter("swell_scale", .24)
	stage.sunlight.rotation_degrees = Vector3(-23., -108., 0.)
	stage.actor.hide()
	add_child(deck)
	build_dock()
	batch_dock()
	create_actors()
	prop_arm.sleeve_tint = Color("#59352f")
	prop_arm.skin_tint = Color("#936649")
	deck.add_child(prop_arm)


func wood(tint: Color, scale_: Vector3) -> StandardMaterial3D:
	var mat_ := stage.matte(tint,.92)
	mat_.albedo_texture = WEATHERED_OAK
	mat_.uv1_triplanar = true
	mat_.uv1_scale = scale_
	return mat_


func plank(parent: Node3D, point: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var form := BoxMesh.new()
	form.size = size
	form.material = material
	return stage.mesh_node(form,parent,point)


func round_form(parent: Node3D, at: Vector3, dim: Vector3, color: Color) -> MeshInstance3D:
	var form := SphereMesh.new()
	form.radial_segments = 22
	form.rings = 12
	form.material = stage.matte(color,.84)
	var node := stage.mesh_node(form,parent,at)
	node.scale = dim
	return node


func build_dock() -> void:
	base_lumber = wood(Color("#b1a28d"),Vector3(.68,1.05,3.0))
	var tar := wood(Color("#61544a"),Vector3(.66,1.05,2.1))
	for tint in [Color("#9f9380"),Color("#b0a49a"),Color("#ae9b80"),Color("#827b70")]:
		boards.append(wood(tint,Vector3(.24,1.19,3.9)))
	for index in 49:
		plank(deck,Vector3(-3.67,.48,-5.77+index*.27),Vector3(4.0,.125,.251),boards[index%4])
	for x in [-5.49,-1.82]:
		for z in [-5.7,-2.25,1.2,4.65,7.2]:
			plank(deck,Vector3(x,-.16,z),Vector3(.24,1.37,.26),tar)
	for z in [-4.7,1.25,5.]:
		plank(deck,Vector3(-5.54,1.92,z),Vector3(.20,3.,.24),tar)
		plank(deck,Vector3(-1.84,1.91,z),Vector3(.16,3.,.18),base_lumber)
	for index in 32:
		var z := -4.65 + float(index)*.307
		plank(deck,Vector3(-5.57,1.36,z),Vector3(.105,1.63+(index%3)*.021,.296),boards[(index+2)%4])
	for index in 13:
		plank(deck,Vector3(-5.46+.264*index,1.40,4.97),Vector3(.247,1.69,.125),boards[index%4])
	var metal := stage.matte(Color("#555f5e"), .72, .12)
	var frame := stage.matte(Color("#392d25"),.92)
	for z in [-4.77,-1.8,1.23,4.56]:
		plank(deck,Vector3(-3.76,3.17,z),Vector3(4.42,.116,.15),frame)
	for j in 21:
		var x := -5.96+j*.203
		var roof_y := 3.37+sin(float(j)/20.*PI)*.40
		var sheet := plank(deck,Vector3(x,roof_y,.17),Vector3(.198,.039,10.5),metal)
		sheet.rotation.z = cos(float(j)/20.*PI)*.27
		plank(deck,Vector3(x-.096,roof_y+.028,.17),Vector3(.026,.037,10.5),metal)
	# Mesa, escabelo e pequenos acessórios de amarração atestam o uso do cais.
	for i in 5:
		plank(deck,Vector3(-4.15+i*.15-.30,table_y-.026,-.67),Vector3(.145,.060,1.08),boards[(i+1)%4])
	for x in [-4.45,-3.85]:
		for z in [-1.10,-.24]:
			plank(deck,Vector3(x,.806,z),Vector3(.083,.556,.081),tar)
	for z in [-3.12,2.18]:
		plank(deck,Vector3(-1.79,.71,z),Vector3(.24,.50,.26),tar)
		plank(deck,Vector3(-1.79,.94,z),Vector3(.36,.077,.28),metal)
	var box := stage.matte(Color("#6b4b31"),.94)
	plank(deck,Vector3(-5.17,.74,2.4),Vector3(.55,.40,.72),box)
	plank(deck,Vector3(-5.16,.958,2.4),Vector3(.58,.055,.74),boards[2])
	var docklamp := stage.matte(Color("#e7b674"),.52)
	docklamp.emission_enabled = true
	docklamp.emission = Color("#ffd292")
	docklamp.emission_energy_multiplier = .75
	plank(deck,Vector3(-4.55,2.71,-.69),Vector3(.10,.16,.11),docklamp)
	plank(deck,Vector3(-4.55,2.81,-.69),Vector3(.19,.058,.18),metal)
	plank(deck,Vector3(-4.55,2.60,-.69),Vector3(.15,.069,.17),metal)
	deck.add_child(lamp)
	lamp.position = Vector3(-4.50,2.58,-.62)
	lamp.light_color = Color("#ffc57d")
	lamp.light_energy = 1.35
	lamp.omni_range = 5.1
	deck.add_child(chart)
	chart.position = Vector3(-4.10,table_y+.011,-.66)
	var front := stage.make_sheet(CHART,Vector2(.55,.405),chart)
	var back := stage.make_sheet(REVERSE,Vector2(.55,.405),chart)
	for face in [front,back]:
		face.mesh.material.cull_mode = BaseMaterial3D.CULL_BACK
	back.rotation.y = PI
	back.position.z = -.001
	deck.add_child(key)
	var brass := stage.matte(Color("#ae8051"),.47,.56)
	var bow := TorusMesh.new()
	bow.inner_radius = .015
	bow.outer_radius = .025
	bow.rings = 24
	bow.ring_segments = 11
	bow.material = brass
	stage.mesh_node(bow,key,Vector3(.007,.004,.018))
	plank(key,Vector3(.008,.004,-.020),Vector3(.020,.008,.066),brass)
	plank(key,Vector3(.025,.004,-.041),Vector3(.015,.008,.014),brass)
	plank(key,Vector3(.030,.004,-.054),Vector3(.022,.008,.011),brass)
	plank(key,Vector3(.042,.002,.063),Vector3(.083,.005,.025),stage.matte(Color("#81534c"),.92))
	var leaves := stage.matte(Color("#c2c3a1"), .93)
	leaves.albedo_texture = PALM_COLOR
	leaves.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	leaves.alpha_scissor_threshold = .48
	leaves.cull_mode = BaseMaterial3D.CULL_DISABLED
	round_form(deck,Vector3(-18.1,-.61,10.),Vector3(28.9,3.35,25.),Color("#465348"))
	for i in 11:
		var palm := PALM.instantiate() as Node3D
		deck.add_child(palm)
		palm.position = Vector3(-19-i*4.1,-.38,15.+sin(i*1.7)*13.)
		palm.rotation.y = i*.9
		palm.scale *= 1.12+sin(i)*.44
		if palm is MeshInstance3D:
			palm.material_override = leaves
		for mesh in palm.find_children("*","MeshInstance3D",true,false):
			mesh.material_override = leaves
		var hummock := round_form(deck,Vector3(-19-i*4.1,-1.0,15.+sin(i*1.7)*13.),Vector3(11.,2.86,8.),Color("#3c4540"))
		hummock.rotation.y = i*.64


func create_actors() -> void:
	iara = Iara.instantiate()
	deck.add_child(iara)
	iara.position = Vector3(-4.51,.54,-1.47)
	iara.rotation.y = .13
	iara_body = iara.find_child("CorpoCinematico",true,false)
	arthur = Arthur.new()
	arthur.name = "ArthurCais"
	deck.add_child(arthur)
	arthur.position = Vector3(-4.16,.54,.087)
	arthur.rotation.y = PI+.22


func batch_dock() -> void:
	var surfaces: Dictionary[Material, SurfaceTool] = {}
	for child in deck.get_children():
		var piece := child as MeshInstance3D
		if piece == null or not piece.mesh is BoxMesh:
			continue
		var material := piece.mesh.surface_get_material(0)
		if not surfaces.has(material):
			var surface := SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			surfaces[material] = surface
		surfaces[material].append_from(piece.mesh,0,piece.transform)
		deck.remove_child(piece)
		piece.queue_free()
	for material in surfaces:
		var surface := surfaces[material]
		surface.set_material(material)
		stage.mesh_node(surface.commit(),deck,Vector3.ZERO)


func animate_actor(model: MeshInstance3D, gesture: float, voice: float) -> void:
	model.set_blend_shape_value(model.find_blend_shape_by_name("Gesto"),clampf(gesture,0.,1.))
	model.set_blend_shape_value(model.find_blend_shape_by_name("Fala"),voice)


func render_frame(time: float, shot: String, who: String, turn_chart: float, push_key: float,
		leaving: float, voice := 0., gestures := Vector2.ZERO, reaches := Vector2.ZERO, arthur_gesture := -1., beats := Vector2.ZERO) -> void:
	stage.boat.position = Vector3(leaving*.66,.18+sin(time*1.14)*.024,-leaving*1.6)
	stage.boat.rotation.z = sin(time*.94)*.016
	stage.set_weather(time,.04,0.,0.)
	stage.sky_material.set_shader_parameter("dawn",.57)
	stage.sunlight.light_energy = .88
	stage.sunlight.light_color = Color("#ffd8aa")
	stage.environment.ambient_light_energy = .43
	stage.environment.ambient_light_color = Color("#aebacf")
	stage.environment.fog_density = .0092
	lamp.light_energy = 1.25+.035*sin(time*8.)
	# Reações visíveis de Iara durante a fala de Arthur e nos seus próprios gestos.
	var iara_voice := voice if who == "Iara" else 0.
	var listening := .023 + .012*sin(time*1.56)
	animate_actor(iara_body, listening + gestures.x*.40 + .06*reaches.y, iara_voice)
	iara.rotation.z = gestures.x*.014-.013*reaches.x
	iara.rotation.y = .13 + .039*sin(time*.72)*(.9 if who == "Arthur" else .43)
	var arthur_voice := voice if who == "Arthur" else 0.
	arthur.visible = shot != "partida"
	if shot == "pensativo":
		arthur.perform("CaisPensativo", beats.x, arthur_voice)
	elif shot == "recolhe_chave":
		arthur.perform("CaisChave", beats.y, arthur_voice)
	elif arthur_gesture >= 0.:
		arthur.perform("CaisFala", arthur_gesture, arthur_voice)
	elif arthur.visible:
		arthur.perform("Cais", time, arthur_voice, false, true)
	chart.rotation = Vector3(-PI*.5 + turn_chart*PI,0.,-.125)
	chart.position.y = table_y+.015+sin(turn_chart*PI)*.218
	key.position = Vector3(-4.04-.083*push_key,table_y+.014,-1.02+.668*push_key)
	key.rotation = Vector3(0., .23+push_key*1.15, 0.)
	key.visible = leaving<.10
	if shot == "recolhe_chave":
		var pickup_weight := smoothstep(.56,.81,beats.y)
		var fingers := (arthur.landmark("finger1-2.R")+arthur.landmark("finger2-2.R"))*.5
		key.position = key.position.lerp(deck.to_local(fingers),pickup_weight)
		key.rotation.x = -.84*pickup_weight
	pose_prop_hand(shot, reaches)
	stage.actor.visible = shot == "partida"
	if stage.actor.visible:
		stage.actor.perform("BarcoCalmo", time, 0., true, true)
	var origin := Vector3(6.51+time*.14,2.83,-7.72+time*.19)
	var target := Vector3(-2.81,1.13,-1.4)
	var fov := 58.
	match shot:
		"iara":
			origin=Vector3(-2.62,2.12,-.24)
			target=Vector3(-4.48,1.81,-1.45)
			fov=51.
		"arthur":
			origin=Vector3(-3.14,2.09,-1.20)
			target=Vector3(-4.14,1.94,.10)
			fov=47.
		"dois":
			origin=Vector3(-2.11,2.23,-.68)
			target=Vector3(-4.49,1.65,-.60)
			fov=64.
		"carta":
			origin=Vector3(-3.76,2.12,-.31)
			target=Vector3(-4.08,1.10,-.63)
			fov=47.
		"pensativo":
			var drift := smoothstep(0.,6.,beats.x)
			origin=Vector3(-2.57-.28*drift,1.94-.03*drift,-.85-.28*drift)
			target=Vector3(-4.12,1.60,-.23)
			fov=48.
		"chave":
			origin=Vector3(-3.46,1.52,-.36)
			target=Vector3(-4.11,1.06,key.position.z)
			fov=38.
		"recolhe_chave":
			origin=Vector3(-3.11,1.71,-.56)
			target=Vector3(-4.09,1.24,-.19)
			fov=48.
		"partida":
			origin=Vector3(-1.62,1.41,2.08)
			target=Vector3(.18+leaving*.7,.44,-1.34-leaving*1.1)
			fov=56.
	if shot not in ["carta", "chave"]:
		origin+=Vector3(sin(time*.29)*.012,cos(time*.24)*.008,sin(time*.20)*.009)
	stage.camera.global_position = origin
	stage.camera.look_at(target)
	stage.camera.fov=fov


func pose_prop_hand(shot: String, reaches: Vector2) -> void:
	var reach := reaches.x if shot == "carta" else reaches.y if shot == "chave" else 0.
	prop_arm.visible = reach > .015
	if not prop_arm.visible:
		return
	var shoulder := Vector3(-4.36, 1.70, -1.48)
	var elbow := Vector3(-4.31, 1.36, -1.17).lerp(Vector3(-4.14, 1.28, -.94), reach)
	var contact := key.position + Vector3(.011, .031, -.019)
	if shot == "carta":
		contact = deck.to_local(chart.to_global(Vector3(.23, -.12, .018)))
	var aim := (contact - elbow).normalized()
	var rest := Vector3(-4.39, 1.30, -1.36)
	var wrist := rest.lerp(contact - aim*.146, reach)
	prop_arm.set_prop_arm(shoulder, elbow, wrist, aim)
