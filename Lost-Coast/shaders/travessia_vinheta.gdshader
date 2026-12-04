shader_type canvas_item;
render_mode blend_mix;

uniform float blackout;
uniform float wet_lens;

void fragment() {
	vec2 dist=abs(UV-.5)*2.0;
	float edges=smoothstep(.37,1.06,length(dist*vec2(.69,.82)));
	float lens=wet_lens*edges*.34;
	float dark=max(blackout,edges*.32+lens);
	COLOR=vec4(mix(vec3(.013,.017,.016),vec3(.013,.041,.058),min(1.,wet_lens)),dark);
}
