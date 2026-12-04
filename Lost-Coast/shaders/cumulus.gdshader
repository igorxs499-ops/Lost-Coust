shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_back, depth_draw_never, fog_disabled;

uniform sampler3D density_field : filter_linear, repeat_disable;
uniform vec3 half_size = vec3(2.95, 1.6, 1.9);
uniform vec3 sun_dir = vec3(-0.44, 0.74, -0.52);
uniform float wind_time = 0.0;
uniform float optical_density = 2.3;
uniform int steps = 40;
uniform vec3 shape_a = vec3(.5);
uniform vec3 shape_b = vec3(.5);
uniform float shape_blend = 0.0;

varying vec3 box_point;
varying vec3 local_camera;
varying vec3 local_sun;

void vertex() {
	box_point = VERTEX;
	mat4 world_to_box = inverse(MODEL_MATRIX);
	local_camera = (world_to_box * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	local_sun = normalize((world_to_box * vec4(sun_dir, 0.0)).xyz);
}

vec2 intersect_volume(vec3 origin, vec3 direction) {
	vec3 inv_direction = sign(direction + vec3(0.0000001)) / max(abs(direction), vec3(0.0000001));
	vec3 bottom = (-half_size - origin) * inv_direction;
	vec3 top = (half_size - origin) * inv_direction;
	vec3 nearer = min(bottom, top);
	vec3 farther = max(bottom, top);
	return vec2(max(max(nearer.x, nearer.y), nearer.z), min(min(farther.x, farther.y), farther.z));
}

float density_at(vec3 p) {
	vec3 offset = vec3(sin(wind_time * 0.51 + p.y * 1.11), sin(wind_time * 0.37 + p.x * 0.49),
		sin(wind_time * 0.43 + p.y * 1.4)) * vec3(0.15, 0.055, 0.10);
	vec3 seed=mix(shape_a,shape_b,shape_blend)-.5;
	vec3 q=p/half_size;
	float tilt=seed.x*.88;
	q.xz=mat2(vec2(cos(tilt),sin(tilt)),vec2(-sin(tilt),cos(tilt)))*q.xz;
	q*=vec3(1.04+seed.y*.56,1.01+seed.z*.49,1.06-seed.y*.24);
	q.x+=seed.z*.42*(q.y+.38)+sin(q.z*3.2+seed.x*7.)*.145;
	q.y+=seed.y*.31*sin(q.x*4.8+seed.z*7.);
	q.z+=seed.x*.38*q.y;
	vec3 tex=(q+offset/half_size)*.5+.5;
	float d=textureLod(density_field,tex,0.0).r;
	float envelope=1.0-smoothstep(.84,1.0,max(max(abs(p.x/half_size.x),abs(p.y/half_size.y)),abs(p.z/half_size.z)));
	return max(0.,d*.98-.045-seed.z*.065)*envelope;
}

float light_at(vec3 p) {
	float optical_depth = density_at(p + local_sun * 0.19) * 0.23
		+ density_at(p + local_sun * 0.48) * 0.36
		+ density_at(p + local_sun * 0.93) * 0.59
		+ density_at(p + local_sun * 1.65) * 0.83;
	return exp(-optical_depth * optical_density * 1.23);
}

void fragment() {
	vec3 ray = normalize(box_point - local_camera);
	vec2 span = intersect_volume(local_camera, ray);
	float travel_start = max(span.x, 0.0);
	float travel_end = span.y;
	if (travel_end <= travel_start) { discard; }

	float stride = (travel_end - travel_start) / float(steps);
	float forward = pow(max(dot(ray, local_sun), 0.0), 4.0);
	float transmittance = 1.0;
	vec3 radiance = vec3(0.0);
	for (int i = 0; i < 64; i++) {
		if (i >= steps || transmittance < 0.012) { break; }
		vec3 p = local_camera + ray * (travel_start + (float(i) + 0.5) * stride);
		float rho = density_at(p);
		if (rho < 0.006) { continue; }
		float lit = light_at(p);
		float height = smoothstep(-0.82, 1.24, p.y);
		float absorption = 1.0 - exp(-rho * optical_density * stride);
		vec3 ambient = mix(vec3(0.22, 0.30, 0.41), vec3(0.51, 0.64, 0.77), height);
		vec3 direct = vec3(1.0, 0.91, 0.77) * lit * (0.70 + 0.36 * forward);
		vec3 multiple_scatter = vec3(0.11, 0.15, 0.19) * sqrt(lit);
		radiance += (ambient + direct + multiple_scatter) * absorption * transmittance;
		transmittance *= 1.0 - absorption;
	}
	float coverage = 1.0 - transmittance;
	if (coverage < 0.004) { discard; }
	ALBEDO = radiance;
	ALPHA = coverage;
}

