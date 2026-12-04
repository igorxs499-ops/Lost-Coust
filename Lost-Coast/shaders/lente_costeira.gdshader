shader_type spatial;
render_mode unshaded, cull_back, fog_disabled, depth_draw_always;

#define SHALLOW_LENS
#define COAST_REFRACTION
#include "res://shaders/agua_costeira.gdshaderinc"
