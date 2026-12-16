shader_type spatial;
render_mode cull_disabled;
#include "res://src/world/look/look_standard_surface.gdshaderinc"
#include "res://src/world/look/look_fade_hole.gdshaderinc"

uniform float look_fade = 1.;
uniform vec3 pane_centre;
uniform vec3 pane_radius;
uniform vec4 flame : source_color;
uniform int pane;
varying vec3 local;
varying float phase;

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	local = (VERTEX - pane_centre) / pane_radius;
	phase = dot(MODEL_MATRIX[3].xz, vec2(1.031, .783));
}

// Work in display colour so daylight and the renderer's lighting space
// cannot change which part of the painted pane carries the light.
float glass_mask(vec3 colour) {
	if (pane == 0) {
		return smoothstep(.07, .24, colour.b - colour.g) * smoothstep(.37, .78, colour.b);
	}
	if (pane == 1) {
		return smoothstep(.58, .86, colour.r) * smoothstep(.39, .65, colour.g);
	}
	if (pane == 2) {
		return smoothstep(.06, .27, colour.b - colour.r) * smoothstep(.42, .76, colour.g);
	}
	return smoothstep(.012, .11, colour.g - colour.r) * smoothstep(.35, .63, colour.g);
}

void fragment() {
	if (look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) {
		discard;
	}
	vec3 texel = texture(albedo_texture, UV).rgb;
	vec4 surface = look_standard_surface(UV);
	vec3 panel = abs(local);
	float mask = glass_mask(OUTPUT_IS_SRGB ? texel : sqrt(max(texel, vec3(0.))));
	mask *= 1. - smoothstep(.84, 1.15, max(panel.x, max(panel.y, panel.z)));
	float flicker = .95 + .055 * sin(TIME * 4.17 + phase) + .041 * sin(TIME * 7.91 + phase);
	float wick = pow(max(0., 1. - abs(local.y + .09 + .045 * sin(TIME * 3.15 + phase))), 2.);
	vec3 glow = flame.rgb * (.53 + .68 * wick) + vec3(.33, .26, .16) * wick;
	EMISSION = look_standard_emission(UV) + glow * mask * flicker * (OUTPUT_IS_SRGB ? .61 : 1.24);
	ALBEDO = texel * albedo_color.rgb;
	ROUGHNESS = mix(surface.x, .29, mask);
	METALLIC = mix(surface.y, 0., mask);
	SPECULAR = surface.z;
	if (has_normal_texture) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	if (has_ao) {
		AO = surface.w;
		AO_LIGHT_AFFECT = ao_light_affect;
	}
}
