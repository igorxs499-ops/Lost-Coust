extends MeshInstance3D

const Ground := preload("res://scripts/Beach.gd")
const Weather := preload("res://scripts/CoastWeather.gd")
const Grid := preload("res://scripts/RunoffGrid.gd")
const RunoffMaterial := preload("res://shaders/runoff.gdshader")
const STEP := .14
const SHIFT := 15.0
const PEAK_RAINFALL := .0098

var solver := Grid.new()
var terrain: Ground
var climate: Weather
var field_texture: ImageTexture
var surface_material := ShaderMaterial.new()
var anchor := Vector2.ZERO
var clock := 0.0
var render_enabled := true


func setup(sand: Ground, weather: Weather, start: Vector2) -> void:
	terrain = sand
	climate = weather
	mesh = make_surface()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface_material.shader = RunoffMaterial
	surface_material.set_shader_parameter("terrain_bed", terrain.texture_map)
	surface_material.set_shader_parameter("bed_origin", Ground.ORIGIN)
	surface_material.set_shader_parameter("bed_encoding", Ground.HEIGHT_RANGE)
	material_override = surface_material
	field_texture = ImageTexture.create_from_image(Image.create_from_data(Grid.SIZE.x,Grid.SIZE.y,false,Image.FORMAT_RGBA8,solver.texture_data()))
	surface_material.set_shader_parameter("runoff_water",field_texture)
	terrain.sand_material.set_shader_parameter("runoff_water",field_texture)
	center_near(start,false)
	terrain.relief_updated.connect(relief_changed)
	hide()


func center_near(point: Vector2, preserve: bool) -> void:
	anchor = (point/SHIFT).round()*SHIFT
	var new_origin := anchor - Vector2(Grid.SIZE-Vector2i.ONE)*(Grid.CELL*.5)
	solver.recenter(new_origin,terrain.surface,preserve)
	position = Vector3(new_origin.x,0.,new_origin.y)
	surface_material.set_shader_parameter("runoff_origin",new_origin)
	terrain.sand_material.set_shader_parameter("runoff_origin",new_origin)


func relief_changed(samples: Dictionary[Vector2i, bool]) -> void:
	if samples.is_empty():
		return
	var lo := Ground.END
	var hi := Ground.ORIGIN
	for tile in samples:
		var point := Ground.ORIGIN+Vector2(tile)*Ground.CELL
		lo = lo.min(point)
		hi = hi.max(point)
	solver.refresh_bed(Rect2(lo,hi-lo).grow(Ground.CELL),terrain.surface)


func _physics_process(delta: float) -> void:
	if terrain == null:
		return
	var rate := PEAK_RAINFALL * pow(climate.precipitation, 1.8)
	if rate <= solver.infiltration(climate.dampness) and not solver.has_water:
		return
	clock += delta
	if clock < STEP:
		return
	clock = fposmod(clock,STEP)
	var camera := get_viewport().get_camera_3d()
	if camera and camera.global_position.y < 27.:
		var point := Vector2(camera.global_position.x,camera.global_position.z)
		if terrain.contains(point) and anchor.distance_to(point)>SHIFT*.93:
			center_near(point,true)
	solver.step(STEP,rate,climate.dampness)
	publish()


func publish() -> void:
	field_texture.update(Image.create_from_data(Grid.SIZE.x,Grid.SIZE.y,false,Image.FORMAT_RGBA8,solver.texture_data()))
	terrain.sand_material.set_shader_parameter("runoff_active",solver.has_water)
	visible = render_enabled and solver.has_water


func clear_water() -> void:
	solver.water.fill(0.)
	solver.wet.fill(0.)
	solver.flow_x.fill(0.)
	solver.flow_z.fill(0.)
	solver.has_water = false
	publish()


func pour(point: Vector2, depth: float, radius: float) -> void:
	center_near(point, true)
	for z in Grid.SIZE.y:
		for x in Grid.SIZE.x:
			var cell := z * Grid.SIZE.x + x
			if solver.bed[cell] > Grid.OPEN_WATER_HEIGHT:
				var falloff := 1.0 - smoothstep(0., radius, solver.position_at(x, z).distance_to(point))
				solver.water[cell] += depth * falloff
				solver.has_water = solver.has_water or falloff > 0.
	publish()


func make_surface() -> ArrayMesh:
	var points := PackedVector3Array()
	var indices := PackedInt32Array()
	for z in Grid.SIZE.y:
		for x in Grid.SIZE.x:
			points.append(Vector3(x*Grid.CELL,0.,z*Grid.CELL))
			if x<Grid.SIZE.x-1 and z<Grid.SIZE.y-1:
				var i := z*Grid.SIZE.x+x
				indices.append_array([i,i+1,i+Grid.SIZE.x,i+Grid.SIZE.x,i+1,i+Grid.SIZE.x+1])
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_INDEX] = indices
	var grid := ArrayMesh.new()
	grid.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	grid.custom_aabb = AABB(Vector3(0,-5,0),Vector3(Grid.SIZE.x*Grid.CELL,37,Grid.SIZE.y*Grid.CELL))
	return grid
