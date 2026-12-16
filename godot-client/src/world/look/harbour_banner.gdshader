shader_type spatial;
render_mode cull_disabled;
#include "res://src/world/look/look_standard_surface.gdshaderinc"
#include "res://src/world/look/look_fade_hole.gdshaderinc"

// The hanging canvas shares a 1.5 x 2.856 m panel across all harbours.
// Work in cloth space so the crest stays attached on both sides and on
// texture variants whose UV axes point in opposite directions.
uniform float look_fade = 1.;
uniform vec4 dye_colour : source_color;
varying vec2 panel;
varying float phase;

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	panel = VERTEX.zy - vec2(.78, 4.76);
	phase = TIME * 1.55 + dot(MODEL_MATRIX[3].xz, vec2(.153, .171));
	// Pin the hoist to the upright. The fly follows a slow, small gust.
	float free_edge = clamp((panel.x + .75) / 1.5, 0., 1.);
	float wind = sin(phase + panel.y * .69) + .42 * sin(phase * 2.07 - panel.y);
	VERTEX.x += free_edge * (.105 * wind + .078);
	VERTEX.y += free_edge * (.046 * wind - .075);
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

void fragment() {
	if (look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) {
		discard;
	}
	vec2 p = panel;
	float folds = sin(p.x * 11.4 + p.y * .94 - phase * 1.41);
	float fine = sin(p.x * 20. + p.y * .34 - phase * 2.3);
	p.y += .02 * folds + .012 * fine;
	float hem = min(.75 - abs(p.x), min(1.428 - panel.y, 1.04 + .50 * abs(p.x) + p.y));
	float aa = clamp(.43 * length(fwidth(p)), .003, .098);
	if (hem < 0.) {
		discard;
	}
	float ribbon = min(abs(hem - .073) - .027, abs(hem - .162) - .009);
	vec2 badge = p - vec2(0., .177);
	float medallion = abs(length(badge) - .457) - .022;
	float rays = min(star(badge - vec2(0., .682)), star(badge + vec2(0., .682)));
	float chevron = abs(abs(p.y - .177) - (.987 - .57 * abs(p.x))) - .029;
	float gold = 1. - smoothstep(-aa, aa, min(min(medallion, rays),
		min(ribbon, max(chevron, .175 - hem))));
	float ivory = 1. - smoothstep(-aa, aa, hare(badge));
	vec3 base = dye_colour.rgb * (1. - .48 * smoothstep(.37, 1.35, -p.y));
	vec3 thread = OUTPUT_IS_SRGB ? vec3(.99,.76,.32) : vec3(1.,.56,.096);
	vec3 crest = mix(mix(base, thread, gold), vec3(1.,.94,.78), ivory);
	vec3 texel = texture(albedo_texture, UV).rgb;
	float grain = dot(texel, vec3(.25,.54,.21));
	ALBEDO = crest * (.91 + .22 * grain + .15 * folds + .067 * fine);
	ROUGHNESS = .83;
	SPECULAR = .19;
	EMISSION = crest * (.073 + .13 * gold + .24 * ivory);
}
