extends RefCounted

const Grove := preload("res://scripts/VegetacaoInterativa.gd")
const Hands := preload("res://scripts/ApoioDasMaosArthur.gd")
const Gait := preload("res://scripts/MarchaArthur.gd")

var grove: Grove
var density := 0.0
var guarding := 0.0
var side_load := 0.0
var heading := Vector3.BACK
var nearby: Array[Grove.Shrub] = []
var sound: AudioStreamPlayer3D
var rustles: Array[AudioStream] = []
var rng := RandomNumberGenerator.new()
var interval := 0.0
var previous_sound := -1
var contact_weights := Vector2.ZERO
var contact_points := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var held: Array[Grove.Shrub] = [null, null]
var branch := Vector2i(-1, -1)
var posture := Vector3.ZERO


func setup(field: Grove, actor: CharacterBody3D) -> void:
	grove = field
	rng.randomize()
	for name in ["grama-1", "grama-2", "grama-3", "folhas-1", "folhas-2", "folhas-3", "galho-1", "galho-2", "galho-3"]:
		rustles.append(load("res://assets/audio/vegetacao/" + name + ".ogg"))
	sound = AudioStreamPlayer3D.new()
	sound.name = "VegetacaoAudio"
	sound.position.y = .65
	sound.unit_size = 2.1
	sound.max_distance = 13.0
	actor.add_child(sound)


func reset() -> void:
	density = 0.0
	guarding = 0.0
	side_load = 0.0
	contact_weights = Vector2.ZERO
	held[0] = null
	held[1] = null
	branch = Vector2i(-1, -1)
	posture = Vector3.ZERO
	nearby.clear()
	if is_instance_valid(sound) and sound.playing:
		sound.stop()


func sample(dt: float, origin: Vector3, direction: Vector3, velocity: Vector3, crouch: float) -> float:
	if not is_instance_valid(grove):
		return 1.0
	var speed := velocity.slide(Vector3.UP).length()
	var moving := direction.length_squared() > .016
	if moving:
		heading = direction.slide(Vector3.UP).normalized()
	var p := Vector2(origin.x, origin.z)
	var travel := Vector2(heading.x, heading.z)
	var right := Vector2(travel.y, -travel.x)
	var torso := p + travel * .20
	nearby = grove.nearby(torso)
	var load := 0.0
	var flank := 0.0
	var woody := false
	for shrub in nearby:
		var center := Vector2(shrub.root.origin.x, shrub.root.origin.z)
		var diff := center - torso
		var radius := .57 * shrub.scale
		var closeness := 1.0 - smoothstep(.12, radius + .34, diff.length())
		var height_offset := absf(shrub.root.origin.y - origin.y)
		closeness *= 1.0 - smoothstep(.34, .94, height_offset)
		if closeness <= .001 or not moving:
			continue
		load += closeness * shrub.density
		flank += closeness * clampf(diff.dot(right) * 2.8, -1.0, 1.0)
		var push := (travel * .68 + diff.normalized() * .52).limit_length()
		var drive := lerpf(.22, .53, smoothstep(.25, 4.8, speed)) * closeness
		grove.press(shrub, dt, push, drive)
		woody = woody or (closeness > .48 and shrub.stiffness > 24.0)
	density = lerpf(density, minf(1.0, load), 1.0 - exp(-6.0 * dt))
	side_load = lerpf(side_load, clampf(flank, -1.0, 1.0), 1.0 - exp(-6.0 * dt))
	var grass := grove.touch_grass(p, atan2(travel.x, travel.y), speed if moving else 0.0)
	play_rustle(dt, speed if moving else 0.0, grass, woody)
	return 1.0 - lerpf(.19, .12, crouch) * density


func play_rustle(dt: float, speed: float, grass: bool, woody: bool) -> void:
	interval -= dt
	if interval > 0.0 or speed < .15 or (not grass and density < .10):
		return
	var type := (2 if woody and rng.randf() < .42 else 1) if density > .12 else 0
	var index := type * 3 + rng.randi_range(0, 2)
	if index == previous_sound:
		index = type * 3 + (index - type * 3 + rng.randi_range(1, 2)) % 3
	previous_sound = index
	sound.stream = rustles[index]
	sound.volume_db = lerpf(-26.0, -12.0, smoothstep(.2, 5.0, speed)) + density * 4.0
	sound.pitch_scale = rng.randf_range(.84, 1.16)
	sound.play()
	interval = lerpf(.65, .27, smoothstep(.24, 5.0, speed)) * rng.randf_range(.82, 1.21)


func pose(dt: float, gait: Gait, hands: Hands, crouch: float, free_hands: float, moving: bool) -> void:
	if not is_instance_valid(grove):
		return
	var rig := gait.skeleton
	var face := rig.to_global(rig.get_bone_global_pose(gait.head).origin)
	var up_guard := 0.0
	for i in hands.arms.size():
		var arm := hands.arms[i]
		var shoulder := rig.to_global(rig.get_bone_global_pose(arm.upper).origin)
		var right := rig.global_basis.x.normalized()
		var front := rig.global_basis.z.normalized()
		var chosen := choose_branch(i, shoulder, face, right, front, arm, moving and free_hands > .05)
		var target_weight := chosen if free_hands > 0.0 else 0.0
		contact_weights[i] = move_toward(contact_weights[i], target_weight * free_hands, dt * (6.0 if chosen > 0.0 else 4.6))
		if contact_weights[i] < .002:
			continue
		var offer := contact_points[i]
		var palm_up := smoothstep(face.y - .21, face.y + .05, offer.y)
		up_guard = maxf(up_guard, palm_up * contact_weights[i])
		var outward := right * arm.side
		var fingers := (Vector3.UP + outward * .56 - front * .12).normalized()
		var thumb := (outward * -.69 - front * .53).normalized()
		var to_local := rig.global_basis.inverse()
		arm.orientation = (hands.palm_basis(to_local * fingers, to_local * thumb) * arm.palm_frame.inverse()).orthonormalized()
		var wrist := offer - fingers * .075 - front * .018
		hands.solve(arm, rig.to_local(wrist), contact_weights[i], false, Vector3(arm.side * .66, -.94, -.40))
		if held[i] != null and chosen > .01:
			var palm := rig.to_global(rig.get_bone_global_pose(arm.hand).origin) + fingers * .075
			if palm.distance_squared_to(offer) < .0225:
				var away := (Vector2(outward.x, outward.z) * .66 + Vector2(front.x, front.z) * .54).normalized()
				grove.press(held[i], dt, away, .27 * contact_weights[i])
	guarding = lerpf(guarding, up_guard, 1.0 - exp(-8.0 * dt))
	# Rotate the head only: the existing spine/hip motion and solved palms stay aligned.
	if guarding > .005:
		gait.rotate_spine(gait.head, .085 * guarding, -.11 * side_load * guarding, .055 * side_load * guarding)
	if density > .005 and free_hands > .0:
		# Roll about the spine before the next frame's IK solve; feet retain their contacts.
		posture = Vector3(.04 * density * (1.0 - .45 * crouch), 0.0, -.045 * side_load) * free_hands
	else:
		posture = Vector3.ZERO


func brace(gait: Gait) -> void:
	if not posture.is_zero_approx():
		gait.rotate_spine(gait.chest, posture.x, posture.y, posture.z)


func choose_branch(index: int, shoulder: Vector3, face: Vector3, right: Vector3, front: Vector3,
		arm: Hands.Arm, enabled: bool) -> float:
	if not enabled:
		held[index] = null
		branch[index] = -1
		return 0.0
	var best := INF
	var winner: Grove.Shrub
	var tip_index := -1
	var point := Vector3.ZERO
	for shrub in nearby:
		for i in Grove.TIPS.size():
			var tip := grove.branch_tip(shrub, i)
			var offset := tip - shoulder
			var distance := offset.length()
			var forward := offset.dot(front)
			if forward < .025 or distance > arm.upper_length + arm.forearm_length + .045:
				continue
			if tip.y < shoulder.y - .38 or tip.y > face.y + .16 or offset.dot(right) * arm.side < -.13:
				continue
			if held[1 - index] == shrub and branch[1 - index] == i:
				continue
			var stable := shrub == held[index] and i == branch[index]
			var rating := distance + absf(offset.y + .025) * .2 - (.14 if stable else 0.0)
			if rating < best:
				best = rating
				winner = shrub
				tip_index = i
				point = tip
	held[index] = winner
	branch[index] = tip_index
	if winner == null:
		return 0.0
	var prior := contact_points[index]
	contact_points[index] = point if contact_weights[index] < .01 else prior.move_toward(point, .14)
	return 1.0 - .17 * smoothstep(.38, .56, shoulder.distance_to(point))
