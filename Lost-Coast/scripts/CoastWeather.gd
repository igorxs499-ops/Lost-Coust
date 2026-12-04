extends Node

const CloudField := preload("res://scripts/CloudField.gd")

signal conditions_changed(caption: String)

enum Conditions { FAIR_SKY, CLEAR_SKY, HIGH_CLOUDS, MIST, RAIN, STORM, DRIZZLE, OVERCAST, HEAVY_RAIN }
const NAMES := ["Poucas nuvens", "Céu aberto", "Nuvens altas", "Neblina", "Chuva", "Temporal",
	"Garoa", "Céu encoberto", "Chuva forte"]
const FAIR := Vector4(.58, 0., .03, .12)
const CLOUDS := [FAIR, Vector4.ZERO, Vector4(.13, 0., .04, .82), Vector4(.62, .63, .30, .31),
	Vector4(.92, .84, .60, .24), Vector4(1., 1., .96, .17),
	Vector4(.77, .51, .39, .26), Vector4(.94, .82, .59, .27), Vector4(.99, .96, .83, .18)]
# Intensidade de chuva, densidade de neblina e força do vento.
const SURFACE := [Vector3(0, 0, .33), Vector3(0, 0, .19), Vector3(0, .0007, .47),
	Vector3(0, .016, .22), Vector3(.61, .0055, .57), Vector3(1., .011, 1.0),
	Vector3(.17, .0026, .38), Vector3(0., .0016, .51), Vector3(.84, .0085, .77)]
const FIRST_FRONT := [Conditions.DRIZZLE, Conditions.OVERCAST, Conditions.RAIN, Conditions.HEAVY_RAIN, Conditions.STORM]
const FIRST_FRONT_HOLD := [15., 10., 22., 16., 39.]

var cloud_time := 0.0
var profile := FAIR
var solar_longitude := 0.0
var precipitation := 0.0
var fog_density := 0.0
var dampness := 0.0
var wind_strength := .33
var wind_direction := Vector2(.82, .57).normalized()
var sky: ShaderMaterial
var field := CloudField.new()
var rng := RandomNumberGenerator.new()
var previous_clouds := FAIR
var previous_surface := Vector3(0, 0, .33)
var target := Conditions.FAIR_SKY
var reported := -1
var front_time := 0.0
var transition := 1.0
var front_duration := 12.0
var first_front_index := 0
var automatic := true
var cloud_override := -1.0
var surface_override := Vector3(-1., -1., -1.)


func configure(material: ShaderMaterial) -> void:
	sky = material
	rng.randomize()
	randomize_clouds()
	apply_conditions(0.0)


func randomize_clouds() -> void:
	set_cloud_field(Vector3(rng.randf(), rng.randf(), rng.randf()), rng.randi_range(0, 2147483647))


func set_cloud_field(origin: Vector3, seed: int) -> void:
	field.origin = origin
	field.seed = seed
	sky.set_shader_parameter("weather_origin", origin)
	sky.set_shader_parameter("cloud_seed", seed)


func solar_transmission(direction: Vector3) -> float:
	return field.sun_transmission(direction, profile, cloud_time)


func _process(delta: float) -> void:
	if sky == null:
		return
	front_time = minf(front_time + delta, front_duration) if automatic else minf(front_time + delta, transition)
	if automatic and front_time >= front_duration:
		# Uma frente inicial deixa os estágios de chuva observáveis durante a exploração.
		if first_front_index < FIRST_FRONT.size():
			set_weather(FIRST_FRONT[first_front_index], 6.0)
			front_duration = FIRST_FRONT_HOLD[first_front_index]
			first_front_index += 1
		else:
			set_weather(choose_weather(), 17.0)
	apply_conditions(delta)


func clear_override() -> void:
	cloud_override = -1.0
	surface_override = Vector3(-1., -1., -1.)
	apply_conditions(0.0)


func weights_for(longitude: float) -> PackedFloat32Array:
	var warmth := .5 - .5 * sin(longitude)
	var spring := maxf(0.0, -cos(longitude + .6))
	return PackedFloat32Array([3.0, lerpf(3.5, 2.5, warmth), 1.6,
		lerpf(2.2, .42, warmth), lerpf(2.0, 3.2, warmth), lerpf(.42, 2.0, warmth) + spring * .72,
		lerpf(2.1, .9, warmth), 2.1, lerpf(.65, 1.8, warmth)])


func choose_weather() -> int:
	var weights := weights_for(solar_longitude)
	weights[target] = 0.0
	return rng.rand_weighted(weights)


func set_weather(next: int, blend_seconds: float = 17.0) -> void:
	previous_clouds = profile
	previous_surface = Vector3(precipitation, fog_density, wind_strength)
	target = clampi(next, 0, NAMES.size() - 1)
	front_time = 0.0
	transition = maxf(.001, blend_seconds)
	front_duration = transition + rng.randf_range(25.0, 49.0)
	if blend_seconds <= 0.0:
		front_time = transition
		apply_conditions(0.0)


func apply_conditions(delta: float) -> void:
	var weight := smoothstep(0.0, transition, front_time)
	profile = previous_clouds.lerp(CLOUDS[target], weight)
	var conditions := previous_surface.lerp(SURFACE[target], weight)
	if cloud_override >= 0.0:
		profile.x = cloud_override
	for index in 3:
		if surface_override[index] >= 0.0:
			conditions[index] = surface_override[index]
	precipitation = conditions.x
	fog_density = conditions.y
	wind_strength = conditions.z
	var angle := 1.05 * sin(solar_longitude)
	wind_direction = Vector2(.82, .57).normalized().rotated(angle)
	cloud_time += delta * lerpf(.66, 1.21, wind_strength)
	dampness = clampf(dampness + delta * (precipitation * .105 - (1.0 - precipitation) * .019), 0.0, 1.0)
	sky.set_shader_parameter("cloud_profile", profile)
	sky.set_shader_parameter("weather_seconds", cloud_time)
	if reported < 0 or (reported != target and weight >= .5):
		reported = target
		conditions_changed.emit(NAMES[reported])
