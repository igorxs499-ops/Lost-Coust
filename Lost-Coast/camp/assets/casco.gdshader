shader_type canvas_item;
uniform float motion = 1.0;
void fragment(){
	vec2 p = UV;
	vec2 sway = motion * vec2(0.0018*sin(TIME*.29),0.0013*cos(TIME*.41));
	p = .5 + (p-.5)*.992 + sway;
	// A rebentação só desloca os pixels dentro da abertura do casco.
	float sea = (1.0-smoothstep(.085,.13,abs(p.x-.326)))*(1.0-smoothstep(.008,.028,abs(p.y-.568)));
	p.y += motion*sea*.0018*sin(p.x*42.0+TIME*1.65);
	vec4 exposed = texture(TEXTURE,p);
	vec2 lamp = (p-vec2(.909,.708))*vec2(1.78,1.);
	float glow = exp(-dot(lamp,lamp)*910.0);
	exposed.rgb += vec3(.076,.034,.008)*glow*(.53+.27*sin(TIME*4.4)+.2*sin(TIME*6.7));
	COLOR = exposed;
}
