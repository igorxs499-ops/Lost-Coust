shader_type spatial;
render_mode cull_disabled;

uniform vec2 wind = vec2(0.0);
uniform float clock = 0.0;
uniform bool shrubs = false;
uniform bool detailed = true;
uniform vec4 trail[4];
varying float leaf_height;
varying float shade;

void vertex() {
	vec2 origin = MODEL_MATRIX[3].xz;
	vec2 right = normalize(MODEL_MATRIX[0].xz);
	vec2 forward = normalize(MODEL_MATRIX[2].xz);
	float height = UV.y;
	float seed = INSTANCE_CUSTOM.z;
	float spring = height * height;
	vec2 air = wind * (.60 + .22 * sin(clock * 2.15 + seed * 6.28 + height * 1.8));
	vec2 contact = INSTANCE_CUSTOM.xy;
	if (!shrubs && detailed) {
		vec2 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
		for (int i = 0; i < 4; i++) {
			vec2 offset = world - trail[i].xy;
			float touch = (1.0 - smoothstep(.02, .69, length(offset))) * trail[i].w;
			vec2 heading = vec2(sin(trail[i].z), cos(trail[i].z));
			contact += (offset * .45 + heading * .66) * touch;
		}
		contact /= max(1.0, length(contact) * 2.4);
	}
	vec2 displacement = air * (shrubs ? .34 : .65) + contact;
	VERTEX.xz += vec2(dot(right, displacement), dot(forward, displacement)) * spring;
	VERTEX.y -= min(.19, length(displacement) * (shrubs ? .27 : .33)) * spring;
	leaf_height = height;
	shade = .79 + .38 * seed + .095 * sin(origin.x * .8 + origin.y * .6);
}

void fragment() {
	vec3 dark = shrubs ? vec3(.040, .081, .019) : vec3(.076, .107, .023);
	vec3 light = shrubs ? vec3(.15, .23, .045) : vec3(.23, .29, .061);
	vec3 leaf = mix(dark, light, smoothstep(.02, .91, leaf_height));
	ALBEDO = mix(leaf, vec3(.123, .086, .040), UV.x * (1.0 - .35 * leaf_height)) * shade;
	ROUGHNESS = .80;
	SPECULAR = .22;
	BACKLIGHT = ALBEDO * .21;
}
