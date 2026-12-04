shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://assets/prologo/ColisaoCouro.gdshaderinc"

uniform bool colidir;

uniform vec3 raiz : source_color = vec3(0.078, 0.048, 0.034);
uniform vec3 pontas : source_color = vec3(0.221, 0.145, 0.097);
uniform float tempo;
uniform float brisa;
uniform float amplitude = 1.0;
uniform vec2 virada;

void vertex() {
	// U é constante por fio e diferente entre fios. V mede a distância da raiz.
	float fibra = UV.x;
	float distancia = UV.y * UV.y * (0.47 + 0.53 * UV.y);
	float fase = 31.4159 * fibra - UV.y * (1.4 + fibra * 2.3);
	float rapidez = 3.8 + fibra * 3.0;
	float oscilacao = sin(tempo * rapidez + fase);
	float turbulencia = sin(tempo * (rapidez * 0.53) - fase * 1.37);
	float flexibilidade = mix(0.63, 1.23, fract(fibra * 37.3));
	VERTEX += amplitude * distancia * flexibilidade * vec3(
		brisa * (0.0047 * oscilacao + 0.0015 * turbulencia) + virada.x * 0.014,
		brisa * 0.0010 * turbulencia,
		brisa * 0.0038 * cos(tempo * rapidez + fase * 0.81) + virada.y * 0.011
	);
	if (colidir) {
		VERTEX = colide_com_couro(VERTEX, MODEL_MATRIX);
	}
}

void fragment() {
	float pigmento = fract(UV.x * 47.73);
	ALBEDO = mix(raiz, pontas, (0.27 + pigmento * 0.51) * (0.70 + 0.30 * UV.y));
	ROUGHNESS = mix(0.56, 0.72, pigmento);
	SPECULAR = 0.24;
}
