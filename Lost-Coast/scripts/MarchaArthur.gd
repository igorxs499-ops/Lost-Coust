extends RefCounted

const WALK_SPEED := 1.5
const RUN_SPEED := 5.13
const WALK_STRIDE := 1.49
const RUN_STRIDE := 2.43199
const CROUCH_STRIDE := 1.06
const WALK_SUPPORT := .61
const RUN_SUPPORT := .30

class Clip:
	var length := 1.0
	var animation: Animation
	var rotations := PackedInt32Array()
	var hips_track := -1

var skeleton: Skeleton3D
var rest := PackedVector3Array()
var neutral_rotations: Array[Quaternion] = []
var walk: Clip
var run: Clip
var run_weight := 0.0
var stance_fraction := WALK_SUPPORT
var transition_weight := 0.0
var leg_side := PackedInt32Array()
const Repose := preload("res://scripts/RepousoArthur.gd")
var repose: Repose
var relaxed_run_bones := PackedInt32Array()
var arms := PackedInt32Array()
var hips := -1
var chest := -1
var spine := -1
var head := -1
var axis_x := {}
var axis_y := {}
var axis_z := {}

var step_phase := 0.0
var breathing := 0.0
var movement := 0.0
var running := 0.0
var banking := 0.0
var effort := 0.0


func _init(skel: Skeleton3D, player: AnimationPlayer) -> void:
	skeleton = skel
	hips = skel.find_bone("Hips")
	chest = skel.find_bone("Chest")
	spine = skel.find_bone("Spine")
	head = skel.find_bone("Head")
	leg_side.resize(skel.get_bone_count())
	leg_side.fill(-1)
	for side in [".L", ".R"]:
		var index := 0 if side == ".L" else 1
		for name in ["Thigh", "Shin", "Foot", "Toe", "ThighTwist", "ShinTwist"]:
			var leg_bone := skel.find_bone(name + side)
			if leg_bone >= 0:
				leg_side[leg_bone] = index
		arms.append(skel.find_bone("UpperArm" + side))
		for part in ["Clavicle", "Fingers", "Fingertips", "Thumb", "ThumbTip"]:
			relaxed_run_bones.append(skel.find_bone(part + side))
	for index in skel.get_bone_count():
		rest.append(skel.get_bone_pose_position(index))
		neutral_rotations.append(skel.get_bone_pose_rotation(index))
	for index: int in [hips, spine, chest, head]:
		var basis := skel.get_bone_global_rest(index).basis.inverse()
		axis_x[index] = (basis * Vector3.RIGHT).normalized()
		axis_y[index] = (basis * Vector3.UP).normalized()
		axis_z[index] = (basis * Vector3.BACK).normalized()
	walk = load_clip(smooth_walk_arms(player.get_animation(&"Walk")))
	run = load_clip(preload("res://assets/personagem/CorridaArthur.res"))
	repose = Repose.new(skel)
	player.stop(true)
	player.active = false


# Fit the arm tracks over a complete loop, including the wrap. Sampling at
# startup keeps the hands in phase with the feet at any joystick speed.
func smooth_walk_arms(source: Animation) -> Animation:
	var result := source.duplicate() as Animation
	const SAMPLES := 64
	for track in source.get_track_count():
		if source.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := String(source.track_get_path(track).get_subname(0)).get_slice(".", 0)
		if bone not in ["Clavicle", "UpperArm", "Forearm", "ForearmTwist", "Hand"]:
			continue
		var reference := source.rotation_track_interpolate(track, 0.0)
		var mean := Vector3.ZERO
		var cosine := Vector3.ZERO
		var sine := Vector3.ZERO
		var cos2 := Vector3.ZERO
		var sin2 := Vector3.ZERO
		for i in SAMPLES:
			var angle := TAU * i / SAMPLES
			var rel := reference.inverse() * source.rotation_track_interpolate(track, source.length * i / SAMPLES)
			if rel.w < 0.0:
				rel = -rel
			var log_q := Vector3(rel.x, rel.y, rel.z)
			if log_q.length_squared() > 0.00000001:
				log_q = log_q.normalized() * (2.0 * atan2(log_q.length(), rel.w))
			mean += log_q / SAMPLES
			cosine += log_q * (2.0 * cos(angle) / SAMPLES)
			sine += log_q * (2.0 * sin(angle) / SAMPLES)
			cos2 += log_q * (2.0 * cos(2.0 * angle) / SAMPLES)
			sin2 += log_q * (2.0 * sin(2.0 * angle) / SAMPLES)
		while result.track_get_key_count(track) > 0:
			result.track_remove_key(track, result.track_get_key_count(track) - 1)
		for i in range(SAMPLES + 1):
			var angle := TAU * i / SAMPLES
			var motion := mean + cosine*cos(angle) + sine*sin(angle) + 0.65*(cos2*cos(2.0*angle) + sin2*sin(2.0*angle))
			var rot := Quaternion.IDENTITY
			if motion.length_squared() > 0.00000001:
				rot = Quaternion(motion.normalized(), motion.length())
			result.rotation_track_insert_key(track, source.length * i / SAMPLES, (reference * rot).normalized())
	return result


func load_clip(animation: Animation) -> Clip:
	var clip := Clip.new()
	clip.length = animation.length
	clip.animation = animation
	clip.rotations.resize(skeleton.get_bone_count())
	clip.rotations.fill(-1)
	for index in animation.get_track_count():
		var path := animation.track_get_path(index)
		if path.get_subname_count() == 0:
			continue
		var bone := skeleton.find_bone(path.get_subname(0))
		if bone < 0:
			continue
		match animation.track_get_type(index):
			Animation.TYPE_ROTATION_3D:
				clip.rotations[bone] = index
			Animation.TYPE_POSITION_3D:
				if bone == hips:
					clip.hips_track = index
	return clip


func clip_rotation(clip: Clip, bone: int, phase: float) -> Quaternion:
	var track := clip.rotations[bone]
	if track < 0:
		return neutral_rotations[bone]
	return clip.animation.rotation_track_interpolate(track, phase * clip.length)


func hip_at(clip: Clip, phase: float) -> Vector3:
	if clip.hips_track < 0:
		return rest[hips]
	return clip.animation.position_track_interpolate(clip.hips_track, phase * clip.length)


func rotate_spine(bone: int, pitch: float, turn: float, lean: float) -> void:
	var q := skeleton.get_bone_pose_rotation(bone)
	q = q * Quaternion(axis_x[bone], pitch) * Quaternion(axis_y[bone], turn) * Quaternion(axis_z[bone], lean)
	skeleton.set_bone_pose_rotation(bone, q.normalized())


# Remap one leg at a time: the walk has double support and the run has
# flight, so a single phase curve cannot match both feet. The common
# tangent keeps the ankle speed continuous at contact and release.
static func match_support(p: float, common: float, captured: float) -> float:
	var tangent := minf(captured / common, (1. - captured) / (1. - common))
	var loading := p <= common
	var span := common if loading else 1. - common
	var gain := captured if loading else 1. - captured
	var t := p / common if loading else (p - common) / span
	var t2 := t * t
	var eased := (3. - 2. * t) * t2
	var offset := 0. if loading else captured
	return offset + gain * eased + tangent * span * (2. * t2 * t - 3. * t2 + t)


func update(delta: float, distance: float, speed: float, crouch: float, turn_rate: float,
		acceleration: float, grounded_pace_change := false, water_run := 0.0,
		slope_stride := 1.0, slope_weight := 0.0, rescue_support := 0.0) -> void:
	repose.update(delta)
	var move_target := smoothstep(0.02, 0.62, speed)
	var run_target := maxf(smoothstep(WALK_SPEED + .04, 3.0, speed), water_run) * (1.0 - crouch)
	movement = lerpf(movement, move_target, 1.0 - exp(-delta * (10.0 if move_target > movement else 8.0)))
	running = lerpf(running, run_target, 1.0 - exp(-delta * 8.5))
	var blend_rate := 1.-exp(-delta*10.)
	run_weight = lerpf(run_weight, maxf(smoothstep(WALK_SPEED + .04, RUN_SPEED, speed), water_run) * (1. - crouch), blend_rate)
	# Em rampas fortes, libere o pé de trás antes que o desnível entre
	# os dois apoios ultrapasse a extensão disponível das pernas.
	var steep := smoothstep(.63, .99, slope_weight)
	var extra_support := .065 * slope_weight * (1.0 - steep) - .079 * steep
	stance_fraction = lerpf(WALK_SUPPORT, RUN_SUPPORT, run_weight) + extra_support + rescue_support
	transition_weight = movement * smoothstep(.012, .33, run_weight) * (1. - smoothstep(.67, .988, run_weight)) if grounded_pace_change else 0.
	banking = lerpf(banking, clampf(turn_rate * speed * .075, -0.34, 0.34), 1.0 - exp(-delta * 9.0))
	effort = lerpf(effort, clampf(acceleration * .025, -0.14, 0.18), 1.0 - exp(-delta * 9.0))

	breathing += delta * lerpf(.42, .67, running)
	var breath_phase := fposmod(breathing + .033 * sin(breathing * 8.5), 1.0)
	var walk_stride := lerpf(0.70, WALK_STRIDE, smoothstep(.10, 1.10, speed))
	var stride := lerpf(walk_stride, RUN_STRIDE, run_weight)
	stride = lerpf(stride,CROUCH_STRIDE,crouch)
	stride *= 1.0 - absf(banking) * .14
	# The travel on the ground advances the next step.
	step_phase = fposmod(step_phase + distance / (stride * slope_stride), 1.0)

	var walk_phases := Vector2(step_phase, step_phase)
	var run_phases := walk_phases
	if transition_weight > .001:
		for side in 2:
			var shift := side * .5
			var p := fposmod(step_phase + shift, 1.)
			walk_phases[side] = fposmod(lerpf(p, match_support(p, stance_fraction, WALK_SUPPORT), transition_weight) - shift, 1.)
			run_phases[side] = fposmod(lerpf(p, match_support(p, stance_fraction, RUN_SUPPORT), transition_weight) - shift, 1.)

	for bone in skeleton.get_bone_count():
		var base := repose.rotations[bone]
		if movement > .001:
			var side := leg_side[bone]
			var step := clip_rotation(walk, bone, walk_phases[side] if side >= 0 else step_phase)
			if run_weight > .001:
				var run_rotation := clip_rotation(run, bone, run_phases[side] if side >= 0 else step_phase)
				if bone in relaxed_run_bones:
					run_rotation = run_rotation.slerp(repose.rotations[bone], .17)
				step = step.slerp(run_rotation, run_weight)
			base = base.slerp(step, movement)
		skeleton.set_bone_pose_rotation(bone, base.normalized())
	var idle_hips := rest[hips] + Vector3(repose.pose.x, -.014, .002 * repose.inhale)
	var breath_mix := ((1.0-movement)*(1.0-crouch)+1.45*repose.exertion)*repose.inhale
	skeleton.set_bone_pose_position(spine, rest[spine] + Vector3(0.0,0.0006,0.0022)*breath_mix)
	skeleton.set_bone_pose_position(chest, rest[chest] + Vector3(0.0,0.0014,0.0008)*breath_mix)
	var standing := idle_hips
	var moving := hip_at(walk, step_phase).lerp(hip_at(run, step_phase), run_weight)
	var run_mix := movement * run_weight * (1.0 - crouch)
	var load_phase := fposmod(step_phase, .5)
	var loading := smoothstep(.01, .08, load_phase) * (1.0 - smoothstep(.08, .21, load_phase))
	moving.y -= .005 * loading * run_mix
	moving.x = lerpf(moving.x, moving.x * .88 + banking * .042, run_mix)
	skeleton.set_bone_pose_position(hips, standing.lerp(moving, movement))
	rotate_spine(spine, effort * .38 + .009 * run_mix, banking * .13, banking * lerpf(.24, -.34, run_mix))
	rotate_spine(chest, effort * .34, banking * .26, banking * lerpf(.33, -.16, run_mix))
	rotate_spine(head, -effort * .25 - .007 * run_mix, -banking * .19, banking * lerpf(-.24, .43, run_mix))
	if transition_weight > .001:
		pose_weight_transfer(loading)

	# Carry the arms just outside the hips throughout the swing. A fixed
	# shoulder offset preserves the wrist trajectory through the mid-stride.
	for i in arms.size():
		var shoulder := skeleton.get_bone_global_pose(arms[i])
		var outward := 1.0 if i == 0 else -1.0
		shoulder.basis = Basis(Vector3.BACK, outward * deg_to_rad(lerpf(9.5,0.0,run_weight)+3.*absf(banking)) * maxf(movement,crouch)) * shoulder.basis
		var parent := skeleton.get_bone_parent(arms[i])
		var local := skeleton.get_bone_global_pose(parent).basis.orthonormalized().inverse() * shoulder.basis.orthonormalized()
		skeleton.set_bone_pose_rotation(arms[i], local.get_rotation_quaternion().normalized())


func pose_weight_transfer(loading: float) -> void:
	var cycle := TAU * step_phase
	var load_side := sin(cycle + .31)
	var shoulder_lag := sin(cycle - .44)
	var pitch := clampf(effort * .28 + .022, -.024, .060)
	var position := skeleton.get_bone_pose_position(hips)
	position.x += .014 * load_side * transition_weight
	position.y -= .009 * loading * transition_weight
	skeleton.set_bone_pose_position(hips, position)
	rotate_spine(hips, 0., .040 * load_side * transition_weight, -.020 * load_side * transition_weight)
	rotate_spine(spine, pitch * transition_weight, -.028 * shoulder_lag * transition_weight, .014 * load_side * transition_weight)
	rotate_spine(chest, pitch * .40 * transition_weight, -.076 * shoulder_lag * transition_weight, .017 * shoulder_lag * transition_weight)
	rotate_spine(head, -pitch * .55 * transition_weight, .04 * shoulder_lag * transition_weight, 0.)
