uniform vec2 terrain_origin;
uniform vec2 terrain_limit;
uniform float terrain_cell;
uniform vec2 height_range;
uniform vec2 surf_origin;
uniform vec2 surf_cell;
uniform vec2 surf_count;
uniform vec2 surf_full_weight;
uniform vec2 surf_landward_fade;

float shore_offset(float x) {
	float width = x / 160.0;
	return -19.0*width*width + 7.8*sin(x*.020) + 2.5*sin(x*.069);
}

vec2 surf_coordinates(vec2 world_xz) {
	return vec2(world_xz.x,world_xz.y-shore_offset(world_xz.x));
}

float surf_weight(vec2 p) {
	return smoothstep(surf_origin.y,surf_full_weight.y,p.y)
		*(1.-smoothstep(surf_landward_fade.x,surf_landward_fade.y,p.y))
		*(1.-smoothstep(surf_full_weight.x,-surf_origin.x,abs(p.x)));
}

float unpack_height(vec2 value) {
	return dot(value,vec2(65280.,255.))*(height_range.y/65535.)+height_range.x;
}
