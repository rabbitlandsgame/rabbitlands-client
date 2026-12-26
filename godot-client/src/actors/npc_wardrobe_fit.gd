extends RefCounted
## Fitted layers below tunics and coats, before body refinement and footwear.
## Use the original skinned surface, material and LODs. No additional draws.
const LODS := preload("res://src/actors/mesh_lods.gd")
const FORMAT := preload("res://src/actors/mesh_rest_coordinates.gd")
const SHAFT := preload("res://src/actors/worn_shaft.gd")
const SOURCE := &"npc_waist_source"
const LIMIT := 128
const BELT_EDGE := Vector3(1.08, 1.13, .16)
const TRIMMED := &"npc_belt_edge"
enum Cut {
	BELT, SHORT, REGULAR, LONG, BARK, PLATE, LION, RIDER, COAT, CUFF, HIGH_LINING,
	MYCELARI_BELT, JACKET, OVERCOAT,
}
## Start and end height in metres, then width and depth taken in under the top.
const CUTS := {
	Cut.JACKET: Vector4(.687, .888, .26, .404),
	Cut.OVERCOAT: Vector4(.555, .822, .30, .44),
	Cut.SHORT: Vector4(.735, .941, .078, .24),
	Cut.REGULAR: Vector4(.635, .890, .195, .38),
	Cut.LONG: Vector4(.465, .778, .335, .48),
	Cut.BARK: Vector4(.420, .744, .35, .50),
	Cut.COAT: Vector4(.595, .83, .29, .445),
	Cut.PLATE: Vector4(.65, .86, .24, .36),
	Cut.LION: Vector4(.535, .837, .23, .47),
}
## A full suit may have several layers of metal around the hips. Leave
## more room for the lower guards below a short hem. The capelet ends
## above the waistband, so it needs no alteration. Named outfits use
## their own cuts and dyes in fit_legs().
const SHORT_HEMS := [
	189, 200, 201, 205, 206, 207, 209, 211, 213, 225, 232, 233, 234, 236, 237, 239, 242,
]
## Boot models with exposed lining or a split above the toe. Keep the
## full backing where it also closes the gaps behind the laces.
const INSET_BOOTS := [
	193, 195, 198, 199, 202, 203, 205, 207, 208, 216, 217, 218, 223,
	224, 226, 227, 232, 233, 234, 235, 238, 239, 248, 250, 251, 253,
]
## The rebased race hands stop at the old native cuffs. Continue the skin
## from inside a fitted sleeve into the palm, following the forearm, then
## the hand. The swatch and section at .717 match EquipmentForearmSkin.
## Each row is distance from centre, two radii and hand weight.
const WRIST := [
	Vector4(.648, .019, .021, 0.),
	Vector4(.680, .024, .027, .002),
	Vector4(.703, .024, .028, .031),
	Vector4(.717, .023, .027, .085),
	Vector4(.734, .024, .030, .280),
	Vector4(.747, .0255, .032, .462),
	Vector4(.757, .025, .034, .540),
	Vector4(.770, .022, .032, .646),
	Vector4(.785, .018, .025, .706),
	Vector4(.797, .008, .012, .766),
]
static var _meshes := {}

## Reviewed torso IDs mapped to their trouser IDs. Other pairs keep the authored fit.
const PAIRS := {
	184: [171],
	186: [171, 172, 173, 174],
	191: [175, 178],
	192: [195],
	201: [192],
	202: [191],
	208: [219],
	209: [219, 220, 221, 223],
	210: [220, 221, 224],
	212: [221],
	213: [224],
	216: [181, 182, 183],
	217: [180, 181, 183, 185],
	218: [181],
	220: [183],
	221: [182, 184],
	222: [179, 180, 181, 182, 183, 185, 244, 246, 249],
	223: [186],
	224: [227, 243],
	225: [227, 229, 230, 244, 247],
	226: [236],
	227: [229, 235, 243, 244, 246, 247],
	229: [229, 230, 232, 244, 247, 248],
	231: [227, 234],
	232: [241, 243, 244, 247, 248, 249],
	234: [240, 243, 244, 246, 248, 249],
	236: [173, 230, 235, 240, 241, 244, 247, 248, 249],
	239: [227, 234, 244, 246, 248, 249, 250],
	240: [235, 236, 237, 241, 247],
	241: [236, 240, 249],
	242: [235, 237, 238, 239, 241, 244, 246],
	243: [238],
	244: [239],
	245: [235, 240],
}

## Front plackets. Left and right edge UVs in ten-thousandths, from belt to crotch.
## These survive index reordering and are common to both cuts. The origin is
## a clean swatch on the same fabric atlas. A new layout skips the whole join.
const PLACKETS := {
	219: [Vector2(0.7402, 0.4277), [
		Vector4i(2565, 1337, 9602, 7012),
		Vector4i(2874, 1313, 2845, 868),
		Vector4i(3107, 1323, 3370, 5788),
		Vector4i(5660, 9311, 3561, 6054),
		Vector4i(5398, 9562, 3768, 6379),
	]],
	220: [Vector2(0.3467, 0.4746), [
		Vector4i(6195, 6145, 6195, 6145),
		Vector4i(6278, 2606, 6500, 6414),
		Vector4i(5931, 2630, 4103, 5467),
		Vector4i(8327, 6969, 3850, 5567),
		Vector4i(8264, 6600, 3499, 5509),
	]],
	221: [Vector2(0.7734, 0.293), [
		Vector4i(974, 6623, 7705, 9021),
		Vector4i(988, 6315, 8030, 8714),
		Vector4i(680, 6143, 8035, 8512),
		Vector4i(303, 6339, 4053, 7604),
		Vector4i(282, 6680, 4224, 7772),
		Vector4i(282, 6680, 4323, 7665),
		Vector4i(246, 7131, 4551, 8038),
	]],
	223: [Vector2(0.7393, 0.5986), [
		Vector4i(5790, 4738, 6104, 4735),
		Vector4i(5793, 5025, 6100, 5034),
		Vector4i(5456, 5041, 6100, 5034),
		Vector4i(5479, 5241, 5966, 5236),
		Vector4i(7997, 6845, 8105, 6672),
		Vector4i(7885, 6867, 5732, 5345),
	]],
	224: [Vector2(0.667, 0.5605), [
		Vector4i(6978, 9585, 6470, 9689),
		Vector4i(6978, 9585, 1848, 4248),
		Vector4i(6963, 8879, 9611, 8244),
		Vector4i(671, 8293, 9795, 8037),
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
	237: [Vector2(0.333, 0.4619), [
		Vector4i(5379, 8593, 276, 5273),
		Vector4i(3724, 9588, 276, 5273),
		Vector4i(3868, 9288, 716, 5273),
		Vector4i(4391, 6151, 3613, 9099),
	]],
	238: [Vector2(0.7295, 0.5557), [
		Vector4i(3860, 7008, 4213, 7084),
		Vector4i(3856, 7469, 1925, 838),
		Vector4i(4051, 7670, 2054, 638),
		Vector4i(4058, 7803, 2232, 268),
	]],
	239: [Vector2(0.4434, 0.6475), [
		Vector4i(1453, 9611, 1230, 9604),
		Vector4i(1567, 9314, 1174, 9327),
		Vector4i(1364, 8756, 1189, 9109),
		Vector4i(1258, 8567, 1128, 8929),
		Vector4i(1105, 8501, 1128, 8929),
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
	243: [Vector2(0.2109, 0.3447), [
		Vector4i(2450, 138, 4206, 6987),
		Vector4i(6356, 8850, 4147, 7230),
		Vector4i(6320, 9169, 4004, 7457),
		Vector4i(5503, 9439, 4004, 7457),
		Vector4i(5529, 9731, 3756, 7657),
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
	250: [Vector2(0.3779, 0.3086), [
		Vector4i(686, 1054, 4898, 1450),
		Vector4i(735, 1463, 5259, 1521),
		Vector4i(3530, 7157, 3512, 6734),
		Vector4i(3779, 7321, 3980, 6853),
		Vector4i(3779, 7321, 4042, 7250),
		Vector4i(3903, 7561, 4035, 7536),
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


static func fit_layers(pieces: Array, top: int, legs: int) -> void:
	var pair := top >= 184 and top <= 247 and top != 238 \
		and ((legs >= 171 and legs <= 202) or (legs >= 219 and legs <= 250))
	var cut := Cut.JACKET if top in SHORT_HEMS else Cut.OVERCOAT
	for piece: Node in pieces:
		var node := piece as MeshInstance3D
		if not is_instance_valid(node):
			continue
		# Restore even when the shirt is removed or a boot change switches
		# linings. Always derive a new cut from the original fitted mesh.
		restore(node)
		if pair and node.visible and node.skin != null:
			_fit(node, cut, node.has_meta("leg_backing_with_boots"), 0)


static func fit_legs(pieces: Array, top: int, legs: int, dyes: Dictionary) -> void:
	var matched: bool = PAIRS.has(top) and legs in PAIRS[top]
	var cut := Cut.REGULAR
	var riding_clasp := top in [242, 243] and legs in [237, 238, 239]
	# Room for the Bark knee guards and for pouches below the shorter tunics.
	if legs == 171:
		cut = Cut.BARK
	elif top in [209, 232, 234, 236] or (top == 239 and legs in [244, 248, 249, 250]) \
			or (top == 242 and not riding_clasp and legs != 246):
		cut = Cut.SHORT
	elif top in [186, 218, 240, 241] or legs in [178, 185, 227] \
			or (top == 221 and legs == 182) or (top == 229 and legs == 230):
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
		var profile := cut
		if outer and riding_clasp:
			profile = Cut.COAT if top == 243 else Cut.RIDER
		elif outer and top == 202:
			profile = Cut.LION
		elif top == 218 and lining:
			# Keep the lining high and wide enough inside the Palesteel hip plates.
			profile = Cut.PLATE
		elif lining and top in [210, 227]:
			# Continue inside the Splinted Vest and Brassbuckle Coat as the waist bends.
			profile = Cut.HIGH_LINING
		_fit(node, profile, lining, legs if outer else 0)
		# Chausses and riveted plates retain their original leather backing.
		# Elsewhere a flat brown tab needs the colour of the surrounding cloth.
		if (lining or seam) and node.has_meta(SOURCE) and dyes.has("pants") \
				and legs not in [219, 221, 223, 224]:
			var original := node.get_active_material(0) as StandardMaterial3D
			if original != null and original.albedo_texture == null:
				var cloth := original.duplicate() as StandardMaterial3D
				var shade := .35 if legs in [234, 244, 249] else .19
				cloth.albedo_color = (dyes.pants as Color).darkened(shade).lerp(original.albedo_color, .18)
				node.material_override = cloth


static func line_belt(node: MeshInstance3D, body: MeshInstance3D = null) -> void:
	var cut := Cut.MYCELARI_BELT if node.name == &"wardrobe_boots" else Cut.BELT
	var trim: ArrayMesh
	if cut == Cut.MYCELARI_BELT and body != null and node.skin != null and body.skin == node.skin \
			and body.transform.is_equal_approx(node.transform):
		trim = body.mesh as ArrayMesh
	_fit(node, cut, false, 0, Vector2.ZERO, trim)
	if trim != null and node.mesh != null and node.mesh.has_meta(TRIMMED):
		body.set_meta(SOURCE, [trim, body.material_override])
		body.mesh = node.mesh.get_meta(TRIMMED) as ArrayMesh


## The native trousers stop around 38 cm above the ground. Their own tall
## boots reach that edge. With a separate shoe, continue the existing hem
## inside its opening, keeping the trouser's bindings, dye and texture.
static func lengthen(node: MeshInstance3D, male: bool, ankle_shoe: bool) -> void:
	var cuff := Vector2(-.069 if male else -.052, .095 if ankle_shoe else .155)
	_fit(node, Cut.CUFF, false, 0, cuff)


## Keep the backing inside the tread as the foot rolls off the ground.
## Only adjust this new skin, before the actor interns the final binding.
static func inset_sole(lining: Skin, boot: int) -> void:
	# These three boots need a wider, flatter insert behind the toe seam.
	var toe := boot in [232, 235, 238]
	var basis := Basis.from_scale(Vector3(.96, .45, .48) if toe else Vector3(.62, .56, .63))
	for i in lining.get_bind_count():
		var bone := String(lining.get_bind_name(i))
		if not (bone.ends_with("_l") or bone.ends_with("_r")):
			continue
		var x := .089 if bone.ends_with("_l") else -.089
		var start := Vector3(x, 0., .080) if toe else Vector3(x, .134, -.053)
		var end := Vector3(x, -.002, .105) if toe else start
		var inset := Transform3D(basis, end - basis * start)
		lining.set_bind_pose(i, lining.get_bind_pose(i) * inset)


static func _fit(node: MeshInstance3D, cut: Cut, lining: bool, legs: int,
		cuff := Vector2.ZERO, trim: ArrayMesh = null) -> void:
	var source := node.mesh as ArrayMesh
	if source == null or source.get_surface_count() != 1 or source.get_blend_shape_count() \
			or source.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
		return
	var key := [source.get_instance_id(), cut, lining, legs, cuff]
	if trim != null:
		key.append(trim.get_instance_id())
	if not _meshes.has(key):
		var arrays := source.surface_get_arrays(0)
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_NORMAL] == null \
				or arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_INDEX] == null:
			return
		var lods := LODS.read(source, 0)
		var result := ArrayMesh.new()
		if cut in [Cut.BELT, Cut.MYCELARI_BELT]:
			_inner_hem(arrays, lods, cut == Cut.MYCELARI_BELT)
			if trim != null:
				var skin := _belt_edge(arrays, lods, trim)
				if skin != null:
					result.set_meta(TRIMMED, skin)
		else:
			if PLACKETS.has(legs):
				_join(arrays, lods, PLACKETS[legs])
			_taper(arrays, cut, lining, cuff)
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
	if profile == Cut.RIDER or profile == Cut.COAT:
		# Tuck the low clasp under the vest without raising the thigh plates.
		# The Bone Clasp Coat also needs clearance for the two rear straps.
		var rise := .114 * smoothstep(.680, .86, y) * (1. - smoothstep(.88, 1.095, y))
		return Vector3(1. - cut.z * fade, y + rise, 1. - cut.w * fade)
	var inset := .0
	if lining:
		if profile in [Cut.LONG, Cut.BARK, Cut.OVERCOAT, Cut.JACKET]:
			inset = .120 * smoothstep(.709, .880, y)
		else:
			inset = .215 * smoothstep(.680, .788, y)
	var lift := .024 * smoothstep(.78, .98, y) if lining else 0.
	if profile == Cut.HIGH_LINING:
		lift += .072 * smoothstep(.89, 1.04, y)
	return Vector3(1. - cut.z * fade - inset * .5, y + lift, 1. - cut.w * fade - inset)


## The Lion Cuisses have a raised clasp. Seat it below the Gilded Vine
## plate without lowering the side panels or moving the belt at the back.
static func _lion(p: Vector3, cut: Vector4) -> Vector3:
	var front := smoothstep(.005, .09, p.z) * (1. - smoothstep(.047, .190, absf(p.x)))
	var taper := smoothstep(cut.x, cut.y, p.y)
	var drop := .051 * front * smoothstep(.56, .905, p.y)
	return Vector3(p.x * (1. - cut.z * taper), p.y - drop,
		lerpf(p.z, -.018, taper * lerpf(cut.w, .11, front)))


## cuff.x is the calf depth and cuff.y is the new height of the hem.
static func _calf(p: Vector3, cuff: Vector2) -> Vector3:
	var axis := .093 * signf(p.x)
	var hem := .380 if cuff.y < .115 else .385
	var t := clampf((.515 - p.y) / (.515 - hem), 0., 1.)
	var y := p.y - (hem - cuff.y) * t * t * (2. - t)
	var radius := lerpf(.51, 1., smoothstep(cuff.y, .385, y))
	var ankle := 1. - smoothstep(.167, .445, y)
	return Vector3(axis + (p.x - axis) * radius - .008 * ankle * signf(p.x),
		y, lerpf(cuff.x, -.057, ankle) + (p.z - cuff.x) * radius)


static func _taper(arrays: Array, profile: Cut, lining: bool, cuff: Vector2) -> void:
	var shape := Cut.REGULAR if profile in [Cut.RIDER, Cut.HIGH_LINING] else profile
	var cut: Vector4 = CUTS.get(shape, Vector4.ZERO)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents := PackedFloat32Array()
	if arrays[Mesh.ARRAY_TANGENT] != null:
		tangents = arrays[Mesh.ARRAY_TANGENT]
	var start := minf(.68, cut.x) if lining else cut.x
	for i in points.size():
		var p := points[i]
		if (p.y >= .515 if profile == Cut.CUFF else p.y <= start):
			continue
		# Carry normals and tangents through the same rest-space deformation.
		var basis: Basis
		if profile == Cut.CUFF:
			points[i] = _calf(p, cuff)
			for j in 3:
				var step := Basis.IDENTITY[j] * .0005
				basis[j] = (_calf(p + step, cuff) - _calf(p - step, cuff)) * 1000.
		elif profile == Cut.LION:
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


## The native female Mycelari outfit has 22 triangles of the belt edge on
## the skin surface. Give them the leather swatch without moving either
## seam. Only mask the originals when the entire edge has been copied.
static func _belt_edge(arrays: Array, lods: Dictionary, body: ArrayMesh) -> ArrayMesh:
	if body.get_surface_count() == 0 or body.get_blend_shape_count() > 0 \
			or body.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES \
			or not LODS.read(body, 0).is_empty():
		return null
	var skin := body.surface_get_arrays(0)
	if skin[Mesh.ARRAY_INDEX] == null:
		return null
	var points: PackedVector3Array = skin[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = skin[Mesh.ARRAY_INDEX]
	# Keep all packed vertex data, including the head and neck, byte for
	# byte. Re-encoding those surfaces quantizes their normals a second time.
	var surfaces: Array = body.get("_surfaces")
	var first: Dictionary = surfaces[0].duplicate()
	var data: PackedByteArray = first.index_data
	var width := 2 if points.size() <= LODS.SHORT_INDEX_VERTICES else 4
	if data.size() != indices.size() * width:
		return null
	var kept := PackedByteArray()
	var start := 0
	var begin: int = arrays[Mesh.ARRAY_VERTEX].size()
	var band := [BELT_EDGE]
	var edge := PackedInt32Array()
	var faces := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		var center := (points[indices[i]] + points[indices[i+1]] + points[indices[i+2]]) / 3.
		if not TorsoBodyCover.covers(center, band):
			continue
		kept.append_array(data.slice(start, i * width))
		start = (i + 3) * width
		for j in 3:
			var vertex := indices[i+j]
			if not edge.has(vertex):
				edge.append(vertex)
			faces.append(begin + edge.find(vertex))
	if edge.size() != 37 or faces.size() != 22 * 3:
		return null
	const CHANNELS := [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]
	for slot: int in CHANNELS:
		if skin[slot] == null or arrays[slot] == null \
				or skin[slot].size() * begin != arrays[slot].size() * points.size():
			return null
	var copies := PackedInt32Array()
	copies.resize(edge.size())
	copies.fill(begin - 1) # The lining already uses the belt swatch.
	_append(arrays, lods, copies, faces)
	for slot: int in CHANNELS:
		var source: Variant = skin[slot]
		var values: Variant = arrays[slot]
		@warning_ignore("integer_division")
		var stride: int = source.size() / points.size()
		for i in edge.size():
			for j in stride:
				values[(begin + i) * stride + j] = source[edge[i] * stride + j]
		arrays[slot] = values
	kept.append_array(data.slice(start))
	first.index_count = indices.size() - faces.size()
	first.index_data = kept
	surfaces[0] = first
	var covered := FORMAT.copy_layout(body)
	covered.set("_surfaces", surfaces)
	return covered


## Fold a narrow strip inside the belt, using its own front waist binding.
## Keep the shared shirt and trouser vertices in place as the lining flexes.
static func _inner_hem(arrays: Array, lods: Dictionary, mycelari: bool) -> void:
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
	# The native belt curves forward and sits higher at the back.
	# Keep its lining below the shirt and inside the raised leg.
	var width := .106 if mycelari else .100
	var top := .080 if mycelari else .065
	var bottom := .091 if mycelari else .065
	var upper := Vector3(0, 1.120, .012) if mycelari else Vector3(0, 1.135, .018)
	var lower := Vector3(0, 1., 0) if mycelari else Vector3(0, .958, -.020)
	for i in SIDES:
		var angle := TAU * i / SIDES
		var x := sin(angle)
		var z := cos(angle)
		var j := begin + 2 * i
		points[j] = Vector3(width * x, 0, top * z) + upper
		points[j+1] = Vector3(width * x, 0, bottom * z) + lower
		normals[j] = Vector3(top * x, 0, width * z).normalized()
		normals[j+1] = Vector3(bottom * x, 0, width * z).normalized()
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals


static func fit_wrists(arrays: Array, lods: Dictionary, joints: Vector4i, male: bool) -> void:
	const SIDES := 16
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV,
			Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
		if arrays[slot] == null:
			return
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	var copies := PackedInt32Array()
	copies.resize(2 * SIDES * WRIST.size())
	var faces := PackedInt32Array()
	for side in 2:
		for row in WRIST.size() - 1:
			var first := count + (side * WRIST.size() + row) * SIDES
			for j in SIDES:
				var a := first + j
				var b := first + (j + 1) % SIDES
				faces.append_array(PackedInt32Array([a, a+SIDES, b, b, a+SIDES, b+SIDES]))
	_append(arrays, lods, copies, faces)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var tex: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	@warning_ignore("integer_division")
	var stride := bones.size() / points.size()
	var swatch := Vector2(.5459, .7385) if male else Vector2(.0693, .5657)
	# Fold the original ragged edge into the overlap. The two palms on
	# the male hand mesh have different offsets towards the thumb.
	for h in count:
		var p := points[h]
		var x := absf(p.x)
		if x < .700 or x > .781 or p.y < 1.35 or p.y > 1.52:
			continue
		var mix := smoothstep(.732 if male else .747, .758, x)
		var middle := Vector3(p.x, 1.435, (-.078 if p.x > 0. else -.055) if male else -.059)
		if mix < 1.:
			points[h] = middle.lerp(p, lerpf(.52, 1., mix))
		var u := (p - middle) * Vector3(0., 1., .57)
		if u.is_zero_approx():
			continue
		var normal := u.normalized().lerp(normals[h], smoothstep(.753, .781, x)).normalized()
		normals[h] = normal
		var tangent := Vector3(tangents[h*4], tangents[h*4+1], tangents[h*4+2])
		tangent = (tangent - normal * normal.dot(tangent)).normalized()
		for axis in 3:
			tangents[h*4+axis] = tangent[axis]
	var i := count
	for side in 2:
		var sign_x := 1. if side == 0 else -1.
		var wrist_z := -.0715 if male and side == 0 else -.0645
		var palm_z := (-.078 if side == 0 else -.054) if male else -.059
		for section: Vector4 in WRIST:
			var palm := smoothstep(.716, .775, section.x)
			var y := lerpf(1.4375, 1.434, palm)
			var z := lerpf(lerpf(-.068, wrist_z, smoothstep(.667, .717, section.x)), palm_z, palm)
			var ry := section.y * (1.06 if male else 1.)
			var rz := section.z * (lerpf(1.1, 1.24, palm) if male else 1.)
			for j in SIDES:
				var angle := sign_x * TAU * j / SIDES
				var c := cos(angle)
				var s := sin(angle)
				points[i] = Vector3(sign_x * section.x, y + c * ry, z + s * rz)
				normals[i] = Vector3(0, c * rz, s * ry).normalized()
				tex[i] = swatch - Vector2(.020 * c, 0)
				tangents[4*i] = sign_x
				tangents[4*i+1] = 0.
				tangents[4*i+2] = 0.
				tangents[4*i+3] = sign_x
				var first := i * stride
				bones[first] = joints[2*side]
				bones[first+1] = joints[2*side+1]
				weights[first] = 1. - section.w
				weights[first+1] = section.w
				for k in range(2, stride):
					bones[first+k] = 0
					weights[first+k] = 0.
				i += 1
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = tex
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
