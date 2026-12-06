extends MultiMeshInstance3D

# A bounded pool of world-space drops. Launch momentum comes from the foot
# and the current, and each drop falls back to the surface under gravity.
const CAPACITY := 72
const GRAVITY := 9.8
const AIRTIME := .63

class Drop:
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var size := 0.0
	var age := 3.0
	var surface_y := 0.0
	var solid_floor := -INF
	var opacity := 1.0
	var drift := Vector3.ZERO

var drops: Array[Drop] = []
var cursor := 0
var random := RandomNumberGenerator.new()
var active := 0
var airtime := 0.0
var drops_material: ShaderMaterial


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mesh := SphereMesh.new()
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh.radius = .5
	mesh.height = 1.
	drops_material = ShaderMaterial.new()
	drops_material.shader = preload("res://shaders/gotas_da_marcha.gdshader")
	drops_material.render_priority = 9
	mesh.material = drops_material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	for i in CAPACITY:
		drops.append(Drop.new())


func sync_light(water: ShaderMaterial) -> void:
	for uniform in [&"sun_direction", &"sun_tint", &"daylight"]:
		drops_material.set_shader_parameter(uniform, water.get_shader_parameter(uniform))
	drops_material.set_shader_parameter("sun_strength", float(water.get_shader_parameter("sun_strength")) *
			float(water.get_shader_parameter("cloud_solar_transmission")))


func impact(point: Vector3, motion: Vector3, column: float, down: float, current: Vector3) -> void:
	var speed := motion.slide(Vector3.UP).length()
	var force := clampf(.18 + .28 * speed + .32 * down, .27, 1.)
	var submerged := smoothstep(.26, .94, column)
	airtime = AIRTIME + .02
	var horizontal := motion.slide(Vector3.UP)
	var heading := horizontal.normalized() if horizontal.length_squared() > .00001 else Vector3.BACK
	var side := Vector3(-heading.z, 0., heading.x)
	for i in roundi(lerpf(8., 16., force) * lerpf(1., .68, submerged)):
		var drop := drops[cursor]
		cursor = (cursor + 1) % CAPACITY
		var angle := random.randf_range(-2.25, 2.25)
		var direction := heading * cos(angle) + side * sin(angle)
		var outward := random.randf_range(.34, 1.5) * force
		drop.position = point + direction * random.randf_range(.015, .10) + heading * random.randf_range(-.07, .10)
		drop.position.y = point.y + random.randf_range(.013, .050)
		drop.drift = current.slide(Vector3.UP) * .41
		drop.velocity = direction * outward + horizontal * .26 + drop.drift
		drop.velocity.y = random.randf_range(.52, 2.72) * (force + .22) * lerpf(1., .62, submerged)
		drop.size = random.randf_range(.012, .036) * lerpf(.78, 1.12, force)
		drop.opacity = random.randf_range(.65, .96)
		drop.age = 0.
		drop.surface_y = point.y
		drop.solid_floor = -INF


func drip(point: Vector3, motion: Vector3, floor_y: float, count: int) -> void:
	airtime = AIRTIME + .02
	for i in count:
		var drop := drops[cursor]
		cursor = (cursor + 1) % CAPACITY
		drop.position = point + Vector3(random.randf_range(-.065, .065), random.randf_range(-.09, .045),
				random.randf_range(-.045, .045))
		drop.drift = Vector3.ZERO
		drop.velocity = motion.slide(Vector3.UP) * .22 + Vector3(0., -.19 - .14 * i, 0.)
		drop.size = random.randf_range(.010, .016)
		drop.opacity = .62
		drop.age = 0.
		drop.surface_y = point.y
		drop.solid_floor = floor_y


func advance(delta: float, surface: Callable) -> void:
	if airtime <= 0.:
		return
	airtime = maxf(0., airtime - delta)
	active = 0
	for drop in drops:
		if drop.age >= AIRTIME:
			continue
		drop.age += delta
		var drag := lerpf(2.4, .76, smoothstep(.012, .036, drop.size))
		drop.velocity = drop.velocity.lerp(drop.drift, 1. - exp(-drag * delta))
		drop.velocity.y -= GRAVITY * delta
		drop.position += drop.velocity * delta
		var landing_fade := 1.
		if drop.velocity.y < 0. and drop.position.y < drop.surface_y + .11:
			var level := maxf(float(surface.call(Vector2(drop.position.x, drop.position.z))), drop.solid_floor)
			var clearance := drop.position.y - level
			if clearance <= 0.:
				drop.age = AIRTIME
				continue
			landing_fade = smoothstep(0., .043, clearance)
		var axis := drop.velocity.normalized() if drop.velocity.length_squared() > .00001 else Vector3.UP
		var rotation := Basis(Quaternion(Vector3.UP, axis))
		var stretch := 1. + .26 * drop.velocity.length()
		var orientation := rotation * Basis.from_scale(Vector3(drop.size, drop.size * stretch, drop.size))
		multimesh.set_instance_transform(active, Transform3D(orientation, to_local(drop.position)))
		var fade := 1. - smoothstep(.23, AIRTIME, drop.age)
		multimesh.set_instance_color(active, Color(1., 1., 1., drop.opacity * fade * landing_fade))
		active += 1
	multimesh.visible_instance_count = active
