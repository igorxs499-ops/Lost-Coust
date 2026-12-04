extends Node

signal joined
signal failed(message: String)
signal presence_changed(count: int)
signal pose_received(packet: PackedByteArray)

const VERSION := 1
const HEADER_BYTES := 29
const BONE_COUNT := 37
const POSE_BYTES := HEADER_BYTES + BONE_COUNT * 8
const SEND_INTERVAL := 1.0 / 15.0
const MAP_EDGE := preload("res://scripts/FundoDoMar.gd").LIMIT
const COAST_SPAN := 512.0
const OFFSHORE_WIRE_START := 384.0
const OFFSHORE_WIRE_END := 511.75
const OFFSHORE_YAW_BASE := 4.25
const OFFSHORE_YAW_STEP := 1.25
const OFFSHORE_YAW_SCALE := .15
const SERVER_SETTING := "multiplayer/server_url"

var room := ""
var slot := 0
var count := 0
var socket: WebSocketPeer
var request: Dictionary
var deadline := 0
var send_in := 0.0


func connect_room(code: String) -> void:
	leave()
	request = {"version": VERSION, "type": "create" if code.is_empty() else "join", "code": code}
	socket = WebSocketPeer.new()
	deadline = Time.get_ticks_msec() + 90000
	var url := str(ProjectSettings.get_setting(SERVER_SETTING, ""))
	if socket.connect_to_url(url) != OK:
		_fail("Não foi possível conectar ao servidor.")


func _process(_delta: float) -> void:
	if socket == null:
		return
	socket.poll()
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		if not request.is_empty():
			socket.send_text(JSON.stringify(request))
			request.clear()
		while socket != null and socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			if socket.was_string_packet():
				receive_text(packet.get_string_from_utf8())
			elif slot != 0 and packet.size() == POSE_BYTES and packet[0] == 3 - slot:
				pose_received.emit(packet)
	if socket == null:
		return
	if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_fail("A conexão caiu." if slot != 0 else "Não foi possível conectar ao servidor.")
	elif slot == 0 and Time.get_ticks_msec() >= deadline:
		_fail("O servidor demorou para responder.")


func receive_text(text: String) -> void:
	var message: Variant = JSON.parse_string(text)
	if message is not Dictionary:
		return
	match message.get("type"):
		"joined":
			var new_slot := int(message.get("slot", 0))
			if slot != 0 or new_slot not in [1, 2]:
				return
			room = str(message.get("code", ""))
			slot = new_slot
			count = int(message.get("count", 1))
			joined.emit()
		"presence":
			if slot != 0:
				count = int(message.get("count", 1))
				presence_changed.emit(count)
		"error":
			_fail(str(message.get("message", "Erro ao entrar na sala.")))


func send_pose(delta: float, actor: CharacterBody3D, rig: Skeleton3D, hips: int, yaw: float) -> void:
	if socket == null or slot == 0 or count < 2 or socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	send_in -= delta
	if send_in > 0.0 or socket.get_current_outbound_buffered_amount() > 4096:
		return
	send_in = SEND_INTERVAL
	if rig.get_bone_count() != BONE_COUNT:
		return
	var packet := PackedByteArray()
	packet.resize(POSE_BYTES)
	var point := actor.global_position
	var pelvis := rig.get_bone_pose_position(hips)
	var transform_values := encode_position(point, yaw)
	transform_values.append_array(PackedFloat32Array([pelvis.x, pelvis.y, pelvis.z]))
	for index in transform_values.size():
		packet.encode_float(1 + 4 * index, transform_values[index])
	for bone in BONE_COUNT:
		var q := rig.get_bone_pose_rotation(bone)
		var offset := HEADER_BYTES + 8 * bone
		packet.encode_s16(offset, roundi(q.x * 32767.0))
		packet.encode_s16(offset + 2, roundi(q.y * 32767.0))
		packet.encode_s16(offset + 4, roundi(q.z * 32767.0))
		packet.encode_s16(offset + 6, roundi(q.w * 32767.0))
	socket.send(packet, WebSocketPeer.WRITE_MODE_BINARY)


# Keep the same relay packet layout. A yaw outside the normal angle range
# identifies which horizontal axes use the offshore coordinate range.
static func encode_position(point: Vector3, yaw: float) -> PackedFloat32Array:
	var turn := wrapf(yaw, -PI, PI)
	var offshore_x := absf(point.x) > COAST_SPAN
	var offshore_z := absf(point.z) > COAST_SPAN
	if not offshore_x and not offshore_z:
		return PackedFloat32Array([point.x, point.y, point.z, turn])
	var axes := int(offshore_x) + 2 * int(offshore_z)
	var marker := OFFSHORE_YAW_BASE + OFFSHORE_YAW_STEP * (axes - 1)
	return PackedFloat32Array([encode_axis(point.x) if offshore_x else point.x, point.y,
			encode_axis(point.z) if offshore_z else point.z, marker + OFFSHORE_YAW_SCALE * turn])


static func encode_axis(value: float) -> float:
	return signf(value) * remap(clampf(absf(value), COAST_SPAN, MAP_EDGE),
			COAST_SPAN, MAP_EDGE, OFFSHORE_WIRE_START, OFFSHORE_WIRE_END)


static func decode_axis(value: float) -> float:
	return signf(value) * remap(absf(value), OFFSHORE_WIRE_START, OFFSHORE_WIRE_END, COAST_SPAN, MAP_EDGE)


static func decode_position(packet: PackedByteArray) -> Vector4:
	var pose := Vector4(packet.decode_float(1), packet.decode_float(5), packet.decode_float(9), packet.decode_float(13))
	if not pose.is_finite() or absf(pose.w) <= PI + .02:
		return pose
	var band := roundi((pose.w - OFFSHORE_YAW_BASE) / OFFSHORE_YAW_STEP)
	var marker := OFFSHORE_YAW_BASE + OFFSHORE_YAW_STEP * band
	var turn := (pose.w - marker) / OFFSHORE_YAW_SCALE
	if band < 0 or band > 2 or absf(turn) > PI + .02:
		return Vector4(INF, INF, INF, INF)
	var axes := band + 1
	if axes & 1:
		if absf(pose.x) < OFFSHORE_WIRE_START or absf(pose.x) > OFFSHORE_WIRE_END:
			return Vector4(INF, INF, INF, INF)
		pose.x = decode_axis(pose.x)
	if axes & 2:
		if absf(pose.z) < OFFSHORE_WIRE_START or absf(pose.z) > OFFSHORE_WIRE_END:
			return Vector4(INF, INF, INF, INF)
		pose.z = decode_axis(pose.z)
	pose.w = turn
	return pose


func leave() -> void:
	if socket != null:
		socket.close()
	socket = null
	request.clear()
	room = ""
	slot = 0
	count = 0
	send_in = 0.0


func _fail(message: String) -> void:
	leave()
	failed.emit(message)
