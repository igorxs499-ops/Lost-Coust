extends Node

const CoastWeather := preload("res://scripts/CoastWeather.gd")
const Orbit := preload("res://scripts/CoastOrbit.gd")

signal clock_changed(text: String)
signal season_changed(name: String)

const UPDATE_INTERVAL := 0.10
const CALENDAR := "user://calendario_costeiro.cfg"
const DAY_SKY := Vector3(.095, .32, .635)
const NIGHT_SKY := Vector3(.012, .025, .069)
const DAY_HORIZON := Vector3(.55, .684, .77)
const NIGHT_HORIZON := Vector3(.049, .078, .136)

@export_range(60.0, 86400.0, 1.0) var day_duration_seconds := 720.0
@export_range(0.0, 23.99, 0.01) var start_hour := 6.20
@export_range(-65.0, -5.0, 0.1) var latitude_degrees := -28.0
@export_range(4.0, 365.0, 1.0) var days_per_year := 12.0

var hour := 0.0
var solar_direction := Vector3.UP
var lunar_direction := Vector3.UP
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var coast_environment: Environment
var coast_weather: CoastWeather
var materials: Array[ShaderMaterial] = []
var time_since_update := 0.0
var displayed_minute := -1
var orbital_progress := .625
var longitude := 0.0
var current_season := -1
var seconds_since_save := 0.0
var calendar_speed := 1.0
var sun_multiplier := 1.0


func configure(solar_light: DirectionalLight3D, lunar_light: DirectionalLight3D, environment: Environment, weather: CoastWeather) -> void:
	sun = solar_light
	moon = lunar_light
	coast_environment = environment
	coast_weather = weather
	materials.push_back(environment.sky.sky_material)
	hour = start_hour
	var calendar := ConfigFile.new()
	if calendar.load(CALENDAR) == OK:
		var saved_hour: Variant = calendar.get_value("enseada", "hora", start_hour)
		var saved_orbit: Variant = calendar.get_value("enseada", "orbita", .625)
		if typeof(saved_hour) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(saved_hour)):
			hour = fposmod(float(saved_hour), 24.0)
		if typeof(saved_orbit) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(saved_orbit)):
			orbital_progress = fposmod(float(saved_orbit), 1.0)
	apply_light()


func register_water(material: ShaderMaterial) -> void:
	materials.push_back(material)


func set_lightning_flash(strength: float) -> void:
	for material in materials:
		material.set_shader_parameter("coast_lightning", strength)


func _process(delta: float) -> void:
	if sun == null:
		return
	hour = fposmod(hour + delta * calendar_speed * 24.0 / day_duration_seconds, 24.0)
	orbital_progress = fposmod(orbital_progress + delta * calendar_speed / (day_duration_seconds * days_per_year), 1.0)
	seconds_since_save += delta
	if seconds_since_save >= 60.0:
		seconds_since_save = 0.0
		save_calendar()
	time_since_update += delta
	if time_since_update >= UPDATE_INTERVAL:
		time_since_update = fposmod(time_since_update, UPDATE_INTERVAL)
		apply_light()


func set_hour(value: float) -> void:
	hour = fposmod(value, 24.0)
	if sun != null:
		apply_light()


func direction_at(value: float) -> Vector3:
	return Orbit.direction(value, deg_to_rad(latitude_degrees), Orbit.declination(longitude))


func set_orbital_progress(progress: float) -> void:
	orbital_progress = fposmod(progress, 1.0)
	if sun != null:
		apply_light()


func advance_season() -> void:
	var next := (current_season + 1) % Orbit.SEASONS.size()
	set_orbital_progress(Orbit.orbital_progress((next + .5) * PI * .5))
	save_calendar()


func save_calendar() -> void:
	var calendar := ConfigFile.new()
	calendar.set_value("enseada", "hora", hour)
	calendar.set_value("enseada", "orbita", orbital_progress)
	var temporary := CALENDAR + ".tmp"
	if calendar.save(temporary) == OK:
		DirAccess.rename_absolute(temporary, CALENDAR)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST] and sun != null:
		save_calendar()


func _exit_tree() -> void:
	if coast_environment != null:
		save_calendar()


func apply_light() -> void:
	longitude = Orbit.solar_longitude(orbital_progress)
	coast_weather.solar_longitude = longitude
	var next_season := Orbit.season(longitude)
	if next_season != current_season:
		current_season = next_season
		season_changed.emit(Orbit.SEASONS[current_season])
	solar_direction = direction_at(hour)
	lunar_direction = Orbit.direction(hour + 11.2, deg_to_rad(latitude_degrees), deg_to_rad(3.0)).rotated(Vector3.UP, .16)
	var altitude := solar_direction.y
	var daylight := smoothstep(-.12, .24, altitude)
	var twilight := smoothstep(-.21, .005, altitude) * (1.0 - smoothstep(.085, .32, altitude))
	var direct := smoothstep(-.012, .34, altitude)
	var moonlight := smoothstep(.01, .39, lunar_direction.y) * (1.0 - smoothstep(-.17, .055, altitude))
	var morning := hour < 12.0
	var near_horizon := Color("#ffbe83") if morning else Color("#ff976e")
	var solar_tint := near_horizon.lerp(Color("#fff0db"), smoothstep(-.025, .59, altitude))
	var lunar_tint := Color("#b7d0ff")
	var cloud_shade := coast_weather.solar_transmission(solar_direction)

	# A mesma trajetória posiciona as luzes e os reflexos no mar.
	sun.look_at(sun.global_position - solar_direction)
	sun.light_color = solar_tint
	sun.light_energy = 1.19 * direct * cloud_shade * sun_multiplier
	sun.visible = direct > .001
	moon.look_at(moon.global_position - lunar_direction)
	moon.light_color = lunar_tint
	moon.light_energy = .33 * moonlight
	moon.visible = moonlight > .001

	var ambient := Color("#91ace6").lerp(Color("#a8c9ef"), daylight)
	coast_environment.ambient_light_color = ambient.lerp(Color("#e5b9aa"), twilight * .36)
	var ambient_energy := lerpf(.20, .53, daylight) + twilight * .07
	coast_environment.ambient_light_energy = ambient_energy * lerpf(.76, 1.0, cloud_shade)
	var zenith := NIGHT_SKY.lerp(DAY_SKY, daylight)
	var horizon := NIGHT_HORIZON.lerp(DAY_HORIZON, daylight)
	var dusk_color := Vector3(.62, .25, .25)
	var dawn_color := Vector3(.59, .34, .27)
	horizon = horizon.lerp(dawn_color if morning else dusk_color, twilight * .61)
	coast_environment.fog_light_color = Color(horizon.x, horizon.y, horizon.z)
	coast_environment.fog_density = lerpf(.0014, .0019, daylight) + twilight * .00065 + coast_weather.fog_density

	for material in materials:
		material.set_shader_parameter("sun_direction", solar_direction)
		material.set_shader_parameter("sun_tint", solar_tint)
		material.set_shader_parameter("sun_strength", direct)
		material.set_shader_parameter("cloud_solar_transmission", cloud_shade)
		material.set_shader_parameter("moon_direction", lunar_direction)
		material.set_shader_parameter("moon_strength", moonlight)
		material.set_shader_parameter("sky_zenith", zenith)
		material.set_shader_parameter("sky_horizon", horizon)
		material.set_shader_parameter("daylight", daylight)
		material.set_shader_parameter("twilight", twilight)
		material.set_shader_parameter("coastal_rain", coast_weather.precipitation)
		material.set_shader_parameter("coastal_mist", coast_weather.fog_density)

	var minute := mini(1439, floori(hour * 60.0))
	if minute != displayed_minute:
		displayed_minute = minute
		clock_changed.emit("%02d:%02d" % [floori(hour), minute % 60])
