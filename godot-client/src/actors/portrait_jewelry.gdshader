shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 alloy : source_color;
uniform vec3 stone : source_color;

void fragment() {
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	float gem = COLOR.r;
	vec3 pigment = mix(alloy, stone, gem);
	float edge = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	float glint = pow(max(dot(NORMAL, normalize(vec3(-0.28, 0.64, 0.71))), 0.0), 8.0);
	ALBEDO = pigment;
	ROUGHNESS = mix(0.31, 0.22, gem);
	METALLIC = mix(0.67, 0.08, gem);
	SPECULAR = 0.55;
	EMISSION = pigment * (0.095 + 0.15 * edge + 0.38 * glint);
}
