// Teeth, gums and tongue carry linear vertex colors on both talking LODs.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://src/actors/rl_head/rl_head_instance.gdshaderinc"

uniform float roughness_value : hint_range(0.0, 1.0) = 0.4;
uniform float specular_value : hint_range(0.0, 1.0) = 0.4;

void fragment() {
	// The lip seam can expose a sliver of enamel even at rest. The closed
	// mouth receives only warm bounced light. Fade reflections with it.
	float opening = clamp(lid_closure.w, 0.0, 1.0);
	vec3 light = mix(vec3(0.037, 0.012, 0.013), vec3(0.52, 0.47, 0.43), opening);
	ALBEDO = COLOR.rgb * light;
	ROUGHNESS = mix(0.96, roughness_value, opening);
	SPECULAR = specular_value * opening;
}
