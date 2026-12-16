shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://src/world/look/trail_horizon.gdshaderinc"
#include "res://src/world/look/ground_brush.gdshaderinc"

uniform sampler2D original : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field : filter_linear_mipmap, repeat_disable;
uniform vec4 bounds;
uniform sampler2D turf : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D track : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slab : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 base_tint : source_color;
uniform vec4 track_tint : source_color;
uniform vec4 cut_tint : source_color;
uniform vec4 inlay_tint : source_color;
uniform vec4 beyond_tint : source_color;
uniform int kind;
// look_practice.gd::Surface.
const int PAVING = 0;
const int COURT = 1;
const int WOODLAND = 2;
const int MEADOW = 3;
const int MASONRY = 4;
const int CAP = 5;
const int CLIFF = 6;
const int WORKSHOP = 7;

varying vec3 position;
varying vec3 face;

void vertex() {
	// The meadow extends under the treeline beyond the lesson. Its
	// transform is on the slab, not on the walk and court meshes.
	position = kind == MEADOW ? (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz : VERTEX;
	face = NORMAL;
}

void fragment() {
	vec2 p = vec2(position.x, -position.z);
	vec2 local = (p - bounds.xy) * bounds.zw;
	vec4 mask = texture(field, local);
	if (kind == MEADOW) {
		vec2 outside = max(vec2(0.), max(-local, local - 1.)) / bounds.zw;
		mask *= 1. - smoothstep(.0, 1.8, length(outside));
	}
	float wide = brush(p * .057);
	float mid = brush(p * .37 + wide);
	float broken = brush(p * 1.64 + .89 * mid);
	float wash = .53 * wide + .31 * mid + .16 * broken;
	float grey = OUTPUT_IS_SRGB ? .298 : .158;
	float grain = (wash - .5) * .89 + (broken - .5) * .24;
	vec3 base = tone(base_tint.rgb, grey);
	vec3 way = tone(track_tint.rgb, (OUTPUT_IS_SRGB ? 1.26 : 1.38) * grey);
	vec3 dark = tone(cut_tint.rgb, .43 * grey);
	vec3 bright = tone(inlay_tint.rgb, (OUTPUT_IS_SRGB ? 1.81 : 2.32) * grey);
	vec3 colour;
	float polish = 0.;
	if (kind >= MASONRY && kind <= CLIFF) {
		vec3 axis = abs(face);
		vec2 uv = (axis.x > axis.z) ? vec2(p.y, position.y) : vec2(p.x, position.y);
		uv = mix(uv, p, smoothstep(.56, .84, axis.y));
		if (kind == CLIFF) {
			vec3 bank = texture(rock, uv / 5.3).rgb;
			vec2 rock_uv = vec2(p.x + p.y, position.y + .33 * mid) / 5.8;
			vec3 shelf = texture(rock, rock_uv).rgb;
			float high = smoothstep(-1.66, .68, position.y + grain);
			float lichen = smoothstep(.62, .96, axis.y + grain * .28) * smoothstep(.04, .45, high);
			vec3 edge = mix(base, texture(turf, p / 7.6).rgb, .43);
			colour = mix(mix(bank, shelf, .32), tone(beyond_tint.rgb, .69 * grey), .30);
			colour = mix(colour, edge, .58 * lichen);
			colour *= .27 + .56 * high + .38 * grain;
		} else if (kind == MASONRY) {
			vec3 brick = texture(slab, uv / vec2(5.6, 3.45)).rgb;
			float under = 1. - smoothstep(.38, .96, position.y);
			colour = mix(base, brick, .54) * (1.07 + grain - .46 * under);
			colour = mix(colour, dark, .12 + .12 * under);
		} else {
			colour = mix(way, bright, .31) * (.78 + .31 * mid);
			polish = .58;
		}
	} else {
		// Change the stone coursing where the inlaid way crosses a court.
		vec2 diagonal = vec2(p.x + p.y, p.y - p.x) * .707107;
		vec2 patch_uv = diagonal / 8.3;
		vec3 aggregate = texture(turf, patch_uv).rgb;
		vec3 blocks = texture(slab, p / 6.4).rgb;
		// These samples arrive in display space on OpenGL. Preserve
		// the variation in sunlit marble instead of clipping the inlay.
		float contrast = OUTPUT_IS_SRGB ? .315 : .19;
		float relief = clamp(lightness(blocks) / (contrast + lightness(blocks)), .09, .94);
		float stone = OUTPUT_IS_SRGB && kind == COURT ? .244 : .17;
		float value = clamp(lightness(aggregate) / (stone + lightness(aggregate)), .07, .95);
		if (kind == WORKSHOP) {
			// Keep the masonry, brick, lawn and floorboards of each wing.
			// The forge seal crosses from the sunken stone to its raised setts.
			vec3 local_paint = texture(original, UV).rgb;
			colour = mix(local_paint, way, .28) * (.94 + .62 * grain);
		} else if (kind == COURT || kind == PAVING) {
			float lane = smoothstep(.28,.81, mask.r + .15 * grain);
			vec3 stones = base * (.25 + value * 1.26);
			vec3 paving = way * (.22 + relief * 1.32);
			colour = mix(stones, paving, lane);
			colour *= mix(.72, 1.24, wash);
			colour = mix(colour, blocks, .07);
		} else {
			vec3 meadow = tone(kind == MEADOW ? beyond_tint.rgb : base_tint.rgb, grey * .84);
			float ridge = brush_detail(aggregate, texture(turf, patch_uv, 3.6).rgb);
			vec3 growing = mix(meadow * vec3(.86, 1., 1.26), tone(aggregate, grey), .32 + .25 * wide);
			growing *= .43 + 1.05 * value + .82 * ridge + .60 * grain;
			vec2 ruts = p / 5.3 + .025 * vec2(broken, mid);
			vec3 path = texture(track, ruts).rgb;
			float rut = brush_detail(path, texture(track, ruts, 3.3).rgb);
			vec3 lane = mix(way, tone(path, grey * 1.27), .42);
			lane *= .94 + 1.31 * rut + grain * .62 + (relief - .63) * .39;
			float worn = mask.r + .64 * grain - .49 * ridge + .35 * rut;
			float wear = kind == WOODLAND ? smoothstep(.16, .85, worn) : 0.;
			vec3 border = mix(dark, tone(path, grey), .58);
			colour = mix(growing, lane, wear);
			colour = mix(colour, border, .42 * (1. - abs(2. * wear - 1.)));
		}
		float leaf = 1. - smoothstep(.22, .78, length(fwidth(p)));
		float stamp = kind == WOODLAND ? .65 : 1.;
		if (kind == MEADOW) {
			stamp = 0.;
		}
		float glaze = leaf * stamp * (.60 + .31 * mid + .22 * relief + .12 * broken);
		colour = mix(colour, dark * (.62 + .54 * relief), clamp(mask.g * glaze, 0., 1.));
		polish = clamp(mask.b * glaze * 1.2, 0., 1.);
		colour = mix(colour, bright * (.47 + .72 * relief + .10 * mid), polish);
		colour *= 1. - mask.a * vec3(.78, .73, .64);
	}
	// Keep the trunks seated in the ground all the way to the
	// outlying crags. Haze starts beyond the last line of trees.
	vec4 horizon = vec4(bounds.xy - 39., 1. / (1. / bounds.zw + 78.));
	vec4 mist = trail_mist(p, horizon, mid, kind == MEADOW ? 0. : 1.);
	ALBEDO = colour * (1. - mist.a);
	EMISSION = mist.rgb * mist.a;
	ROUGHNESS = .94 - .43 * polish;
	SPECULAR = .13 + .21 * polish;
}
