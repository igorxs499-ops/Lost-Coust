shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform float film_time;
uniform float storm;
uniform float flash;
uniform float dawn;
uniform float swell_scale = 1.;
uniform vec3 vessel;
uniform float wake_enabled = 1.;
uniform mat4 stern_from_world;
uniform mat4 bow_from_world;
uniform sampler2D beach_bed : filter_nearest, repeat_disable;
varying vec3 p_world;

vec3 wave_phase(vec2 p) {
	return vec3(dot(p,vec2(.43,.94))-film_time*2.05,
		dot(p,vec2(-.48,.71))-film_time*1.64,
		dot(p,vec2(.94,-.25))-film_time*1.94);
}

float wave_height(vec3 crest) {
	return dot(crest,vec3(.24,.21,.12)) + .10*crest.x*crest.x;
}

float ground(vec2 point) {
	vec2 local=point-vec2(-160.,-48.);
	ivec2 size=textureSize(beach_bed,0);
	if (any(lessThan(local,vec2(0.))) || any(greaterThanEqual(local,vec2(size-ivec2(1))))) { return -8.; }
	vec2 st=fract(local);
	ivec2 at=ivec2(local);
	vec2 a=texelFetch(beach_bed,at,0).rg;
	vec2 b=texelFetch(beach_bed,at+ivec2(1,0),0).rg;
	vec2 c=texelFetch(beach_bed,at+ivec2(0,1),0).rg;
	vec2 d=texelFetch(beach_bed,at+ivec2(1,1),0).rg;
	vec2 h=st.x+st.y<1. ? a+(b-a)*st.x+(c-a)*st.y : d+(c-d)*(1.-st.x)+(b-d)*(1.-st.y);
	return dot(h,vec2(65280.,255.))*29./65535.-5.;
}

void vertex() {
	vec3 base=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	float amplitude=mix(.48,2.24,storm)*mix(1.,.26,dawn)*swell_scale;
	VERTEX.y+=wave_height(sin(wave_phase(base.xz)))*amplitude;
	p_world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}

float hash(vec2 p) {
	p=fract(p*vec2(.1031,.11369));
	p+=dot(p,p.yx+33.33);
	return fract(p.x*p.y);
}

float foam_noise(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}

float beam(float z) {
	if (z < -3.1) { return mix(.81, 1.12, (z+3.7)/.60); }
	if (z < -1.9) { return mix(1.12, 1.29, (z+3.1)/1.20); }
	if (z < -.4) { return mix(1.29, 1.35, (z+1.9)/1.50); }
	if (z < 1.2) { return mix(1.35, 1.29, (z+.4)/1.60); }
	if (z < 2.7) { return mix(1.29, 1.08, (z-1.2)/1.50); }
	if (z < 3.63) { return mix(1.08, .72, (z-2.7)/.93); }
	if (z < 4.32) { return mix(.72, .39, (z-3.63)/.69); }
	return mix(.39, .018, (z-4.32)/.50);
}

// Use the same stations and flare as the planks on the Blender loft.
bool inside_hull(vec3 point, float back, float front) {
	float z=-point.z;
	if (z < back || z > front) { return false; }
	float keel=-.48+.32*pow(min(1.,abs((z-.04)/4.5)),2.);
	float height=1.02+.45*pow(max(0.,z-1.95)/2.87,1.4)+.22*pow(max(0.,-z-2.)/1.7,2.);
	float profile=clamp((point.y-keel)/height,0.,1.);
	float width=(.13+.86*sin(profile*3.14159265*.48))*beam(z);
	return point.y>keel && point.y<keel+height+.12 && abs(point.x)<width-.032;
}

void fragment() {
	vec2 p=p_world.xz;
	if (dawn<.5 && distance(p,vessel.xz)<9.) {
		vec4 water=vec4(p_world,1.);
		vec3 stern=(stern_from_world*water).xyz;
		vec3 bow=(bow_from_world*water).xyz;
		if (inside_hull(stern,-3.66,2.69) || inside_hull(bow,2.70,4.79)) { discard; }
	}
	vec3 view=normalize(CAMERA_POSITION_WORLD-p_world);
	float distance_to_eye=length(CAMERA_POSITION_WORLD-p_world);
	float amplitude=mix(.48,2.24,storm)*mix(1.,.26,dawn)*swell_scale;
	vec3 phase=wave_phase(p);
	vec3 crest=sin(phase);
	vec3 slope=cos(phase)*vec3(.24+.20*crest.x,.21,.12);
	vec2 gradient=vec2(dot(slope,vec3(.43,-.48,.94)),dot(slope,vec3(.94,.71,-.25)))*amplitude;
	float detail_fade=1.-smoothstep(12.,170.,distance_to_eye);
	float chop=sin(dot(p,vec2(2.86,5.7))+film_time*3.+2.1*sin(p.x*.95-p.y*1.2))
		+sin(dot(p,vec2(-3.7,2.4))-film_time*3.2+.9*sin(p.y*1.7));
	gradient+=vec2(.043,.064)*chop*detail_fade*(.65+storm)*mix(.55,1.,swell_scale);
	gradient*=1.-smoothstep(35.,170.,distance_to_eye);
	vec3 normal=normalize(vec3(-gradient.x,1.,-gradient.y));
	vec3 reflection=reflect(-view,normal);
	float fresnel=.034+.86*pow(1.-max(dot(normal,view),0.),4.5);
	vec3 deep=mix(vec3(.062,.221,.237),vec3(.026,.072,.102),storm);
	deep=mix(deep,vec3(.087,.37,.34),dawn);
	vec3 horizon=mix(vec3(.54,.56,.53),vec3(.245,.32,.37),storm);
	horizon=mix(horizon,vec3(.84,.64,.40),dawn);
	vec3 sky=mix(vec3(.18,.30,.39),horizon,exp(-max(reflection.y,0.)*3.85));
	vec3 sun=normalize(vec3(-.61,.22,-.77));
	float glare=pow(max(dot(sun,reflection),0.),36.)*.39;
	float grain=foam_noise(p*2.45+vec2(.25,-.41)*film_time);
	float crests=smoothstep(mix(.45,.32,storm),.62,wave_height(crest))*grain*storm*.76*detail_fade;
	vec2 wake=p-vessel.xz;
	float wake_spread=.4+max(0.,wake.y)*.22;
	float trail=exp(-abs(abs(wake.x)-wake_spread)*1.27)*smoothstep(0.,3.,wake.y)*(1.-smoothstep(8.,24.,wake.y));
	float foam=clamp(crests+trail*grain*wake_enabled*.48,0.,.72);
	if (dawn>.5) {
		float depth=p_world.y-ground(p);
		if (depth<.007) { discard; }
		deep=mix(vec3(.52,.49,.33),deep,smoothstep(.02,2.0,depth));
		foam=max(foam,(1.-smoothstep(.023,.19,depth))*(.36+.29*grain));
	}
	vec3 water=mix(deep,sky,fresnel)+vec3(.67,.48,.28)*glare*(1.-storm);
	water=mix(water,vec3(.74,.83,.78),foam);
	water=mix(water,horizon,1.-exp(-distance_to_eye*mix(.0039,.007,storm)));
	ALBEDO=water+vec3(.22,.32,.47)*flash*(.6+fresnel);
}
