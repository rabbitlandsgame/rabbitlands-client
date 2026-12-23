extends RefCounted
## Fit long Human trousers under the actual opening of equipped boots.
## These measurements are in the common Human rest frame. The highest
## vertex often belongs to a knee guard, spur or flared decorative edge.
const LODS := preload("res://src/actors/wardrobe_shirt_fit.gd")
const REST_COORDS := preload("res://src/actors/mesh_rest_coordinates.gd")
const SHAFT := preload("res://src/actors/worn_shaft.gd")
const ORIGINAL := &"untucked_legwear_source"
const LIMIT := 96
const FIRST := 192
# Effective shaft height in centimeters, from horizontal sections on
# both sides of the 64 Human boot variants. The low shoe leaves the
# native ankle cut exposed. The eight rolled sabatons share one mouth.
const HEIGHTS := [
	31, 32, 38, 40, 32, 38, 33, 34, 32, 37, 40, 38, 36, 34, 39, 36,
	37, 43, 40, 39, 45, 40, 42, 40, 42, 32, 41, 35, 40, 38, 32, 40,
	 0, 27, 24, 25, 33, 24, 28, 26, 29, 31, 37, 30, 29, 30, 30, 22,
	39, 40, 45, 48, 45, 49, 47, 48, 30, 40, 38, 37, 35, 38, 38, 38,
]
static var _cuts: Dictionary = {}


static func clear() -> void:
	_cuts.clear()


## Apply once before interning the rebound skin. Keep the sleeve inside
## the heel even when the forefoot rolls up. Rolled sabatons already have
## this inset baked into both the geometry and the ankle weights.
static func fit_lining(lining: Skin, boot: int) -> void:
	if boot < FIRST or boot >= FIRST + HEIGHTS.size():
		return
	var inset := Vector3(.60, .86, .65)
	var depth := -.040 if boot == 203 else -.053
	if boot in [193, 194, 195, 197, 198, 199, 200]:
		inset = Vector3(.53, .82, .56)
		depth = -.066
	elif boot in [224, 239]:
		inset.y = .74
	var basis := Basis.from_scale(inset)
	for index: int in lining.get_bind_count():
		var name := String(lining.get_bind_name(index))
		if not (name.ends_with("_l") or name.ends_with("_r")):
			continue
		var axis := Vector3(.089 if name.ends_with("_l") else -.089, .190, depth)
		var local := Transform3D(basis, axis - basis * axis)
		lining.set_bind_pose(index, lining.get_bind_pose(index) * local)


class Cuff:
	var boot_axis := PackedVector2Array()
	var leg_axis := PackedVector2Array()
	var height := .33
	var radius := Vector2(.056, .067)
	var depth := -.052
	var lateral := .092
	var reach := 0.0
	var ankle := -.063

	func _init(boot: int, male: bool) -> void:
		ankle = -.075 if male else -.063
		depth = -.069 if male else -.052
		if boot < FIRST:
			return
		height = .01 * float(HEIGHTS[boot - FIRST])
		if boot >= 240 and boot <= 247:
			radius = Vector2(.063, .063)
		else:
			depth = -.056 if male else -.044
			if (boot >= 209 and boot <= 216) or boot in [196, 239]:
				radius = Vector2(.043, .055)
		# Sloping cuts need extra room above the back edge.
		if boot in [192, 195, 196, 208, 210, 211, 212, 213, 214, 216,
				217, 218, 219, 222, 226, 239, 243]:
			reach = .030
		if boot in [195, 217, 218, 219]:
			lateral = .081
		if boot in [192, 193, 195, 196, 198, 199]:
			depth = -.041 if male else -.035
		elif boot == 219:
			depth = -.023 if male else -.019
		elif boot in [211, 213]:
			depth = -.049 if male else -.034
		elif boot == 208:
			depth = -.037 if male else -.021
		elif boot in [201, 241]:
			depth = -.081 if male else -.061
		if boot in [192, 195, 196, 201, 208, 217, 218, 219, 222, 232, 239, 241]:
			radius -= Vector2(.007, .008)
		elif boot in [211, 214, 226, 243]:
			radius -= Vector2(.004, .005)

	func tuck(p: Vector3, side: float) -> Vector3:
		var amount := 1.0 - smoothstep(height - .012 + reach, height + .082 + reach, p.y)
		var opening := smoothstep(height - .131, height + .004 + reach, p.y)
		var end := Vector2(.028, .035).lerp(radius, opening)
		var below := maxf(0.0, minf(.377, height - .069) - p.y)
		# Gather the hem above the heel. The rational falloff preserves
		# the order of rows instead of crushing them onto one plane.
		var y := p.y + below - below / (1.0 + below / .090)
		var center := lateral * side
		# Recover the original fold, then center it in the worn boot.
		# Otherwise both pieces' corrections would accumulate inside it.
		var source := SHAFT.shift(leg_axis, p.x, p.y)
		var d := Vector2((p.x - center - source.x) / .056, (p.z - ankle - source.y - .14 * (p.y - .237)) / .066)
		var r2 := d.length_squared()
		var r4 := r2 * r2
		d /= sqrt(sqrt(sqrt(1.0 + r4 * r4)))
		var fitted := Vector2(center, depth + .10 * (y - height)) + d * end
		fitted += SHAFT.shift(boot_axis, center, y)
		return Vector3(lerpf(p.x, fitted.x, amount), y, lerpf(p.z, fitted.y, amount))


	func underlayer(source: Skin) -> Skin:
		# The dense inner sleeve is already closed and follows the knee.
		# Narrow it about each calf in the rest frame. Preserve the waist
		# fit and let the existing thigh weights ease off the inset.
		var result := source.duplicate() as Skin
		var lift := clampf(1.0 - (height - .233) * 1.72, .57, 1.0)
		var basis := Basis.from_scale(Vector3(.49, lift, .52))
		for i: int in result.get_bind_count():
			var name := String(result.get_bind_name(i))
			if not (name.begins_with("calf_") or name.begins_with("foot_") or name.begins_with("ball_")):
				continue
			var hand := 1.0 if name.ends_with("_l") else -1.0
			var from := Vector3(.091 * hand, .485, ankle + .007)
			var to := Vector3(lateral * hand, .485, depth - .005)
			var local := Transform3D(basis, to - basis * from)
			result.set_bind_pose(i, source.get_bind_pose(i) * local)
		return result


static func _fit_surface(arrays: Array, sides: PackedFloat32Array, cuff: Cuff) -> bool:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if points.is_empty() or arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
		return false
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var normals := PackedVector3Array()
	if arrays[Mesh.ARRAY_NORMAL] != null:
		normals = arrays[Mesh.ARRAY_NORMAL]
	var tangents := PackedFloat32Array()
	if arrays[Mesh.ARRAY_TANGENT] != null:
		tangents = arrays[Mesh.ARRAY_TANGENT]
	@warning_ignore("integer_division")
	var stride := joints.size() / points.size()
	var high := cuff.height + .082 + cuff.reach
	for i: int in points.size():
		var p := points[i]
		if p.y >= high:
			continue
		# A crossing fold may sit on the other side of the center line.
		var first := i * stride
		var side := 0.0
		for j: int in range(first, first + stride):
			side += weights[j] * sides[joints[j]]
		if absf(side) < .1:
			continue
		side = signf(side)
		var moved := cuff.tuck(p, side)
		points[i] = moved
		if p.y < cuff.height - .085 or normals.size() != points.size():
			continue
		# Transport the authored shading basis through the visible fold.
		var e := .0001
		var jacobian := Basis((cuff.tuck(p + Vector3.RIGHT * e, side) - moved) / e,
			(cuff.tuck(p + Vector3.UP * e, side) - moved) / e,
			(cuff.tuck(p + Vector3.BACK * e, side) - moved) / e)
		if jacobian.determinant() < .0001:
			continue
		normals[i] = (jacobian.inverse().transposed() * normals[i]).normalized()
		if tangents.size() == 4 * points.size():
			var t := Vector3(tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2])
			t = (jacobian * t).normalized()
			for j: int in 3:
				tangents[4 * i + j] = t[j]
	arrays[Mesh.ARRAY_VERTEX] = points
	if not normals.is_empty():
		arrays[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangents
	return true


static func _make(source: ArrayMesh, skin: Skin, cuff: Cuff) -> ArrayMesh:
	var sides := PackedFloat32Array()
	for i: int in skin.get_bind_count():
		var bone := String(skin.get_bind_name(i))
		sides.append(1.0 if bone.ends_with("_l") else (-1.0 if bone.ends_with("_r") else 0.0))
	var result := ArrayMesh.new()
	result.resource_name = source.resource_name
	for i: int in source.get_surface_count():
		var arrays := source.surface_get_arrays(i)
		if not _fit_surface(arrays, sides, cuff):
			return source
		result.add_surface_from_arrays(source.surface_get_primitive_type(i), arrays, [],
			LODS._surface_lods(source, i), REST_COORDS.surface_flags(source.surface_get_format(i)))
		result.surface_set_material(i, source.surface_get_material(i))
		result.surface_set_name(i, source.surface_get_name(i))
	return result


static func restore(parts: Array) -> void:
	for piece: Node in parts:
		if piece is MeshInstance3D and piece.has_meta(ORIGINAL):
			var source: Resource = piece.get_meta(ORIGINAL)
			if source is Skin:
				piece.skin = source
			else:
				piece.mesh = source as Mesh
			piece.remove_meta(ORIGINAL)


## Reuse the same cut across actors. Swapping either slot always starts
## from that piece's unmodified source. A short shoe needs no adjustment.
static func fit(parts: Array, boot: int, male: bool, boots: Array = []) -> void:
	var rolled := boot >= 107 and boot <= 114
	var fitted := boot >= FIRST and boot < FIRST + HEIGHTS.size() and int(HEIGHTS[boot - FIRST]) > 0
	if not (fitted or rolled):
		restore(parts)
		return
	var cuff: Cuff = null
	for part: Node in parts:
		var piece := part as MeshInstance3D
		if piece == null or piece.skin == null or piece.mesh == null:
			continue
		if piece.has_meta("suppress_generated_backing") or not bool(piece.get_meta("leg_backing_with_boots", true)):
			continue
		var lining := piece.has_meta("leg_backing_with_boots")
		var base: Resource = piece.skin if lining else piece.mesh
		var source := piece.get_meta(ORIGINAL, base) as Resource
		var mesh := (piece.mesh if lining else source) as ArrayMesh
		if mesh == null or mesh.get_aabb().position.y >= .30 or mesh.get_blend_shape_count() != 0:
			continue
		piece.set_meta(ORIGINAL, source)
		var key := PackedInt64Array([source.get_instance_id(), 107 if rolled else boot, int(male)])
		if not _cuts.has(key):
			if _cuts.size() >= LIMIT:
				_cuts.erase(_cuts.keys()[0])
			if cuff == null:
				cuff = Cuff.new(boot, male)
				for shoe: Node in boots:
					if shoe.has_meta(SHAFT.AXIS):
						cuff.boot_axis = shoe.get_meta(SHAFT.AXIS)
						break
			cuff.leg_axis = piece.get_meta(SHAFT.AXIS, PackedVector2Array())
			_cuts[key] = cuff.underlayer(source as Skin) if lining else _make(mesh, piece.skin, cuff)
		if lining:
			piece.skin = _cuts[key] as Skin
		else:
			piece.mesh = _cuts[key] as ArrayMesh
