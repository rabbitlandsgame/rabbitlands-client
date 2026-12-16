shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_burley, specular_schlick_ggx;

#include "res://src/world/look/look_standard_surface.gdshaderinc"

#include "res://src/world/look/trail_horizon.gdshaderinc"

uniform sampler2D trail_field : filter_linear, repeat_disable;
uniform vec4 field_bounds;
uniform vec4 water_tint : source_color;
uniform bool pool;
varying vec2 plan_position;

void vertex() {
	plan_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	UV = UV * uv1_scale.xy + uv1_offset.xy;
}

float dye(vec2 p) {
	vec3 n = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	n += dot(n, n.zyx + 33.33);
	return fract((n.x + n.y) * n.z);
}

float brush(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f *= f * (3.0 - 2.0 * f);
	return mix(mix(dye(i), dye(i + vec2(1., 0.)), f.x),
		mix(dye(i + vec2(0., 1.)), dye(i + 1.), f.x), f.y);
}

void fragment() {
	vec2 p = plan_position;
	vec2 plan = (p - field_bounds.xy) * field_bounds.zw * vec2(1., 0.5);
	plan.y = clamp(plan.y, 0.0004, 0.4996);
	vec2 shore = texture(trail_field, plan + vec2(0., 0.5)).ba;
	float depth = shore.x * 5.3125 - 1.0;
	float shelf = smoothstep(0.15, 3.3, depth);
	float time = TIME * (pool ? 0.47 : 1.0);
	float drift = brush(p * 0.27 + time * vec2(0.02, 0.06));
	float chop = brush(p * 1.04 - vec2(0.05, 0.18) * time);
	float a = sin(dot(p, vec2(1.3, 3.9)) + time * 1.26 + 4.9 * drift + 2.0 * chop);
	float b = cos(dot(p, vec2(-2.3, 5.8)) - time * 1.82 + 1.3 * sin(p.x * 1.65 + time) + 5.8 * chop);
	float ripples = a * 0.24 + b * 0.21;
	vec2 flow = vec2(a, b) * 0.0057;
	vec3 old = texture(albedo_texture, UV + flow).rgb * albedo_color.rgb;
	float light = OUTPUT_IS_SRGB ? 0.76 : 1.0;
	vec3 deep = water_tint.rgb * vec3(0.38, 0.48, 0.72);
	vec3 shallows = water_tint.rgb * vec3(1.12, 1.53, 1.24);
	vec3 color = mix(mix(shallows, deep, shelf), old, 0.24) * light;
	float bank = 1.0 - smoothstep(0.43, 0.92, shore.y);
	float line = depth + 0.10 * ripples - 0.075;
	float border = (1.0 - smoothstep(0.024, 0.114, abs(line))) * bank;
	float glint = smoothstep(0.296, 0.446, ripples) * smoothstep(0.40, 0.73, drift);
	float distant = smoothstep(0.075, 0.34, length(fwidth(p)));
	glint *= 1.0 - distant;
	color *= mix(vec3(0.86, 0.88, 0.92), vec3(1.16, 1.14, 1.12), drift);
	vec4 mist = trail_mist(p, field_bounds, drift, texture(trail_field, plan).r);
	ALBEDO = (1.0 - mist.a) * mix(color * (1.0 + ripples * (0.24 - 0.18 * distant)), vec3(0.69, 0.90, 0.78), 0.52 * border);
	ALPHA = clamp(albedo_color.a * mix(0.34, 1.13, smoothstep(-0.08, 0.97, depth))
		+ 0.24 * border + 0.06 * glint, 0.18, 0.96);
	EMISSION = mix(vec3(0.54, 0.78, 0.83) * (0.135 * border + 0.18 * glint), mist.rgb, mist.a);
	NORMAL_MAP = vec3(0.5 + flow * 3.0, 1.0);
	ROUGHNESS = 0.55;
	SPECULAR = 0.41 * (1.0 - mist.a);
}
