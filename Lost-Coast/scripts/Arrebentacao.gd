extends RefCounted


const Beach:= preload("res://scripts/Beach.gd")
const WIDTH:= 43
const LENGTH:= 111
const X_STEP:= 7.5
const Z_STEP:= 0.4
const X_MIN:= -157.5
const Z_MIN:= -24.0
const FULL_WEIGHT:= Vector2(130.0, -13.0)
const LANDWARD_FADE:= Vector2(12.0, 19.0)
const STEP:= 1.0 / 30.0
const INITIAL_STATE:= "res://assets/costa_inicial.bin"
const G:= 9.81
const LEVEL:= 1.72
const MIN_DEPTH:= 0.006

var bottom:= PackedFloat32Array()
var depth:= PackedFloat32Array()
var momentum:= PackedFloat32Array()
var foam:= PackedFloat32Array()
var mass_flux:= PackedFloat32Array()
var pressure_left:= PackedFloat32Array()
var pressure_right:= PackedFloat32Array()
var next_foam:= PackedFloat32Array()
var sediment_wet:= PackedFloat32Array()
var pixels:= PackedByteArray()
var wet_pixels:= PackedByteArray()
var edge_pixels:= PackedByteArray()
var wet_edge:= PackedFloat32Array()
var edge_speed:= PackedFloat32Array()
var texture_map: ImageTexture
var wet_map: ImageTexture
var edge_map: ImageTexture
var clock:= 0.0
var incoming_scale := 1.0

func setup(beach: Beach, use_initial_state:= true) -> void :
	var count:= WIDTH * LENGTH
	bottom.resize(count)
	depth.resize(count)
	momentum.resize(count)
	foam.resize(count)
	next_foam.resize(count)
	sediment_wet.resize(count)
	pixels.resize(count * 8)
	wet_pixels.resize(count)
	edge_pixels.resize(WIDTH * 4)
	wet_edge.resize(WIDTH)
	edge_speed.resize(WIDTH)
	mass_flux.resize(LENGTH + 1)
	pressure_left.resize(LENGTH + 1)
	pressure_right.resize(LENGTH + 1)
	refresh_bed(beach)
	if not use_initial_state or not restore_initial_state():
		for i in count:
			depth[i] = maxf(0.0, LEVEL - bottom[i])
		for column in WIDTH:
			wet_edge[column] = find_wet_edge(column)
		for i in roundi(10.0 / STEP):
			advance(STEP)
	texture_map = ImageTexture.create_from_image(make_image())
	wet_map = ImageTexture.create_from_image(make_wet_image())
	edge_map = ImageTexture.create_from_image(make_edge_image())

func restore_initial_state() -> bool:
	var file:= FileAccess.open(INITIAL_STATE, FileAccess.READ)
	if file == null or not is_equal_approx(file.get_double(), STEP):
		return false
	var cached_bed = file.get_var()
	if not cached_bed is PackedFloat32Array or cached_bed.size() != bottom.size():
		return false
	for i in bottom.size():
		if absf(bottom[i] - cached_bed[i]) > 0.001:
			return false
	var fields: Array[PackedFloat32Array] = []
	for expected in [WIDTH * LENGTH, WIDTH * LENGTH, WIDTH * LENGTH, WIDTH * LENGTH, WIDTH, WIDTH]:
		var field = file.get_var()
		if not field is PackedFloat32Array or field.size() != expected:
			return false
		fields.append(field)
	depth = fields[0]
	momentum = fields[1]
	foam = fields[2]
	sediment_wet = fields[3]
	wet_edge = fields[4]
	edge_speed = fields[5]
	clock = file.get_double()
	return true

func save_initial_state() -> Error:
	var file:= FileAccess.open(INITIAL_STATE, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_double(STEP)
	for field in [bottom, depth, momentum, foam, sediment_wet, wet_edge, edge_speed]:
		file.store_var(field)
	file.store_double(clock)
	return file.get_error()

func refresh_bed(beach: Beach) -> void :
	for column in WIDTH:
		var x:= X_MIN + column * X_STEP
		var offset:= Beach.shore_offset(x)
		for row in LENGTH:
			var p:= Vector2(x, Z_MIN + row * Z_STEP + offset)
			bottom[column * LENGTH + row] = beach.surface(p)

func refresh_changed_bed(beach: Beach, samples: Dictionary[Vector2i, bool]) -> void :
	var refreshed: Dictionary[int, bool] = {}
	for sample in samples:
		var point:= Beach.ORIGIN + Vector2(sample) * Beach.CELL
		var first_column:= maxi(0, ceili((point.x - Beach.CELL - X_MIN) / X_STEP))
		var end_column:= mini(WIDTH, floori((point.x + Beach.CELL - X_MIN) / X_STEP) + 1)
		for column in range(first_column, end_column):
			var x:= X_MIN + column * X_STEP
			var base_z:= Z_MIN + Beach.shore_offset(x)
			var first_row:= maxi(0, ceili((point.y - Beach.CELL - base_z) / Z_STEP))
			var end_row:= mini(LENGTH, floori((point.y + Beach.CELL - base_z) / Z_STEP) + 1)
			for row in range(first_row, end_row):
				var index:= column * LENGTH + row
				if not refreshed.has(index):
					bottom[index] = beach.surface(Vector2(x, base_z + row * Z_STEP))
					refreshed[index] = true

func configure_material(material: ShaderMaterial) -> void :
	material.set_shader_parameter("terrain_origin", Beach.ORIGIN)
	material.set_shader_parameter("terrain_limit", Beach.END)
	material.set_shader_parameter("terrain_cell", Beach.CELL)
	material.set_shader_parameter("height_range", Beach.HEIGHT_RANGE)
	material.set_shader_parameter("surf_origin", Vector2(X_MIN, Z_MIN))
	material.set_shader_parameter("surf_cell", Vector2(X_STEP, Z_STEP))
	material.set_shader_parameter("surf_count", Vector2(WIDTH, LENGTH))
	material.set_shader_parameter("surf_full_weight", FULL_WEIGHT)
	material.set_shader_parameter("surf_landward_fade", LANDWARD_FADE)

func coordinates(p: Vector2) -> Vector2:
	return Vector2(p.x, p.y - Beach.shore_offset(p.x))

func weight(p: Vector2) -> float:
	return smoothstep(Z_MIN, FULL_WEIGHT.y, p.y)\
	* (1.0 - smoothstep(LANDWARD_FADE.x, LANDWARD_FADE.y, p.y))\
	* (1.0 - smoothstep(FULL_WEIGHT.x, - X_MIN, absf(p.x)))

func advance(dt: float) -> void :
	clock += dt
	var ratio:= dt / Z_STEP
	for column in WIDTH:
		var start:= column * LENGTH
		var x:= X_MIN + column * X_STEP
		var phase:= clock * TAU / 7.2 + x * 0.061 + 0.25 * sin(x * 0.17)
		var group:= 0.63 + 0.09 * sin(clock * TAU / 17.8 + x * 0.039)
		var incoming:= (group * sin(phase) + 0.092 * sin(phase * 2.0 + 0.44) + 0.11 * sin(clock * TAU / 22.0 + x * 0.038 - 0.65)) * incoming_scale

		var celerity:= sqrt(G * maxf(0.1, LEVEL - bottom[start]))
		var outgoing:= 0.5 * (depth[start] + bottom[start] - LEVEL - momentum[start] / celerity)
		var boundary:= maxf(0.04, LEVEL + incoming + outgoing - bottom[start])
		var boundary_q:= (incoming - outgoing) * celerity
		for face in LENGTH + 1:
			var li:= start + maxi(face - 1, 0)
			var ri:= start + mini(face, LENGTH - 1)
			var hl:= boundary if face == 0 else depth[li]
			var hr:= depth[ri]
			var ql:= boundary_q if face == 0 else momentum[li]
			var qr:= - momentum[ri] if face == LENGTH else momentum[ri]
			var ul:= ql / maxf(hl, 0.019)
			var ur:= qr / maxf(hr, 0.019)
			var bed:= maxf(bottom[li], bottom[ri])
			var left:= maxf(0.0, hl + bottom[li] - bed)
			var right:= maxf(0.0, hr + bottom[ri] - bed)
			var speed:= maxf(absf(ul) + sqrt(G * left), absf(ur) + sqrt(G * right))
			var discharge_l:= left * ul
			var discharge_r:= right * ur
			mass_flux[face] = 0.5 * (discharge_l + discharge_r - speed * (right - left))
			var gravity_flux:= 0.5 * (discharge_l * ul + discharge_r * ur - speed * (discharge_r - discharge_l))
			pressure_left[face] = gravity_flux + 0.25 * G * (right * right - left * left + 2.0 * hl * hl)
			pressure_right[face] = gravity_flux + 0.25 * G * (left * left - right * right + 2.0 * hr * hr)
		for row in LENGTH:
			var k:= start + row
			var h:= maxf(0.0, depth[k] - ratio * (mass_flux[row + 1] - mass_flux[row]))
			var q:= momentum[k] - ratio * (pressure_left[row + 1] - pressure_right[row])
			if h < MIN_DEPTH:
				q = 0.0
			else:
				q = clampf(q, -4.0 * h, 4.0 * h) / (1.0 + dt * 0.32 * absf(q) / (h * h + 0.025))
			var velocity:= q / maxf(h, 0.03)
			var relative:= clampf(row - velocity * ratio, 0.0, LENGTH - 1.001)
			var other:= floori(relative)
			var carried:= lerpf(foam[start + other], foam[start + other + 1], relative - other) * smoothstep(0.008, 0.034, h)
			var front:= clampf((mass_flux[row] - mass_flux[row + 1]) * 4.3, 0.0, 1.0)
			var beach_face:= smoothstep(0.016, 0.075, h) * (1.0 - smoothstep(0.67, 1.36, h))
			var breaking:= beach_face * smoothstep(0.33, 1.32, velocity + front * 1.03)
			next_foam[k] = maxf(carried * exp( - dt * 0.53), breaking * 0.82)
			sediment_wet[k] = maxf(sediment_wet[k] * (1.0 - dt * 0.058), smoothstep(0.009, 0.057, h))
			depth[k] = h
			momentum[k] = q
		var edge:= find_wet_edge(column)
		edge_speed[column] = lerpf(edge_speed[column], clampf((edge - wet_edge[column]) / dt, -4.0, 4.0), dt * 7.0)
		wet_edge[column] = edge
	var old:= foam
	foam = next_foam
	next_foam = old

func find_wet_edge(column: int) -> float:
	var start:= column * LENGTH
	const LIMIT:= 0.023
	for row in range(1, LENGTH):
		var d:= depth[start + row]
		if d <= LIMIT:
			var previous_depth:= depth[start + row - 1]
			var mix_: float = clampf((previous_depth - LIMIT) / maxf(previous_depth - d, 1e-05), 0.0, 1.0)
			return Z_MIN + (row - 1 + mix_) * Z_STEP
	return Z_MIN + (LENGTH - 1) * Z_STEP

func make_edge_image() -> Image:
	for column in WIDTH:
		edge_pixels.encode_half(column * 4, wet_edge[column])
		edge_pixels.encode_half(column * 4 + 2, edge_speed[column])
	return Image.create_from_data(WIDTH, 1, false, Image.FORMAT_RGH, edge_pixels)

func make_image() -> Image:
	for row in LENGTH:
		for column in WIDTH:
			var i:= column * LENGTH + row
			var pixel:= (row * WIDTH + column) * 8
			pixels.encode_half(pixel, cell_level(i))
			pixels.encode_half(pixel + 2, foam[i])
			pixels.encode_half(pixel + 4, momentum[i] / maxf(depth[i], 0.02) * 0.115)
	return Image.create_from_data(WIDTH, LENGTH, false, Image.FORMAT_RGBAH, pixels)

func make_wet_image() -> Image:
	for row in LENGTH:
		for column in WIDTH:
			wet_pixels[row * WIDTH + column] = roundi(clampf(sediment_wet[column * LENGTH + row], 0.0, 1.0) * 255.0)
	return Image.create_from_data(WIDTH, LENGTH, false, Image.FORMAT_R8, wet_pixels)

func level_at(p: Vector2) -> float:
	var u:= clampf((p.x - X_MIN) / X_STEP, 0.0, WIDTH - 1.001)
	var v:= clampf((p.y - Z_MIN) / Z_STEP, 0.0, LENGTH - 1.001)
	var x:= floori(u)
	var z:= floori(v)
	var i:= x * LENGTH + z
	var first:= lerpf(cell_level(i), cell_level(i + 1), v - z)
	var second:= lerpf(cell_level(i + LENGTH), cell_level(i + LENGTH + 1), v - z)
	return lerpf(first, second, u - x)

func cell_level(index: int) -> float:
	return depth[index] + bottom[index] if depth[index] >= MIN_DEPTH else minf(bottom[index] - 0.17, LEVEL)


func flow_at(p: Vector2) -> float:
	var u := clampf((p.x - X_MIN) / X_STEP, 0., WIDTH - 1.001)
	var v := clampf((p.y - Z_MIN) / Z_STEP, 0., LENGTH - 1.001)
	var x := floori(u)
	var z := floori(v)
	var i := x * LENGTH + z
	var first := lerpf(cell_flow(i), cell_flow(i + 1), v - z)
	var second := lerpf(cell_flow(i + LENGTH), cell_flow(i + LENGTH + 1), v - z)
	return lerpf(first, second, u - x)


func cell_flow(index: int) -> float:
	return clampf(momentum[index] / maxf(depth[index], .04), -1.8, 1.8)
