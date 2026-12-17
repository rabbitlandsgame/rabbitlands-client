shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

uniform bool radial = false;
uniform bool soft_edges = true;
uniform float intensity = 1.0;
uniform vec4 tint : source_color = vec4(1.0);

// A saturated body supplies contrast on snow; the separate additive pass
// retains the familiar light on darker terrain. This is review option A.
void fragment() {
	float radius = radial ? length(UV * 2.0 - 1.0) * 1.65 : abs(UV.y * 2.0 - 1.0);
	float coverage = 1.0;
	if (soft_edges && radial) {
		// Fade the bright core into its additive halo with zero slope
		// at the boundary, even at the largest spell power.
		float beam = max(0.0, 1.0 - radius * radius);
		coverage = beam * beam * beam;
	} else if (soft_edges) {
		coverage = pow(max(0.0, 1.0 - radius), 0.70);
	}
	vec3 pale = mix(tint.rgb, vec3(1.0), 0.82);
	float core = soft_edges ? (1.0 - smoothstep(0.0, 0.20, radius)) * 0.35 : 0.0;
	// A hot spine inside the two moving strands and a small focus at
	// their tip. Keep the saturated outer body readable on light ground.
	if (soft_edges) {
		core += (1.0 - smoothstep(0.02, radial ? 0.46 : 0.28, radius)) * 0.55;
	}
	ALBEDO = mix(tint.rgb, pale, core);
	ALPHA = min(1.0, coverage * COLOR.a * 0.95 * intensity);
}
