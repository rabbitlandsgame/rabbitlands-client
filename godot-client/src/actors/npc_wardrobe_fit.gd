extends RefCounted
## Local alterations to the named wardrobe, before body refinement and footwear.
## Use the original skinned surface, material and LODs. No additional draws.
const LODS := preload("res://src/actors/mesh_lods.gd")
const FORMAT := preload("res://src/actors/mesh_rest_coordinates.gd")
const SHAFT := preload("res://src/actors/worn_shaft.gd")
const SOURCE := &"npc_waist_source"
const LIMIT := 128
enum Cut { BELT, SHORT, REGULAR, LONG, PLATE, LION }
## Start and end height in metres, then width and depth taken in under the top.
const CUTS := {
	Cut.SHORT: Vector4(.735, .941, .078, .24),
	Cut.REGULAR: Vector4(.635, .890, .195, .38),
	Cut.LONG: Vector4(.465, .778, .335, .48),
	Cut.PLATE: Vector4(.65, .86, .24, .36),
	Cut.LION: Vector4(.535, .837, .23, .47),
}
static var _meshes := {}

## Each pair was checked on the named wardrobe. Other equipment keeps its authored fit.
const PAIRS := {
	186: [171, 174],
	192: [195],
	202: [191],
	208: [219],
	209: [220],
	210: [220, 224],
	216: [181, 183],
	217: [181, 185],
	218: [181],
	222: [181],
	224: [227],
	225: [227, 229, 230, 244, 247],
	226: [236],
	229: [229, 230, 232, 244, 247, 248],
	231: [227, 234],
	232: [244, 248, 249],
	234: [240, 244, 246, 248, 249],
	236: [230, 240, 241, 244, 247, 249],
	239: [244, 249],
	240: [235, 236, 237],
	241: [236, 240, 249],
	242: [241, 244, 246],
	245: [235, 240],
}

## Front plackets. Left and right edge UVs in ten-thousandths, from belt to crotch.
## These survive index reordering and are common to both cuts. The origin is
## a clean swatch on the same fabric atlas. A new layout skips the whole join.
const PLACKETS := {
	220: [Vector2(0.3467, 0.4746), [
		Vector4i(6195, 6145, 6195, 6145),
		Vector4i(6278, 2606, 6500, 6414),
		Vector4i(5931, 2630, 4103, 5467),
		Vector4i(8327, 6969, 3850, 5567),
		Vector4i(8264, 6600, 3499, 5509),
	]],
	227: [Vector2(0.3496, 0.4658), [
		Vector4i(8341, 5013, 8753, 4862),
		Vector4i(6589, 351, 9663, 9988),
		Vector4i(5603, 7988, 5462, 7990),
		Vector4i(5685, 7832, 5547, 7869),
		Vector4i(6680, 3414, 5633, 7652),
	]],
	229: [Vector2(0.8262, 0.2021), [
		Vector4i(1738, 9060, 1738, 9505),
		Vector4i(8150, 9469, 5102, 6872),
		Vector4i(8274, 9691, 7624, 8091),
		Vector4i(8295, 9974, 810, 5234),
		Vector4i(3159, 7933, 611, 5378),
		Vector4i(3031, 8181, 611, 5378),
	]],
	230: [Vector2(0.3281, 0.4658), [
		Vector4i(8331, 1237, 1631, 2546),
		Vector4i(8588, 747, 1286, 2217),
		Vector4i(8588, 747, 1384, 1938),
		Vector4i(3312, 6559, 1209, 1860),
		Vector4i(3503, 6413, 9713, 8839),
	]],
	234: [Vector2(0.3467, 0.3623), [
		Vector4i(4414, 5809, 7678, 6707),
		Vector4i(4064, 5675, 509, 5035),
		Vector4i(1461, 2225, 7842, 9225),
		Vector4i(1122, 2188, 8160, 9342),
	]],
	235: [Vector2(0.5908, 0.6748), [
		Vector4i(8405, 3410, 8404, 3685),
		Vector4i(2170, 994, 331, 993),
		Vector4i(183, 968, 331, 993),
		Vector4i(73, 1313, 5890, 8392),
		Vector4i(5300, 6660, 5694, 8025),
	]],
	240: [Vector2(0.8994, 0.627), [
		Vector4i(1751, 1377, 1876, 1263),
		Vector4i(1989, 1581, 2110, 1440),
		Vector4i(2260, 1914, 8456, 1563),
		Vector4i(804, 547, 8456, 1563),
		Vector4i(7343, 5482, 8456, 1563),
	]],
	241: [Vector2(0.54980, 0.67188), [
		Vector4i(3017, 9598, 1136, 9595),
		Vector4i(3017, 9598, 1149, 8969),
		Vector4i(2980, 8810, 1388, 8812),
		Vector4i(5339, 4840, 2222, 4705),
	]],
	244: [Vector2(0.083, 0.9033), [
		Vector4i(4966, 5580, 5245, 5549),
		Vector4i(1823, 9113, 6068, 3745),
		Vector4i(1917, 8887, 5220, 6089),
		Vector4i(5035, 6436, 5114, 6448),
		Vector4i(5050, 6719, 5074, 6721),
	]],
	246: [Vector2(0.70410, 0.53809), [
		Vector4i(1201, 7751, 1793, 6076),
		Vector4i(1682, 656, 7331, 7741),
		Vector4i(6925, 5512, 4536, 7036),
		Vector4i(7076, 5846, 4548, 7374),
	]],
	247: [Vector2(0.2939, 0.5615), [
		Vector4i(8701, 5626, 8951, 5982),
		Vector4i(9021, 7557, 8756, 6128),
		Vector4i(8976, 7859, 8865, 6385),
		Vector4i(3146, 6830, 3036, 6644),
		Vector4i(3497, 6845, 3414, 6759),
	]],
	248: [Vector2(0.4453, 0.7998), [
		Vector4i(251, 2861, 172, 2706),
		Vector4i(442, 2860, 7475, 6261),
		Vector4i(825, 2981, 7521, 5946),
		Vector4i(1060, 2834, 7519, 5686),
		Vector4i(1243, 2838, 7537, 5488),
		Vector4i(7343, 2144, 5006, 5320),
	]],
	249: [Vector2(0.5068, 0.7139), [
		Vector4i(9228, 2293, 9207, 2581),
		Vector4i(9266, 1846, 3137, 9984),
		Vector4i(9247, 2239, 2881, 6901),
		Vector4i(3808, 8251, 3009, 6741),
		Vector4i(3627, 8103, 3177, 6725),
	]],
}

static func clear() -> void:
	_meshes.clear()


## A story change may replace the torso alone. Undo the previous fit even
## when the trousers, and thus their original MeshInstance3D, are retained.
static func restore(node: MeshInstance3D) -> void:
	if node.has_meta(SOURCE):
		var original: Array = node.get_meta(SOURCE)
		node.mesh = original[0]
		node.material_override = original[1]
		node.remove_meta(SOURCE)


static func fit_legs(pieces: Array, top: int, legs: int, dyes: Dictionary) -> void:
	var matched: bool = PAIRS.has(top) and legs in PAIRS[top]
	var cut := Cut.REGULAR
	if top in [209, 232, 234, 236, 239] or (top == 242 and legs != 246):
		cut = Cut.SHORT
	elif top in [186, 218, 240, 241] or legs in [185, 227]:
		cut = Cut.LONG
	for piece: Node in pieces:
		var node := piece as MeshInstance3D
		if not is_instance_valid(node):
			continue
		restore(node)
		if not matched or not node.visible or node.skin == null:
			continue
		var lining := node.has_meta("leg_backing_with_boots")
		var seam := String(node.name).ends_with("ReconstructedInseams")
		var outer := not lining and not seam
		var profile := Cut.LION if top == 202 and outer else cut
		if top == 218 and lining:
			# Keep the lining high and wide enough inside the Palesteel hip plates.
			profile = Cut.PLATE
		_fit(node, profile, lining, legs if outer else 0)
		if (lining or seam) and node.has_meta(SOURCE) and dyes.has("pants"):
			# The unpainted inner cloth used to show up as a brown tab.
			var original := node.get_active_material(0) as StandardMaterial3D
			if original != null and original.albedo_texture == null:
				var cloth := original.duplicate() as StandardMaterial3D
				var shade := .35 if legs in [234, 244, 249] else .19
				cloth.albedo_color = (dyes.pants as Color).darkened(shade).lerp(original.albedo_color, .18)
				node.material_override = cloth


static func line_belt(node: MeshInstance3D) -> void:
	_fit(node, Cut.BELT, false, 0)


static func _fit(node: MeshInstance3D, cut: Cut, lining: bool, legs: int) -> void:
	var source := node.mesh as ArrayMesh
	if source == null or source.get_surface_count() != 1 or source.get_blend_shape_count() \
			or source.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
		return
	var key := [source.get_instance_id(), cut, lining, legs]
	if not _meshes.has(key):
		var arrays := source.surface_get_arrays(0)
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_NORMAL] == null \
				or arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_INDEX] == null:
			return
		var lods := LODS.read(source, 0)
		if cut == Cut.BELT:
			_inner_hem(arrays, lods)
		else:
			if PLACKETS.has(legs):
				_join(arrays, lods, PLACKETS[legs])
			_taper(arrays, cut, lining)
		var result := ArrayMesh.new()
		result.resource_name = source.resource_name
		LODS.add_surface(result, Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods,
			FORMAT.surface_flags(source.surface_get_format(0)))
		result.surface_set_material(0, source.surface_get_material(0))
		result.surface_set_name(0, source.surface_get_name(0))
		if source.has_meta(SHAFT.AXIS):
			result.set_meta(SHAFT.AXIS, source.get_meta(SHAFT.AXIS))
		if _meshes.size() >= LIMIT:
			_meshes.erase(_meshes.keys()[0])
		_meshes[key] = result
	node.set_meta(SOURCE, [source, node.material_override])
	node.mesh = _meshes[key]


## Offset only the overlapping part. The shorter workshirts expose more
## of the waistband than the long coats. The lining sits inside both.
static func _section(y: float, cut: Vector4, lining: bool, profile: Cut) -> Vector3:
	var fade := smoothstep(cut.x, cut.y, y)
	if profile == Cut.PLATE:
		return Vector3(1. - cut.z * fade, y + .036 * smoothstep(.78, .98, y), 1. - cut.w * fade)
	var inset := .0
	if lining:
		inset = .120 * smoothstep(.709, .880, y) if profile == Cut.LONG else .215 * smoothstep(.680, .788, y)
	return Vector3(1. - cut.z * fade - inset * .5,
		y + (.024 * smoothstep(.78, .98, y) if lining else 0.),
		1. - cut.w * fade - inset)


## The Lion Cuisses have a raised clasp. Seat it below the Gilded Vine
## plate without lowering the side panels or moving the belt at the back.
static func _lion(p: Vector3, cut: Vector4) -> Vector3:
	var front := smoothstep(.005, .09, p.z) * (1. - smoothstep(.047, .190, absf(p.x)))
	var taper := smoothstep(cut.x, cut.y, p.y)
	var drop := .051 * front * smoothstep(.56, .905, p.y)
	return Vector3(p.x * (1. - cut.z * taper), p.y - drop,
		lerpf(p.z, -.018, taper * lerpf(cut.w, .11, front)))


static func _taper(arrays: Array, profile: Cut, lining: bool) -> void:
	var cut: Vector4 = CUTS[profile]
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents := PackedFloat32Array()
	if arrays[Mesh.ARRAY_TANGENT] != null:
		tangents = arrays[Mesh.ARRAY_TANGENT]
	var start := minf(.68, cut.x) if lining else cut.x
	for i in points.size():
		var p := points[i]
		if p.y <= start:
			continue
		# Carry normals and tangents through the same rest-space deformation.
		var basis: Basis
		if profile == Cut.LION:
			points[i] = _lion(p, cut)
			for j in 3:
				var step := Basis.IDENTITY[j] * .001
				basis[j] = (_lion(p + step, cut) - _lion(p - step, cut)) * 500.
		else:
			var scale := _section(p.y, cut, lining, profile)
			var slope := (_section(p.y + .001, cut, lining, profile)
				- _section(p.y - .001, cut, lining, profile)) * 500.
			var axis := Vector3(p.x, 1., p.z + .018)
			points[i] = scale * axis - Vector3(0, 0, .018)
			basis = Basis(Vector3.RIGHT * scale.x, axis * slope, Vector3.BACK * scale.z)
		normals[i] = (basis.inverse().transposed() * normals[i]).normalized()
		if not tangents.is_empty():
			var t := Vector3(tangents[4*i], tangents[4*i+1], tangents[4*i+2])
			t = (basis * t).normalized()
			for j in 3:
				tangents[4*i+j] = t[j]
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangents


## Copy all channels, including four- or eight-weight skins, so the sides
## of a joined panel stay attached in motion. Keep the join at every LOD.
static func _append(arrays: Array, lods: Dictionary, copies: PackedInt32Array,
		faces: PackedInt32Array) -> void:
	var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	for channel in Mesh.ARRAY_INDEX:
		var values: Variant = arrays[channel]
		if values == null:
			continue
		@warning_ignore("integer_division")
		var stride: int = values.size() / count
		values.resize((count + copies.size()) * stride)
		for i in copies.size():
			for j in stride:
				values[(count + i) * stride + j] = values[copies[i] * stride + j]
		arrays[channel] = values
	arrays[Mesh.ARRAY_INDEX] += faces
	for distance: Variant in lods:
		lods[distance] += faces


static func _join(arrays: Array, lods: Dictionary, spec: Array) -> void:
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var vertices := {}
	for i in uv.size():
		var key := Vector2i(roundi(uv[i].x * 10000.), roundi(uv[i].y * 10000.))
		vertices[key] = i if not vertices.has(key) else -1
	var copies := PackedInt32Array()
	var faces := PackedInt32Array()
	var last := Vector2i(-1, -1)
	for row: Vector4i in spec[1]:
		var pair := Vector2i()
		for side in 2:
			var key := Vector2i(row[2*side], row[2*side+1])
			var vertex := int(vertices.get(key, -1))
			if vertex < 0:
				return
			if not copies.has(vertex):
				copies.append(vertex)
			pair[side] = uv.size() + copies.find(vertex)
		if last.x >= 0:
			if last.x != pair.x and pair.x != pair.y and last.x != pair.y:
				faces.append_array(PackedInt32Array([last.x, pair.y, pair.x]))
			if last.y != pair.y and last.x != last.y and last.x != pair.y:
				faces.append_array(PackedInt32Array([last.x, last.y, pair.y]))
		last = pair
	var begin := uv.size()
	_append(arrays, lods, copies, faces)
	uv = arrays[Mesh.ARRAY_TEX_UV]
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in range(begin, uv.size()):
		uv[i] = spec[0] + Vector2(points[i].x, .842 - points[i].y) * .39
	arrays[Mesh.ARRAY_TEX_UV] = uv



## The fitted shirt, belt and trousers end on separate animated edges.
## Fold a narrow strip inside the belt, using its own front waist binding.
## The native Mycelari belt is part of wardrobe_pants.
static func _inner_hem(arrays: Array, lods: Dictionary) -> void:
	const SIDES := 16
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var anchor := 0
	var front := Vector3(0, 1.078, .115)
	for i in points.size():
		if points[i].distance_squared_to(front) < points[anchor].distance_squared_to(front):
			anchor = i
	var begin := points.size()
	var copies := PackedInt32Array()
	copies.resize(SIDES * 2)
	copies.fill(anchor)
	var faces := PackedInt32Array()
	for i in SIDES:
		var a := begin + 2 * i
		var b := begin + 2 * ((i + 1) % SIDES)
		faces.append_array(PackedInt32Array([a, b, b+1, a, b+1, a+1]))
	_append(arrays, lods, copies, faces)
	points = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in SIDES:
		var angle := TAU * i / SIDES
		var rim := Vector3(.100 * sin(angle), 0, .065 * cos(angle))
		var j := begin + 2 * i
		points[j] = rim + Vector3(0, 1.135, .018)
		points[j+1] = rim + Vector3(0, .958, -.020)
		normals[j] = Vector3(.065 * sin(angle), 0, .100 * cos(angle)).normalized()
		normals[j+1] = normals[j]
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
