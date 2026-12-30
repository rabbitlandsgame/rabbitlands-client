shader_type spatial;
render_mode cull_disabled;

// Reuse the painted value shapes and texture mips. Each grade has separate
// shadow, body and trim colours so dark fur and pale armour stay distinct.
uniform sampler2D base_texture : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 base_color : source_color = vec4(1.0);
uniform float roughness = 0.89;
uniform float specular = 0.35;
uniform bool rare = false;

void fragment() {
	vec3 paint = texture(base_texture, UV).rgb * base_color.rgb;
	float value = dot(paint, vec3(0.24, 0.67, 0.09));
	float tone = sqrt(value);
	// Cool shadow to verdigris and silver, or oxblood to copper and gold.
	vec3 dark = rare ? vec3(0.26, 0.69, 1.60) : vec3(1.83, 0.27, 0.43);
	vec3 body = rare ? vec3(0.10, 1.54, 1.28) : vec3(2.40, 0.61, 0.115);
	vec3 trim = rare ? vec3(0.78, 1.25, 1.35) : vec3(1.84, 1.12, 0.46);
	vec3 dye = mix(dark, body, smoothstep(0.15, 0.50, tone));
	dye = mix(dye, trim, smoothstep(0.55, 0.87, tone));
	float ink = 1.0 - smoothstep(0.78, 1.0, tone);
	ALBEDO = mix(paint, min(value * dye, vec3(1.0)), 0.77 * ink);
	ROUGHNESS = roughness;
	SPECULAR = specular;
}
