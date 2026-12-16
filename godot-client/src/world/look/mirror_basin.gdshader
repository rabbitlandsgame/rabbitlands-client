shader_type spatial;
render_mode cull_disabled;
#include "res://src/world/look/look_standard_surface.gdshaderinc"
#include "res://src/world/look/look_fade_hole.gdshaderinc"
#include "res://src/world/look/ground_brush.gdshaderinc"

// The kit's water and coping share one two-sided, opaque surface and one
// atlas. Keep its channels intact on every stone, including the corner posts.
uniform float look_fade = 1.;
varying vec3 local;
varying float top;

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	local = VERTEX;
	top = NORMAL.y;
}

void fragment() {
	if (look_fade_open > 0. && look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) {
		discard;
	}
	vec3 albedo = texture(albedo_texture, UV).rgb * albedo_color.rgb;
	vec4 surface = look_standard_surface(UV);
	float water = smoothstep(.06, .24, albedo.b - albedo.r)
		* (1. - smoothstep(.02, .085, abs(local.y - 1.005))) * smoothstep(.25, .86, top);

	// Underwater dial. Its rays refract with the small ripples, while
	// the shallow turquoise band remains fixed against the stone lip.
	vec2 p = local.xz;
	vec2 rim = abs(p) - vec2(1.82, 2.95);
	float depth = smoothstep(.02, 1.1, .67 - length(max(rim, vec2(0.))) - min(max(rim.x, rim.y), 0.));
	float a = brush(p * 2.08 + vec2(TIME * .28, TIME * .23));
	float b = brush(p.yx * vec2(3.3, 1.9) - vec2(.46, .17) * TIME);
	vec2 q = p + .135 * (vec2(a, b) - .5);
	float radius = length(q);
	float spoke = abs(fract(atan(q.y, q.x + .0001) * 1.90986 + .5) - .5);
	float aa = clamp(length(fwidth(p)) * .45, .009, .18);
	float circle = abs(abs(radius - 1.26) - .12);
	float ray = abs(radius - 1.24) * .52 + spoke;
	float dial = 1. - smoothstep(.025 - aa, .041 + aa,
		min(circle, min(abs(ray - .32), abs(radius - .39))));
	float ripple = sin(9. * q.y + 6. * a + 3. * b + TIME * .8);
	float gleam = smoothstep(.78, .99, ripple) * smoothstep(.64, .94, b * .64 + a * .46);
	vec3 deep = OUTPUT_IS_SRGB ? vec3(.055,.29,.42) : vec3(.016,.109,.18);
	vec3 sky = OUTPUT_IS_SRGB ? vec3(.39,.83,.84) : vec3(.15,.56,.54);
	vec3 lagoon = mix(sky, deep, depth * .88) * (.7 + .56 * a + .22 * b);
	lagoon = mix(lagoon, sky * vec3(1.5,1.,.94), dial * (.19 + .19 * a));
	lagoon += .11 * sky * ripple + .32 * gleam;

	ALBEDO = mix(albedo, lagoon, water);
	ROUGHNESS = mix(surface.x, .27, water);
	METALLIC = mix(surface.y, .035, water);
	SPECULAR = mix(surface.z, .32, water);
	if (has_ao) {
		AO = mix(surface.w, 1., water);
		AO_LIGHT_AFFECT = ao_light_affect;
	}
	if (has_normal_texture) {
		NORMAL_MAP = mix(texture(normal_texture, UV).rgb, vec3(.5 + .064 * (a - .5),
			.5 + .054 * (b - .5), 1.), water);
		NORMAL_MAP_DEPTH = normal_scale;
	}
	EMISSION = .024 * lagoon * water;
}
