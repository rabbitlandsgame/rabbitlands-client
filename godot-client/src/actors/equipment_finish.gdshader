shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://src/actors/appearance_pigment.gdshaderinc"
#include "res://src/actors/paint_relief.gdshaderinc"

uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 dye : source_color = vec4(1.0);
// Steel, brass, cold crystal, ember.
uniform vec4 response = vec4(1.0, 0.8, 0.0, 0.0);

uniform bool blade = false;
uniform bool pickaxe = false;

varying vec3 point;
varying float bevel;

void vertex() {
	point = VERTEX;
	bevel = abs(NORMAL.x);
}

void fragment() {
	vec3 pigment = pigment_linear(texture(paint, UV).rgb);
	vec3 ground = pigment_linear(texture(paint, UV, 1.72).rgb);
	vec3 luma = vec3(.2126, .7152, .0722);
	float value = dot(pigment, luma);
	float tool = clamp(value - dot(ground, luma), -.19, .19);
	float high = max(pigment.r, max(pigment.g, pigment.b));
	float low = min(pigment.r, min(pigment.g, pigment.b));
	float saturation = (high - low) / max(high, .012);

	// The grips, plating and decorations share an atlas. Pick out the cool
	// and neutral blade faces, then separate yellow metal from red oak.
	float steel = (1.0 - smoothstep(.29, .60, saturation)) * smoothstep(.012, .126, value);
	float gilt = smoothstep(.075, .217, value) * smoothstep(.36, .60, pigment.g / max(.01, pigment.r))
		* smoothstep(.20, .59, 1.0 - pigment.b / max(.01, pigment.g))
		* smoothstep(.0, .087, pigment.r - pigment.g);
	float glass = response.z * smoothstep(.016, .128, pigment.b - pigment.r)
		* smoothstep(.045, .27, high);
	float fire = response.w * smoothstep(.15, .52, pigment.r - pigment.b)
		* smoothstep(.064, .224, pigment.g) * smoothstep(.25, .61, high);
	float metal = max(response.x * steel, response.y * gilt) * (1.0 - glass);
	// Dust on the pick obscures the difference between wood and iron
	// in the atlas. Follow the socket and exposed end grain in metres.
	float haft = 0.0;
	if (pickaxe) {
		haft = 1.0 - smoothstep(.619, .630, point.y) + smoothstep(.698, .705, point.y);
		metal = mix(.57 + .36 * steel, 0.0, haft);
	}
	float organic = (1.0 - metal) * (1.0 - glass) * (1.0 - fire);

	// Low relief from the painted grain, etching, binding and inset edges.
	// Filter with the atlas so a weapon shrinks to a clean line at game zoom.
	float proud = (.00115 + metal * .00072) * tool + .00023 * metal + .00028 * glass;
	float finish = 1.0 - smoothstep(.0035, .012, length(fwidth(VERTEX)));
	NORMAL = worn_normal(NORMAL, VERTEX, proud * mix(.3, 1.0, finish));
	vec3 colour = pigment * pigment_linear(dye.rgb);
	colour *= 1.0 + .61 * tool;
	colour *= mix(vec3(1.0), vec3(1.028, 1.171, 1.365), steel * metal);
	colour *= mix(vec3(1.0), vec3(1.115, 1.028, .86), gilt * metal);
	colour *= mix(vec3(1.0), vec3(1.044, .991, .941), organic);

	// The bevel picks up a cool sky and a narrower warm reflection. Keep
	// the reflection in world space so it travels as the hand turns.
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	float sky = smoothstep(-.46, .82, ray.y);
	float band = dot(ray, vec3(.32, .85, -.41)) + dot(point, vec3(.61, -.83, .35));
	float sheen = 1.0 - smoothstep(.025, .21, abs(band + .37));
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = edge * edge * edge;
	vec3 silver = mix(vec3(.97, .97, 1.0), vec3(1.23, 1.29, 1.39), sky);
	colour *= mix(vec3(1.0), silver + vec3(.43, .432, .383) * sheen, metal);
	colour += metal * (.048 * sheen + .108 * rim) * smoothstep(.02, .35, value);
	colour *= 1.0 + glass * (.02 + .14 * sheen - .19 * smoothstep(.22, .72, value));
	if (pickaxe) {
		// Preserve the painted wear down the shaft. Wear on the working
		// ends exposes a finer edge of steel under the weathered surface.
		float palm = 1.0 - smoothstep(.063, .194, abs(point.y));
		// Let the grain follow the slight bend of the shaft. Fade it
		// out when the lines would be finer than a screen pixel.
		vec2 cross_section = point.xz - vec2(-.002, .012) * point.y;
		float grain = dot(cross_section, vec2(850.0, 432.0)) + sin(point.y * 23.0) * .78;
		float fine = 1.0 - smoothstep(.9, 3.1, fwidth(grain));
		float streak = (sin(grain) + .6 * sin(1.73 * grain)) * fine;
		vec3 wood = vec3(.78, .39, .158) * (1.0 + .088 * streak - .24 * palm);
		wood *= 1.0 - .22 * smoothstep(.55, .63, point.y);
		vec3 iron = vec3(.47, .57, .72);
		float edge_wear = smoothstep(.148, .196, abs(point.x));
		colour *= mix(iron, wood, haft);
		colour += vec3(.12, .15, .18) * edge_wear * (.36 + .64 * sheen);
	}
	if (blade) {
		// Ground steel takes a long, travelling highlight along the cutting
		// bevel. Keep the guard and pommel on the ordinary metal response.
		float grind = smoothstep(.06, .43, bevel);
		float plane = 1.0 - smoothstep(.03, .28, abs(point.y - .49 - ray.x * .63 + point.x * 1.42));
		float bare = smoothstep(.095, .19, abs(point.y)) * steel * metal;
		vec3 reflection = vec3(.067, .096, .135) * (.42 + grind + 1.10 * plane);
		colour += bare * (colour * (.14 + .31 * grind + .42 * plane) + reflection);
	}
	ALBEDO = pigment_albedo(max(colour, vec3(0.0)));
	METALLIC = .427 * metal;
	float rough = mix(.69, .398, metal);
	ROUGHNESS = clamp(mix(rough, .335, glass) - .214 * tool + .073 * (1.0 - finish), .29, .82);
	SPECULAR = .27 + .175 * metal + .184 * glass;
	// Luminosity belongs to bright seams in the magical inlay alone.
	vec3 glow = pigment * glass * (.075 + .21 * rim + .19 * sheen) * (1.0 - smoothstep(.24, .78, value))
		+ vec3(1.0, .38, .067) * fire * (.08 + .52 * max(0.0, value + tool));
	EMISSION = pigment_albedo(glow);
}
