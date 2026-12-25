// Face-local millimetres measured down from the eye line. The same broad
// strokes follow the resting landmarks on each mesh, before expressions.
float portrait_wash(vec2 p, vec2 centre, vec2 span) {
	vec2 q = (p - centre) / span;
	float brush = max(1.0 - dot(q, q), 0.0);
	return brush * brush;
}

// Keep the warm and cool planes in the pigment, independent of the direction
// of the scene's lighting. Use the fitted lip mask so colour stops at the bow.
vec3 portrait_light(vec3 skin, vec2 p, float lips, float relax, float age, float aa) {
	vec2 q = vec2(abs(p.x), p.y);
	float resolve = 1.0 - smoothstep(0.58, 1.8, aa);
	vec2 arch = vec2(q.x, q.y + (q.x - 30.0) * .165);
	float ledge = portrait_wash(arch, vec2(31.0, -14.8), vec2(22.0, 6.0));
	float recess = portrait_wash(arch, vec2(27.0, -6.9), vec2(27.0, 11.0)) * relax;
	float inner = portrait_wash(q, vec2(14.3, 2.0), vec2(9.3, 15.5));
	float hollow = portrait_wash(q, vec2(33.7, 9.6), vec2(21.5, 8.6));
	float cheek = portrait_wash(arch, vec2(36.0, 23.6), vec2(27.5, 16.4));
	float cheekbone = portrait_wash(arch, vec2(39.0, 18.1), vec2(17.4, 6.8));
	float jaw = portrait_wash(arch, vec2(49.0, 47.0), vec2(23.0, 25.0));
	float bridge = portrait_wash(q, vec2(0.0, 17.0), vec2(5.9, 22.0));
	float side = portrait_wash(vec2(q.x - q.y * .073, q.y), vec2(8.9, 18.8), vec2(8.4, 23.0));
	float nostril = portrait_wash(q, vec2(10.0, 39.5), vec2(10.3, 7.2));
	float tip = portrait_wash(q, vec2(0.0, 33.9), vec2(7.8, 5.5));
	float philtrum = portrait_wash(q, vec2(0.0, 50.0), vec2(4.8, 9.8));
	float lower = portrait_wash(q, vec2(0.0, 77.4), vec2(18.4, 5.9));
	float chin = portrait_wash(q, vec2(0.0, 86.0), vec2(21.7, 11.6));
	float temple = smoothstep(44.0, 72.0, q.x) * (1.0 - smoothstep(19.0, 56.0, q.y));
	float depth = .26 * recess + .17 * inner + (.11 + .12 * age) * hollow + .108 * temple
		+ .16 * jaw + .16 * side + .16 * nostril + .14 * philtrum + .235 * lower;
	float high = .125 * ledge + .063 * cheek + .11 * bridge + .092 * chin;
	vec3 colour = skin * (1.0 + high - depth);
	colour *= vec3(1.0) + vec3(.058, -.018, -.018) * (cheek + .82 * nostril + .58 * tip);
	colour *= vec3(1.0) + vec3(.015, -.043, .062) * (hollow + side + jaw);
	colour += (vec3(.011, .007, .006) + .07 * skin) * (cheekbone + tip + .32 * bridge);
	float shine = portrait_wash(q, vec2(5.2, 69.2), vec2(11.1, 2.9));
	float cleft = portrait_wash(q, vec2(10.3, 62.3), vec2(16.8, 3.8));
	float lip_fiber = sin(p.x * 3.8 + 2.3 * sin(p.x * 1.02 - p.y * .43) + 1.1 * cos(p.y * .65 + p.x * 1.7));
	vec3 mouth = skin * (1.0 - .18 * cleft + .18 * shine + .027 * lip_fiber * resolve);
	mouth += vec3(.043, .027, .024) * shine * (.69 + .14 * resolve * lip_fiber);
	return mix(colour, mouth, clamp(lips, 0.0, 1.0));
}

// Chisel the existing eyebrow silhouettes into small overlapping tufts.
vec3 portrait_brow_ink(vec3 pigment, vec2 p, float grey, float aa) {
	float x = abs(p.x);
	float tilt = smoothstep(15.0, 46.0, x);
	float hair = x - (p.y + 14.0) * mix(.48, 1.91, tilt);
	hair += .54 * sin(x * 1.93 - .42 * p.y) + .36 * cos(p.y * .76 + x * .26);
	float stroke = hair * 2.55 + sin(hair * 1.12 + p.y * .46) + cos(x * .78);
	float visible = 1.0 - smoothstep(.19, .83, aa * (1.0 + tilt));
	float tuft = .54 * sin(stroke) + .46 * cos(1.6 * stroke + p.y * .24);
	float root = smoothstep(-27.0, -11.0, p.y);
	float value = (1.08 - .32 * root) * (1.0 - .24 * grey);
	return pigment * value * (1.0 + .211 * tuft * visible);
}

// Preserve the true pupil, the iris dye, and the moving catchlight. A
// warm ring and split radial fibres disappear smoothly at gameplay scale.
vec3 portrait_iris(vec3 colour, vec2 radial, float pixel, float mask) {
	float radius = length(radial);
	float turn = atan(radial.y, radial.x + .00001);
	float visible = 1.0 - smoothstep(.051, .18, pixel);
	float strand = sin(31.0 * turn + 2.1 * sin(11.0 * turn - 4.5 * radius));
	float split = cos(63.0 * turn + 5.0 * radius);
	float inner = smoothstep(.36, .51, radius);
	float fibre = (.155 * strand + .106 * split) * visible;
	float rim = 1.0 - smoothstep(.69, .94, radius);
	float gold = 1.0 - smoothstep(.02, .16, abs(radius - .51 + .084 * fibre));
	vec3 iris = colour * (1.0 - .20 * (1.0 - rim) + fibre * rim);
	iris += vec3(.042, .021, .004) * gold * (.75 + .25 * visible * split);
	return mix(colour, iris, mask * inner);
}
