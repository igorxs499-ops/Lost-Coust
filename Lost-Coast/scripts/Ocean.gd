extends Node3D
const Surf:= preload("res://scripts/Arrebentacao.gd")
const Beach:= preload("res://scripts/Beach.gd")
const FootSpray := preload("res://scripts/RespingosDaMarcha.gd")
const DiveBubbles := preload("res://scripts/BolhasDeMergulho.gd")
const Currents := preload("res://scripts/CorrentesMaritimas.gd")

const SIZE:= Vector2(66.0, 30.0)
const HALF:= SIZE * 0.5
const GRID:= Vector2i(133, 61)
const CELL:= 0.5
const LEVEL:= 1.72
const DENSITY:= 1025.0
const GRAVITY:= 9.8
const RIPPLE_SPEED:= 2.65
const DEFAULT_SWELL := 0.34
const BREAKER_REFERENCE_SWELL := 0.57
const WADING_PULSES := 6
const PULSE_LIFE := 1.22

var clock:= 0.0
var sea:= DEFAULT_SWELL
var target_sea:= DEFAULT_SWELL
var weather_swell := 1.0
var bands:= PackedVector4Array()
var phases:= PackedFloat32Array([0.0, 1.4, 3.1, 2.2, 4.8, 0.4])
var height:= PackedFloat32Array()
var previous:= PackedFloat32Array()
var scratch:= PackedFloat32Array()
var left:= PackedInt32Array()
var right:= PackedInt32Array()
var up:= PackedInt32Array()
var down:= PackedInt32Array()
var field: ImageTexture
var materials: Array[ShaderMaterial] = []
var upload_frame:= 0
var surf_time:= 0.0
var ripple_time:= 0.0
var coast:= Surf.new()
var beach: Beach
var ripple_center:= Vector2(0.0, -7.0)
var foot_spray: FootSpray
var bubbles: DiveBubbles
var wading_pulses := PackedVector4Array()
var pulse_flows := PackedVector4Array()
var pulse_index := 0
var pulse_until := 0.0
var wake_sample := Vector4.ZERO
var wake_direction := Vector2.DOWN
var wake_updated := -1.0
var wake_strength := 0.0
var wading_visible := false
var wake_upload := 0.0
var treading_pulses := PackedVector4Array([Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO])
var treading_index := 0

func connect_beach(ground: Beach) -> void :
	beach = ground
	coast.setup(ground)
	coast.configure_material(ground.sand_material)
	ground.sand_material.set_shader_parameter("wet_field", coast.wet_map)
	ground.relief_updated.connect( func(samples: Dictionary[Vector2i, bool]) -> void :
		coast.refresh_changed_bed(ground, samples))

func _init() -> void :
	wading_pulses.resize(WADING_PULSES)
	pulse_flows.resize(WADING_PULSES)
	var directions:= [Vector2(1, 0.38), Vector2(0.49, 1), Vector2( - 0.72, 1), Vector2(0.86, 0.5), Vector2(0.26, -1), Vector2( - 0.68, 0.82)]
	var wavelengths:= [5.8, 3.7, 2.6, 1.7, 1.03, 0.66]
	var amplitudes:= [0.205, 0.116, 0.073, 0.041, 0.021, 0.012]
	for i in directions.size():
		var k:= TAU / float(wavelengths[i])
		var d: Vector2 = directions[i].normalized() * k
		bands.append(Vector4(d.x, d.y, amplitudes[i], sqrt(GRAVITY * k) * 0.84))
	var cells:= GRID.x * GRID.y
	height.resize(cells)
	previous.resize(cells)
	scratch.resize(cells)
	left.resize(cells)
	right.resize(cells)
	up.resize(cells)
	down.resize(cells)
	for j in GRID.y:
		for i in GRID.x:
			var p:= j * GRID.x + i
			left[p] = p - 1 if i > 0 else p + 1
			right[p] = p + 1 if i < GRID.x - 1 else p - 1
			up[p] = p - GRID.x if j > 0 else p + GRID.x
			down[p] = p + GRID.x if j < GRID.y - 1 else p - GRID.x
	var image:= Image.create_from_data(GRID.x, GRID.y, false, Image.FORMAT_RF, height.to_byte_array())
	field = ImageTexture.create_from_image(image)

func register(material: ShaderMaterial) -> void :
	materials.append(material)
	coast.configure_material(material)
	material.set_shader_parameter("wave_bands", bands)
	material.set_shader_parameter("wave_phases", phases)
	material.set_shader_parameter("ripple_field", field)
	material.set_shader_parameter("sea_state", sea)
	material.set_shader_parameter("simulation_time", clock)
	material.set_shader_parameter("ripple_center", ripple_center)
	material.set_shader_parameter("surf_field", coast.texture_map)
	material.set_shader_parameter("edge_field", coast.edge_map)

func _physics_process(delta: float) -> void :
	clock += delta
	sea = move_toward(sea, target_sea * weather_swell, delta * 0.42)
	coast.incoming_scale = sea / BREAKER_REFERENCE_SWELL
	if beach:
		surf_time += delta
		if surf_time >= Surf.STEP - 1e-06:
			coast.advance(Surf.STEP)
			surf_time = maxf(0.0, surf_time - Surf.STEP)
			coast.texture_map.update(coast.make_image())
			coast.edge_map.update(coast.make_edge_image())
			upload_frame += 1
			if upload_frame % 4 == 0:
				coast.wet_map.update(coast.make_wet_image())
	if ripple_time > 0.0:
		ripple_time -= delta
		if ripple_time > 0.0:
			step_ripple(delta)
		else:
			clear_ripples()
	if foot_spray != null:
		foot_spray.advance(delta, surface)
	if bubbles != null:
		bubbles.advance(delta, surface)
	update_wading_waves(delta)
	for material in materials:
		material.set_shader_parameter("simulation_time", clock)
		material.set_shader_parameter("sea_state", sea)

func step_ripple(delta: float) -> void :
	var courant:= pow(RIPPLE_SPEED * delta / CELL, 2.0)
	var decay:= exp( - delta * 0.84)
	for p in height.size():
		var center:= height[p]
		var laplacian:= height[left[p]] + height[right[p]] + height[up[p]] + height[down[p]] - 4.0 * center
		scratch[p] = (center + (center - previous[p]) * decay + courant * laplacian) * 0.99992
	var old:= previous
	previous = height
	height = scratch
	scratch = old
	field.update(Image.create_from_data(GRID.x, GRID.y, false, Image.FORMAT_RF, height.to_byte_array()))

func surface(p: Vector2) -> float:
	var swell:= 0.0
	for i in bands.size():
		var b:= bands[i]
		swell += b.z * sin(b.x * p.x + b.y * p.y - b.w * clock + phases[i])
	var open_sea:= LEVEL + swell * sea
	if not beach or not beach.contains(p):
		return open_sea + ripple_at(p) + wading_height(p, 1.0)
	var coastal_point:= coast.coordinates(p)
	var base:= lerpf(open_sea, coast.level_at(coastal_point), coast.weight(coastal_point))
	var column := base - beach.surface(p)
	return base + ripple_at(p) * smoothstep(0.018, 0.24, column) + wading_height(p, column)

func current_at(point: Vector2, body_y: float, bed_y: float) -> Vector3:
	return Currents.sample(point, LEVEL - bed_y, LEVEL - body_y, clock)


func wading_height(point: Vector2, column: float) -> float:
	if clock >= pulse_until or column <= .018 or point.distance_squared_to(Vector2(wake_sample.x, wake_sample.y)) > 40.:
		return 0.
	var wave := 0.
	for i in WADING_PULSES:
		var pulse := wading_pulses[i]
		var age := clock - pulse.z
		if pulse.w <= .001 or age < 0. or age >= PULSE_LIFE:
			continue
		var flow := pulse_flows[i]
		var drift := Vector2(flow.x, flow.y)
		var offset := point - Vector2(pulse.x, pulse.y) - drift * age
		var radial := offset.length()
		var heading := drift / maxf(.001, drift.length())
		var alignment := offset.dot(heading) / maxf(.045, radial)
		var width := .105 + .125 * age
		var radius := .095 + age * flow.z
		var x := (radial * (1. - flow.w * alignment * alignment) - radius) / width
		if absf(x) < 2.65:
			var life := (1. - smoothstep(.47, PULSE_LIFE, age)) * smoothstep(0., .065, age)
			wave += pulse.w * life / (1. + radius * .65) * width * x * exp(-x * x)
	return wave * smoothstep(.018, .13, column)


func ripple_at(p: Vector2) -> float:
	if ripple_time <= 0.0 or not Rect2(ripple_center - HALF, SIZE).has_point(p):
		return 0.0
	var pos:= ((p - ripple_center + HALF) / CELL).clamp(Vector2.ZERO, Vector2(GRID - Vector2i(1, 1)))
	var x:= mini(floori(pos.x), GRID.x - 2)
	var z:= mini(floori(pos.y), GRID.y - 2)
	var index:= z * GRID.x + x
	var a:= lerpf(height[index], height[index + 1], pos.x - x)
	var b:= lerpf(height[index + GRID.x], height[index + GRID.x + 1], pos.x - x)
	return lerpf(a, b, pos.y - z)

func water_velocity(p: Vector2) -> Vector3:
	var result:= Vector3.ZERO
	for i in bands.size():
		var b:= bands[i]
		var d:= Vector2(b.x, b.y).normalized()
		var phase:= b.x * p.x + b.y * p.y - b.w * clock + phases[i]
		result += Vector3(d.x * sin(phase), - cos(phase), d.y * sin(phase)) * b.z * b.w * sea
	return result

func wading_current(point: Vector2) -> Vector3:
	var swell := water_velocity(point)
	if beach == null or not beach.contains(point):
		return swell
	var sample := coast.coordinates(point)
	var weight := coast.weight(sample)
	if weight <= .001:
		return swell
	var slope := Beach.shore_offset(point.x + .5) - Beach.shore_offset(point.x - .5)
	var onshore := Vector3(-slope, 0., 1.).normalized()
	return swell.lerp(onshore * coast.flow_at(sample), weight)


func wading_wake(point: Vector2, motion: Vector3, column: float, blend: float) -> void:
	var current := wading_current(point)
	var relative := Vector2(motion.x, motion.z) - Vector2(current.x, current.z) * .57
	var speed := relative.length()
	if speed > .10:
		var direction := relative / speed
		var faced := atan2(wake_direction.x, wake_direction.y)
		var aiming := atan2(direction.x, direction.y)
		var angle := lerp_angle(faced, aiming, .20)
		wake_direction = Vector2(sin(angle), cos(angle))
	var movement := smoothstep(.065, .25, Vector2(motion.x, motion.z).length())
	var strength := blend * movement * smoothstep(.10, .78, speed) * smoothstep(.028, .26, column)
	wake_sample = Vector4(point.x, point.y, strength, column)
	wake_updated = clock


func update_wading_waves(delta: float) -> void:
	var target := wake_sample.z if clock - wake_updated < .07 else 0.0
	wake_strength = move_toward(wake_strength, target, delta * 6.)
	var visible_now := wake_strength > .006 or clock < pulse_until
	if visible_now != wading_visible:
		wading_visible = visible_now
		for material in materials:
			material.set_shader_parameter("wading_active", wading_visible)
	if not wading_visible:
		return
	# The coat of ripples is shaded analytically. The touchscreen's larger
	# waves can still use their height field without running it on every step.
	wake_upload += delta
	if wake_upload < 1.0 / 30.0 - .00001:
		return
	wake_upload -= 1.0 / 30.0
	var body := Vector4(wake_sample.x, wake_sample.y, wake_strength, wake_sample.w)
	for material in materials:
		material.set_shader_parameter("wading_body", body)
		material.set_shader_parameter("wading_heading", wake_direction)


func foot_impact(point: Vector2, motion: Vector3, column: float, foot_velocity: Vector3) -> void:
	var current := wading_current(point)
	var sweep := (foot_velocity - current).slide(Vector3.UP).limit_length(2.8)
	var relative := (motion - current * .67).slide(Vector3.UP)
	var down := clampf(current.y - foot_velocity.y, 0., 1.4)
	var spray_motion := relative * .72 + sweep * .28
	spray(point, spray_motion, column, down, current)

	var energy := relative.length_squared() * .57 + sweep.length_squared() * .19 + down * down * .72
	var strength := (.045 + .034 * minf(energy, 2.7)) * smoothstep(.025, .14, column)
	var celerity := sqrt(GRAVITY * clampf(column, .035, 1.08)) * .78
	var drift := Vector2(current.x, current.z) * .48 + Vector2(spray_motion.x, spray_motion.z) * .15
	var stretch := lerpf(.07, .23, smoothstep(.18, 1.9, relative.length()))
	wading_pulses[pulse_index] = Vector4(point.x, point.y, clock, strength)
	pulse_flows[pulse_index] = Vector4(drift.x, drift.y, celerity, stretch)
	pulse_index = (pulse_index + 1) % WADING_PULSES
	pulse_until = clock + PULSE_LIFE
	for material in materials:
		material.set_shader_parameter("wading_pulses", wading_pulses)
		material.set_shader_parameter("wading_pulse_flows", pulse_flows)


func spray(point: Vector2, motion: Vector3, column: float, down: float, current: Vector3) -> void:
	spray_pool().impact(Vector3(point.x, surface(point), point.y), motion, column, down, current)


func spray_pool() -> FootSpray:
	if foot_spray == null:
		foot_spray = FootSpray.new()
		foot_spray.name = "RespingosDaMarcha"
		add_child(foot_spray)
	if not materials.is_empty():
		foot_spray.sync_light(materials[0])
	return foot_spray


func exit_drops(point: Vector3, motion: Vector3, floor_y: float, count: int) -> void:
	spray_pool().drip(point, motion, floor_y, count)


func dive_splash(point: Vector2, heading: Vector3) -> void:
	spray(point, heading * .48, .70, .24, wading_current(point))
	treading_ripple(point, .20)


func dive_bubbles(point: Vector3, motion: Vector3, count: int, size := 1.0) -> void:
	if bubbles == null:
		bubbles = DiveBubbles.new()
		bubbles.name = "BolhasDeMergulho"
		add_child(bubbles)
	bubbles.emit_bubbles(point, motion, count, size)


func treading_ripple(point: Vector2, stroke_foam := 0.0) -> void:
	treading_pulses[treading_index] = Vector4(point.x, point.y, clock, stroke_foam)
	treading_index = (treading_index + 1) % treading_pulses.size()
	for material in materials:
		material.set_shader_parameter("treading_pulses", treading_pulses)
		material.set_shader_parameter("treading_area", Vector3(point.x, point.y, clock + 1.15))


func disturb(p: Vector2, amplitude: float, radius: float) -> void :
	if not Rect2(ripple_center - HALF + Vector2.ONE * 2.0, SIZE - Vector2.ONE * 4.0).has_point(p):
		clear_ripples()
		ripple_center = p
		field.update(Image.create_from_data(GRID.x, GRID.y, false, Image.FORMAT_RF, height.to_byte_array()))
		for material in materials:
			material.set_shader_parameter("ripple_center", ripple_center)
	ripple_time = 9.0
	for material in materials:
		material.set_shader_parameter("ripple_active", true)
	var center:= (p - ripple_center + HALF) / CELL
	var extent:= ceili(radius / CELL)
	var point:= Vector2i(center.round())
	for z in range(maxi(0, point.y - extent), mini(GRID.y, point.y + extent + 1)):
		for x in range(maxi(0, point.x - extent), mini(GRID.x, point.x + extent + 1)):
			var distance:= Vector2(x, z).distance_to(center) * CELL / radius
			if distance < 1.0:
				var weight:= pow(1.0 - distance * distance, 2)
				height[z * GRID.x + x] += amplitude * weight

func clear_ripples() -> void :
	ripple_time = 0.0
	for material in materials:
		material.set_shader_parameter("ripple_active", false)
	height.fill(0.0)
	previous.fill(0.0)
	scratch.fill(0.0)
