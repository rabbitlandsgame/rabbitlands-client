// The mask thresholds and dyes were authored in linear light. Compatibility
// samples source_color values in sRGB. Convert only pigments, never coverage,
// normal maps, hand positions or other numeric data.
vec3 pigment_linear(vec3 value) {
	if (!OUTPUT_IS_SRGB) { return value; }
	vec3 high = max((value + 0.055) / 1.055, vec3(0.0));
	return mix(value / 12.92, pow(high, vec3(2.4)), step(vec3(0.04045), value));
}

vec3 pigment_albedo(vec3 value) {
	if (!OUTPUT_IS_SRGB) { return value; }
	vec3 high = 1.055 * pow(max(value, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055;
	return mix(value * 12.92, high, step(vec3(0.0031308), value));
}

// Compatibility lacks the cool reflected fill on deep complexions.
// Use the same response on skin, stubble and the edge of a short cut.
vec3 pigment_skin(vec3 value) {
	if (!OUTPUT_IS_SRGB) { return value; }
	float depth = 1.0 - smoothstep(0.16, 0.58, dot(value, vec3(0.2126, 0.7152, 0.0722)));
	return pigment_linear(value + vec3(0.064) * depth);
}
