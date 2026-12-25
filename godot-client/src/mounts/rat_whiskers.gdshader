shader_type spatial;
render_mode cull_disabled, skip_vertex_transform, depth_draw_never, specular_disabled;

uniform float phase;
varying float opacity;
varying float across;

void vertex() {
	float u = clamp(UV.x, 0.0, 1.0);
	float hair = abs(UV.y);
	// A small double twitch fades down each strand towards its root.
	float beat = TIME * 2.34 + phase;
	float sniff = pow(max(0.0, cos(beat)), 6.0) * sin(beat * 5.0 - .53 * u);
	float wave = .004 * sin(beat * 2.0 + hair) + .027 * sniff;
	VERTEX.yz += vec2(.52, 1.0) * wave * u * u;
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec2 direction = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xy;
	vec2 spread = vec2(-direction.y, direction.x) / max(length(direction), .0001);
	float depth = max((PROJECTION_MATRIX * view).w, .0001);
	float pixel = 2.0 * depth / max(VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]), 1.0);
	float radius = .0025 * (1.0 - .86 * u) * length(MODEL_MATRIX[0].xyz);
	// Give a subpixel fibre enough raster coverage, then fade it out.
	across = sign(UV.y);
	float half_width = max(radius, 1.04 * pixel);
	opacity = radius / half_width * smoothstep(.055, .295, radius / pixel);
	VERTEX = view.xyz;
	VERTEX.xy += across * spread * half_width;
	NORMAL = normalize(vec3(spread * .48, 1.0));
}

void fragment() {
	vec3 root = OUTPUT_IS_SRGB ? vec3(.24,.145,.085) : vec3(.047,.019,.008);
	vec3 end = OUTPUT_IS_SRGB ? vec3(.87,.775,.60) : vec3(.73,.56,.32);
	ALBEDO = mix(root, end, smoothstep(.04,.72,UV.x));
	ROUGHNESS = .56;
	ALPHA = opacity * (1.0 - smoothstep(.40,1.0,abs(across))) * (1.0 - smoothstep(.81,1.0,UV.x));
}
