extends CharacterBody3D

const WALK_SPEED := Gait.WALK_SPEED
const RUN_SPEED := Gait.RUN_SPEED
const SPEEDS := [WALK_SPEED, RUN_SPEED]
const PACE_LABELS := ["Andar", "Corrida"]
const CROUCH_SPEED := 0.73
const STANDING_HEIGHT := 1.77
const CROUCH_HEIGHT := 1.57
const Gait := preload("res://scripts/MarchaArthur.gd")
const FootSupport := preload("res://scripts/ApoioDosPes.gd")
const JumpMotion := preload("res://scripts/SaltoArthur.gd")
const FallMotion := preload("res://scripts/QuedaArthur.gd")
const FallBody := preload("res://scripts/CorpoEmQuedaArthur.gd")
const LandingMotion := preload("res://scripts/AterrissagemArthur.gd")
const Attention := preload("res://scripts/AtencaoArthur.gd")
const StandMotion := preload("res://scripts/LevantarArthur.gd")
const Response := preload("res://scripts/RespostaCorporal.gd")
var attention := Attention.new()
var response: Response
var traction := Vector3.ZERO
const ACCELERATION := 5.2
const DECELERATION := 7.0
const GRAVITY := 9.8
const Beach := preload("res://scripts/Beach.gd")
const Ocean := preload("res://scripts/Ocean.gd")
const WaterReflection := preload("res://scripts/ReflexoCosteiro.gd")
const Seabed := preload("res://scripts/FundoDoMar.gd")
const Swim := preload("res://scripts/NatacaoArthur.gd")
const Wading := preload("res://scripts/MarchaNaAgua.gd")
const WaterTransition := preload("res://scripts/TransicaoAquatica.gd")
const WaterLedge := preload("res://scripts/SaidaElevadaArthur.gd")
const Breath := preload("res://scripts/FolegoArthur.gd")
const WaterEffort := preload("res://scripts/EsforcoAquaticoArthur.gd")
const FoliageContact := preload("res://scripts/ContatoComVegetacao.gd")
const ClimbMotion := preload("res://scripts/EscaladaArthur.gd")
const VaultMotion := preload("res://scripts/TransposicaoArthur.gd")
const GroundBalance := preload("res://scripts/EquilibrioArthur.gd")
const SlopeMotion := preload("res://scripts/TerrenoInclinadoArthur.gd")
const ORIGINAL_FLOOR_ANGLE := deg_to_rad(45.0)
const BodyMoisture := preload("res://scripts/UmidadeArthur.gd")
# Center of the lips and underside of the nose in Arthur's Head bind space.
const MOUTH := Vector3(.004, .063, .109)
const NOSE := Vector3(.005, .081, .116)

@onready var model: Node3D = $Modelo
@onready var animator: AnimationPlayer = $Modelo.find_child("AnimationPlayer", true, false)
@onready var capsule: CollisionShape3D = $Colisao
@onready var skeleton: Skeleton3D = $Modelo.find_child("Skeleton3D", true, false)

var beach: Beach
var ocean: Ocean
var swimmer: Swim
var wading: Wading
var water_transition := WaterTransition.new()
var water_ledge := WaterLedge.new()
var breath := Breath.new()
var water_effort := WaterEffort.new()
var foliage := FoliageContact.new()
var moisture := BodyMoisture.new()
var slopes := SlopeMotion.new()
var ground_balance := GroundBalance.new()
var climb: ClimbMotion
var climb_command := 0
var climb_window := 0.0
var climb_poll := 0.0
var vault: VaultMotion
var vault_requested := false
var passive_float_time := 0.0
var wet_exit_time := 0.0
var exit_drop_interval := 0.0
var last_water_support := 0.
var held_water_lift := false
var spawn := Vector3.ZERO
var desired_yaw := PI
var yaw_rate := 0.0
var stealth: Furtividade
const Furtividade := preload("res://scripts/FurtividadeArthur.gd")
var gait: Gait
var jump: JumpMotion
var fall := FallMotion.new()
var fall_body: FallBody
var landing: LandingMotion
var landing_capsule_handoff := false
var foot_support: FootSupport
var stand: StandMotion
var move_begun := false
var lead_index := 0
var pace := 0
var running: bool:
	get: return pace > 0
var crouching := false
var stance := 0.0
var walking := false
var previous_speed := 0.0
var was_low := false
var model_meshes: Array[MeshInstance3D] = []

func _ready() -> void:
	capsule.shape = capsule.shape.duplicate()
	gait = Gait.new(skeleton, animator)
	foot_support = FootSupport.new(skeleton)
	swimmer = Swim.new(gait, foot_support)
	water_effort.setup(swimmer)
	stealth = Furtividade.new(gait)
	vault = VaultMotion.new(gait, foot_support, stealth.hands)
	climb = ClimbMotion.new(gait, foot_support, stealth.hands)
	jump = JumpMotion.new(gait, self)
	fall_body = FallBody.new(gait, foot_support, stealth.hands, self)
	landing = LandingMotion.new(gait, foot_support, stealth.hands, fall_body, self)
	wading = Wading.new(gait, foot_support)
	stand = StandMotion.new(gait, foot_support, stealth.hands)
	response = Response.new(skeleton)
	attention.configure(self)
	foot_support.query.exclude = [get_rid()]
	slopes.setup(self)
	ground_balance.setup(self, skeleton)
	stealth.hands.query.exclude = [get_rid()]
	for child: Node in model.find_children("*", "MeshInstance3D", true, false):
		model_meshes.append(child as MeshInstance3D)
		reset_mesh_shadow(child as MeshInstance3D, false)
	foot_support.set_knee_mesh(model_meshes)
	stealth.hands.set_hand_mesh(model_meshes)
	moisture.setup(skeleton, model_meshes, get_rid())
	process_physics_priority = 10
	hide()


func _physics_process(delta: float) -> void:
	moisture.step(delta, is_visible_in_tree())


func setup(terrain: Beach, point: Vector2) -> void:
	beach = terrain
	spawn = Vector3(point.x, beach.surface(point) + 0.025, point.y)
	global_position = spawn
	model.rotation.y = desired_yaw


func set_controlled(controlled: bool) -> void:
	visible = controlled
	if not controlled:
		foliage.reset()
		water_effort.restore(skeleton)
		if swimmer.active:
			exit_water()
		swimmer.exit_age = -1.
		swimmer.entry_age = -1.
		swimmer.return_age = -1.
		water_ledge.stop()
		wet_exit_time = 0.0
		water_transition.reset()
		last_water_support = 0.
		held_water_lift = false
		if stand.active:
			stand.active = false
			crouching = true
		jump.reset()
		fall.reset()
		fall_body.reset()
		if landing.active or landing_capsule_handoff:
			resize_water_capsule(STANDING_HEIGHT)
		landing_capsule_handoff = false
		landing.clear()
		velocity = Vector3.ZERO
		pace = 0
		traction = Vector3.ZERO
		slopes.reset()
		ground_balance.reset()
		vault.reset()
		vault_requested = false
		clear_climb()
		yaw_rate = 0.0
		response.sampled = false
		walking = false
		previous_speed = 0.0
		move_begun = false
		wading.reset()
		foot_support.reset()


func arrive_from_flight(view_position: Vector3, view_heading: float) -> void:
	var point := Vector2(view_position.x, view_position.z)
	var terrain := beach.surface(point)
	var query := PhysicsRayQueryParameters3D.create(view_position + Vector3.UP * .05,
			Vector3(point.x, terrain - .8, point.y), collision_mask, [get_rid()])
	var support := get_world_3d().direct_space_state.intersect_ray(query)
	var floor_y: float = terrain if support.is_empty() else maxf(terrain, support.position.y)
	var surface := water_level(point)
	var swim_arrival := ocean != null and surface - floor_y > 1.0
	var arrival_y := floor_y + .025
	if swim_arrival:
		arrival_y = maxf(floor_y + .06, minf(view_position.y, surface - Swim.SURFACE_DRAFT))
	global_position = Vector3(point.x, arrival_y, point.y)
	reset_physics_interpolation()
	desired_yaw = wrapf(view_heading + PI, -PI, PI)
	model.rotation.y = desired_yaw
	velocity = Vector3.ZERO
	if swim_arrival:
		enter_water(surface - arrival_y)


func request_jump() -> void:
	if landing.active:
		return
	if climb.active:
		climb_command = 1
		return
	if not vault.active and not stand.active and not swimmer.active and not swimmer.exiting:
		jump.requested = true


func request_vault() -> void:
	if landing.active:
		return
	if not climb.active and not vault.active and not swimmer.active and not swimmer.exiting and not crouching:
		vault_requested = true


func request_climb() -> void:
	if landing.active:
		return
	if climb.active:
		climb_command = 1
	elif not vault.active and not swimmer.active and not swimmer.exiting and not crouching:
		climb_window = .26
		climb_poll = 0.0


func request_climb_down() -> void:
	if climb.active:
		climb_command = -1


func clear_climb() -> void:
	climb.reset()
	climb_command = 0
	climb_window = 0.0
	climb_poll = 0.0


func crouch_blocked_by_run() -> bool:
	return running or (gait.running > .32 and previous_speed > WALK_SPEED + .22)


func can_start_stand() -> bool:
	return crouching and stance >= .99 and is_on_floor() and previous_speed <= .045 and (
			jump.state == JumpMotion.State.GROUND and stealth.support_weight >= .95)


func toggle_crouch() -> void:
	if landing.active:
		return
	if climb.active or vault.active or swimmer.active or swimmer.exiting or stand.active or (
			jump.state != JumpMotion.State.GROUND or (not crouching and crouch_blocked_by_run())):
		return
	if not crouching:
		crouching = true
		pace = 0
	elif can_start_stand() and can_stand():
		stand.begin()
		crouching = false


func toggle_run() -> void:
	if landing.active:
		return
	if climb.active or vault.active or swimmer.active or swimmer.exiting or crouching or stand.active:
		return
	pace = (pace + 1) % SPEEDS.size()


func can_stand() -> bool:
	var headroom := STANDING_HEIGHT - (capsule.shape as CapsuleShape3D).height
	return headroom < .01 or not test_move(global_transform, Vector3.UP * headroom)


func adjust_stance(delta: float) -> void:
	var target := 1.0 if crouching else 0.0
	if not crouching and not can_stand():
		crouching = true
		pace = 0
		target = 1.0
		stand.active = false
	if stand.active:
		stance = stand.advance(delta)
	else:
		var duration := stealth.enter.length if crouching else stealth.rise.length
		if crouching and previous_speed < .05:
			duration = maxf(duration, 1.40)
		stance = move_toward(stance, target, delta / duration)
	var height := lerpf(STANDING_HEIGHT, CROUCH_HEIGHT, smoothstep(0., 1., stance))
	if landing_capsule_handoff:
		var current := (capsule.shape as CapsuleShape3D).height
		height = move_toward(current, height, delta * 2.3)
		if height > current and not landing.fits(get_world_3d().direct_space_state, global_position, height):
			return
		landing_capsule_handoff = height < CROUCH_HEIGHT - .001
	(capsule.shape as CapsuleShape3D).height = height
	capsule.position.y = height * .5 + .001


func eye_height() -> float:
	if landing.active:
		var eyes := skeleton.to_global(skeleton.get_bone_global_pose(gait.head) * Vector3(0.0, .11, .03))
		return clampf(eyes.y - global_position.y, .30, 1.69)
	if climb.active or climb.recovery > 0.0:
		var eyes := skeleton.to_global(skeleton.get_bone_global_pose(gait.head) * Vector3(0.0, .11, .03))
		return clampf(eyes.y - global_position.y, .45, 1.74)
	var upright_eye := lerpf(1.66, 1.38, smoothstep(0., 1., stance))
	return lerpf(swimmer.eye_offset(), upright_eye, swimmer.land_mix)


func follow_height() -> float:
	if landing.active:
		var chest := skeleton.to_global(skeleton.get_bone_global_pose(gait.chest).origin)
		return clampf(chest.y - global_position.y, .51, 1.33)
	if climb.active or climb.recovery > 0.0:
		var chest := skeleton.to_global(skeleton.get_bone_global_pose(gait.chest).origin)
		return clampf(chest.y - global_position.y, .48, 1.37)
	var upright_follow := lerpf(1.24, 0.93, smoothstep(0., 1., stance))
	var water_follow := lerpf(.62 + .14 * swimmer.forward.weight, .86, swimmer.idle.weight)
	return lerpf(water_follow, upright_follow, swimmer.land_mix)


func set_first_person(enabled: bool) -> void:
	for mesh: MeshInstance3D in model_meshes:
		reset_mesh_shadow(mesh, enabled)


func reset_mesh_shadow(mesh: MeshInstance3D, first_person: bool) -> void:
	mesh.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if first_person
		else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	)


func water_level(point: Vector2) -> float:
	return ocean.surface(point) if ocean != null else Ocean.LEVEL


func request_dive() -> void:
	if swimmer.active and not water_ledge.active and breath.health > 0.0:
		swimmer.dive.requested = true


func update_breath(delta: float, swimming: bool, effort: float) -> void:
	if ocean != null and (swimming or swimmer.exiting or global_position.y < Ocean.LEVEL + .45):
		var face := skeleton.global_transform * skeleton.get_bone_global_pose(gait.head)
		var mouth := face * MOUTH
		var nose := face * NOSE
		breath.update_airway(delta, mouth.y - water_level(Vector2(mouth.x, mouth.z)),
				nose.y - water_level(Vector2(nose.x, nose.z)))
	else:
		breath.update_airway(delta, 1.0, 1.0)
	breath.update(delta, swimming, effort, swimmer.current_load if swimming and not water_ledge.active else 0.0)
	if swimming:
		if not water_ledge.active:
			water_effort.pose(delta, swimmer, breath, true)
	elif not climb.active and not swimmer.exiting and not crouching and not stand.active and jump.state == JumpMotion.State.GROUND:
		water_effort.pose(delta, swimmer, breath, false)


func recover_on_shore() -> void:
	set_controlled(false)
	global_position = spawn
	reset_physics_interpolation()
	resize_water_capsule(STANDING_HEIGHT)
	breath.reset()
	passive_float_time = 0.0
	set_controlled(true)


func step_unconscious(delta: float) -> void:
	if swimmer.active and ocean != null:
		if breath.unconscious_time == 0.0:
			swimmer.capture_pose()
			swimmer.dive.reset()
			water_ledge.stop()
		var point := Vector2(global_position.x, global_position.z)
		var level := water_level(point)
		water_transition.measure(delta, ocean, point, level, model.rotation.y)
		var surface := lerpf(level, water_transition.surface_level, .7)
		var flow := ocean.current_at(point, global_position.y, beach.surface(point))
		var floating := swimmer.drift_unconscious(delta, self, surface, flow, Seabed.LIMIT)
		passive_float_time = passive_float_time + delta if floating else 0.0
		breath.update(delta, true, 0.0)
		water_effort.collapsed(swimmer, breath.unconscious_time, water_transition.wave_tilt)
		if passive_float_time >= Breath.RESCUE_DELAY or breath.unconscious_time >= Breath.RESCUE_TIMEOUT:
			recover_on_shore()
	else:
		recover_on_shore()


func dive_clearance(heading: Vector3, minimum: float) -> bool:
	var origin := Vector2(global_position.x, global_position.z)
	var ahead := Vector2(heading.x, heading.z)
	var side := Vector2(-ahead.y, ahead.x) * .27
	var steady_level := water_transition.mean_level
	for offset: Vector2 in [Vector2.ZERO, ahead * .65 - side, ahead * .65 + side, ahead * 1.40]:
		if minf(Ocean.LEVEL, steady_level) - beach.surface(origin + offset) < minimum:
			return false
	return not test_move(global_transform, heading * .62 + Vector3.DOWN * .55)


func enter_water(submersion: float, from_stance := false) -> void:
	if landing.active:
		resize_water_capsule(STANDING_HEIGHT)
	landing_capsule_handoff = false
	landing.clear()
	fall.transfer_to_water()
	fall_body.reset()
	floor_max_angle = ORIGINAL_FLOOR_ANGLE
	slopes.reset()
	ground_balance.reset()
	vault.reset()
	vault_requested = false
	clear_climb()
	swimmer.begin(submersion, from_stance, velocity.slide(Vector3.UP).length())
	wading.reset()
	jump.reset()
	foot_support.reset()
	stand.active = false
	crouching = false
	stance = 0.
	was_low = false
	stealth.update(0., 0., 0., 0., Vector2.ZERO, false)
	traction = Vector3.ZERO
	walking = false
	yaw_rate = 0.
	for mesh in model_meshes:
		mesh.layers = (mesh.layers & ~1) | WaterReflection.SKIP_REFLECTION
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	if not swimmer.entering:
		resize_water_capsule(Swim.CAPSULE_HEIGHT)


func resize_water_capsule(height: float) -> void:
	(capsule.shape as CapsuleShape3D).height = height
	capsule.position.y = height * .5 + .001


func exit_water(with_transition := false, from_ledge := false) -> void:
	if with_transition:
		swimmer.begin_exit(foot_support, from_ledge)
		gait.step_phase = .13 + .5 * swimmer.first_boot
		move_begun = true
		wet_exit_time = .74
	swimmer.active = false
	swimmer.clear_current()
	swimmer.dive.reset()
	swimmer.underwater.reset()
	for mesh in model_meshes:
		mesh.layers = (mesh.layers & ~WaterReflection.SKIP_REFLECTION) | 1
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	velocity.y = minf(0., velocity.y)
	previous_speed = velocity.slide(Vector3.UP).length()
	foot_support.reset()
	response.sampled = false


func step(delta: float, direction: Vector3, water_axis := 0.0) -> void:
	if (swimmer.active or swimmer.exiting or water_ledge.active or fall.active or landing.active
			or vault.active or climb.active or not is_on_floor() or stand.active or jump.requested):
		foliage.reset()
	var wants_vault := vault_requested
	vault_requested = false
	var climb_input := climb_command
	climb_command = 0
	climb_window = maxf(0.0, climb_window - delta)
	climb_poll = maxf(0.0, climb_poll - delta)
	if breath.health <= 0.0 and not fall.active and not landing.active:
		ground_balance.reset()
		vault.reset()
		clear_climb()
		floor_max_angle = ORIGINAL_FLOOR_ANGLE
		# Capture the last visible pose with its effort layer before relaxing it.
		water_effort.applied = false
		step_unconscious(delta)
		return
	if breath.health <= 0.0:
		direction = Vector3.ZERO
		climb_window = 0.0
	water_effort.restore(skeleton)
	var pressed_water_lift := water_axis > .25 and not held_water_lift
	held_water_lift = water_axis > .25
	if water_ledge.active:
		step_water_ledge(delta)
		update_breath(delta, swimmer.active, .65)
		return
	var immersion := 0.0
	var water_point := Vector2(global_position.x, global_position.z)
	if ocean != null:
		var level := water_level(water_point)
		var floor_y := beach.surface(water_point)
		var depth := level - floor_y
		var submersion := level - global_position.y
		var bed_depth := Ocean.LEVEL - floor_y
		if swimmer.active or swimmer.exiting or bed_depth > .66:
			water_transition.measure(delta, ocean, water_point, level, model.rotation.y)
			var average_depth := water_transition.mean_level - floor_y
			if swimmer.active:
				var reach := bed_depth <= 1.02 and water_transition.reachable_bottom(self, model.rotation.y)
				if water_transition.confirm_exit(delta, bed_depth, average_depth, reach):
					exit_water(true)
			else:
				var planted := water_transition.planted_boot(self, foot_support, beach)
				last_water_support = .56 if planted or is_on_floor() else maxf(0., last_water_support - delta)
				var immersion_mean := water_transition.mean_level - global_position.y
				var rising := jump.state == JumpMotion.State.AIR and velocity.y > 0.0
				if water_transition.confirm_entry(delta, bed_depth, average_depth, immersion_mean, planted) and not rising:
					enter_water(submersion, last_water_support > 0. or wading.weight > .05)
		elif water_transition.has_sample:
			water_transition.reset()
			last_water_support = 0.
		if swimmer.active:
			if breath.health <= 0.0:
				step_unconscious(delta)
				return
			if water_ledge.ready_to_probe(delta, direction, water_axis, swimmer) and water_ledge.begin(
					self, direction, water_transition.mean_level, swimmer, foot_support,
					(capsule.shape as CapsuleShape3D).radius, STANDING_HEIGHT):
				wet_exit_time = water_ledge.duration
				step_water_ledge(delta)
				update_breath(delta, swimmer.active, .65)
				return
			if swimmer.entering:
				resize_water_capsule(lerpf(Swim.CAPSULE_HEIGHT, STANDING_HEIGHT, swimmer.land_mix))
			elif pressed_water_lift and swimmer.draft > Swim.SURFACE_DRAFT + .24 and velocity.y < .25:
				# A single push on the bottom, then continue through the normal swimming control.
				if global_position.y - floor_y < .16 and water_transition.reachable_bottom(self, model.rotation.y):
					velocity.y = 1.27
			var legacy_level := lerpf(Ocean.LEVEL, level, .42)
			var wave_level := lerpf(legacy_level, water_transition.surface_level, swimmer.surface_response())
			var flow := ocean.current_at(water_point, global_position.y, floor_y)
			swimmer.move(delta, self, direction, water_axis, wave_level, floor_y, Seabed.LIMIT,
					water_transition.surface_speed, level, breath.power(), flow)
			var horizontal_motion := get_real_velocity().slide(Vector3.UP) - swimmer.current_drift
			if horizontal_motion.length_squared() > .025:
				desired_yaw = atan2(horizontal_motion.x, horizontal_motion.z)
			if swimmer.forward.weight > .001 and direction.length_squared() > .008:
				desired_yaw = lerp_angle(desired_yaw, swimmer.forward.bearing, swimmer.forward.weight)
			if swimmer.underwater.weight > .001:
				desired_yaw = lerp_angle(desired_yaw, swimmer.underwater.bearing, swimmer.underwater.weight)
			model.rotation.y = lerp_angle(model.rotation.y, desired_yaw, 1.0 - exp(-7.5 * delta))
			swimmer.pose(delta, horizontal_motion.length(), get_real_velocity().y, water_transition.wave_tilt)
			for palm in swimmer.idle.surface_strokes:
				ocean.treading_ripple(Vector2(palm.x, palm.z))
			for palm in swimmer.forward.surface_strokes:
				ocean.treading_ripple(Vector2(palm.x, palm.z), .52 * smoothstep(.45, 2.45, horizontal_motion.length()))
			dive_effects(delta)
			underwater_effects(delta)
			var effort := maxf(direction.length(), absf(water_axis))
			update_breath(delta, true, 1.0 if swimmer.dive.powered else maxf(effort, swimmer.automatic_lift))
			return
		immersion = clampf(submersion, 0., maxf(0., depth))
	if landing.active:
		if immersion <= Wading.MIN_WET:
			step_ground_recovery(delta, direction)
			return
		landing_capsule_handoff = true
		landing.clear()
	if climb.active:
		step_climb(delta, direction, climb_input)
		return
	if vault.active:
		step_vault(delta, direction)
		return
	if climb_window > 0.0 and climb_poll <= 0.0 and not swimmer.exiting and immersion <= Wading.MIN_WET:
		if try_climb(direction):
			step_climb(delta, Vector3.ZERO, 0)
			return
		climb_poll = .075
	if crouching and previous_speed < .05 and stealth.support_weight > .55 and direction.length_squared() > .02:
		foot_support.begin_crouch_step()
	var leaving_water := swimmer.exiting
	if leaving_water:
		var height := lerpf(Swim.CAPSULE_HEIGHT, STANDING_HEIGHT, swimmer.land_mix)
		var extension := height - (capsule.shape as CapsuleShape3D).height
		if extension > .001 and not test_move(global_transform, Vector3.UP * extension):
			resize_water_capsule(height)
	else:
		adjust_stance(delta)
	var goal_speed: float = SPEEDS[pace] * landing.mobility(delta)
	var low := smoothstep(0., 1., stance)
	var upright := not crouching and not stand.active and stance <= .001
	var grounded_before := is_on_floor()
	var can_wade := upright and (grounded_before or leaving_water) and jump.state == JumpMotion.State.GROUND and ocean != null
	if can_wade:
		wading.sample(delta, immersion, running)
	else:
		wading.reset()
	var legacy_water := smoothstep(.48, 1.10, immersion)
	var pace_limit := wading.regulate_speed(goal_speed) if can_wade else lerpf(goal_speed, CROUCH_SPEED, low) * lerpf(1.0, .55, legacy_water)
	if leaving_water:
		pace_limit = minf(pace_limit, lerpf(.70, WALK_SPEED, swimmer.land_mix))
		if not swimmer.ledge_boots.is_empty():
			pace_limit *= smoothstep(.13, .46, swimmer.exit_age)
	var on_dry_ground := not leaving_water and immersion <= Wading.MIN_WET and (
			wading.depth <= Wading.MIN_WET and wading.weight <= .002) and (
			jump.state == JumpMotion.State.GROUND and not jump.requested)
	if on_dry_ground and grounded_before and not stand.active:
		pace_limit *= foliage.sample(delta, global_position, direction, get_real_velocity(), low)
	else:
		foliage.reset()
	var slope_locomotion := on_dry_ground and not stand.active and (stance <= .001 or stance >= .99)
	floor_max_angle = SlopeMotion.MAX_ANGLE if on_dry_ground else ORIGINAL_FLOOR_ANGLE
	if slope_locomotion:
		slopes.sample(self, direction, delta)
		pace_limit *= slopes.speed_scale
	else:
		slopes.reset()
	if wants_vault and on_dry_ground and upright and grounded_before and vault.recovery <= 0.0 and (
			ground_balance.reaction == GroundBalance.Reaction.NONE):
		var approach := direction.slide(Vector3.UP)
		if approach.length_squared() < .045:
			approach = model.global_basis.z.slide(Vector3.UP)
		var actual_speed := get_real_velocity().slide(Vector3.UP).dot(approach.normalized())
		if vault.begin(self, ocean, approach, maxf(0.0, actual_speed), response.stamina,
				(capsule.shape as CapsuleShape3D).radius, STANDING_HEIGHT):
			ground_balance.reset()
			foot_support.reset()
			slopes.reset()
			traction = Vector3.ZERO
			yaw_rate = 0.0
			response.sampled = false
			step_vault(delta, direction)
			return
	var balance_allowed := on_dry_ground and upright and vault.recovery <= 0.0
	var fall_source := FallMotion.Cause.EDGE if ground_balance.reaction == GroundBalance.Reaction.NONE else FallMotion.Cause.STUMBLE
	ground_balance.advance(delta, balance_allowed, global_position)
	var desired := Vector3.ZERO if stand.active else slopes.constrain(direction * pace_limit)
	var pre_floor := get_floor_normal() if grounded_before else Vector3.UP
	var pre_motion := get_real_velocity().slide(Vector3.UP) if balance_allowed and grounded_before else Vector3.ZERO
	if balance_allowed and grounded_before:
		desired = slopes.constrain(ground_balance.steer(desired, pre_floor))
	var from := global_position
	var destination := global_position + desired * delta
	var sample := Vector2(destination.x, destination.z)
	if ocean == null and (not beach.contains(sample) or beach.surface(sample) < Ocean.LEVEL - .45):
		desired = Vector3.ZERO

	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var takeoff := 0. if leaving_water else jump.before_move(delta, grounded_before, upright,
			horizontal.length(), GRAVITY, immersion, running)
	var reversing := not desired.is_zero_approx() and horizontal.length() > .26 and horizontal.normalized().dot(desired.normalized()) < -.3
	var accel := DECELERATION if desired.is_zero_approx() or reversing else ACCELERATION
	var difference := desired-horizontal
	accel *= slopes.acceleration_scale(desired.length_squared() < horizontal.length_squared() or reversing)
	accel *= lerpf(1.0,1.25,smoothstep(3.0, 6.5,horizontal.length()))
	if can_wade and not reversing and not desired.is_zero_approx() and desired.length_squared() > horizontal.length_squared():
		accel *= wading.traction_scale()
	var commanded := (difference/delta).limit_length(accel)
	traction = traction.move_toward(commanded,41.0*delta)
	var advance := traction*delta
	if difference.length_squared() < .00001 or (advance.dot(difference)>0.0 and advance.length_squared()>=difference.length_squared()):
		horizontal = desired
		traction = Vector3.ZERO
	else:
		horizontal += advance
	if jump.take != null:
		var momentum := Vector3(velocity.x, 0., velocity.z)
		if takeoff > 0. and jump.take_style == 1:
			momentum = (momentum * JumpMotion.WALK_TAKEOFF_BOOST).limit_length(JumpMotion.RUNNING_SPEED - .01)
		if jump.take_style == 0 and jump.state == JumpMotion.State.PREPARE:
			momentum = momentum.move_toward(Vector3.ZERO, DECELERATION * delta)
		elif jump.state == JumpMotion.State.LAND:
			var impact_drag := lerpf(2.4, 5.2, smoothstep(1.5, 5.5, jump.impact_speed))
			momentum = momentum.move_toward(Vector3.ZERO, impact_drag * delta)
		var steering := jump.steering_weight()
		horizontal = momentum.lerp(horizontal, steering)
		traction *= steering
	elif jump.state == JumpMotion.State.FALL or (fall.active and not grounded_before
			and not leaving_water and jump.state == JumpMotion.State.GROUND):
		var momentum := velocity.slide(Vector3.UP)
		horizontal = momentum if desired.is_zero_approx() else momentum.move_toward(desired, 1.35 * delta)
		traction = Vector3.ZERO
	elif jump.state == JumpMotion.State.LAND:
		var braking := lerpf(2.6, 7.8, smoothstep(2., 5.3, jump.impact_speed))
		horizontal = Vector3(velocity.x, 0., velocity.z).move_toward(Vector3.ZERO, braking * delta)
		traction = Vector3.ZERO
	if can_wade and jump.state == JumpMotion.State.GROUND and wading.depth > Wading.MIN_WET:
		horizontal = wading.resistance(horizontal, desired, ocean.wading_current(water_point), delta)
	elif jump.take != null and jump.water_load > 0.:
		horizontal *= exp(-1.46 * jump.water_load * smoothstep(.025, .72, immersion) * delta)
	if slope_locomotion:
		horizontal = slopes.constrain(horizontal)
		traction = slopes.constrain(traction)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	velocity.y = 0.0 if grounded_before else velocity.y - GRAVITY * delta
	if leaving_water:
		velocity.y = maxf(-.78, velocity.y)
	if takeoff > 0.:
		velocity.y = takeoff
		foot_support.reset()
		if ocean != null and jump.water_load > .015:
			ocean.foot_impact(water_point, horizontal, immersion, Vector3.DOWN * takeoff * .57)
	var incoming := velocity.y
	var snap := floor_snap_length
	if leaving_water and not grounded_before:
		floor_snap_length = minf(snap, .032)
	elif not grounded_before or takeoff > 0.:
		floor_snap_length = 0. if upright and (jump.state != JumpMotion.State.GROUND or incoming < -JumpMotion.FALL_SPEED) else snap
	var impact_velocity := velocity
	move_and_slide()
	floor_snap_length = snap
	if not leaving_water:
		fall.observe(delta, self, from, impact_velocity, grounded_before, takeoff > 0.0,
				fall_source, beach, ocean, breath, GRAVITY)
	if ocean != null and jump.state == JumpMotion.State.AIR and not grounded_before and is_on_floor():
		var landing := Vector2(global_position.x, global_position.z)
		var column := water_level(landing) - beach.surface(landing)
		if column > Wading.MIN_WET:
			ocean.foot_impact(landing, horizontal, column, Vector3.UP * incoming)
	if not leaving_water:
		var dry_contact := immersion <= Wading.MIN_WET and (
				ocean == null or fall.depth_at(ocean, global_position) <= Wading.MIN_WET)
		if upright and dry_contact and landing.begin(self, fall, model.global_basis.z,
				response.stamina, breath.health):
			jump.reset()
			ground_balance.reset()
			slopes.reset()
			traction = Vector3.ZERO
			yaw_rate = 0.0
			response.sampled = false
			landing_capsule_handoff = false
			move_begun = true
			walking = false
			return
		jump.after_move(delta, self, grounded_before, incoming, upright, GRAVITY, foot_support)

	var recovery_floor := Ocean.LEVEL - 2.3 if ocean == null else beach.surface(Vector2(global_position.x, global_position.z)) - 3.0
	if global_position.y < recovery_floor:
		global_position = spawn
		swimmer.exit_age = -1.
		water_transition.reset()
		last_water_support = 0.
		jump.reset()
		fall.reset()
		fall_body.reset()
		landing.clear()
		velocity = Vector3.ZERO
		previous_speed = 0.
		traction = Vector3.ZERO
		yaw_rate = 0.0
		response.sampled = false
		gait.update(delta, 0., 0., low, 0., 0.)
		slopes.reset()
		ground_balance.reset()
		wading.reset()
		foot_support.reset()
		move_begun = false
		return

	var actual := get_real_velocity()
	var check_balance := balance_allowed and grounded_before and is_on_floor() and jump.state == JumpMotion.State.GROUND
	var speed := Vector2(actual.x, actual.z).length()
	if speed > 0.10:
		desired_yaw = ground_balance.facing_yaw(atan2(actual.x, actual.z), direction)
	var old_yaw := model.rotation.y
	var remaining := angle_difference(old_yaw,desired_yaw)
	var max_turn := lerpf(5.4,4.1,smoothstep(WALK_SPEED,RUN_SPEED,speed))
	max_turn = lerpf(max_turn, 4.75, low)
	var rate_goal := clampf(remaining * lerpf(10., 8.5, low), -max_turn, max_turn)
	yaw_rate = move_toward(yaw_rate,rate_goal, lerpf(24., 18., low) * delta)
	var yaw_step := yaw_rate*delta
	if yaw_step*remaining >= 0. and absf(yaw_step)>=absf(remaining):
		yaw_step = remaining
		yaw_rate = 0.
	model.rotation.y = old_yaw+yaw_step
	var turned := angle_difference(old_yaw, model.rotation.y) / delta
	var travel := global_position.distance_to(from)
	var step_rate := lerpf(.20, 1.0, swimmer.land_mix) if leaving_water else 1.0
	walking = speed > .12 and is_on_floor()
	if not desired.is_zero_approx() and not move_begun and previous_speed < .12 and gait.movement < .15:
		gait.step_phase = 0.24 if lead_index == 0 else 0.74
		lead_index = 1 - lead_index
	move_begun = not desired.is_zero_approx() or speed > .17
	attention.update(self,model,speed,delta)
	response.measure(self,model,speed,attention,delta)
	var grounded := is_on_floor()
	var slope_pose := slope_locomotion and grounded and jump.state == JumpMotion.State.GROUND and speed > .025
	var slope_blend := smoothstep(.12, .55, stealth.locomotion) if stance > 0.0 else 1.0
	var slope_weight := slopes.weight * slope_blend if slope_pose else 0.0
	var stride_scale := lerpf(1.0, slopes.stride_scale, slope_blend) if slope_pose else 1.0
	var balance_support := 0.0
	if balance_allowed and grounded:
		stride_scale *= ground_balance.stride_scale()
		balance_support = ground_balance.extra_support()
	var climbing_effort := .34 * slopes.uphill * smoothstep(.06, .34, speed) if slope_pose else 0.0
	gait.repose.exertion = minf(1.0, response.effort + climbing_effort)
	var wet_steps := can_wade and grounded and jump.state == JumpMotion.State.GROUND
	var shared_cycle := false
	if wet_steps:
		var distance := (global_position - from).slide(Vector3.UP).length()
		shared_cycle = wading.advance_cycle(delta, distance * step_rate, speed)
		if shared_cycle:
			gait.step_phase = wading.phase
	var dry_transfer := upright and grounded and jump.state == JumpMotion.State.GROUND and (
			immersion <= Wading.MIN_WET and wading.depth <= Wading.MIN_WET and wading.weight <= .002)
	var gait_travel := travel * step_rate if grounded and not shared_cycle else 0.
	var wet_run_pose := wading.run_blend * smoothstep(Wading.MIN_WET, .14, wading.depth) if wet_steps else 0.0
	gait.update(delta, gait_travel, speed if grounded else 0.,
			0.0 if stand.active else low, turned, (speed - previous_speed) / delta, dry_transfer,
			wet_run_pose, stride_scale, slope_weight, balance_support)
	if on_dry_ground:
		vault.blend_landing(delta)
		climb.recover_pose(delta)
	elif climb.recovery > 0.0:
		climb.recovery = 0.0
	if not on_dry_ground and vault.recovery > 0.0:
		vault.reset()
	response.pose(gait, self, model, attention, delta, moisture.hair_water())
	if stand.active and grounded:
		foot_support.set_precision(false, delta)
		foot_support.update(delta, beach, gait.step_phase, 0., 0., false, true, true,
				global_position.y, gait.stance_fraction, 0., 0.)
		stand.pose(beach, delta)
		if not stand.active:
			stealth.update(delta, 0., 0., 0., attention.look, true)
		was_low = false
		previous_speed = speed
		return
	if stand.active:
		stand.active = false
		crouching = true
		foot_support.reset()
	stealth.update(delta, stance, speed if grounded else 0., travel if grounded else 0.,
			attention.look, grounded, stride_scale)
	var is_low := stance > 0.0
	if slope_pose:
		slopes.pose(gait, model, low, speed, stealth.phase if is_low else gait.step_phase, slope_blend)
	if balance_allowed and grounded:
		ground_balance.pose(gait, model)
	if is_low != was_low:
		foot_support.reset()
	was_low = is_low
	# Salto e natação já esmaecem a pose capturada. Durante essas
	# transições as sondas em terra ficam fora dos solvers existentes.
	foot_support.set_precision(on_dry_ground and grounded and jump.state == JumpMotion.State.GROUND, delta)
	if is_low:
		foot_support.update_stealth(delta, beach, stealth.phase, stealth.locomotion,
				grounded, low, stealth.contact_phases, stealth.STRIDE_SCALE * stride_scale,
				stealth.posture_drop, stealth.support_weight, stealth.lowering, slope_weight)
		if stealth.support_weight > .001:
			stealth.hands.rest_contacts(smoothstep(.12, 1.0, stealth.support_weight), beach)
	elif jump.state == JumpMotion.State.GROUND or jump.uses_gait_support():
		if shared_cycle and speed > .10:
			wading.share_ground_contacts(beach)
		var run_support := lerpf(gait.running, gait.run_weight, gait.transition_weight)
		var resting_slope := 0.0
		if on_dry_ground and grounded and not move_begun:
			var grade := get_floor_normal().angle_to(Vector3.UP)
			resting_slope = smoothstep(deg_to_rad(10.0), deg_to_rad(22.0), grade) * (
					1.0 - smoothstep(.04, .28, gait.movement))
		var recovery_steps := ground_balance.steps if check_balance and (
				ground_balance.reaction != GroundBalance.Reaction.NONE) else PackedVector4Array()
		foot_support.update(delta, beach, gait.step_phase, 0., gait.movement, run_support,
				grounded, not move_begun, global_position.y, gait.stance_fraction, gait.run_weight,
				gait.run_weight, stride_scale, slope_weight, resting_slope, recovery_steps)
	if check_balance:
		# A bota identifica a perna e a fase do impacto; a cápsula é a alternativa.
		ground_balance.inspect_feet(self, gait, foot_support, beach, from, pre_motion, pre_floor,
				response.stamina, delta)
		ground_balance.inspect_body(self, gait, beach, from, pre_motion, pre_floor, response.stamina)
		ground_balance.inspect_ground(beach, from, actual, pre_floor, get_floor_normal(),
				pre_motion, response.stamina, delta)
	else:
		ground_balance.has_history = false
	if shared_cycle:
		wading.pose(delta, actual, beach, ocean)
	if leaving_water:
		swimmer.finish_exit_pose(delta, grounded, foot_support, beach)
	if wet_exit_time > 0.0:
		emit_exit_drops(delta)
	if shared_cycle:
		wading.emit_steps(delta, actual, beach, ocean)
	if not is_low and jump.state != JumpMotion.State.GROUND:
		var jump_weight := jump.pose()
		if grounded:
			jump.support_ground(delta, speed, beach, foot_support, jump_weight)
	fall_body.pose(delta, fall, self, GRAVITY, low)
	if (on_dry_ground and grounded and not fall.active and not landing.active and not jump.requested
			and jump.state == JumpMotion.State.GROUND and vault.recovery <= 0.0 and climb.recovery <= 0.0
			and ground_balance.reaction == GroundBalance.Reaction.NONE):
		var available := 1.0 - smoothstep(.04, .30, stealth.support_weight) if is_low else 1.0
		if available > .015:
			foliage.brace(gait)
			foliage.pose(delta, gait, stealth.hands, low, available, speed > .12)
		else:
			foliage.contact_weights = Vector2.ZERO
	previous_speed = speed
	if breath.health > 0.0 or not fall.active:
		update_breath(delta, false, 0.0)


func step_ground_recovery(delta: float, direction: Vector3) -> void:
	landing.step(delta, self, direction, float(SPEEDS[pace]), GRAVITY)
	resize_water_capsule(landing.head_height)
	var before := global_position
	move_and_slide()
	if not is_on_floor():
		landing_capsule_handoff = true
		landing.clear()
		fall.begin(FallMotion.Cause.EDGE, before.y, velocity)
		jump.enter(JumpMotion.State.FALL, jump.fall, .29)
		return
	var speed := get_real_velocity().slide(Vector3.UP).length()
	walking = speed > .12
	gait.update(delta, before.distance_to(global_position), speed * smoothstep(.69, .99, landing.phase),
			0., 0., (speed - previous_speed) / delta)
	landing.pose(delta, self, GRAVITY)
	previous_speed = speed
	if landing.critical and landing.phase >= .53:
		landing.finish()
	elif landing.phase >= 1.0:
		landing.finish()
		response.stamina = maxf(0.0, response.stamina - .12 * landing.compression)
		response.sampled = false
		move_begun = walking
		foot_support.reset()
	if breath.health > 0.0:
		update_breath(delta, false, 0.0)


func try_climb(direction: Vector3) -> bool:
	var airborne := jump.state == JumpMotion.State.AIR
	var grounded := is_on_floor() and jump.state == JumpMotion.State.GROUND
	if not (grounded or airborne) or crouching or stance > .001 or stand.active or (
			climb.recovery > 0.0 or ground_balance.reaction != GroundBalance.Reaction.NONE):
		return false
	var approach := direction.slide(Vector3.UP)
	if approach.length_squared() < .045:
		approach = model.global_basis.z.slide(Vector3.UP)
	if not climb.begin(self, ocean, approach.normalized(), airborne, response.stamina):
		return false
	climb_window = 0.0
	fall.reset()
	fall_body.reset()
	jump.reset()
	wading.reset()
	ground_balance.reset()
	slopes.reset()
	foot_support.reset()
	vault.reset()
	traction = Vector3.ZERO
	previous_speed = 0.0
	yaw_rate = 0.0
	response.sampled = false
	return true


func step_climb(delta: float, direction: Vector3, command: int) -> void:
	desired_yaw = atan2(climb.supports.heading.x, climb.supports.heading.z)
	model.rotation.y = lerp_angle(model.rotation.y, desired_yaw, 1.0 - exp(-12.0 * delta))
	var outcome := climb.update(delta, self, direction, command, response.stamina)
	if outcome == ClimbMotion.Result.RELEASE:
		fall.begin(FallMotion.Cause.CLIMB, global_position.y, velocity)
		jump.enter(JumpMotion.State.FALL, jump.fall, .29)
	else:
		climb.pose(delta, response.stamina)
		response.stamina = maxf(0.0, response.stamina - climb.effort(delta))
		if outcome == ClimbMotion.Result.GROUND:
			climb.finish_ground()
			foot_support.reset()
			velocity = Vector3.DOWN * .19
			gait.step_phase = .08
			move_begun = false
	update_breath(delta, false, 0.0)


func step_vault(delta: float, direction: Vector3) -> void:
	var outcome := vault.move(delta, self, direction, ocean)
	desired_yaw = atan2(vault.plan.heading.x, vault.plan.heading.z)
	model.rotation.y = lerp_angle(model.rotation.y, desired_yaw, 1.0 - exp(-15.0 * delta))
	if outcome != VaultMotion.Outcome.ABORTED:
		vault.pose(delta)
	if outcome == VaultMotion.Outcome.LANDED:
		var exit := vault.plan.exit_speed
		velocity = vault.plan.heading * exit
		velocity.y = -.18
		gait.step_phase = .08 + (.50 if vault.plan.landing_lead == 1 else 0.0)
		previous_speed = exit
		move_begun = exit > .12
		vault.finish_pose()
		foot_support.reset()
	elif outcome == VaultMotion.Outcome.ABORTED:
		# move_and_collide preserva o is_on_floor anterior à transposição.
		var support := KinematicCollision3D.new()
		var has_floor := test_move(global_transform, Vector3.DOWN * .08, support, .001)
		if not has_floor or support.get_normal().y < cos(ORIGINAL_FLOOR_ANGLE):
			fall.begin(FallMotion.Cause.VAULT, global_position.y, velocity)
		previous_speed = velocity.slide(Vector3.UP).length()
	update_breath(delta, false, 0.0)


func step_water_ledge(delta: float) -> void:
	var outcome := water_ledge.move(delta, self)
	if outcome == WaterLedge.Step.BLOCKED:
		swimmer.dive.requested = false
		swimmer.capture_pose()
		swimmer.return_land_mix = 0.0
		swimmer.return_age = 0.0
		velocity = Vector3.ZERO
		wet_exit_time = 0.0
		return
	desired_yaw = atan2(water_ledge.heading.x, water_ledge.heading.z)
	model.rotation.y = lerp_angle(model.rotation.y, desired_yaw, 1.0 - exp(-12.0 * delta))
	water_ledge.pose(delta, swimmer, foot_support)
	emit_exit_drops(delta)
	if outcome == WaterLedge.Step.LANDED:
		water_ledge.stop()
		velocity = Vector3.ZERO
		exit_water(true, true)


func emit_exit_drops(delta: float) -> void:
	wet_exit_time = maxf(0.0, wet_exit_time - delta)
	exit_drop_interval -= delta
	if exit_drop_interval > 0.0 or ocean == null:
		return
	exit_drop_interval = .11
	var point := skeleton.to_global(skeleton.get_bone_global_pose(gait.hips).origin)
	point += Vector3(sin(model.rotation.y + PI * .5), -.04, cos(model.rotation.y + PI * .5)) * (
			.13 if absi(roundi(wet_exit_time / .11)) % 2 == 0 else -.13)
	var sample := Vector2(point.x, point.z)
	if point.y > ocean.surface(sample) + .065:
		var floor_y := beach.surface(sample)
		if water_ledge.active and water_ledge.age / water_ledge.duration > .73:
			floor_y = maxf(floor_y, water_ledge.top)
		ocean.exit_drops(point, velocity, floor_y, 2 if wet_exit_time > .25 else 1)


func dive_effects(delta: float) -> void:
	var dive := swimmer.dive
	if not dive.active or dive.cancelled or dive.elapsed < .21:
		return
	var head := skeleton.to_global(skeleton.get_bone_global_pose(gait.head).origin)
	var point := Vector2(head.x, head.z)
	var surface := ocean.surface(point)
	if head.y > surface - .02:
		return
	if not dive.splashed:
		dive.splashed = true
		ocean.dive_splash(point, dive.heading)
	dive.next_bubbles -= delta
	if dive.next_bubbles <= 0.0:
		dive.next_bubbles += .172
		ocean.dive_bubbles(head + dive.heading * .081, get_real_velocity(), 2 if dive.elapsed < .88 else 1)


func underwater_effects(delta: float) -> void:
	if swimmer.dive.active or not swimmer.underwater.take_bubble(delta):
		return
	var head := skeleton.get_bone_global_pose(gait.head)
	var facing := head.basis * skeleton.get_bone_global_rest(gait.head).basis.inverse()
	var mouth := skeleton.to_global(head.origin + facing * Vector3(0.0, .035, .092))
	var point := Vector2(mouth.x, mouth.z)
	if ocean.surface(point) - mouth.y > .19:
		ocean.dive_bubbles(mouth, get_real_velocity(), 1, .61)
