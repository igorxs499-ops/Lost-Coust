shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

uniform bool plant = false;
varying vec3 point;
varying vec3 seed;

void vertex() {
	seed = INSTANCE_CUSTOM.rgb;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (plant) {
		float phase = TIME * (1.1 + seed.r * .6) + world.x * .23 + world.z * .19;
		float bend = UV.y * UV.y;
		VERTEX.x += bend * (.25 * sin(phase) + .11 * sin(phase * 1.69));
		VERTEX.z += bend * .16 * cos(phase * .87 + .7);
	}
	point = world;
}

void fragment() {
	float footprint = length(fwidth(point.xz));
	float fine = 1.0 - smoothstep(.18, .60, footprint);
	if (plant) {
		vec3 olive = mix(vec3(.13,.19,.062), vec3(.39,.43,.15), seed.r);
		vec3 ochre = mix(vec3(.28,.15,.044), vec3(.52,.36,.12), seed.g);
		vec3 leaf = mix(olive, ochre, smoothstep(.38,.88,seed.b));
		float ribs = .85 + .15 * sin(UV.y * 33. + seed.g * 4.0) * fine;
		float vein = .8 + .20 * exp(-18.0 * abs(UV.x - .5));
		ALBEDO = leaf * (.58 + UV.y * .54) * ribs * vein;
		EMISSION = leaf * (.025 + .045 * UV.y);
	} else {
		float folds = sin(point.x * 1.8 + point.z * 1.2 + sin(point.y * 3.9) * .8);
		float grain = sin(point.x * 8.1 + point.z * 10.4 + point.y * 6.9) * fine;
		vec3 slate = mix(vec3(.12,.15,.15), vec3(.35,.37,.30), seed.r);
		vec3 sand = mix(vec3(.22,.19,.14), vec3(.43,.37,.26), seed.g);
		ALBEDO = mix(slate, sand, smoothstep(.24,.72,seed.b)) * (.88 + .12 * folds + .07 * grain);
		EMISSION = ALBEDO * .085;
	}
	ROUGHNESS = .91;
}
