shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://src/world/look/ground_brush.gdshaderinc"

// Both sides of the lesson gate are legible from the road. The player
// can see through the grille to the next wing before earning entry.
uniform vec4 enamel : source_color = vec4(.16, .28, .41, 1.);
uniform vec4 metal : source_color = vec4(.86, .70, .32, 1.);
varying vec3 local;

void vertex() {
	local = VERTEX;
}

float band(float d, float width, float aa) {
	return 1. - smoothstep(width - aa, width + aa, abs(d));
}

void fragment() {
	vec2 p = vec2(abs(local.x), local.y);
	float aa = clamp(.57 * length(fwidth(p)), .001, .067);
	float radius = length(p);
	float medallion = 1. - smoothstep(.92 - aa, .92 + aa, radius);
	float rail = abs(p.y + .34);
	float upright = abs(fract(p.x / .70) - .5) * .70;
	float pane = abs(fract(p.x / .70 + .5) - .5) * .70;
	float filigree = abs(pane * 1.65 + abs(p.y - .44) - .49);
	float border = min(4.5 - p.x, 1.4 - abs(p.y));
	float stile = min(border, p.x);
	float grain = brush(p * vec2(5., 1.6)) + .52 * brush(p * 13.);
	float iron = max(band(stile, .14, aa), band(rail, .12, aa));
	float key = max(band(upright, .045, aa), band(filigree, .036, aa));
	float seam = band(pane, .014, aa);
	float trim = max(band(stile - .14, .031, aa), band(rail - .12, .028, aa));
	vec2 stud = vec2(upright, rail);
	float bolt = band(length(stud), .058, aa);
	float plate = band(radius - .76, .060, aa);
	float stone = p.x * 1.42 + abs(p.y);
	float star = min(stone, (p.x + abs(p.y) * 1.42));
	float motif = max(band(star - .54, .04, aa), band(stone, .24, aa));
	// Keep the top rail, interlocking diamonds and centre lock, with a
	// continuous plinth underneath. The sides and cap stay opaque.
	if (stile > .13 && p.y > -.25 && radius > .91 && key < .5) {
		discard;
	}
	float grey = OUTPUT_IS_SRGB ? .31 : .14;
	vec3 dark = tone(enamel.rgb, grey);
	vec3 bronze = mix(tone(metal.rgb, grey * 2.1), vec3(.42, .23, .081), .37);
	float gilded = max(trim, bolt);
	gilded = max(gilded, step(-.25, p.y) * key * (1. - iron));
	gilded = mix(gilded, max(plate, motif), medallion);
	vec3 paint = dark * (.54 + .41 * grain + .08 * p.y - .23 * seam);
	paint = mix(paint, vec3(.046, .038, .058), iron * .81);
	paint = mix(paint, dark * (.30 + .50 * grain), medallion);
	paint = mix(paint, bronze * (.59 + .38 * grain + .50 * bolt), gilded);
	ALBEDO = paint;
	EMISSION = .23 * bronze * motif;
	METALLIC = .15 + .46 * gilded;
	ROUGHNESS = .73 - .34 * gilded;
	SPECULAR = .32;
}
