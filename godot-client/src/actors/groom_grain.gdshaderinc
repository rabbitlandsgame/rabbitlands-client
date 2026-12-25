// Independently spaced groups of strands in the surface's undeformed
// coordinates. Fade each scale before subpixel detail starts to shimmer.
float groom_seed(vec2 cell) {
	vec3 h = fract(vec3(cell.xyx) * vec3(.1031, .1030, .0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z) * 2.0 - 1.0;
}

float groom_grain(vec2 v) {
	vec2 cell = floor(v);
	vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(v));
	float a = mix(groom_seed(cell), groom_seed(cell + vec2(1.0, 0.0)), t.x);
	float b = mix(groom_seed(cell + vec2(0.0, 1.0)), groom_seed(cell + vec2(1.0)), t.x);
	return mix(a, b, t.y) * (1.0 - smoothstep(.38, 1.55, length(fwidth(v))));
}
