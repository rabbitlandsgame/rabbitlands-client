extends MeshInstance3D
## Each impact gets one depth-tested draw. The GPU bends a shared strip mesh
## into the spell's paths. Only the normalized impact clock changes per frame.
const SHADER := preload("res://src/world/spell_accent.gdshader")
static var _strips := {}
var _ink := ShaderMaterial.new()

## Lanes per motif and samples per lane. Branches of a crystal need very
## few samples, while a complete helix needs a smooth silhouette.
static func layout(id: int) -> Vector2i:
	match id:
		1, 4, 9, 12: return Vector2i(8, 32) # Two helices and six opening leaves
		2, 89: return Vector2i(12, 14) # Flame tongues
		84, 90: return Vector2i(18, 5) # Six arms with two barbs each
		0, 73, 85, 91: return Vector2i(10, 18) # Venom bubbles or charged orbits
		10, 86: return Vector2i(4, 30) # Inward spirals
		5, 83, 87, 88: return Vector2i(8, 14) # Splintered rays
		3, 6, 72, 74, 75, 76, 77, 78, 80, 81, 82, 92: return Vector2i(8, 20) # Wards
		18: return Vector2i(6, 26) # Portal
		14, 19, 79: return Vector2i(8, 12) # Starburst
		17: return Vector2i(12, 10) # Swarm
	return Vector2i.ZERO

func configure(id: int, grid: Vector2i, palette: Color, power: int) -> void:
	name = "SpellAccent"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false
	mesh = _strip_grid(grid)
	_ink.shader = SHADER
	_ink.set_shader_parameter("effect_id", id)
	_ink.set_shader_parameter("tint", palette)
	_ink.set_shader_parameter("radius", SpellPresentation.power_radius(power))
	material_override = _ink
	set_area(0.0)

func set_area(metres: float) -> void:
	_ink.set_shader_parameter("area", metres)
	var bound := maxf(metres + 0.5, 3.5)
	custom_aabb = AABB(Vector3(-bound, -1, -bound), Vector3(bound * 2.0, 5, bound * 2.0))

func sample(at: Vector3, progress: float) -> void:
	_ink.set_shader_parameter("phase", progress)
	if not visible:
		position = at
		visible = true

static func _strip_grid(grid: Vector2i) -> ArrayMesh:
	if _strips.has(grid):
		return _strips[grid]
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for lane in grid.x:
		for step in grid.y + 1:
			var i := vertices.size()
			var u := float(step) / grid.y
			vertices.push_back(Vector3(u, -1, lane))
			vertices.push_back(Vector3(u, 1, lane))
			if step < grid.y:
				indices.append_array([i, i + 1, i + 2, i + 2, i + 1, i + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_strips[grid] = result
	return result
