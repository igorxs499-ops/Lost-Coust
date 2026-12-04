shader_type spatial;
render_mode diffuse_burley;

uniform vec4 wood_color : source_color = vec4(.54,.43,.32,1.0);
uniform bool grain_along_x = true;
varying vec3 board_pos;

void vertex() {
	board_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	vec3 p=board_pos;
	if (!grain_along_x) { p.xz=p.zx; }
	float warp=sin(p.x*2.7+p.z*16.0)*.95+sin(p.x*6.6+p.y*21.0)*.42;
	float fiber=p.z*124.0+p.y*45.0+warp;
	float grain=(sin(fiber)*.52+sin(fiber*2.713+p.x)*.24)
		*(1.0-smoothstep(.50,2.3,fwidth(fiber)));
	float weather=sin(p.x*3.9+p.z*14.5)*sin(p.z*28.7-p.y*9.0);
	ALBEDO=wood_color.rgb*(.93+grain*.11+weather*.075);
	ROUGHNESS=.84;
	SPECULAR=.18;
}
