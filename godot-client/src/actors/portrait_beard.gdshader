shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://src/actors/appearance_pigment.gdshaderinc"
#include "res://src/actors/groom_grain.gdshaderinc"

uniform vec4 hair_color : source_color = vec4(0.24, 0.10, 0.04, 1.0);
uniform float eye_height = 0.075;
uniform float mouth_height = 0.0145;
uniform int style = 5;
uniform float finish_detail = 0.50;

float filtered_stroke(float phase) {
	return cos(phase)*(1.0-smoothstep(0.65,2.5,fwidth(phase)));
}

float lip_sweep(float x) {
	return -.051 - .017 * pow(clamp(x / .044, .0, 1.0), 1.85)
		- .0009 * (1.0 - smoothstep(.0, .006, x));
}

float moustache_coverage(float x, float y) {
	float end = smoothstep(.026, .047, x);
	float part = 1.0 - smoothstep(.0, .006, x);
	float centre = lip_sweep(x);
	float fuzz = groom_grain(vec2((x + .71 * (y - centre)) * 986.0, 348.0 * y));
	float width = mix(.0080, .0010, end) - .0015 * part + .0011 * fuzz;
	float mask = 1.0 - smoothstep(width - .0027, width + .0003, abs(y - centre));
	return mask * (1.0 - smoothstep(.037, .046, x));
}

float full_beard_coverage(vec2 point, float z) {
	float y = point.y - mouth_height - 0.063;
	float x = abs(point.x);
	float front = smoothstep(-0.012, 0.014, z);
	float tuft = sin(point.x * 580.0 + sin(point.x * 137.0)) * 0.0012 * (1.0-smoothstep(0.65,2.0,fwidth(point.x*580.0)));
	float cheek_top = -0.073 + 0.033 * smoothstep(0.014, 0.070, x) + tuft;
	float jaw = 1.0 - smoothstep(cheek_top - 0.003, cheek_top + 0.004, y);
	float mouth = length(vec2(point.x / 0.024, (y + 0.063) / 0.008));
	jaw *= smoothstep(0.95, 1.18, mouth);
	float moustache = moustache_coverage(x, y);
	float soul = (1.0 - smoothstep(0.007, 0.012, x)) * smoothstep(-0.098, -0.088, y);
	soul *= 1.0 - smoothstep(-0.082, -0.075, y);
	float sideburn = smoothstep(0.056, 0.064, x) * (1.0 - smoothstep(0.075, 0.082, x));
	sideburn *= smoothstep(-0.083, -0.064, y) * (1.0 - smoothstep(0.015, 0.033, y));
	sideburn *= smoothstep(-0.010, -0.002, z) * (1.0 - smoothstep(0.010, 0.018, z));
	float edge = 1.0 - smoothstep(0.073, 0.086, x);
	// Follow a rounded jaw line instead of carrying a square patch down the
	// front of the neck. This stays in canonical face space under every slider.
	float lower_edge = -0.122 + 0.026*smoothstep(0.014,0.067,x) + tuft*0.65;
	float bottom = smoothstep(lower_edge-0.008,lower_edge+0.009,y);
	return clamp(max(max(jaw, max(moustache, soul)) * front, sideburn) * edge * bottom, 0.0, 1.0);
}

float coverage(vec2 point, float z) {
	if (style == 5) { return full_beard_coverage(point, z); }
	float y = point.y - mouth_height - 0.063;
	float x = abs(point.x);
	float front = smoothstep(-0.012, 0.014, z);
	float edge = 1.0 - smoothstep(0.065, 0.085, x);
	float tuft = sin(point.x * 580.0 + sin(point.x * 137.0)) * 0.0015 * (1.0-smoothstep(0.65,2.0,fwidth(point.x*580.0)));
	float bottom = smoothstep(-0.123 + tuft, -0.100 + tuft, y);
	float cheek_top = -0.060 + 0.028 * smoothstep(0.015, 0.060, x) + tuft;
	float jaw = 1.0 - smoothstep(cheek_top - 0.005, cheek_top + 0.006, y);
	float mouth = length(vec2(point.x / 0.024, (y + 0.063) / 0.008));
	float lips_clear = smoothstep(0.90, 1.25, mouth);
	float moustache = smoothstep(-0.066, -0.060, y) * (1.0 - smoothstep(-0.047, -0.040, y));
	moustache *= 1.0 - smoothstep(0.030, 0.046, x);
	float mask = max(jaw * lips_clear, moustache);
	if (style == 2) { mask = moustache_coverage(x, y); }
	if (style == 3) {
		float arch = .011 * smoothstep(.008, .034, x);
		float chin = (1.0 - smoothstep(-.080, -.069, y + arch - tuft)) * lips_clear;
		mask = max(chin * (1.0 - smoothstep(0.026, 0.042, x)), moustache_coverage(x, y));
	}
	return clamp(mask * front * edge * bottom, 0.0, 1.0);
}

void fragment() {
	// UV1/COLOR.g stay the current fitted skin anchor for High face fitting.
	// Canonical UV2/COLOR.b carry coverage/paint through every facial slider.
	vec2 anchor = UV2;
	float y = anchor.y-mouth_height-0.063;
	float side = sign(anchor.x) * smoothstep(.012, .045, abs(anchor.x));
	float centre = 1.0 - smoothstep(.026, .045, abs(anchor.x));
	float x = abs(anchor.x);
	float moustache = smoothstep(-.074, -.060, y) * centre;
	float growth = anchor.x - side * .32 * (y + .083);
	growth += .0021 * sin(anchor.x * 154.0 + 1.45 * cos(y * 67.0 + anchor.x * 49.0));
	growth += side * .0027 * sin((y + .095) * 51.0);
	// Keep the downward jaw grain independent of the outward sweep
	// above the lip. A blend of the coordinates twists the chin fibres.
	float sweep = y - lip_sweep(x) + .0013 * sin(142.0 * x + 73.0 * y);
	float rake = x + (.49 + .36 * smoothstep(.0, .022, x)) * sweep;
	vec2 whisker = vec2(sign(anchor.x) * rake, y);
	float tufts = groom_grain(vec2(growth, y) * vec2(148.0, 46.0));
	float wisps = groom_grain(vec2(growth, y) * vec2(513.0, 105.0));
	float hairs = groom_grain(vec2(growth, y) * vec2(1170.0, 130.0));
	tufts = mix(tufts, groom_grain(whisker * vec2(210.0, 70.0)), moustache);
	wisps = mix(wisps, groom_grain(whisker * vec2(852.0, 96.0)), moustache);
	float beard = 1.0 - smoothstep(-.091, -.069, y);
	float root = smoothstep(-.056, -.028, y) + .33 * moustache;
	float turn = (1.0 - smoothstep(-.123, -.083, y)) * centre;
	float groove = .26 * tufts + .37 * wisps + .47 * finish_detail * hairs;
	float broad = (.92 + groove) * (1.0 - .42 * root - .38 * turn) * (.86 + .18 * beard);
	float edge = coverage(anchor, COLOR.b - .2);
	float crown = 1.0 - smoothstep(.0, .0072, abs(sweep));
	broad *= 1.0 + moustache * (.27 * crown - .42 * (1.0 - smoothstep(.0, .0034, x)) - .31 * smoothstep(.002, .007, sweep));
	broad *= .67 + .33 * smoothstep(.3, .91, edge);
	vec3 pigment = pigment_linear(hair_color.rgb) * broad;
	float glint = max(.65 * wisps + .35 * hairs, 0.0);
	ALBEDO = pigment_albedo(pigment + vec3(.024, .021, .017) * glint * glint);
	ROUGHNESS = .74 - .12 * wisps;
	SPECULAR = .20;
	float lips = length(vec2(anchor.x / .026, (y + .063) / .0095));
	float lip_clear = smoothstep(1.00, 1.23, lips);
	ALPHA = edge * lip_clear;
	ALPHA_SCISSOR_THRESHOLD = .38 - .23 * wisps - .12 * hairs;
}
