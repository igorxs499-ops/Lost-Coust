extends RefCounted
## Active ragdoll parcial. A cápsula continua com a autoridade do movimento.
## Cinco massas articulam a pose aérea, em espaço global, sob gravidade,
## arrasto, controle muscular e contato com a geometria estática.

const Fall := preload("res://scripts/QuedaArthur.gd")
const Gait := preload("res://scripts/MarchaArthur.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")
const Hands := preload("res://scripts/ApoioDasMaosArthur.gd")
const PITCH := Vector3.RIGHT

class BodyMass:
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var ready := false
	var sphere := SphereShape3D.new()

	func _init(radius: float) -> void:
		sphere.radius = radius

var gait: Gait
var rig: Skeleton3D
var feet: Feet
var hands: Hands
var shoulders := PackedInt32Array()
var neck: int
var masses: Array[BodyMass] = []
var sweep := PhysicsShapeQueryParameters3D.new()
var projected := PhysicsRayQueryParameters3D.new()
var physics_weight := 0.0
var tilt := Vector2.ZERO
var previous_velocity := Vector3.ZERO


func _init(controller: Gait, foot_solver: Feet, hand_solver: Hands, actor: CharacterBody3D) -> void:
	gait = controller
	rig = gait.skeleton
	feet = foot_solver
	hands = hand_solver
	neck = rig.get_bone_parent(gait.head)
	for side in [".L", ".R"]:
		shoulders.append(rig.find_bone("Clavicle" + side))
	for radius: float in [.055, .055, .075, .075, .088]:
		masses.append(BodyMass.new(radius))
	sweep.collision_mask = actor.collision_mask
	sweep.exclude = [actor.get_rid()]
	projected.collision_mask = sweep.collision_mask
	projected.exclude = sweep.exclude


func reset() -> void:
	if physics_weight > 0.0:
		for body in masses:
			body.ready = false
	physics_weight = 0.0
	tilt = Vector2.ZERO


func pose(delta: float, fall: Fall, actor: CharacterBody3D, gravity: float, stance: float) -> void:
	var weight := fall.motion_weight() * lerpf(1.0, .72, stance)
	if weight <= .001:
		reset()
		return
	var space := actor.get_world_3d().direct_space_state
	var world := rig.global_transform
	var local := world.basis.inverse()
	var motion := local * fall.travel
	var side := clampf(motion.x * .32, -.9, .9)
	var surge := clampf(motion.z * .32, -.6, 1.0)
	var moderate := smoothstep(.30, 1.75, fall.height)
	var loss := smoothstep(1.50, 4.7, fall.height) * smoothstep(4.0, 9.0, fall.speed)
	var active_weight := loss * smoothstep(2.5, 5.3, fall.height)
	var flight := fall.travel + Vector3.DOWN * fall.speed
	var acceleration := (flight - previous_velocity) / delta if physics_weight > 0.0 else Vector3.ZERO
	previous_velocity = flight
	var shock := local * fall.hit_normal * fall.hit_weight
	var response := local * acceleration.limit_length(33.0)
	var goal := Vector2(-response.z * .019 + shock.z * .37, response.x * .015 - shock.x * .39)
	tilt = tilt.lerp(goal.limit_length(.56), 1.0 - exp(-7.0 * delta)) * exp(-1.4 * delta)
	physics_weight = move_toward(physics_weight, active_weight, delta * 2.45)
	var asymmetry := sin(fall.age * 5.7 + surge * .72)
	var pitch := (.10 * surge + .075 * moderate + loss * (.15 + .14 * asymmetry) + tilt.x) * weight
	var roll := (-.16 * side + .16 * loss * asymmetry + tilt.y) * weight
	gait.rotate_spine(gait.hips, pitch * .45, .06 * side * weight, roll * .46)
	gait.rotate_spine(gait.spine, pitch * .59, -.08 * side * weight, roll * .49)
	gait.rotate_spine(gait.chest, pitch * .36, .07 * asymmetry * loss * weight, roll * .41)
	gait.rotate_spine(gait.head, -pitch * .62 - .09 * loss * weight, side * .11 * weight, -roll * .61)

	for index in 2:
		var arm := hands.arms[index]
		var foot := feet.feet[index]
		var offset := arm.side
		var lag := offset * asymmetry * loss
		var shoulder := shoulders[index]
		var quiet := rig.get_bone_pose_rotation(shoulder).slerp(gait.repose.rotations[shoulder], weight * .58)
		rig.set_bone_pose_rotation(shoulder, quiet)
		rotate(shoulder, Vector3.BACK, offset * (.035 + .13 * moderate) * weight)
		var upper := Vector3(offset * (.32 + .42 * moderate - .12 * loss + lag * .10),
				-.88 + .45 * moderate + .27 * lag, .15 + .26 * moderate + .23 * loss - .16 * lag)
		var forearm_bend := Vector3(offset * .10, .48, .87)
		aim_chain(arm.upper, arm.forearm, arm.hand, upper, forearm_bend,
				.24 + .51 * moderate + .16 * lag, weight)
		var thigh := Vector3(offset * (.105 + .075 * loss), -.94, .12 + .28 * lag)
		aim_chain(foot.thigh, foot.shin, foot.ankle, thigh, Vector3.FORWARD,
				.17 + .37 * loss - lag * .16, weight * .78)
		rotate(foot.ankle, PITCH, (.052 + .12 * loss) * weight)
		if physics_weight > .001:
			var drive := physics_weight * weight
			solve_limb(space, world, arm.upper, arm.forearm, arm.hand, masses[index],
					flight, delta, gravity, drive, true)
			solve_limb(space, world, foot.thigh, foot.shin, foot.ankle, masses[2 + index],
					flight, delta, gravity, drive, false)
	if physics_weight > .001 and neck != gait.chest:
		var pivot := rig.get_bone_global_pose(neck).origin
		var head := rig.get_bone_global_pose(gait.head).origin
		var simulated := advance_mass(space, masses[4], world * head, world * pivot,
				flight, delta, gravity, physics_weight, .11)
		var normal := (head - pivot).normalized()
		var direction := (world.affine_inverse() * simulated - pivot).normalized()
		var angle := normal.angle_to(direction)
		if angle > .001:
			aim(neck, gait.head, normal.slerp(direction, minf(1.0, .29 / angle) * physics_weight * weight))


func ground_follow(delta: float, actor: CharacterBody3D, gravity: float, weight: float) -> void:
	if weight <= .001:
		return
	var space := actor.get_world_3d().direct_space_state
	var world := rig.global_transform
	for index in 2:
		var arm := hands.arms[index]
		var foot := feet.feet[index]
		solve_limb(space, world, arm.upper, arm.forearm, arm.hand, masses[index],
				actor.velocity, delta, gravity, weight, true)
		solve_limb(space, world, foot.thigh, foot.shin, foot.ankle, masses[2 + index],
				actor.velocity, delta, gravity, weight, false)


func rotate(bone: int, axis: Vector3, angle: float) -> void:
	if bone < 0:
		return
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis.orthonormalized()
	var turn := Quaternion(parent.inverse() * axis, angle)
	rig.set_bone_pose_rotation(bone, (turn * rig.get_bone_pose_rotation(bone)).normalized())


func aim_chain(root: int, joint: int, tip: int, direction: Vector3, bend: Vector3,
		angle: float, weight: float) -> void:
	var base := rig.get_bone_global_pose(root).origin
	var upper := (rig.get_bone_global_pose(joint).origin - base).normalized()
	aim(root, joint, upper.slerp(direction.normalized(), weight))
	var middle := rig.get_bone_global_pose(joint).origin
	upper = (middle - base).normalized()
	var hinge := bend.slide(upper).normalized()
	var lower := (rig.get_bone_global_pose(tip).origin - middle).normalized()
	var goal := upper * cos(angle) + hinge * sin(angle)
	aim(joint, tip, lower.slerp(goal, weight))


func aim(bone: int, child: int, direction: Vector3) -> void:
	var current := rig.get_bone_global_pose(child).origin - rig.get_bone_global_pose(bone).origin
	var axis := current.cross(direction)
	if axis.length_squared() > .0000001:
		rotate(bone, axis.normalized(), current.angle_to(direction))


func solve_limb(space: PhysicsDirectSpaceState3D, world: Transform3D, root: int, joint: int,
		tip: int, body: BodyMass, flight: Vector3, delta: float, gravity: float, weight: float,
		is_arm: bool) -> void:
	var base := rig.get_bone_global_pose(root).origin
	var middle := rig.get_bone_global_pose(joint).origin
	var end := rig.get_bone_global_pose(tip).origin
	var first := base.distance_to(middle)
	var second := middle.distance_to(end)
	var simulated := advance_mass(space, body, world * end, world * base, flight, delta, gravity,
			weight, .33 if is_arm else .25)
	var inverse := world.affine_inverse()
	var target := end.lerp(inverse * simulated, weight)
	var reach := target - base
	var axis := reach.normalized()
	if axis.is_zero_approx():
		return
	# A flexão segue o plano já produzido pela pose anatômica. As distâncias
	# impõem limites sem esticar ossos nem deixar joelhos e cotovelos inverterem.
	var bend := (middle - base).slide(axis)
	if bend.length_squared() < .00003:
		return
	var minimum := sqrt(first * first + second * second + 2.0 * first * second * cos(2.12 if is_arm else 1.84))
	var length := clampf(reach.length(), minimum, first + second - .008)
	var along := (first * first - second * second + length * length) / (2.0 * length)
	var mid_target := base + axis * along + bend.normalized() * sqrt(maxf(0.0, first * first - along * along))
	# Preserve também o trajeto do segmento de antebraço/canela em quinas.
	projected.from = world * mid_target
	projected.to = world * (base + axis * length)
	var hit := space.intersect_ray(projected)
	if not hit.is_empty():
		var safe_point: Vector3 = hit.position + hit.normal * body.sphere.radius
		var safe_end := inverse * safe_point
		var short := safe_end - base
		if short.length() < minimum or short.normalized().dot(axis) < .65:
			return
		axis = short.normalized()
		length = clampf(short.length(), minimum, first + second - .008)
		along = (first * first - second * second + length * length) / (2.0 * length)
		mid_target = base + axis * along + bend.slide(axis).normalized() * sqrt(maxf(0.0, first * first - along * along))
	aim(root, joint, mid_target - base)
	aim(joint, tip, base + axis * length - rig.get_bone_global_pose(joint).origin)


func advance_mass(space: PhysicsDirectSpaceState3D, body: BodyMass, target: Vector3,
		anchor: Vector3, flight: Vector3, delta: float, gravity: float, weight: float,
		max_deviation: float) -> Vector3:
	if not body.ready:
		body.position = target
		body.velocity = flight
		body.ready = true
	var spring := lerpf(102.0, 46.0, weight)
	var relative := body.velocity - flight
	body.velocity += ((target - body.position) * spring - relative * 9.5 + Vector3.DOWN * gravity) * delta
	var free := body.position + body.velocity * delta
	var candidate := target + (free - target).limit_length(max_deviation)
	sweep.shape = body.sphere
	sweep.transform = Transform3D(Basis.IDENTITY, body.position)
	sweep.motion = candidate - body.position
	var collision := space.cast_motion(sweep)
	var fraction := collision[0] if collision.size() >= 2 else 1.0
	if fraction < 1.0:
		candidate = body.position.lerp(candidate, fraction)
		body.velocity *= .34
	else:
		# cast_motion ignores existing overlap. The anchor ray handles the
		# first severe tick close to a wall and the change of pose around it.
		projected.from = anchor
		projected.to = candidate
		var hit := space.intersect_ray(projected)
		if not hit.is_empty():
			candidate = hit.position + hit.normal * body.sphere.radius
			body.velocity = body.velocity.slide(hit.normal) * .55
	body.position = candidate
	return candidate
