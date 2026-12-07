extends SceneTree

const Arthur := preload("res://scripts/ArthurJogavel.gd")
const Beach := preload("res://scripts/Beach.gd")
const Slope := preload("res://scripts/TerrenoInclinadoArthur.gd")
const ACTOR := preload("res://scenes/ArthurJogavel.tscn")
const DT := 1.0 / 60.0
const LEVEL := 12.0

class RampBeach extends Beach:
	var gradient := 0.0
	var approach := false

	func _ready() -> void:
		pass

	func contains(_point: Vector2) -> bool:
		return true

	func surface(point: Vector2) -> float:
		return LEVEL + gradient * (maxf(0.0, point.y) if approach else point.y)


var failures := 0
var bed: RampBeach
var actor: Arthur
var stage: Node3D


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.disable_3d = true
	var level := await scenario(0.0, Vector3.BACK)
	var mild := await scenario(8.0, Vector3.BACK)
	var incline := await scenario(23.0, Vector3.BACK)
	var climb := await scenario(34.0, Vector3.BACK)
	var descent := await scenario(34.0, Vector3.FORWARD)
	var lateral := await scenario(34.0, Vector3.RIGHT)
	var steep := await scenario(47.0, Vector3.BACK)
	var limit := await scenario(50.0, Vector3.BACK)
	var run_level := await scenario(0.0, Vector3.BACK, 1)
	var run_hill := await scenario(28.0, Vector3.BACK, 1)
	var crouch_level := await scenario(0.0, Vector3.BACK, 0, true)
	var crouch_hill := await scenario(28.0, Vector3.BACK, 0, true)

	check(is_zero_approx(level.weight) and is_zero_approx(mild.weight)
		and is_equal_approx(mild.scale, 1.0), "0° a 10° preservam o ciclo e a cadência de base")
	check(incline.speed < level.speed and climb.speed < incline.speed
		and steep.speed < climb.speed and limit.speed < steep.speed and limit.speed > .20
		and steep.grounded > .96 and limit.grounded > .96,
		"subidas reduzem a marcha progressivamente, inclusive a 50°")
	check(descent.speed > climb.speed and descent.speed < level.speed
		and lateral.speed > climb.speed and lateral.speed < level.speed,
		"descida e travessia lateral recebem limites próprios")
	check(climb.lean > level.lean + .06 and descent.lean < level.lean - .025,
		"tronco compensa a subida e a descida em sentidos opostos")
	check(climb.stride < incline.stride and climb.phase_travel > incline.phase_travel,
		"passadas curtas acompanham o deslocamento real")
	check(run_hill.speed > climb.speed and run_hill.speed < run_level.speed
		and run_hill.stride < run_level.stride and run_hill.grounded > .96, "corrida se adapta à rampa")
	check(crouch_hill.speed > .18 and crouch_hill.speed < crouch_level.speed
		and crouch_hill.stance > .99 and crouch_hill.grounded > .96, "marcha agachada mantém a postura baixa")
	check(climb.penetration < .029 and descent.penetration < .029 and lateral.penetration < .032
		and steep.penetration < .037 and run_hill.penetration < .037 and crouch_hill.penetration < .037,
		"calcanhar e ponta das botas respeitam o chão")
	check(climb.anchor_error < .025 and descent.anchor_error < .025 and crouch_hill.anchor_error < .035,
		"os tornozelos acompanham os apoios plantados")
	check(climb.clearance < .052 and descent.clearance < .052 and steep.clearance < .052
		and limit.clearance < .052 and lateral.clearance < .052
		and run_hill.clearance < .080 and crouch_hill.clearance < .065,
		"as solas se aproximam do terreno durante o apoio")
	check(climb.knee > level.knee + .045 and descent.knee > level.knee + .045,
		"joelhos flexionam sob carga na subida e na descida")

	await build_stage(34.0)
	for tick in 85:
		await tick_actor(Vector3.BACK)
	var maximum_yaw := 0.0
	var old_yaw := actor.model.rotation.y
	for tick in 100:
		await tick_actor(Vector3.FORWARD)
		maximum_yaw = maxf(maximum_yaw, absf(angle_difference(old_yaw, actor.model.rotation.y)))
		old_yaw = actor.model.rotation.y
	check(maximum_yaw < .11 and actor.is_on_floor() and actor.get_real_velocity().z < -.35,
		"inversão de direção mantém giro limitado e contato")
	await clear_stage()

	await build_stage(32.0, true)
	var largest_normal_change := 0.0
	var previous_normal := actor.slopes.normal
	for tick in 235:
		await tick_actor(Vector3.BACK)
		largest_normal_change = maxf(largest_normal_change, previous_normal.angle_to(actor.slopes.normal))
		previous_normal = actor.slopes.normal
	check(actor.global_position.z > .50 and actor.slopes.weight > .35
		and largest_normal_change < deg_to_rad(8.0), "a entrada na rampa mistura a normal sem degrau na pose")
	await clear_stage()

	await build_stage(51.0, true)
	for tick in 140:
		await tick_actor(Vector3.BACK)
	check(actor.global_position.z < .24 and actor.global_position.y < LEVEL + .18,
		"rampa acima de 50° bloqueia a subida")
	for tick in 95:
		await tick_actor(Vector3.FORWARD)
	check(actor.global_position.z < -1.0, "Arthur pode recuar da face íngreme")
	await clear_stage()

	await build_stage(0.0, true, true)
	for tick in 120:
		await tick_actor(Vector3.BACK)
	check(actor.global_position.z < .05 and absf(actor.global_position.y - LEVEL) < .07,
		"parede vertical não pode ser escalada")
	await clear_stage()
	quit(int(failures > 0))


func scenario(angle: float, heading: Vector3, pace := 0, low := false) -> Dictionary:
	await build_stage(angle)
	actor.desired_yaw = atan2(heading.x, heading.z)
	actor.model.rotation.y = actor.desired_yaw
	actor.pace = pace
	actor.crouching = low
	for tick in 110:
		await tick_actor(heading)
	var speed := 0.0
	var weight := 0.0
	var lean := 0.0
	var grounded := 0
	var penetration := 0.0
	var anchor_error := 0.0
	var clearance := 0.0
	var knee := 0.0
	var loaded := 0
	var phase_travel := 0.0
	for tick in 65:
		var before := actor.global_position
		var old_phase := actor.stealth.phase if low else actor.gait.step_phase
		await tick_actor(heading)
		var phase := actor.stealth.phase if low else actor.gait.step_phase
		phase_travel += fposmod(phase - old_phase, 1.0) / maxf(.0001, actor.global_position.distance_to(before))
		speed += actor.get_real_velocity().slide(Vector3.UP).length()
		weight += actor.slopes.weight
		grounded += int(actor.is_on_floor())
		var rig := actor.skeleton
		var trunk := rig.get_bone_global_pose(actor.gait.chest).origin - rig.get_bone_global_pose(actor.gait.hips).origin
		lean += trunk.normalized().z
		for index in actor.foot_support.feet.size():
			var foot := actor.foot_support.feet[index]
			var heel := rig.global_transform * (rig.get_bone_global_pose(foot.ankle) * foot.heel_local)
			var toe := rig.global_transform * (rig.get_bone_global_pose(foot.toe) * foot.tip_local)
			for point: Vector3 in [heel, toe]:
				penetration = maxf(penetration, bed.surface(Vector2(point.x, point.z)) - point.y)
			if foot.planted and foot.weight > .97:
				var ankle := rig.get_bone_global_pose(foot.ankle).origin
				var shin := rig.get_bone_global_pose(foot.shin).origin
				var hip := rig.get_bone_global_pose(foot.thigh).origin
				knee += PI - (hip - shin).angle_to(ankle - shin)
				loaded += 1
				anchor_error = maxf(anchor_error, (rig.to_global(ankle) - foot.target).slide(Vector3.UP).length())
				var sole := minf(heel.y - bed.surface(Vector2(heel.x, heel.z)), toe.y - bed.surface(Vector2(toe.x, toe.z)))
				clearance = maxf(clearance, sole)
	var result := {"speed": speed / 65.0, "weight": weight / 65.0, "lean": lean / 65.0,
		"scale": actor.slopes.speed_scale, "stride": actor.slopes.stride_scale, "phase_travel": phase_travel / 65.0,
		"grounded": grounded / 65.0, "penetration": penetration, "anchor_error": anchor_error,
		"clearance": clearance, "knee": knee / maxf(1, loaded), "stance": actor.stance}
	print(angle, "° ", heading, " modo ", pace, " agachado ", low, " resultado ", result)
	await clear_stage()
	return result


func build_stage(angle: float, approach := false, wall := false) -> void:
	stage = Node3D.new()
	root.add_child(stage)
	bed = RampBeach.new()
	bed.gradient = tan(deg_to_rad(angle))
	bed.approach = approach
	stage.add_child(bed)
	var normal := Vector3(0.0, 1.0, -bed.gradient).normalized()
	var basis := Basis(Quaternion(Vector3.UP, normal))
	var center := Vector3(0.0, LEVEL, 0.0) - normal * .18
	if approach:
		ramp_box(Vector3(0.0, LEVEL - .18, -8.0), Basis.IDENTITY, Vector3(24.0, .36, 16.0))
		center += basis.z * 9.0
	ramp_box(center, basis, Vector3(26., .36, 18. if approach else 48.))
	if wall:
		ramp_box(Vector3(0., LEVEL + 1.0, .22), Basis.IDENTITY, Vector3(8., 2., .29))
	actor = ACTOR.instantiate()
	stage.add_child(actor)
	var start := Vector2(0.0, -2.4 if approach else 0.0)
	actor.setup(bed, start)
	actor.position.y += .23
	actor.set_controlled(true)
	for tick in 35:
		await tick_actor(Vector3.ZERO)


func ramp_box(point: Vector3, basis: Basis, dimensions: Vector3) -> void:
	var ramp := StaticBody3D.new()
	ramp.collision_layer = Beach.COLLISION_LAYER
	ramp.collision_mask = 0
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dimensions
	collider.shape = box
	ramp.add_child(collider)
	ramp.transform = Transform3D(basis, point)
	stage.add_child(ramp)


func tick_actor(heading: Vector3) -> void:
	await physics_frame
	actor.step(DT, heading)


func clear_stage() -> void:
	stage.queue_free()
	await process_frame


func check(ok: bool, label: String) -> void:
	print("INCLINAÇÃO ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
