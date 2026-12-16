extends RefCounted
## Occluded light and depth inside an existing entrance. Positions are
## relative to the kit after fitting it to the authored portal. The model,
## portal tile, movement grid, picks and labels remain the original ones.

const LIGHT := preload("res://src/world/look/entrance_light.gdshader")
# Width, height, bottom edge, distance towards the opening, pitch and light.
const OPENINGS := {
	"cave_mouth": [4.24, 4.02, -.66, .26, 0., "f3b363"],
	"crystal_arch": [4.88, 4.12, -.42, -.05, 0., "d191ff"],
	"serpent_arch": [3.78, 5.72, -.48, -.09, 0., "43ebbd"],
	"icicle_arch": [3.45, 4., -.46, -.18, 0., "77e6ff"],
	"trilithon": [1.89, 3.66, -.34, 0., 0., "b6a2ff"],
	"hollow_root": [2.58, 2.26, .34, .98, 0., "ff994a"],
	"warren_mound": [1.89, 1.92, .05, 2.52, -39., "ffca64"],
}


static func fit(scene: String, model: Node3D, layer: int) -> MeshInstance3D:
	if not scene.begins_with("res://assets/world/underground/"):
		return null
	var style := scene.get_file().get_basename()
	if not OPENINGS.has(style):
		return null
	var spec: Array = OPENINGS[style]
	var extent := Vector2(spec[0], spec[1])
	var quad := QuadMesh.new()
	quad.size = extent
	var light := MeshInstance3D.new()
	light.name = "EntranceLight"
	light.mesh = quad
	light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light.layers = layer
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(spec[4]))
	var offset := Vector3(0., spec[2], spec[3]) + tilt.y * (extent.y * .5)
	light.transform = Transform3D(model.basis.orthonormalized() * tilt,
		model.position + model.basis.orthonormalized() * offset)
	var material := ShaderMaterial.new()
	material.shader = LIGHT
	material.set_shader_parameter(&"glow", Color(spec[5]))
	material.set_shader_parameter(&"burrow", style == "warren_mound")
	material.set_shader_parameter(&"rock", style == "cave_mouth")
	material.set_shader_parameter(&"square", style == "trilithon" or style == "serpent_arch")
	material.set_meta(LookFade.FADED_SHADER_META, LIGHT)
	quad.material = material
	light.visibility_range_end = 110.
	light.visible = LookProfile.enabled()
	return light
