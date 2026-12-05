extends MultiMeshInstance3D

const CAPACITY := 40

class Bubble:
	var position := Vector3.ZERO
	var drift := Vector3.ZERO
	var radius := 0.0
	var lifetime := 0.0
	var age := 2.0
	var phase := 0.0

var bubbles: Array[Bubble] = []
var next := 0
var remaining := 0.0
var random := RandomNumberGenerator.new()


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_layer_mask_value(1, false)
	set_layer_mask_value(20, true)
	var mesh := SphereMesh.new()
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh.radius = .5
	mesh.height = 1.0
	var lens := ShaderMaterial.new()
	lens.shader = preload("res://shaders/bolhas_de_mergulho.gdshader")
	lens.render_priority = 110
	mesh.material = lens
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	# Active bubbles stay where they were emitted while Arthur moves away.
	multimesh.custom_aabb = AABB(Vector3(-1300., -120., -1300.), Vector3(2600., 125., 2600.))
	for i in CAPACITY:
		bubbles.append(Bubble.new())


func emit_bubbles(point: Vector3, speed: Vector3, count: int, size := 1.0) -> void:
	remaining = 1.3
	for i in count:
		var bubble := bubbles[next]
		next = (next + 1) % CAPACITY
		bubble.position = point + Vector3(random.randf_range(-.09, .09), random.randf_range(-.09, .015), random.randf_range(-.07, .07))
		bubble.drift = speed.slide(Vector3.UP) * .16 + Vector3(random.randf_range(-.16, .16), random.randf_range(.29, .70), random.randf_range(-.13, .13))
		bubble.radius = random.randf_range(.013, .031) * size
		bubble.lifetime = random.randf_range(.65, 1.27)
		bubble.phase = random.randf_range(0.0, TAU)
		bubble.age = 0.0


func advance(delta: float, sample_surface: Callable) -> void:
	if remaining <= 0.0:
		return
	remaining -= delta
	var visible_count := 0
	for bubble in bubbles:
		if bubble.age >= bubble.lifetime:
			continue
		bubble.age += delta
		var swirl := Vector3(sin(bubble.phase + bubble.age * 7.2), 0., cos(bubble.phase + bubble.age * 5.4)) * .093
		bubble.position += (bubble.drift + swirl) * delta
		var water: float = sample_surface.call(Vector2(bubble.position.x, bubble.position.z))
		var submerged := water - bubble.position.y
		if submerged <= .025:
			bubble.age = bubble.lifetime
			continue
		var opacity := smoothstep(.0, .11, bubble.age) * (1.0 - smoothstep(bubble.lifetime * .70, bubble.lifetime, bubble.age))
		opacity *= smoothstep(.025, .12, submerged)
		var size := bubble.radius * (1.0 + .39 * bubble.age)
		var basis := Basis.from_scale(Vector3(size, size * 1.13, size))
		multimesh.set_instance_transform(visible_count, Transform3D(basis, to_local(bubble.position)))
		multimesh.set_instance_color(visible_count, Color(1., 1., 1., opacity))
		visible_count += 1
	multimesh.visible_instance_count = visible_count
