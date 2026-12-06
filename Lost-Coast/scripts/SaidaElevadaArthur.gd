extends RefCounted

const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Swim := preload("res://scripts/NatacaoArthur.gd")
const Stroke := preload("res://scripts/NadoDeSuperficie.gd")

const MIN_LIP := .12
const MAX_LIP := .63
const MAX_REACH := .66
const TOP_CLEARANCE := .026
const CLIMB_RATE := .90
const BOOT_HALF_STANCE := .126

enum Step { BLOCKED, CLIMBING, LANDED }

var active := false
var high := false
var age := 0.0
var lockout := 0.0
var duration := 1.0
var heading := Vector3.BACK
var lip_edge := Vector3.ZERO
var start := Vector3.ZERO
var approach := Vector3.ZERO
var finish := Vector3.ZERO
var top := 0.0
var lead_foot := 0
var palm_points := PackedVector3Array()
var palm_normals := PackedVector3Array()
var wrist_anchors := PackedVector3Array()
var boot_points := PackedVector3Array()
var boot_normals := PackedVector3Array()
var initial_wrists := PackedVector3Array()
var initial_boots: Array[Transform3D] = []
var ray := PhysicsRayQueryParameters3D.new()
var overlap := PhysicsShapeQueryParameters3D.new()
var stand_shape := CapsuleShape3D.new()


func ready_to_probe(delta: float, input: Vector3, axis: float, swimmer: Swim) -> bool:
	lockout = maxf(0.0, lockout - delta)
	return lockout <= 0.0 and input.length_squared() > .31 and axis >= -.20 and (
			not swimmer.entering and not swimmer.dive.active and swimmer.underwater.weight < .12
			and swimmer.draft < Swim.SURFACE_DRAFT + .18)


func cast(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	ray.from = from
	ray.to = to
	return space.intersect_ray(ray)


func top_hit(space: PhysicsDirectSpaceState3D, point: Vector3, level: float, minimum_normal: float) -> Dictionary:
	var column := Vector3(point.x, level, point.z)
	var hit := cast(space, column + Vector3.UP * (MAX_LIP + .12), column - Vector3.UP * .11)
	if hit.is_empty() or not hit.collider is StaticBody3D or (hit.normal as Vector3).y < minimum_normal:
		return {}
	return hit


func begin(actor: CharacterBody3D, input: Vector3, level: float, swimmer: Swim, feet: Feet,
		radius: float, standing_height: float) -> bool:
	lockout = .09
	var space := actor.get_world_3d().direct_space_state
	ray.collision_mask = actor.collision_mask
	ray.exclude = [actor.get_rid()]
	heading = input.slide(Vector3.UP).normalized()
	var origin := actor.global_position
	var front := Vector3(origin.x, level + .042, origin.z)
	var wall := cast(space, front, front + heading * MAX_REACH)
	for height in [.25, .45]:
		if not wall.is_empty():
			break
		front.y = level + height
		wall = cast(space, front, front + heading * MAX_REACH)
	if wall.is_empty() or not wall.collider is StaticBody3D:
		return false
	var face: Vector3 = wall.normal
	if absf(face.y) > .69 or face.dot(heading) > -.58:
		return false
	var edge: Vector3 = wall.position
	lip_edge = edge
	# Advance square to the lip so both hands can share the load.
	heading = -face.slide(Vector3.UP).normalized()
	var side := Vector3.UP.cross(heading)
	palm_points.clear()
	palm_normals.clear()
	wrist_anchors.clear()
	for lane in [1.0, -1.0]:
		var point: Vector3 = edge + heading * .19 + side * (.205 * lane)
		var palm := top_hit(space, point, level, .72)
		if palm.is_empty():
			return false
		var contact: Vector3 = palm.position
		var lip := contact.y - level
		if lip < MIN_LIP or lip > MAX_LIP or contact.y - origin.y > 1.52:
			return false
		palm_points.append(contact)
		palm_normals.append(palm.normal)
		var normal: Vector3 = palm.normal
		wrist_anchors.append(contact - heading.slide(normal).normalized() * .054 + normal * .036)
	if absf(palm_points[0].y - palm_points[1].y) > .16:
		return false
	top = maxf(palm_points[0].y, palm_points[1].y)
	high = maxf(top - level, top - origin.y - .81) >= .43
	var step_forward := .52 if high else .48
	finish = edge + heading * step_forward
	top = maxf(top, level + MIN_LIP)
	boot_points.clear()
	boot_normals.clear()
	for foot in feet.feet:
		var point := finish + side * foot.lane * BOOT_HALF_STANCE + heading * (-.055 if foot.lane < 0. else .047)
		var plant := top_hit(space, point, level, .78)
		if plant.is_empty() or absf((plant.position as Vector3).y - top) > .18:
			return false
		var boot: Vector3 = plant.position
		# Confirm both ends of the sole fit. A railing or a thin lip is not a landing.
		for offset in [-.132, .142]:
			var support := top_hit(space, boot + heading * offset, level, .74)
			if support.is_empty() or absf((support.position as Vector3).y - boot.y) > .085:
				return false
		boot_points.append(boot)
		boot_normals.append(plant.normal)
	var landing_y := maxf(boot_points[0].y, boot_points[1].y)
	finish.y = landing_y + TOP_CLEARANCE
	stand_shape.radius = radius
	stand_shape.height = standing_height
	overlap.shape = stand_shape
	overlap.collision_mask = actor.collision_mask
	overlap.exclude = [actor.get_rid()]
	overlap.transform = Transform3D(Basis.IDENTITY, finish + Vector3.UP * (standing_height * .5 + .025))
	if not space.intersect_shape(overlap, 1).is_empty():
		return false

	start = origin
	approach = edge - heading * (radius + .068)
	approach.y = start.y
	var lift_point := Vector3(approach.x, maxf(top, landing_y) + .070, approach.z)
	var cross_point := Vector3(finish.x, lift_point.y, finish.z)
	var segment := actor.global_transform
	if actor.test_move(segment, approach - start):
		return false
	segment.origin = approach
	if actor.test_move(segment, lift_point - approach):
		return false
	segment.origin = lift_point
	if actor.test_move(segment, cross_point - lift_point):
		return false
	segment.origin = cross_point
	if actor.test_move(segment, finish - cross_point):
		return false

	swimmer.capture_pose()
	initial_wrists.clear()
	initial_boots.clear()
	var rig := swimmer.rig
	for arm in swimmer.forward.arms:
		initial_wrists.append(rig.to_global(rig.get_bone_global_pose(arm.hand).origin))
	for foot in feet.feet:
		initial_boots.append(rig.global_transform * rig.get_bone_global_pose(foot.ankle))
	lead_foot = 0 if initial_boots[0].origin.y >= initial_boots[1].origin.y else 1
	age = 0.0
	# Movement and the contact poses use this same clock.
	duration = (1.48 if high else 1.19) / CLIMB_RATE
	active = true
	return true


func move(delta: float, actor: CharacterBody3D) -> Step:
	age = minf(duration, age + delta)
	var phase := age / duration
	var reach := smoothstep(0.0, .27, phase)
	var transfer := smoothstep(.62, .96, phase)
	var lift := smoothstep(.15, .65, phase)
	var root := start.lerp(approach, reach).lerp(finish, transfer)
	root.y = lerpf(start.y, maxf(top, finish.y - TOP_CLEARANCE) + .070, lift)
	root.y = lerpf(root.y, finish.y, smoothstep(.90, 1.0, phase))
	var motion := root - actor.global_position
	# Use the same capsule on every tick; a new obstruction stops the climb.
	if actor.move_and_collide(motion) != null:
		stop()
		return Step.BLOCKED
	actor.velocity = motion / delta
	return Step.LANDED if phase >= 1.0 else Step.CLIMBING


func stop() -> void:
	active = false
	lockout = .45


func pose(delta: float, swimmer: Swim, feet: Feet) -> void:
	var phase := age / duration
	var gait := swimmer.gait
	var rig := swimmer.rig
	var press := smoothstep(.14, .42, phase) * (1.0 - smoothstep(.65, .98, phase))
	var gather := smoothstep(.08, .40, phase)
	var straighten := smoothstep(.77, 1.0, phase)
	var over_hands := smoothstep(.23, .54, phase) * (1.0 - smoothstep(.66, .94, phase))
	gait.repose.update(delta)
	for bone in rig.get_bone_count():
		rig.set_bone_pose_rotation(bone, gait.repose.rotations[bone])
	var hips := gait.rest[gait.hips]
	var rise := smoothstep(.62, .78, phase) * (1.0 - straighten)
	hips.y = lerpf(.58 if high else .64, .83, straighten) - .38 * over_hands + .24 * rise
	hips.z += .064 * press
	hips.x += feet.feet[lead_foot].lane * .055 * smoothstep(.59, .81, phase) * (1.0 - straighten)
	rig.set_bone_pose_position(gait.hips, hips)
	for bone in [gait.spine, gait.chest]:
		rig.set_bone_pose_position(bone, gait.rest[bone])
	var tilt := lerpf(.67 if high else .51, .13, straighten)
	tilt += .54 * over_hands * smoothstep(.39, .60, phase) * (1.0 - rise)
	swimmer.turn(gait.hips, Basis(Vector3.RIGHT, .62 * tilt))
	swimmer.turn(gait.spine, Basis(Vector3.RIGHT, .34 * tilt))
	swimmer.turn(gait.chest, Basis(Vector3.RIGHT, .12 * press))
	swimmer.turn(gait.head, Basis(Vector3.RIGHT, -.60 * tilt))
	swimmer.blend_from_pose(gather)
	balance_over_grip(swimmer, phase)
	for i in swimmer.forward.arms.size():
		var arm := swimmer.forward.arms[i]
		var normal := palm_normals[i]
		var along := heading.slide(normal).normalized()
		var hand_reach := smoothstep(.015, .28, phase)
		var release := 1.0 - smoothstep(.70 + i * .045, .91 + i * .045, phase)
		var transfer := initial_wrists[i].lerp(wrist_anchors[i], hand_reach)
		transfer.y += .13 * sin(PI * hand_reach)
		brace(swimmer.forward, arm, rig.to_local(transfer), rig.global_basis.inverse() * along,
				rig.global_basis.inverse() * normal, 1.0 if i == 0 else -1.0,
				smoothstep(0.0, .17, phase) * release, press)
	var across := Vector3.UP.cross(heading)
	var world_to_rig := rig.global_basis.inverse()
	var lateral := (world_to_rig * across).normalized()
	var forward := (world_to_rig * heading).normalized()
	for i in feet.feet.size():
		var foot := feet.feet[i]
		var normal := boot_normals[i]
		var ahead := heading.slide(normal).normalized()
		var aligned := Basis(ahead.cross(normal) * -1.0, normal, ahead).orthonormalized()
		var sole := (aligned * rig.get_bone_global_rest(foot.ankle).basis).orthonormalized()
		var heel := (sole * foot.heel_local).dot(normal)
		var toe_local := rig.get_bone_rest(foot.toe) * foot.tip_local
		var toe := (sole * toe_local).dot(normal)
		var planted := boot_points[i] + normal * (maxf(-heel, -toe) + .014)
		var leading := i == lead_foot
		var delay := 0.0 if leading else .135
		var lift := smoothstep(.32 + delay, .60 + delay, phase)
		var onto := smoothstep(.65 + delay, .82 + delay, phase)
		var settle := smoothstep(.65 + delay, .81 + delay, phase)
		var push := smoothstep(.10 + delay, .25 + delay, phase) * (1.0 - smoothstep(.26 + delay, .46 + delay, phase))
		var world_foot := initial_boots[i].basis.orthonormalized().slerp(sole,
				smoothstep(.31 + delay, .61 + delay, phase))
		# Lift outside the lip, sweep over it, then lower the sole onto its support.
		var swing := planted + heading * ((lip_edge - planted).dot(heading) - (.56 if leading else .63))
		swing.y = maxf(top, boot_points[i].y) + maxf(-(world_foot * foot.heel_local).y,
				-(world_foot * toe_local).y) + .048
		var target := initial_boots[i].origin.lerp(swing, lift)
		target -= (heading * .156 + Vector3.UP * .065) * push
		target += heading * (planted - swing).dot(heading) * onto
		target.y = lerpf(target.y, planted.y, settle)
		target += across * ((planted - target).dot(across) * smoothstep(.09, .42, phase))
		var ankle := rig.get_bone_global_pose(foot.ankle).origin
		var blend := smoothstep(.0, .25, phase)
		var hip := rig.get_bone_global_pose(foot.thigh).origin
		var goal := ankle.lerp(rig.to_local(target), blend)
		var offset := goal - hip
		var shortest := sqrt(foot.thigh_length ** 2 + foot.shin_length ** 2
				+ 2.0 * foot.thigh_length * foot.shin_length * cos(deg_to_rad(126.0)))
		var clearance := offset.slide(forward).length_squared()
		var setback := sqrt(maxf(0.0, shortest * shortest - clearance))
		var unfolding := smoothstep(.22, .44, phase) * (1.0 - smoothstep(.16, .66, onto))
		# Keep the ankle behind the hip while the leg gathers. Extending the
		# target radially here sends the ankle down or forward as it passes the hip.
		if clearance < shortest * shortest and unfolding > 0.0:
			goal -= forward * maxf(0.0, setback + offset.dot(forward)) * unfolding
		# Bend in the plane of travel even when the ankle passes behind the hip.
		# Projecting "forward" onto a nearly forward thigh sent the knees sideways.
		var knee_hint := (goal - hip).cross(lateral).normalized()
		feet.solve(foot, goal, world_to_rig * world_foot, 0., 0., Vector3.ZERO, 0., knee_hint)


func balance_over_grip(swimmer: Swim, phase: float) -> void:
	var weight := smoothstep(.23, .32, phase) * (1.0 - smoothstep(.70, .87, phase))
	if weight <= .001:
		return
	var rig := swimmer.rig
	var hips := swimmer.gait.hips
	# Yield at the hips before a straight arm pulls the palm away from the lip.
	var adjustment := Vector3.ZERO
	for i in swimmer.forward.arms.size():
		var arm := swimmer.forward.arms[i]
		var shoulder := rig.get_bone_global_pose(arm.upper).origin + adjustment
		var offset := rig.to_local(wrist_anchors[i]) - shoulder
		var distance := offset.length()
		var max_reach := arm.length_upper + arm.length_lower - .035
		var desired := clampf(distance, .162, max_reach)
		if distance > .0001:
			adjustment += offset * ((distance - desired) / distance)
	var parent := rig.get_bone_parent(hips)
	if parent >= 0:
		adjustment = rig.get_bone_global_pose(parent).basis.inverse() * adjustment
	rig.set_bone_pose_position(hips, rig.get_bone_pose_position(hips) + adjustment.limit_length(.125) * weight)


func brace(stroke: Stroke, arm: Stroke.Arm, target: Vector3, ahead: Vector3, normal: Vector3,
		side: float, weight: float, load_weight: float) -> void:
	if weight < .001:
		return
	var rig := stroke.rig
	var upper := rig.get_bone_global_pose(arm.upper)
	var hand := rig.get_bone_global_pose(arm.hand)
	var reach := hand.origin.lerp(target, weight) - upper.origin
	if reach.length_squared() < .00001:
		return
	var axis := reach.normalized()
	var distance := clampf(reach.length(), .12, arm.length_upper + arm.length_lower - .013)
	var along := (arm.length_upper ** 2 - arm.length_lower ** 2 + distance ** 2) / (2.0 * distance)
	var height := sqrt(maxf(0.0, arm.length_upper ** 2 - along ** 2))
	var pole := Vector3(side * lerpf(.8, .62, load_weight), -.19 - .19 * load_weight, -.73)
	var elbow := axis * along + pole.slide(axis).normalized() * height
	var forearm := (axis * distance - elbow).normalized()
	var hinge := elbow.normalized().cross(forearm).normalized()
	var fingers := forearm.lerp(ahead, weight).normalized()
	var thumb := hinge.rotated(forearm, arm.neutral_pronation)
	var palm_side := ahead.cross(normal).slide(fingers).normalized() * side
	var thumb_side := thumb.slide(fingers).normalized()
	var twist := thumb_side.signed_angle_to(palm_side, fingers)
	var wrist := (stroke.palm_frame(fingers, thumb_side.rotated(fingers, twist * weight))
			* arm.palm.inverse()).orthonormalized()
	stroke.orient(arm.upper, stroke.palm_frame(elbow, hinge) * arm.upper_frame.inverse())
	stroke.orient(arm.lower, stroke.palm_frame(forearm, thumb) * arm.lower_frame.inverse())
	stroke.orient(arm.hand, hand.basis.orthonormalized().slerp(wrist, weight))
