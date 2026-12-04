uniform vec3 sun_direction = vec3(-.41,.78,-.47);
uniform vec4 sun_tint : source_color = vec4(1.0,.94,.85,1.0);
uniform float sun_strength = 1.0;
uniform float cloud_solar_transmission = 1.0;
uniform float coastal_rain = 0.0;
uniform float coastal_mist = 0.0;
uniform float coast_lightning = 0.0;
uniform vec3 moon_direction = vec3(.34,.72,-.60);
uniform float moon_strength = 0.0;
uniform vec3 sky_zenith = vec3(.095,.32,.635);
uniform vec3 sky_horizon = vec3(.55,.684,.77);
uniform float daylight = 1.0;
uniform float twilight = 0.0;

const vec3 MOON_TINT = vec3(.66,.79,1.);

vec3 atmosphere_color(vec3 ray) {
	float elevation = max(ray.y, 0.0);
	float air_mass = exp(-elevation*4.2);
	float sun_angle = max(dot(ray,sun_direction), 0.0);
	// Broad, blue molecular scattering and a narrower aerosol halo.
	float rayleigh = .83 + .17*sun_angle*sun_angle;
	vec3 sky = mix(sky_zenith*rayleigh,sky_horizon,air_mass);
	float halo = (.052*pow(sun_angle,8.) + .14*pow(sun_angle,46.))*sun_strength;
	float golden_band = twilight*pow(sun_angle,4.0)*exp(-elevation*7.5);
	float lunar_halo = pow(max(dot(ray,moon_direction),0.),34.)*moon_strength*.10;
	float mist=smoothstep(.001,.017,coastal_mist)*exp(-elevation*5.6);
	vec3 maritime_haze=mix(vec3(.06,.09,.14),vec3(.56,.64,.67),daylight);
	return mix(sky,maritime_haze,mist*.65) + sun_tint.rgb*(halo + golden_band*.53) + MOON_TINT*(lunar_halo + coast_lightning*.15);
}

