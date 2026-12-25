// The authored region texture still selects skin, eye and brow. The small
// highlights and lid shadow share the face's unposed metric coordinates.
uniform vec4 orbit_negative = vec4(0.0);
uniform vec4 orbit_positive = vec4(0.0);
uniform float orbit_sine = 0.0;
uniform vec3 pupil_shape = vec3(0.0);
uniform vec3 ancestry_mouth = vec3(0.0);
uniform bool crystal_eye = false;

void ancestry_finish(inout vec3 skin, inout vec3 eye, inout float matte, inout vec3 gleam,
		vec3 original, inout vec3 mask, vec3 pigment, vec3 rest) {
	vec3 head = rest * 1000.0;
	vec4 anchor = head.x < 0.0 ? orbit_negative : orbit_positive;
	vec3 offset = head - anchor.xyz;
	float tilt = orbit_sine * sign(head.x);
	float forward = sqrt(1.0 - tilt * tilt);
	vec2 plane = vec2(forward * offset.x - tilt * offset.z, offset.y);
	float depth = tilt * offset.x + forward * offset.z;
	vec2 radial = plane / anchor.w;
	float aa = clamp(.41 * length(fwidth(radial)), .024, .9);
	float close = 1.0 - smoothstep(.21, .65, aa);
	float radius = length(radial);
	float front = smoothstep(-12.0, -5.0, depth) * (1.0 - smoothstep(9.0, 18.0, depth));
	float lid = smoothstep(-.15, .68, radial.y);

	if (radius < 2.7 && front > 0.0 && mask.r > .0) {
		float pupil = 1.0 - smoothstep(1.0 - 2.6 * aa, 1.0 + 2.6 * aa,
				length(radial / pupil_shape.xy));
		float disk = (1.0 - smoothstep(.86 - aa, 1.01 + aa, radius)) * front;
		float ring = smoothstep(.68 - aa, .97 + aa, radius);
		float arc = smoothstep(.03, .73, -radial.y);
		float shade = (.62 + .46 * arc) * (1.0 - .58 * ring) * (1.0 - .49 * lid);
		float luma = dot(original, vec3(.22, .69, .09));
		vec3 iris = pigment * shade * (.82 + .38 * luma);
		iris += vec3(.041, .030, .019) * (1.0 - ring) * arc;
		iris = portrait_iris(iris, radial, aa, 1.0);
		iris = mix(iris, vec3(.006, .005, .009) + pigment * .012, pupil);
		// The crystal irises have a white core. Keep the bright sclera,
		// filling in the design only within the original eye opening.
		float sphere = max(mask.g, (1.0 - smoothstep(.61, .94, radius)));
		// Rejoin the antialiased pigment islands inside the pupil.
		float core = 1.0 - smoothstep(.38, .75, radius);
		mask.r = max(mask.r, smoothstep(.12, .67, mask.r) * front * core);
		if (crystal_eye) {
			vec3 ice = original * vec3(.70, .82, .94);
			eye = mix(eye, ice, .94 * front * (1.0 - disk));
		}
		eye *= 1.0 - front * (.08 + .31 * lid);
		eye = mix(eye, iris, disk * sphere * pupil_shape.z * (.58 + .42 * close));
		float reflection = rl_dot(radial, vec2(-.255, .245), .132, aa);
		reflection += .34 * rl_dot(radial, vec2(.32, -.45), .078, aa);
		gleam = vec3(.90, .95, 1.0) * reflection * disk * mask.r * close;
		matte = mix(matte, .37, mask.r * front);
	}
	// Reinforce existing contours, leaving gills, snout, crests and
	// the expressive markings in the source albedo intact.
	vec2 socket = plane / vec2(23.0, 12.0);
	float fold = 1.0 - smoothstep(.75, 1.7, length(socket));
	float brow = 1.0 - smoothstep(.44, 1.28, length(socket - vec2(0.0, 1.46)));
	skin *= 1.0 + front * (.088 * brow - .18 * fold);
	if (ancestry_mouth.z > .0) {
		vec2 lips = vec2(head.x / ancestry_mouth.z, (head.y - ancestry_mouth.x) / 9.0);
		float depth_mask = smoothstep(-19.0, -9.0, head.z - ancestry_mouth.y);
		float lip = (1.0 - smoothstep(.56, 1.18, length(lips))) * depth_mask;
		float crest = 1.0 - smoothstep(.15, .76, length(lips + vec2(.0, .6)));
		float line = 1.0 - smoothstep(.02, .22, abs(lips.y + .035 * cos(lips.x * 6.0)));
		skin *= vec3(1.0) + lip * (vec3(.025, -.13, -.095) + vec3(.16 * crest - .29 * line));
		matte -= .12 * lip;
	}
}
