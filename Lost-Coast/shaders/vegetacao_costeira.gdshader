shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap, repeat_disable;
uniform bool detailed = false;
uniform bool banana = false;
uniform vec2 wind_bend = vec2(0.0);
uniform float wind_clock = 0.0;

varying float variation;
varying float lamina;

void vertex() {
	// UV2 separates the attachment height from blade flexibility.
	float anchor = UV2.x;
	float leaf = 1.0-UV2.y;
	lamina = smoothstep(.055,.22,leaf);
	float phase=INSTANCE_CUSTOM.r*6.283 + dot(VERTEX.xz,vec2(.81,-.72));
	variation=.91+.16*INSTANCE_CUSTOM.g;
	vec2 side=normalize(MODEL_MATRIX[0].xz);
	vec2 front=normalize(MODEL_MATRIX[2].xz);
	vec2 local_wind=vec2(dot(side,wind_bend),dot(front,wind_bend));
	float strength=length(wind_bend);
	float flexible=leaf*leaf;
	float body_scale=banana ? .75 : 1.0;
	float flutter=sin(wind_clock*(banana ? 5.7 : 8.6)+phase*3.7+leaf*4.4);
	float roll=sin(wind_clock*2.35+phase);
	float feather=banana ? .47 : .32;

	VERTEX.xz += local_wind*(body_scale*anchor*anchor + feather*flexible*(.76+.24*roll));
	VERTEX.y += strength*flexible*(flutter*(banana ? .46 : .24)+.15*roll-.13);
	VERTEX.xz += strength*flexible*vec2(.17*roll,.12*flutter);
}

void fragment() {
	vec3 foliage_color=texture(atlas,UV).rgb*variation;
	ALBEDO=foliage_color;
	ROUGHNESS=mix(.85,.52,lamina);
	SPECULAR=mix(.20,.31,lamina);
	if (detailed) {
		NORMAL_MAP=texture(relief,UV).rgb;
		NORMAL_MAP_DEPTH=.56;
	}
	BACKLIGHT=foliage_color*vec3(.19,.23,.075)*lamina;
}
