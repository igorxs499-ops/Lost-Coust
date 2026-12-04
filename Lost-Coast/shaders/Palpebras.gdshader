shader_type spatial;
render_mode cull_disabled;
uniform sampler2D pele : source_color, filter_linear_mipmap, repeat_enable;
uniform float fechamento : hint_range(0.0,1.0);
void fragment() {
	float borda = fechamento - UV2.y;
	if (borda < -0.001) { discard; }
	float linha = smoothstep(0.0, 0.10, borda);
	ALBEDO = texture(pele, UV).rgb * mix(0.52, 1.0, linha);
	ROUGHNESS = 0.82;
}
