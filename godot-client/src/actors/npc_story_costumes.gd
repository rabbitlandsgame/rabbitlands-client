extends RefCounted
## Story roles on single-surface creature rigs. All fitting is in bind space.
## Keep the original PBR maps, skeleton, LOD indices and animated skin.
const LODS := preload("res://src/actors/mesh_lods.gd")
const FORMAT := preload("res://src/actors/mesh_rest_coordinates.gd")
const GOBLIN := "res://assets/actors/native/creatures/mire_goblin.glb"
const RABBIT := "res://assets/actors/native/creatures/basic_expansion/rabbit.glb"
# Eye midpoint and local axes of the turned face in the imported rest pose.
const EYES := Vector3(.081, 1.332, .571)
const HEAD := Basis(Vector3(.9706, -.0799, -.2272), Vector3(.0778, .9968, -.0182), Vector3(.228, 0, .9737))
# Width at the cheeks, length of the nose, lift at the ear tips (metres).
# The dyes multiply the original painted skin, loincloth and belt separately.
const ROLES := {
	"goblin guard": {"face": Vector3(.032, -.041, -.103), "skin": Color(.38, .86, 1.0),
		"cloth": Color(.32, .70, 1.0), "belt": Color(1.0, .76, .32)},
	"goblin abductor": {"face": Vector3(-.026, .046, .087), "skin": Color(1.0, .60, .39),
		"cloth": Color(1.0, .32, .19), "belt": Color(.45, .34, .23)},
	"goblin raider": {"face": Vector3(.006, .010, -.036), "skin": Color(.77, 1.0, .56), "ochre": true,
		"cloth": Color(.95, .72, .24), "belt": Color(.30, .46, .64)},
}
static var _costumes := {}


static func clear() -> void:
	_costumes.clear()


static func apply(dto: Dictionary, scene: String, model: Node3D) -> void:
	if model == null or int(dto.get("kind", -1)) != 2:
		return
	var type := int(dto.get("actor_type", -1))
	if type != 624 and type != 685:
		return
	var key := str(dto.get("name", "")).strip_edges().to_lower()
	var rabbit := type == 685 and key == "button" and scene == RABBIT
	if not rabbit and (type != 624 or scene != GOBLIN or not ROLES.has(key)):
		return
	for obj in model.find_children("*", "MeshInstance3D", true, false):
		var item := obj as MeshInstance3D
		var source := item.mesh as ArrayMesh
		if source == null or item.skin == null or source.get_surface_count() != 1 or source.get_blend_shape_count() != 0:
			continue
		# Any new delivery needs a new fitting. Leave unknown meshes alone.
		if source.surface_get_array_len(0) != (3849 if rabbit else 4919) \
				or not is_equal_approx(source.get_aabb().end.y, .99804723 if rabbit else 1.7000121):
			continue
		var material := item.get_active_material(0) as StandardMaterial3D
		if material == null or material.vertex_color_use_as_albedo:
			continue
		var fit: Dictionary = _costumes.get(key, {})
		if fit.get("source") != source:
			var finish := material.duplicate() as StandardMaterial3D
			finish.vertex_color_use_as_albedo = true
			finish.vertex_color_is_srgb = false
			fit = {"source": source, "mesh": _fit(source, key), "finish": finish}
			_costumes[key] = fit
		item.mesh = fit.mesh
		item.set_surface_override_material(0, fit.finish)
		return


static func _offset(p: Vector3, edit: Vector3) -> Vector3:
	var side := absf(p.x)
	var ear := smoothstep(.21, .73, side) * smoothstep(-.42, -.30, p.z) * smoothstep(-.13, .02, p.y)
	var cheek := (1.0 - smoothstep(.075, .24, absf(p.y + .052))) * smoothstep(-.22, -.045, p.z)
	var nose := smoothstep(.045, .152, p.z) * (1.0 - smoothstep(-.05, .018, p.y))
	return HEAD * Vector3(p.x * 6.0 * edit.x * cheek, edit.z * ear - .38 * edit.y * nose, edit.y * nose)


static func _pigment(v: Vector3, row: Dictionary) -> Color:
	# Preserve the painted eyes and bone clasp. The belt wraps the sloped waist.
	var waist := v.y + v.z * .22
	var edge := (1.0 - smoothstep(-.25, -.14, v.z)) * (1.0 - smoothstep(.23, .34, absf(v.x)))
	var cloth := edge * smoothstep(.28, .47, v.y) * (1.0 - smoothstep(.88, .982, waist))
	var belt := smoothstep(.807, .864, waist)
	var p := (v - EYES) * HEAD
	var socket := Vector3(absf(p.x) - .075, p.y, p.z)
	var skin: Color = Color.WHITE.lerp(row.skin, smoothstep(.037, .088, socket.length()))
	if row.has("ochre") and p.z > -.10:
		# An ochre stroke from temple to cheek. Leave the eyeball alone.
		var width := absf(p.x - .141 - p.y * .46)
		var line := (1.0 - smoothstep(.011, .036, width)) * (1.0 - smoothstep(.08, .126, absf(p.y)))
		skin = skin.lerp(Color(.93, .12, .06), line * smoothstep(.028, .057, socket.length()))
	return skin.lerp((row.cloth as Color).lerp(row.belt, belt), cloth)


static func _pelt(v: Vector3) -> Color:
	# Button's dark ear tips, one russet eye patch, pale bib and white socks.
	var tips := smoothstep(.78, .94, v.y)
	var patch := 1.0 - smoothstep(.047, .092, v.distance_to(Vector3(.068, .612, .398)))
	var saddle := (1.0 - smoothstep(-.12, .20, v.z)) * smoothstep(.13, .39, v.y)
	var coat := Color.WHITE.lerp(Color(.49, .32, .26), saddle)
	return coat.lerp(Color(.16, .13, .14), maxf(tips, .80 * patch))


static func _fit(source: ArrayMesh, key: String) -> ArrayMesh:
	var row: Dictionary = ROLES.get(key, {})
	var arrays := source.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	var tints := PackedColorArray()
	tints.resize(vertices.size())
	const STEP := .0005
	for i in vertices.size():
		var v := vertices[i]
		if row.is_empty():
			tints[i] = _pelt(v)
			continue
		tints[i] = _pigment(v, row)
		if v.y < .98 or v.z < .04:
			continue
		var p := (v - EYES) * HEAD
		var delta := _offset(p, row.face)
		if delta.is_zero_approx():
			continue
		vertices[i] += delta
		var jacobian := Basis.IDENTITY
		for axis in 3:
			var step := Basis.IDENTITY[axis] * STEP
			jacobian[axis] += (_offset(p + step * HEAD, row.face) - delta) / STEP
		normals[i] = (jacobian.inverse().transposed() * normals[i]).normalized()
		if tangents.size() == 4 * vertices.size():
			var t := Vector3(tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2])
			t = (jacobian * t).normalized()
			for axis in 3:
				tangents[4 * i + axis] = t[axis]
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_COLOR] = tints
	var fit := ArrayMesh.new()
	fit.resource_name = source.resource_name
	LODS.add_surface(fit, source.surface_get_primitive_type(0), arrays, [], LODS.read(source, 0),
		FORMAT.surface_flags(source.surface_get_format(0)))
	fit.surface_set_name(0, source.surface_get_name(0))
	fit.surface_set_material(0, source.surface_get_material(0))
	return fit
