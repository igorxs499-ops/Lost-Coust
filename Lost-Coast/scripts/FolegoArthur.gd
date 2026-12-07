extends RefCounted

const MAX_POINTS := 100.0
const REST_AIR_PER_SECOND := MAX_POINTS / 60.0
const SWIM_AIR_PER_SECOND := MAX_POINTS / 40.0
const RECOVERY_PER_SECOND := MAX_POINTS / 8.0
const DROWNING_DAMAGE := 5.0
const RESCUE_DELAY := 1.1
const RESCUE_TIMEOUT := 12.0
const WATER_MARGIN := .009

var oxygen := MAX_POINTS
var stamina := MAX_POINTS
var health := MAX_POINTS
var breathing := true
var gasp := 0.0
var distress := 0.0
var unconscious_time := 0.0
var airway_transition := 0.0
var dry_time := 0.0


func update_airway(delta: float, mouth_clearance: float, nose_clearance: float) -> void:
	# Either airway can take in air. Resist a few frames of spray at the waterline.
	var clearance := maxf(mouth_clearance, nose_clearance)
	var changes := clearance < -WATER_MARGIN if breathing else clearance > WATER_MARGIN
	airway_transition = airway_transition + delta if changes else 0.0
	if airway_transition >= (.12 if breathing else .10):
		breathing = not breathing
		airway_transition = 0.0


func update(delta: float, swimming: bool, effort: float, current_load := 0.0) -> void:
	if health <= 0.0:
		unconscious_time += delta
		distress = move_toward(distress, 0.0, delta * .72)
		return

	var demand := clampf(effort, 0.0, 1.0) if swimming else 0.0
	if breathing:
		oxygen = minf(MAX_POINTS, oxygen + RECOVERY_PER_SECOND * delta)
	else:
		var demand_rate := lerpf(REST_AIR_PER_SECOND, SWIM_AIR_PER_SECOND, demand)
		var without_air := maxf(0.0, delta - oxygen / demand_rate)
		oxygen = maxf(0.0, oxygen - demand_rate * delta)
		health = maxf(0.0, health - DROWNING_DAMAGE * without_air)

	if swimming and not breathing:
		stamina -= (.22 + 1.95 * demand) * delta
	elif swimming:
		stamina += lerpf(5.0, -1.85, demand) * delta
	else:
		stamina += 9.0 * delta
	if swimming:
		stamina -= 2.35 * current_load * delta
	stamina = clampf(stamina, 0.0, MAX_POINTS)

	var urgency := (1.0 - smoothstep(0.0, 14.0, oxygen)) if swimming and not breathing else 0.0
	distress = move_toward(distress, urgency, delta * (1.2 if urgency > distress else 2.1))
	var recovered_air := (1.0 - smoothstep(28.0, 83.0, oxygen)) if breathing else 0.0
	var fatigue := 1.0 - smoothstep(24.0, 68.0, stamina)
	var breath_load := maxf(recovered_air, fatigue * .8) if breathing else 0.0
	gasp = move_toward(gasp, breath_load, delta * (3.0 if breath_load > gasp else .85))
	dry_time = dry_time + delta if not swimming and breathing else 0.0
	if dry_time > 8.0:
		health = minf(MAX_POINTS, health + 2.0 * delta)


func apply_impact_damage(points: float) -> void:
	health = maxf(0.0, health - points)
	dry_time = 0.0


func power() -> float:
	if health <= 0.0:
		return 0.0
	var strength := lerpf(.42, 1.0, smoothstep(0.0, 68.0, stamina))
	return strength * lerpf(1.0, .76, distress)


func reset() -> void:
	oxygen = MAX_POINTS
	stamina = MAX_POINTS
	health = MAX_POINTS
	breathing = true
	gasp = 0.0
	distress = 0.0
	unconscious_time = 0.0
	airway_transition = 0.0
	dry_time = 0.0
