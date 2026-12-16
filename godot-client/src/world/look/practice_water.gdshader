shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://src/world/look/trail_horizon.gdshaderinc"
#include "res://src/world/look/ground_brush.gdshaderinc"

uniform sampler2D field : filter_linear_mipmap, repeat_disable;
uniform vec4 bounds;
uniform vec4 tint : source_color;
uniform bool lagoon;
varying vec2 point;

void vertex() {
	if (lagoon) {
		// Only the submerged slab beneath the practice courtyards.
		vec2 centre = vec2(.5, -.5) / bounds.zw;
		VERTEX.xz = (VERTEX.xz - centre) * 2.7 + centre;
	}
	point = vec2(VERTEX.x, -VERTEX.z);
}

void fragment() {
	vec2 local = point - bounds.xy;
	vec2 limits = vec2(1.0) / bounds.zw;
	float outside = length(max(vec2(0.), max(-local, local - limits)));
	vec4 mask = texture(field, local * bounds.zw);
	float wash = brush(point * .058);
	float noise = brush(point * .32 + wash);
	float drift = sin(dot(point,vec2(.41,.79)) + 1.5 * wash + TIME * .42);
	float undulation = sin(dot(point,vec2(-.63,.41)) + 3. * noise - TIME * .51);
	float sea = smoothstep(0., 1.12, mask.r) * (1. - smoothstep(.01, 1., outside));
	float lip = sea + .06 * drift + .07 * undulation;
	float foam = smoothstep(.57, .95, lip + .09 * noise);
	float return_wave = 1. - smoothstep(.015, .054, abs(lip - .49));
	float crest = sin(3.63 * point.y + .83 * point.x + TIME * .68 + 2.57 * drift + 3.94 * undulation + 3. * noise);
	float glaze = smoothstep(.70, 1.0, crest) * smoothstep(.38,.78,noise + .23 * undulation);
	float light = OUTPUT_IS_SRGB ? .35 : .15;
	vec3 blue = mix(0.64 * tint.rgb, tone(tint.rgb, light), .47);
	vec3 shallow = mix(tone(tint.rgb, 1.65 * light), vec3(.20,.66,.53), .34);
	vec3 water = mix(blue, shallow, clamp(.12+.84*sea+.41*(wash-.5)+.18*noise,0.,1.));
	water *= 1. - mask.a * .52;
	float white = .092*glaze + (.42*foam+.13*return_wave)*(.48 + .52*noise);
	vec4 mist = trail_mist(point,bounds,noise,mask.r);
	float distance_haze = smoothstep(0., 67., outside);
	float fade = mix(mist.a*.36,1.,distance_haze);
	ALBEDO = (1.0-fade) * mix(water, vec3(.86,.99,.86),white);
	EMISSION = fade*mist.rgb + .10*water*(1.-fade);
	NORMAL_MAP = vec3(.5 + .065*drift, .5 + .047*undulation, 1.);
	NORMAL_MAP_DEPTH = .65;
	ROUGHNESS = .33;
	SPECULAR = .17;
}
