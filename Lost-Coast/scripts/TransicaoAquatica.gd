extends RefCounted

const Ocean := preload("res://scripts/Ocean.gd")
const Beach := preload("res://scripts/Beach.gd")
const Feet := preload("res://scripts/ApoioDosPes.gd")

const ENTER_DEPTH := 1.24
const EXIT_DEPTH := 1.03
const ENTER_CONFIRMATION := .19
const EXIT_CONFIRMATION := .24

var mean_level := Ocean.LEVEL
var surface_level := Ocean.LEVEL
var surface_speed := 0.
var wave_tilt := Vector2.ZERO
var entry_time := 0.
var exit_time := 0.
var feet_contact := false
var has_sample := false
var query := PhysicsRayQueryParameters3D.new()


func reset() -> void:
	has_sample = false
	entry_time = 0.
	exit_time = 0.
	feet_contact = false
	surface_speed = 0.
	wave_tilt = Vector2.ZERO


func measure(delta: float, ocean: Ocean, point: Vector2, center: float, yaw: float) -> void:
	var forward := Vector2(sin(yaw), cos(yaw))
	var right := Vector2(forward.y, -forward.x)
	var ahead := ocean.surface(point + forward * .56)
	var behind := ocean.surface(point - forward * .56)
	var starboard := ocean.surface(point + right * .34)
	var port := ocean.surface(point - right * .34)
	var surrounding := (ahead + behind + starboard + port) * .25
	var elevation := center * .46 + surrounding * .54
	# The surface under the whole body drives flotation. Depth decisions
	# use a separate, slower estimate biased toward the mean sea level.
	var stable := lerpf(Ocean.LEVEL, elevation, .26)
	if not has_sample:
		mean_level = stable
		surface_level = elevation
		has_sample = true

	mean_level = lerpf(mean_level, stable, 1. - exp(-delta * 3.8))
	var previous := surface_level
	surface_level = lerpf(surface_level, elevation, 1. - exp(-delta * 11.))
	var rate := clampf((surface_level - previous) / delta, -1.45, 1.45)
	surface_speed = lerpf(surface_speed, rate, 1. - exp(-delta * 7.5))
	var slope := Vector2((ahead - behind) / 1.12, (starboard - port) / .68).limit_length(.34)
	wave_tilt = wave_tilt.lerp(slope, 1. - exp(-delta * 7.))


func planted_boot(actor: CharacterBody3D, feet: Feet, beach: Beach) -> bool:
	if not actor.is_on_floor():
		return false
	var rig := feet.skeleton
	var world := rig.global_transform
	for foot in feet.feet:
		var ankle := world * rig.get_bone_global_pose(foot.ankle)
		var toe := world * rig.get_bone_global_pose(foot.toe)
		var heel_point := ankle * foot.heel_local
		var tip_point := toe * foot.tip_local
		var gap := minf(heel_point.y - feet.contact_height(foot, beach, heel_point),
				tip_point.y - feet.contact_height(foot, beach, tip_point))
		if gap < .13 and gap > -.18:
			return true
	return false


func reachable_bottom(actor: CharacterBody3D, yaw: float) -> bool:
	var forward := Vector3(sin(yaw), 0., cos(yaw))
	var across := Vector3(forward.z, 0., -forward.x)
	query.collision_mask = Beach.COLLISION_LAYER
	query.exclude = [actor.get_rid()]
	var space := actor.get_world_3d().direct_space_state
	for side: float in [-1., 1.]:
		var boot := actor.global_position + forward * .12 + across * side * .135
		query.from = boot + Vector3.UP * .16
		query.to = boot - Vector3.UP * .32
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and (hit.normal as Vector3).y >= .70:
			return true
	return false


func confirm_entry(delta: float, bed_depth: float, depth: float, immersion: float, supported: bool) -> bool:
	feet_contact = supported
	exit_time = 0.
	var threshold := ENTER_DEPTH + (.045 if supported else -.045)
	var ready := bed_depth >= 1.16 and depth >= threshold and immersion > .98
	entry_time = entry_time + delta if ready else 0.
	return entry_time >= ENTER_CONFIRMATION


func confirm_exit(delta: float, bed_depth: float, depth: float, reachable: bool) -> bool:
	feet_contact = reachable
	entry_time = 0.
	var ready := bed_depth <= 1.02 and depth <= EXIT_DEPTH and reachable
	exit_time = exit_time + delta if ready else 0.
	return exit_time >= EXIT_CONFIRMATION
