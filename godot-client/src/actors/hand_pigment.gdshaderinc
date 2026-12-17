// The Human skin atlas carries a near-white band over the knuckles and
// traces of clothing colour around the wrists. Keep the finer variation
// within the painted skin's range before applying the player's dye. The
// unposed hand coordinates in CUSTOM0 follow the mesh through every grip.
vec3 hand_pigment(vec3 paint, vec3 reference, vec3 rest) {
	float across = abs(rest.x);
	if (across < 0.68 || rest.y < 1.33 || rest.y > 1.52) {
		return paint;
	}
	vec3 ratio = paint / max(reference, vec3(0.005));
	vec3 detail = clamp(ratio, vec3(0.80), vec3(1.015));
	vec3 hand = reference * mix(vec3(0.985), detail, 0.18);
	float fingers = smoothstep(0.782, 0.88, across);
	hand *= mix(vec3(1.0), vec3(1.065, 0.94, 0.925), fingers);
	return mix(paint, hand, smoothstep(0.68, 0.71, across));
}

uniform bool female_hands = false;

// The imported hands differ in length and are offset along the wrist.
// Use the tip centres measured on each open hand, in millimetres. The same
// coordinates travel with the skin when the grip closes. Keep fine detail
// out of distant views where an entire fingernail would occupy one pixel.
void finish_hands(vec3 rest, inout vec3 pigment, inout float finish) {
	float pixel = 1000.0 * length(fwidth(rest));
	if (abs(rest.x) < 0.785 || pixel >= 6.0) {
		return;
	}
	bool right = rest.x < 0.0;
	float x = abs(rest.x) * 1000.0;
	float y = rest.y * 1000.0 - 1400.0;
	float z = rest.z * 1000.0;
	if (right) {
		z -= female_hands ? 4.4 : 39.8;
		x += female_hands ? 2.1 : 1.2;
		y -= female_hands ? 2.9 : 2.3;
	}
	float index_z = female_hands ? -44.3 : -61.3;
	bool thumb = z > index_z + 11.0 && x < (female_hands ? 858.0 : 839.0);
	float spacing = female_hands ? 20.0 : 22.0;
	float finger = clamp(floor((index_z - z) / spacing + 0.5), 0.0, 3.0);
	float w = z - (index_z - spacing * finger);
	float tip;
	float dorsal;
	float radius = finger > 2.5 ? 4.0 : 5.1;
	if (thumb) {
		tip = female_hands ? 854.0 : 834.0;
		vec2 axis = vec2(y, z) - (female_hands ? vec2(18.0, -22.0) : vec2(26.0, -31.0));
		w = dot(axis, vec2(0.87, -0.49));
		dorsal = dot(axis, vec2(0.49, 0.87));
		radius = 6.1;
	} else {
		vec4 lengths = female_hands ? vec4(916.0, 924.5, 917.0, 894.0) : vec4(901.6, 914.2, 907.6, 885.0);
		tip = lengths[int(finger)];
		dorsal = y - (female_hands ? 30.8 : 52.7);
	}
	float gain = 1.0 - smoothstep(2.0, 6.0, pixel);
	float distal = tip - x;
	float back = gain * smoothstep(1.0, 5.0, dorsal);
	if (!thumb) {
		float separation = smoothstep(0.22, 0.54, abs(w) / spacing);
		float crease = 1.0 - smoothstep(0.2, 1.4, abs(distal - 21.0 - 0.03 * w * w));
		float knuckle = 1.0 - smoothstep(2.0, 11.0, abs(distal - 41.0));
		pigment *= 1.0 - back * smoothstep(808.0, 863.0, x) * (0.26 * separation + 0.10 * crease);
		pigment *= mix(vec3(1.0), vec3(1.02, 0.95, 0.93), back * knuckle);
	}
	float u = w / radius;
	float v = (distal - radius * 1.94) / (radius * 1.24);
	vec2 square = abs(vec2(u, v));
	float rim = length(square * square);
	float plate = back * (1.0 - smoothstep(0.80, 1.10, rim));
	float cuticle = back * (1.0 - smoothstep(0.04, 0.40, abs(rim - 1.10)));
	float free_edge = 1.0 - smoothstep(-0.86, -0.62, v + 0.12 * u * u);
	vec3 nail = pigment * vec3(1.09, 0.80, 0.85) + vec3(0.049, 0.031, 0.030);
	nail = mix(nail, vec3(0.95, 0.84, 0.76), 0.47 * free_edge);
	pigment = mix(pigment * (1.0 - 0.22 * cuticle), nail, plate);
	finish = mix(finish, 0.46, plate);
}
