shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://src/world/look/look_fade_hole.gdshaderinc"
#include "res://src/world/look/ground_brush.gdshaderinc"

// The static pieces in a lesson are grouped by finish, including the
// paired gate posts. They keep their own meshes and actor interaction.
uniform int finish;
const int GATE = 0;
const int WAYSTONE = 1;
const int PLINTH = 2;
const int WATER = 3;
const int IRON = 4;
const int COAL = 5;
uniform sampler2D rock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 enamel : source_color;
uniform vec4 gilding : source_color;
uniform float look_fade = 1.;
varying vec3 raw;
varying vec3 point;
varying vec3 face;

void vertex() {
	raw = VERTEX;
	point = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	face = NORMAL;
}

float stroke(float value, float width, float aa) {
	return 1. - smoothstep(width - aa, width + aa, abs(value));
}

void fragment() {
	if (look_fade_open > 0. && look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) {
		discard;
	}
	float grey = OUTPUT_IS_SRGB ? .34 : .16;
	vec3 gold = tone(gilding.rgb, grey * 1.84);
	vec3 blue = tone(enamel.rgb, grey * .57);
	vec3 n = abs(face);
	vec2 p = vec2(n.x > n.z ? point.z : point.x, point.y);
	if (n.y > .68) {
		p = point.xz;
	}
	float grain = brush(p * 5.6) - .5;
	float cloud = brush(p * 1.6);
	float level = point.y;
	float aa = clamp(.47 * length(fwidth(point)), .003, .083);
	vec3 stone = texture(rock, p / 3.8).rgb;
	vec3 base = mix(stone, mix(gold, blue, .27), .37) * (.7 + .44 * cloud + .32 * grain);
	vec3 colour = base;
	vec3 light = vec3(0.);
	float shine = 0.;
	if (finish == WAYSTONE) {
		// The six faces of the floating return stone are centred over
		// the same (60,55) interaction in each of the four courts.
		vec2 q = raw.xz - vec2(60., -55.);
		float height = clamp((raw.y - 1.8) / 2.8, 0., 1.);
		float facet = abs(fract(atan(q.y, q.x + .00001) * (3. / PI)) - .5);
		float beat = .61 + .28 * sin(TIME * 1.75 + 4. * height);
		float glow = smoothstep(.04, .76, cloud + .25 * grain);
		float rune = facet * .83 + abs(height - .41) * 1.65;
		float line = stroke(rune - .26, .026, aa * .79);
		float gem = 1. - smoothstep(.095, .128 + aa * .58, rune);
		float cap = max(stroke(height - .084, .072, aa * .4), stroke(height - .93, .051, aa * .4));
		float wire = max(stroke(height - .2, .013, aa * .4), stroke(height - .826, .014, aa * .4));
		float seam = smoothstep(.425 - aa * .7, .498, facet) * .74;
		shine = max(cap, max(wire, seam));
		vec3 deep = mix(blue, vec3(.014, .12, .22), .7);
		vec3 wave = mix(vec3(.06, .58, .68), vec3(.42, 1., .86), height);
		colour = mix(deep * (.5 + glow), gold * (.77 + .71 * grain), shine);
		light = wave * ((1. - shine) * (.065 + .29 * glow * beat) + .72 * line + (1. + beat) * gem);
	} else if (finish == GATE || finish == PLINTH) {
		float h = finish == GATE ? (level - 1.46) : (level - .38);
		float edge = finish == GATE ? 3.89 - h : .87 - h;
		float ring = min(h - .39, edge - .19);
		float joints = stroke(fract((h + .34) / .89) - .5, .022, aa);
		float collar = stroke(ring, .22, aa);
		float trim = stroke(abs(ring) - .17, .035, aa);
		float stripe = max(stroke(ring, .038, aa), trim);
		if (finish == PLINTH) {
			collar = stroke(h - .36, .19, aa);
			stripe = stroke(abs(h - .36) - .145, .036, aa);
		}
		colour = mix(base * (1. - .42 * joints), blue * (.84 + .31 * cloud), collar);
		shine = max(stripe, .61 * smoothstep(.9, .98, face.y));
		colour = mix(colour, gold * (.77 + .33 * grain), shine);
		colour *= mix(.51, 1., smoothstep(.0, .37, h));
	} else if (finish == WATER) {
		vec2 q = raw.xz - vec2(60., -105.);
		float rings = sin(length(q) * 17. - 3. * TIME + 2.1 * grain);
		float foam = smoothstep(1.42, 1.88, length(q) + .18 * rings);
		colour = mix(vec3(.05, .32, .37), vec3(.62, .93, .79), .17 * rings + .7 * foam);
		shine = .89;
		light = colour * .19;
	} else {
		// Pale rust seams are visible against the grey iron, the
		// neighbouring coal has cool flecks between the dark planes.
		float vein = abs(brush(p * vec2(2., 4.) + vec2(0., p.x + .51 * cloud)) - .48);
		float raw_edge = (1. - smoothstep(.018, .094, vein)) * smoothstep(.19, .64, cloud);
		vec3 mineral = finish == IRON ? vec3(.81, .41, .15) : vec3(.19, .26, .35);
		colour = mix(stone * (finish == IRON ? .68 : .2), mineral, raw_edge);
		shine = .3 + .65 * raw_edge;
		colour *= smoothstep(.21, 1.07, level) * .71 + .29;
	}
	ALBEDO = colour;
	EMISSION = light * (OUTPUT_IS_SRGB ? .72 : .54);
	ROUGHNESS = .88 - .54 * shine;
	METALLIC = .17 * shine;
	SPECULAR = .19 + .24 * shine;
}
