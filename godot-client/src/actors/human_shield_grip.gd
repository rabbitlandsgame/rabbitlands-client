extends RefCounted
## A pivoting leather hand strap between the fist and the shield's center boss.
## The original scutum, buckler and kite meshes have very different dish depths.
## In millimeters, X is the wrist stand-off with a sleeve, and Y is the back
## of the center fitting, in unscaled shield coordinates (+Z faces out).
const SEATS := {
	106: Vector2(140, -38),
	107: Vector2(132, 12),
	108: Vector2(122, 7),
	109: Vector2(169, -35),
	110: Vector2(129, -20),
	111: Vector2(165, -13),
	112: Vector2(141, -29),
	113: Vector2(113, 2),
	114: Vector2(147, -37),
	115: Vector2(128, 37),
	116: Vector2(156, -40),
	117: Vector2(129, 3),
	118: Vector2(146, -31),
	119: Vector2(174, -52),
	120: Vector2(119, 1),
	121: Vector2(118, 24),
	122: Vector2(136, 32),
	123: Vector2(134, 12),
	124: Vector2(117, 18),
	125: Vector2(120, 19),
}
const GRIP := preload("res://src/actors/human_grip.gd")
const STEP := 12
static var _shared: ArrayMesh

static func attach(prop: Node3D, visual: int) -> MeshInstance3D:
	if not SEATS.has(visual):
		return null
	var strap := prop.get_node_or_null("Shield_GeneratedGrip") as MeshInstance3D
	if strap == null:
		if _shared == null:
			_shared = _strap()
		strap = MeshInstance3D.new()
		strap.name = "Shield_GeneratedGrip"
		strap.mesh = _shared
		# As on the shield itself, the socket owns the equipment tag.
		# The loop articulates in that socket every time the wrist turns.
		strap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		prop.add_child(strap)
	# Leave space for the original leather fittings on concave boards.
	strap.set_blend_shape_value(3, 1.0 if visual in [107, 121, 122, 123, 124, 125] else (
		0.6 if visual in [108, 120] else 0.0))
	return strap

static func fit(strap: MeshInstance3D, prop: Node3D, back: float) -> void:
	# Keep the grip round and aligned across the palm. Bend the two
	# leather arms above the ferrules to reach the boss as the wrist rolls.
	var local := prop.transform.affine_inverse()
	var palm := local * GRIP.LEFT_PALM
	var toward := Vector3(0.0, 0.0, back + 0.0015) - palm
	var axis := local.basis.z
	var rise := toward.slide(axis.normalized())
	if rise.length_squared() < 0.0001:
		strap.hide()
		return
	strap.show()
	var up := rise.normalized() * axis.length()
	var basis := Basis(axis, up, axis.cross(up).normalized() * axis.length())
	strap.transform = Transform3D(basis, palm)
	var seat := basis.inverse() * toward
	strap.set_blend_shape_value(0, clampf(seat.x / 0.15, -1.0, 1.0))
	strap.set_blend_shape_value(1, clampf((seat.y - 0.10) / 0.15, -1.0, 1.0))
	strap.set_blend_shape_value(2, clampf(-seat.x / seat.y, -1.0, 1.0))

## Shared cross sections in the XY plane. The grip is 28 mm thick and
## opens into two brass ferrules. The ends curve back to a single rivet.
static func _strap() -> ArrayMesh:
	const LEATHER := Color("673825")
	const EDGE := Color("39241d")
	const BRASS := Color("b08445")
	const LIGHT := Color("ecc889")
	const BRONZE := Color("695039")
	var path: Array = []
	for sign: float in [-1.0, 1.0]:
		var start := path.size()
		path.append_array([
			[0, 92, 8, BRASS], [10, 89, 8, BRONZE], [18, 85, 8, BRONZE],
			[23, 82, 7, LIGHT], [29, 78, 7, BRASS], [43, 73, 6, EDGE],
			[55, 66, 6.6, LEATHER], [68, 56, 7, LEATHER], [76, 42, 7.5, LEATHER],
			[79, 28, 8, LEATHER], [76, 15, 9, BRONZE], [71, 7, 11, BRASS],
			[65, 3, 13, BRONZE], [61, 1.2, 15, LIGHT], [58, 0.3, 16, BRASS],
			[55.6, 0, 15, BRONZE], [54, 0, 13.81, EDGE], [52, 0, 13.81, LEATHER],
			[46, 0, 13.81, LEATHER], [44, 0, 12.9, EDGE], [42, 0, 13.81, LEATHER],
			[30, 0, 13.81, LEATHER], [28, 0, 12.9, EDGE], [26, 0, 13.81, LEATHER],
			[14, 0, 13.81, LEATHER], [12, 0, 12.9, EDGE], [10, 0, 13.81, LEATHER],
		])
		if sign < 0:
			for p: Array in path:
				p[0] = -p[0]
		else:
			var right := path.slice(start + 1)
			right.reverse()
			path.resize(start)
			path.append_array(right)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var shift := PackedVector3Array()
	var reach := PackedVector3Array()
	var slope := PackedVector3Array()
	var inset := PackedVector3Array()
	var indices := PackedInt32Array()
	for i: int in path.size():
		var p: Array = path[i]
		var a: Array = path[i - 1]
		var b: Array = path[(i + 1) % path.size()]
		var radial := Vector3(b[1] - a[1], a[0] - b[0], 0).normalized()
		var center := Vector3(p[0], p[1], 0) * 0.001
		var radius := float(p[2]) * 0.001
		for k: int in STEP:
			var phi := TAU * k / STEP
			var n := radial * cos(phi) + Vector3.BACK * sin(phi)
			var pos := center + radius * n
			vertices.append(pos)
			normals.append(n)
			colors.append(p[3])
			# The top follows the mounting point and slopes back parallel
			# to the board. Ease the sides away from its inner rim.
			shift.append(Vector3.RIGHT * 0.15 * clampf((center.y - 0.033) / 0.053, 0.0, 1.0))
			reach.append(Vector3.UP * 0.15 * minf(center.y / 0.086, 1.0))
			slope.append(Vector3.UP * pos.x * clampf((center.y - 0.012) / 0.074, 0.0, 1.0))
			var bend := clampf((absf(center.x) - 0.012) / 0.045, 0.0, 1.0)
			inset.append(Vector3.DOWN * 0.030 * bend * clampf((center.y - 0.012) / 0.058, 0.0, 1.0))
			var u := i * STEP
			var v := ((i + 1) % path.size()) * STEP
			var next := (k + 1) % STEP
			indices.append_array(PackedInt32Array([u+k, u+next, v+k, u+next, v+next, v+k]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
	var shapes: Array[Array] = []
	var deltas := PackedVector3Array()
	deltas.resize(normals.size())
	for name: StringName in [&"Shift", &"Reach", &"Slope", &"Inset"]:
		mesh.add_blend_shape(name)
	for offset: PackedVector3Array in [shift, reach, slope, inset]:
		var morph := []
		morph.resize(Mesh.ARRAY_MAX)
		morph[Mesh.ARRAY_VERTEX] = offset
		morph[Mesh.ARRAY_NORMAL] = deltas
		shapes.append(morph)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.65
	material.metallic = 0.17
	mesh.surface_set_material(0, material)
	return mesh
