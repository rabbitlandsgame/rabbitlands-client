shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

// A second pass on a summoned instance only. Keep the original fur, scales,
// normal maps and animation visible underneath the enamel or aura.
uniform vec4 tint : source_color;
uniform int motif;
varying vec3 local_point;

void vertex() {
	local_point = VERTEX;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float rim = pow(clamp(1.0 - abs(dot(n, normalize(VIEW))), 0.0, 1.0), 2.1);
	float band = local_point.y * 7.0 + local_point.x * 2.7;
	float strength = 0.18 + rim * 0.55;
	vec3 color = tint.rgb;
	if (motif == 0) {
		// Bands of steel and the warm lip of each plate.
		float edge = smoothstep(0.88, 0.98, fract(band * 0.82));
		float sheen = pow(max(dot(n, normalize(vec3(0.4, 0.9, 0.5))), 0.0), 5.0);
		color = mix(color * (0.27 + sheen * 1.35), vec3(0.98, 0.57, 0.13), edge);
		strength = 0.29 + rim * 0.28 + edge * 0.32;
	} else if (motif == 1) {
		// Pulsing, forked blue veins along the Stormmane coat.
		float phase = local_point.x * 14.0 + local_point.z * 9.0;
		float vein = abs(sin(band + sin(phase) + sin(phase * 3.0) * 0.24 - TIME * 1.4));
		float arc = 1.0 - smoothstep(0.015, 0.11, vein);
		strength = 0.1 + rim * 0.52 + arc * 0.62;
		color += vec3(0.54, 0.5, 0.27) * arc;
	} else if (motif == 2) {
		strength = 0.24 + 0.46 * rim + 0.12 * sin(band * 1.45 - TIME * 2.1);
		color *= 0.65 + 0.65 * rim;
	} else if (motif == 3) {
		float sun = max(0.0, n.y * 0.6 + n.z * 0.7);
		color *= 0.47 + 0.65 * sun + rim;
		strength = 0.52 + 0.28 * rim;
	} else if (motif == 5) {
		// Wisps of green light on the Forest Knight's weathered armor.
		float spark = pow(max(0.0, sin(2.8 * band + TIME) * sin(local_point.z * 19.0 - TIME * 0.4)), 8.0);
		strength = 0.1 + 0.5 * rim + 0.5 * spark;
		color = mix(tint.rgb, vec3(1.0, 0.81, 0.36), spark);
	} else {
		float facet = floor(5.0 * (0.45 + 0.55 * cos(band + local_point.z * 11.0 + TIME))) / 5.0;
		color = mix(tint.rgb * 0.55, vec3(0.74, 0.94, 1.0), facet * facet);
		strength = 0.23 + 0.44 * rim + 0.14 * facet;
	}
	ALBEDO = color;
	ALPHA = clamp(strength, 0.0, 0.87);
}
