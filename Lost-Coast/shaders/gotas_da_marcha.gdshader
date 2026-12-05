shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never;

uniform vec3 sun_direction = vec3(.4, .71, -.58);
uniform vec4 sun_tint : source_color = vec4(1., .92, .80, 1.);
uniform float sun_strength = .75;
uniform float daylight = .85;

void fragment() {
	vec3 normal = normalize(NORMAL);
	vec3 view = normalize(VIEW);
	vec3 sun = normalize(mat3(VIEW_MATRIX) * sun_direction);
	float rim = pow(1.0 - max(dot(normal, view), 0.0), 2.65);
	float glint = pow(max(dot(normal, normalize(view + sun)), 0.0), 48.0)
			* sun_strength * smoothstep(-.02, .12, sun_direction.y);
	float reflected_sky = smoothstep(-.62, .68, (mat3(INV_VIEW_MATRIX) * reflect(-view, normal)).y);
	vec3 through = mix(vec3(.068, .28, .32), vec3(.20, .55, .58), reflected_sky);
	vec3 reflection = mix(vec3(.29, .49, .55), vec3(.72, .87, .98), reflected_sky);
	ALBEDO = mix(through, reflection, .28 + .65 * rim) * mix(.29, 1., daylight)
			+ sun_tint.rgb * glint * 1.15;
	ALPHA = COLOR.a * clamp(.15 + .49 * rim + .75 * glint, .15, .88);
}
