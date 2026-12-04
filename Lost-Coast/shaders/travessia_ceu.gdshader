shader_type sky;

uniform float film_time;
uniform float storm;
uniform float flash;
uniform float dawn;

float hash(vec2 cell) {
	vec3 p=fract(cell.xyx*vec3(.1031,.11369,.13787));
	p+=dot(p,p.yzx+19.19);
	return fract((p.x+p.y)*p.z);
}

float cloud_noise(vec2 point) {
	vec2 i=floor(point);
	vec2 u=fract(point);
	u=u*u*(3.-2.*u);
	return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+1.),u.x),u.y);
}

void sky() {
	vec3 ray=normalize(EYEDIR);
	float y=max(0.,ray.y);
	vec3 edge=mix(vec3(.54,.56,.53),vec3(.245,.32,.37),storm);
	edge=mix(edge,vec3(.84,.64,.40),dawn);
	vec3 high=mix(vec3(.17,.30,.42),vec3(.064,.106,.143),storm);
	vec3 light_dir=normalize(vec3(-.61,.22,-.77));
	float angle=max(dot(ray,light_dir),0.);
	vec3 color=mix(high,edge,exp(-y*3.6));
	color+=vec3(.58,.34,.15)*pow(angle,9.)*mix(.19,.64,dawn)*(1.-storm);
	if (!AT_CUBEMAP_PASS && y>0.) {
		vec2 drift=vec2(.034,.011)*film_time;
		vec2 uv=ray.xz/(y+.20)*vec2(.98,1.68)+drift;
		float layer=cloud_noise(uv)*.55+cloud_noise(uv*2.12+5.6)*.27+cloud_noise(uv*4.4-1.45)*.118+cloud_noise(uv*8.8+3.9)*.062;
		float cover=smoothstep(mix(.45,.27,storm),mix(.74,.68,storm),layer)*smoothstep(0.,.18,y);
		float lining=max(layer-cloud_noise(uv+vec2(-.15,.23))*.92,0.);
		vec3 cloud=mix(vec3(.56,.57,.54),vec3(.074,.106,.136),storm);
		cloud+=vec3(.74,.57,.38)*lining*mix(.72,.08,storm);
		color=mix(color,cloud,cover);
		color+=vec3(1.0,.81,.55)*smoothstep(.9993,.99965,angle)*dawn*(1.-cover);
	}
	COLOR=color+vec3(.42,.55,.73)*flash;
}
