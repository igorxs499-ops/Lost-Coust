shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

void fragment() {
	float rim = pow(1.0 - max(0.0, dot(normalize(NORMAL), VIEW)), 1.85);
	float glint = pow(max(0.0, dot(normalize(NORMAL), normalize(vec3(-.32, .68, .58)))), 13.0);
	ALBEDO = mix(vec3(.32, .66, .72), vec3(.80, .94, .96), max(rim, glint));
	ALPHA = COLOR.a * (.09 + .48 * rim + .32 * glint);
}
