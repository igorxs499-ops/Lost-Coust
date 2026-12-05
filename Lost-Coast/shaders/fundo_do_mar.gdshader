shader_type spatial;
render_mode cull_back;

#include "res://shaders/atmosphere.gdshaderinc"
#include "res://shaders/luz_na_agua.gdshaderinc"

varying vec3 seabed_position;

void vertex() {
	seabed_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 p = seabed_position;
	float depth = max(0.0, 1.72 - p.y);
	vec3 normal = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	float rock = smoothstep(.08, .43, 1.0 - normal.y);
	float bands = sin(p.x * .36 + p.z * .27 + sin(p.z * .11) * 2.4) * .5 + .5;
	float grain = sin(p.x * 2.8 + p.z * 4.2 + sin(p.x * 2.4) * 2.6) * .5 + .5;
	float detail = 1.0 - smoothstep(.24, .85, length(fwidth(p.xz)));
	vec3 sand = mix(vec3(.38,.32,.23), vec3(.55,.48,.35), bands * .65 + grain * .20 * detail);
	vec3 stone = mix(vec3(.16,.22,.22), vec3(.28,.34,.30), bands);
	vec3 attenuation = mix(vec3(.55,.80,.78), vec3(.17,.37,.46), 1.0 - exp(-.044 * depth));
	ALBEDO = mix(sand, stone, rock) * attenuation;
	float footprint = length(fwidth(p.xz));
	EMISSION = ALBEDO * (.035 + .07 * daylight);
	if (depth < 34.0 && footprint < .34 && sun_strength > .01) {
		float net = focused_light(caustic_projection(p, sun_direction), TIME, footprint);
		float beam = sun_strength * cloud_solar_transmission * exp(-.135 * depth)
			* (1.0 - smoothstep(25.0, 34.0, depth));
		EMISSION += ALBEDO * net * beam * sun_tint.rgb * (.58 - rock * .29);
	}
	ROUGHNESS = .92;
}
