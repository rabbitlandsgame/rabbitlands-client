extends SceneTree
## Exercise the web compositor off-browser as well. Reflection counts the
## included base samplers, which are easy to miss by scanning the road source.
const Composite := preload("res://src/world/road_ground/material.gd")
const Seasons := preload("res://src/world/season_surfaces.gd")
const Look := "res://src/world/look/"
var failures: Array[String] = []

func _init() -> void:
	var surface := FileAccess.get_file_as_string(Look + "web_ground_surface.gdshaderinc")
	var paint := FileAccess.get_file_as_string(Composite.PAINT)
	for suffix: String in ["", "_two_sided", "_blend", "_cutout", "_overlay", "_deck"]:
		var header := FileAccess.get_file_as_string(Look + "painted_ground" + suffix + ".gdshader")
		_check(header, surface, paint, true)
		var raw := header.replace("#include", "#define RG_ORIGINAL_BASE\nuniform sampler2D rg_base_orm;\nuniform bool rg_base_has_orm;\n#include")
		_check(raw, surface, paint, false)
	_check(FileAccess.get_file_as_string("res://src/world/soft_ground.gdshader"), surface, paint, false)
	print("WebGL terrain shader failures: ", failures)
	quit(0 if failures.is_empty() else 1)

func _check(header: String, surface: String, paint: String, painted: bool) -> void:
	var made := Composite._compose_code(header, surface, paint, painted, true)
	if not made.ok:
		failures.append(made.error)
		return
	var shader := Shader.new()
	shader.code = made.code
	var samplers: Array[String] = []
	for prop: Dictionary in shader.get_shader_uniform_list():
		if prop.type == TYPE_OBJECT:
			samplers.append(prop.name)
	for required: String in ["trial_coverage", "rg_triangle_ids", "rg_affine_coefficients",
			"road_albedo_texture", "road_normal_texture"]:
		if required not in samplers:
			failures.append("missing " + required)
	if samplers.size() > 12 or "road_look_grass_textures" in samplers:
		failures.append("WebGL sampler budget exceeded: " + str(samplers))
	if header.contains("RG_ORIGINAL_BASE") and ("rg_base_orm" not in samplers or "look_grass_textures" in samplers):
		failures.append("Original must retain the base ORM and exclude paint samplers")
	if painted and ("look_grass_textures" not in samplers or "look_ground_shade" not in samplers):
		failures.append("missing ground paint inputs")
	if ("rg_road_orm" in samplers) == painted:
		failures.append("unexpected road ORM binding")
	# Compile the same programs with winter roads and shoreline thaw. A
	# Compatibility run reflects exactly the samplers available to WebGL.
	var seasonal := Seasons._wrap(made.code, Seasons.Style.ISLAND_BANK)
	var winter: Array[String] = []
	for prop: Dictionary in seasonal.get_shader_uniform_list():
		if prop.type == TYPE_OBJECT:
			winter.append(prop.name)
	if winter.count("look_tide_map") != 1 or "trial_coverage" not in winter:
		failures.append("winter must reuse one water field and the road coverage")
	if not LookProfile.linear_renderer() and (winter.size() > 12 or "rl_snow_paint" in winter):
		failures.append("WebGL winter sampler budget exceeded: " + str(winter))
