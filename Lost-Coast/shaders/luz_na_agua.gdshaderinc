vec2 caustic_projection(vec3 point, vec3 light) {
	// Light bends toward the normal when it enters water (air to water, IOR 1.333).
	vec3 ray = refract(-light, vec3(0.0, 1.0, 0.0), .7502);
	return point.xz + ray.xz * ((point.y - 1.72) / max(.6, -ray.y));
}

float focused_light(vec2 p, float clock, float footprint) {
	// Overlapping wave fronts focus the light into moving, branching filaments.
	vec2 warp = sin(vec2(p.y * 1.77 - clock * .82, p.x * 1.38 + clock * .76));
	vec2 q = p + .29 * warp;
	float a = sin(dot(q, vec2(4.87, 1.86)) + clock * 1.08);
	float b = sin(dot(q, vec2(-2.38, 5.19)) - clock * .87);
	float c = sin(dot(q, vec2(3.14, -3.63)) + clock * .66);
	vec2 folds = abs(vec2(a + .63 * b, b + .54 * c + .18 * a));
	float width = .075 + footprint * 1.35;
	vec2 rays = 1.0 - smoothstep(vec2(width * .18), vec2(width + .12), folds);
	return (max(rays.x, rays.y) * .55 + rays.x * rays.y * .45)
		* (1.0 - smoothstep(.08, .34, footprint));
}

float smith_mask(float cosine, float roughness_squared) {
	return 2.0 * cosine / max(.001, cosine + sqrt(roughness_squared
		+ (1.0 - roughness_squared) * cosine * cosine));
}

float water_glint(vec3 normal, vec3 view, vec3 light, float roughness, float f0) {
	float lit = max(0.0, dot(normal, light));
	float seen = max(.025, dot(normal, view));
	vec3 halfway = normalize(view + light);
	float alignment = max(0.0, dot(normal, halfway));
	float a2 = roughness * roughness;
	float term = 1.0 + (a2 - 1.0) * alignment * alignment;
	float distribution = a2 / (3.141593 * term * term);
	float fresnel = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(view, halfway), 0.0, 1.0), 5.0);
	return distribution * smith_mask(lit, a2) * smith_mask(seen, a2) * fresnel / (4.0 * seen);
}
