// A trail ends in a cliff or lagoon. At a low camera angle its last few
// metres show against the sky even at the near side of a bend. Dissolve
// those banks into the same daylight haze, leaving open ground untouched.
global uniform vec4 rl_trail_haze;

vec4 trail_mist(vec2 point, vec4 bounds, float edge_noise, float coverage) {
	vec2 local = point - bounds.xy;
	vec2 edge = min(local, vec2(1.0) / bounds.zw - local);
	float dist = min(edge.x, edge.y);
	float mist = 1.0 - smoothstep(0.65, 12.0 + edge_noise * 6.0, dist);
	mist *= 1.0 - smoothstep(0.0, 0.43, coverage);
	return vec4(rl_trail_haze.rgb, mist * rl_trail_haze.a);
}
