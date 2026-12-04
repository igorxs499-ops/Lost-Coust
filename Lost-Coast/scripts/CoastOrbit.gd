extends RefCounted

const OBLIQUITY := 23.44 * PI / 180.0
const ECCENTRICITY := .0167
const PERIHELION := 283.0 * PI / 180.0
const EAST := Vector3(-.993, 0.0, -.118)
const NORTH := Vector3(.118, 0.0, -.993)
const SEASONS := ["Outono", "Inverno", "Primavera", "Verão"]


static func solar_longitude(progress: float) -> float:
	var mean_anomaly := wrapf(progress * TAU - PERIHELION, -PI, PI)
	var anomaly := mean_anomaly
	# Two Newton iterations suffice for Earth's small eccentricity.
	for iteration in 2:
		anomaly -= (anomaly - ECCENTRICITY * sin(anomaly) - mean_anomaly) / (1.0 - ECCENTRICITY * cos(anomaly))
	var true_anomaly := atan2(sqrt(1.0 - ECCENTRICITY * ECCENTRICITY) * sin(anomaly), cos(anomaly) - ECCENTRICITY)
	return fposmod(true_anomaly + PERIHELION, TAU)


static func orbital_progress(longitude: float) -> float:
	var true_anomaly := longitude - PERIHELION
	var anomaly := atan2(sqrt(1.0 - ECCENTRICITY * ECCENTRICITY) * sin(true_anomaly), ECCENTRICITY + cos(true_anomaly))
	return fposmod(anomaly - ECCENTRICITY * sin(anomaly) + PERIHELION, TAU) / TAU


static func declination(longitude: float) -> float:
	return asin(sin(OBLIQUITY) * sin(longitude))


static func direction(solar_hour: float, latitude: float, decl: float) -> Vector3:
	var hour_angle := (solar_hour - 12.0) * TAU / 24.0
	var east := -cos(decl) * sin(hour_angle)
	var north := cos(latitude) * sin(decl) - sin(latitude) * cos(decl) * cos(hour_angle)
	var up := sin(latitude) * sin(decl) + cos(latitude) * cos(decl) * cos(hour_angle)
	return (EAST * east + NORTH * north + Vector3.UP * up).normalized()


static func daylight_hours(latitude: float, decl: float) -> float:
	return acos(clampf(-tan(latitude) * tan(decl), -1.0, 1.0)) * 24.0 / PI


static func season(longitude: float) -> int:
	return mini(3, floori(longitude / (PI * .5)))
