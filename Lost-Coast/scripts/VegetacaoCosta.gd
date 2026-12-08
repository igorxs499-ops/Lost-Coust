extends Node3D

const Beach:= preload("res://scripts/Beach.gd")
const WIND_SHADER:= preload("res://shaders/vegetacao_costeira.gdshader")
const PALM_NEAR:= preload("res://assets/vegetacao/coqueiro_perto.glb")
const PALM_FAR:= preload("res://assets/vegetacao/coqueiro_longe.glb")
const BANANA_NEAR:= preload("res://assets/vegetacao/bananeira_perto.glb")
const BANANA_FAR:= preload("res://assets/vegetacao/bananeira_longe.glb")
const PALM_ATLAS:= preload("res://assets/vegetacao/coqueiro_cor.webp")
const PALM_RELIEF:= preload("res://assets/vegetacao/coqueiro_normal.webp")
const BANANA_ATLAS:= preload("res://assets/vegetacao/bananeira_cor.webp")
const BANANA_RELIEF:= preload("res://assets/vegetacao/bananeira_normal.webp")
const NEAR_DISTANCE:= 27.0
const LOD_INTERVAL:= 0.23
const SECTOR_WIDTH:= 80.0
const SECTION_COUNT:= 4
const CONTACT_CELL:= 0.5
const Undergrowth := preload("res://scripts/VegetacaoInterativa.gd")

class Plant:
	var pose: Transform3D
	var variation: Color

class PlantBatch:
	var plants: Array[Plant] = []
	var near_ids:= PackedInt32Array()
	var near: MultiMeshInstance3D
	var far: Array[MultiMeshInstance3D] = []
	var max_near: int

var palms:= PlantBatch.new()
var bananas:= PlantBatch.new()
var terrain: Beach
var camera: Camera3D
var random:= RandomNumberGenerator.new()
var occupied: Array[Vector2] = []
var materials: Array[ShaderMaterial] = []
var wind_direction:= Vector2(0.82, 0.57).normalized()
var wind_multiplier := 1.0
var wind_time:= 0.0
var wind_bend:= Vector2.ZERO
var wind_velocity:= Vector2.ZERO
var elapsed:= 0.0
var current_lod_camera:= Vector3(INF, INF, INF)
var root_occlusion: ImageTexture
var undergrowth: Undergrowth


func setup(ground: Beach, active_camera: Camera3D) -> void :
	terrain = ground
	camera = active_camera
	random.seed = 311208
	palms.max_near = 2
	bananas.max_near = 4
	plant_sites()
	build_batch(palms, "Coqueiros", PALM_NEAR, PALM_FAR, PALM_ATLAS, PALM_RELIEF, false)
	build_batch(bananas, "Bananeiras", BANANA_NEAR, BANANA_FAR, BANANA_ATLAS, BANANA_RELIEF, true)
	refresh_lod(true)
	build_root_occlusion()
	undergrowth = Undergrowth.new()
	undergrowth.name = "CapimEArbustos"
	add_child(undergrowth)
	undergrowth.setup(terrain, camera)


func plant_sites() -> void :


	for index in 27:
		var x:= -123.0 + index * 9.46 + random.randf_range(-2.1, 2.1)
		for attempt in 8:
			var length:= random.randf_range(8.0, 24.0)
			if attempt == 0 and index % 4 == 1:
				length += 5.0
			if plant(palms, Vector2(x, Beach.shore_offset(x) + length), 0.73, 1.18, 5.8):
				break
			x += random.randf_range(-1.3, 1.3)

	for clump in 13:
		var x:= -113.0 + clump * 18.3 + random.randf_range(-4.0, 4.0)
		var inland:= random.randf_range(21.5, 35.5)
		for count in range(3 + (1 if clump % 3 == 0 else 0)):
			for attempt in 7:
				var px:= x + random.randf_range(-5.0, 5.0)
				var p:= Vector2(px, Beach.shore_offset(px) + inland + random.randf_range(-4.4, 4.9))
				if plant(bananas, p, 0.71, 1.31, 2.5):
					break


func plant(batch: PlantBatch, point: Vector2, min_size: float, max_size: float, separation: float) -> bool:
	if absf(point.x) > 130.0 or not terrain.contains(point):
		return false
	var height:= terrain.surface(point)
	if height < 2.17:
		return false
	var dx:= terrain.surface(point + Vector2.RIGHT) - terrain.surface(point - Vector2.RIGHT)
	var dz:= terrain.surface(point + Vector2.DOWN) - terrain.surface(point - Vector2.DOWN)
	if Vector2(dx, dz).length() > 0.99:
		return false
	if point.distance_squared_to(Vector2(-4.0, 10.0)) < 8.0:
		return false
	for other in occupied:
		if point.distance_squared_to(other) < separation * separation:
			return false
	occupied.append(point)
	var specimen:= Plant.new()
	var scale_:= random.randf_range(min_size, max_size)
	var rotation:= Basis(Vector3.UP, random.randf_range(0.0, TAU)).scaled_local(Vector3.ONE * scale_)
	specimen.pose = Transform3D(rotation, Vector3(point.x, height - 0.035, point.y))
	specimen.variation = Color(random.randf(), random.randf(), 0.0, 1.0)
	batch.plants.append(specimen)
	return true


func build_batch(batch: PlantBatch, label: String, near_scene: PackedScene, far_scene: PackedScene, 
		atlas: Texture2D, relief: Texture2D, banana: bool) -> void :
	var detail:= create_material(atlas, relief, banana, true)
	var simple:= create_material(atlas, relief, banana, false)
	batch.near = batch_mesh(label + "Perto", plant_mesh(near_scene), batch.max_near, detail)
	var mesh:= plant_mesh(far_scene)
	var counts:= PackedInt32Array()
	counts.resize(SECTION_COUNT)
	for specimen in batch.plants:
		counts[sector(specimen.pose.origin.x)] += 1

	for i in SECTION_COUNT:
		batch.far.append(batch_mesh(label + "Setor%d" % i, mesh, counts[i], simple))


func plant_mesh(source: PackedScene) -> Mesh:
	var loaded:= source.instantiate()
	var base:= loaded as MeshInstance3D
	if not base:
		base = loaded.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mesh:= base.mesh
	loaded.free()
	return mesh


func create_material(atlas: Texture2D, relief: Texture2D, banana: bool, detailed: bool) -> ShaderMaterial:
	var material:= ShaderMaterial.new()
	material.shader = WIND_SHADER
	material.set_shader_parameter("atlas", atlas)
	material.set_shader_parameter("relief", relief)
	material.set_shader_parameter("banana", banana)
	material.set_shader_parameter("detailed", detailed)
	materials.append(material)
	return material


func batch_mesh(label: String, mesh: Mesh, capacity: int, material: ShaderMaterial) -> MultiMeshInstance3D:
	var multimesh:= MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.instance_count = capacity
	multimesh.visible_instance_count = 0
	var node:= MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = multimesh
	node.material_override = material
	node.extra_cull_margin = 1.5
	add_child(node)
	return node


func sector(x: float) -> int:
	return clampi(floori((x - Beach.ORIGIN.x) / SECTOR_WIDTH), 0, SECTION_COUNT - 1)


func build_root_occlusion() -> void :
	var size:= Vector2i((Beach.END - Beach.ORIGIN) / CONTACT_CELL)
	var image:= Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	for batch: PlantBatch in [palms, bananas]:
		for specimen: Plant in batch.plants:
			var base:= specimen.pose.origin
			var center:= (Vector2(base.x, base.z) - Beach.ORIGIN) / CONTACT_CELL
			var radius:= 1.02 * specimen.pose.basis.x.length() / CONTACT_CELL
			var extent:= ceili(radius)
			var center_pixel:= Vector2i(center.floor())
			for z in range(maxi(0, center_pixel.y - extent), mini(size.y, center_pixel.y + extent + 1)):
				for x in range(maxi(0, center_pixel.x - extent), mini(size.x, center_pixel.x + extent + 1)):
					var distance:= center.distance_to(Vector2(x + 0.5, z + 0.5))
					var strength:= 1.0 - smoothstep(0.0, radius, distance)
					if strength > 0.0:
						image.set_pixel(x, z, Color(maxf(strength, image.get_pixel(x, z).r), 0, 0))
	root_occlusion = ImageTexture.create_from_image(image)
	terrain.sand_material.set_shader_parameter("root_occlusion", root_occlusion)


func refresh_lod(force:= false) -> void :
	var location:= camera.global_position
	if not force and current_lod_camera.distance_squared_to(location) < 0.55:
		return
	current_lod_camera = location
	update_batch(palms, location, force)
	update_batch(bananas, location, force)


func update_batch(batch: PlantBatch, location: Vector3, force: bool) -> void :
	var candidates: Array[Vector2] = []
	for id in batch.plants.size():
		var point:= batch.plants[id].pose.origin
		var distance:= location.distance_squared_to(point)

		var threshold:= NEAR_DISTANCE + (3.0 if batch.near_ids.has(id) else 0.0)
		if distance < threshold * threshold:
			var sticky:= 16.0 if batch.near_ids.has(id) else 0.0
			candidates.append(Vector2(distance - sticky, id))
	candidates.sort_custom( func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var selected:= PackedInt32Array()
	for index in mini(candidates.size(), batch.max_near):
		selected.append(int(candidates[index].y))
	selected.sort()
	if not force and selected == batch.near_ids:
		return
	batch.near_ids = selected
	var near_count:= 0
	var far_counts:= PackedInt32Array()
	far_counts.resize(SECTION_COUNT)
	for id in batch.plants.size():
		var specimen:= batch.plants[id]
		if selected.has(id):
			batch.near.multimesh.set_instance_transform(near_count, specimen.pose)
			batch.near.multimesh.set_instance_custom_data(near_count, specimen.variation)
			near_count += 1
		else:
			var i:= sector(specimen.pose.origin.x)
			batch.far[i].multimesh.set_instance_transform(far_counts[i], specimen.pose)
			batch.far[i].multimesh.set_instance_custom_data(far_counts[i], specimen.variation)
			far_counts[i] += 1
	batch.near.multimesh.visible_instance_count = near_count
	for i in SECTION_COUNT:
		batch.far[i].multimesh.visible_instance_count = far_counts[i]


func _physics_process(delta: float) -> void :
	if not camera:
		return
	wind_time += delta
	var gust:= pow(0.5 + 0.5 * sin(wind_time * 0.81), 2.8)
	var speed:= (5.4 + 4.6 * gust + 0.9 * sin(wind_time * 1.7)) * wind_multiplier
	var strength:= 0.0035 * speed * speed / (1.0 + 0.031 * speed)
	var sideways:= Vector2( - wind_direction.y, wind_direction.x)
	var target:= strength * (wind_direction + sideways * sin(wind_time * 0.98) * 0.2)
	wind_velocity += (11.8 * (target - wind_bend) - 3.95 * wind_velocity) * delta
	wind_bend += wind_velocity * delta
	for material in materials:
		material.set_shader_parameter("wind_bend", wind_bend)
		material.set_shader_parameter("wind_clock", wind_time)
	undergrowth.update(delta, wind_bend, wind_time)
	elapsed += delta
	if elapsed > LOD_INTERVAL:
		elapsed = 0.0
		refresh_lod()
