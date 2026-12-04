extends RefCounted

# Cada coluna representa CELL² de terreno. Transferir profundidade entre
# colunas da mesma área conserva o volume, salvo chuva, infiltração e saída.
const SIZE := Vector2i(83, 63)
const CELL := .6
const OPEN_WATER_HEIGHT := 1.79
const MAX_DISPLAY_DEPTH := .52
const WIDTH := 83
const COUNT := WIDTH * 63
const DRY_SAND_INTAKE := .0066
const SATURATED_SAND_INTAKE := .0036
const EVAPORATION := .00035

var origin := Vector2.ZERO
var bed := PackedFloat32Array()
var water := PackedFloat32Array()
var level := PackedFloat32Array()
var change := PackedFloat32Array()
var flow_x := PackedFloat32Array()
var flow_z := PackedFloat32Array()
var wet := PackedFloat32Array()
var pixels := PackedByteArray()
var has_water := false


func _init() -> void:
	bed.resize(COUNT)
	water.resize(COUNT)
	level.resize(COUNT)
	change.resize(COUNT)
	flow_x.resize(COUNT)
	flow_z.resize(COUNT)
	wet.resize(COUNT)
	pixels.resize(COUNT*4)


func position_at(x: int, z: int) -> Vector2:
	return origin + Vector2(x,z)*CELL


func recenter(next: Vector2, height_at: Callable, preserve: bool) -> void:
	var old_origin := origin
	var old_water := water.duplicate() if preserve else PackedFloat32Array()
	var old_wet := wet.duplicate() if preserve else PackedFloat32Array()
	var offset := Vector2i(((next-old_origin)/CELL).round())
	origin = next
	for z in SIZE.y:
		for x in SIZE.x:
			var index := z*WIDTH+x
			var from := Vector2i(x,z)+offset
			var overlapping := preserve and from.x>=0 and from.x<SIZE.x and from.y>=0 and from.y<SIZE.y
			bed[index] = height_at.call(position_at(x,z))
			if overlapping:
				var previous := from.y*WIDTH+from.x
				water[index] = old_water[previous]
				wet[index] = old_wet[previous]
			else:
				water[index] = 0.
				wet[index] = 0.


func refresh_bed(region: Rect2, height_at: Callable) -> void:
	var local_start := Vector2i(((region.position-origin)/CELL).floor()).max(Vector2i.ZERO)
	var local_end := Vector2i(((region.end-origin)/CELL).ceil()).min(SIZE-Vector2i.ONE)
	for z in range(local_start.y,local_end.y+1):
		for x in range(local_start.x,local_end.x+1):
			bed[z*WIDTH+x] = height_at.call(position_at(x,z))


func volume() -> float:
	var depth_sum := 0.0
	for depth in water:
		depth_sum += depth
	return depth_sum * CELL * CELL


func infiltration(saturation: float) -> float:
	return lerpf(DRY_SAND_INTAKE, SATURATED_SAND_INTAKE, saturation)


func step(delta: float, rainfall: float, saturation: float) -> void:
	var rainfall_depth := rainfall*delta
	var penetration := infiltration(saturation) * delta
	var evaporation := delta * EVAPORATION if rainfall <= .0005 else 0.
	change.fill(0.)
	flow_x.fill(0.)
	flow_z.fill(0.)
	has_water = false
	for i in COUNT:
		if bed[i]<=OPEN_WATER_HEIGHT:
			water[i] = 0.
		else:
			water[i] = maxf(0.,water[i]+rainfall_depth-penetration-evaporation)
		level[i] = bed[i]+water[i]

	for z in range(1,SIZE.y-1):
		var base := z*WIDTH
		for x in range(1,SIZE.x-1):
			var i := base+x
			var depth := water[i]
			if depth < .00002:
				continue
			var surface := level[i]
			var west := maxf(0., surface-level[i-1]-.0006)
			var east := maxf(0., surface-level[i+1]-.0006)
			var north := maxf(0., surface-level[i-WIDTH]-.0006)
			var south := maxf(0., surface-level[i+WIDTH]-.0006)
			var gradient := west+east+north+south
			if gradient<=0.:
				continue
			# O limite por face mantém a lâmina estável com quatro vizinhos.
			var conductivity := minf(.20, delta * (.85 + 7.0 * sqrt(depth)))
			var moved := minf(depth, gradient * conductivity)
			var scale := moved/gradient
			change[i-1] += west*scale
			change[i+1] += east*scale
			change[i-WIDTH] += north*scale
			change[i+WIDTH] += south*scale
			change[i] -= moved
			flow_x[i] = (east-west)*scale
			flow_z[i] = (south-north)*scale

	for z in SIZE.y:
		for x in SIZE.x:
			var i := z*WIDTH+x
			if x==0 or z==0 or x==SIZE.x-1 or z==SIZE.y-1 or bed[i]<=OPEN_WATER_HEIGHT:
				water[i] = 0.
			else:
				water[i] = maxf(0.,water[i]+change[i])
			wet[i] = maxf(clampf(water[i]*15.0, 0.0, 1.0), wet[i]-delta*.22)
			has_water = has_water or wet[i] > .002


func texture_data() -> PackedByteArray:
	for i in COUNT:
		var depth := water[i]
		# sqrt encoding preserves precision in thin flows and growing puddles.
		pixels[i*4] = roundi(sqrt(clampf(depth/MAX_DISPLAY_DEPTH,0.,1.))*255.)
		var motion := Vector2(flow_x[i],flow_z[i]) / maxf(.002,depth)
		pixels[i*4+1] = roundi((clampf(motion.x,-1.,1.)*.5+.5)*255.)
		pixels[i*4+2] = roundi((clampf(motion.y,-1.,1.)*.5+.5)*255.)
		pixels[i*4+3] = roundi(clampf(wet[i],0.,1.)*255.)
	return pixels
