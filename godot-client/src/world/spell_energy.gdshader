shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform bool radial = false;
uniform float intensity = 1.0;
uniform int shape = -1;

float srgb_channel_to_linear(float channel) {
	return channel <= 0.04045
		? channel / 12.92
		: pow((channel + 0.055) / 1.055, 2.4);
}

vec3 srgb_to_linear(vec3 color) {
	return vec3(
		srgb_channel_to_linear(color.r),
		srgb_channel_to_linear(color.g),
		srgb_channel_to_linear(color.b));
}

void fragment() {
	float distance_to_edge = radial ? length(UV * 2.0 - 1.0) : abs(UV.y * 2.0 - 1.0);
	float softness = pow(max(0.0, 1.0 - distance_to_edge), radial ? 2.6 : 1.8);
	if (radial) {
		// The flying core and its small trailing motes share one material.
		// All profiles vanish inside the quad, even at the top power tier.
		vec2 q = UV * 2.0 - 1.0;
		vec2 p = abs(q);
		float r = distance_to_edge;
		float halo = 1.0 - smoothstep(0.12, 0.94, r);
		float ray = 1.0 - smoothstep(0.0, 0.065, min(p.x, p.y));
		if (shape == 84) {
			// Ice crystals have six points, including the two horizontal tips.
			float arm = min(p.y, abs(p.y * 0.5 - p.x * 0.8660254));
			softness += halo * (1.0 - smoothstep(0.015, 0.088, arm));
		} else if (shape == 0 || shape == 73) {
			float rim = abs(r - 0.46);
			softness += (1.0 - smoothstep(0.0, 0.08, rim)) * (0.24 + q.y * 0.32);
		} else if (shape == 2) {
			// A compact, scalloped corona over the hotter orange centre.
			float rim = r + 0.056 * sin(17.0 * q.x) * cos(15.0 * q.y);
			softness += 0.43 * (1.0 - smoothstep(0.21, 0.51, rim)) + 0.36 * ray * halo;
		} else if (shape == 10 || shape == 86 || shape == 85) {
			float orbit = abs(length(vec2(q.x + q.y * 0.47, q.y * 1.9)) - 0.59);
			softness += 0.62 * (1.0 - smoothstep(0.0, 0.093, orbit)) * halo;
		} else if (shape == 1 || shape == 83) {
			float diamond = abs(p.x - p.y);
			softness += (0.86 * ray + 0.56 * (1.0 - smoothstep(0.0, 0.09, diamond))) * halo;
		} else {
			softness += 0.56 * ray * halo;
		}
	}
	// COLOR is mesh vertex data, so unlike a `source_color` uniform or texture
	// it has no hint that asks the RenderingDevice path to decode sRGB-authored
	// palette values. Compatibility outputs sRGB and already matched the authored
	// values. Forward+/Mobile output linear light, so decode RGB there only.
	ALBEDO = OUTPUT_IS_SRGB ? COLOR.rgb : srgb_to_linear(COLOR.rgb);
	ALPHA = min(1.0, COLOR.a * softness * intensity);
}
