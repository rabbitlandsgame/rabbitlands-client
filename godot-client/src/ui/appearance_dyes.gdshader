// The atlas and its per-pixel response share full-texture UV coordinates.
// Responses were measured in the same sRGB space as the LDR menu.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D response : filter_linear, repeat_disable;
uniform vec3 hair_shift;
uniform vec3 skin_shift;
uniform vec3 accent_shift;
varying vec4 modulation;

void vertex() {
	modulation = COLOR;
}

void fragment() {
	vec3 weights = texture(response, UV).rgb;
	vec3 change = weights.r * hair_shift + weights.g * skin_shift + weights.b * accent_shift;
	vec4 base = texture(TEXTURE, UV);
	COLOR = vec4(clamp(base.rgb + change, 0.0, 1.0), base.a) * modulation;
}
