shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// The authored pony UVs sample all three PBR maps. The local pattern on
// each piece is carried to its new fit through the same triangle indices.
uniform sampler2D paint : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D leather_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D surface_map : filter_linear_mipmap, repeat_enable;
uniform vec4 trim : source_color;
uniform float normal_strength = 1.0;
varying vec2 panel;
varying vec3 rest;
varying float section;

void vertex() {
	section = CUSTOM0.w;
	rest = CUSTOM0.xyz;
	// Pin the border to the hem vertices. The original flaps differ
	// slightly on the two sides, especially at the front corner.
	float centre = rest.x < 0.0 ? -0.195 : -0.177;
	panel.x = clamp((rest.z - centre) / .298 + .5, 0.0, 1.0);
	panel.y = clamp((-rest.y - .03) / .256, 0.0, 1.0);
}

float line(float d, float size, float px) {
	return 1.0 - smoothstep(max(0., size - px), size + px, abs(d));
}

void fragment() {
	vec3 colour = texture(paint, UV).rgb;
	vec3 surface = texture(surface_map, UV).rgb;
	vec3 metal = OUTPUT_IS_SRGB ? vec3(.86,.67,.37) : vec3(.71,.41,.11);
	vec3 thread = OUTPUT_IS_SRGB ? vec3(.87,.75,.53) : vec3(.73,.52,.24);
	vec3 factor = OUTPUT_IS_SRGB ? vec3(.299,.587,.114) : vec3(.2126,.7152,.0722);
	float wash = dot(factor, colour);
	float steel = step(2.5, section);
	float pad = step(1.5, section) - steel;
	float leather = step(.5, section) - pad - steel;
	float gain = OUTPUT_IS_SRGB ? .56 : 1.0;

	// Contrast binding on the saddle flap, then a recessed line of stitches.
	vec2 d = min(panel, 1.0 - panel) * vec2(1., .76);
	float edge = min(d.x, d.y);
	float px = clamp(max(fwidth(panel.x), fwidth(panel.y) * .76) * .67, .001, .12);
	float detail = leather * (1. - smoothstep(.027, .092, px));
	float piping = line(edge - .063, .028, px);
	float groove = line(edge - .097, .011, px);
	float along = d.y < d.x ? panel.x : panel.y * .76;
	float dash = line(fract(along * 21. + .5) - .5, .30, px * 9.);
	float stitch = dash * line(edge - .064, .005, px) * (1. - smoothstep(.007, .025, px));
	// A pair of brass rivets picks up the fittings on the reins.
	vec2 rivet = vec2(d.x - .142, (panel.y - .810) * .76);
	float clinch = line(length(rivet), .022, px) * detail;
	float bevel = line(length(rivet) - .03, .006, px) * detail;

	vec3 dye = trim.rgb * clamp(wash * (OUTPUT_IS_SRGB ? 2.25 : 5.25) + .48, .36, 1.46);
	colour *= 1. + detail * gain * (.72 * line(edge, .014, px) - .44 * groove - .3 * bevel);
	colour = mix(colour, dye, piping * detail);
	colour = mix(colour, thread, .92 * stitch * detail);
	colour = mix(colour, metal * (1. - 7. * clamp(rivet.y, -.02, .02)), clinch);

	// Retain painted highlights across the cushioned seat and ironwork.
	colour = mix(colour, dye, .68 * pad);
	colour *= 1. + gain * .38 * steel;
	ALBEDO = colour;
	NORMAL_MAP = texture(leather_normal, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	METALLIC = max(surface.b, .72 * max(steel, clinch));
	ROUGHNESS = mix(surface.g, .36, max(steel, clinch));
	ROUGHNESS = mix(ROUGHNESS, .61, .5 * detail * piping);
	SPECULAR = .37;
}
