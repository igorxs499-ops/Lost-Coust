shader_type spatial;
render_mode cull_disabled;

uniform vec4 base_color : source_color;
uniform float painted;
uniform float wetness;
varying vec3 board;

float hash(vec2 p) {
	p=fract(p*vec2(.1031,.11369));
	p+=dot(p,p.yx+33.33);
	return fract(p.x*p.y);
}

float wear(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}

void vertex() {
	board=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}

void fragment() {
	vec2 p=vec2(board.z,board.y+board.x*.61);
	float grain=wear(p*vec2(2.7,81.)+vec2(0.,sin(p.x*2.3)*.55));
	float scratches=wear(p*vec2(7.4,203.));
	float worn=smoothstep(.60,.85,wear(p*vec2(4.1,37.))+scratches*.17);
	vec3 wood=vec3(.264,.158,.084)*(.72+.44*grain);
	ALBEDO=mix(base_color.rgb*(.62+.31*grain+.08*scratches),wood,worn*painted*.64)*(1.-wetness*.26);
	ROUGHNESS=mix(.82,.41,wetness)+grain*.14;
	SPECULAR=mix(.19,.36,wetness);
}
