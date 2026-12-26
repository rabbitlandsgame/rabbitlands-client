shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://src/actors/appearance_pigment.gdshaderinc"
#include "res://src/actors/paint_relief.gdshaderinc"

uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 dye : source_color = vec4(1.0);
uniform float leather = 0.0;
uniform float plate = 0.0;
uniform float source_roughness = 0.8;
uniform bool bound_edges = false;
// Source pixels and the fade threshold for the marked islands.
uniform vec3 swatch = vec3(0.0);
uniform vec4 cloth_colour : source_color = vec4(0.0);
uniform vec4 trim_colour : source_color = vec4(0.0);

void fragment() {
	vec3 texel = pigment_linear(texture(paint, UV).rgb);
	vec3 under = pigment_linear(texture(paint, UV, 1.55).rgb);
	if (swatch.x > 0.0) {
		// Some of the stitched triangles sample black unpainted margins.
		// Sample both the colour and its relief from intact cloth nearby.
		vec2 mended = (swatch.xy + 22.0 * sin(UV * 45.0)) / 1024.0;
		vec3 thread = pigment_linear(texture(paint, mended).rgb);
		vec2 coverage = COLOR.g * (1.0 - smoothstep(vec2(swatch.z * 0.36),
			vec2(swatch.z), vec2(texel.r, under.r)));
		texel = mix(texel, thread, coverage.x);
		under = mix(under, thread, coverage.y);
	}
	vec3 fabric = texel * pigment_linear(dye.rgb);
	float intensity = dot(texel, vec3(0.213, 0.715, 0.072));
	float high = max(texel.r, max(texel.g, texel.b));
	float low = min(texel.r, min(texel.g, texel.b));
	float chrome = 1.0 - smoothstep(0.15, 0.41, (high - low) / max(high, 0.004));
	// A dull highlight on a shirt is still cloth. Restrict metallic response
	// to armour, cool studs, and the brass or gold lines of the source paint.
	float brass = smoothstep(1.17, 1.62, texel.r / max(0.006, texel.g))
		* smoothstep(1.74, 3.1, texel.g / max(0.006, texel.b)) * smoothstep(.19, .40, intensity);
	float steel = chrome * smoothstep(0.24, 0.56, intensity) * max(leather, plate);
	float metal = clamp(max(max(brass, steel), plate * mix(.38, 1.0, chrome)), 0.0, 1.0);
	// Work in linear light and retain the value changes of the painted
	// cloth. Dark seams, brass, steel, gems and enamel keep their paint.
	if (cloth_colour.a > 0.0) {
		vec3 field = pigment_linear(cloth_colour.rgb);
		vec3 braid = pigment_linear(trim_colour.rgb);
		float edge_dye = smoothstep(.32, .74, intensity) * (1.0 - chrome * plate);
		float panel = smoothstep(.003, .037, intensity) * (1.0 - smoothstep(.69, .97, intensity));
		float jewel = smoothstep(.028, .15, texel.b - texel.r) * smoothstep(.085, .24, high);
		float resist = max(jewel, max(brass, max(steel, plate * .94)));
		vec3 thread = mix(field, braid, edge_dye * .64);
		float strength = mix(.94, .86, leather) * panel * (1.0 - resist);
		vec3 stain = thread * (intensity / (mix(.20, .077, leather) + .59 * intensity));
		fabric = mix(fabric, stain * pigment_linear(dye.rgb), strength);
	}
	// Use the authored ornament as relief. A mip one octave wider is the
	// same local pigment without the fine seams, rivets and tooling.
	float tooling = clamp(intensity - dot(under, vec3(0.213, 0.715, 0.072)), -0.23, 0.23);
	vec2 weave_uv = vec2(UV.x + UV.y * .24, UV.y - UV.x * .18) * 2460.0;
	vec2 filter_width = fwidth(weave_uv);
	vec2 visible_thread = vec2(1.0) - smoothstep(vec2(0.8), vec2(3.1), filter_width);
	float weave = dot(cos(weave_uv + sin(weave_uv.yx) * 0.51), visible_thread) * 0.5;
	float cloth = (1.0 - metal) * (1.0 - leather);
	float grain = sin(weave_uv.x * 0.54 + 2.4 * sin(weave_uv.y * 0.61)) * visible_thread.x;
	float glint = clamp(0.55 * metal + 0.12 * leather, 0.0, 1.0);
	float height = tooling * (0.00127 + 0.00088 * glint) + 0.000072 * weave * cloth
		+ 0.000043 * grain * leather + 0.00036 * metal;
	NORMAL = worn_normal(NORMAL, VERTEX, height);
	float edge = bound_edges ? COLOR.r : 1.0;
	ALBEDO = pigment_albedo(fabric * edge *
		(1.0 + 0.055 * cloth * weave + 0.041 * grain * leather + 0.44 * tooling));
	// Keep a substantial diffuse term under weak indoor lighting. The flat
	// atlas carries the signature colours at every mip and quality level.
	METALLIC = 0.64 * metal;
	float matte = mix(max(0.78, source_roughness), 0.62, leather);
	ROUGHNESS = clamp(mix(matte, 0.37, metal) - tooling * 0.48 + 0.055 * weave, 0.30, 0.93);
	SPECULAR = mix(.22, .54, glint);
}
