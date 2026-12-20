extends RefCounted
## Browser road overlay. WebGL 2 only guarantees 16 fragment texture units,
## shared with the renderer. A second complete copy of painted ground also
## duplicates the grass array, slope, class and coast inputs. A road only
## needs its authored albedo and tangent normal over the three field textures.
## Original also reads its packed occlusion/roughness/metallic texture.
const PARAMETERS := ["albedo_texture", "normal_texture", "look_path_tint", "look_path_luma",
	"look_path_chroma", "look_path_lift_max", "look_path_detail", "look_path_calm",
	"look_rim", "look_opacity", "look_edge_band", "look_edge_band_from"]
const ROAD := """
uniform sampler2D road_albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
"""
const PAINT := """
uniform vec3 road_look_path_tint = vec3(1.0);
uniform float road_look_path_luma = 0.24;
uniform float road_look_path_chroma = 1.0;
uniform float road_look_path_lift_max = 6.0;
uniform float road_look_path_detail = 1.8;
uniform float road_look_path_calm = 1.0;
uniform vec3 road_look_rim = vec3(0.5, 0.06, 0.1);
uniform float road_look_opacity = 1.0;
uniform float road_look_edge_band = 0.0;
uniform float road_look_edge_band_from = 0.1;
"""
## Use the same regional path colour, grain, rim and UV gradients as the
## painted field. Skip the second terrain classification and procedural noise.
const PAINT_FRAGMENT := """
		vec4 road_eval_texel = textureGrad(road_albedo_texture, road_eval_uv, blend_dudx, blend_dudy);
		vec3 mean_texel = textureLod(road_albedo_texture, road_eval_uv, 16.0).rgb;
		vec3 weights = vec3(0.2126, 0.7152, 0.0722);
		float average = max(dot(mean_texel * rg_current_tint.rgb, weights), 0.02);
		float value = dot(road_eval_texel.rgb * rg_current_tint.rgb, weights);
		float grain = pow(max(value / average, 0.001), road_look_path_detail * road_look_path_calm);
		vec3 hue = mix(vec3(dot(road_look_path_tint, weights)), road_look_path_tint, road_look_path_chroma);
		float target = min(road_look_path_luma, average * average * road_look_path_lift_max);
		road_eval_albedo = hue * sqrt(target) * grain / max(length(hue * sqrt(weights)), 0.01);
		road_eval_roughness = rg_current_params.x;
		road_eval_metallic = rg_current_params.y;
		road_eval_specular = rg_current_params.z;
		road_eval_map = textureGrad(road_normal_texture, road_eval_uv, blend_dudx, blend_dudy).rgb;
		road_eval_depth = rg_current_params.w;
"""
const PAINT_COVERAGE := """
		float width = max(road_look_rim.y, 0.001);
		float coverage = smoothstep(road_look_rim.x - width, road_look_rim.x + width, trial_alpha);
		float road_eval_covered = road_eval_texel.a * rg_current_tint.a * coverage * road_look_opacity;
		float road_eval_band = road_look_edge_band * (1.0 - coverage)
			* smoothstep(road_look_edge_band_from, road_look_edge_band_from + 0.1, trial_alpha);
"""
