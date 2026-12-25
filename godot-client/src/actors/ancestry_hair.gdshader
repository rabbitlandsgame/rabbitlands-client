shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://src/actors/appearance_pigment.gdshaderinc"
#include "res://src/actors/groom_grain.gdshaderinc"

uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic;
uniform vec4 dye : source_color = vec4(1.0);
uniform float normal_scale = 0.0;
uniform int cut = 0; // 0: separate locks, 1: loose, 2: short or pulled back
varying vec4 root;

void vertex() {
	root = CUSTOM0;
}

void fragment() {
	vec3 colour = pigment_linear(texture(paint, UV).rgb) * pigment_linear(dye.rgb);
	float tuck = 0.0;
	float contrast = .46;
	vec2 flow = UV * vec2(960.0, 620.0);
	if (cut > 0) {
		vec3 p = root.xyz * 1000.0;
		tuck = smoothstep(.008, .155, root.w);
		// Sweep from the centre of the brow, over the temples and
		// down toward the fastening. Curve the smaller locks within it.
		float arc = atan(p.x, max(9.0, p.y + 46.0));
		float across = arc * (119.0 + .16 * p.z);
		float along = p.z - .18 * p.y;
		float ripple = sin(.074 * across + .029 * along);
		across += 2.1 * ripple + .95 * sin(.078 * along + .133 * across);
		flow = vec2(across, along);
		contrast = cut == 2 ? 1.0 : .62;
	}
	float lock = groom_grain(flow / vec2(6.3, 45.0));
	float strand = groom_grain(flow / vec2(1.34, 21.0) + vec2(2.2 * lock, .0));
	float fine = groom_grain(flow / vec2(.62, 14.0) + vec2(.87 * strand, .0));
	float texture_light = contrast * (.31 * lock + .37 * strand + .26 * fine);
	float gloss = clamp(.48 + texture_light, .0, 1.0);
	colour *= (1.08 + texture_light) * (1.0 - .31 * tuck);
	colour += vec3(.011, .009, .007) * gloss * gloss * (1.0 - tuck);
	ALBEDO = pigment_albedo(colour);
	ROUGHNESS = .78 - .24 * gloss + .08 * tuck;
	SPECULAR = .27 + .12 * gloss;
	vec3 normal_paint = texture(relief, UV).rgb;
	normal_paint.xy += vec2(.061 * strand + .029 * fine, .025 * lock) * contrast;
	NORMAL_MAP = normal_paint;
	NORMAL_MAP_DEPTH = max(.55, normal_scale);
}
