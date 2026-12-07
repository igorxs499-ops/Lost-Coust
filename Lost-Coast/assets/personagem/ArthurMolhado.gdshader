shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D base_color : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D finish_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D body_map : filter_linear, repeat_disable;
uniform float dry_specular = 0.5;
uniform vec4 torso_head;
uniform vec3 left_arm;
uniform vec3 right_arm;
uniform vec3 left_leg;
uniform vec3 right_leg;
uniform vec4 air_exposure;
varying float runoff_height;

void vertex() {
	runoff_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - MODEL_MATRIX[3].y;
}

// RGB: coordenadas de repouso da malha importada. Alfa: regata (<0,5)
// e cabelo (>0,5), com bordas graduais. As ilhas UV têm margem preenchida.
vec3 bind_position(vec4 data) {
	return data.rgb * vec3(0.70, 1.82, 0.34) - vec3(0.35, 0.0, 0.18);
}

float trunk_water(float y) {
	return mix(torso_head.x, torso_head.y, smoothstep(1.08, 1.31, y));
}

float side_weight(vec3 bind) {
	return smoothstep(-0.058, 0.038, bind.x);
}

float region_water(vec3 bind) {
	float side = side_weight(bind);
	vec3 legs = mix(right_leg, left_leg, side);
	float leg_water = mix(legs.z, legs.y, smoothstep(0.13, 0.25, bind.y));
	leg_water = mix(leg_water, legs.x, smoothstep(0.41, 0.56, bind.y));
	float trunk = mix(leg_water, trunk_water(bind.y), smoothstep(0.81, 1.00, bind.y));
	trunk = mix(trunk, torso_head.z, smoothstep(1.47, 1.60, bind.y));

	vec3 arms = mix(right_arm, left_arm, side);
	float arm_water = mix(arms.z, arms.y, smoothstep(0.92, 1.04, bind.y));
	arm_water = mix(arm_water, arms.x, smoothstep(1.13, 1.27, bind.y));
	float arm_edge = mix(0.18, 0.09, smoothstep(1.28, 1.53, bind.y));
	float arm = smoothstep(arm_edge, arm_edge + 0.067, abs(bind.x + 0.012));
	arm *= smoothstep(0.78, 0.84, bind.y) * (1.0 - smoothstep(1.49, 1.58, bind.y));
	return mix(trunk, arm_water, arm);
}

vec3 runoff(vec3 bind, float footprint) {
	// Trilhas curtas com intervalo irregular, fixas no corpo mesmo nas costuras UV.
	float around = atan(bind.x + 0.012, bind.z);
	float lane = around * 15.0 + sin(bind.y * 8.0) * 0.17;
	float seed = fract(floor(lane) * 0.618034 + 0.17);
	float bead = fract(runoff_height * 9.0 + TIME * mix(0.52, 0.89, seed) + seed);
	float head = smoothstep(0.78, 0.90, bead) * (1.0 - smoothstep(0.93, 1.0, bead));
	float tail = smoothstep(0.59, 0.90, bead) * (1.0 - smoothstep(0.89, 0.96, bead));
	float thickness = mix(0.021, 0.071, head);
	float across = fract(lane) - 0.5;
	float edge = min(footprint * 34.0, 0.15);
	float film = (1.0 - smoothstep(thickness, thickness + 0.045 + edge, abs(across)))
		* (head * 0.82 + tail * 0.18) * step(0.53, seed);
	vec2 slope = clamp(vec2(across / thickness, (bead - 0.91) * 14.0), vec2(-1.0), vec2(1.0));
	return vec3(film, slope);
}

void fragment() {
	vec3 color = texture(base_color, UV).rgb;
	vec3 finish = texture(finish_map, UV).rgb;
	vec4 data = texture(body_map, UV);
	vec3 bind = bind_position(data);
	float shirt = 1.0 - smoothstep(0.10, 0.44, data.a);
	float hair = smoothstep(0.56, 0.93, data.a) * smoothstep(1.52, 1.58, bind.y);
	float wet = region_water(bind);
	wet = mix(wet, torso_head.w, hair);
	float jeans = (1.0 - smoothstep(0.89, 1.06, bind.y)) * smoothstep(0.09, 0.23, bind.y);
	jeans *= 1.0 - smoothstep(0.195, 0.23, abs(bind.x + 0.012));
	float beard = smoothstep(0.034, 0.070, bind.z) * smoothstep(1.52, 1.56, bind.y)
		* (1.0 - smoothstep(1.624, 1.647, bind.y))
		* (1.0 - smoothstep(0.055, 0.092, abs(bind.x + 0.012)))
		* (1.0 - smoothstep(0.15, 0.31, color.r));
	float fibers = max(hair, beard);
	float film = smoothstep(0.07, 0.97, wet);
	float fabric = clamp(shirt + jeans, 0.0, 1.0);

	// A água reduz o espalhamento difuso. A regata mantém a cor e a opacidade
	// originais; a modulação curta de contraste reforça o tecido aderente.
	float stick = smoothstep(0.36, 0.93, wet) * shirt;
	float contact_fold = smoothstep(0.025, 0.106, abs(bind.z + 0.013));
	float darken = film * (0.025 + 0.14 * shirt + 0.28 * jeans + 0.20 * fibers);
	color *= 1.0 - clamp(darken + stick * contact_fold * 0.045, 0.0, 0.42);
	float locks = 0.0;
	if (fibers > 0.01) {
		float channel = sin(atan(bind.x + 0.011, bind.z + 0.035) * 26.0 + bind.y * 15.0);
		locks = smoothstep(0.05, 0.86, channel);
	}
	color *= 1.0 - fibers * film * locks * 0.11;

	float coverage = max(fabric, fibers);
	float skin = smoothstep(0.80, 0.96, bind.y) * (1.0 - coverage);
	// Protege olhos e regiões muito escuras, incluindo lábios e sobrancelhas.
	skin *= smoothstep(0.13, 0.33, color.r);
	skin *= 1.0 - smoothstep(0.0, 0.012, 0.014 - abs(bind.y - 1.678))
		* smoothstep(0.04, 0.076, bind.z);
	float arm = smoothstep(0.16, 0.25, abs(bind.x + 0.012));
	float in_air = mix(air_exposure.x, mix(air_exposure.w, air_exposure.z, side_weight(bind)), arm);
	in_air = mix(in_air, air_exposure.y, smoothstep(1.48, 1.58, bind.y));
	float drops = 0.0;
	float footprint = length(fwidth(bind));
	if (skin * film > 0.20 && in_air > 0.13 && footprint < 0.022) {
		vec3 trickle = runoff(bind, footprint);
		drops = trickle.x * film * film * skin * smoothstep(0.13, 0.75, in_air)
			* (1.0 - smoothstep(0.008, 0.022, footprint));
		vec3 gravity = mat3(VIEW_MATRIX) * vec3(0.0, -1.0, 0.0);
		vec3 across = cross(gravity, NORMAL);
		vec3 downhill = cross(NORMAL, across);
		NORMAL = normalize(NORMAL + drops * (across * trickle.y * 0.32 + downhill * trickle.z * 0.17));
	}
	float rough = finish.g;
	rough = mix(rough, max(0.47, rough * 0.90), skin * film);
	rough = mix(rough, max(0.49, rough * 0.92), fabric * film);
	rough = mix(rough, max(0.40, rough * (0.84 + locks * 0.14)), fibers * film);
	ALBEDO = color * (1.0 - drops * 0.062);
	ROUGHNESS = mix(rough, min(rough, 0.28), drops * 0.53);
	METALLIC = finish.b * (1.0 - film * max(coverage, skin));
	SPECULAR = mix(dry_specular, 0.30, max(skin, fibers * 0.55) * film) + drops * 0.105;
}
