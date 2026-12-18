// The atlas patch is confined to skin on each Human. The fit carries the
// coordinate of each nail bed and crease with it as the fingers close.
uniform bool female_hands = false;

vec3 hand_pigment(vec3 paint, vec3 reference, vec3 rest) {
	if (abs(rest.x) < 0.54) {
		return paint;
	}
	vec3 detail = clamp(paint / max(reference, vec3(0.005)), vec3(0.81), vec3(1.1));
	return mix(paint, reference * mix(vec3(0.952), detail, 0.20), smoothstep(0.54, 0.67, abs(rest.x)));
}

float finger_crease(float z) {
	return 1.0 - smoothstep(0.000, 0.021, abs(z));
}

void finish_hands(vec3 rest, vec2 uv, inout vec3 pigment, inout float finish) {
	if (abs(rest.x) < 0.63) {
		return;
	}
	float pixel = 1000.0 * length(fwidth(rest));
	vec2 center = female_hands ? vec2(0.0693, 0.5469) : vec2(0.5459, 0.7197);
	vec2 chart = (uv - center) * 25.0 + 0.5;
	float around = clamp(chart.x, 0.0, 1.0);
	float band = chart.y;
	float sides = 1.0 - abs(2.0 * around - 1.0);
	float palm = smoothstep(0.50, 0.91, around) * smoothstep(0.64, 0.76, abs(rest.x));
	float digit = 1.0 - smoothstep(0.71, 0.81, band);
	float web = 1.0 - smoothstep(0.0, 0.12, abs(band - 0.748));
	pigment *= 1.0 - (0.28 * web + 0.08 * digit) * sides;
	pigment *= mix(vec3(1.0), vec3(1.071, 0.931, 0.912), digit);
	pigment = mix(pigment, pigment * vec3(1.08, 1.02, 0.98) + vec3(0.022, 0.008, 0.006), palm * 0.9);
	float joint = min(abs(band - 0.775), min(abs(band - 0.575), abs(band - 0.277)));
	float knuckle = 1.0 - smoothstep(0.0, 0.111, joint);
	pigment *= mix(vec3(1.0), vec3(1.038, 0.929, 0.886), knuckle);
	if (pixel >= 7.0) {
		return;
	}
	float gain = 1.0 - smoothstep(1.8, 7.0, pixel);
	// Subtle tendons on the back of the hand lead into the four raised
	// knuckles. Measure along the bind hand so the shading follows the
	// surface during a fist, a draw, or a wave.
	float along = (abs(rest.x) - 0.750) * 1000.0;
	float dorsal = (1.0 - smoothstep(0.10, 0.39, around)) * smoothstep(0.795, 0.865, band);
	float fan = smoothstep(-6.0, 89.0, along);
	vec4 centers = mix(vec4(21.5, 12.5, 0.7, -12.0), vec4(44.0, 20.0, -4.0, -27.0), fan);
	vec4 offset = abs(vec4((rest.z + 0.068) * 1000.0) - centers);
	float groove = min(min(offset.x, offset.y), min(offset.z, offset.w));
	float ridge = 1.0 - smoothstep(0.0, mix(4.5, 8.6, fan), groove);
	float pad = 1.0 - smoothstep(0.0, 24.0, abs(along - 85.0));
	float detail = gain * dorsal * smoothstep(-20.0, 28.0, along);
	pigment *= 1.0 + detail * (ridge - 0.54) * (0.097 + pad * 0.093);
	pigment *= mix(vec3(1.0), vec3(1.028, 0.81, 0.765), detail * pad);
	finish = mix(finish, 0.64, ridge * detail);
	float creases = finger_crease(joint - 0.005 - 0.028 * sides);
	creases += 0.52 * finger_crease(joint - 0.034 - 0.021 * sides);
	pigment *= 1.0 - 0.14 * gain * creases * (0.94 - 0.53 * sides);
	// The open edge and the cuticle fade out at a distance.
	float a = around * 8.6;
	float b = (band - 0.136) * 10.9;
	float rim = sqrt(a * a + b * b * b * b);
	float plate = gain * (1.0 - smoothstep(0.85, 1.12, rim));
	float cuticle = gain * (1.0 - smoothstep(0.0, 0.43, abs(rim - 1.16)));
	float edge = 1.0 - smoothstep(-0.84, -0.63, b + a * 0.20);
	vec3 nail = pigment * vec3(1.01, 0.79, 0.84) + vec3(0.088, 0.047, 0.044);
	nail = mix(nail, vec3(0.95, 0.84, 0.76), 0.47 * edge);
	pigment = mix(pigment * (1.0 - 0.25 * cuticle), nail, plate);
	finish = mix(finish, 0.45, plate);
}
