shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled;

#include "res://shaders/atmosphere.gdshaderinc"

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
	vec3 sun_ray = -refract(-sun_direction, vec3(0.0, 1.0, 0.0), .7502);
	float beam_angle = max(0.0, dot(sun_ray, direction));
	vec3 volume_point = CAMERA_POSITION_WORLD + direction * min(distance_in_water * .55, 12.0);
	vec2 beam_origin = volume_point.xz + sun_ray.xz * ((1.72 - volume_point.y) / max(.6,sun_ray.y));
	float moving_light = sin(beam_origin.x * 1.85 + beam_origin.y * .71 + TIME * .88);
	moving_light *= sin(beam_origin.y * 2.15 - beam_origin.x * .84 - TIME * .72);
	float ray_volume = (.30 + .70 * smoothstep(.18,.83,moving_light)) * pow(beam_angle, 4.0);
	ray_volume *= sun_strength * cloud_solar_transmission * (1.0 - exp(-distance_in_water * .72));
	ray_volume *= exp(-camera_depth * .14) * smoothstep(.04, .58, suspended_sediment) * .45;
	vec3 graded = (background * transmission + haze) * available_light
		+ ray_volume * vec3(.48,.84,.88) * sun_tint.rgb;
	ALBEDO = mix(background, graded, immersion);
	ALPHA = 1.0;
}
