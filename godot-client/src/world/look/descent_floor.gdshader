shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://src/world/look/ground_brush.gdshaderinc"

uniform sampler2D masonry : filter_linear_mipmap, repeat_disable;
uniform sampler2D plan : filter_nearest, repeat_disable;
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 frame;
uniform vec4 up;
uniform vec4 down;
uniform vec4 enamel : source_color;
uniform vec4 bronze : source_color;
uniform vec4 paving : source_color;
uniform float tiles;
uniform bool boss;

varying vec2 position;

void vertex() {
	position = (VERTEX.xz - frame.xy) * frame.zw;
}

float stripe(float d, float w, float pixel) {
	return 1. - smoothstep(w - pixel, w + pixel, abs(d));
}

// The raised rim of each room is set with successive lozenges. An almond
// and slit pupil pick out the heart of a vault. All distances are fractions
// of the local seal radius, so thin cuts soften as the camera pulls back.
vec2 serpent_seal(vec2 q, float pixel, bool eye) {
	float r = length(q);
	float a = atan(q.y, q.x + .00001);
	float diamond = abs(r - .815) + .066 * abs(fract(a * 3.81972 + .5) * 2. - 1.);
	if (!eye) {
		// Ochre rosettes worn through to bare paving in the antechambers.
		float d = r - .43 + cos(6. * a) * .126;
		float leaf = stripe(d, .039, pixel);
		float rim = max(stripe(r - .82, .026, pixel), stripe(r - .713, .022, pixel));
		float stud = stripe(r - .153, .038, pixel);
		return vec2(.85 * max(stripe(r - .763, .132, pixel),
			1. - smoothstep(.03, .11 + pixel, d)), max(max(stud, leaf), rim));
	}
	float face = stripe(r - .977, .022, pixel);
	face = max(face, stripe(r - .705, .019, pixel));
	face = max(face, stripe(diamond - .066, .012, pixel));
	float rim = stripe(r - .935, .016, pixel);
	float coil = r - .49 - .052 * cos(a * 4. + .4);
	float scales = .035 * abs(fract(a * 4.45634 + .5) * 2. - 1.);
	face = max(face, stripe(abs(coil) - .075, .014, pixel));
	face = max(face, stripe(coil + scales - .028, .01, pixel));
	float inside = stripe(coil, .09, pixel);
	float eye_cut = length(vec2(q.x, abs(q.y) + .25)) - .443;
	face = max(face, stripe(eye_cut, .022, pixel));
	face = max(face, stripe(r - .139, .016, pixel));
	inside = max(inside, 1. - smoothstep(.0, .035 + pixel, eye_cut));
	face = max(face, stripe(abs(q.x) + abs(q.y) * .37, .037, pixel));
	float border = stripe(r - .849, .193, pixel);
	float dark = max(.48 * stripe(r, 1.04, pixel), max(inside, border));
	return vec2(dark, max(face, rim));
}

// Warm ascending light and cool descending light are confined to the
// landing on the room side of the actual flight.
float landing(vec4 gate) {
	vec2 d = position - gate.xy;
	vec2 rel = vec2(dot(d, vec2(-gate.w, gate.z)) * .42, dot(d, gate.zw) * .265);
	return dot(gate.zw, gate.zw) * (1. - smoothstep(.08, 1., length(rel)));
}

void fragment() {
	vec2 cell = position / tiles;
	vec2 uv = cell / vec2(textureSize(plan, 0));
	vec4 tags = floor(texture(plan, uv) * 255. + .5);
	vec3 footprint = textureLod(masonry, uv, 0.).rgb;
	vec3 nearby = textureLod(masonry, uv, 1.52).rgb;
	vec3 wide = textureLod(masonry, uv, 2.66).rgb;
	float open = dot(vec3(footprint.r, nearby.r, wide.r), vec3(.31, .34, .35));
	float way = smoothstep(.1, .85, nearby.g * .54 + wide.g * .46);
	float wash = brush(position * .115);
	float broken = brush(position * 1.73 + wash);
	float wear = brush(position * .62 + broken * .16);
	vec2 cut = UV * .85 + vec2(wash, wear) * .03;
	vec3 cobble = texture(stone, cut).rgb;
	float detail = brush_detail(cobble, texture(stone, cut, 3.3).rgb);
	float gray = OUTPUT_IS_SRGB ? .32 : .14;
	vec3 pale = tone(bronze.rgb, gray * 2.82);
	vec3 jade = tone(enamel.rgb, gray * .72);
	vec3 slab = tone(mix(paving.rgb, cobble, .48), gray);
	slab = mix(slab, tone(enamel.rgb, gray), .22 + .29 * (1. - open));
	slab = mix(slab, mix(pale, slab, .78), way);
	slab *= .76 + .4 * wash + .19 * (wear - .35) + .78 * detail;

	// One centre across every floor quad in a chamber. No UV interpolation
	// across the boundary between rooms or into a passage.
	vec2 relative = .5 * (tags.rg - 128.) + fract(cell);
	float width = max(.004, length(fwidth(cell)) * .39);
	float radius = tags.b * .125;
	float pattern = dye(floor((cell - relative) * 2. + .5));
	bool eye = radius >= (boss ? 3.52 : 2.44);
	if (!eye) {
		radius *= .77 + .16 * pattern;
	}
	vec2 inlay = vec2(0.);
	if (radius > .0 && length(relative) < radius * 1.13) {
		vec2 q = relative / radius;
		inlay = serpent_seal(q, width / radius, eye);
		// A few side rooms have only an empty, eroded setting.
		if (!eye && pattern < .29) {
			inlay = mix(vec2(.72, .23), vec2(.0), smoothstep(.8, .86, length(q)));
			inlay.y = .6 * stripe(length(q) - .75, .032, width / radius);
		}
	}
	if (tags.a == 1. || tags.a == 2.) {
		vec2 doorway = abs(fract(tags.a == 1. ? cell : cell.yx) - .5);
		inlay.x = stripe(doorway.x, .235, width);
		inlay.y = max(stripe(doorway.x - .188, .021, width),
			stripe(doorway.x + .42 * doorway.y - .117, .022, width));
	} else if (tags.a == 3.) {
		float r = length(fract(cell) - .5);
		inlay = max(inlay, vec2(stripe(r - .38, .11, width), stripe(r - .43, .026, width)));
	}
	float scuff = smoothstep(.18, .52, .51 * broken + .3 * wear + .19 * wash + .34 * detail);
	float burnish = clamp(.37 + .52 * scuff + .24 * detail - .22 * wear + .16 * broken, .2, 1.);
	float metal = inlay.y * burnish * (eye || tags.a > 0. ? .92 : .73);
	inlay.x *= .58 + .42 * scuff;
	vec3 colour = mix(slab, jade * (.95 + 1.12 * detail), inlay.x * .92);
	colour = mix(colour, pale * (1. + .49 * detail), metal);
	float bright = landing(up);
	float deep = landing(down);
	float shade = clamp(.23 + .8 * open - .64 * footprint.b - .43 * nearby.b, .19, 1.);
	colour *= mix(vec3(.48,.61,.79), vec3(1.), open);
	ALBEDO = colour * shade;
	EMISSION = (.063 * bright * pale + .32 * deep * jade) * (.84 + detail)
		+ .024 * metal * pale * shade;
	ROUGHNESS = .91 - .31 * metal;
	SPECULAR = .18 + .14 * metal;
}
