shader_type spatial;
render_mode cull_disabled;

uniform sampler2D base_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D metallic_roughness : hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec4 base_color : source_color = vec4(1.0);
uniform vec4 rank_color : source_color;
uniform float normal_strength = 0.0;
uniform float roughness = 0.89;
uniform float metallic = 0.0;
uniform float specular = 0.35;
uniform bool use_vertex_color = false;
uniform bool cull_back_faces = false;
uniform bool rare = false;

void fragment() {
	if (cull_back_faces && !FRONT_FACING) { discard; }
	vec3 paint = texture(base_texture, UV).rgb * base_color.rgb;
	vec3 tier = rank_color.rgb;
	// Compatibility samples in sRGB. Approximate linear light for the
	// same shadow and highlight thresholds as Forward+ on lower-end GPUs.
	if (OUTPUT_IS_SRGB) {
		paint *= paint;
		tier *= tier;
	}
	if (use_vertex_color) { paint *= COLOR.rgb; }
	// Keep the light and dark pattern of the original skin. Start in
	// sapphire or amber, then move through the item tier to a pale trim.
	vec3 weights = vec3(0.24, 0.67, 0.09);
	float value = clamp(dot(paint, weights), 0.0, 1.0);
	vec3 shadow = rare ? vec3(2.24, 0.89, 0.06) : vec3(0.14, 0.94, 2.91);
	vec3 body = tier / max(dot(tier, weights), 0.001);
	vec3 dye = mix(shadow, body, smoothstep(0.015, 0.52, value));
	vec3 trim = mix(tier, vec3(1.0), rare ? 0.38 : 0.13);
	vec3 tint = mix(min(value * dye, vec3(1.0)), trim, smoothstep(0.48, 1.0, value));
	// Lift gold out of brown fur. Keep black markings and white highlights.
	if (rare) {
		tint = min(tint + tier * value * (1.0 - value) * 0.48, vec3(1.0));
	}
	// Limit red bleed into blue coats and blue bleed into gold ones.
	float opposite = (rare ? paint.b : paint.r) - paint.g;
	vec3 result = mix(paint, tint, 0.84 + 0.12 * smoothstep(0.0, 0.30, opposite));
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(result) : result;
	// A narrow sheen distinguishes naturally gold or blue species at a distance.
	float edge = 1.0 - abs(dot(NORMAL, VIEW));
	EMISSION = rank_color.rgb * (edge * edge * edge * 0.34);
	vec2 packed_pbr = texture(metallic_roughness, UV).gb;
	ROUGHNESS = roughness * packed_pbr.x;
	METALLIC = metallic * packed_pbr.y;
	SPECULAR = specular;
	if (normal_strength != 0.0) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}
}
