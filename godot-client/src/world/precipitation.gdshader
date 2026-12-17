shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

// Matches Weather3D.FALLS. Particles still own the wind, velocity, gravity,
// quantity and lifetime. This only shapes the drop or flake around its centre.
uniform int kind;
uniform vec4 tint : source_color;
uniform vec3 direction;
varying float opacity;

void vertex() {
	float seed = fract(float(INSTANCE_ID) * 0.618034);
	float age = INSTANCE_CUSTOM.y;
	float scale = length(MODEL_MATRIX[0].xyz);
	vec3 centre = MODELVIEW_MATRIX[3].xyz;
	vec2 local = VERTEX.xy * scale;
	float flutter = 1.0;
	if (kind == 1 || kind == 4) {
		// Streak along the projected wind rather than standing upright
		// when the drop is blown sideways. Shorten an end-on streak.
		vec3 axis = (VIEW_MATRIX * vec4(normalize(direction), 0.0)).xyz;
		vec2 side = length(axis.xy) < 0.001 ? vec2(1.0, 0.0) : normalize(vec2(-axis.y, axis.x));
		centre += vec3(side * local.x, 0.0) + axis * local.y;
	} else {
		float t = age * (12.0 + 8.0 * seed) + 50.0 * seed;
		vec3 drift = vec3(sin(t), 0.3 * sin(1.7 * t), cos(t * 0.83));
		centre += (mat3(VIEW_MATRIX) * drift) * (0.16 + seed * 0.22);
		float turn = t * (seed - 0.5);
		flutter = 0.42 + 0.58 * abs(cos(1.3 * t));
		local.y *= flutter;
		centre.xy += mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * local;
	}
	VERTEX = centre;
	opacity = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.80, 1.0, age))
		* smoothstep(0.7, 3.6, -centre.z) * (0.54 + 0.46 * flutter);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float mask;
	if (kind == 1 || kind == 4) {
		float edge = 1.0 - smoothstep(0.18, 1.0, abs(q.x));
		mask = edge * smoothstep(0.0, 0.48, UV.y) * (1.0 - smoothstep(0.52, 1.0, UV.y));
	} else if (kind == 2) {
		// Six arms merge into a single soft speck at gameplay distance.
		vec2 p = abs(q);
		float d = min(p.y, abs(p.y * 0.5 - p.x * 0.866));
		float arms = 1.0 - smoothstep(0.0, 0.17, d);
		mask = (0.58 + 0.42 * arms) * (1.0 - smoothstep(0.07, 0.96, length(p)));
	} else {
		mask = 1.0 - smoothstep(0.28, 1.0, abs(q.x) + 0.85 * abs(q.y));
	}
	ALBEDO = tint.rgb;
	ALPHA = mask * tint.a * opacity;
}
