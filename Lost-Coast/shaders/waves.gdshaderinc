uniform vec4 wave_bands[6];
uniform float wave_phases[6];
uniform float simulation_time;
uniform float sea_state = 0.72;
uniform sampler2D ripple_field : filter_linear, repeat_disable;
uniform vec2 ripple_center = vec2(0.0,-7.0);
uniform bool ripple_active = false;

float swell(vec2 p) {
	float height = 0.0;
	for (int i = 0; i < 6; i++) {
		vec4 band = wave_bands[i];
		height += band.z * sin(dot(band.xy, p) - band.w * simulation_time + wave_phases[i]);
	}
	return height * sea_state;
}
vec2 ripple_uv(vec2 p) {
	return (((p-ripple_center) / vec2(66.0,30.0) + 0.5) * vec2(132.0,60.0) + 0.5) / vec2(133.0,61.0);
}
float local_ripple(vec2 p) {
	if (!ripple_active) { return 0.0; }
	vec2 uv = ripple_uv(p);
	vec2 fade = smoothstep(vec2(0.0),vec2(0.044),min(uv,1.0-uv));
	return textureLod(ripple_field, uv, 0.0).r * fade.x * fade.y;
}
float displacement(vec2 p, float lod_level) {
	return swell(p) + local_ripple(p);
}
vec2 wave_slope(vec2 p) {
	vec2 slope = vec2(0.0);
	for (int i = 0; i < 6; i++) {
		vec4 band = wave_bands[i];
		slope += band.xy * band.z * cos(dot(band.xy, p) - band.w * simulation_time + wave_phases[i]);
	}
	return slope * sea_state;
}

