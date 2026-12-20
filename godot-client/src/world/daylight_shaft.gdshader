shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
// The underground's daylight through a sinkhole or burrow hole (underground_scenery.gd
// puts it on Shaft_*): added light, soft at the column's edges and fading upward,
// so it reads as sun in damp air rather than a glass cylinder.
uniform bool painted = false;
varying float height;
varying vec3 radial;
varying vec2 position_xz;

void vertex() {
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	position_xz = VERTEX.xz;
	// Each cone has 28 flat panels. Turn the panel normal by half a
	// segment at either end to join its neighbours without bright seams.
	vec2 n = NORMAL.xz;
	float turn = (UV.x < .01 ? 1.0 : -1.0) * .11196448;
	vec2 edge_normal = n * .99371221 + vec2(-n.y, n.x) * turn;
	radial = MODELVIEW_NORMAL_MATRIX * vec3(edge_normal.x, NORMAL.y, edge_normal.y);
}

void fragment() {
	if (!painted) {
		float facing = abs(dot(normalize(radial), normalize(VIEW)));
		float edge = pow(facing, 2.5);
		float rise = 1.0 - smoothstep(2.0, 15.0, height);
		float foot = smoothstep(-0.4, 1.2, height);
		ALBEDO = vec3(.62, .66, .50) * edge * rise * foot * .45;
	} else {
		float softness = pow(abs(dot(normalize(radial), normalize(VIEW))), 3.1);
		// Daylight broken by the lip of the opening, with a slow drift
		// across it. Leave enough contrast to see figures inside the ray.
		vec2 p = position_xz + height * vec2(.057, -.023);
		float a = dot(p, vec2(2.28, 1.73)) + .23 * sin(TIME * .37 + p.y);
		float b = dot(p, vec2(-4.1, .72)) - .17 * sin(TIME * .26 + p.x);
		float veil = .65 + .18 * sin(a) + .12 * cos(b) + .05 * sin(1.8 * a + 2.1 * b);
		float band = smoothstep(.22, .93, veil);
		float scatter = (.11 + .19 * band) * softness * (1.0 - smoothstep(1.0, 15.0, height));
		vec3 colour = mix(vec3(.57, .72, .74), vec3(.98, .88, .63), band);
		ALBEDO = colour * scatter * smoothstep(.02, 1.85, height);
	}
	// The near and far walls of the shaft both add light. Keep the air
	// around fighters clear and reserve the stronger veil for the opening.
	float haze = mix(.055, .18, smoothstep(2.5, 10.0, height));
	ALBEDO *= haze;
	// Compatibility blends both contributions in sRGB.
	if (OUTPUT_IS_SRGB) {
		ALBEDO = .60 * sqrt(ALBEDO);
	}
}
