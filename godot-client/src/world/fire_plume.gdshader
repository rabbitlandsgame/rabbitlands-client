shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, blend_mix;

// March only across a fire's local bounds. Looking down into the plume
// reveals the hot centre instead of the edge of a camera-facing sprite.
uniform vec4 flame_color : source_color;
uniform int steps = 12;
varying vec3 entry;
varying float clock;

void vertex() {
	entry = VERTEX;
	clock = TIME + dot(MODEL_MATRIX[3].xz, vec2(0.73, 0.26));
}

// Broad swaying column with two layers of faster rising folds. Keep the
// floor hottest and let the thin tips separate near the top.
float heat(vec3 p) {
	float h = p.y + 0.9;
	float flow = h * 6.0 - clock * 5.6;
	vec2 bend = vec2(sin(flow * 0.71), cos(flow + 0.7 * clock));
	vec2 q = p.xz + h * (0.066 * bend + vec2(0.035, 0.0));
	vec2 curl = sin(q * 12.0 + flow + cos(q.yx * 9.0 - flow * 0.51));
	float tongues = sin(23.0 * q.x + flow * 1.4 + 2.0 * curl.y)
		* cos(17.0 * q.y - flow * 0.76 + 1.6 * curl.x);
	float turbulence = smoothstep(0.0, 0.38, h);
	float plume = length(q + turbulence * curl * (0.038 + 0.036 * h));
	return 1.02 - 0.76 * h - 2.24 * plume + turbulence * tongues * 0.15;
}

void fragment() {
	// The emitter is world-aligned, with one uniform scale per fire kind.
	vec3 ray = -(INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	vec3 far_face = (vec3(0.68, 0.90, 0.68) - sign(ray) * entry)
		/ max(abs(ray), vec3(0.00001));
	float stride = min(far_face.x, min(far_face.y, far_face.z)) / float(steps);
	vec3 point = entry + 0.5 * stride * ray;
	float peak = -1.0;
	float density = 0.0;
	for (int i = 0; i < steps; i++) {
		float sample_heat = heat(point);
		peak = max(peak, sample_heat);
		density += smoothstep(-0.32, 0.44, sample_heat) * stride;
		point += stride * ray;
	}
	float core = smoothstep(0.25, 0.90, peak);
	vec3 edge = flame_color.rgb * flame_color.rgb;
	vec3 body = mix(edge, flame_color.rgb * 1.4, smoothstep(-0.06, 0.41, peak));
	ALBEDO = mix(body, mix(flame_color.rgb, vec3(1.0), 0.62) * 1.8, core);
	ALPHA = clamp(density * 3.8 + smoothstep(0.0, 0.12, peak) * 0.12, 0.0, 1.0);
}
