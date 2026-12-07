extends RefCounted
## Estado visual do personagem. As sondas leem a pose e a superfície já simuladas.

const Ocean := preload("res://scripts/Ocean.gd")
const Beach := preload("res://scripts/Beach.gd")
const Weather := preload("res://scripts/CoastWeather.gd")
const DayCycle := preload("res://scripts/CoastDayCycle.gd")
const WET_SHADER := preload("res://assets/personagem/ArthurMolhado.gdshader")
const WET_ALBEDO := preload("res://assets/personagem/Arthur-AlbedoMolhado.webp")
const PATCH_SPACING := .82
const PATCH_OFFSETS := [-PATCH_SPACING, 0.0, PATCH_SPACING]
const BODY_MAP := preload("res://assets/personagem/Arthur-MapaUmidade.png")
const INTERVAL := 1.0 / 12.0

enum Region {
	WAIST, CHEST, FACE, HAIR,
	LEFT_UPPER_ARM, LEFT_FOREARM, LEFT_HAND,
	RIGHT_UPPER_ARM, RIGHT_FOREARM, RIGHT_HAND,
	LEFT_THIGH, LEFT_SHIN, LEFT_FOOT,
	RIGHT_THIGH, RIGHT_SHIN, RIGHT_FOOT,
}

# Centros em metros na pose importada. Os três pontos de cada sonda acompanham
# o osso correspondente, inclusive durante a braçada e o mergulho.
const PROBES := [
	["Hips", Vector3(-.008, 1.01, -.01), Vector3(.125, .064, .081)],
	["Chest", Vector3(-.015, 1.34, -.02), Vector3(.119, .085, .091)],
	["Head", Vector3(-.011, 1.635, .070), Vector3(.040, .039, .018)],
	["Head", Vector3(-.010, 1.742, -.042), Vector3(.068, .038, .045)],
	["UpperArm.L", Vector3(.209, 1.34, -.038), Vector3(.038, .09, .046)],
	["Forearm.L", Vector3(.266, 1.083, -.033), Vector3(.031, .076, .029)],
	["Hand.L", Vector3(.272, .882, .024), Vector3(.019, .051, .024)],
	["UpperArm.R", Vector3(-.224, 1.34, -.040), Vector3(.041, .09, .044)],
	["Forearm.R", Vector3(-.285, 1.083, -.039), Vector3(.030, .076, .025)],
	["Hand.R", Vector3(-.295, .884, .025), Vector3(.020, .051, .024)],
	["Thigh.L", Vector3(.103, .679, -.025), Vector3(.067, .146, .057)],
	["Shin.L", Vector3(.142, .307, -.056), Vector3(.045, .143, .049)],
	["Foot.L", Vector3(.146, .074, -.005), Vector3(.035, .055, .099)],
	["Thigh.R", Vector3(-.109, .679, -.025), Vector3(.067, .146, .057)],
	["Shin.R", Vector3(-.147, .307, -.057), Vector3(.045, .143, .049)],
	["Foot.R", Vector3(-.147, .074, -.010), Vector3(.035, .055, .099)],
]
const DRY_RATES := [
	.014, .017, .057, .024,
	.047, .052, .061, .047, .052, .061,
	.008, .009, .011, .008, .009, .011,
]
const RAIN_EXPOSURE := [
	.19, .42, .39, .85, .35, .28, .20, .35, .28, .20,
	.20, .12, .12, .20, .12, .12,
]

class WetLocks extends SkeletonModifier3D:
	var head: int
	var locks := PackedInt32Array()

	func _process_modification_with_delta(_delta: float) -> void:
		if influence <= 0.0:
			return
		var rig := get_skeleton()
		var head_pose := rig.get_bone_global_pose(head)
		for index in locks:
			var pose := rig.get_bone_global_pose(index)
			var base := head_pose.affine_inverse() * pose.origin
			var settle := Vector3(-base.x * .15, -.004, -(base.z - .02) * .135)
			pose.origin += head_pose.basis * settle
			rig.set_bone_global_pose(index, pose)


var skeleton: Skeleton3D
var mesh: MeshInstance3D
var dry_override: Material
var wet_material: ShaderMaterial
var wet_locks: WetLocks
var ocean: Ocean
var beach: Beach
var weather: Weather
var day_cycle: DayCycle
var probes: Array[PackedVector3Array] = []
var bones := PackedInt32Array()
var moisture := PackedFloat32Array()
var submerged := PackedFloat32Array()
var elapsed := 0.0
var live_contact := false
var retained_water := false
var water_rows: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var exposure_elapsed := 0.4
var direct_sun := 0.0
var uncovered := true
var exposure_ray := PhysicsRayQueryParameters3D.new()


func setup(rig: Skeleton3D, meshes: Array[MeshInstance3D], actor_rid: RID) -> void:
	skeleton = rig
	exposure_ray.exclude = [actor_rid]
	exposure_ray.collision_mask = 3
	for candidate in meshes:
		if candidate.name == &"Arthur_Meigan" and candidate.mesh.get_surface_count() == 1:
			mesh = candidate
			break
	if mesh == null:
		return
	var dry := mesh.get_active_material(0) as StandardMaterial3D
	if dry == null or dry.albedo_texture == null or dry.roughness_texture == null:
		mesh = null
		return

	dry_override = mesh.get_surface_override_material(0)
	wet_material = ShaderMaterial.new()
	wet_material.shader = WET_SHADER
	wet_material.set_shader_parameter(&"base_color", dry.albedo_texture)
	wet_material.set_shader_parameter(&"wet_color", WET_ALBEDO)
	wet_material.set_shader_parameter(&"water_spacing", PATCH_SPACING)
	wet_material.set_shader_parameter(&"finish_map", dry.roughness_texture)
	wet_material.set_shader_parameter(&"body_map", BODY_MAP)
	wet_material.set_shader_parameter(&"dry_specular", dry.metallic_specular)
	wet_locks = WetLocks.new()
	wet_locks.head = rig.find_bone("Head")
	for name in [&"MechaL", &"MechaR", &"MechaNuca"]:
		var index := rig.find_bone(name)
		if index >= 0:
			wet_locks.locks.append(index)
	wet_locks.influence = 0.0
	rig.add_child(wet_locks)
	moisture.resize(PROBES.size())
	submerged.resize(PROBES.size())
	for region in PROBES:
		var bone := rig.find_bone(region[0])
		bones.append(bone)
		var to_bone := rig.get_bone_global_rest(bone).affine_inverse()
		var center: Vector3 = region[1]
		var radius: Vector3 = region[2]
		probes.append(PackedVector3Array([
			to_bone * center,
			to_bone * (center + radius),
			to_bone * (center - radius),
		]))


func configure(sea: Ocean, terrain: Beach, conditions: Weather, daylight: DayCycle) -> void:
	ocean = sea
	beach = terrain
	weather = conditions
	day_cycle = daylight


func hair_water() -> float:
	return moisture[Region.HAIR] if wet_material != null else 0.0


func step(delta: float, exposed: bool) -> void:
	if wet_material == null or ocean == null:
		return
	update_contact_patch(exposed)
	elapsed += delta
	if elapsed < INTERVAL:
		select_material(live_contact or retained_water)
		return
	var dt := elapsed
	elapsed = 0.0

	var rain := 0.0
	var drying := 1.0
	if weather != null and day_cycle != null:
		update_exposure(dt, exposed)
		rain = weather.precipitation if exposed and uncovered else 0.0
		# O litoral já usa a longitude solar como proxy de temperatura sazonal.
		var warmth := .5 - .5 * sin(day_cycle.longitude)
		drying = (.55 + .46 * warmth + .59 * weather.wind_strength + .9 * direct_sun)
		drying *= lerpf(1.0, .52, weather.dampness)
	var wet := false
	var rig_world := skeleton.global_transform
	for region in moisture.size():
		var contact := 0.0
		if exposed:
			var pose := rig_world * skeleton.get_bone_global_pose(bones[region])
			for point in probes[region]:
				contact += water_contact(pose * point)
			contact /= float(probes[region].size())
		submerged[region] = contact
		var uptake := 5.1 if region < Region.LEFT_THIGH else 4.2
		var wetting: float = contact * uptake + rain * RAIN_EXPOSURE[region] * .2
		var evaporation: float = DRY_RATES[region] * drying * (1.0 - contact) * (1.0 - rain * .87)
		var absorption := evolve(moisture[region], wetting, evaporation, dt)
		# Um contato breve deixa uma marca depois que a onda recua.
		var imprint := .67 * smoothstep(.06, .9, contact)
		moisture[region] = maxf(absorption, imprint)
		wet = wet or moisture[region] > 0.0
	retained_water = wet
	update_material(wet)
	select_material(live_contact or retained_water)


func update_contact_patch(exposed: bool) -> void:
	# Amostra a onda física ao redor da malha a cada passo da física.
	# A interpolação no shader marca a linha de contato na superfície do tecido.
	var origin := skeleton.global_position
	var center := Vector2(origin.x, origin.z)
	var highest := -INF
	if exposed and origin.y < Ocean.LEVEL + 1.0:
		for row in PATCH_OFFSETS.size():
			for col in PATCH_OFFSETS.size():
				var point := center + Vector2(PATCH_OFFSETS[col], PATCH_OFFSETS[row])
				var surface := ocean.surface(point)
				water_rows[row][col] = surface
				if beach == null or surface > beach.surface(point) + .01:
					highest = maxf(highest, surface)
	var intersects_mesh := highest > origin.y - .055
	if intersects_mesh:
		wet_material.set_shader_parameter(&"water_center", center)
		wet_material.set_shader_parameter(&"water_back", water_rows[0])
		wet_material.set_shader_parameter(&"water_middle", water_rows[1])
		wet_material.set_shader_parameter(&"water_front", water_rows[2])
	if live_contact != intersects_mesh:
		live_contact = intersects_mesh
		wet_material.set_shader_parameter(&"water_present", live_contact)


static func evolve(current: float, uptake: float, evaporation: float, dt: float) -> float:
	# Solução de d(umidade)/dt = absorção * (1 - umidade) - evaporação.
	if uptake < .0001:
		return maxf(0.0, current - evaporation * dt)
	var equilibrium := 1.0 - evaporation / uptake
	return maxf(0.0, lerpf(equilibrium, current, exp(-uptake * dt)))


func water_contact(point: Vector3) -> float:
	var horizontal := Vector2(point.x, point.z)
	var surface := ocean.surface(horizontal)
	if point.y > surface + .025:
		return 0.0
	var floor_height := beach.surface(horizontal) if beach != null else -INF
	var column := smoothstep(.012, .075, surface - floor_height)
	return smoothstep(-.025, .065, surface - point.y) * column


func update_exposure(dt: float, exposed: bool) -> void:
	if not exposed:
		direct_sun = 0.0
		exposure_elapsed = .4
		return
	exposure_elapsed += dt
	if exposure_elapsed < .4 or day_cycle.sun == null:
		return
	exposure_elapsed = 0.0
	var space := skeleton.get_world_3d().direct_space_state
	exposure_ray.from = skeleton.global_transform * skeleton.get_bone_global_pose(bones[Region.CHEST]).origin
	exposure_ray.to = exposure_ray.from + Vector3.UP * 20.0
	uncovered = space.intersect_ray(exposure_ray).is_empty()
	direct_sun = 0.0
	if day_cycle.sun.visible:
		exposure_ray.to = exposure_ray.from + day_cycle.solar_direction * 28.0
		if space.intersect_ray(exposure_ray).is_empty():
			direct_sun = clampf(day_cycle.sun.light_energy, 0.0, 1.0)


func update_material(wet: bool) -> void:
	wet_locks.influence = hair_water()
	# A secagem termina com uniformes zerados para o próximo contato.
	if not wet and not live_contact and mesh.get_surface_override_material(0) != wet_material:
		return
	wet_material.set_shader_parameter(&"torso_head", Vector4(moisture[0], moisture[1], moisture[2], moisture[3]))
	wet_material.set_shader_parameter(&"left_arm", triplet(Region.LEFT_UPPER_ARM))
	wet_material.set_shader_parameter(&"right_arm", triplet(Region.RIGHT_UPPER_ARM))
	wet_material.set_shader_parameter(&"left_leg", triplet(Region.LEFT_THIGH))
	wet_material.set_shader_parameter(&"right_leg", triplet(Region.RIGHT_THIGH))
	wet_material.set_shader_parameter(&"air_exposure", Vector4(
		1.0 - submerged[Region.CHEST], 1.0 - submerged[Region.FACE],
		1.0 - submerged[Region.LEFT_FOREARM], 1.0 - submerged[Region.RIGHT_FOREARM]))


func select_material(wet: bool) -> void:
	var target := wet_material as Material if wet else dry_override
	if mesh.get_surface_override_material(0) != target:
		mesh.set_surface_override_material(0, target)


func triplet(first: int) -> Vector3:
	return Vector3(moisture[first], moisture[first + 1], moisture[first + 2])
