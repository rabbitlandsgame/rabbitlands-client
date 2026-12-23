shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Same maps, tint and finish as the classic cut. Low omits actor shadow
// casters. Only the directional contribution needs the missing occlusion.
uniform sampler2D base_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_texture = false;
uniform bool use_normal = false;
uniform vec4 hair_color : source_color = vec4(1.0);
uniform float normal_scale = 0.65;
uniform float finish_roughness = 0.76;
uniform float finish_specular = 0.24;
uniform float grain_amount = 0.05;
uniform vec2 visibility = vec2(1.0);

void fragment() {
	vec3 painted = use_texture ? texture(base_texture, UV).rgb : vec3(0.72);
	float grain = (1.0 - grain_amount) + grain_amount * sin(UV.x * 284.0 + sin(UV.y * 37.0) * 1.8);
	ALBEDO = painted * hair_color.rgb * grain;
	ROUGHNESS = finish_roughness;
	SPECULAR = finish_specular;
	if (use_normal) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
}

float fifth(float x) {
	float xx = x * x;
	return xx * xx * x;
}

void light() {
	// Rough diffuse reflection and a dielectric GGX highlight. The material
	// stays in the same lighting model when detail changes in shade.
	float nl = max(dot(NORMAL, LIGHT), 0.0);
	float nv = clamp(dot(NORMAL, VIEW), 0.001, 1.0);
	vec3 h = normalize(VIEW + LIGHT);
	float lh = clamp(dot(h, LIGHT), 0.0, 1.0);
	float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
	float edge = 2.0 * lh * lh * finish_roughness - 0.5;
	float diffuse = (1.0 + edge * fifth(1.0 - nl)) * (1.0 + edge * fifth(1.0 - nv));
	float a = finish_roughness * finish_roughness;
	float d = 1.0 + (a * a - 1.0) * nh * nh;
	float spec = 0.16 * finish_specular * finish_specular;
	float fresnel = spec + (min(1.0, 50.0 * spec) - spec) * fifth(1.0 - lh);
	float vis = 0.5 / max(mix(2.0 * nl * nv, nl + nv, a), 0.001);
	float lobe = a * a * vis * fresnel / (d * d);
	// The occlusion is strongest when looking at sunlit locks. Keep rim
	// lights, soft fill, lamps and the environment close to the source.
	float energy = max(max(LIGHT_COLOR.r, LIGHT_COLOR.g), LIGHT_COLOR.b) / PI;
	float key = smoothstep(0.26, 0.42, energy);
	float alignment = dot(VIEW, LIGHT);
	float facing = 0.12 + 0.88 * smoothstep(-0.52, 0.64, alignment);
	if (OUTPUT_IS_SRGB) {
		// This renderer accumulates light in display space. Account for
		// the extra contrast on pale locks and on backlit silhouettes.
		key = smoothstep(0.27, 0.34, energy);
		float brightness = max(max(ALBEDO.r, ALBEDO.g), ALBEDO.b);
		facing = mix(0.43 * smoothstep(-1.0, -0.45, alignment), 1.0, facing);
		facing *= 1.0 + 0.29 * smoothstep(0.06, 0.44, brightness);
	}
	vec2 gain = LIGHT_IS_DIRECTIONAL ? max(vec2(0.0), mix(vec2(1.0), visibility, key * facing)) : vec2(1.0);
	vec3 lit = ATTENUATION * LIGHT_COLOR * (nl / PI);
	DIFFUSE_LIGHT += diffuse * lit * gain.x;
	SPECULAR_LIGHT += lobe * lit * gain.y;
}
