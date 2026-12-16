shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://src/world/look/ground_brush.gdshaderinc"
#include "res://src/world/look/look_fade_hole.gdshaderinc"

uniform vec4 glow : source_color;
uniform bool burrow;
uniform bool rock;
uniform bool square;

// A few drifting motes catching light inside the opening. Fade out the
// smallest ones at a distance and close the loop before they wrap.
float dust(vec2 p, float tick, float pixel) {
	vec2 a = vec2(p.x * 4. + .18 * sin(3. * p.y + tick), p.y * 4. - tick * .33);
	vec2 row = floor(a);
	float seed = dye(row);
	float d = distance(fract(a), vec2(.27 + seed * .45, .24 + .47 * dye(row + 1.)));
	float point = 1. - smoothstep(.024, .086 + .65 * pixel, d);
	return point * smoothstep(.54, .89, seed) * (.52 + .48 * sin(tick * 1.9 + 63. * seed))
		* (1. - smoothstep(.1, .32, pixel));
}

void fragment() {
	if (look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) {
		discard;
	}
	vec2 p = vec2(2. * UV.x - 1., 1. - UV.y);
	float tick = TIME * .76;
	float pixel = length(fwidth(p)) * 3.;
	float slate = brush(vec2(p.x, p.y * 1.26) * 7.1);
	float billow = brush(p * vec2(2.7,4.6) + vec2(.05,-.088) * tick);
	float arch = length(vec2(p.x, max(0., (p.y - .44) * 1.86)));
	if (square) {
		arch = max(abs(p.x), p.y);
	}
	float silhouette = (burrow ? .86 : .95) - arch + .075 * (slate - .5);
	float alpha = smoothstep(.015, burrow ? .19 : .135, silhouette) * smoothstep(0., .11, p.y);
	float under = smoothstep(.1, .74, silhouette) * (1. - smoothstep(.42, .95, p.y));
	float foot = smoothstep(.06, .31, p.y) * (1. - smoothstep(.34, .81, p.y));
	float mist = pow(max(0., 1. - abs(p.y - .27 + .09 * billow)), 7.);
	float glint = dust(p + billow * .023, tick, pixel);
	float trace = smoothstep(.04, .2, silhouette) * (1. - smoothstep(.21, .45, silhouette));
	float edge = (slate + .32 * billow) * trace * (.086 + .18 * foot);
	vec3 dark = OUTPUT_IS_SRGB ? vec3(.075, .072, .097) : vec3(.009, .009, .017);
	vec3 light = glow.rgb * (OUTPUT_IS_SRGB ? .81 : .53);
	vec3 colour = dark * (.32 + 1.2 * billow + .65 * slate);
	colour += light * (edge + under * (.05 + mist * (.15 + .67 * billow)));
	colour += (glow.rgb + vec3(.26)) * glint;
	ALBEDO = colour;
	ALPHA = (rock ? .90 : 1.) * alpha * mix(.86, .995, smoothstep(.06, .45, silhouette))
		* (1. - smoothstep(75., 109., -VERTEX.z));
}
