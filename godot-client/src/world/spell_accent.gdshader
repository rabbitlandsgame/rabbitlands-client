shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

// Phase is the impact clock from WorldEffect3D, including native flights.
// A lane is one tapered stroke, parameterized from its tail to its tip.
uniform int effect_id;
uniform float phase;
uniform float radius;
uniform float area;
uniform vec4 tint : source_color;
varying float edge;
varying float strength;
varying float highlight;
varying vec3 ink;

vec3 polar(float angle, float r, float height) {
	return vec3(cos(angle) * r, height, sin(angle) * r);
}

// xyz = centre line in metres, w = half width in metres.
vec4 stroke(float lane, float u) {
	float seed = fract(lane * 0.618034 + 0.29);
	float a = lane * 2.39996;
	float p = clamp(phase * 1.18 - seed * 0.15, 0.0, 1.0);
	float launch = 1.0 - pow(1.0 - p, 4.0);
	float span = area > 0.0 ? area : radius;
	float taper = max(0.0, sin(PI * u));
	float width = 0.055 * taper;
	vec3 pos;

	if (effect_id == 1 || effect_id == 4 || effect_id == 9 || effect_id == 12) {
		// Two rising pulses, with a corolla that opens first at the feet.
		if (lane < 2.0) {
			float h = clamp(phase * 1.62 - 0.58 * (1.0 - u), 0.0, 1.0);
			float r = (0.28 + 0.31 * sin(PI * h)) * span;
			pos = polar(lane * PI + h * 7.5 + phase * 2.2, r, 0.10 + h * 2.0);
			width = 0.083 * taper * smoothstep(0.0, 0.12, h);
		} else {
			float bend = sin(PI * u);
			float height = u * (0.32 + 0.45 * launch) + phase * 0.42;
			pos = polar(lane * TAU / 6.0 + 0.55 * u + phase,
				(0.17 + launch * (0.45 * u + 0.28 * bend)) * span, 0.08 + height);
			width = 0.105 * taper * (1.0 - p);
		}
	} else if (effect_id == 2 || effect_id == 89) {
		// The foot kicks out on contact. The loose tips curl back in a
		// rising draft, with a shorter second row between the tall flames.
		float curl = sin(8.0 * u - 10.0 * p + a) * u * 0.16;
		float foot = (0.24 + 0.60 * seed) * launch;
		float y = 0.09 + 0.76 * (1.0 - launch) + p * p * 0.88;
		pos = polar(a + curl + p * 0.65, (foot + 0.12 * taper - 0.19 * u) * span,
			y + u * (0.35 + seed * 1.24) * (1.0 - p * 0.58));
		width = (0.14 + 0.19 * seed) * (1.0 - u) * (0.45 + taper) * (1.0 - 0.65 * p);
	} else if (effect_id == 84 || effect_id == 90) {
		// The barbs grow only after the main ray reaches their junction.
		float arm = floor(lane / 3.0);
		float part = mod(lane, 3.0);
		float angle = arm * TAU / 6.0 + 0.25;
		float lift = 0.24 + mod(arm, 2.0) * 0.38;
		float reach = 1.0 - pow(1.0 - smoothstep(0.0, 0.55, phase), 3.0);
		vec3 axis = polar(angle, span * 0.98, lift);
		pos = vec3(0.0, 0.09 + phase * phase * 0.4, 0.0);
		if (part < 0.5) {
			pos += axis * u * reach;
			width = 0.098 * taper;
		} else {
			float fork = max(0.0, reach - 0.54);
			pos += axis * min(0.54, reach) + polar(angle + (part - 1.5) * 1.9,
				span * 0.78, lift + 0.28) * (u * fork);
			width = 0.055 * taper * smoothstep(0.0, 0.13, fork);
		}
	} else if (effect_id == 0 || effect_id == 73 || effect_id == 85 || effect_id == 91) {
		bool venom = effect_id == 0 || effect_id == 73;
		float turn = u * TAU;
		if (venom) {
			float size = (0.055 + 0.12 * seed) * (1.0 - smoothstep(0.56, 0.95, p));
			pos = polar(a + 0.6 * p, (0.4 + seed * 0.54) * span * launch,
				0.32 + 0.42 * seed + p * (1.6 - seed));
			pos += polar(a + 1.57, size * cos(turn), size * sin(turn));
			width = size * (0.26 + 0.15 * cos(turn + 1.4));
		} else {
			float angle = lane * TAU / 10.0 + phase * 2.4 + 0.86 * u;
			pos = polar(angle, span * launch * (0.48 + 0.49 * u),
				0.88 + sin(3.0 * angle + p * 4.0) * 0.6 * launch);
		}
	} else if (effect_id == 10 || effect_id == 86) {
		// Drains flow into the caster. A burst stays on the affected tile.
		float f = clamp(p * 1.45 - (1.0 - u) * 0.48, 0.0, 1.0);
		pos = polar(lane * PI * 0.5 + f * 5.8, span * (1.0 - f),
			0.95 + (1.0 - f) * (0.7 * sin(f * 3.8 + lane * PI)));
		width = 0.088 * taper * (1.0 - f * 0.8);
	} else if (effect_id == 5 || effect_id == 83 || effect_id == 87 || effect_id == 88) {
		float f = clamp(launch - (1.0 - u) * 0.64, 0.0, 1.0);
		float zig = sin(f * 17.0 + a) * 0.11;
		pos = polar(a + zig, span * f, 0.93 + (seed - 0.5) * 1.58 * f + zig);
		width = 0.08 * taper * (1.0 - p * 0.8);
	} else if (effect_id == 18) {
		float f = clamp(phase * 1.5 - (1.0 - u) * 0.5, 0.0, 1.0);
		pos = polar(lane * TAU / 6.0 + f * 3.2, (0.72 - 0.44 * f) * span,
			0.13 + f * 2.33);
		width *= 1.45;
	} else if (effect_id == 14 || effect_id == 19 || effect_id == 79) {
		float f = clamp(launch - (1.0 - u) * 0.56, 0.0, 1.0);
		pos = polar(lane * TAU / 8.0, span * f * (0.95 - 0.36 * seed),
			0.47 + f * (0.35 + seed * 0.95) + p * (1.0 - p));
		width = 0.09 * taper * (1.0 - p);
	} else if (effect_id == 17) {
		float t = phase * 9.0 + a - 0.4 * (1.0 - u);
		pos = polar(t, (0.34 + seed * 0.37 + 0.10 * cos(t * 4.0)) * span,
			0.96 + 0.42 * sin(t * 2.0 + lane) + 0.29 * seed);
		width = (0.016 + 0.045 * u * u) * taper;
	} else if (effect_id == 72) {
		// Haste stays low, with paired wakes racing around the feet.
		float angle = lane * PI * 0.5 + p * 6.4 - (1.0 - u) * 1.35;
		pos = polar(angle, span * (0.54 + 0.23 * u), 0.1 + lane * 0.079 + 0.25 * p);
		width = 0.048 * taper * u;
	} else if (effect_id == 6 || effect_id == 92) {
		// The curtain falls for conceal and lifts for reveal.
		float rise = effect_id == 6 ? 1.0 - phase : phase;
		float h = clamp(1.5 * rise - u * 0.5, 0.0, 1.0);
		float angle = lane * TAU / 8.0 + 1.4 * h;
		pos = polar(angle, span * (0.46 + 0.22 * sin(PI * h)), 0.08 + h * 1.9);
		width = 0.078 * taper;
	} else if (effect_id == 81 || effect_id == 82) {
		// Short inward ticks focus into a broken band.
		float turn = lane * TAU / 8.0 + launch + 0.40 * u;
		float r = 0.88 - launch * (0.30 + 0.16 * u);
		pos = polar(turn, r * span, 0.76 + (0.7 + u * 0.25) * phase);
	} else {
		// Eight pointed arches rise and fold around a protected actor.
		float angle = lane * TAU / 8.0 + (u - 0.5) * (TAU / 8.0) + phase * 1.24;
		float arch = 1.0 - abs(2.0 * u - 1.0);
		float r = 0.52 + 0.21 * sin(PI * arch) - 0.31 * arch * arch;
		pos = polar(angle, r * span * (0.58 + launch * 0.42),
			0.12 + (arch * 1.65 + 0.18) * launch + 0.25 * phase);
		width = 0.058 * (0.55 + 0.45 * taper);
	}
	return vec4(pos, width);
}

void vertex() {
	float u = VERTEX.x;
	float lane = VERTEX.z;
	edge = VERTEX.y;
	vec4 point = stroke(lane, u);
	// Expand each ribbon perpendicular to its projected tangent. The path
	// retains its depth even at the game's steep overhead angle.
	float du = u < 0.999 ? 0.001 : -0.001;
	vec3 along = (stroke(lane, u + du).xyz - point.xyz) * sign(du);
	vec2 tangent = (MODELVIEW_MATRIX * vec4(along, 0.0)).xy;
	vec2 side = vec2(-tangent.y, tangent.x) / max(length(tangent), 0.000001);
	VERTEX = (MODELVIEW_MATRIX * vec4(point.xyz, 1.0)).xyz;
	VERTEX.xy += side * point.w * edge * mix(0.7, 1.0, radius);
	strength = smoothstep(0.0, 0.065, phase) * (1.0 - smoothstep(0.34, 0.97, phase));
	highlight = 0.4 + 0.6 * sin(PI * u);
	ink = tint.rgb;
	if (effect_id == 74 || effect_id == 82) {
		float element = mod(lane, 3.0);
		ink = element < 1.0 ? vec3(1.0, 0.38, 0.07)
			: (element < 2.0 ? vec3(0.23, 0.72, 1.0) : vec3(0.54, 0.90, 0.12));
	} else if (effect_id == 2 || effect_id == 89) {
		ink = mix(vec3(1.0, 0.68, 0.08), tint.rgb, smoothstep(0.0, 0.65, u));
		highlight = 1.0 - u;
	} else if (effect_id == 17) {
		ink = vec3(1.0, 0.64, 0.08);
	}
}

void fragment() {
	float d = abs(edge);
	float core = 1.0 - smoothstep(0.0, 0.32, d);
	float falloff = 1.0 - smoothstep(0.18, 1.0, d);
	vec3 body = ink * (0.18 + 0.94 * falloff);
	if (effect_id == 2 || effect_id == 89) {
		core = 1.0 - smoothstep(0.0, 0.59, d);
		body = mix(ink * ink, ink * 1.28, falloff * highlight);
	} else if (effect_id == 84 || effect_id == 90) {
		// A cold, darker facet separates ice from bright snow.
		body *= mix(0.38, 1.15, smoothstep(-0.12, 0.12, edge));
	}
	ALBEDO = mix(body, vec3(1.5, 1.4, 1.12), core * highlight);
	ALPHA = strength * falloff * (0.72 + 0.28 * core);
}
