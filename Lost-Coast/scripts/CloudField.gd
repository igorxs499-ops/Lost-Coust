extends RefCounted

# Cópia R8, em ordem Z/Y/X, do volume nuvens.res. Permite ler o mesmo ruído
# usado no shader sem sincronizar a GPU durante o jogo.
const SIDE := 64
const PLANE := SIDE * SIDE
const UINT_MASK := 0xffffffff
const MODEL_MASK := 16383

var noise: PackedByteArray = FileAccess.get_file_as_bytes("res://assets/nuvens_density.bin")
var origin := Vector3.ZERO
var seed := 0


func cell_key(cell: Vector2i) -> int:
	var key := (cell.x * 73856093 ^ cell.y * 19349663 ^ seed) & UINT_MASK
	key = ((key ^ (key >> 16)) * 668265261) & UINT_MASK
	return key ^ (key >> 15)


func sample_noise(point: Vector3) -> float:
	var texel := (point + origin) * SIDE - Vector3.ONE * .5
	var x := floori(texel.x)
	var y := floori(texel.y)
	var z := floori(texel.z)
	var x0 := x & (SIDE - 1)
	var x1 := (x + 1) & (SIDE - 1)
	var row0 := (y & (SIDE - 1)) * SIDE
	var row1 := ((y + 1) & (SIDE - 1)) * SIDE
	var slab0 := (z & (SIDE - 1)) * PLANE
	var slab1 := ((z + 1) & (SIDE - 1)) * PLANE
	var fx := texel.x - x
	var fy := texel.y - y
	var fz := texel.z - z
	var a := lerpf(noise[slab0 + row0 + x0], noise[slab0 + row0 + x1], fx)
	var b := lerpf(noise[slab0 + row1 + x0], noise[slab0 + row1 + x1], fx)
	var c := lerpf(noise[slab1 + row0 + x0], noise[slab1 + row0 + x1], fx)
	var d := lerpf(noise[slab1 + row1 + x0], noise[slab1 + row1 + x1], fx)
	return lerpf(lerpf(a, b, fy), lerpf(c, d, fy), fz) / 255.0


# Este perfil espelha cumulus_density no shader ceu.gdshader.
func cumulus(point: Vector3, height: float, age: float, coverage: float) -> float:
	var tile := Vector2(point.x, point.z) / 2350.0
	var cell := Vector2i(floori(tile.x), floori(tile.y))
	var key := cell_key(cell)
	var model := key & MODEL_MASK
	var family := model >> 12
	var width_variant := float(model & 15) / 15.0
	var height_variant := float((model >> 4) & 15) / 15.0
	var lean_variant := float((model >> 8) & 15) / 15.0
	var shape_seed := Vector3((key >> 14) & 63, (key >> 20) & 63, (key >> 26) & 63) / 63.0
	var moisture := sample_noise(Vector3(cell.x * .29, age, cell.y * .29))
	var life := smoothstep(.31, .68, moisture * .86 + coverage * .42 - shape_seed.z * .18)
	if life < .003:
		return 0.0
	var top := lerpf(.40, .98, life) * lerpf(.66, 1.06, height_variant)
	if family == 2:
		top *= .68
	if family == 3:
		top = minf(1.0, top * 1.30)
	var h := height / top
	var silhouette := smoothstep(.01, .12, h) * (1.0 - smoothstep(.62, 1.0, h))
	if silhouette < .001:
		return 0.0
	var relative := tile - Vector2(cell) - Vector2(.5, .5)
	var center := (Vector2(shape_seed.x, shape_seed.y) - Vector2(.5, .5)) * .20
	var lean := Vector2(lerpf(-.11, .11, lean_variant), lerpf(-.083, .053, shape_seed.x))
	var local := relative - center - lean * height
	var radius := lerpf(.20, .345, life) * lerpf(.73, 1.14, width_variant)
	var axes := Vector2(1.0, lerpf(.82, 1.26, lean_variant))
	if family == 2:
		axes *= Vector2(.70, 1.38)
	if family == 3:
		radius *= lerpf(.70, 1.08, smoothstep(.14, .71, h))
	var shape := (local * axes).length() / radius
	if family == 1:
		var lobe := Vector2(lerpf(-.15, .15, shape_seed.z), lerpf(.067, .15, shape_seed.y))
		shape = minf(shape, ((local - lobe) * axes).length() / (radius * .77))
	var lobes := sample_noise(point / Vector3(1110.0, 730.0, 980.0) + Vector3(.23, age * .46, .39))
	var edges := sample_noise(point / Vector3(430.0, 420.0, 415.0) + Vector3(age * .62, .12, .52))
	var density := smoothstep(.19, .68, 1.12 - shape + (lobes - .48) * .74 + (edges - .50) * .28)
	var tile_edge := 1.0 - smoothstep(.42, .50, maxf(absf(relative.x), absf(relative.y)))
	return density * silhouette * life * tile_edge


func stratus(point: Vector3, height: float, age: float, coverage: float) -> float:
	var q := point / Vector3(4400.0, 860.0, 3100.0) + Vector3(.16, age * .30, .52)
	var field := sample_noise(q) * .70 + sample_noise(q * Vector3(3.0, 1.2, 2.4)) * .30
	return smoothstep(.24, .50, field + .14 * coverage) * smoothstep(0.0, .24, height) * (1.0 - smoothstep(.72, 1.0, height))


func density(point: Vector3, height: float, layer: int, age: float, profile: Vector4) -> float:
	if layer == 0:
		if profile.y < .004:
			return cumulus(point, height, age, profile.x)
		if profile.y > .996:
			return stratus(point, height, age, profile.x)
		return lerpf(cumulus(point, height, age, profile.x), stratus(point, height, age, profile.x), profile.y)
	if layer == 1:
		var q := point / Vector3(3650.0, 1900.0, 2270.0) + Vector3(.17, age * .42, .42)
		var patches := sample_noise(q) * .70 + sample_noise(q * 2.40) * .30
		return smoothstep(.51 - profile.z * .18, .69 - profile.z * .16, patches) * sin(height * PI)

	var horizontal := Vector2(point.x, point.z)
	var along := horizontal.dot(Vector2(.78, .625))
	var across := horizontal.dot(Vector2(-.625, .78))
	var region := sample_noise(Vector3(along / 25900.0, .31 + age * .13, across / 18500.0))
	var veil := smoothstep(.39, .66, region)
	var q := Vector3(along / 15800.0, point.y / 1550.0, across / 3450.0 + region * .39 + height * .075 + age * .08)
	var fibers := sample_noise(q) * .78 + sample_noise(q * Vector3(1.65, 1.23, 1.92) + Vector3(.3, age * .16, .14)) * .22
	return smoothstep(.465, .66, fibers) * veil * sin(height * PI)


func trace_layer(ray: Vector3, layer: int, profile: Vector4, seconds: float) -> float:
	var cover := profile[layer + 1] if layer > 0 else smoothstep(0.0, .52, profile.x)
	if cover <= .001:
		return 1.0
	var distances := [lerpf(760.0, 550.0, profile.y), 2450.0, 6400.0]
	var thicknesses := [lerpf(890.0, 510.0, profile.y), 425.0, 445.0]
	var winds := [Vector3(-25, 0, 11), Vector3(-32, 0, -5), Vector3(-43, 0, -34)]
	var extinction := [lerpf(.0045, .0068, profile.y), .0034, .00140]
	var steps := 5 if layer == 0 else 2
	var step_size: float = thicknesses[layer] / (ray.y * steps)
	var path := minf(step_size, 1350.0) if layer == 2 else step_size
	var start: float = distances[layer] / ray.y
	var drift: Vector3 = winds[layer] * seconds
	var optical_depth := 0.0
	for i in steps:
		var fraction := (float(i) + .5) / steps
		var point := ray * (start + step_size * (float(i) + .5)) + drift
		optical_depth += density(point, fraction, layer, seconds * .015, profile) * cover * path * extinction[layer]
		if optical_depth > 3.8:
			break
	var visibility := smoothstep(.105, .38, ray.y) if layer == 2 else smoothstep(.037, .15, ray.y)
	return lerpf(1.0, exp(-optical_depth), visibility)


func sun_transmission(ray: Vector3, profile: Vector4, seconds: float) -> float:
	if ray.y < .026 or profile == Vector4.ZERO or noise.size() != SIDE * PLANE:
		return 1.0
	var transmission := trace_layer(ray, 0, profile, seconds)
	if transmission > .022:
		transmission *= trace_layer(ray, 1, profile, seconds) * trace_layer(ray, 2, profile, seconds)
	return transmission
