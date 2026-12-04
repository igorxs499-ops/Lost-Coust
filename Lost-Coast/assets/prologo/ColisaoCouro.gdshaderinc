// O atlas guarda o raio do couro cabeludo em metros, com dois canais de 8 bits.
uniform sampler2D perfil_couro : filter_linear, repeat_enable;
uniform mat4 mundo_para_couro;
uniform mat4 couro_para_local;

vec3 colide_com_couro(vec3 ponto_local, mat4 modelo) {
	vec3 centro = vec3(0.0, 1.681, 0.041);
	vec3 repouso = (mundo_para_couro * modelo * vec4(ponto_local, 1.0)).xyz;
	vec3 raio = repouso - centro;
	float distancia = length(raio);
	if (distancia < 0.00001) {
		raio = vec3(0.0, 1.0, 0.0);
	}
	vec3 direcao = normalize(raio);
	// O limite inferior impede que a busca de raio inclua o pescoço.
	if (direcao.y < -0.83) {
		return ponto_local;
	}
	float u = atan(direcao.z, direcao.x) * 0.159154943 + 0.5;
	float v = asin(clamp(direcao.y, -1.0, 1.0)) * 0.318309886 + 0.5;
	vec2 canais = textureLod(perfil_couro, vec2(fract(u), clamp(v, 0.004, 0.996)), 0.0).rg;
	float superficie = dot(canais, vec2(65280.0, 255.0)) * (0.225 / 65535.0);
	float lateral = smoothstep(0.83, 0.97, abs(direcao.x));
	float orelha = lateral * (1.0 - smoothstep(0.36, 0.57, direcao.y));
	float contato = superficie + 0.0052 + 0.0012 * orelha;
	vec3 projetado = centro + direcao * max(distancia, contato);
	return (couro_para_local * vec4(projetado, 1.0)).xyz;
}
