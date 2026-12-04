shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha, alpha_to_coverage;

#include "res://assets/prologo/ColisaoCouro.gdshaderinc"

uniform sampler2D fibras : source_color, filter_linear_mipmap;

void vertex() {
	VERTEX = colide_com_couro(VERTEX, MODEL_MATRIX);
}

void fragment() {
	vec4 cor = texture(fibras, UV);
	ALBEDO = cor.rgb;
	ALPHA = cor.a;
	ALPHA_SCISSOR_THRESHOLD = 0.41;
	ALPHA_ANTIALIASING_EDGE = 0.23;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(fibras, 0));
	ROUGHNESS = 0.68;
	SPECULAR = 0.25;
}
