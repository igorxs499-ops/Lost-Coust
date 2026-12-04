extends Node3D

const SAND:= preload("res://shaders/beach.gdshader")
const GRID:= Vector2i(321, 153)
const CELL:= 1.0
const ORIGIN:= Vector2(-160.0, -48.0)
const END:= Vector2(160.0, 104.0)
const HEIGHT_RANGE:= Vector2(-5.0, 29.0)
const COLLISION_LAYER:= 2
const INTERVAL:= 1.0 / 15.0

const PATCH_CELLS:= Vector2i(40, 38)
const PATCH_GRID:= Vector2i(8, 4)
const DIAGONAL_DISTANCE:= 1.41421356237
const RELAX_NEIGHBORS:= [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]

class TerrainPatch:
	var start: Vector2i
	var visual: MeshInstance3D
	var collision: HeightMapShape3D

var heights:= PackedFloat32Array()
var original:= PackedFloat32Array()
var texture_map: ImageTexture
var height_image: Image
var sand_material: ShaderMaterial
var patches: Array[TerrainPatch] = []
var patch_indices:= PackedInt32Array()
var pending: Dictionary[Vector2i, bool] = {}
var settling: Dictionary[Vector2i, bool] = {}
var modified: Dictionary[Vector2i, bool] = {}
var cooldown:= 0.0
var offshore_height: Callable
signal relief_updated(samples: Dictionary[Vector2i, bool])


func _ready() -> void :
	var cells:= GRID.x * GRID.y
	original.resize(cells)
	for z in GRID.y:
		for x in GRID.x:
			var p:= ORIGIN + Vector2(x, z) * CELL
			original[z * GRID.x + x] = initial_height(p)
	heights = original.duplicate()
	height_image = make_image()
	texture_map = ImageTexture.create_from_image(height_image)
	build_patches()

static func shore_offset(x: float) -> float:

	return -19.0 * pow(x / 160.0, 2.0) + 7.8 * sin(x * 0.02) + 2.5 * sin(x * 0.069)


func initial_height(p: Vector2) -> float:
	var inland:= p.y - shore_offset(p.x) + 4.1
	var central_shelf:= minf(inland + 6.0, 0.0) * 0.097 - minf(inland + 15.0, 0.0) * 0.071
	var wing_shelf:= minf(inland + 8.0, 0.0) * 0.048
	var shoals:= smoothstep(27.0, 99.0, absf(p.x))
	var slope:= clampf(inland * 0.075 + lerpf(central_shelf, wing_shelf, shoals), -5.1, 2.5)
	var dune:= smoothstep(11.0, 27.0, inland) * (0.6 + 0.41 * sin(p.x * 0.095 + inland * 0.22))
	var bank_start:= 29.0 + 5.2 * sin(p.x * 0.049) + 2.8 * sin(p.x * 0.112)
	var bank:= smoothstep(bank_start, bank_start + 6.5, inland)
	var scarp:= bank * (3.45 + 1.2 * sin(p.x * 0.059 + 0.8) + 0.46 * sin(p.x * 0.22))
	var ridge:= (5.2 + 3.0 * cos(p.x * 0.039 - 1.0) + 1.7 * sin(p.x * 0.071)) * exp( - pow((inland - 52.0) / 21.0, 2.0))
	var shoulders:= 8.8 * exp( - pow((p.x + 95.0) / 31.0, 2.0) - pow((inland - 50.0) / 23.0, 2.0))
	shoulders += 11.1 * exp( - pow((p.x - 102.0) / 28.0, 2.0) - pow((inland - 46.0) / 22.0, 2.0))
	var texture_relief:= lerpf(0.19, 1.0, smoothstep(7.0, 19.0, absf(inland)))
	var grain:= texture_relief * (0.062 * sin(p.x * 1.1 + p.y * 0.7) + 0.07 * cos(p.y * 1.33 - p.x * 0.4))
	var hill_detail:= bank * (0.43 * sin(p.x * 0.36 + inland * 0.17) + 0.3 * cos(p.x * 0.7 - inland * 0.28))
	var channel_x := -15.0 + sin(inland * .20) * 1.9
	var channel_length := smoothstep(1.6, 6.4, inland) * (1.0 - smoothstep(28., 35., inland))
	var channel := .22 * exp(-pow((p.x - channel_x) / 1.04, 2.0)) * channel_length
	var hollow := .26 * exp(-pow((p.x + 11.) / 2.4, 2.0) - pow((inland - 10.6) / 1.75, 2.0))
	var land:= 1.72 + slope + dune + scarp + bank * (ridge + shoulders) + grain + hill_detail - channel - hollow

	var fade:= (1.0 - smoothstep(131.0, 159.0, absf(p.x))) * (1.0 - smoothstep(69.0, 103.0, p.y))
	return lerpf(-3.8, land, fade)

func local_point(world_point: Vector2) -> Vector2:
	var translation:= global_position
	return world_point - Vector2(translation.x, translation.z)

func world_point(local_sample: Vector2) -> Vector2:
	var translation:= global_position
	return local_sample + Vector2(translation.x, translation.z)

func contains(p: Vector2) -> bool:
	return Rect2(ORIGIN, END - ORIGIN).has_point(p)

func surface(p: Vector2) -> float:
	if not contains(p):
		return offshore_height.call(p) if offshore_height.is_valid() else -10.0
	return surface_on_grid(p)


func surface_on_grid(p: Vector2) -> float:
	var grid_pos:= (p - ORIGIN) / CELL
	var x:= mini(floori(grid_pos.x), GRID.x - 2)
	var z:= mini(floori(grid_pos.y), GRID.y - 2)
	var fx:= grid_pos.x - x
	var fz:= grid_pos.y - z
	var k:= z * GRID.x + x
	if fx + fz < 1.0:
		return heights[k] + fx * (heights[k + 1] - heights[k]) + fz * (heights[k + GRID.x] - heights[k])
	var last:= heights[k + GRID.x + 1]
	return last + (1.0 - fx) * (heights[k + GRID.x] - last) + (1.0 - fz) * (heights[k + 1] - last)

func sculpt(p: Vector2, amplitude: float, radius: float) -> bool:
	if not contains(p):
		return false
	var local:= (p - ORIGIN) / CELL
	var padding:= Vector2.ONE * radius / CELL
	var start:= Vector2i((local - padding).floor()).max(Vector2i.ZERO)
	var end:= Vector2i((local + padding).ceil()).min(GRID - Vector2i.ONE)
	var center_ids:= PackedInt32Array()
	var center_weights:= PackedFloat32Array()
	var rim_ids:= PackedInt32Array()
	var rim_weights:= PackedFloat32Array()
	var center_total:= 0.0
	var rim_total:= 0.0
	for z in range(start.y, end.y + 1):
		for x in range(start.x, end.x + 1):
			var d:= Vector2(x, z).distance_to(local) * CELL / radius
			if d < 0.61:
				var weight:= pow(1.0 - pow(d / 0.61, 2.0), 1.4)
				center_ids.append(z * GRID.x + x)
				center_weights.append(weight)
				center_total += weight
			elif d < 1.0:
				var weight:= sin((d - 0.61) / 0.39 * PI)
				rim_ids.append(z * GRID.x + x)
				rim_weights.append(weight)
				rim_total += weight
	if center_total < 0.01 or rim_total < 0.01:
		return false
	var donors:= center_ids if amplitude < 0.0 else rim_ids
	var donor_weights:= center_weights if amplitude < 0.0 else rim_weights
	var receivers:= rim_ids if amplitude < 0.0 else center_ids
	var receiver_weights:= rim_weights if amplitude < 0.0 else center_weights
	var receiver_total:= rim_total if amplitude < 0.0 else center_total
	var ratio:= 1.0 if amplitude < 0.0 else center_total / rim_total
	var moved:= 0.0
	for i in donors.size():
		var k:= donors[i]
		var column_floor:= maxf(0.012, original[k] - 0.46)
		var removed:= clampf(absf(amplitude) * donor_weights[i] * ratio, 0.0, heights[k] - column_floor)
		if removed > 0.0:
			heights[k] -= removed
			moved += removed
			mark_sample(Vector2i(k % GRID.x, k / GRID.x))
	if moved <= 0.0:
		return false
	for i in receivers.size():
		var k:= receivers[i]
		var deposited:= moved * receiver_weights[i] / receiver_total
		if deposited > 0.0:
			heights[k] += deposited
			mark_sample(Vector2i(k % GRID.x, k / GRID.x))
	return true

func mark_sample(sample: Vector2i) -> void :
	pending[sample] = true
	settling[sample] = true
	modified[sample] = true

func relax_local_sand() -> void :
	var active:= settling
	settling = {}
	var anchors: Dictionary[Vector2i, bool] = {}
	for sample in active:
		anchors[sample] = true
		for offset in RELAX_NEIGHBORS:
			var previous: Vector2i = sample - offset
			if grid_contains(previous):
				anchors[previous] = true
	var ordered:= anchors.keys()
	ordered.sort_custom( func(a: Vector2i, b: Vector2i) -> bool:
		return a.y * GRID.x + a.x < b.y * GRID.x + b.x)
	for sample: Vector2i in ordered:
		for offset: Vector2i in RELAX_NEIGHBORS:
			var neighbor:= sample + offset
			if grid_contains(neighbor) and (active.has(sample) or active.has(neighbor)):
				var distance:= CELL if offset.x == 0 or offset.y == 0 else CELL * DIAGONAL_DISTANCE
				exchange(sample, neighbor, distance)

func grid_contains(sample: Vector2i) -> bool:
	return sample.x >= 0 and sample.y >= 0 and sample.x < GRID.x and sample.y < GRID.y

func exchange(sample: Vector2i, neighbor: Vector2i, distance: float) -> void :
	var a:= sample.y * GRID.x + sample.x
	var b:= neighbor.y * GRID.x + neighbor.x
	var diff:= heights[a] - heights[b]
	var excess:= absf(diff) - distance * 0.68
	if excess < 0.0009:
		return
	var high:= a if diff > 0.0 else b
	var low:= b if diff > 0.0 else a
	var transfer:= minf(excess * 0.32, heights[high] - maxf(0.012, original[high] - 0.46))
	if transfer <= 0.0001:
		return
	heights[high] -= transfer
	heights[low] += transfer
	mark_sample(sample)
	mark_sample(neighbor)

func make_image() -> Image:
	var bytes:= PackedByteArray()
	bytes.resize(heights.size() * 2)
	for i in heights.size():
		var packed:= roundi(clampf((heights[i] - HEIGHT_RANGE.x) / HEIGHT_RANGE.y, 0.0, 1.0) * 65535.0)
		bytes[i * 2] = packed >> 8
		bytes[i * 2 + 1] = packed & 255
	return Image.create_from_data(GRID.x, GRID.y, false, Image.FORMAT_RG8, bytes)

func _physics_process(delta: float) -> void :
	cooldown = minf(cooldown + delta, INTERVAL)
	if cooldown < INTERVAL - 1e-05 or (pending.is_empty() and settling.is_empty()):
		return
	cooldown = 0.0
	if not settling.is_empty():
		relax_local_sand()
	if not pending.is_empty():
		flush_edits()

func flush_edits() -> void :
	var dirty_patches: Dictionary[int, bool] = {}
	for sample in pending:
		var packed:= roundi(clampf((heights[sample.y * GRID.x + sample.x] - HEIGHT_RANGE.x) / HEIGHT_RANGE.y, 0.0, 1.0) * 65535.0)
		height_image.set_pixel(sample.x, sample.y, Color(float(packed >> 8) / 255.0, float(packed & 255) / 255.0, 0.0))

		var first:= Vector2i(maxi(0, sample.x - 2), maxi(0, sample.y - 2)) / PATCH_CELLS
		var last:= ((sample + Vector2i.ONE) / PATCH_CELLS).min(PATCH_GRID - Vector2i.ONE)
		for z in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				dirty_patches[z * PATCH_GRID.x + x] = true
	for index in dirty_patches:
		rebuild_patch(patches[index])
	texture_map.update(height_image)
	relief_updated.emit(pending)
	pending.clear()

func build_patches() -> void :
	sand_material = ShaderMaterial.new()
	sand_material.shader = SAND
	var visuals:= Node3D.new()
	visuals.name = "Sedimento"
	add_child(visuals)
	var colliders:= Node3D.new()
	colliders.name = "Colisao"
	add_child(colliders)

	var samples:= PATCH_CELLS + Vector2i.ONE
	patch_indices.resize(PATCH_CELLS.x * PATCH_CELLS.y * 6)
	var offset:= 0
	for z in PATCH_CELLS.y:
		for x in PATCH_CELLS.x:
			var i:= z * samples.x + x
			patch_indices[offset] = i
			patch_indices[offset + 1] = i + 1
			patch_indices[offset + 2] = i + samples.x
			patch_indices[offset + 3] = i + samples.x
			patch_indices[offset + 4] = i + 1
			patch_indices[offset + 5] = i + samples.x + 1
			offset += 6
	var friction:= PhysicsMaterial.new()
	friction.friction = 0.81
	for z in PATCH_GRID.y:
		for x in PATCH_GRID.x:
			var patch:= TerrainPatch.new()
			patch.start = Vector2i(x, z) * PATCH_CELLS
			patch.visual = MeshInstance3D.new()
			patch.visual.material_override = sand_material
			patch.collision = HeightMapShape3D.new()
			patch.collision.map_width = samples.x
			patch.collision.map_depth = samples.y
			rebuild_patch(patch)
			visuals.add_child(patch.visual)

			var body:= StaticBody3D.new()
			body.collision_layer = COLLISION_LAYER
			body.physics_material_override = friction
			var center:= ORIGIN + (Vector2(patch.start) + Vector2(PATCH_CELLS) * 0.5) * CELL
			body.position = Vector3(center.x, 0.0, center.y)
			var shape:= CollisionShape3D.new()
			shape.shape = patch.collision
			shape.scale = Vector3.ONE * CELL
			body.add_child(shape)
			colliders.add_child(body)
			patches.append(patch)

func rebuild_patch(patch: TerrainPatch) -> void :
	var samples:= PATCH_CELLS + Vector2i.ONE
	var count:= samples.x * samples.y
	var vertices:= PackedVector3Array()
	var normals:= PackedVector3Array()
	var collision_heights:= PackedFloat32Array()
	vertices.resize(count)
	normals.resize(count)
	collision_heights.resize(count)

	var i:= 0
	for z in range(patch.start.y, patch.start.y + samples.y):
		for x in range(patch.start.x, patch.start.x + samples.x):
			var k:= z * GRID.x + x
			var level:= heights[k]
			var dx:= heights[z * GRID.x + mini(x + 1, GRID.x - 1)] - heights[z * GRID.x + maxi(x - 1, 0)]
			var dz:= heights[mini(z + 1, GRID.y - 1) * GRID.x + x] - heights[maxi(z - 1, 0) * GRID.x + x]
			vertices[i] = Vector3(ORIGIN.x + x * CELL, level, ORIGIN.y + z * CELL)
			normals[i] = Vector3( - dx, 2.0 * CELL, - dz).normalized()
			collision_heights[i] = level / CELL
			i += 1
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = patch_indices
	var mesh:= ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	patch.visual.mesh = mesh
	patch.collision.map_data = collision_heights

func reset() -> void :
	for sample in modified:
		var index:= sample.y * GRID.x + sample.x
		heights[index] = original[index]
		pending[sample] = true
	modified.clear()
	settling.clear()
