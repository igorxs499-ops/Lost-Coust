extends Node3D

const Beach := preload("res://scripts/Beach.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const Seabed := preload("res://scripts/FundoDoMar.gd")
const WaterReflection := preload("res://scripts/ReflexoCosteiro.gd")
const MATERIAL := preload("res://shaders/vida_do_fundo.gdshader")
const CELL := 20.0
const RADIUS := 2
const UPDATE_INTERVAL := .12

var beach: Beach
var camera: Camera3D
var cells: Dictionary[Vector2i, Node3D] = {}
var refresh: Dictionary[Vector2i, bool] = {}
var stone: Mesh
var frond: Mesh
var random := RandomNumberGenerator.new()
var elapsed := 0.0


func setup(ground: Beach, view: Camera3D) -> void:
	beach = ground
	camera = view
	stone = build_stone()
	frond = build_fronds()
	beach.relief_updated.connect(on_sand_changed)


func _process(delta: float) -> void:
	if camera == null:
		return
	visible = get_viewport().get_camera_3d() == camera and camera.global_position.y < Ocean.LEVEL + .45
	if not visible:
		return
	elapsed += delta
	if elapsed < UPDATE_INTERVAL:
		return
	elapsed = 0.0
	var location := camera.global_position
	var center := tile_at(Vector2(location.x, location.z))
	var requested: Array[Vector2i] = []
	for z in range(-RADIUS, RADIUS + 1):
		for x in range(-RADIUS, RADIUS + 1):
			var key := center + Vector2i(x, z)
			var middle := (Vector2(key) + Vector2.ONE * .5) * CELL
			if maxf(absf(middle.x), absf(middle.y)) > Seabed.LIMIT + CELL * .5:
				continue
			if absf(location.y - beach.surface(middle)) <= 42.0:
				requested.append(key)
	for key in cells.keys():
		var dirty := refresh.erase(key)
		if not requested.has(key) or dirty:
			cells[key].queue_free()
			cells.erase(key)
	requested.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(center) < b.distance_squared_to(center))
	var made := 0
	for key in requested:
		if not cells.has(key):
			fill(key)
			made += 1
			if made >= 3:
				break


func tile_at(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL).floor())


func on_sand_changed(samples: Dictionary[Vector2i, bool]) -> void:
	for point in samples:
		var world := beach.world_point(Beach.ORIGIN + Vector2(point) * Beach.CELL)
		var tile := tile_at(world)
		for z in range(-1, 2):
			for x in range(-1, 2):
				var neighbor := tile + Vector2i(x, z)
				if cells.has(neighbor):
					refresh[neighbor] = true


func fill(key: Vector2i) -> void:
	random.seed = key.x * 73856093 ^ key.y * 19349663 ^ 9239041
	var origin := Vector2(key) * CELL
	var section := Node3D.new()
	add_child(section)
	cells[key] = section
	var center_height := beach.surface(origin + Vector2.ONE * (CELL * .5))
	section.position = Vector3(origin.x, center_height, origin.y)
	var rocks: Array[Transform3D] = []
	var blades: Array[Transform3D] = []
	for cluster in 12:
		var center := cluster_point()
		var size := random.randf_range(.22, .86)
		for i in random.randi_range(3, 7):
			var point := center + scattered(3.1)
			var floor_y := beach.surface(origin + point)
			if can_place(origin + point, floor_y) and floor_y < Ocean.LEVEL - .68:
				var radius := size if i == 0 else random.randf_range(.065, size * .74)
				var scale := Vector3(radius, radius * random.randf_range(.28, .67), radius * random.randf_range(.65, 1.21))
				rocks.append(pose(point, floor_y - center_height + scale.y * .19, scale))
	for cluster in 7:
		var center := cluster_point()
		var column := Ocean.LEVEL - beach.surface(origin + center)
		if column < 1.15 or column > 31.0:
			continue
		var tall := column > 4.0 and cluster % 3 == 0
		var height := random.randf_range(.86, 2.12) if tall else random.randf_range(.20, .66)
		height *= 1.0 - .48 * smoothstep(17.0, 31.0, column)
		for i in random.randi_range(8, 17):
			var point := center + scattered(4.1 if tall else 2.75)
			var floor_y := beach.surface(origin + point)
			if can_place(origin + point, floor_y) and Ocean.LEVEL - floor_y > minf(.65, height * 1.25):
				var stem := height * random.randf_range(.61, 1.17)
				var width := minf(.52, stem * .78) * random.randf_range(.62, 1.22)
				blades.append(pose(point, floor_y - center_height - .025, Vector3(width, stem, width)))
	batch(section, "Pedras", stone, rocks)
	batch(section, "Algas", frond, blades)


func cluster_point() -> Vector2:
	return Vector2(random.randf_range(0., CELL), random.randf_range(0., CELL))


func scattered(radius: float) -> Vector2:
	return Vector2.from_angle(random.randf_range(0.0, TAU)) * (radius * sqrt(random.randf()))


func can_place(point: Vector2, floor_y: float) -> bool:
	return maxf(absf(point.x), absf(point.y)) < Seabed.LIMIT - .32 and floor_y < Ocean.LEVEL


func pose(point: Vector2, y: float, scale: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, random.randf_range(0., TAU)).scaled_local(scale), Vector3(point.x, y, point.y))


func batch(parent: Node3D, label: String, mesh: Mesh, poses: Array[Transform3D]) -> void:
	if poses.is_empty():
		return
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_custom_data = true
	instances.mesh = mesh
	instances.instance_count = poses.size()
	for i in poses.size():
		instances.set_instance_transform(i, poses[i])
		instances.set_instance_custom_data(i, Color(random.randf(), random.randf(), random.randf()))
	var node := MultiMeshInstance3D.new()
	node.layers = WaterReflection.SKIP_REFLECTION
	node.name = label
	node.multimesh = instances
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = .5
	node.visibility_range_end = 60.0 if label == "Pedras" else 48.0
	node.visibility_range_end_margin = 5.0
	parent.add_child(node)


func build_stone() -> ArrayMesh:
	var form := SphereMesh.new()
	form.radius = 1.0
	form.height = 2.0
	form.radial_segments = 9
	form.rings = 5
	var data := form.get_mesh_arrays()
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var p := vertices[i]
		var variation := 1.0 + .14 * sin(p.x * 7.0 + p.z * 3.4) * cos(p.y * 4.7)
		vertices[i] = Vector3(p.x, p.y * .77 + p.x * .11, p.z) * variation
	data[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	mesh.surface_set_material(0, material(false))
	return mesh


func build_fronds() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for blade in 7:
		var angle := blade * TAU / 7.0
		var direction := Vector3(cos(angle), 0., sin(angle))
		var cross := direction.cross(Vector3.UP)
		var index := blade * 12
		var height := 1.0 - .065 * (blade % 4)
		for row in 6:
			var t := row / 5.0
			var center := Vector3.UP * (height * t) + direction * (t * t * (.45 + .19 * (blade % 3)))
			var width := (.04 + .15 * sin(t * PI)) * (1.0 - .83 * pow(t, 5))
			for edge in [-1., 1.]:
				tool.set_uv(Vector2(edge * .5 + .5, t))
				tool.add_vertex(center + cross * width * edge)
		for row in 5:
			var first := index + row * 2
			for vertex in [first, first + 1, first + 2, first + 2, first + 1, first + 3]:
				tool.add_index(vertex)
	tool.generate_normals()
	tool.set_material(material(true))
	return tool.commit()


func material(plant: bool) -> ShaderMaterial:
	var instance := ShaderMaterial.new()
	instance.shader = MATERIAL
	instance.set_shader_parameter("plant", plant)
	return instance
