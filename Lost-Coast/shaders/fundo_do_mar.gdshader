shader_type spatial;
render_mode cull_back;

varying vec3 seabed_position;
uniform float sunlight = 1.0;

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
	float shallow = exp(-.098 * depth) * (1.0 - rock * .57);
	float caustic = sin((p.x + .24 * sin(p.z * 1.6 + TIME)) * 3.6 + p.z * 1.3 + TIME * .8);
	caustic += sin(p.z * 4.4 - p.x * 1.7 + TIME * 1.04);
	ALBEDO = mix(sand, stone, rock) * attenuation;
	EMISSION = ALBEDO * (.13 + shallow * smoothstep(1.0, 1.8, caustic) * .16 * sunlight);
	ROUGHNESS = .92;
}
