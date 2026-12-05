#include "res://shaders/waves.gdshaderinc"
#include "res://shaders/atmosphere.gdshaderinc"
#include "res://shaders/coast.gdshaderinc"
#include "res://shaders/marcha_na_agua.gdshaderinc"
#include "res://shaders/luz_na_agua.gdshaderinc"
uniform sampler2D seabed : filter_nearest, repeat_disable;
uniform sampler2D offshore_bed : filter_linear, repeat_disable;
uniform bool offshore_enabled = false;
uniform float offshore_limit = 1300.0;
uniform vec4 water_fog_color : source_color = vec4(.20,.45,.50,1.0);
uniform float water_fog_density = .05;
uniform sampler2D surf_field : filter_linear, repeat_disable;
uniform sampler2D edge_field : filter_linear, repeat_disable;
uniform sampler2D reflection_image : filter_linear, repeat_disable;
uniform mat4 reflection_projection;
uniform bool reflection_visible = false;
uniform vec3 treading_area = vec3(0.0, 0.0, -1.0);
uniform vec4 treading_pulses[4];
varying vec3 water_pos;

bool over_beach(vec2 p) {
	return all(greaterThanEqual(p,terrain_origin)) && all(lessThan(p,terrain_limit));
}

// Match the same triangle split used by the sand mesh and its collision grid.
float terrain_height(vec2 p) {
	if (!over_beach(p)) {
		return offshore_enabled ? textureLod(offshore_bed, p / (offshore_limit * 2.0) + .5, 0.0).r : -7.0;
	}
	vec2 grid = (p-terrain_origin)/terrain_cell;
	ivec2 cell = ivec2(floor(grid));
	vec2 f = fract(grid);
	float b = unpack_height(texelFetch(seabed,cell+ivec2(1,0),0).rg);
	float c = unpack_height(texelFetch(seabed,cell+ivec2(0,1),0).rg);
	if (f.x+f.y<1.0) {
		float a = unpack_height(texelFetch(seabed,cell,0).rg);
		return a + f.x*(b-a) + f.y*(c-a);
	}
	float d = unpack_height(texelFetch(seabed,cell+ivec2(1,1),0).rg);
	return d+(1.0-f.x)*(c-d)+(1.0-f.y)*(b-d);
}

vec3 surf_state(vec2 p) {
	vec2 uv=((p-surf_origin)/surf_cell+.5)/surf_count;
	return textureLod(surf_field,uv,0.0).rgb;
}

float optical_water_depth(vec2 p, vec2 coastal_point, float local_depth) {
	// Continue the continental shelf past the edge of the editable sand mesh.
	// The swash grid still controls where water can physically cover the sand.
	if (offshore_enabled) { return local_depth; }
	float offshore = max(-4.1-coastal_point.y,0.0);
	// A broad, shallow sand bank brightens the water well beyond the surf.
	float front = offshore*(.063+.057*smoothstep(26.0,76.0,offshore));
	float sides = .14*max(abs(p.x)-128.,0.);
	float rear = .22*max(p.y-83.0,0.0);
	float shelf = length(vec3(front,sides,rear));
	float use_local_bed = smoothstep(-32.0,-9.0,coastal_point.y)
		*(1.0-smoothstep(132.0,159.5,abs(p.x)))*(1.0-smoothstep(88.0,103.0,p.y));
	return mix(shelf,local_depth,use_local_bed);
}

// Two linearly filtered samples reconstruct a cubic B-spline across the
// physical transects. This removes the corners of the linear interpolation.
vec2 shore_profile(float x) {
	float column=clamp((x-surf_origin.x)/surf_cell.x,0.0,surf_count.x-1.0);
	float cell=floor(column);
	float f=fract(column);
	float i=1.0-f;
	float a=i*i*i/6.0;
	float b=(3.0*f*f*f-6.0*f*f+4.0)/6.0;
	float d=f*f*f/6.0;
	float g=a+b;
	float k=1.0-g;
	float x0=(cell-.5+b/g)/surf_count.x;
	float x1=(cell+1.5+d/k)/surf_count.x;
	return g*textureLod(edge_field,vec2(x0,.5),0.0).rg
		+k*textureLod(edge_field,vec2(x1,.5),0.0).rg;
}

float lapping_offset(float x) {
	return .125*sin(x*1.19+simulation_time*.86)+.052*sin(x*2.83-simulation_time*1.19);
}

void vertex() {
	vec2 p=VERTEX.xz;
#ifdef SWASH_FILM
	vec2 edge=shore_profile(p.x);
	p.y+=shore_offset(p.x)+edge.x+lapping_offset(p.x);
	VERTEX.z=p.y;
	vec3 flow=surf_state(surf_coordinates(p));
	float bed=terrain_height(p);
	// Lift the carrier a few centimeters so the rasterized triangles do not
	// intersect the sand before the fragment can resolve the soft wet edge.
	VERTEX.y+=max(flow.x+.055,bed+.125)-1.72;
	VERTEX.y+=wading_displacement(p, max(flow.x-bed, 0.0));
#else
	float meters=distance(CAMERA_POSITION_WORLD.xz,p);
	float open_sea=1.72 + swell(p)*(1.0-smoothstep(31.0,105.0,meters));
	float level=open_sea;
	vec2 coastal_point=surf_coordinates(p);
	float coast=surf_weight(coastal_point);
	if (coast>.001) {
		level=mix(open_sea,surf_state(coastal_point).x,coast);
	}
	if (ripple_active) {
		float depth=level-terrain_height(p);
		level+=local_ripple(p)*smoothstep(0.018,0.24,depth);
	}
	if (wading_active) {
		level += wading_displacement(p, level-terrain_height(p));
	}
	VERTEX.y+=level-1.72;
#endif
	water_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}

float hash_cell(vec2 p) {
	vec3 q=fract(p.xyx*vec3(.1031,.11369,.13787));
	q+=dot(q,q.yzx+19.19);
	return fract((q.x+q.y)*q.z);
}

float foam_noise(vec2 p) {
	vec2 i=floor(p);
	vec2 f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash_cell(i),hash_cell(i+vec2(1.,0.)),f.x),
		mix(hash_cell(i+vec2(0.,1.)),hash_cell(i+1.),f.x),f.y);
}

vec2 noise_gradient(vec2 p) {
	vec2 i=floor(p);
	vec2 f=fract(p);
	vec2 u=f*f*(3.0-2.0*f);
	vec2 du=6.0*f*(1.0-f);
	float a=hash_cell(i);
	float b=hash_cell(i+vec2(1.,0.));
	float c=hash_cell(i+vec2(0.,1.));
	float d=hash_cell(i+1.);
	return du*vec2(mix(b-a,d-c,u.y),mix(c-a,d-b,u.x));
}

vec3 coast_reflection(vec3 point, vec3 reflected, vec2 slope, mat3 camera_basis, vec3 sky) {
	if (!reflection_visible || reflected.y < -.06) { return sky; }
	vec4 clip = reflection_projection * vec4(point.x, 1.72, point.z, 1.0);
	if (clip.w <= .01) { return sky; }
	vec2 uv = clip.xy / clip.w * vec2(.5, -.5) + .5;
	vec2 warp = (camera_basis * vec3(slope.x, 0.0, slope.y)).xy;
	uv += clamp(warp * .105, vec2(-.055), vec2(.055));
	vec2 margin = min(uv, 1.0 - uv);
	float visible = smoothstep(.006, .085, min(margin.x, margin.y));
	visible *= smoothstep(-.06, .05, reflected.y);
	return mix(sky, texture(reflection_image, uv).rgb, visible * .96);
}

// Both surface materials use the same boundary. Transmission is already
// faded out before it, so the opaque offshore surface meets the lens seamlessly.
bool shallow_lens(float depth, float meters) {
	return depth < 2.10 && meters < 32.0;
}

#ifdef COAST_REFRACTION
uniform sampler2D coast_screen : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D coast_depth : hint_depth_texture, filter_nearest, repeat_disable;

vec3 coastal_view_point(vec2 uv, mat4 inverse_projection) {
	float z = texture(coast_depth, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 clip = vec3(uv, z) * 2.0 - 1.0;
#else
	vec3 clip = vec3(uv * 2.0 - 1.0, z);
#endif
	vec4 view = inverse_projection * vec4(clip, 1.0);
	return view.xyz / max(abs(view.w), .00001);
}
#endif

void fragment() {
	vec2 p=water_pos.xz;
	float water_meters=distance(CAMERA_POSITION_WORLD,water_pos);
#ifdef SHALLOW_LENS
	if (water_meters >= 32.0) { discard; }
#endif
	float floor_y=terrain_height(p);
	float depth=water_pos.y-floor_y;
#ifndef SWASH_FILM
	if (depth<0.028) { discard; }
#endif

	vec2 coastal_point=surf_coordinates(p);
	float coast=surf_weight(coastal_point);
	vec2 edge=vec2(0.);
	bool in_swash=coast>.94 && coastal_point.y>surf_full_weight.y;
	if (in_swash) {
		edge=shore_profile(p.x);
	}
	float from_edge=edge.x+lapping_offset(p.x)-coastal_point.y;
	vec3 flow=vec3(0.);
#ifdef SWASH_FILM
	float feather=max(.065,fwidth(from_edge)*1.15);
	if (!in_swash || from_edge < -feather || from_edge > 5.2) { discard; }
	float shore_alpha=smoothstep(-feather,.40+feather,from_edge)
		*(1.0-smoothstep(3.0,5.2,from_edge))*smoothstep(.94,.982,coast);
	if (shore_alpha<.002) { discard; }
	flow=surf_state(coastal_point);
	float incoming=smoothstep(.04,1.2,edge.y);
	float film_depth=max(.005,from_edge*mix(.073,.115,incoming));
	depth=mix(film_depth,max(.028,flow.x-floor_y),smoothstep(.76,2.9,from_edge));
#else
	// Hand off the thinnest part to the translucent shoreline mesh.
	if (in_swash && from_edge < mix(-.10,1.10,smoothstep(.982,.994,coast))) { discard; }
#endif
#ifndef SWASH_FILM
#ifdef SHALLOW_LENS
	if (!shallow_lens(depth, water_meters)) { discard; }
#else
	if (FRONT_FACING && shallow_lens(depth, water_meters)) { discard; }
#endif
#endif
	float footprint=length(fwidth(p));
	float swell_weight=mix(1.0,.08+.17*smoothstep(.10,1.5,depth),coast);
	float visible_swell=(1.0-smoothstep(35.0,107.0,water_meters))*(1.0-smoothstep(.17,.72,footprint));
	vec2 slope=vec2(0.);
	if (visible_swell>.002) { slope=wave_slope(p)*swell_weight*visible_swell; }
	if (coast>.002) {
#ifndef SWASH_FILM
		flow=surf_state(coastal_point);
#endif
		vec2 z_step=vec2(0.,.68);
		vec2 x_step=vec2(1.55,0.);
		slope.y+=coast*(surf_state(coastal_point+z_step).x-surf_state(coastal_point-z_step).x)/1.36;
		slope.x+=coast*(surf_state(surf_coordinates(p+x_step)).x-surf_state(surf_coordinates(p-x_step)).x)/3.10;
	}
	if (ripple_active) {
		vec2 ripple_delta=vec2(.6,0.);
		slope+=vec2(local_ripple(p+ripple_delta)-local_ripple(p-ripple_delta),
			local_ripple(p+ripple_delta.yx)-local_ripple(p-ripple_delta.yx))/1.2;
	}
	float stroke_foam = 0.0;
	vec2 treading_offset = p - treading_area.xy;
	if (simulation_time < treading_area.z && water_meters < 24.0 && dot(treading_offset,treading_offset) < 5.5) {
		for (int i = 0; i < 4; i++) {
			vec4 pulse = treading_pulses[i];
			float age = simulation_time - pulse.z;
			if (pulse.z > 0.0 && age >= 0.0 && age < 1.15) {
				vec2 outward = p - pulse.xy;
				float r = length(outward);
				float d = (r - (.12 + .79 * age + pulse.w * .37 * age)) / (.065 + .041 * age);
				float fade = smoothstep(0.0, .09, age) * (1.0 - smoothstep(.24, 1.15, age));
				slope += outward / max(.04, r) * d * exp(-d * d) * fade * (.18 + .13 * pulse.w);
				if (pulse.w > .001 && age < .61 && r < .72) {
					float flecks = smoothstep(.37, .74, foam_noise(p * 22.0 + outward * age * 1.7));
					float edge = exp(-3.4 * d * d) * (1.0 - smoothstep(.28, .61, age));
					stroke_foam = max(stroke_foam, edge * fade * flecks * pulse.w * .48);
				}
			}
		}
	}
	float low_detail=1.0-smoothstep(.075,.32,footprint);
	float high_detail=1.0-smoothstep(.025,.14,footprint);
	float rough_water=smoothstep(.035,.42,depth);
	if (low_detail>.002) {
		float eddies=foam_noise(p*.77-vec2(.12,-.17)*simulation_time);
		vec2 gust=(p+vec2(eddies*.32,eddies*.48));
		slope+=noise_gradient(gust*1.56+vec2(-.39,.81)*simulation_time)*((.145+.14*coastal_rain)*low_detail*rough_water);
		if (high_detail>.002) {
			slope+=noise_gradient(vec2(gust.x*5.9,gust.y*9.1)+vec2(.54,-1.09)*simulation_time)*(.085*high_detail*rough_water);
		}
	}

	float foot_foam = 0.0;
	vec2 wake_distance = p - wading_body.xy;
	if (wading_active && water_meters < 25.0 && depth < 1.8 && dot(wake_distance, wake_distance) < 40.0) {
		vec3 wake = wading_detail(p, depth) * (1.0 - smoothstep(13.0, 25.0, water_meters))
				* (1.0 - smoothstep(1.24, 1.8, depth));
		slope += wake.xy;
		foot_foam = wake.z;
	}
	vec3 n=normalize(vec3(-slope.x,1.,-slope.y));
	vec3 view_dir=normalize(CAMERA_POSITION_WORLD-water_pos);
	float grazing=1.0-max(dot(n,view_dir),0.0);
	vec3 reflected=reflect(-view_dir,n);
	float color_depth=optical_water_depth(p,coastal_point,depth);
	float fresnel=.0204+.9796*pow(clamp(grazing,0.0,1.0),5.0);
	vec3 sky=atmosphere_color(reflected);
	if (FRONT_FACING) {
		sky = coast_reflection(water_pos, reflected, slope, mat3(VIEW_MATRIX), sky);
	}

	vec3 refracted=refract(-view_dir,n,.7502);
	float path=min(color_depth,16.0)/max(.40,-refracted.y);
	float bottom_light=1.0;
	if (color_depth<5.0 && low_detail>.002) {
		vec2 bottom=p+refracted.xz*path;
		float grains=foam_noise(bottom*1.55);
		float sand_ripples=sin(dot(bottom,vec2(.56,3.2))+4.6*grains);
		float bottom_detail=(grains-.50)*.14+sand_ripples*.038;
		vec3 bottom_point = vec3(bottom.x, floor_y, bottom.y);
		float caustic = focused_light(caustic_projection(bottom_point, sun_direction), TIME, footprint);
		float beam = sun_strength * cloud_solar_transmission * exp(-.38 * color_depth)
			* smoothstep(.04,.30,depth);
		bottom_light+=(bottom_detail+caustic*beam*.58)*low_detail*(1.0-smoothstep(3.6,5.0,color_depth));
	}
	float optical_depth=mix(color_depth,path,.37);
	// Clear water absorbs red more quickly than green and blue.
	vec3 transmission=exp(-vec3(1.46,.57,.36)*optical_depth);
	vec3 sand=mix(vec3(.61,.55,.42),vec3(.705,.665,.595),smoothstep(.05,.70,optical_depth))*bottom_light;
	vec3 lagoon=vec3(.082,.51,.57);
	vec3 shelf_blue=vec3(.024,.36,.49);
	vec3 offshore_blue=vec3(.011,.074,.155);
	vec3 forward_scatter=mix(lagoon,shelf_blue,smoothstep(.68,4.8,optical_depth));
	forward_scatter=mix(forward_scatter,offshore_blue,smoothstep(3.0,13.5,optical_depth));
	forward_scatter=mix(forward_scatter,vec3(.090,.185,.21),.55*coastal_rain);
	vec3 water_light=mix(vec3(.15,.24,.39),vec3(1.),daylight);
	water_light+=twilight*vec3(.21,.10,.035);
	water_light*=mix(vec3(.51,.58,.69),vec3(1.),cloud_solar_transmission);
	vec3 seabed_color=(sand*mix(vec3(.68,.79,.91),sun_tint.rgb,.38+sun_strength*.34)*transmission+
		forward_scatter*(1.-transmission))*water_light;
#ifdef COAST_REFRACTION
	float clear_weight = .92 * (1.0 - smoothstep(.52, 1.92, depth))
			* (1.0 - smoothstep(12.0, 30.0, water_meters));
	if (clear_weight > .002) {
		// Shift the visible bottom by a few pixels along the refracted ray.
		// Depth checks keep dry figures and the far bank out of that sample.
		vec2 screen_slope = (mat3(VIEW_MATRIX) * (refracted + view_dir)).xy;
		vec2 offset = screen_slope * (.21 * min(path, 1.8)) / max(1.65, water_meters);
		offset = clamp(offset, -vec2(.018, .026), vec2(.018, .026));
		vec2 selected = clamp(SCREEN_UV - offset, vec2(.002), vec2(.998));
		vec3 original = coastal_view_point(SCREEN_UV, INV_PROJECTION_MATRIX);
		vec3 bent = coastal_view_point(selected, INV_PROJECTION_MATRIX);
		float bent_y = (INV_VIEW_MATRIX * vec4(bent, 1.0)).y;
		if (bent.z > VERTEX.z - .018 || bent_y > water_pos.y + .055) {
			selected = SCREEN_UV;
		}
		float thickness = clamp(VERTEX.z - original.z, 0.0, 7.0);
		float valid = smoothstep(.006, .048, thickness) * (1.0 - smoothstep(3.7, 7.0, thickness));
		vec3 view_through = texture(coast_screen, selected).rgb;
		float optical_path = min(path, thickness + .065);
		vec3 real_transmission = exp(-vec3(.71, .29, .17) * optical_path);
		float scatter = 1.0 - exp(-.48 * optical_path);
		vec3 refracted_bottom = view_through * real_transmission
				+ forward_scatter * scatter * (.75 + .25 * water_light);
		seabed_color = mix(seabed_color, refracted_bottom, clear_weight * valid);
	}
#endif
	vec3 water=mix(seabed_color,sky,fresnel);
	float roughness = mix(.069, .19, smoothstep(.025, .57, footprint)) + coastal_rain * .07;
	float sharp = water_glint(n, view_dir, sun_direction, roughness, .0204);
	float broad = water_glint(n, view_dir, sun_direction, roughness * 2.35, .0204);
	float sunlight=max(dot(n,sun_direction),0.0);
	float solar_energy = smoothstep(-.018,.09,sun_direction.y)
		* mix(.72, 1.5, sun_strength) * cloud_solar_transmission;
	float sun_glint = (sharp + broad * .63) * solar_energy;
	water += sun_tint.rgb * (1.0 - exp(-2.6 * sun_glint)) * .97;
	if (moon_strength>.003) {
		float lunar_glint = water_glint(n, view_dir, moon_direction, roughness * 1.34, .0204);
		water+=MOON_TINT * moon_strength * (1.0 - exp(-lunar_glint * .53));
	}

	float retreat=smoothstep(.12,1.3,-edge.y);
	float edge_band=in_swash ? exp(-max(from_edge,0.0)/mix(.31,.52,retreat)) : 0.0;
	float trailing=flow.y*coast*(1.0-smoothstep(.78,1.54,depth));
	float velocity=flow.z*8.7;
	float foam=0.0;
#ifdef SWASH_FILM
	float lip=0.0;
#endif
	if (coast>.001 && (edge_band>.001 || trailing>.001)) {
		vec2 spores=p*7.2+vec2(simulation_time*.18,-simulation_time*.39-velocity*.43);
		float coarse=foam_noise(spores*.26);
		float grain=foam_noise(spores+vec2(coarse*3.8,coarse*1.7));
		float pores=1.0-smoothstep(.034,.11,abs(grain-.54));
		float flecks=mix(smoothstep(.36,.64,coarse),pores,.55);
		float detail=mix(.51,flecks,1.0-smoothstep(.036,.145,footprint));
		foam=clamp(edge_band*(.41+retreat*.19)*(.59+.41*detail)+trailing*(.10+.70*detail),0.0,.82);
#ifdef SWASH_FILM
		// Small gaps keep the moving lip from looking like a painted line.
		float crest=.22+.115*coarse+.045*incoming;
		float width=mix(.19,.25,retreat);
		float rim=1.0-smoothstep(.035,width,abs(from_edge-crest));
		lip=rim*(.23+.47*detail)*(.58+.35*incoming+.18*retreat);
#endif
	}
	foam*=smoothstep(.027,.062,depth)*coast;
	foam=max(foam,stroke_foam);
#ifdef SWASH_FILM
	foam=max(foam,lip*smoothstep(.008,.027,depth));
#endif
	if (foot_foam > .002) {
		float broken_crest = smoothstep(.32, .70, foam_noise(p * 18.0 + simulation_time * vec2(.11, -.19)));
		foam = max(foam, min(.115, foot_foam * broken_crest));
	}
	vec3 foam_light=mix(vec3(.60,.73,.84),sun_tint.rgb,.40+sunlight*.52);
	foam_light*=mix(.68,1.,cloud_solar_transmission);
	float backlit = pow(max(dot(-view_dir,sun_direction),0.0), 9.0);
	float lit_crest = smoothstep(.08,.48,length(slope)) * (1.0-smoothstep(1.7,8.0,color_depth));
	water += vec3(.075,.42,.36) * backlit * lit_crest * solar_energy * (1.0-fresnel);
	water=mix(water,foam_light*mix(vec3(.19,.30,.49),vec3(.95),daylight),foam);
	vec3 haze=atmosphere_color(normalize(vec3(-view_dir.x,.0,-view_dir.z)));
	ALBEDO=mix(water,haze,1.0-exp(-water_meters*(.0014+coastal_mist*.82)));
#ifndef SWASH_FILM
	if (!FRONT_FACING) {
		vec3 air_ray = refract(-view_dir, -n, 1.333);
		float window = smoothstep(.654,.72, dot(view_dir,-n));
		vec3 underside = mix(vec3(.023,.14,.19), atmosphere_color(air_ray) * vec3(.51,.87,.91),window);
		float beam = pow(max(0.0,dot(air_ray,sun_direction)),31.0) * window;
		underside += sun_tint.rgb * beam * solar_energy * .36;
		ALBEDO = mix(underside * mix(.31, 1.0, daylight), water_fog_color.rgb,
				1.0-exp(-water_fog_density * water_meters));
	}
#endif
#ifdef SWASH_FILM
	ALPHA=shore_alpha;
#endif
}

