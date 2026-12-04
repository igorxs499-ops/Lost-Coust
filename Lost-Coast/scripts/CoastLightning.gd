extends Node3D

signal struck(point: Vector3)

const THUNDER := preload("res://camp/assets/trovao.ogg")
const BOLT_SHADER := preload("res://shaders/lightning.gdshader")
const SOUND_SPEED := 343.0

var rng := RandomNumberGenerator.new()
var bolt := MeshInstance3D.new()
var geometry := ImmediateMesh.new()
var material := ShaderMaterial.new()
var flash := DirectionalLight3D.new()
var thunder := AudioStreamPlayer.new()
var eligible := false
var strike_after := 0.0
var thunder_after := -1.0
var flash_age := 1.0


func _ready() -> void:
	rng.randomize()
	material.shader = BOLT_SHADER
	bolt.mesh = geometry
	bolt.material_override = material
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bolt)
	bolt.hide()
	flash.light_color = Color("#b9d5ff")
	flash.light_energy = 0.0
	add_child(flash)
	flash.hide()
	thunder.stream = THUNDER
	thunder.volume_db = -6.
	add_child(thunder)


func update_storm(delta: float, in_storm: bool, camera: Camera3D) -> void:
	if in_storm and not eligible:
		strike_after = rng.randf_range(2.5, 5.0)
	eligible = in_storm
	if in_storm and camera:
		strike_after -= delta
		if strike_after <= 0.0:
			strike(camera)
			strike_after = rng.randf_range(8.0, 16.0)

	if thunder_after >= 0.0:
		thunder_after -= delta
		if thunder_after <= 0.0:
			thunder.play()
			thunder_after = -1.0

	if flash_age < .38:
		flash_age += delta
		render_flash()


func strike(camera: Camera3D) -> void:
	var origin := camera.global_position
	var forward := -camera.global_basis.z
	var heading := Vector3(forward.x, 0., forward.z).normalized()
	if heading.is_zero_approx():
		heading = Vector3.FORWARD
	var side := heading.cross(Vector3.UP)
	var base := origin + heading * rng.randf_range(135., 225.) + side * rng.randf_range(-52., 52.)
	base.y = rng.randf_range(16., 31.) if rng.randf() < .32 else 3.4
	struck.emit(base)
	var top := base + Vector3(rng.randf_range(-27., 27.), rng.randf_range(53., 88.), rng.randf_range(-14., 14.))
	var trunk := trace_path(top, base, 12, 6.)
	geometry.clear_surfaces()
	geometry.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	ribbon(trunk, origin, .39)
	for i in [3, 5, 8]:
		var fork: Vector3 = trunk[i] + side * rng.randf_range(13., 32.) * (-1. if i == 5 else 1.)
		fork.y -= rng.randf_range(9., 21.)
		ribbon(trace_path(trunk[i], fork, 5, 3.), origin, .15)
	geometry.surface_end()
	flash.look_at_from_position(top, Vector3(origin.x, 0., origin.z))
	thunder_after = origin.distance_to(trunk[6]) / SOUND_SPEED
	flash_age = 0.0
	render_flash()


func trace_path(start: Vector3, end: Vector3, count: int, jitter: float) -> PackedVector3Array:
	var path := PackedVector3Array([start])
	for i in range(1, count):
		var t := float(i) / float(count)
		var shake := jitter * sin(t * PI)
		var offset := Vector3(rng.randf_range(-shake, shake), 0., rng.randf_range(-shake, shake))
		path.append(start.lerp(end, t) + offset)
	path.append(end)
	return path


func ribbon(path: PackedVector3Array, eye: Vector3, width: float) -> void:
	var previous_left := Vector3.ZERO
	var previous_right := Vector3.ZERO
	for i in path.size():
		var tangent := path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]
		var edge := tangent.cross(eye - path[i]).normalized()
		edge *= width * lerpf(1., .23, float(i) / (path.size() - 1))
		var left := path[i] - edge
		var right := path[i] + edge
		if i > 0:
			for vertex in [previous_left, previous_right, left, left, previous_right, right]:
				geometry.surface_add_vertex(vertex)
		previous_left = left
		previous_right = right


func render_flash() -> void:
	var main := exp(-flash_age * 26.)
	var echo := .26 * exp(-pow((flash_age - .134) / .034, 2.))
	material.set_shader_parameter("brightness", main + echo)
	flash.light_energy = (main + echo) * .94
	bolt.visible = flash_age < .21
	flash.visible = flash_age < .36
	if not flash.visible:
		flash.light_energy = 0.0
