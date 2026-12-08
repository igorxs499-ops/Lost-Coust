extends Node

const CoastControl := preload("res://scripts/CoastControl.gd")
const Arthur := preload("res://scripts/ArthurJogavel.gd")
const Seabed := preload("res://scripts/FundoDoMar.gd")
const WaterMeters := preload("res://scripts/MedidoresAquaticos.gd")

const WALK_SPEED:= 13.0
const LIFT_SPEED:= 7.0
const STICK_RADIUS:= 57.0
const LOOK_SENSITIVITY:= 0.004
const NO_FINGER:= -1

enum FreeMode { INSPECT, DETACHED, FLIGHT }

var camera: Camera3D
var beach: Node3D
var point_tapped: Callable
var controls: Control
var stick: Control
var lift: VBoxContainer
var perspective_button: Button
var jump_button: Button
var vault_button: Button
var climb_button: Button
var climbing_controls := false
var run_button: Button
var crouch_button: Button
var ground_controls: VBoxContainer
var action_fingers: Dictionary[int, bool] = {}
var water_fingers: Dictionary[int, float] = {}
var water_mouse := 0.0
var dive_camera_blend := 0.0
var dive_camera_settling := false
var swimming_controls := false
var depth_label: Label
var water_meters := WaterMeters.new()
var actor: Arthur
var grounded := false
var free_mode := FreeMode.INSPECT
var landing_from_flight := false
var player_angles := Vector2.ZERO
var first_person := false
var follow_distance := 3.65
var active:= false
var input_suspended := false
var movement_multiplier := 1.0
var look_multiplier := 1.0

var move_finger:= NO_FINGER
var look_finger:= NO_FINGER
var look_origin:= Vector2.ZERO
var look_dragged:= false
var mouse_look:= false
var stick_axis:= Vector2.ZERO
var velocity:= Vector3.ZERO
var lift_axis:= 0.0
var tilt:= 0.0
var heading:= 0.0


func configure(view: Camera3D, terrain: Node3D, layer: Control, tap: Callable, character: Arthur) -> void :
	camera = view
	beach = terrain
	point_tapped = tap
	actor = character

	controls = Control.new()
	layer.add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls.add_child(water_meters)
	water_meters.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	water_meters.offset_left = -86.0
	water_meters.offset_right = 86.0
	water_meters.offset_top = -155.0
	water_meters.offset_bottom = -88.0
	water_meters.alignment = BoxContainer.ALIGNMENT_END

	stick = Control.new()
	controls.add_child(stick)
	stick.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	stick.offset_left = 31.0
	stick.offset_right = 169.0
	stick.offset_top = -204.0
	stick.offset_bottom = -66.0
	stick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stick.draw.connect(_draw_stick)

	lift = VBoxContainer.new()
	controls.add_child(lift)
	lift.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	lift.offset_left = -149.0
	lift.offset_right = -29.0
	lift.offset_top = -208.0
	lift.offset_bottom = -92.0
	lift.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lift.add_theme_constant_override("separation", 8)
	_add_lift_button(lift, "up", "Subir", 1.0)
	_add_lift_button(lift, "down", "Descer", -1.0)

	ground_controls = VBoxContainer.new()
	ground_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ground_controls.add_theme_constant_override("separation", 6)
	controls.add_child(ground_controls)
	ground_controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ground_controls.offset_left = -166.0
	ground_controls.offset_right = -28.0
	ground_controls.offset_top = -421.0
	ground_controls.offset_bottom = -105.0
	depth_label = Label.new()
	depth_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	depth_label.add_theme_constant_override("outline_size", 5)
	depth_label.hide()
	ground_controls.add_child(depth_label)
	jump_button = CoastControl.make("up", "Pular")
	jump_button.pressed.connect(actor.request_jump)
	ground_controls.add_child(jump_button)
	vault_button = CoastControl.make("up", "Transpor")
	vault_button.pressed.connect(actor.request_vault)
	ground_controls.add_child(vault_button)
	climb_button = CoastControl.make("up", "Escalar")
	climb_button.pressed.connect(actor.request_climb)
	ground_controls.add_child(climb_button)
	run_button = CoastControl.make("run", "Andar")
	run_button.toggle_mode = true
	run_button.pressed.connect(toggle_run)
	ground_controls.add_child(run_button)
	crouch_button = CoastControl.make("crouch", "Agachar")
	crouch_button.toggle_mode = true
	crouch_button.focus_mode = Control.FOCUS_NONE
	crouch_button.pressed.connect(toggle_crouch)
	ground_controls.add_child(crouch_button)
	connect_water_hold(jump_button, 1.0)
	connect_water_hold(crouch_button, -1.0)
	perspective_button = CoastControl.make("camera", "1ª pessoa")
	perspective_button.pressed.connect(toggle_perspective)
	ground_controls.add_child(perspective_button)
	controls.hide()
	set_process(false)
	set_physics_process(false)


func _add_lift_button(parent: Control, icon: String, caption: String, direction: float) -> void :
	var button := CoastControl.make(icon, caption)
	button.custom_minimum_size.x = 104.0
	button.button_down.connect( func() -> void : lift_axis = direction)
	button.button_up.connect( func() -> void :
		if lift_axis == direction:
			lift_axis = 0.0)
	parent.add_child(button)


func connect_water_hold(button: Button, direction: float) -> void:
	button.button_down.connect(func() -> void:
		if actor.swimmer.active:
			water_mouse = direction
			if direction < 0.0:
				actor.request_dive()
	)
	button.button_up.connect(func() -> void:
		if water_mouse == direction:
			water_mouse = 0.0
	)


func set_active(enabled: bool, beach_start := false, play_as_arthur := false,
		mode := FreeMode.INSPECT) -> void:
	var already_walking := grounded
	var was_detached := active and not grounded and free_mode == FreeMode.DETACHED
	var was_flying := active and not grounded and free_mode == FreeMode.FLIGHT
	active = enabled
	grounded = enabled and play_as_arthur
	free_mode = mode
	var detaching := enabled and not grounded and mode == FreeMode.DETACHED
	landing_from_flight = (was_flying or landing_from_flight) and (grounded or detaching)
	if detaching and already_walking:
		player_angles = Vector2(heading, tilt)
	elif detaching and not was_detached:
		player_angles = Vector2(wrapf(actor.model.rotation.y - PI, -PI, PI), -.24)
	controls.visible = enabled
	lift.visible = enabled and not grounded
	ground_controls.visible = grounded
	water_meters.hide()
	set_process(enabled and not grounded)
	set_physics_process(grounded or landing_from_flight)
	_reset_input()
	if not landing_from_flight:
		actor.set_controlled(grounded or detaching)
	if not enabled:
		return
	if grounded:
		if was_detached:
			heading = player_angles.x
			tilt = player_angles.y
		elif not already_walking and not landing_from_flight:
			heading = wrapf(actor.model.rotation.y - PI, -PI, PI)
			tilt = -0.24
		if not already_walking:
			follow_distance = 3.65
		actor.set_first_person(first_person)
		_update_perspective_button()
		sync_ground_buttons()
		return
	if detaching:
		actor.set_first_person(false)
	if beach_start and not already_walking and not was_detached and not was_flying:
		var point := Vector2(-4.0, 10.0)
		camera.position = Vector3(point.x, beach.surface(point) + 1.65, point.y)
		camera.rotation = Vector3(-0.11, 0.2, 0.0)
	heading = camera.rotation.y
	tilt = clampf(camera.rotation.x, -1.47, 1.47)


func toggle_perspective() -> void:
	if not grounded:
		return
	first_person = not first_person
	actor.set_first_person(first_person)
	if not first_person:
		tilt = clampf(tilt, -0.77, -0.08)
	_update_perspective_button()


func _update_perspective_button() -> void:
	perspective_button.text = "3ª pessoa" if first_person else "1ª pessoa"


func toggle_run() -> void:
	if not grounded:
		return
	actor.toggle_run()
	sync_ground_buttons()


func toggle_crouch() -> void:
	if grounded and actor.climb.active:
		actor.request_climb_down()
		return
	if not grounded or (actor.crouching and movement_input().length() > .12):
		sync_ground_buttons()
		return
	actor.toggle_crouch()
	sync_ground_buttons()


func sync_ground_buttons() -> void:
	var swimming := actor.swimmer.active
	var climbing := actor.climb.active
	if swimming != swimming_controls or climbing != climbing_controls:
		swimming_controls = swimming
		climbing_controls = climbing
		jump_button.text = "Subir" if swimming or climbing else "Pular"
		crouch_button.icon = CoastControl.texture("down" if swimming or climbing else "crouch")
		crouch_button.set_pressed_no_signal(false)
		crouch_button.toggle_mode = not swimming and not climbing
		depth_label.visible = swimming or climbing
		run_button.visible = not swimming and not climbing
		vault_button.visible = not swimming and not climbing
		climb_button.visible = not swimming and not climbing
		if not swimming:
			water_fingers.clear()
			water_mouse = 0.0
			if not first_person:
				tilt = clampf(tilt, -.77, -.08)
	if climbing:
		crouch_button.text = "Descer"
		crouch_button.disabled = false
		return
	if swimming:
		crouch_button.text = "Mergulhar"
		crouch_button.disabled = false
		return
	run_button.set_pressed_no_signal(actor.running)
	crouch_button.set_pressed_no_signal(actor.crouching)
	run_button.text = actor.PACE_LABELS[actor.pace]
	crouch_button.text = ("Levantando…" if actor.stand.active else
			("Levantar" if actor.crouching else "Agachar"))
	crouch_button.disabled = stand_button_disabled()
	run_button.disabled = actor.crouching or actor.stand.active


func stand_button_disabled() -> bool:
	return not actor.climb.active and (actor.crouch_blocked_by_run() or actor.stand.active or (actor.crouching and (
			not actor.can_start_stand() or movement_input().length() > .12)))


func _reset_input() -> void :
	action_fingers.clear()
	water_fingers.clear()
	water_mouse = 0.0
	move_finger = NO_FINGER
	look_finger = NO_FINGER
	mouse_look = false
	stick_axis = Vector2.ZERO
	velocity = Vector3.ZERO
	lift_axis = 0.0
	if is_instance_valid(stick):
		stick.queue_redraw()


func set_input_suspended(suspended: bool) -> void:
	input_suspended = suspended
	_reset_input()


func _draw_stick() -> void :
	var center:= stick.size * 0.5
	stick.draw_circle(center, STICK_RADIUS, Color("#10221fb5"), true, -1.0, true)
	stick.draw_arc(center, STICK_RADIUS, 0.0, TAU, 64, Color("#e1e0c8b5"), 1.35, true)
	for direction in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		stick.draw_line(center + direction * 42.0, center + direction * 51.0, Color("#f4ebd6aa"), 1.5, true)
	var thumb:= center + stick_axis * STICK_RADIUS * 0.72
	stick.draw_circle(thumb, 20.0, Color("#e8dac4cf"), true, -1.0, true)
	stick.draw_arc(thumb, 13.0, 0.0, TAU, 32, Color("#34483ab5"), 1.35, true)


func _move_stick(point: Vector2) -> void :
	var center:= stick.get_global_rect().get_center()
	stick_axis = ((point - center) / STICK_RADIUS).limit_length()
	stick.queue_redraw()


func movement_input() -> Vector2:
	var move := stick_axis
	if Input.is_physical_key_pressed(KEY_W):
		move.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		move.y += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		move.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		move.x += 1.0
	return move.limit_length()


func _process(delta: float) -> void :
	if input_suspended:
		return
	var move := movement_input()
	var lift:= lift_axis + float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	var desired:= Basis(Vector3.UP, heading) * Vector3(move.x * WALK_SPEED, clampf(lift, -1.0, 1.0) * LIFT_SPEED, move.y * WALK_SPEED) * movement_multiplier
	velocity = velocity.lerp(desired, 1.0 - exp( - delta * 12.0))
	var position:= camera.position + velocity * delta
	var limit := Seabed.LIMIT - .35
	position.x = clampf(position.x, -limit, limit)
	position.z = clampf(position.z, -limit, limit)
	var ground: float = beach.surface(Vector2(position.x, position.z))
	position.y = clampf(position.y, ground + .54, maxf(48.0, ground + .54))
	camera.position = position
	camera.rotation = Vector3(tilt, heading, 0.0)


func _physics_process(delta: float) -> void:
	if landing_from_flight:
		landing_from_flight = false
		var flight_heading := camera.global_rotation.y
		actor.arrive_from_flight(camera.global_position, flight_heading)
		actor.set_controlled(true)
		dive_camera_blend = 0.0
		dive_camera_settling = false
		if not grounded:
			player_angles = Vector2(flight_heading, -.24)
			set_physics_process(false)
			return
		heading = flight_heading
		tilt = -.24
	var move := Vector2.ZERO if input_suspended else movement_input()
	var amount := move.length()
	var output := move.normalized() * inverse_lerp(0.12, 1.0, amount) if amount > 0.12 else Vector2.ZERO
	var yaw_basis := Basis(Vector3.UP, heading)
	var lift_input := water_mouse + float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	for amount_held: float in water_fingers.values():
		lift_input += amount_held
	actor.step(delta, yaw_basis * Vector3(output.x, 0.0, output.y),
			0.0 if input_suspended else clampf(lift_input, -1., 1.))
	water_meters.update(actor.breath, actor.swimmer.active)
	if (actor.swimmer.active != swimming_controls or actor.climb.active != climbing_controls
			or run_button.button_pressed != actor.running or crouch_button.button_pressed != actor.crouching
			or crouch_button.disabled != stand_button_disabled()):
		sync_ground_buttons()
	if climbing_controls:
		depth_label.text = "Resistência · %d%%" % roundi(actor.response.stamina * 100.0)
	if input_suspended:
		return
	var waterline := 0.0
	var below := 0.0
	if swimming_controls:
		var point := Vector2(actor.global_position.x, actor.global_position.z)
		waterline = actor.water_level(point)
		below = maxf(0., waterline - actor.global_position.y - actor.eye_height())
		var bottom: float = maxf(0., waterline - beach.surface(point))
		var edge := maxf(absf(point.x), absf(point.y)) > Seabed.LIMIT - 8.0
		depth_label.text = "Limite do mapa" if edge else ("Prof. · %.1f m" % below if below > .25 else "Fundo · %.1f m" % bottom)
		if actor.swimmer.dive.denied > 0.0:
			depth_label.text = "Sem espaço para mergulhar"
	update_dive_camera(delta, below)
	if first_person:
		camera.position = actor.global_position + Vector3.UP * actor.eye_height()
		camera.rotation = Vector3(tilt, heading, 0.0)
		return

	var pivot := actor.global_position + Vector3.UP * actor.follow_height()
	var orbit := yaw_basis * Vector3(0.0, -sin(tilt), cos(tilt))
	var wanted := pivot + orbit * 3.65
	if swimming_controls:
		wanted.y = lerpf(wanted.y, minf(wanted.y, waterline - .23), dive_camera_blend)
	var ray_length := pivot.distance_to(wanted)
	var query := PhysicsRayQueryParameters3D.create(pivot, wanted, 3, [actor.get_rid()])
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
	var allowed := ray_length
	if not hit.is_empty():
		allowed = maxf(0.35, pivot.distance_to(hit["position"]) - 0.16)
	follow_distance = minf(allowed, lerpf(follow_distance, allowed, 1.0 - exp(-9.0 * delta)))
	camera.position = pivot + (wanted - pivot).normalized() * follow_distance
	camera.look_at(pivot)


func update_dive_camera(delta: float, below: float) -> void:
	var diving := actor.swimmer.dive.active
	var swimming_underwater := actor.swimmer.underwater.weight > .02
	dive_camera_settling = dive_camera_settling or diving or swimming_underwater
	if not dive_camera_settling:
		dive_camera_blend = float(swimming_controls and below > .22)
		return
	# Keep the continuous depth response through the entire ascent, including manual swimming.
	var target := smoothstep(.09, .68, below) if swimming_controls else 0.0
	dive_camera_blend = lerpf(dive_camera_blend, target, 1.0 - exp(-6.5 * delta))
	if not diving and not swimming_underwater and not actor.swimmer.dive.surface_recovery and target == 0.0 and dive_camera_blend < .004:
		dive_camera_blend = 0.0
		dive_camera_settling = false


func _track_look(point: Vector2, relative: Vector2) -> void :
	look_dragged = look_dragged or look_origin.distance_to(point) > 6.0
	if look_dragged:
		heading = wrapf(heading - relative.x * LOOK_SENSITIVITY * look_multiplier, - PI, PI)
		var free_pitch := not grounded or first_person or actor.swimmer.active
		tilt = clampf(tilt - relative.y * LOOK_SENSITIVITY * look_multiplier,
				-1.47 if free_pitch else -0.77, 1.47 if free_pitch else -0.08)


func _input(event: InputEvent) -> void :
	if not active or input_suspended:
		return
	# A handled touch is still followed by emulated mouse input on some platforms.
	# The actual touch path owns the action, including its release.
	if (grounded and event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION
			and (not action_fingers.is_empty() or ground_controls.get_global_rect().has_point(event.position))):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if not event.pressed and action_fingers.erase(event.index):
			water_fingers.erase(event.index)
			get_viewport().set_input_as_handled()
			return
		if grounded and event.pressed and tap_ground_action(event.position, event.index):
			action_fingers[event.index] = true
			get_viewport().set_input_as_handled()
			return
		if event.pressed and move_finger == NO_FINGER and stick.get_global_rect().has_point(event.position):
			move_finger = event.index
			_move_stick(event.position)
		elif not event.pressed and event.index == move_finger:
			move_finger = NO_FINGER
			stick_axis = Vector2.ZERO
			stick.queue_redraw()
		elif not event.pressed and event.index == look_finger:
			look_finger = NO_FINGER
			if not event.canceled and not look_dragged and point_tapped.is_valid():
				point_tapped.call(event.position)
		else:
			return
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if action_fingers.has(event.index):
			get_viewport().set_input_as_handled()
			return
		if event.index == move_finger:
			_move_stick(event.position)
		elif event.index == look_finger:
			_track_look(event.position, event.relative)
		else:
			return
		get_viewport().set_input_as_handled()


func tap_ground_action(screen: Vector2, finger := NO_FINGER) -> bool:
	if actor.swimmer.active:
		if jump_button.get_global_rect().has_point(screen):
			water_fingers[finger] = 1.0
		elif crouch_button.get_global_rect().has_point(screen):
			water_fingers[finger] = -1.0
			actor.request_dive()
		elif perspective_button.get_global_rect().has_point(screen):
			toggle_perspective()
		else:
			return false
		return true
	if jump_button.get_global_rect().has_point(screen):
		actor.request_jump()
	elif vault_button.visible and vault_button.get_global_rect().has_point(screen):
		actor.request_vault()
	elif climb_button.visible and climb_button.get_global_rect().has_point(screen):
		actor.request_climb()
	elif run_button.visible and run_button.get_global_rect().has_point(screen):
		toggle_run()
	elif crouch_button.get_global_rect().has_point(screen):
		toggle_crouch()
	elif perspective_button.get_global_rect().has_point(screen):
		toggle_perspective()
	else:
		return false
	return true


func _unhandled_input(event: InputEvent) -> void :
	if not active or input_suspended:
		return
	if event is InputEventKey and event.pressed and not event.echo and grounded:
		match event.keycode:
			KEY_SPACE:
				actor.request_jump()
			KEY_E:
				actor.request_vault()
			KEY_F:
				actor.request_climb()
			KEY_V:
				toggle_perspective()
			KEY_SHIFT:
				toggle_run()
			KEY_CTRL, KEY_C:
				toggle_crouch()
			KEY_Q:
				actor.request_dive()
			_:
				return
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch and event.pressed and look_finger == NO_FINGER:
		look_finger = event.index
		look_origin = event.position
		look_dragged = false
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			mouse_look = true
			look_origin = event.position
			look_dragged = false
		elif mouse_look:
			mouse_look = false
			if not look_dragged and point_tapped.is_valid():
				point_tapped.call(event.position)
	elif event is InputEventMouseMotion and mouse_look:
		_track_look(event.position, event.relative)


func _notification(what: int) -> void :
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_reset_input()
