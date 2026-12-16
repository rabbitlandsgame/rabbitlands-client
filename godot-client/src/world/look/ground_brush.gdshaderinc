float lightness(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

vec3 tone(vec3 c, float value) {
	return c * (value / max(lightness(c), 0.018));
}

float dye(vec2 p) {
	vec3 n = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	n += dot(n, n.zyx + 33.33);
	return fract((n.x + n.y) * n.z);
}

float brush(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f *= f * (3.0 - 2.0 * f);
	return mix(mix(dye(i), dye(i + vec2(1., 0.)), f.x),
		mix(dye(i + vec2(0., 1.)), dye(i + 1.), f.x), f.y);
}

// Retain the highlights and cracks painted into the source tile when
// changing its hue. Compare against its own, broader brush strokes so a
// bright beach and a shaded grass tile keep similar local contrast.
float brush_detail(vec3 paint, vec3 wide) {
	return clamp((.045 + lightness(paint)) / (.045 + lightness(wide)) - 1., -.49, .54);
}
