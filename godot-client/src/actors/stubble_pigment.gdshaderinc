// Filtered, surface-bound pigment. No extra shell, depth competition or cutouts.
#include "res://src/actors/groom_grain.gdshaderinc"

uniform sampler2D stubble_mask : filter_linear_mipmap, repeat_disable;
uniform vec4 stubble_color : source_color = vec4(0.24, 0.10, 0.04, 1.0);
uniform bool stubble_enabled = false;
uniform float stubble_density : hint_range(0.0, 1.0) = 0.6;

float stubble_layer(vec2 cell, vec2 t) {
	float a = mix(groom_seed(cell), groom_seed(cell + vec2(1.0, 0.0)), t.x);
	float b = mix(groom_seed(cell + vec2(0.0, 1.0)), groom_seed(cell + vec2(1.0)), t.x);
	return mix(a, b, t.y);
}

vec3 apply_stubble(vec3 skin, vec2 atlas_uv, vec3 rest) {
	if (!stubble_enabled) { return skin; }
	float coverage = texture(stubble_mask, atlas_uv).r;
	// The mask is painted in atlas space, but its islands stretch across
	// the chin. Sample a consistent follicle spacing in the unposed mesh
	// instead. Interpolate two slices so the grain also wraps the jaw.
	vec3 v = (rest - vec3(0.0, 1.56, 0.0)) * vec3(1660.0, 1420.0, 1660.0);
	v.xy = mat2(vec2(.8, .6), vec2(-.6, .8)) * v.xy;
	vec2 slice = vec2(19.0, 47.0);
	vec2 p = v.xy + floor(v.z) * slice;
	vec2 cell = floor(p);
	vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	float a = stubble_layer(cell, t);
	float b = stubble_layer(cell + slice, t);
	vec3 dx = dFdx(v);
	vec3 dy = dFdy(v);
	float fade = 1.0 - smoothstep(.46, 1.75, sqrt(dot(dx, dx) + dot(dy, dy)));
	float density = .76 + .58 * fade * mix(a, b, smoothstep(.0, 1.0, fract(v.z)));
	vec3 pigment = pigment_linear(stubble_color.rgb) * .64 + skin * .11;
	return mix(skin, pigment, clamp(coverage * stubble_density * density, 0.0, .94));
}
