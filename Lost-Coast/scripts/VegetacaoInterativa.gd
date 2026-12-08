extends Node3D

const Beach := preload("res://scripts/Beach.gd")
const SHADER := preload("res://shaders/vegetacao_interativa.gdshader")
const CELL := 4.0
const NEAR := 24.0
const TIPS := [
	Vector3(.42, .78, .28), Vector3(-.44, .91, .19), Vector3(.34, 1.32, -.24),
	Vector3(-.24, 1.46, -.23), Vector3(.14, 1.10, .43), Vector3(-.11, .69, -.43),
	Vector3(.23, 1.73, .12), Vector3(-.22, 1.21, .38),
]

class Shrub:
	var root: Transform3D
	var scale: float
	var seed: float
	var stiffness: float
	var density: float
	var bend := Vector2.ZERO
	var speed := Vector2.ZERO
	var index: int
	var instances: MultiMesh

var terrain: Beach
var camera: Camera3D
var shrubs: Array[Shrub] = []
var cells: Dictionary[Vector2i, Array] = {}
var grass_cells: Dictionary[Vector2i, Array] = {}
var reacting: Array[Shrub] = []
var moving_grass := PackedVector4Array()
var grass_age := PackedFloat32Array()
var grass_origin := Vector2.INF
var grass_index := 0
var wind := Vector2.ZERO
var clock := 0.0
var lod_timer := 0.0
var grass_near: ShaderMaterial
var grass_far: ShaderMaterial
var shrub_material: ShaderMaterial
var grass_chunks: Array[MultiMeshInstance3D] = []
var grass_high_mesh: Mesh
var grass_low_mesh: Mesh


func setup(ground: Beach, view: Camera3D) -> void:
	terrain = ground
	camera = view
	moving_grass.resize(4)
	grass_age.resize(4)
	grass_near = make_material(false, true)
	grass_far = make_material(false, false)
	shrub_material = make_material(true, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 792011
	build_shrubs(rng)
	build_grass(rng)
	refresh_lod()


func key(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL).floor())


func make_material(shrubs_enabled: bool, detail: bool) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("shrubs", shrubs_enabled)
	material.set_shader_parameter("detailed", detail)
	material.set_shader_parameter("trail", moving_grass)
	return material


func plant_pose(point: Vector2, size: float, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3.ONE * size),
			Vector3(point.x, terrain.surface(point) - .023, point.y))


func build_grass(rng: RandomNumberGenerator) -> void:
	grass_high_mesh = grass_mesh(7)
	grass_low_mesh = grass_mesh(3)
	for sector in 13:
		var center_x := -112.0 + sector * 18.5
		var center := Vector2(center_x, Beach.shore_offset(center_x) + 20.0)
		var poses: Array[Transform3D] = []
		for i in 66:
			var p := center + Vector2(rng.randf_range(-8.0, 8.0), rng.randf_range(-6.4, 9.4))
			if terrain.surface(p) <= 2.28:
				continue
			poses.append(plant_pose(p, rng.randf_range(.57, 1.15), rng.randf_range(0.0, TAU)))
			var cell := key(p)
			if not grass_cells.has(cell):
				grass_cells[cell] = []
			grass_cells[cell].append(p)
		for shrub in shrubs:
			if absf(shrub.root.origin.x - center_x) >= 9.25:
				continue
			var shrub_point := Vector2(shrub.root.origin.x, shrub.root.origin.z)
			for i in 7:
				var p := shrub_point + Vector2.from_angle(rng.randf_range(0.0, TAU)) * rng.randf_range(.36, 1.65)
				if terrain.surface(p) <= 2.28:
					continue
				poses.append(plant_pose(p, rng.randf_range(.63, 1.10), rng.randf_range(0.0, TAU)))
				var cell := key(p)
				if not grass_cells.has(cell):
					grass_cells[cell] = []
				grass_cells[cell].append(p)
		if poses.is_empty():
			continue
		var chunk := batch(grass_low_mesh, poses, grass_far, rng)
		chunk.visibility_range_end = 72.0
		chunk.visibility_range_end_margin = 7.0
		chunk.set_meta("center", Vector3(center.x, terrain.surface(center), center.y))
		grass_chunks.append(chunk)


func build_shrubs(rng: RandomNumberGenerator) -> void:
	var groups: Array[Array] = [[], [], [], []]
	for i in 38:
		var x := -112.0 + i * 6.0 + rng.randf_range(-2.0, 2.0)
		var p := Vector2(x, Beach.shore_offset(x) + rng.randf_range(14.0, 29.0))
		if terrain.surface(p) <= 2.33:
			continue
		var shrub := Shrub.new()
		shrub.scale = rng.randf_range(.63, 1.26)
		shrub.seed = rng.randf()
		shrub.stiffness = rng.randf_range(12.0, 35.0)
		shrub.density = rng.randf_range(.48, .96)
		shrub.root = plant_pose(p, shrub.scale, rng.randf_range(0.0, TAU))
		shrubs.append(shrub)
		groups[mini(floori(i / 10.0), groups.size() - 1)].append(shrub)
		if not cells.has(key(p)):
			cells[key(p)] = []
		cells[key(p)].append(shrub)
	var mesh := shrub_mesh()
	for group in groups:
		if group.is_empty():
			continue
		var poses: Array[Transform3D] = []
		for shrub: Shrub in group:
			poses.append(shrub.root)
		var chunk := batch(mesh, poses, shrub_material, rng)
		chunk.visibility_range_end = 100.0
		chunk.visibility_range_end_margin = 8.0
		for i in group.size():
			var shrub: Shrub = group[i]
			shrub.instances = chunk.multimesh
			shrub.index = i
			publish(shrub)


func batch(mesh: Mesh, poses: Array[Transform3D], material: Material, rng: RandomNumberGenerator) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_custom_data = true
	instances.mesh = mesh
	instances.instance_count = poses.size()
	for i in poses.size():
		instances.set_instance_transform(i, poses[i])
		instances.set_instance_custom_data(i, Color(0.0, 0.0, rng.randf(), 0.0))
	node.multimesh = instances
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = .9
	add_child(node)
	return node


func triangle(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, heights: Vector3, twig := 0.0) -> void:
	var normal := (c - a).cross(b - a).normalized()
	var points := [a, b, c]
	for i in 3:
		tool.set_normal(normal)
		tool.set_uv(Vector2(twig, heights[i]))
		tool.add_vertex(points[i])


func grass_mesh(blades: int) -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in blades:
		var angle := i * 2.39996
		var side := Vector3(cos(angle), 0.0, sin(angle))
		var center := side * (.028 + .013 * i)
		var tip := center + side.cross(Vector3.UP) * (.085 + .016 * i) + Vector3.UP * (.29 + .024 * i)
		var mid := center.lerp(tip, .48)
		triangle(tool, center - side * .023, center + side * .023, mid + side * .014, Vector3(0, 0, .48))
		triangle(tool, center - side * .023, mid + side * .014, mid - side * .014, Vector3(0, .48, .48))
		triangle(tool, mid - side * .014, mid + side * .014, tip, Vector3(.48, .48, 1))
	return tool.commit()


func shrub_mesh() -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in TIPS.size():
		var tip: Vector3 = TIPS[i]
		var axis := tip.normalized()
		var across := axis.cross(Vector3.UP).normalized()
		var middle := tip * .49
		triangle(tool, -across * .017, across * .017, middle + across * .013, Vector3(0, 0, .49), 1.0)
		triangle(tool, -across * .017, middle + across * .013, middle - across * .013, Vector3(0, .49, .49), 1.0)
		triangle(tool, middle - across * .013, middle + across * .013, tip, Vector3(.49, .49, 1), 1.0)
		for j in 6:
			var h := .34 + .103 * j
			var center := tip * h
			var side := across * (1.0 if (i + j) % 2 == 0 else -1.0)
			var end := center + side * (.22 - .013 * j) + axis * .18 - Vector3.UP * .064
			var width := axis * (.087 - .004 * j)
			var belly := center.lerp(end, .40)
			var taper := center.lerp(end, .73)
			var ridge := belly + Vector3.UP * .022
			for sign_: float in [-1.0, 1.0]:
				var edge := belly + width * sign_
				var narrow := taper + width * sign_ * .58
				triangle(tool, center, edge, ridge, Vector3(h, h + .035, h + .035))
				triangle(tool, edge, narrow, ridge, Vector3(h + .035, h + .06, h + .035))
				triangle(tool, narrow, end, ridge, Vector3(h + .06, h + .08, h + .035))
	return tool.commit()


func refresh_lod() -> void:
	if not is_instance_valid(camera):
		return
	var center := camera.global_position
	for chunk in grass_chunks:
		var point: Vector3 = chunk.get_meta("center")
		var near := point.distance_squared_to(center) < NEAR * NEAR
		var material := grass_near if near else grass_far
		if chunk.material_override != material:
			chunk.material_override = material
			chunk.multimesh.mesh = grass_high_mesh if near else grass_low_mesh


func update(delta: float, breeze: Vector2, time: float) -> void:
	wind = breeze
	clock = time
	for material in [grass_near, grass_far, shrub_material]:
		material.set_shader_parameter("wind", wind)
		material.set_shader_parameter("clock", clock)
	for i in grass_age.size():
		if grass_age[i] > 0.0:
			grass_age[i] = maxf(0.0, grass_age[i] - delta)
			moving_grass[i].w *= exp(-delta * 3.3)
		else:
			moving_grass[i].w = 0.0
	grass_near.set_shader_parameter("trail", moving_grass)
	for i in range(reacting.size() - 1, -1, -1):
		var shrub := reacting[i]
		advance_spring(shrub, delta, Vector2.ZERO)
		if shrub.bend.length_squared() < .000002 and shrub.speed.length_squared() < .000009:
			shrub.bend = Vector2.ZERO
			shrub.speed = Vector2.ZERO
			publish(shrub)
			reacting.remove_at(i)
	lod_timer += delta
	if lod_timer > .24:
		lod_timer = 0.0
		refresh_lod()


func advance_spring(shrub: Shrub, delta: float, target: Vector2) -> void:
	var damping := 1.48 * sqrt(shrub.stiffness)
	shrub.speed += ((target - shrub.bend) * shrub.stiffness - shrub.speed * damping) * delta
	shrub.bend = (shrub.bend + shrub.speed * delta).limit_length(.52)
	publish(shrub)


func publish(shrub: Shrub) -> void:
	shrub.instances.set_instance_custom_data(shrub.index, Color(shrub.bend.x, shrub.bend.y, shrub.seed, 0.0))


func nearby(center: Vector2) -> Array[Shrub]:
	var result: Array[Shrub] = []
	var cell := key(center)
	for z in range(-1, 2):
		for x in range(-1, 2):
			for shrub: Shrub in cells.get(cell + Vector2i(x, z), []):
				if Vector2(shrub.root.origin.x, shrub.root.origin.z).distance_squared_to(center) <= 2.25:
					result.append(shrub)
	return result


func touch_grass(point: Vector2, heading: float, speed: float) -> bool:
	var cell := key(point)
	for z in range(-1, 2):
		for x in range(-1, 2):
			for root_point: Vector2 in grass_cells.get(cell + Vector2i(x, z), []):
				if root_point.distance_squared_to(point) > .54:
					continue
				if speed > .10 and point.distance_squared_to(grass_origin) > .043:
					grass_origin = point
					moving_grass[grass_index] = Vector4(point.x, point.y, heading, lerpf(.40, 1.0, smoothstep(.3, 4.6, speed)))
					grass_age[grass_index] = .92
					grass_index = (grass_index + 1) % moving_grass.size()
				return true
	return false


func press(shrub: Shrub, dt: float, direction: Vector2, strength: float) -> void:
	if not reacting.has(shrub):
		reacting.append(shrub)
	# The spring releases once per tick in update(); this is the external load.
	shrub.speed += direction * strength * shrub.stiffness * dt


func branch_tip(shrub: Shrub, index: int) -> Vector3:
	var air := wind * (.60 + .22 * sin(clock * 2.15 + shrub.seed * 6.28 + 1.8))
	var bend := (shrub.bend + .34 * air) * shrub.scale
	return shrub.root * TIPS[index] + Vector3(bend.x, -minf(.19 * shrub.scale, bend.length() * .27), bend.y)
