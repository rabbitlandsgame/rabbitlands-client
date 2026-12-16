extends MeshInstance3D
## The last, hazy line of real coast and hills seen over an island pass.
## A single 10 m grid for the active island. Vertices are displaced in the
## shader, never offered to the ground sampler, physics or navigation.
## Neighbour previews keep their regular cell meshes and borrow this view.

const RELIEF := "res://../eloria-assets/maps/continent-v2/_continent_v2/island-relief.bin"
const SHADER := preload("res://src/world/island_relief.gdshader")
const SIZE := Vector2i(448, 416)
const STEP := 10.0
const HIGH_REACH := 915.0
const MEDIUM_REACH := 615.0
# The translucent edge of the skyline belongs behind the ground glazes,
# the shoreline and all foreground effects.
const SKYLINE_PRIORITY := -125
# Margin for orbiting the focus, step snapping and the last veil of fog.
const MARGIN := 115.0
# Two atlas copies and at most 207 x 207 vertices plus indices.
const RESERVE := 6 * 1024 * 1024

var _at := Vector2.INF
var _offset := Vector3.INF


static func enabled() -> bool:
	return LookProfile.enabled() and LookProfile.quality() != LookProfile.Quality.LOW \
		and DisplayServer.get_name() != "headless" and not OS.has_feature("web")


static func reach() -> float:
	return HIGH_REACH if LookProfile.quality() == LookProfile.Quality.HIGH else MEDIUM_REACH


func build() -> bool:
	if not FileAccess.file_exists(RELIEF):
		return false
	var raw := FileAccess.get_file_as_bytes(RELIEF)
	if raw.is_empty():
		return false
	var data := raw.decompress(SIZE.x * SIZE.y * 4, FileAccess.COMPRESSION_DEFLATE)
	if data.size() != SIZE.x * SIZE.y * 4:
		return false
	var field := Image.create_from_data(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8, data)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.render_priority = SKYLINE_PRIORITY
	material.set_shader_parameter(&"reach", reach())
	material.set_shader_parameter(&"relief", ImageTexture.create_from_image(field))
	var surface := PlaneMesh.new()
	var span := 2 * ceili((reach() + MARGIN) / STEP)
	surface.size = Vector2.ONE * STEP * span
	surface.subdivide_width = span - 1
	surface.subdivide_depth = span - 1
	name = "DistantCoast"
	custom_aabb = AABB(Vector3(-surface.size.x / 2.0, -48.0, -surface.size.y / 2.0),
		Vector3(surface.size.x, 305.0, surface.size.y))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	material_override = material
	mesh = surface
	layers = 2
	return true


## The stream owns the real water. Reuse its textures and palette, never
## the scene-depth shader or an extra copy of its shoreline field.
func bind_sea(source: ShaderMaterial) -> void:
	var material := material_override as ShaderMaterial
	var have_sea := source != null and source.get_shader_parameter(&"look_sea_bed") != null
	material.set_shader_parameter(&"has_sea", have_sea)
	for key: StringName in [&"wave_texture", &"has_wave_texture", &"flow_strength", &"reduced_motion",
			&"look_decode_albedo", &"look_sea_value", &"look_sea_chroma", &"look_sea_tint",
			&"look_sea_bed", &"look_bed_bounds"]:
		material.set_shader_parameter(key, source.get_shader_parameter(key) if have_sea else null)


func align_to(focus: Vector3, offset: Vector3) -> void:
	# The lattice is in continent space. The active territory's origin
	# changes at a crossing. Its view of the coast does not.
	var point := Vector2(focus.x - offset.x, focus.z - offset.z)
	var centre := Vector2.ONE + (point - Vector2.ONE).snapped(Vector2.ONE * STEP)
	if _at == centre and _offset == offset:
		return
	_at = centre
	_offset = offset
	position = Vector3(centre.x, 0.0, centre.y) + offset
	(material_override as ShaderMaterial).set_shader_parameter(&"centre", centre)
