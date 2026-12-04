extends Node3D

const Beach := preload("res://scripts/Beach.gd")
const Plants := preload("res://scripts/VegetacaoCosta.gd")
const Wreck := preload("res://camp/scenes/Derelict.tscn")
const Actor := preload("res://scripts/ArthurPrologo.gd")
const Vessel := preload("res://assets/prologo/barco-avo.glb")
const Stork := preload("res://assets/prologo/cegonha.glb")
const Luggage := preload("res://camp/models/mala.glb")
const Lightning := preload("res://scripts/CoastLightning.gd")
const Rain := preload("res://camp/scenes/ChuvaCosteira.tscn")
const MAP := preload("res://assets/prologo/carta.webp")
const PAPER := preload("res://assets/prologo/jornal.webp")

var camera := Camera3D.new()
var boat := Node3D.new()
var bow: Node3D
var stern: Node3D
var actor: Actor
var shards: Array[Node3D] = []
var luggage: Node3D
var paper: Node3D
var flock := Node3D.new()
var birds: Array[Node3D] = []
var left_wings: Array[Node3D] = []
var right_wings: Array[Node3D] = []
var sunlight := DirectionalLight3D.new()
var lantern := OmniLight3D.new()
var lightning := Lightning.new()
var sea := MeshInstance3D.new()
var sea_material := ShaderMaterial.new()
var sky_material := ShaderMaterial.new()
var wood: Array[ShaderMaterial] = []
var environment := Environment.new()
var rain: GPUParticles3D
var shore: Node3D
var shore_wreck: Node3D
var shore_beach: Beach
var misty := true


func prepare() -> void:
	camera.far = 1000.
	camera.near = .055
	add_child(camera)
	camera.make_current()
	build_environment()
	build_sea()
	build_boat()
	build_birds()
	rain = Rain.instantiate()
	rain.amount = 640
	add_child(rain)
	var drop := rain.draw_pass_1.duplicate() as QuadMesh
	drop.size = Vector2(.008, .48)
	rain.draw_pass_1 = drop
	var fall := rain.process_material.duplicate() as ParticleProcessMaterial
	fall.direction = Vector3(.5, -.84, .23)
	rain.process_material = fall
	add_child(lightning)
	lightning.rng.seed = 7096
	# A trilha contínua já inclui os trovões nos instantes em que aparecem.
	lightning.thunder.volume_db = -80.
	get_viewport().scaling_3d_scale = 1.0


func build_environment() -> void:
	sky_material.shader = preload("res://shaders/travessia_ceu.gdshader")
	var sky := Sky.new()
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = true
	environment.fog_sky_affect = 0.
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	sunlight.shadow_enabled = true
	sunlight.directional_shadow_max_distance = 31.
	sunlight.shadow_normal_bias = .54
	add_child(sunlight)
	sunlight.rotation_degrees = Vector3(-37., -42., 0.)


func build_sea() -> void:
	var positions := PackedFloat32Array()
	var reach := 27.
	var size := .85
	for i in 15:
		reach += size
		positions.push_back(-reach)
		size *= 1.46
	positions.reverse()
	for i in range(-50, 51):
		positions.push_back(i * .54)
	reach = 27.
	size = .85
	for i in 15:
		reach += size
		positions.push_back(reach)
		size *= 1.46
	var width := positions.size()
	var points := PackedVector3Array()
	var faces := PackedInt32Array()
	for z in width:
		for x in width:
			points.push_back(Vector3(positions[x], 0., positions[z]))
			if x < width - 1 and z < width - 1:
				var i := z * width + x
				faces.append_array([i, i+1, i+width, i+width, i+1, i+width+1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	sea.mesh = mesh
	sea.custom_aabb = AABB(Vector3(-800,-4,-800), Vector3(1600,8,1600))
	sea_material.shader = preload("res://shaders/travessia_mar.gdshader")
	sea.material_override = sea_material
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)


func build_boat() -> void:
	add_child(boat)
	var hull := Vessel.instantiate()
	boat.add_child(hull)
	stern = hull.find_child("Popa", true, false)
	bow = hull.find_child("Proa", true, false)
	var cache: Dictionary[String, ShaderMaterial] = {}
	for node in hull.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var source := mesh.mesh.surface_get_material(0) as StandardMaterial3D
		var token := source.resource_name
		if token not in ["Ferro oxidado", "Cabo de sisal"]:
			if not cache.has(token):
				var grain := ShaderMaterial.new()
				grain.shader = preload("res://shaders/travessia_madeira.gdshader")
				grain.set_shader_parameter("base_color", source.albedo_color)
				grain.set_shader_parameter("painted", 1.0 if token in ["Verde naval","Faixa osso","Piche"] else .18)
				cache[token] = grain
				wood.append(grain)
			mesh.material_override = cache[token]
		if mesh.name.begins_with("Lascas"):
			shards.append(mesh)
			mesh.hide()
	actor = Actor.new()
	actor.name = "ArthurEmbarcado"
	stern.add_child(actor)
	actor.position = Vector3(-.20, -.11, 2.07)
	actor.rotation.y = PI
	var bench := BoxMesh.new()
	bench.size = Vector3(1.45, .074, .40)
	bench.material = wood[0]
	mesh_node(bench, stern, actor.position + Vector3(0., .422, .29))
	var beam := BoxMesh.new()
	beam.size = Vector3(.092, .39, .24)
	beam.material = bench.material
	for offset in [-.60, .60]:
		mesh_node(beam, stern, actor.position + Vector3(offset, .21, .29))
	luggage = Luggage.instantiate()
	stern.add_child(luggage)
	luggage.position = Vector3(.35, .103, 1.57)
	luggage.rotation.y = .32
	var stand := BoxMesh.new()
	stand.size = Vector3(.69,.190,.464)
	stand.material = bench.material
	var stand_mesh := mesh_node(stand,stern,luggage.position-Vector3.UP*.095)
	stand_mesh.rotation.y = luggage.rotation.y
	var chart := make_sheet(MAP, Vector2(.62,.46), bow)
	chart.position = Vector3(.03,.580,-3.67)
	chart.rotation_degrees = Vector3(-90., 0., -11.)
	var pan := TorusMesh.new()
	pan.inner_radius = .104
	pan.outer_radius = .147
	pan.rings = 26
	pan.ring_segments = 12
	pan.material = matte(Color("#303839"), .46, .50)
	var tray := mesh_node(pan, bow, Vector3(.45,.588,-3.59))
	tray.scale.y = .28
	var base := CylinderMesh.new()
	base.height = .022
	base.radial_segments = 24
	base.top_radius = .125
	base.bottom_radius = .105
	base.material = pan.material
	mesh_node(base,bow,Vector3(.45,.575,-3.59))
	var rock := SphereMesh.new()
	rock.radial_segments = 9
	rock.rings = 4
	rock.material = matte(Color("#746652"), .91)
	for i in 6:
		var pebble := mesh_node(rock, bow, Vector3(.45+sin(i*2.3)*.058, .593, -3.59+cos(i*1.9)*.057))
		pebble.scale = Vector3(.026,.014,.02)
		pebble.rotation.y = i
	var gold := SphereMesh.new()
	gold.material = matte(Color("#a88b52"), .47, .28)
	mesh_node(gold,bow,Vector3(.43,.599,-3.557)).scale = Vector3(.015,.011,.014)
	var globe := CylinderMesh.new()
	globe.top_radius = .057
	globe.bottom_radius = .065
	globe.height = .135
	var glass := matte(Color("#f4b863"), .36)
	glass.emission_enabled = true
	glass.emission = Color("#f7a653")
	glass.emission_energy_multiplier = .50
	globe.material = glass
	mesh_node(globe, stern, Vector3(.69,.42,1.14))
	var cover := CylinderMesh.new()
	cover.height = .035
	cover.top_radius = .074
	cover.bottom_radius = .074
	cover.material = matte(Color("#3d372a"), .82, .32)
	mesh_node(cover,stern,Vector3(.69,.496,1.14))
	mesh_node(cover,stern,Vector3(.69,.33,1.14))
	stern.add_child(lantern)
	lantern.position = Vector3(.69,.48,1.14)
	lantern.light_color = Color("#ffc173")
	lantern.omni_range = 3.2
	paper = make_sheet(PAPER, Vector2(.48,.37), actor)
	paper.position = Vector3(0., .95, .414)
	paper.rotation = Vector3(-.65, PI, 0.)
	paper.hide()


func make_sheet(texture: Texture2D, dims: Vector2, parent: Node3D) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.orientation = PlaneMesh.FACE_Z
	mesh.size = dims
	var stock := StandardMaterial3D.new()
	stock.albedo_texture = texture
	stock.roughness = .93
	stock.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material = stock
	return mesh_node(mesh,parent,Vector3.ZERO)


func matte(color: Color, roughness: float, metal := 0.) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = roughness
	paint.metallic = metal
	return paint


func mesh_node(resource: Mesh, parent: Node3D, at: Vector3) -> MeshInstance3D:
	var result := MeshInstance3D.new()
	result.mesh = resource
	parent.add_child(result)
	result.position = at
	return result


func build_birds() -> void:
	add_child(flock)
	for i in 13:
		var bird := Stork.instantiate() as Node3D
		flock.add_child(bird)
		bird.rotation.y = PI
		bird.scale = Vector3.ONE * (.84 + .20 * sin(i * 5.7))
		birds.append(bird)
		left_wings.append(bird.find_child("AlaE", true, false))
		right_wings.append(bird.find_child("AlaD", true, false))
	flock.hide()


func animate_birds(t: float, forward: float) -> void:
	flock.visible = t >= 18.0 and t < 26.0
	if not flock.visible:
		return
	for i in birds.size():
		var pair := 1.0 if i % 2 == 0 else -1.0
		var flight := (t-18.0)*8.6-45.0-float(i)*1.33
		var phase := t*4.1+i*.7
		birds[i].position = Vector3(-3.9+(pair*float((i+1)/2))*.89+sin(t*.57+i)*.28,
			4.7+float(i)*.24+.21*sin(phase)*sin(t), forward+flight)
		birds[i].rotation.z = cos(phase*.34)*.105
		left_wings[i].rotation.z = sin(phase)*.72+.09
		right_wings[i].rotation.z = -sin(phase)*.72-.09


func create_shore() -> void:
	if is_instance_valid(shore):
		return
	shore = Node3D.new()
	add_child(shore)
	shore_beach = Beach.new()
	shore.add_child(shore_beach)
	var beach := shore_beach
	var black := Image.create_empty(1, 1, false, Image.FORMAT_R8)
	var quiet := ImageTexture.create_from_image(black)
	beach.sand_material.set_shader_parameter("wet_field", quiet)
	beach.sand_material.set_shader_parameter("root_occlusion", quiet)
	sea_material.set_shader_parameter("beach_bed", beach.texture_map)
	shore_wreck = Wreck.instantiate()
	shore.add_child(shore_wreck)
	var site := Vector2(-16., Beach.shore_offset(-16.) + 4.6)
	shore_wreck.position = Vector3(site.x,beach.surface(site)-.018,site.y)
	shore_wreck.rotation.y = 1.04
	shore_wreck.ground_luggage(beach.surface)
	var planting := Plants.new()
	shore.add_child(planting)
	planting.setup(beach,camera)
	planting.wind_multiplier = .51


func set_weather(t: float, storm: float, dawn: float, flash: float) -> void:
	for material in [sea_material,sky_material]:
		material.set_shader_parameter("film_time",t)
		material.set_shader_parameter("storm",storm)
		material.set_shader_parameter("dawn",dawn)
		material.set_shader_parameter("flash",flash)
	sea_material.set_shader_parameter("vessel",boat.position)
	if dawn < .5:
		sea_material.set_shader_parameter("stern_from_world", stern.global_transform.affine_inverse())
		sea_material.set_shader_parameter("bow_from_world", bow.global_transform.affine_inverse())
	sea_material.set_shader_parameter("wake_enabled",0. if t<5.7 or t>33.6 else 1.-storm*.5)
	for material in wood:
		material.set_shader_parameter("wetness",storm)
	environment.ambient_light_color = Color("#b4bdcc").lerp(Color("#9cafd0"), storm).lerp(Color("#d1c1a9"), dawn)
	environment.ambient_light_energy = lerpf(.76,.62,storm)+flash*.22
	environment.fog_light_color = Color("#9d9e91").lerp(Color("#647788"),storm).lerp(Color("#d6b694"),dawn)
	environment.fog_density = lerpf(.0034,.012,storm)
	sunlight.light_color = Color("#ffe5c5").lerp(Color("#b8c9e8"), storm)
	sunlight.light_energy = lerpf(1.23,.18,storm)-dawn*.07
	lantern.light_energy = .82+storm*.46+.09*sin(t*12.0)
	rain.emitting = storm > .22 and dawn < .5
	rain.amount_ratio = storm
	rain.position = camera.position + Vector3.UP*5.2
