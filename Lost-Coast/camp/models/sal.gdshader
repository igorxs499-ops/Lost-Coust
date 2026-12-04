shader_type spatial;

uniform vec4 cor : source_color = vec4(0.31,0.23,0.16,1.);
uniform bool tinta = false;

float noise2(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec4 v = fract(sin(vec4(dot(i,vec2(127.,311.)),dot(i+vec2(1.,0.),vec2(127.,311.)),dot(i+vec2(0.,1.),vec2(127.,311.)),dot(i+1.,vec2(127.,311.))))*43758.54);
	return mix(mix(v.x,v.y,f.x),mix(v.z,v.w,f.x),f.y);
}

void fragment() {
	vec2 uv = UV;
	float contorno = noise2(uv*vec2(1.8,41.));
	float fibra = noise2(vec2(uv.x*3.8,uv.y*178.+contorno*4.8));
	float lasca = noise2(vec2(uv.x*12.,uv.y*53.)) + fibra*.24;
	float nitidez = 1.-smoothstep(.002,.016,fwidth(uv.y));
	vec3 base = cor.rgb * (.72+.42*contorno + nitidez*mix(-.24,.19,fibra));
	if (tinta) {
		base = mix(base,vec3(.29,.225,.162),smoothstep(.81,.93,lasca)*.83);
	}
	ALBEDO = base;
	ROUGHNESS = .72+contorno*.21;
	SPECULAR = .22;
}
