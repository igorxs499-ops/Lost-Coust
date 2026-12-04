shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled;

uniform sampler2D scene_color : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 water_color : source_color = vec4(.22,.48,.57,1.0);
uniform float immersion = 0.0;
uniform float camera_depth = 0.0;
uniform float suspended_sediment = .2;
uniform float available_light = 1.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec3 background = texture(scene_color, SCREEN_UV).rgb;
	float projected_depth = texture(scene_depth, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 clip = vec3(SCREEN_UV, projected_depth) * 2.0 - 1.0;
#else
	vec3 clip = vec3(SCREEN_UV * 2.0 - 1.0, projected_depth);
#endif
	vec4 view = INV_PROJECTION_MATRIX * vec4(clip, 1.0);
	vec3 point = view.xyz / max(abs(view.w), .00001);
	float distance_to_scene = min(length(point), 120.0);
	vec3 direction = normalize(mat3(INV_VIEW_MATRIX) * point);
	float exit_distance = (camera_depth + .24) / max(direction.y, .001);
	float distance_in_water = min(distance_to_scene, exit_distance);

	// Direct light and light scattered toward the viewer attenuate at different rates.
	// https://openaccess.thecvf.com/content_cvpr_2018/html/Akkaynak_A_Revised_Underwater_CVPR_2018_paper.html
	vec3 extinction = vec3(.156,.054,.031) + suspended_sediment * vec3(.095,.103,.127);
	vec3 backscatter = vec3(.029,.044,.058) + suspended_sediment * vec3(.104,.121,.138);
	vec3 transmission = exp(-extinction * distance_in_water);
	vec3 haze = water_color.rgb * (1.0 - exp(-backscatter * distance_in_water));
	vec3 graded = (background * transmission + haze) * available_light;
	ALBEDO = mix(background, graded, immersion);
	ALPHA = 1.0;
}
