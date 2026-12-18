extends RefCounted
## Color the offline face and hair portraits with one small response texture
## per atlas. The blue channel measures the iris on faces and fabric on cuts.
const MAP := preload("res://src/actors/rl_head/rl_head_portrait_map.gd")
const SHADER := preload("res://src/ui/appearance_dyes.gdshader")
const GAIN := 1.5
const CELL := 192

var _response: Texture2D
var _base: Color
var _dye: Color
var _gray: float
var _skin_shift: Vector3
var _accent_shift: Vector3


func prepare(path: String, neutral: Array[Color], face: RLHeadAppearance, accent: Color) -> void:
	if not ResourceLoader.exists(path, "Texture2D"):
		return
	_response = load(path)
	_base = neutral[0]
	_dye = face.hair_color
	_gray = face.hair_grey
	_skin_shift = rgb(face.skin - neutral[1]) * GAIN
	_accent_shift = rgb(accent - neutral[2]) * GAIN


func paint(dye: Color, material: ShaderMaterial = null) -> ShaderMaterial:
	if _response == null:
		return null
	if material == null:
		material = ShaderMaterial.new()
		material.shader = SHADER
	material.set_shader_parameter("response", _response)
	if _gray > 0.0:
		# Average strand color from rl_age.gdshaderinc under studio lighting.
		var linear := dye.srgb_to_linear()
		var silver := Color(0.97, 0.985, 1.0) * maxf(linear.v * 0.95, 0.65)
		dye = linear.lerp(silver, _gray).linear_to_srgb()
	material.set_shader_parameter("hair_shift", rgb(dye - _base) * GAIN)
	material.set_shader_parameter("skin_shift", _skin_shift)
	material.set_shader_parameter("accent_shift", _accent_shift)
	return material


static func cell_rect(index: int, columns: int) -> Rect2i:
	return Rect2i((index % columns) * CELL, floori(float(index) / columns) * CELL, CELL, CELL)


static func portrait(atlas: String, region: Rect2i) -> Texture2D:
	if not region.has_area() or not ResourceLoader.exists(atlas, "Texture2D"):
		return null
	var icon := AtlasTexture.new()
	icon.atlas = load(atlas)
	icon.region = Rect2(region)
	icon.filter_clip = true
	return icon


static func rgb(color: Color) -> Vector3:
	return Vector3(color.r, color.g, color.b)
