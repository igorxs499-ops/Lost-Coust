shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D base_color : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D wet_color : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D finish_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D body_map : filter_linear, repeat_disable;
uniform float dry_specular = 0.5;
uniform vec4 torso_head;
uniform vec3 left_arm;
uniform vec3 right_arm;
uniform vec3 left_leg;
uniform vec3 right_leg;
uniform vec4 air_exposure;
uniform bool water_present = false;
uniform vec2 water_center;
uniform float water_spacing;
uniform vec3 water_back;
uniform vec3 water_middle;
uniform vec3 water_front;
varying vec3 posed_world;
varying float runoff_height;

void vertex() {
	posed_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	runoff_height = posed_world.y - MODEL_MATRIX[3].y;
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

float row_height(vec3 row, float x) {
	return x < 1.0 ? mix(row.x, row.y, x) : mix(row.y, row.z, x - 1.0);
}

float wave_contact() {
	if (!water_present) {
		return 0.0;
	}
	vec2 at = clamp((posed_world.xz - water_center) / water_spacing + vec2(1.0), vec2(0.0), vec2(2.0));
	float middle = row_height(water_middle, at.x);
	float surface = at.y < 1.0
		? mix(row_height(water_back, at.x), middle, at.y)
		: mix(middle, row_height(water_front, at.x), at.y - 1.0);
	// A marca aparece no ponto atingido, com uma borda capilar de poucos centímetros.
	return 1.0 - smoothstep(-0.006, 0.025, posed_world.y - surface);
}

vec3 runoff(vec3 bind, float footprint) {
	// Trilhas curtas com intervalo irregular, fixas no corpo mesmo nas costuras UV.
	float arm = smoothstep(0.16, 0.25, abs(bind.x + 0.012));
	float arm_center = mix(-0.276, 0.254, side_weight(bind));
	float around = atan(bind.x + 0.012 - arm_center * arm, bind.z + 0.018 * arm);
	float lane = around * 22.0 + sin(bind.y * 9.0) * 0.19;
	float seed = fract(floor(lane) * 0.618034 + 0.17);
	float bead = fract(runoff_height * 9.0 + TIME * mix(0.52, 0.89, seed) + seed);
	float head = smoothstep(0.78, 0.90, bead) * (1.0 - smoothstep(0.93, 1.0, bead));
	float tail = smoothstep(0.59, 0.90, bead) * (1.0 - smoothstep(0.89, 0.96, bead));
	float thickness = mix(0.026, 0.086, head);
	float across = fract(lane) - 0.5;
	float edge = min(footprint * 34.0, 0.15);
	float film = (1.0 - smoothstep(thickness, thickness + 0.045 + edge, abs(across)))
		* (head * 0.83 + tail * 0.24) * step(0.44, seed);
	vec2 slope = clamp(vec2(across / thickness, (bead - 0.91) * 14.0), vec2(-1.0), vec2(1.0));
	// Gotas menores ficam presas à superfície entre os filetes que escorrem.
	float bead_cell = bind.y * 27.0 + seed * 3.7;
	float bead_pick = fract(floor(bead_cell) * 0.754878 + seed);
	vec2 pinned_shape = vec2((across - (seed - 0.5) * 0.18) * 9.0, (fract(bead_cell) - 0.5) * 3.2);
	float pinned = (1.0 - smoothstep(0.22, 0.69, length(pinned_shape))) * step(0.69, bead_pick) * 0.65;
	float pinned_weight = pinned / max(0.001, pinned + film);
	return vec3(max(film, pinned), mix(slope, pinned_shape, pinned_weight));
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
	float beard = smoothstep(0.030, 0.075, bind.z) * smoothstep(1.512, 1.553, bind.y)
		* (1.0 - smoothstep(1.628, 1.663, bind.y))
		* (1.0 - smoothstep(0.082, 0.107, abs(bind.x + 0.012)))
		* (1.0 - smoothstep(0.21, 0.37, color.r));
	float fibers = max(hair, beard);
	float direct_wet = wave_contact();
	float film = max(wet * (2.0 - wet), direct_wet);
	float fabric = clamp(shirt + jeans, 0.0, 1.0);
	// O atlas usa a mesma UV do Arthur e recompõe algodão, jeans, pele e fios.
	color = mix(color, texture(wet_color, UV).rgb, film);

	float coverage = max(fabric, fibers);
	float skin = smoothstep(0.80, 0.96, bind.y) * (1.0 - coverage);
	// Protege olhos e regiões muito escuras, incluindo lábios e sobrancelhas.
	skin *= smoothstep(0.13, 0.33, color.r);
	skin *= 1.0 - smoothstep(0.0, 0.012, 0.014 - abs(bind.y - 1.678))
		* smoothstep(0.04, 0.076, bind.z);
	float arm = smoothstep(0.16, 0.25, abs(bind.x + 0.012));
	float in_air = mix(air_exposure.x, mix(air_exposure.w, air_exposure.z, side_weight(bind)), arm);
	in_air = mix(in_air, air_exposure.y, smoothstep(1.48, 1.58, bind.y));
	in_air *= 1.0 - direct_wet;
	float drops = 0.0;
	float footprint = length(fwidth(bind));
	if (skin * film > 0.16 && in_air > 0.13 && footprint < 0.028) {
		vec3 trickle = runoff(bind, footprint);
		drops = trickle.x * film * film * skin * smoothstep(0.13, 0.75, in_air)
			* (1.0 - smoothstep(0.010, 0.028, footprint));
		vec3 gravity = mat3(VIEW_MATRIX) * vec3(0.0, -1.0, 0.0);
		vec3 across = cross(gravity, NORMAL);
		vec3 downhill = cross(NORMAL, across);
		NORMAL = normalize(NORMAL + drops * (across * trickle.y * 0.43 + downhill * trickle.z * 0.22));
	}
	float rough = finish.g;
	rough = mix(rough, max(0.42, rough * 0.86), skin * film);
	rough = mix(rough, max(0.49, rough * 0.92), fabric * film);
	rough = mix(rough, max(0.31, rough * 0.76), fibers * film);
	ALBEDO = color * (1.0 - drops * 0.083);
	ROUGHNESS = mix(rough, min(rough, 0.28), drops * 0.68);
	METALLIC = finish.b * (1.0 - film * max(coverage, skin));
	SPECULAR = mix(dry_specular, 0.40, max(skin, fibers * 0.55) * film) + drops * 0.20;
}
