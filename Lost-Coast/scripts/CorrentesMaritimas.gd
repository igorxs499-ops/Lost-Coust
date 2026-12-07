extends RefCounted

const MAX_SPEED := .70
const Beach := preload("res://scripts/Beach.gd")


static func sample(point: Vector2, column: float, submerged: float, time: float) -> Vector3:
	var wet := smoothstep(.30, 1.50, column)
	if wet <= 0.0:
		return Vector3.ZERO
	var offshore := Beach.shore_offset(point.x) - point.y
	var open_water := smoothstep(11.0, 58.0, offshore)
	var channel_center := -17.0 + 9.0 * sin(offshore * .036)
	var channel_width := 1.0 - smoothstep(5.0, 25.0, absf(point.x - channel_center))
	var channel := channel_width * smoothstep(5.0, 20.0, offshore) * (1.0 - .35 * open_water)
	var angle := .48 * sin(point.x * .035 + offshore * .04) + .24 * sin(time * .022)
	var longshore := Vector2(cos(angle), sin(angle)) * lerpf(.13, .37, open_water)
	var jet := Vector2(.20 * sin(offshore * .06), -.55) * channel
	var pulse := .86 + .14 * sin(time * .039 + point.x * .027 - offshore * .018)
	var depth_gain := lerpf(1.0, .52, smoothstep(.65, 7.0, submerged))
	var flow := ((longshore + jet) * (wet * pulse * depth_gain)).limit_length(MAX_SPEED)
	return Vector3(flow.x, 0.0, flow.y)


static func opposition(direction: Vector3, flow: Vector3) -> float:
	var against := -direction.normalized().dot(flow)
	return smoothstep(.08, MAX_SPEED, against) * clampf(direction.length(), 0.0, 1.0)
