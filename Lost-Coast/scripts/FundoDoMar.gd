extends Node3D

const Beach := preload("res://scripts/Beach.gd")
const WaterReflection := preload("res://scripts/ReflexoCosteiro.gd")
const LIMIT := 1300.0
const SECTION := 32
const FLOOR_TEXTURE_SIZE := 257

var axes: Array[PackedFloat32Array] = []
var heights := PackedFloat32Array()
var depth_texture: ImageTexture
var sand := ShaderMaterial.new()


func setup(beach: Beach) -> void:
	var west := exterior_axis(-Beach.ORIGIN.x, LIMIT)
	var east := exterior_axis(Beach.END.x, LIMIT)
	var front := exterior_axis(-Beach.ORIGIN.y, LIMIT)
	var back := exterior_axis(Beach.END.y, LIMIT)
	var xs := full_axis(west, east)
	var zs := full_axis(front, back)
	axes = [xs, zs]
	heights.resize(xs.size() * zs.size())
	var x0 := west.size() - 1
	var z0 := front.size() - 1
	var x1 := x0 + Beach.GRID.x - 1
	var z1 := z0 + Beach.GRID.y - 1
	for z in zs.size():
		for x in xs.size():
			var point := Vector2(xs[x], zs[z])
			if x >= x0 and x <= x1 and z >= z0 and z <= z1:
				heights[z * xs.size() + x] = beach.surface_on_grid(point)
			else:
				heights[z * xs.size() + x] = relief(point, beach)
	sand.shader = preload("res://shaders/fundo_do_mar.gdshader")
	build_band(0, x0, 0, zs.size() - 1)
	build_band(x1, xs.size() - 1, 0, zs.size() - 1)
	build_band(x0, x1, 0, z0)
	build_band(x0, x1, z1, zs.size() - 1)
	beach.offshore_height = height_at
	var pixels := PackedFloat32Array()
	pixels.resize(FLOOR_TEXTURE_SIZE * FLOOR_TEXTURE_SIZE)
	for z in FLOOR_TEXTURE_SIZE:
		for x in FLOOR_TEXTURE_SIZE:
			var point := (Vector2(x, z) / (FLOOR_TEXTURE_SIZE - 1) * 2.0 - Vector2.ONE) * LIMIT
			pixels[z * FLOOR_TEXTURE_SIZE + x] = height_at(point)
	var image := Image.create_from_data(FLOOR_TEXTURE_SIZE, FLOOR_TEXTURE_SIZE, false, Image.FORMAT_RF, pixels.to_byte_array())
	depth_texture = ImageTexture.create_from_image(image)


func exterior_axis(edge: float, limit: float) -> PackedFloat32Array:
	var points := PackedFloat32Array([edge])
	var step := 2.0
	while points[-1] < limit:
		points.append(minf(limit, points[-1] + step))
		step = minf(step * 1.26, 32.0)
	return points


func full_axis(negative: PackedFloat32Array, positive: PackedFloat32Array) -> PackedFloat32Array:
	var points := PackedFloat32Array()
	for i in range(negative.size() - 1, 0, -1):
		points.append(-negative[i])
	for i in range(roundi(-negative[0]), roundi(positive[0]) + 1):
		points.append(float(i))
	points.append_array(positive.slice(1))
	return points


func relief(point: Vector2, beach: Beach) -> float:
	var edge := point.clamp(Beach.ORIGIN, Beach.END)
	var meters := point.distance_to(edge)
	var bed := beach.surface_on_grid(edge)
	var shelf := meters * .055 + 12.0 * smoothstep(3.0, 98.0, meters)
	shelf += 25.0 * smoothstep(75.0, 265.0, meters) + 46.0 * smoothstep(255.0, 1150.0, meters)
	var ripples := sin(point.x * .048 + point.y * .032) * 1.45
	ripples += sin(point.y * .17 - point.x * .079) * .34
	ripples += sin(point.x * .015 - point.y * .018) * 2.90
	var axis := -42.0 + 24.0 * sin(point.y * .014)
	var canyon := exp(-pow((point.x - axis) / 21.0, 2))
	canyon *= 22.0 * smoothstep(8.0, 107.0, meters) * (1.0 - smoothstep(285.0, 560.0, meters))
	canyon *= 1.0 - smoothstep(-80.0, -49.0, point.y)
	return bed - shelf - canyon + ripples * smoothstep(1.0, 40.0, meters)


func height_at(point: Vector2) -> float:
	var xs := axes[0]
	var zs := axes[1]
	var x := clampi(xs.bsearch(point.x, false) - 1, 0, xs.size() - 2)
	var z := clampi(zs.bsearch(point.y, false) - 1, 0, zs.size() - 2)
	var u := clampf(inverse_lerp(xs[x], xs[x + 1], point.x), 0.0, 1.0)
	var v := clampf(inverse_lerp(zs[z], zs[z + 1], point.y), 0.0, 1.0)
	var i := z * xs.size() + x
	var right := heights[i + 1]
	var front := heights[i + xs.size()]
	if u + v < 1.0:
		var first := heights[i]
		return first + u * (right - first) + v * (front - first)
	var last := heights[i + xs.size() + 1]
	return last + (1.0 - u) * (front - last) + (1.0 - v) * (right - last)


func build_band(x0: int, x1: int, z0: int, z1: int) -> void:
	for z in range(z0, z1, SECTION):
		for x in range(x0, x1, SECTION):
			build_section(x, mini(x + SECTION, x1), z, mini(z + SECTION, z1))


func build_section(x0: int, x1: int, z0: int, z1: int) -> void:
	var xs := axes[0]
	var zs := axes[1]
	var width := x1 - x0 + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var index := z * xs.size() + x
			vertices.append(Vector3(xs[x], heights[index], zs[z]))
			var left := maxi(0, x - 1)
			var right := mini(xs.size() - 1, x + 1)
			var front := maxi(0, z - 1)
			var back := mini(zs.size() - 1, z + 1)
			var dx := (heights[z * xs.size() + right] - heights[z * xs.size() + left]) / (xs[right] - xs[left])
			var dz := (heights[back * xs.size() + x] - heights[front * xs.size() + x]) / (zs[back] - zs[front])
			normals.append(Vector3(-dx, 1.0, -dz).normalized())
	var indices := PackedInt32Array()
	for z in z1 - z0:
		for x in x1 - x0:
			var i := z * width + x
			indices.append_array(PackedInt32Array([i, i + 1, i + width, i + width, i + 1, i + width + 1]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var piece := MeshInstance3D.new()
	piece.layers = WaterReflection.SKIP_REFLECTION
	piece.mesh = mesh
	piece.material_override = sand
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(piece)
	var body := StaticBody3D.new()
	body.collision_layer = Beach.COLLISION_LAYER
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	collision.shape = mesh.create_trimesh_shape()
	body.add_child(collision)
	piece.add_child(body)
