shader_type spatial;
render_mode cull_disabled;
#include "res://src/world/look/look_standard_surface.gdshaderinc"
#include "res://src/world/look/look_fade_hole.gdshaderinc"

// The hanging canvas shares a 1.5 x 2.856 m panel across all harbours.
// Work in cloth space so the crest stays attached on both sides and on
// texture variants whose UV axes point in opposite directions.
uniform float look_fade = 1.;
uniform vec4 dye_colour : source_color;
uniform vec4 lining : source_color;
uniform sampler2D emblems : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float device;
uniform float trade = -1.;
uniform bool pennant = false;
uniform bool common_colours = false;
varying vec2 panel;
varying float phase;

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	panel = VERTEX.zy - vec2(.78, 4.76);
	phase = TIME * 1.55 + dot(MODEL_MATRIX[3].xz, vec2(.153, .171));
	// Pin the hoist to the upright. The fly follows a slow, small gust.
	float free_edge = clamp((panel.x + .75) / 1.5, 0., 1.);
	if (trade >= 0.) {
		// The street signs hang from the bar along the top.
		free_edge = clamp((1.428 - panel.y) * .35, 0., 1.);
	}
	float along = panel.x + .75;
	// The first wave travels from the pole to the fly. A quicker ripple
	// catches up at the tip. Signs are suspended along the whole top edge.
	float gust = phase * 1.38 + panel.y * .69 - along * 3.55;
	float ripple = phase * 2.43 - panel.y - along * 7.25;
	float wind = sin(gust) + .42 * sin(ripple);
	float amplitude = pennant ? .19 : .105;
	float bow = amplitude * wind + (pennant ? .16 : .078);
	VERTEX.x += free_edge * bow;
	VERTEX.y += free_edge * (.046 * wind - .075);
	// Tilt the front and reverse normals along the same wave. The narrow
	// hems keep the original edge normals.
	if (abs(NORMAL.x) > .9) {
		float dy = amplitude * free_edge * (.69 * cos(gust) - .42 * cos(ripple));
		float dz = amplitude * free_edge * (-3.55 * cos(gust) - 3.045 * cos(ripple));
		if (trade >= 0.) {
			dy -= bow * .35;
		} else {
			dz += bow / 1.5;
		}
		NORMAL = normalize(vec3(1., -dy, -dz)) * sign(NORMAL.x);
	}
}

// Distances are in metres on the cloth, including the antialiasing width.
float stroke(vec2 p, vec2 a, vec2 b, float start, float end) {
	vec2 ab = b - a;
	float t = clamp(dot(p - a, ab) / dot(ab, ab), 0., 1.);
	return length(p - mix(a, b, t)) - mix(start, end, t);
}

float hare(vec2 p) {
	float d = length(p - vec2(-.115, -.035)) - .148;
	d = min(d, stroke(p, vec2(-.095, -.06), vec2(.17, .06), .113, .091));
	d = min(d, stroke(p, vec2(.16, .04), vec2(.245, .148), .088, .108));
	d = min(d, stroke(p, vec2(.24, .146), vec2(.357, .11), .092, .037));
	d = min(d, stroke(p, vec2(.204, .187), vec2(-.05, .375), .048, .016));
	d = min(d, stroke(p, vec2(.197, .176), vec2(-.154, .233), .045, .011));
	d = min(d, stroke(p, vec2(-.069, -.102), vec2(-.374, -.226), .071, .023));
	d = min(d, stroke(p, vec2(.082, -.012), vec2(.34, -.128), .054, .019));
	d = min(d, length(p - vec2(-.271, .018)) - .064);
	return max(d, .018 - length(p - vec2(.277, .164)));
}

float star(vec2 p) {
	p = abs(p);
	return min(p.x + .31 * p.y - .052, p.y + .42 * p.x - .043);
}

// Eight by four cells, inset and clipped to the individual device. Even the
// smallest mips must never print a neighbouring merchant's emblem.
vec4 embroidery(vec2 p, float index) {
	vec2 cell = vec2(mod(index, 8.), floor(index * .125));
	vec2 uv = vec2(p.x, -p.y) + .5;
	vec4 stitch = texture(emblems, (cell + clamp(uv, vec2(.035), vec2(.965))) / vec2(8., 4.));
	stitch.a *= 1. - smoothstep(.455, .49, max(abs(p.x), abs(p.y)));
	return stitch;
}

void fragment() {
	if (look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) {
		discard;
	}
	vec2 p = panel;
	float folds = sin(p.x * 11.4 + p.y * .94 - phase * 1.41);
	float fine = sin(p.x * 20. + p.y * .34 - phase * 2.3);
	p.y += .02 * folds + .012 * fine;
	bool shop = trade >= 0.;
	float hem = min(.75 - abs(p.x), min(1.428 - panel.y, 1.04 + .50 * abs(p.x) + p.y));
	if (pennant) {
		hem = min(1.428 - abs(panel.y), min(p.x + .75, .48 + .21 * abs(p.y) - p.x));
	} else if (shop) {
		hem = min(.75 - abs(p.x), min(1.428 - panel.y, 1.409 - .58 * abs(p.x) + p.y));
	}
	float aa = clamp(.43 * length(fwidth(p)), .003, .098);
	if (hem < 0.) {
		discard;
	}
	float ribbon = min(abs(hem - .073) - .027, abs(hem - .162) - .009);
	vec2 badge = p - vec2(0., .177);
	if (pennant) {
		badge = (p + vec2(.024, .0)) * vec2(1.74, .572);
	}
	float ring = abs(length(badge) - .457) - .022;
	float chevron = abs(abs(badge.y) - (.987 - .57 * abs(badge.x))) - .029;
	float rays = star(badge + vec2(.0, .682));
	vec2 seal = (badge - vec2(.0, .686)) / .404;
	if (pennant) {
		chevron = abs(abs(p.y) - (1.15 - .47 * max(p.x, 0.))) - .035;
		seal = (p + vec2(.481, .0)) / vec2(.324, .95);
		rays = min(star(badge - vec2(.0, .555)), star(badge + vec2(.0, .555)));
	} else if (shop) {
		// A projecting bracket and two broad faces. Reserve the full field
		// for the product, with the town's seal on the pointed tail.
		badge = (p - vec2(.0, .13)) * vec2(1., .654);
		chevron = abs(abs(badge.y) - (.76 - .29 * abs(p.x))) - .022;
		seal = (p + vec2(.0, .954)) / vec2(.31, .474);
		ring = abs(length(badge) - .544) - .018;
		rays = min(star(badge + vec2(.471, .402)), star(badge - vec2(.471, -.402)));
	}
	float gold = 1. - smoothstep(-aa, aa, min(min(ring, rays),
		min(ribbon, max(chevron, .175 - hem))));
	// The small seal stays on the merchant's tail. A region's own
	// standard reserves its whole central roundel for the local device.
	if (shop) {
		gold = max(gold, embroidery(seal, device).a);
	} else {
		float dart = pennant ? star(seal * .47) : star(badge - vec2(.0, .682));
		gold = max(gold, 1. - smoothstep(-aa, aa, dart));
	}
	vec3 base = mix(lining.rgb, dye_colour.rgb, smoothstep(.065, .36, hem));
	base *= 1. - .38 * smoothstep(.37, 1.35, -p.y);
	vec3 thread = OUTPUT_IS_SRGB ? vec3(.99,.76,.32) : vec3(1.,.56,.096);
	vec3 crest = mix(base, thread, gold);
	float ivory;
	if (shop) {
		float size = trade == 30. ? .974 : 1.128;
		vec4 token = embroidery(badge / size, trade);
		ivory = token.a;
		crest = mix(crest, token.rgb, ivory);
	} else {
		// Neutral company colours, such as the tutorial rescue boat, keep
		// the leaping hare. A voyage bears the arms of its destination.
		ivory = common_colours ? 1. - smoothstep(-aa, aa, hare(badge)) :
			embroidery(badge / .914, device).a;
		crest = mix(crest, vec3(1.,.96,.83), ivory);
	}
	vec3 texel = texture(albedo_texture, UV).rgb;
	float grain = dot(texel, vec3(.25,.54,.21));
	ALBEDO = crest * (.86 + .18 * grain + .15 * folds + .067 * fine);
	ROUGHNESS = .83;
	SPECULAR = .19;
	EMISSION = crest * (.081 + .14 * gold + .27 * ivory);
}
