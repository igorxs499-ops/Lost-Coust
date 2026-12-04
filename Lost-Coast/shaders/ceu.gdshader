shader_type sky;

#include "res://shaders/atmosphere.gdshaderinc"
uniform sampler3D cloud_noise : filter_linear, repeat_enable;
uniform vec3 weather_origin = vec3(0.14, 0.48, 0.72);
uniform int cloud_seed = 4817;
uniform vec4 cloud_profile = vec4(.73, 0., .03, .12);
uniform float weather_seconds = 0.0;

float noise_volume(vec3 p) {
	return textureLod(cloud_noise,p+weather_origin,0.0).r;
}

// Mantém a mesma receita usada pelo cálculo da sombra em CloudField.gd.
uint cell_hash(vec2 cell) {
	uint key=uint(int(cell.x))*73856093u ^ uint(int(cell.y))*19349663u ^ uint(cloud_seed);
	key=(key^(key>>16u))*668265261u;
	return key^(key>>15u);
}

float cumulus_density(vec3 p, float height, float age) {
	vec2 tile=p.xz/2350.;
	vec2 cell=floor(tile);
	uint key=cell_hash(cell);
	// 4 perfis de silhueta x 16 larguras x 16 alturas x 16 inclinações.
	uint model=key&16383u;
	int family=int(model>>12u);
	float width_variant=float(model&15u)/15.;
	float height_variant=float((model>>4u)&15u)/15.;
	float lean_variant=float((model>>8u)&15u)/15.;
	vec3 seed=vec3(float((key>>14u)&63u),float((key>>20u)&63u),float((key>>26u)&63u))/63.;
	// A umidade muda dentro da região que o vento carrega. As nuvens
	// ganham volume e se desfazem mesmo enquanto cruzam o céu.
	float moisture=noise_volume(vec3(cell.x*.29, age,cell.y*.29));
	float life=smoothstep(.31,.68,moisture*.86+cloud_profile.x*.42-seed.z*.18);
	if (life<.003) { return 0.; }
	float top=mix(.40,.98,life)*mix(.66,1.06,height_variant);
	if (family==2) { top*=.68; }
	if (family==3) { top=min(1.,top*1.30); }
	float h=height/top;
	float profile=smoothstep(.01,.12,h)*(1.-smoothstep(.62,1.,h));
	if (profile<.001) { return 0.; }
	vec2 offset=(seed.xy-.5)*.20;
	vec2 local=fract(tile)-.5-offset-vec2(mix(-.11,.11,lean_variant),mix(-.083,.053,seed.x))*height;
	float radius=mix(.20,.345,life)*mix(.73,1.14,width_variant);
	vec2 axes=vec2(1.,mix(.82,1.26,lean_variant));
	if (family==2) { axes*=vec2(.70,1.38); }
	if (family==3) { radius*=mix(.70,1.08,smoothstep(.14,.71,h)); }
	float shape=length(local*axes)/radius;
	if (family==1) {
		vec2 lobe=vec2(mix(-.15,.15,seed.z),mix(.067,.15,seed.y));
		shape=min(shape,length((local-lobe)*axes)/(radius*.77));
	}
	vec3 sample_point=p/vec3(1110.,730.,980.)+vec3(.23,age*.46,.39);
	float lobes=noise_volume(sample_point);
	float edges=noise_volume(p/vec3(430.,420.,415.)+vec3(age*.62,.12,.52));
	float density=smoothstep(.19,.68,1.12-shape+(lobes-.48)*.74+(edges-.50)*.28);
	// Mantém a densidade em zero antes das bordas dos setores procedurais.
	float tile_edge=1.-smoothstep(.42,.50,max(abs(fract(tile).x-.5),abs(fract(tile).y-.5)));
	return density*profile*life*tile_edge;
}

float stratus_density(vec3 p, float h, float age) {
	vec3 q=p/vec3(4400.,860.,3100.)+vec3(.16,age*.30,.52);
	float field=noise_volume(q)*.70+noise_volume(q*vec3(3.,1.2,2.4))*.30;
	return smoothstep(.24,.50,field+.14*cloud_profile.x)
		*smoothstep(0.,.24,h)*(1.-smoothstep(.72,1.,h));
}

float layer_density(vec3 p,float height,int layer,float age) {
	if (layer==0) {
		if (cloud_profile.y<.004) { return cumulus_density(p,height,age); }
		if (cloud_profile.y>.996) { return stratus_density(p,height,age); }
		return mix(cumulus_density(p,height,age),stratus_density(p,height,age),cloud_profile.y);
	}
	if (layer==1) {
		vec3 q=p/vec3(3650.,1900.,2270.)+vec3(.17,age*.42,.42);
		float patches=noise_volume(q)*.70+noise_volume(q*2.40)*.30;
		return smoothstep(.51-cloud_profile.z*.18,.69-cloud_profile.z*.16,patches)
			*sin(height*3.141593);
	}
	// Filamentos altos esticados na direção do vento, com cisalhamento.
	vec2 axes=vec2(dot(p.xz,vec2(.78,.625)),dot(p.xz,vec2(-.625,.78)));
	float region=noise_volume(vec3(axes.x/25900.,.31+age*.13,axes.y/18500.));
	float veil=smoothstep(.39,.66,region);
	vec3 q=vec3(axes.x/15800.,p.y/1550.,axes.y/3450.+region*.39+height*.075+age*.08);
	float fibers=noise_volume(q)*.78+noise_volume(q*vec3(1.65,1.23,1.92)+vec3(.3,age*.16,.14))*.22;
	return smoothstep(.465,.66,fibers)*veil*sin(height*3.141593);
}

vec4 volume_layer(vec3 ray,int layer,float base,float thickness,int steps,float cover,vec2 wind) {
	if (cover<=.001) { return vec4(0.0); }
	float start=base/ray.y;
	float step_size=thickness/(ray.y*float(steps));
	vec3 drift=vec3(-wind.x,0.,-wind.y)*weather_seconds;
	float age=weather_seconds*.015;
	float visibility=layer==2?smoothstep(.105,.38,ray.y):smoothstep(.037,.15,ray.y);
	vec3 scatter=vec3(0.0);
	float transmittance=1.0;
	float optical=layer==0?mix(.0045,.0068,cloud_profile.y):(layer==1?.0034:.00140);
	float forward=pow(max(dot(ray,sun_direction),0.),7.);
	float moon_forward=pow(max(dot(ray,moon_direction),0.),8.);
	vec3 solar=sun_tint.rgb*(.50+forward*.40)*max(sun_strength,twilight*.43);
	vec3 lunar=MOON_TINT*moon_strength*(.043+.20*moon_forward);
	for (int i=0;i<5;i++) {
		if (i>=steps || transmittance<.023) { break; }
		float fraction=(float(i)+.5)/float(steps);
		vec3 p=ray*(start+step_size*(float(i)+.5))+drift;
		float d=layer_density(p,fraction,layer,age)*cover;
		if (d<.003) { continue; }
		float sunshine=exp(-(2.6*d+.45*cloud_profile.y)*(1.-fraction));
		vec3 ambient=mix(vec3(.27,.36,.49),vec3(.69,.76,.84),fraction);
		float gray=dot(ambient,vec3(.26,.57,.17));
		ambient=mix(ambient,gray*vec3(.86,.92,1.),cloud_profile.y*.78);
		vec3 night=mix(vec3(.023,.038,.067),vec3(.073,.103,.166),fraction);
		vec3 light=mix(night,ambient,daylight)+(solar+lunar)*sunshine;
		float path=layer==2?min(step_size,1350.):step_size;
		float absorb=1.0-exp(-path*d*optical);
		scatter+=light*transmittance*absorb;
		transmittance*=1.0-absorb;
	}
	return vec4(scatter*visibility,(1.0-transmittance)*visibility);
}

vec4 clouds(vec3 ray) {
	if (ray.y<.026) { return vec4(0.0); }
	vec4 low=volume_layer(ray,0,mix(760.,550.,cloud_profile.y),mix(890.,510.,cloud_profile.y),5,
		smoothstep(0.,.52,cloud_profile.x),vec2(25.,-11.));
	if (low.a>.978) { return low; }
	vec4 middle=volume_layer(ray,1,2450.,425.,2,cloud_profile.z,vec2(32.,5.));
	vec4 high=volume_layer(ray,2,6400.,445.,2,cloud_profile.w,vec2(43.,34.));
	return low+(1.0-low.a)*(middle+(1.0-middle.a)*high);
}

float star_hash(vec3 cell) {
	vec3 p=fract(cell*vec3(.1031,.11369,.13787));
	p+=dot(p,p.yzx+19.19);
	return fract((p.x+p.y)*p.z);
}

vec3 stars(vec3 ray) {
	vec3 grid=ray*285.0;
	vec3 cell=floor(grid);
	float chance=star_hash(cell);
	float size=mix(.13,.29,smoothstep(.991,1.0,chance));
	float distance_to_star=length(fract(grid)-.5);
	float point=(1.0-smoothstep(size*.4,size,distance_to_star))*smoothstep(.989,.9997,chance);
	return mix(vec3(.62,.74,1.),vec3(.99,.86,.69),star_hash(cell+38.))*point*.92;
}

void sky() {
	vec3 ray=normalize(EYEDIR);
	vec3 atmosphere=atmosphere_color(ray);
	if (AT_CUBEMAP_PASS) {
		COLOR=atmosphere;
		ALPHA=1.0;
	} else {
		vec4 volume=clouds(ray);
		float center=dot(ray,sun_direction);
		float edge=max(fwidth(center),.000002);
		float disk=smoothstep(.999952-edge,.999952+edge,center)*smoothstep(-.015,.014,sun_direction.y);
		float moon_center=dot(ray,moon_direction);
		float moon_edge=max(fwidth(moon_center),.000002);
		float lunar_disk=smoothstep(.999899-moon_edge,.999899+moon_edge,moon_center);
		float night=1.0-smoothstep(.01,.54,daylight);
		vec3 celestial=atmosphere+sun_tint.rgb*disk*2.7;
		celestial+=MOON_TINT*lunar_disk*moon_strength*.96;
		if (night>.0 && ray.y>.03) {
			celestial+=stars(ray)*night*smoothstep(.03,.20,ray.y)*(1.0-lunar_disk);
		}
		COLOR=celestial*(1.0-volume.a)+volume.rgb+MOON_TINT*coast_lightning*.21*volume.a;
		ALPHA=1.0;
	}
}

