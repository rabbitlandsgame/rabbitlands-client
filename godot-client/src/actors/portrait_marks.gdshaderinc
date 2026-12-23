// Paint and healed scars in the portrait's bind frame, in mm. X is the
// character's left, Y runs from the eyes down to the mouth (65) and chin
// (113). The same tapered strokes work on the native and fitted heads.
// The renderer interpolates the rest point with the moving triangle.

float rl_stroke(vec2 p, vec2 start, vec2 end, vec2 widths, float aa) {
	vec2 delta = end - start;
	float t = clamp(dot(p - start, delta) / dot(delta, delta), 0.0, 1.0);
	float d = length(p - start - t * delta);
	float half_width = mix(widths.x, widths.y, t);
	return (1.0 - smoothstep(half_width - aa, half_width + aa, d)) * min(1.0, half_width / aa);
}

float rl_dot(vec2 p, vec2 centre, float radius, float aa) {
	return (1.0 - smoothstep(radius - aa, radius + aa, distance(p, centre))) * min(1.0, radius / aa);
}

// Returns paint coverage, recessed scar and pale scar ridge. The two short
// edges of the brow scar stop either side of the lid rather than crossing it.
vec3 rl_marks(vec2 p, float scar, float design, float aa, out vec3 pigment) {
	vec2 q = vec2(abs(p.x), p.y);
	float paint = 0.0;
	float seam = 0.0;
	float rim = 0.0;
	pigment = vec3(0.0);
	if (design > 0.5) {
		// Stagger the stroke ends, feather a few bristles; preserve a clean
		// silhouette once a pixel covers more than a millimetre.
		float grain = (1.0 - smoothstep(0.3, 1.55, aa)) *
			(0.22 * sin(q.x * 3.3 + q.y * 4.1) + 0.12 * cos(q.x * 8.4 - q.y * 1.5));
		q.y += grain + p.x * 0.009;
		if (design < 1.5) {
			pigment = vec3(0.92, 0.354, 0.038);
			paint = max(rl_stroke(q, vec2(49.5, 13.0), vec2(26.0, 23.6), vec2(3.6, 0.75), aa),
				rl_stroke(q, vec2(49.0, 22.0), vec2(32.0, 31.0), vec2(2.9, 0.5), aa));
			paint = max(paint, rl_stroke(q, vec2(48.0, 29.0), vec2(40.0, 34.7), vec2(1.65, 0.28), aa));
		} else if (design < 2.5) {
			pigment = vec3(0.040, 0.070, 0.225);
			paint = rl_stroke(p, vec2(-50.0, 13.0), vec2(-22.0, 35.0), vec2(4.7, 0.55), aa);
			paint = max(paint, rl_stroke(p, vec2(-50.0, 22.0), vec2(-37.5, 32.0), vec2(2.7, 0.55), aa));
			paint = max(paint, rl_dot(p, vec2(-31.0, 37.2), 1.6, aa));
		} else if (design < 3.5) {
			pigment = vec3(0.58, 0.038, 0.018);
			paint = rl_stroke(q, vec2(36.0, 13.0), vec2(32.8, 35.0), vec2(2.6, 0.4), aa);
			paint = max(paint, rl_stroke(q, vec2(43.5, 13.0), vec2(40.5, 26.0), vec2(1.6, 0.48), aa));
			paint = max(paint, rl_stroke(q, vec2(0.0, -31.0), vec2(0.0, -15.0), vec2(3.6, 0.3), aa));
		} else if (design < 4.5) {
			pigment = vec3(0.94, 0.788, 0.53);
			paint = max(rl_dot(q, vec2(28.0, 15.2), 1.1, aa), rl_dot(q, vec2(34.0, 17.0), 1.8, aa));
			paint = max(paint, rl_dot(q, vec2(41.0, 15.8), 2.15, aa));
			paint = max(paint, rl_dot(q, vec2(47.0, 12.3), 1.45, aa));
			paint = max(paint, rl_dot(q, vec2(40.0, 22.8), 1.35, aa));
			paint = max(paint, rl_dot(q, vec2(0.0, -19.0), 2.6, aa));
		} else {
			pigment = vec3(0.027, 0.25, 0.162);
			paint = rl_stroke(p, vec2(27.0, 38.0), vec2(51.0, 14.0), vec2(0.94, 0.38), aa);
			paint = max(paint, rl_stroke(p, vec2(38.0, 26.5), vec2(36.3, 14.0), vec2(2.2, 0.15), aa));
			paint = max(paint, rl_stroke(p, vec2(32.5, 31.6), vec2(28.7, 20.5), vec2(1.85, 0.18), aa));
			paint = max(paint, rl_stroke(p, vec2(42.7, 22.1), vec2(53.0, 21.5), vec2(2.15, 0.25), aa));
			paint = max(paint, rl_stroke(p, vec2(36.4, 28.6), vec2(47.5, 29.8), vec2(1.9, 0.25), aa));
			paint = max(paint, rl_dot(p, vec2(24.0, 41.4), 1.6, aa));
		}
		paint *= 0.9 - 0.18 * abs(grain);
	}
	if (scar > 0.5) {
		vec2 a = vec2(-40.0, -37.0);
		vec2 b = vec2(-48.5, -8.6);
		if (scar > 2.5) {
			a = vec2(-16.0, 13.0);
			b = vec2(14.0, 25.0);
		} else if (scar > 1.5) {
			a = vec2(52.5, 14.0);
			b = vec2(29.0, 56.0);
		}
		vec2 dir = normalize(b-a);
		vec2 perp = vec2(-dir.y, dir.x);
		float u = clamp(dot(p-a, dir) / length(b-a), 0.0, 1.0);
		float spread = 0.12 + 1.05 * (1.0 - abs(u * 2.0 - 1.0));
		vec2 cut = p + perp * (0.30 * sin(u * 13.0) + 0.16 * cos(u * 31.0));
		seam = rl_stroke(cut, a, b, vec2(spread), aa);
		rim = rl_stroke(cut + perp * 0.95, a, b, vec2(spread * 0.82), aa);
		if (scar < 1.5) {
			seam = max(seam, rl_stroke(p, vec2(-50.0, 7.0), vec2(-52.7, 21.0), vec2(0.78, 0.08), aa));
			rim = max(rim, rl_stroke(p, vec2(-49.2, 7.0), vec2(-51.9, 21.0), vec2(0.52, 0.09), aa));
		}
	}
	return vec3(paint, seam, rim);
}

vec3 rl_apply_marks(vec3 skin, vec3 marks, vec3 pigment, float detail) {
	vec3 healed = mix(skin, skin * vec3(0.63, 0.34, 0.30) + vec3(0.028, 0.008, 0.007), marks.y);
	healed = mix(healed, skin * vec3(1.10, 0.90, 0.82) + vec3(0.19, 0.10, 0.08), marks.z * 0.8);
	return mix(healed, pigment * clamp(detail, 0.60, 1.24), marks.x);
}
