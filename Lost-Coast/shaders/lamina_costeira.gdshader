shader_type spatial;
render_mode unshaded, cull_back, fog_disabled, blend_mix, depth_draw_never;

#define SWASH_FILM
#define COAST_REFRACTION
#include "res://shaders/agua_costeira.gdshaderinc"
