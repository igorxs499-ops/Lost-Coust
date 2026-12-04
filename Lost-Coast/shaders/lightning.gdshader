shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, blend_add, depth_draw_never;

uniform float brightness = 0.0;

void fragment() {
	ALBEDO = vec3(.64, .81, 1.) * 1.7;
	ALPHA = brightness;
}
