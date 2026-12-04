extends RefCounted

static func palmeira(seed_value: int) -> ArrayMesh:
	var rng:= RandomNumberGenerator.new()
	rng.seed = seed_value
	var builder:= SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for segment in 14:
		var t:= segment / 14.0
		var next:= (segment + 1) / 14.0
		var radius:= lerpf(0.24, 0.105, t)
		var next_radius:= lerpf(0.24, 0.105, next)
		var bark:= Color("#78604a").lightened(0.12 * (segment % 3))
		for side in 9:
			var d:= Vector2.from_angle(TAU * side / 9.0)
			var e:= Vector2.from_angle(TAU * (side + 1) / 9.0)
			var a:= trunk(t) + Vector3(d.x, 0.0, d.y) * radius
			var b:= trunk(t) + Vector3(e.x, 0.0, e.y) * radius
			var c:= trunk(next) + Vector3(d.x, 0.0, d.y) * next_radius
			var f:= trunk(next) + Vector3(e.x, 0.0, e.y) * next_radius
			triangle(builder, a, b, c, bark)
			triangle(builder, b, f, c, bark)
	for leaf in 11:
		var theta:= leaf * TAU / 11.0 + rng.randf_range( - 0.26, 0.23)
		var d:= Vector3(cos(theta), 0.0, sin(theta))
		var v:= Vector3( - d.z, 0.0, d.x)
		var length_:= rng.randf_range(2.0, 3.45)
		var rise:= rng.randf_range(0.58, 1.6)
		var green:= Color("#66823b").lerp(Color("#3b732c"), rng.randf())
		for piece in 12:
			var t:= piece / 12.0
			var end:= (piece + 1) / 12.0
			var spine:= frond(t, d, length_, rise)
			var next:= frond(end, d, length_, rise)
			var width:= sin(PI * pow(end, 0.72)) * 0.72
			for sign_: float in [-1.0, 1.0]:
				var end_tip:= next + d * 0.22 + v * width * sign_ + Vector3.DOWN * (0.23 + 0.14 * t)
				var mid:= spine.lerp(end_tip, 0.53) + Vector3.UP * 0.09
				var tint:= green.lightened(0.1 if sign_ > 0.0 else 0.025)
				triangle(builder, spine, mid, next, tint)
				triangle(builder, mid, end_tip, next, tint.darkened(0.1))
	builder.generate_normals()
	return builder.commit()

static func trunk(t: float) -> Vector3:
	return Vector3(0.68 * t * t, 5.25 * t, 0.45 * t * t * t)

static func frond(t: float, d: Vector3, length_: float, rise: float) -> Vector3:
	return trunk(1.0) + d * t * length_ + Vector3.UP * (rise * sin(t * PI * 0.97) - 0.86 * t * t * t)

static func triangle(builder: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void :
	builder.set_color(color)
	builder.add_vertex(a)
	builder.add_vertex(b)
	builder.add_vertex(c)
