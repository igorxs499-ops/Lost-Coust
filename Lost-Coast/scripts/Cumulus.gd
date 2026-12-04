extends MeshInstance3D

const SHADER:= preload("res://shaders/cumulus.gdshader")
const DENSITY_FIELD:= preload("res://assets/cumulus.res")
const SIZE:= Vector3(5.9, 3.2, 3.8)

@export_range(0.6, 4.0, 0.1) var density:= 2.3
@export_range(16, 64, 1) var ray_steps:= 40
@export_range(0.0, 2.0, 0.05) var wind:= 0.65
var material: ShaderMaterial
var origin: Vector3
var elapsed:= 0.0
var shape_time:= 0.0
var shape_period:= 0.0
var shape_a: Vector3
var shape_b: Vector3
var weather:= RandomNumberGenerator.new()

func _ready() -> void :
	origin = position
	var box:= BoxMesh.new()
	box.size = SIZE
	mesh = box
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	material = ShaderMaterial.new()
	material.shader = SHADER
	material.render_priority = -6
	material.set_shader_parameter("density_field", DENSITY_FIELD)
	material.set_shader_parameter("half_size", SIZE * 0.5)
	material.set_shader_parameter("optical_density", density)
	material.set_shader_parameter("steps", ray_steps)
	material.set_shader_parameter("sun_dir", $"../Sol".global_basis.z.normalized())
	material_override = material
	weather.randomize()
	shape_a = new_shape()
	shape_b = new_shape()
	shape_period = weather.randf_range(15.0, 23.0)
	material.set_shader_parameter("shape_a", shape_a)
	material.set_shader_parameter("shape_b", shape_b)

func new_shape() -> Vector3:
	return Vector3(weather.randf(), weather.randf(), weather.randf())

func _process(delta: float) -> void :
	elapsed += delta
	var travel:= elapsed * wind
	position = origin + Vector3(0.24 * sin(travel * 0.24), 0.13 * sin(travel * 0.33), 0.13 * sin(travel * 0.29))
	material.set_shader_parameter("wind_time", travel)
	shape_time += delta
	if shape_time >= shape_period:
		shape_time -= shape_period
		shape_a = shape_b
		shape_b = new_shape()
		shape_period = weather.randf_range(15.0, 23.0)
		material.set_shader_parameter("shape_a", shape_a)
		material.set_shader_parameter("shape_b", shape_b)
	material.set_shader_parameter("shape_blend", smoothstep(0.0, shape_period, shape_time))
