extends "res://tests/verificar_inclinacoes_arthur.gd"

const Fall := preload("res://scripts/QuedaArthur.gd")
const Jump := preload("res://scripts/SaltoArthur.gd")
const Ocean := preload("res://scripts/Ocean.gd")

class CalmSea extends Ocean:
	func surface(_point: Vector2) -> float:
		return LEVEL


func run() -> void:
	root.disable_3d = true
	var shallow := await drop(.44)
	var mild := await drop(1.8)
	var soil := await drop(4.1)
	var sand := await drop(4.1, &"sand")
	var rock := await drop(4.1, &"rock")
	var severe := await drop(6.6)
	var critical := await drop(10.8, &"rock")
	check(shallow.damage == 0.0 and mild.damage > 0.0 and mild.damage < 9.0,
		"degrau curto não causa dano e queda moderada começa com dano leve")
	check(soil.damage > 12.0 and sand.damage < soil.damage and rock.damage > soil.damage,
		"terra, areia e pedra atenuam impactos de forma diferente")
	check(absf(soil.height - 4.1) < .08 and absf(soil.speed - sqrt(2.0 * Arthur.GRAVITY * 4.1)) < .40,
		"altura e velocidade no contato seguem a gravidade do controlador")
	check(soil.max_weight < severe.max_weight and severe.max_weight > .42 and severe.driven >= 6,
		"relaxamento físico progressivo aciona as massas articuladas nas quedas graves")
	check(severe.max_segment_error < .003 and severe.damage > soil.damage and critical.health <= 0.0,
		"ossos conservam o comprimento; alturas críticas podem zerar a saúde")

	var side_hit := await drop(6.2, &"soil", true)
	check(side_hit.intermediate >= 1 and side_hit.intermediate <= 2 and side_hit.damage > soil.damage,
		"choque intermediário recebe uma reação e não repete dano em contato contínuo")
	var water := await water_drop()
	check(water.surface == Fall.Surface.WATER and water.damage > 0.0 and water.damage < severe.damage
		and water.swimming and not water.active,
		"entrada em água profunda amortece a queda e entrega o controle à natação")

	await build_stage(0.0)
	for tick in 18:
		await tick_actor(Vector3.ZERO)
	actor.request_jump()
	var jumped := false
	var reached_air := false
	var airborne_weight := 0.0
	for tick in 78:
		await tick_actor(Vector3.ZERO)
		if actor.jump.state == Jump.State.AIR:
			reached_air = true
			jumped = actor.fall.cause == Fall.Cause.JUMP
		airborne_weight = maxf(airborne_weight, actor.fall.motion_weight())
	check(reached_air and jumped and airborne_weight < .001 and actor.breath.health == 100.0,
		"salto no plano conserva o clipe e não causa dano")
	await clear_stage()

	await build_stage(0.0)
	ramp_box(Vector3(0.0, LEVEL + 3.8, 0.0), Basis.IDENTITY, Vector3(2.0, .4, 1.8))
	actor.position.y = LEVEL + 4.05
	for tick in 28:
		await tick_actor(Vector3.ZERO)
	var found_edge := false
	var before := actor.velocity
	for tick in 144:
		await tick_actor(Vector3.BACK if not found_edge else Vector3.ZERO)
		if actor.fall.active and actor.fall.age > .11:
			found_edge = actor.fall.cause == Fall.Cause.EDGE and actor.fall.travel.z > .9
			if found_edge:
				before = actor.velocity
				break
	for tick in 10:
		await tick_actor(Vector3.ZERO)
	check(found_edge and absf(actor.velocity.z - before.z) < .04 and actor.velocity.y < before.y - 1.4,
		"passo real para fora da plataforma preserva inércia no ar ao soltar o direcional")
	await clear_stage()
	quit(int(failures > 0))


func drop(height: float, material := &"soil", obstacle := false) -> Dictionary:
	await build_stage(0.0)
	stage.get_child(1).set_meta(&"impact_surface", material)
	if obstacle:
		ramp_box(Vector3(.91, LEVEL + 3.3, 1.20), Basis(Vector3.FORWARD, .50), Vector3(.22, 3.30, .70))
	actor.position.y = LEVEL + height
	actor.velocity = Vector3(0.0, -.17, 5.8) if obstacle else Vector3.ZERO
	if obstacle:
		actor.position.z = -3.2
		actor.velocity.x = 1.36
	# The first step after placing the fixture invalidates the old floor contact.
	await tick_actor(Vector3.ZERO)
	if obstacle:
		actor.velocity = Vector3(1.36, -.20, 5.8)
	var drive := 0
	var max_weight := 0.0
	var max_segment_error := 0.0
	for tick in 115:
		await tick_actor(Vector3.ZERO)
		max_weight = maxf(max_weight, actor.fall_body.physics_weight)
		if actor.fall_body.physics_weight > .08:
			drive += int(actor.fall_body.masses[0].ready and actor.fall_body.masses[3].ready)
			for foot in actor.foot_support.feet:
				var rig := actor.skeleton
				var hip := rig.get_bone_global_pose(foot.thigh).origin
				var knee := rig.get_bone_global_pose(foot.shin).origin
				var boot := rig.get_bone_global_pose(foot.ankle).origin
				max_segment_error = maxf(max_segment_error, maxf(absf(hip.distance_to(knee) - foot.thigh_length),
						absf(knee.distance_to(boot) - foot.shin_length)))
		if actor.is_on_floor():
			break
	var results := {"damage": actor.fall.last_damage, "health": actor.breath.health, "max_weight": max_weight,
			"driven": drive, "max_segment_error": max_segment_error, "height": actor.fall.last_impact_height,
			"speed": actor.fall.last_impact_speed, "intermediate": actor.fall.intermediate_hits}
	print("QUEDA ", height, " ", material, " ", results)
	await clear_stage()
	return results


func water_drop() -> Dictionary:
	await build_stage(0.0)
	# Lower the fixture beach and its physical ground below the normal sea.
	bed.position.y = 0.0
	stage.get_child(1).position.y += Ocean.LEVEL - 5.0 - LEVEL
	var sea := CalmSea.new()
	actor.ocean = sea
	# A beach lookup uses the height map in this water fixture.
	actor.beach = RampUnderwater.new()
	stage.add_child(actor.beach)
	actor.position.y = Ocean.LEVEL + 6.5
	await tick_actor(Vector3.ZERO)
	var surface := Fall.Surface.SOIL
	var damage := 0.0
	for tick in 110:
		await tick_actor(Vector3.ZERO)
		if actor.fall.water_contact:
			surface = actor.fall.last_surface
			damage = actor.fall.last_damage
		if actor.swimmer.active:
			break
	var result := {"surface": surface, "damage": damage, "swimming": actor.swimmer.active,
			"active": actor.fall.active}
	print("QUEDA água ", result)
	actor.ocean = null
	sea.free()
	await clear_stage()
	return result


class RampUnderwater extends RampBeach:
	func surface(_point: Vector2) -> float:
		return Ocean.LEVEL - 5.0


func check(ok: bool, label: String) -> void:
	print("QUEDA ", "OK " if ok else "FALHA ", label)
	failures += int(not ok)
