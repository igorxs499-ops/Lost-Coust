// Compact, depth-dispersed foot impulses and a continuous bow wave.
// The analytic gradients perturb the same normal used by reflection and refraction.
uniform bool wading_active = false;
uniform vec4 wading_pulses[6];
uniform vec4 wading_pulse_flows[6];
uniform vec4 wading_body = vec4(0.0);
uniform vec2 wading_heading = vec2(0., 1.);

vec2 wading_slope(vec2 point, float column) {
	vec2 relative = point - wading_body.xy;
	if (!wading_active || dot(relative, relative) > 64.0) {
		return vec2(0.);
	}
	vec2 slope = vec2(0.);
	for (int i = 0; i < 6; i++) {
		vec4 pulse = wading_pulses[i];
		float age = simulation_time - pulse.z;
		if (pulse.w > .001 && age >= 0.0 && age < 1.22) {
			vec4 flow = wading_pulse_flows[i];
			vec2 offset = point - (pulse.xy + flow.xy * age);
			float radius = .095 + age * flow.z;
			float width = .105 + .125 * age;
			float d = length(offset);
			float x = (d - radius) / width;
			if (abs(x) < 2.65) {
				float lifetime = (1.0 - smoothstep(.47, 1.22, age)) * smoothstep(0.0, .065, age);
				float ring = exp(-x * x) * (1.0 - 2.0 * x * x);
				slope += offset / max(d, .045) * (pulse.w * lifetime / (1.0 + radius * .65)) * ring;
			}
		}
	}

	vec2 side = vec2(-wading_heading.y, wading_heading.x);
	float ahead = dot(relative, wading_heading);
	float lateral = dot(relative, side);
	if (wading_body.z > .006 && abs(lateral) < 1.65 && ahead > -2.1 && ahead < 1.25) {
		float width = mix(.34, .55, smoothstep(.08, 1.05, wading_body.w));
		vec2 oval = vec2(ahead - .10, lateral / .83);
		float radius = length(oval);
		float bow = (radius - width) / .14;
		float crest = bow * exp(-bow * bow) * smoothstep(-.28, .18, ahead);
		slope += (wading_heading * oval.x + side * oval.y / .83) / max(radius, .06)
				* crest * .21 * wading_body.z;

		// Two oblique ridges peel back from the legs, with weaker inner troughs.
		float behind = max(-ahead, 0.0);
		float tail = (abs(lateral) - (width * .62 + .43 * behind)) / (.11 + .16 * behind);
		float decay = smoothstep(.02, .32, behind) * (1.0 - smoothstep(.75, 2.05, behind));
		float ridge = exp(-tail * tail) * tail * decay * .18 * wading_body.z;
		slope += (side * sign(lateral) + wading_heading * .43) * ridge;
	}
	return slope * smoothstep(.018, .13, column);
}
