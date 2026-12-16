#include "res://src/world/look/ground_brush.gdshaderinc"
#ifdef DESCENT_FADE
#include "res://src/world/look/look_fade_hole.gdshaderinc"
uniform float look_fade = 1.;
#endif

uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 enamel : source_color;
uniform vec4 bronze : source_color;
uniform vec4 tint : source_color;
uniform vec4 frame;
uniform vec4 entrance;
uniform float height;
uniform float face_depth;
uniform float half_span;
uniform bool rises;
uniform int kind;

varying vec3 spot;
varying vec3 face;

void vertex() {
	vec2 local = (VERTEX.xz - frame.xy) * frame.zw - entrance.xy;
	spot = vec3(dot(local, vec2(-entrance.w, entrance.z)), VERTEX.y, dot(local, entrance.zw));
	face = NORMAL;
}

float edge(float d, float width, float aa) {
	return 1. - smoothstep(width - aa, width + aa, abs(d));
}

void fragment() {
#ifdef DESCENT_FADE
	if (look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) {
		discard;
	}
#endif
	float grey = OUTPUT_IS_SRGB ? .31 : .15;
	float grain = brush(14. * UV);
	float chips = brush(40. * UV);
	float wash = brush(2.3 * UV + .17 * grain);
	float aa = clamp(.42 * length(fwidth(spot)), .006, .07);
	vec3 amber = tone(bronze.rgb, 2.7 * grey);
	vec3 jade = tone(enamel.rgb, 1.5 * grey);
	vec3 light = rises ? mix(amber, vec3(1.), .3) : 1.3 * jade;
	vec3 ray = vec3(0.);
	vec3 base = texture(stone, UV).rgb;
	float relief = brush_detail(base, texture(stone, UV, 3.25).rgb);
	vec3 colour = base * tint.rgb;
	float y = spot.y;
	float x = abs(spot.x);
	float metal = 0.;
	if (height > .0) {
		float along = smoothstep(.15, 2.4, spot.z);
		float lit = 1. - smoothstep(.7, 1.9, x);
		if (kind == 3 && abs(spot.z - face_depth) < .012 && abs(face.y) < .05) {
			// The last step continues through a vaulted arch. Recessed
			// bands diminish towards the light at the turn of the stairs.
			float foot = rises ? 1.35 : -1.42;
			float t = clamp((y - foot) / (height - foot), 0., 1.);
			float curve = length(vec2(x, max(0., y - height + half_span)));
			float rim = half_span - curve;
			float opening = smoothstep(.08, .25, rim);
			float niche = smoothstep(.17, .89, rim);
			float line = edge(rim - .117, .039, aa);
			float deep = edge(rim - .36, .032, aa) + edge(rim - .57, .02, aa);
			float bars = edge(fract(t * 8. + 3. * t * t) - .5, .15, 3. * aa);
			float flights = bars * (1. - smoothstep(.2, .54, t));
			float glow = rises ? t : (1. - t);
			glow = pow(glow, 1.31) * .81 + .19;
			colour = mix(jade * (.5 + grain * .52), vec3(.009, .018, .032), opening);
			metal = line;
			ray = light * (niche * glow * (.085 + .23 * wash + .05 * grain) + .053 * deep * opening
				+ .064 * flights * opening + .025 * line);
		} else if (kind == 1) {
			// Chiselled jambs and a dark, brass-edged stone over the lintel.
			float crown = y - height;
			float strip = min(abs(x - half_span - .09), abs(x - half_span - .37));
			float bevel = min(abs(crown - .086), abs(crown - .47));
			float block = edge(fract(y * 1.57 + .5) - .5, .029, 1.65 * aa);
			float rail = crown > 0. ? bevel : strip;
			float join = crown > 0. ? 0. : block;
			float gem = abs(crown - .265) + .45 * x;
			colour = mix(tone(base, .74 * grey), jade * .45, .49);
			colour *= .42 + .52 * wash + .36 * grain - .4 * join + relief + .27 * (chips - .4);
			metal = max(edge(rail, .039, aa), edge(gem - .164, .038, aa));
			ray = light * (.045 * metal + .032 * lit + .41 * edge(gem, .096, aa));
		} else {
			float pitch = rises ? .476 : .725;
			float lip = edge(fract(spot.z / pitch + .5) - .5, .104, aa / pitch);
			colour = kind == 3 ? .059 * jade : mix(tone(base, 1.1 * grey), jade * .43, .28);
			colour *= (.6 + .37 * grain + .28 * wash + .16 * chips + relief * 1.14)
				* (.4 + .6 * max(0., face.y)) * (1. - .38 * along);
			colour *= .83 + .28 * lip;
			metal = edge(x - .86, .047, aa) * .72;
			ray = light * (lit * along * (.078 + .038 * grain) + .082 * lip * max(0., face.y));
		}
	} else {
		// A damp plinth and a thin vein below the wall carvings carry
		// across the rock spans. Chasm faces fall off into the dark.
		float high = smoothstep(.03, 1.6, y + .31 * wash);
		float shade = smoothstep(-2.36, .42, y);
		float band = edge(y - .46, .135, aa);
		metal = edge(abs(y - .46) - .115, .027, aa) * .52;
		colour = mix(colour, tone(enamel.rgb, lightness(colour)), .25 + .33 * (1. - high));
		colour = mix(colour, jade * .27, band * .77);
		colour *= (.78 + .55 * wash + .25 * grain) * (.47 + .71 * high) * shade;
		ray = .012 * jade * high * wash;
	}
	metal *= smoothstep(.07, .61, .48 * chips + .34 * grain + .18 * wash + .42 * relief);
	ALBEDO = mix(colour, amber * (.54 + .25 * grain + .17 * wash + .38 * relief), metal);
	EMISSION = ray + .028 * amber * metal;
	ROUGHNESS = .94 - .39 * metal;
	SPECULAR = .16 + .21 * metal;
}
