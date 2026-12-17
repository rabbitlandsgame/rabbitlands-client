shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

uniform vec3 backdrop : source_color;
uniform vec3 slate : source_color = vec3(0.205, 0.27, 0.325);
uniform vec3 first = vec3(32.0, 0.0, 0.0);
uniform vec3 second = vec3(32.0, 0.0, 0.0);
varying vec2 point;

void vertex() {
	point = VERTEX.xz;
}

float contact(vec3 foot) {
	float lift = clamp(foot.y, 0.0, 1.0);
	vec2 delta = (point - foot.xz + vec2(0.045, 0.08)) * vec2(1.0, 1.32);
	return exp2(-dot(delta, delta) * (6.5 - 3.0 * lift)) * (0.82 - 0.65 * lift);
}

void fragment() {
	// A soft pool of light grounds the feet. Its fade hides the edge of
	// the stage even in a tall window or an overhead view of a large cast.
	vec2 spot = (point - vec2(0.0, -0.7)) * vec2(0.22, 0.20);
	float pool = exp2(-dot(spot, spot));
	float shadows = max(contact(first), contact(second));
	ALBEDO = mix(backdrop, slate, pool) * (1.0 - shadows);
}
