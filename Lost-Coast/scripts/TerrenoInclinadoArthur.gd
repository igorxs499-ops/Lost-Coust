extends RefCounted
## Ajustes de locomoção sobre os clipes existentes, usados apenas em solo seco.

const Gait := preload("res://scripts/MarchaArthur.gd")
const MAX_ANGLE := deg_to_rad(50.0)
# Tolerância numérica para a normal retornada pela colisão no ângulo-limite.
const MIN_FLOOR_Y := cos(MAX_ANGLE + .0001)
const SAMPLE_INTERVAL := 1.0 / 16.0

var normal := Vector3.UP
var blocked_normal := Vector3.ZERO
var ahead_normal := Vector3.UP
var has_ahead := false
var probe_time := 0.0
var probe_heading := Vector3.ZERO
var query := PhysicsRayQueryParameters3D.new()

var weight := 0.0
var uphill := 0.0
var downhill := 0.0
var sideways := 0.0
var speed_scale := 1.0
var stride_scale := 1.0


func setup(actor: CharacterBody3D) -> void:
	query.exclude = [actor.get_rid()]
	query.collision_mask = actor.collision_mask


func reset() -> void:
	normal = Vector3.UP
	blocked_normal = Vector3.ZERO
	has_ahead = false
	probe_time = 0.0
	probe_heading = Vector3.ZERO
	update_profile(Vector3.ZERO)


func sample(actor: CharacterBody3D, direction: Vector3, delta: float) -> void:
	if not actor.is_on_floor():
		reset()
		return

	var floor_normal := actor.get_floor_normal()
	var heading := direction.slide(Vector3.UP).normalized()
	var moving := not heading.is_zero_approx()
	probe_time -= delta
	if not moving:
		blocked_normal = Vector3.ZERO
		has_ahead = false
		probe_time = 0.0
	elif probe_time <= 0.0 or probe_heading.dot(heading) < .85:
		probe(actor, floor_normal, heading)

	var target := floor_normal
	if has_ahead:
		target = floor_normal.lerp(ahead_normal, .26).normalized()
	normal = normal.lerp(target, 1.0 - exp(-9.5 * delta)).normalized()
	if not moving:
		heading = actor.get_real_velocity().slide(Vector3.UP).normalized()
	var previous_stride := stride_scale
	update_profile(heading)
	stride_scale = lerpf(previous_stride, stride_scale, 1.0 - exp(-8.0 * delta))


func probe(actor: CharacterBody3D, floor_normal: Vector3, heading: Vector3) -> void:
	probe_time = SAMPLE_INTERVAL
	probe_heading = heading
	has_ahead = false
	blocked_normal = Vector3.ZERO
	var speed := actor.get_real_velocity().slide(Vector3.UP).length()
	var lead := clampf(.28 + .055 * speed, .28, .54)
	var predicted_floor := actor.global_position + heading * lead
	query.from = predicted_floor + Vector3.UP * .80
	query.to = predicted_floor - Vector3.UP * .72
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var hit_normal: Vector3 = hit.normal
	if hit_normal.y >= MIN_FLOOR_Y:
		# Ignore a face superior de um degrau ou caixa que a cápsula não pode alcançar.
		var expected_rise := -floor_normal.dot(heading) * lead / maxf(.01, floor_normal.y)
		has_ahead = absf((hit.position as Vector3).y - actor.global_position.y - expected_rise) < .24
		ahead_normal = hit_normal
	elif heading.dot(hit_normal) < -.12 and (hit.position as Vector3).y > actor.global_position.y + .025:
		blocked_normal = hit_normal.slide(Vector3.UP).normalized()


func constrain(motion: Vector3) -> Vector3:
	# Conserve a tangente e a possibilidade de recuar da face íngreme.
	return motion - blocked_normal * minf(0.0, motion.dot(blocked_normal))


func update_profile(heading: Vector3) -> void:
	var angle := acos(clampf(normal.y, 0.0, 1.0))
	var mild := smoothstep(deg_to_rad(10.0), deg_to_rad(25.0), angle)
	var effort := smoothstep(deg_to_rad(25.0), deg_to_rad(40.0), angle)
	var limit := smoothstep(deg_to_rad(40.0), MAX_ANGLE, angle)
	weight = .32 * mild + .48 * effort + .20 * limit
	var toward_rise := -normal.slide(Vector3.UP).normalized()
	var along := clampf(toward_rise.dot(heading), -1.0, 1.0)
	uphill = weight * maxf(0.0, along)
	downhill = weight * maxf(0.0, -along)
	sideways = weight * sqrt(maxf(0.0, 1.0 - along * along))
	speed_scale = 1.0 - .72 * uphill - .52 * downhill - .44 * sideways
	stride_scale = 1.0 - .33 * uphill - .25 * downhill - .19 * sideways


func acceleration_scale(braking: bool) -> float:
	return 1.0 + .55 * downhill if braking else 1.0 - .38 * uphill - .44 * downhill - .18 * sideways


func pose(gait: Gait, model: Node3D, low: float, speed: float, phase: float, locomotion: float) -> void:
	var amount := weight * locomotion * smoothstep(.025, .26 if low < .5 else .19, speed)
	if amount <= .0001:
		return

	var rig: Skeleton3D = gait.skeleton
	var slope := model.global_basis.inverse() * -normal.slide(Vector3.UP).normalized()
	var climb := maxf(0.0, slope.z) * amount
	var descend := maxf(0.0, -slope.z) * amount
	var cross_slope := slope.x * amount
	var transfer := sin(TAU * phase + .30)
	var loading := 1.0 - smoothstep(.025, .19, fposmod(phase, .5))

	# Leve o centro de massa sobre o pé apoiado. O IK usa a nova altura
	# do quadril para flexionar as pernas sem alterar seus comprimentos.
	var shift := Vector3(.034 * cross_slope + .018 * transfer * amount,
		-(.047 * climb + .032 * descend + .019 * absf(cross_slope)) *
			lerpf(.66, 1.0, loading) * lerpf(1.0, .53, low),
		.051 * climb - .040 * descend)
	var parent := rig.get_bone_parent(gait.hips)
	var local := rig.get_bone_global_pose(parent).basis.inverse() * shift
	rig.set_bone_pose_position(gait.hips, rig.get_bone_pose_position(gait.hips) + local)
	var pitch := (.35 * climb - .19 * descend) * lerpf(1.0, .64, low)
	var roll := -.19 * cross_slope - .032 * transfer * amount
	gait.rotate_spine(gait.hips, pitch * .20, 0.0, roll * .24)
	gait.rotate_spine(gait.spine, pitch * .46, 0.0, roll * .41)
	gait.rotate_spine(gait.chest, pitch * .34, 0.0, roll * .35)
	gait.rotate_spine(gait.head, -pitch * .66, 0.0, -roll * .68)

	# Braços contrabalançam a bacia e abrem discretamente na descida.
	for index in gait.arms.size():
		var bone: int = gait.arms[index]
		var side := 1.0 if index == 0 else -1.0
		var arm_pitch := side * sin(TAU * phase - .24) * (.085 * climb - .105 * descend)
		var open := side * (.09 * descend + .083 * absf(cross_slope))
		rotate_arm(rig, bone, arm_pitch, open)


static func rotate_arm(rig: Skeleton3D, bone: int, pitch: float, roll: float) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis.orthonormalized().inverse()
	var rotation := Quaternion(parent * Vector3.RIGHT, pitch) * Quaternion(parent * Vector3.BACK, roll)
	rig.set_bone_pose_rotation(bone, (rotation * rig.get_bone_pose_rotation(bone)).normalized())
