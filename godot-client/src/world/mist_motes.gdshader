shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform float daylight;
uniform float strength;
varying float brightness;
varying vec3 light_color;

// A fixed seed per instance keeps the drift independent of update rate.
float random_value(float n) {
	return fract(sin(n * 47.513) * 821.72);
}

void vertex() {
	float id = float(INSTANCE_ID) + 1.0;
	float seed = random_value(id);
	float t = TIME * (0.65 + seed * 0.35) + id * 2.4;
	vec2 field = vec2(random_value(id + 93.0), random_value(id + 327.0)) * 24.0;
	field += vec2(sin(t) + sin(t * 0.47), cos(t * 0.68)) * 0.53;
	// Wrap beyond the feathered boundary. The focus can move and even
	// teleport without dragging the motes along with the player.
	vec2 offset = mod(field - MODEL_MATRIX[3].xz + 12.0, 24.0) - 12.0;
	float h = 0.48 + seed * 1.64 + 0.22 * sin(1.2 * t) + 0.11 * cos(3.3 * t);
	vec3 centre = (MODELVIEW_MATRIX * vec4(offset.x, h, offset.y, 1.0)).xyz;
	float pulse = smoothstep(-0.55, 1.0, sin(t * 2.4 + cos(t * 0.87)));
	float extent = mix(0.16, 0.10, daylight) * (0.7 + 0.65 * pulse);
	VERTEX = centre + vec3(VERTEX.xy * extent, 0.0);
	brightness = strength * (1.0 - smoothstep(8.0, 11.8, length(offset)))
		* smoothstep(1.0, 3.5, -centre.z) * (0.10 + 0.72 * pulse);
	vec3 night = mix(vec3(0.37, 0.85, 0.69), vec3(1.0, 0.72, 0.19), step(0.35, seed));
	light_color = mix(night, vec3(1.0, 0.91, 0.58), daylight);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float halo = pow(max(0.0, 1.0 - r), 2.5);
	float spark = 1.0 - smoothstep(0.08, 0.26, r);
	ALBEDO = light_color * (0.54 * halo + 1.6 * spark);
	ALPHA = brightness;
}
