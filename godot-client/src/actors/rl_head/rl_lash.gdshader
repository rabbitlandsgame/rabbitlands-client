// RL head eyelashes: blended cards, near-black brown with a trace of the
// actor's hair colour. lash.png carries the strands' coverage in A; without it
// the cards are drawn solid, which reads as a lash line.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://src/actors/rl_head/rl_head_instance.gdshaderinc"

uniform sampler2D strand_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform bool has_texture = false;
// Lashes are near-black brown with a trace of the hair colour.
uniform float hair_share : hint_range(0.0, 1.0) = 0.12;
uniform vec3 lash_base : source_color = vec3(0.06, 0.042, 0.034);
// MPFB's lash cards are thick; their coverage is thinned by this (per quality).
uniform float opacity : hint_range(0.0, 1.0) = 0.7;

void fragment() {
	vec4 strands = has_texture ? texture(strand_texture, UV) : vec4(1.0);
	ALBEDO = mix(lash_base, hair_color.rgb, hair_share) * mix(vec3(1.0), strands.rgb, 0.5);
	// These fine strands are thinner than a pixel even on many close-ups.
	// Preserve filtered coverage against both the lid and the eye, including
	// in previews without MSAA. Opaque depth still hides the far eye.
	ALPHA = smoothstep(0.05, 0.90, strands.a) * min(1.0, opacity * 1.24);
	ROUGHNESS = 0.6;
	SPECULAR = 0.25;
}
