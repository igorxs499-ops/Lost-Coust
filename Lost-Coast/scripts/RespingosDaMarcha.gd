extends MultiMeshInstance3D

# A bounded pool of world-space drops. Launch momentum comes from the foot
# and the current, and each drop falls back to the surface under gravity.
const CAPACITY := 72
const GRAVITY := 9.8

class Drop:
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var size := 0.0
	var age := 3.0
	var surface_y := 0.0

var drops: Array[Drop] = []
var cursor := 0
var random := RandomNumberGenerator.new()
var active := 0
var airtime := 0.0


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mesh := SphereMesh.new()
	mesh.radial_segments = 5
	mesh.rings = 3
	mesh.radius = .5
	mesh.height = 1.
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color(.88, .97, 1.)
	material.render_priority = 9
	mesh.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	for i in CAPACITY:
		drops.append(Drop.new())


func impact(point: Vector3, motion: Vector3, column: float, down: float, current: Vector3) -> void:
	var speed := motion.slide(Vector3.UP).length()
	var force := clampf(.19 + .24 * speed + .27 * down, .29, 1.)
	var submerged := smoothstep(.25, .92, column)
	airtime = .64
	var heading := motion.slide(Vector3.UP).normalized()
	for i in roundi(lerpf(6., 13., force) * lerpf(1., .64, submerged)):
		var drop := drops[cursor]
		cursor = (cursor + 1) % CAPACITY
		var theta := random.randf_range(0., TAU)
		var side := (Vector3(cos(theta), 0., sin(theta)) + heading * .47).normalized()
		drop.position = point + side * random.randf_range(.019, .125)
		drop.position.y = point.y + random.randf_range(.025, .065)
		drop.velocity = side * random.randf_range(.25, 1.45) * force + motion.slide(Vector3.UP) * .32
		drop.velocity += current.slide(Vector3.UP) * .36
		drop.velocity.y = random.randf_range(.60, 2.48) * (force + .19) * lerpf(1., .63, submerged)
		drop.size = random.randf_range(.016, .035)
		drop.age = 0.
		drop.surface_y = point.y


func advance(delta: float) -> void:
	if airtime <= 0.:
		return
	airtime = maxf(0., airtime - delta)
	active = 0
	for drop in drops:
		if drop.age >= .63:
			continue
		drop.age += delta
		drop.position += drop.velocity * delta
		drop.velocity.y -= GRAVITY * delta
		if drop.position.y < drop.surface_y:
			drop.age = .63
			continue
		if drop.position.y < drop.surface_y:
			drop.age = 3.
			continue
		var axis := drop.velocity.normalized()
		var rotation := Basis(Quaternion(Vector3.UP, axis))
		var elongation := 1. + .55 * drop.velocity.length()
		var orientation := rotation * Basis.from_scale(Vector3(drop.size, drop.size * elongation, drop.size))
		multimesh.set_instance_transform(active, Transform3D(orientation, to_local(drop.position)))
		multimesh.set_instance_color(active, Color(.86, .97, 1., .86 * (1. - smoothstep(.25, .67, drop.age))))
		active += 1
	multimesh.visible_instance_count = active
