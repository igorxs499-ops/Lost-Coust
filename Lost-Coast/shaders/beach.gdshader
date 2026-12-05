shader_type spatial;
render_mode cull_back;

#include "res://shaders/coast.gdshaderinc"
#include "res://shaders/runoff_field.gdshaderinc"
#include "res://shaders/atmosphere.gdshaderinc"
#include "res://shaders/luz_na_agua.gdshaderinc"
varying vec3 beach_pos;
uniform sampler2D wet_field : filter_linear, repeat_disable;
uniform sampler2D root_occlusion : filter_linear, repeat_disable;
uniform float rain_dampness = 0.0;
uniform bool runoff_active = false;
float field_hash(vec2 p) {
	vec3 q=fract(p.xyx*vec3(.1031,.11369,.13787));
	q+=dot(q,q.yzx+19.19);
	return fract((q.x+q.y)*q.z);
}
float noise(vec2 p) {
	vec2 i=floor(p);
	vec2 f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(field_hash(i),field_hash(i+vec2(1,0)),f.x),
		mix(field_hash(i+vec2(0,1)),field_hash(i+vec2(1.,1.)),f.x),f.y);
}
void vertex() {
	beach_pos=VERTEX;
}
void fragment() {
	vec2 p=beach_pos.xz;
	float footprint=length(fwidth(p));
	float large=noise(p*.64);
	float small=noise(p*5.1);
	vec2 coastal_point=surf_coordinates(p);
	vec2 wet_uv=((coastal_point-surf_origin)/surf_cell+.5)/surf_count;
	float surf_wet=texture(wet_field,wet_uv).r*surf_weight(coastal_point);
	float wet=max(surf_wet,rain_dampness*(.61+.20*large));
	if (runoff_active) {
		vec2 col=runoff_grid(p);
		if (all(greaterThanEqual(col,vec2(0.))) && all(lessThan(col,RUNOFF_NODES))) {
			wet=max(wet,runoff_state(p).a);
		}
	}
	float dry=1.0-clamp(wet*(.85+.15*large),0.0,1.0);
	float grain=mix(.5,noise(p*92.0),1.0-smoothstep(.006,.037,footprint));
	float mottling=(large-.5)*.105+(small-.5)*.07+(grain-.5)*.087;
	vec3 sand=mix(vec3(.27,.205,.139),vec3(.53,.464,.355),dry);
	float inland=coastal_point.y+4.1;
	float plants=smoothstep(25.,37.,inland+(noise(p*.24)-.5)*13.0);
	vec3 screen_x=dFdx(beach_pos);
	vec3 screen_y=dFdy(beach_pos);
	vec3 up=mat3(INV_VIEW_MATRIX)*NORMAL;
	float steepness=1.0-abs(up.y);
	// The exposed bank reads as soil, with vegetation on the rounded ridges above.
	float exposed=smoothstep(.17,.46,steepness)*smoothstep(20.,33.,inland);
	sand=mix(sand,vec3(.36,.273,.172),exposed*.86);
	sand=mix(sand,vec3(.155,.225,.112),plants*(1.0-exposed*.88)*.87);

	float relief=(large*.032+small*.010+grain*.00085)*mix(.4,1.0,dry);
	vec3 tangent_x=cross(screen_y,up);
	vec3 tangent_y=cross(up,screen_x);
	float area=dot(screen_x,tangent_x);
	vec3 gradient=sign(area)*(dFdx(relief)*tangent_x+dFdy(relief)*tangent_y);
	NORMAL=normalize(mat3(VIEW_MATRIX)*(up*max(abs(area),.000001)-gradient));

	vec2 root_uv=(p-terrain_origin)/(terrain_limit-terrain_origin);
	float contact=texture(root_occlusion,root_uv).r;
	AO=1.0-contact*.63;
	AO_LIGHT_AFFECT=.30;
	ALBEDO=sand*(1.0+mottling);
	float column = 1.72 - beach_pos.y;
	if (column > .02 && column < 9.0 && sun_strength > .01 && footprint < .34) {
		float net = focused_light(caustic_projection(beach_pos, sun_direction), TIME, footprint);
		float beam = sun_strength * cloud_solar_transmission * exp(-.29 * column)
			* smoothstep(.035, .22, column) * (1.0 - smoothstep(6.0, 9.0, column));
		EMISSION = ALBEDO * sun_tint.rgb * net * beam * .68;
	}
	ROUGHNESS=mix(.68,.91,dry);
	SPECULAR=.24;
}

