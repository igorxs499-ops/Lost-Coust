extends Node3D

const Beach := preload("res://scripts/Beach.gd")
const Ocean := preload("res://scripts/Ocean.gd")

# Two shore features placed on the existing seabed, where Arthur is swimming.
func setup(beach: Beach) -> void:
	var rock := site(beach, -21.0, 1.52)
	var deck := site(beach, -15.0, 1.60)
	build_rock(Vector3(rock.x, Ocean.LEVEL + .37, rock.y), beach.surface(rock))
	build_platform(Vector3(deck.x, Ocean.LEVEL + .48, deck.y), beach.surface(deck))


func site(beach: Beach, x: float, depth: float) -> Vector2:
	var shore := Beach.shore_offset(x) - 4.1
	var point := Vector2(x, shore)
	for i in 150:
		point.y = shore - i * .22
		if beach.surface(point) <= Ocean.LEVEL - depth:
			break
	return point


func material(color: Color, roughness: float) -> StandardMaterial3D:
	var surface := StandardMaterial3D.new()
	surface.albedo_color = color
	surface.roughness = roughness
	return surface


func build_rock(loc: Vector3, seabed: float) -> void:
	var rock := StaticBody3D.new()
	rock.name = "PedraDaMargem"
	add_child(rock)
	rock.position = loc
	var rim := [Vector2(-.79, -.89), Vector2(.68, -.89), Vector2(.91, -.57),
			Vector2(.83, .57), Vector2(.54, .87), Vector2(-.57, .83),
			Vector2(-.92, .42), Vector2(-.93, -.55)]
	var upper := PackedVector3Array()
	var edge := PackedVector3Array()
	var low := PackedVector3Array()
	for pair: Vector2 in rim:
		upper.append(Vector3(pair.x * .92, 0., pair.y * .94))
		edge.append(Vector3(pair.x, -.16, pair.y))
		low.append(Vector3(pair.x * 1.05, seabed - loc.y - .08, pair.y * 1.07))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rim.size():
		var j := (i + 1) % rim.size()
		var out := (upper[i] + upper[j]).slide(Vector3.UP).normalized()
		var tone := Color("#686964").lerp(Color("#979087"), .12 + .47 * absf(sin(2.21 * i)))
		facet(tool, Vector3.ZERO, upper[i], upper[j], Vector3.UP, tone.lightened(.13))
		facet(tool, upper[i], upper[j], edge[j], out + Vector3.UP * .45, tone)
		facet(tool, edge[j], edge[i], upper[i], out + Vector3.UP * .45, tone)
		facet(tool, edge[i], edge[j], low[j], out, tone.darkened(.24))
		facet(tool, low[j], low[i], edge[i], out, tone.darkened(.24))
	var mesh := tool.commit()
	var shaded := material(Color.WHITE, .94)
	shaded.vertex_color_use_as_albedo = true
	shaded.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, shaded)
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	rock.add_child(visual)
	var hull := ConvexPolygonShape3D.new()
	hull.points = upper + edge + low
	var solid := CollisionShape3D.new()
	solid.shape = hull
	rock.add_child(solid)


func facet(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outside: Vector3, color: Color) -> void:
	var normal := (b - a).cross(c - a).normalized()
	var flip := normal.dot(outside) > 0.
	if not flip:
		normal = -normal
	for point in [a, c if flip else b, b if flip else c]:
		tool.set_normal(normal)
		tool.set_color(color)
		tool.add_vertex(point)


func build_platform(loc: Vector3, seabed: float) -> void:
	var platform := StaticBody3D.new()
	platform.name = "PlataformaDeMadeira"
	add_child(platform)
	platform.position = loc
	var timber := material(Color("#4b3c31"), .93)
	var worn := [material(Color("#867256"), .85), material(Color("#74614d"), .91),
			material(Color("#907961"), .86), material(Color("#796b59"), .94)]
	for i in 8:
		box(platform, Vector3((i - 3.5) * .252, -.055, 0.0), Vector3(.250, .11, 1.70),
				worn[i % worn.size()], false)
	# The small seams between boards stay visual; soles use a continuous contact surface.
	solid_box(platform, Vector3(0., -.055, 0.), Vector3(2.014, .11, 1.70))
	for side in [-1., 1.]:
		box(platform, Vector3(0., -.24, side * .76), Vector3(2.014, .26, .17), timber, true)
		for lane in [-.79, .79]:
			var bottom := seabed - loc.y - .08
			box(platform, Vector3(lane, (bottom - .26) * .5, side * .62),
					Vector3(.16, -.26 - bottom, .16), timber, true)


func box(parent: StaticBody3D, center: Vector3, size: Vector3, surface: Material, collides: bool) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	shape.material = surface
	var mesh := MeshInstance3D.new()
	mesh.mesh = shape
	parent.add_child(mesh)
	mesh.position = center
	if collides:
		solid_box(parent, center, size)


func solid_box(parent: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	var body_shape := CollisionShape3D.new()
	body_shape.shape = box_shape
	parent.add_child(body_shape)
	body_shape.position = center
