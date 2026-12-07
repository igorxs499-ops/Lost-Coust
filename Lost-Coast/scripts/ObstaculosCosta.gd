extends Node3D
## Pedras, raízes, caixotes e o afloramento na parte seca da Enseada.

const Beach := preload("res://scripts/Beach.gd")
const Planting := preload("res://scripts/VegetacaoCosta.gd")
const Ocean := preload("res://scripts/Ocean.gd")


func setup(beach: Beach, planting: Planting) -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("#73675b")
	stone.roughness = .93
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#584736")
	wood.roughness = .94
	for site: Vector3 in [
			Vector3(-21.5, 19.4, .18), Vector3(-15.9, 17.8, .23), Vector3(-10.2, 20.1, .16),
			Vector3(-7.5, 20.9, .13), Vector3(5.6, 17.2, .18), Vector3(17.7, 22.0, .20)]:
		var point := Vector2(site.x, Beach.shore_offset(site.x) + site.y)
		var floor_y := beach.surface(point)
		if floor_y < Ocean.LEVEL + .77:
			continue
		build_stone(Vector3(point.x, floor_y, point.y), site.z, stone)
	for index in range(4, planting.palms.plants.size(), 4):
		var palm := planting.palms.plants[index].pose
		var along := palm.basis.z.slide(Vector3.UP).normalized()
		var center := palm.origin + along * .38
		var point := Vector2(center.x, center.z)
		var floor_y := beach.surface(point)
		if floor_y < Ocean.LEVEL + .77:
			continue
		var root := CapsuleMesh.new()
		root.height = .68
		root.radius = .058
		root.radial_segments = 8
		root.rings = 3
		root.material = wood
		var shape := CapsuleShape3D.new()
		shape.height = root.height
		shape.radius = root.radius
		var a := beach.surface(point - Vector2(along.x, along.z) * .25)
		var b := beach.surface(point + Vector2(along.x, along.z) * .25)
		along.y = (b - a) / .50
		var rotation := Basis(Quaternion(Vector3.UP, along.normalized()))
		add_obstacle("RaizExposta", Vector3(center.x, floor_y + .026, center.z), rotation, root, shape)
	for site: Vector3 in [Vector3(-11.4, 12.0, .19), Vector3(-8.8, 13.8, .53), Vector3(-13.9, 16.1, .79)]:
		var point := Vector2(site.x, Beach.shore_offset(site.x) + site.y)
		var floor_y := beach.surface(point)
		if floor_y >= Ocean.LEVEL + .85:
			build_crate(Vector3(point.x, floor_y, point.y), site.z)

	var cliff := Vector2(8.0, Beach.shore_offset(8.0) + 19.4)
	var rock_floor := beach.surface(cliff)
	if rock_floor >= Ocean.LEVEL + .85:
		build_climbing_rock(Vector3(cliff.x, rock_floor, cliff.y))


func build_climbing_rock(point: Vector3) -> void:
	var rock := StaticBody3D.new()
	rock.name = "AfloramentoCosteiro"
	rock.position = point
	rock.collision_layer = 1
	rock.collision_mask = 0
	var rules := [
		[-.23, 2.46, 1.76, -.735, 1.04],
		[.29, .44, 1.68, -.902, -.57],
		[.68, .83, 1.61, -.905, -.56],
		[1.08, 1.24, 1.56, -.903, -.55],
		[1.56, 1.71, 1.45, -.900, -.55],
		[1.94, 2.08, 1.37, -.896, -.55],
	]
	var colors := ["#786955", "#827262", "#91806c", "#807160", "#948370", "#a2917a"]
	for index in rules.size():
		var slab: Array = rules[index]
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(colors[index])
		material.roughness = .96
		add_rock_stratum(rock, slab[0], slab[1], slab[2], slab[3], slab[4], material)
	add_child(rock)


func add_rock_stratum(rock: StaticBody3D, bottom: float, top: float, half: float, front: float,
		back: float, material: Material) -> void:
	var outline := PackedVector2Array([
		Vector2(-half + .23, front), Vector2(half - .31, front),
		Vector2(half, front + .24), Vector2(half - .075, back - .15),
		Vector2(half - .35, back), Vector2(-half + .28, back - .04),
		Vector2(-half, back - .31), Vector2(-half + .045, front + .31),
	])
	var points := PackedVector3Array()
	for height: float in [bottom, top]:
		for point in outline:
			var base := .972 if height == bottom else 1.0
			points.append(Vector3(point.x * base, height, point.y))
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var collider := CollisionShape3D.new()
	collider.shape = hull
	rock.add_child(collider)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	var count := outline.size()
	for index in range(1, count - 1):
		for vertex: int in [count, count + index, count + index + 1, 0, index + 1, index]:
			surface.add_vertex(points[vertex])
	for index in count:
		var next := (index + 1) % count
		for vertex: int in [index, next, count + index, next, count + next, count + index]:
			surface.add_vertex(points[vertex])
	surface.generate_normals()
	var visible := MeshInstance3D.new()
	visible.mesh = surface.commit()
	rock.add_child(visible)


func build_crate(point: Vector3, height: float) -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#735a40")
	wood.roughness = .88
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color("#8a6d4d")
	trim.roughness = .94
	var size := Vector3(1.06 if height > .65 else .87, height, .49)
	var shape := BoxShape3D.new()
	shape.size = size
	var body := StaticBody3D.new()
	body.name = "CaixoteDeCarga"
	body.set_meta(&"impact_surface", &"wood")
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = point + Vector3.UP * (height * .5 - .045)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	board(body, Vector3.ZERO, size - Vector3(.012, .012, .012), wood)
	for side: float in [-1.0, 1.0]:
		for rail: float in [-.315, .315]:
			board(body, Vector3(rail * size.x, .0, side * (size.z * .5 - .006)),
					Vector3(.067, height - .014, .012), trim)
	for strip: float in [-.32, 0.0, .32]:
		board(body, Vector3(strip * size.x, height * .5 - .009, 0.0),
				Vector3(.064, .018, size.z - .014), trim)
	add_child(body, true)


func board(body: Node3D, point: Vector3, size: Vector3, material: Material) -> void:
	var form := BoxMesh.new()
	form.size = size
	form.material = material
	var mesh := MeshInstance3D.new()
	mesh.mesh = form
	mesh.position = point
	body.add_child(mesh)


func build_stone(point: Vector3, exposed_height: float, material: Material) -> void:
	var form := SphereMesh.new()
	form.radius = 1.0
	form.height = 2.0
	form.radial_segments = 9
	form.rings = 5
	var data := form.get_mesh_arrays()
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	for index in vertices.size():
		var p := vertices[index]
		var profile := 1.0 + .12 * sin(p.x * 7.1 + p.z * 3.5) * cos(p.y * 4.9)
		vertices[index] = p * Vector3(.22, exposed_height, .16) * profile
	data[Mesh.ARRAY_VERTEX] = vertices
	var stone := ArrayMesh.new()
	stone.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	stone.surface_set_material(0, material)
	add_obstacle("PedraBaixa", point - Vector3.UP * .015, Basis(Vector3.UP, point.x), stone,
			stone.create_convex_shape())


func add_obstacle(label: String, position_on_coast: Vector3, orientation: Basis, mesh: Mesh, shape: Shape3D) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.set_meta(&"impact_surface", &"wood" if label == "RaizExposta" else &"rock")
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = Transform3D(orientation, position_on_coast)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	var visible_mesh := MeshInstance3D.new()
	visible_mesh.mesh = mesh
	body.add_child(visible_mesh)
	add_child(body, true)
