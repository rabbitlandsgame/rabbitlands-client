shader_type spatial;
render_mode cull_disabled;

uniform vec4 leather : source_color = vec4(0.47, 0.34, 0.23, 1.0);
uniform int segments = 20;
varying float fitting;
varying float across;
varying float edge;
uniform ivec2 cheek_starts = ivec2(-1);
varying float keeper;
varying float stitch;

void vertex() {
	// Both strip emitters use four unindexed quads per segment. Recover a
	// continuous coordinate across the leather without streaming extra UVs.
	int corner = VERTEX_ID % 6;
	across = (corner == 1 || corner == 2 || corner == 4) ? 1.0 : 0.0;
	edge = float((VERTEX_ID / 6) % 2);
	// One brass binding where the rein meets the halter, one narrow tip
	// at the free end. Each side contains the incoming line plus nine
	// segments through the palm and down beside the thumb.
	int segment = VERTEX_ID / 24;
	int stride = segments + 9;
	int local = segment % stride;
	float along = (corner == 2 || corner >= 4) ? 1.0 : 0.0;
	fitting = 2.0;
	keeper = 2.0;
	stitch = (float(segment) + along) * 3.0;
	if (segment < 2 * stride) {
		if (local == 0) { fitting = along; }
		if (local == stride - 1) { fitting = 1.0 - along; }
	} else {
		int slot = segment - 2 * stride;
		if (slot == cheek_starts.x || slot == cheek_starts.y) { keeper = along; }
	}
}

void fragment() {
	// Burnished bevel and an inset crease, filtered out on distant riders.
	float x = min(across, 1.0 - across);
	float px = max(fwidth(across), 0.0001);
	float detail = (1.0 - smoothstep(0.08, 0.27, px)) * (1.0 - edge);
	float rim = (1.0 - smoothstep(0.0, 0.09 + px, x)) * detail;
	float crease = (1.0 - smoothstep(0.01, 0.04 + px * 0.5, abs(x - 0.14))) * detail;
	float finish = 1.0 - 0.32 * edge - 0.43 * crease + 0.56 * rim;
	// A shallow line of waxed stitches follows the two creases.
	float pitch = max(fwidth(stitch), .001);
	float thread = (1.0 - smoothstep(.16, .36, pitch)) * detail
		* (1.0 - smoothstep(.025, .055 + px, abs(x - .16)))
		* (1.0 - smoothstep(.18, .30 + pitch, abs(fract(stitch) - .5)));
	finish += .87 * thread;
	float footprint = clamp(fwidth(fitting), 0.018, 0.55);
	float band = (1.0 - smoothstep(.49 - footprint, .49 + footprint, fitting))
		* (1.0 - smoothstep(.42, 1.25, px));
	// Rivet and collar at each cheek. Only the collar wraps the edge.
	float pin = length(vec2((keeper - .57) * 1.58, across - .50));
	float pin_width = clamp(fwidth(pin) * .58, .015, .19);
	float rivet = (1.0 - smoothstep(.22 - pin_width, .22 + pin_width, pin)) * (1.0 - edge);
	float collar = 1.0 - smoothstep(.19 - px * .53, .19 + px * .53, keeper);
	band = max(band, max(rivet, collar) * (1.0 - smoothstep(.20, .65, px)));
	vec3 brass = OUTPUT_IS_SRGB ? vec3(.84, .64, .32) : vec3(.67, .37, .086);
	brass *= .78 + .35 * smoothstep(.0, .31, x) - .11 * edge;
	brass *= 1.0 + .44 * rivet * (1.0 - smoothstep(.03, .22, pin));
	ALBEDO = mix(leather.rgb * mix(1.0, finish, OUTPUT_IS_SRGB ? 0.55 : 1.0), brass, band);
	METALLIC = .62 * band;
	ROUGHNESS = mix(0.73 - 0.19 * rim + 0.10 * crease, .39, band);
	SPECULAR = 0.32;
}
