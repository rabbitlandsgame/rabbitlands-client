shader_type spatial;
// A building door seen from behind its own house: a door-shaped outline at
// the painted door, drawn through the walls. Only the quad's back is drawn,
// so the outline never covers a door the camera can already see.
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_front, shadows_disabled;

uniform vec4 arch_colour : source_color = vec4(1.0, 0.80, 0.42, 0.9);
// The quad's size in metres (x across, y up).
uniform vec2 quad_size = vec2(1.6, 2.5);

void fragment() {
	vec2 point = vec2((UV.x - 0.5) * quad_size.x, (1.0 - UV.y) * quad_size.y);
	float half_width = 0.62;
	float spring = 1.55;
	float outside = point.y < spring ? abs(point.x) - half_width : length(point - vec2(0.0, spring)) - half_width;
	outside = max(outside, -point.y);
	float outline = 1.0 - smoothstep(0.03, 0.09, abs(outside));
	float fill = (1.0 - smoothstep(-0.03, 0.0, outside)) * 0.2;
	ALBEDO = arch_colour.rgb;
	ALPHA = arch_colour.a * max(outline, fill);
}
