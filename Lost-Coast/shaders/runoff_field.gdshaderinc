const vec2 RUNOFF_NODES = vec2(83.,63.);
const float RUNOFF_CELL = .6;
uniform sampler2D runoff_water : filter_linear, repeat_disable;
uniform vec2 runoff_origin;

vec2 runoff_grid(vec2 point) {
	return (point-runoff_origin)/RUNOFF_CELL;
}

vec4 runoff_state(vec2 point) {
	return textureLod(runoff_water,(runoff_grid(point)+.5)/RUNOFF_NODES,0.0);
}

float runoff_depth(vec4 state) {
	return state.r*state.r*.52;
}
