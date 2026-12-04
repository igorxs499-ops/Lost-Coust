extends Node3D

const Coast:= preload("res://scripts/Enseada.gd")
const WATER_LEVEL:= preload("res://scripts/Ocean.gd").LEVEL
const WOOD_SHADER:= preload("res://shaders/madeira_cais.gdshader")

var skiff:= Node3D.new()
var berth: Vector3
var clock:= 0.0
var coast: Coast
var rope_segments: Array[MeshInstance3D] = []
var cleat: Vector3


func assemble(world: Coast) -> void :
	coast = world
	var x:= -9.0
	var shoreline:= Coast.Beach.shore_offset(x)
	var landing:= Vector2(x, shoreline + 3.6)
	var land:= Vector3(landing.x, maxf(2.5, coast.beach.surface(landing) + 0.025), landing.y)
	berth = land + Vector3(-1.48, 0, -7.4)
	berth.y = WATER_LEVEL + 0.17

	var plank_colors:= [Color("#82694f"), Color("#947758"), Color("#a28664"), Color("#8c7256")]
	var boards: Array[ShaderMaterial] = []
	for color: Color in plank_colors:
		boards.append(wood(color, true))
	var timber:= wood(Color("#5d4734"), false)
	var rope:= material(Color("#c3aa85"))
	for step in 38:
		var p:= land + Vector3(0, 0, - step * 0.215)
		p.y += 0.014 * sin(step * 4.0)
		var board:= box(self, p, Vector3(1.78 + 0.055 * sin(step), 0.082, 0.2), boards[step % 4])
		board.rotation.y = 0.021 * sin(step * 7.3)
	for side in [ - 0.69, 0.69]:
		box(self, land + Vector3(side, - 0.13, -3.95), Vector3(0.13, 0.18, 8.2), timber)
		for step in [0.0, 1.8, 3.8, 5.8, 7.75]:
			var p:= land - Vector3( - side, 1.2, step)
			var post:= box(self, p, Vector3(0.16, 2.9, 0.17), timber)
			post.rotation.z = sin(step) * 0.023
			if step > 1.0:
				for wrap in 4:
					box(self, p + Vector3(0, 1.29 + wrap * 0.027, 0), Vector3(0.188, 0.024, 0.193), rope)

	var crate_place:= land + Vector3( - 0.44, 0.32, - 0.52)
	box(self, crate_place, Vector3(0.72, 0.54, 0.55), boards[1])
	for side in [ - 0.24, 0.24]:
		box(self, crate_place + Vector3(side, 0.009, - 0.29), Vector3(0.11, 0.56, 0.048), timber)
		box(self, crate_place + Vector3(side, 0.28, 0), Vector3(0.11, 0.05, 0.58), timber)

	build_beacon(land + Vector3(0.69, 0.26, -7.75))
	batch_dock()

	skiff.name = "BoteDeResgate"
	add_child(skiff)
	skiff.position = berth
	skiff.rotation.y = - 0.12
	build_skiff()
	cleat = land + Vector3( - 0.69, 0.25, -7.75)
	for index in 2:
		rope_segments.append(box(self, cleat, Vector3(0.022, 0.022, 1.0), rope))
	update_rope()


func build_beacon(base: Vector3) -> void :
	var iron:= material(Color("#312b26"))
	var glass:= material(Color("#efb16b"))
	glass.emission_enabled = true
	glass.emission = Color("#f6a74e")
	glass.emission_energy_multiplier = 0.7
	box(self, base + Vector3.UP * 0.37, Vector3(0.105, 0.74, 0.107), iron)
	box(self, base + Vector3.UP * 0.72, Vector3(0.21, 0.062, 0.21), iron)
	box(self, base + Vector3.UP * 0.84, Vector3(0.138, 0.19, 0.138), glass)
	box(self, base + Vector3.UP * 0.955, Vector3(0.216, 0.055, 0.216), iron)
	for x in [ - 0.078, 0.078]:
		for z in [ - 0.078, 0.078]:
			box(self, base + Vector3(x, 0.84, z), Vector3(0.028, 0.215, 0.028), iron)


func batch_dock() -> void :
	var batches: Dictionary[Material, SurfaceTool] = {}
	for child in get_children():
		var part:= child as MeshInstance3D
		var surface:= part.material_override
		if not batches.has(surface):
			var batch:= SurfaceTool.new()
			batch.begin(Mesh.PRIMITIVE_TRIANGLES)
			batches[surface] = batch
		batches[surface].append_from(part.mesh, 0, part.transform)
		remove_child(part)
		part.queue_free()

	for surface in batches:
		var section:= MeshInstance3D.new()
		section.mesh = batches[surface].commit()
		section.material_override = surface
		add_child(section)


func build_skiff() -> void :
	var painted:= material(Color("#a04429"))
	var pale:= material(Color("#dbbb94"))
	var interior:= material(Color("#514c3c"))
	var hull:= SurfaceTool.new()
	hull.begin(Mesh.PRIMITIVE_TRIANGLES)
	var widths:= [0.49, 0.61, 0.62, 0.57, 0.38, 0.035]
	var stations:= [1.55, 0.94, 0.16, - 0.6, -1.28, -1.73]
	var rings: Array[PackedVector3Array] = []
	for i in widths.size():
		var w: float = widths[i]
		var z: float = stations[i]
		var lift:= smoothstep(0.4, 1.7, - z) * 0.23
		rings.append(PackedVector3Array([
			Vector3( - w, 0.43 + lift, z), Vector3( - w * 0.81, 0.13 + lift, z), 
			Vector3(0, - 0.19 + lift, z), Vector3(w * 0.81, 0.13 + lift, z), 
			Vector3(w, 0.43 + lift, z)
		]))
	for i in rings.size() - 1:
		for j in 4:
			var a:= rings[i][j]
			var b:= rings[i][j + 1]
			var c:= rings[i + 1][j]
			var d:= rings[i + 1][j + 1]
			for vertex in [a, c, d, a, d, b]:
				hull.add_vertex(vertex)
		for side in [0, 4]:
			segment(rings[i][side], rings[i + 1][side], 0.043, pale, skiff)
	for i in 3:
		for point in [rings[0][0], rings[0][i + 1], rings[0][i + 2]]:
			hull.add_vertex(point)
	hull.generate_normals()
	var body:= MeshInstance3D.new()
	body.mesh = hull.commit()
	body.material_override = painted
	skiff.add_child(body)
	box(skiff, Vector3(0, 0.258, 0.19), Vector3(0.79, 0.09, 2.37), interior)
	for z in [ - 0.65, 0.22, 1.13]:
		box(skiff, Vector3(0, 0.36, z), Vector3(0.98, 0.074, 0.23), pale)
	box(skiff, Vector3(0, 0.34, 1.63), Vector3(0.31, 0.42, 0.25), interior)


func segment(from: Vector3, to: Vector3, width: float, surface: Material, parent: Node3D) -> void :
	var line:= box(parent, (from + to) * 0.5, Vector3(width, width, from.distance_to(to)), surface)
	line.look_at(parent.to_global(to), Vector3.UP)


func box(parent: Node3D, point: Vector3, size: Vector3, surface: Material) -> MeshInstance3D:
	var mesh:= BoxMesh.new()
	mesh.size = size
	var node:= MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = surface
	parent.add_child(node)
	node.position = point
	return node


func material(color: Color) -> StandardMaterial3D:
	var surface:= StandardMaterial3D.new()
	surface.albedo_color = color
	surface.roughness = 0.92
	surface.cull_mode = BaseMaterial3D.CULL_DISABLED
	return surface


func wood(color: Color, along_x: bool) -> ShaderMaterial:
	var surface:= ShaderMaterial.new()
	surface.shader = WOOD_SHADER
	surface.set_shader_parameter("wood_color", color)
	surface.set_shader_parameter("grain_along_x", along_x)
	return surface


func update_rope() -> void :
	var bow:= to_local(skiff.to_global(Vector3(0.4, 0.44, - 0.67)))
	var sag:= cleat.lerp(bow, 0.51) - Vector3.UP * 0.13
	var points:= [cleat, sag, bow]
	for i in rope_segments.size():
		var piece:= rope_segments[i]
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		piece.position = a.lerp(b, 0.5)
		piece.scale = Vector3.ONE
		piece.look_at(to_global(b), Vector3.UP)
		piece.scale.z = a.distance_to(b)


func _process(delta: float) -> void :
	clock += delta
	var tide:= coast.ocean.surface(Vector2(berth.x, berth.z))
	var water_lift:= clampf(tide - WATER_LEVEL, - 0.09, 0.24)
	var target:= berth.y + water_lift + 0.02 * sin(clock * 1.56)
	skiff.position.y = lerpf(skiff.position.y, target, 1.0 - exp(-4.2 * delta))
	skiff.rotation.z = 0.042 * sin(clock * 1.2)
	skiff.rotation.x = 0.031 * cos(clock * 1.7)
	update_rope()
