shader_type spatial;
render_mode unshaded, cull_back, fog_disabled, blend_mix, depth_draw_never;

#include "res://shaders/atmosphere.gdshaderinc"
#include "res://shaders/runoff_field.gdshaderinc"
uniform sampler2D terrain_bed : filter_nearest, repeat_disable;
uniform vec2 bed_origin;
uniform vec2 bed_encoding;
varying vec3 pool_position;

float unpack_ground(ivec2 c) {
	vec2 packed=texelFetch(terrain_bed,c,0).rg;
	return bed_encoding.x+dot(packed,vec2(65280.,255.))*bed_encoding.y/65535.;
}

float ground(vec2 p) {
	vec2 uv=p-bed_origin;
	ivec2 edge=textureSize(terrain_bed,0)-ivec2(1);
	if (any(lessThan(uv,vec2(0.))) || any(greaterThanEqual(uv,vec2(edge)))) { return -10.; }
	ivec2 at=ivec2(floor(uv));
	vec2 f=fract(uv);
	float x=unpack_ground(at+ivec2(1,0));
	float z=unpack_ground(at+ivec2(0,1));
	if (f.x+f.y<1.) {
		float a=unpack_ground(at);
		return a+(x-a)*f.x+(z-a)*f.y;
	}
	float b=unpack_ground(at+ivec2(1,1));
	return b+(z-b)*(1.-f.x)+(x-b)*(1.-f.y);
}

void vertex() {
	vec2 p=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	VERTEX.y=ground(p)+runoff_depth(runoff_state(p))+.012;
	pool_position=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}

float rain_hash(vec2 v) {
	vec3 p=fract(v.xyx*vec3(.1031,.11369,.13787));
	p+=dot(p,p.yzx+19.19);
	return fract((p.x+p.y)*p.z);
}

void fragment() {
	vec2 p=pool_position.xz;
	vec4 state=runoff_state(p);
	float thickness=min(runoff_depth(state),pool_position.y-ground(p));
	if (thickness<.007 || ground(p)<1.791) { discard; }
	vec2 velocity=(state.gb-.5)*2.;
	float speed=length(velocity);
	vec2 sample_point=p*7.5;
	vec2 tile=floor(sample_point);
	float jitter=rain_hash(tile);
	float pulse=fract(TIME*1.62+jitter);
	vec2 drip_offset=fract(sample_point)-vec2(.24+jitter*.48,.28+rain_hash(tile+4.)*.44);
	float radial=length(drip_offset);
	float rings=sin((radial-pulse*.39)*61.0)*exp(-30.0*abs(radial-pulse*.39));
	float detail=1.-smoothstep(.028,.20,length(fwidth(p)));
	float ripple=rings*(1.-pulse)*coastal_rain*detail;
	float streak=sin(dot(p,vec2(12.,9.))-TIME*(1.3+speed*8.0))*detail*speed*.027;
	vec3 normal=normalize(vec3(ripple*.16*drip_offset.x+streak*velocity.x,1.,ripple*.16*drip_offset.y+streak*velocity.y));
	vec3 view=normalize(CAMERA_POSITION_WORLD-pool_position);
	vec3 ray=reflect(-view,normal);
	float fresnel=.105+.62*pow(1.-clamp(dot(normal,view),0.,1.),3.6);
	vec3 sediment=vec3(.51,.394,.264)*mix(vec3(.16,.24,.39),vec3(1.),daylight);
	sediment*=mix(.85,1.,cloud_solar_transmission);
	vec3 muddy=mix(sediment,sediment*vec3(.63,.61,.57),smoothstep(.020,.23,thickness));
	vec3 reflection=atmosphere_color(ray)*mix(1.,.78,coastal_rain);
	float glint=max(ripple,0.)*mix(.055,.18,daylight)*(1.-smoothstep(.0,.50,speed));
	ALBEDO=mix(muddy,reflection,fresnel)+vec3(.10,.09,.058)*speed*detail+vec3(.84,.92,1.)*glint;
	ALPHA=smoothstep(.007,.096,thickness)*mix(.31,.81,smoothstep(.035,.15,thickness));
}
