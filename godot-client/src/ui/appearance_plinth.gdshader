// The top surface of the existing preview plinth, in local object space.
// Filter the thin inlaid lines even in the small starting-look preview.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
varying vec3 local;

void vertex() {
	local = VERTEX / 0.78;
}

float line(float value, float width, float pixel) {
	return 1.0 - smoothstep(max(0.0, width - pixel), width + pixel, abs(value));
}

void fragment() {
	vec2 p = local.xz;
	float r = length(p);
	float aa = max(fwidth(r) * 0.60, 0.0001);
	float grain = sin((p.x + p.y) * 19.0 + sin(p.x * 8.0)) * sin(17.0 * p.x - p.y * 14.0);
	vec3 stone = mix(vec3(0.044, 0.060, 0.077), vec3(0.105, 0.122, 0.135), 0.54 + 0.16 * grain);
	float bevel = smoothstep(0.946, 1.0, r);
	float brass = max(line(r - 0.838, 0.009, aa), line(r - 0.965, 0.018, aa));
	// Sixteen compass points on the border.
	float sector = abs(fract(atan(p.y, p.x + 0.00001) * (8.0 / PI) + 0.5) - 0.5);
	float mark = abs(r - 0.899) + 0.28 * sector;
	brass = max(brass, line(mark, 0.046, aa));
	stone *= 1.0 - 0.52 * line(r - 0.80, 0.009, aa);
	// Broad contact under the feet is still visible with shadows disabled.
	vec2 footprint = p * vec2(2.45, 4.2);
	stone *= (1.0 - 0.87 * exp(-dot(footprint, footprint))) * (1.0 - 0.64 * bevel);
	ALBEDO = mix(stone, vec3(0.50, 0.265, 0.078), brass);
	METALLIC = 0.36 * brass;
	ROUGHNESS = 0.84 - 0.35 * brass;
	SPECULAR = 0.22 + 0.12 * brass;
}
