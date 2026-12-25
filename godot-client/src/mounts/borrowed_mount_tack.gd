extends Node3D
## Reuses the imported pony saddle's actual vertices, UVs and PBR maps.
## Only saddle-owned triangles are copied; neither source GLB is modified.
const Islands := preload("res://src/actors/mesh_islands.gd")
const Materials := preload("res://src/mounts/mount_materials.gd")
var rig: Skeleton3D
var bone := -1
var rest_inverse := Transform3D.IDENTITY
var triangle_count := 0
var vertex_count := 0

# Measurements from the imported Bone_021 attachment in the pony's rest
# frame. The front two girths stay against the belly. Only the rear leather
# and the irons follow the rider's foot targets.
const IRON := Vector3(0.311, -0.61, -0.172)
const SOLE_METRES := Vector3(0.014, -0.109, 0.031)

enum Part { STRAP, PANEL, SEAT, METAL }

class Fit:
	var scale: Vector3
	var girth: float
	var foot: Vector3
	var skirt: float
	var pitch: float
	var panel: Vector2
	var cinch: Vector2
	var front: float
	var overlap: float

	# Rest cross sections of the three leather bands, rear to front. Each
	# band has its own centre and radii on the original Bone_021 saddle.
	const BANDS := [Vector4(-.001, -.3455, .2811, .3345), Vector4(-.0053, -.3636, .3105, .3282),
		Vector4(-.0067, -.3531, .2904, .3507)]
	var barrel := Vector4.ZERO

	func _wrap_band(p: Vector3) -> Vector3:
		# Transfer the original angular coordinate and leather thickness to
		# a round chest. Scaling from the saddle tree alone buries the belts.
		var band := 0 if p.z < -.11 else (1 if p.z < 0 else 2)
		var rest: Vector4 = BANDS[band]
		var radius := (Vector2(p.x, p.y) - Vector2(rest.x, rest.y)) / Vector2(rest.z, rest.w)
		var padding := (radius.length() - 1.0) * (.17 if band == 1 else .24)
		var direction := radius.normalized()
		# Round the lower arc under the belly. Curve both girths behind
		# the shoulder so the forward paw can fold and reach past them.
		var down := -direction.y
		var wrap := smoothstep(-.27, .47, down)
		padding -= .009 + (.027 + .008 * band) * smoothstep(.08, .86, down)
		padding += (.025 if band == 2 else .017) * smoothstep(.93, 1.0, down)
		if band > 0:
			padding += .006 * wrap
		if band == 2:
			padding += .018 * smoothstep(.11, .36, down) * (1.0 - smoothstep(.61, .96, down))
		var pos := Vector2(barrel.x, barrel.y) + direction * (Vector2(barrel.z, barrel.w) + Vector2.ONE * padding)
		var z := p.z * scale.z
		if band == 0:
			# Pull out only the leather beside the eye of the stirrup, leaving
			# the return under the belly in the same plane as the buckle.
			var pull := 1.0 - smoothstep(.015, .294, absf(pos.y - foot.y - .113))
			pos.x += signf(p.x) * pull * (foot.x - barrel.z + .024)
			z += (foot.z - IRON.z * scale.z - .031) * pull
		else:
			z += ((.038 if band == 1 else .0) - .102 * wrap) * scale.z
		return Vector3(pos.x, pos.y, z)

	func _init(profile: Dictionary, mount: Dictionary, metres: float) -> void:
		var contour: Array = profile.get("barrelNative", [])
		if contour.size() == 4:
			barrel = Vector4(contour[0], contour[1], contour[2], contour[3])
		scale = _v(profile.scale)
		girth = scale.y * float(profile.get("dropScale", 1.0))
		skirt = float(profile.get("skirtDropNative", 0.0))
		pitch = float(profile.get("pitch", 0.0))
		var flare: Array = profile.get("panelFlareMetres", [0.0, 0.0])
		panel = Vector2(flare[0], flare[1]) / metres
		cinch = Vector2(profile.get("girthFlareMetres", 0.0), profile.get("girthDropMetres", 0.0)) / metres
		front = float(profile.get("breastFlareMetres", 0.0)) / metres
		overlap = .015 / metres
		foot = IRON * Vector3(scale.x, girth, scale.z)
		if mount.has("footOffsetMetres") and mount.has("seatPositionNative"):
			foot = _v(mount.seatPositionNative) - _v(profile.positionNative) \
				+ (_v(mount.footOffsetMetres) + SOLE_METRES) / metres

	static func _v(a: Array) -> Vector3:
		return Vector3(a[0], a[1], a[2])

	func point(p: Vector3, part: int) -> Vector3:
		if part == Part.STRAP and barrel.z > 0 and barrel.w > 0:
			return _wrap_band(p)
		var iron := part == Part.METAL
		var rear := 1.0 if iron else 1.0 - smoothstep(-0.145, -0.085, p.z)
		var down := smoothstep(0.084, 0.50, -p.y)
		var pull := rear * down
		# Keep the upper leather close to the ribs until it clears the panel.
		var spread := rear * smoothstep(.153, .493, -p.y)
		var x := p.x * lerpf(scale.x, foot.x / IRON.x, spread)
		var z := p.z * scale.z + pull * (foot.z - IRON.z * scale.z)
		var outer := smoothstep(0.08 * foot.x, 0.88 * foot.x, absf(x))
		var drop := lerpf(girth, foot.y / IRON.y, rear * outer)
		var y := p.y * (scale.y if p.y >= 0.0 else drop)
		var wrap := skirt * smoothstep(0.01, 0.325, absf(p.x))
		y += (pitch * (p.z - IRON.z) * scale.z - wrap) * (1.0 - down) * (1.0 - down)
		# Clear the flanks without changing the seat or the sole under the boot.
		# The left and right flaps drape differently around folded wings.
		var side := smoothstep(.058, .24, absf(p.x))
		var flap := panel.x if p.x < 0.0 else panel.y
		var flare := lerpf(flap, cinch.x, smoothstep(.274, .458, -p.y)) * smoothstep(.045, .165, -p.y)
		var under := smoothstep(.409, .679, -p.y)
		var taper := smoothstep(.478, .588, -p.y) if iron else smoothstep(.524, .709, -p.y)
		x += signf(p.x) * side * (1.0 - taper) * flare
		if part == Part.PANEL:
			# Level the hem above the boot even on a deep-bodied animal.
			y += p.y * (minf(girth, foot.y / IRON.y) - drop) - overlap * smoothstep(.0, .19, absf(p.x))
		elif part == Part.STRAP:
			# Run the leather behind the panel down to the eye of the stirrup.
			var tuck := smoothstep(.036, .12, -p.y) * (1.0 - smoothstep(.304, .452, -p.y))
			x -= signf(p.x) * rear * tuck * .123 * foot.x
			var loop := rear * smoothstep(.339, .452, -p.y) * (1.0 - smoothstep(.51, .612, -p.y))
			x += signf(p.x) * loop * .036 * foot.x / IRON.x
			y += loop * .026 * foot.y
			var lower := smoothstep(.438, .566, -p.y) * (1.0 - smoothstep(.57, .709, -p.y))
			if p.z > 0.0:
				var ribs := smoothstep(.037, .214, -p.y) * (1.0 - smoothstep(.419, .68, -p.y))
				x += signf(p.x) * side * (lower * cinch.x + ribs * front)
			y -= cinch.y * under * (1.0 - rear * side)
		return Vector3(x, y, z)

	# The fit is non-uniform. Transform normals by the inverse transpose
	# and tangents by the forward differential, once at bind time.
	func differential(p: Vector3, part: int, q: Vector3) -> Basis:
		const STEP := 0.0005
		return Basis(
			(point(p + Vector3.RIGHT * STEP, part) - q) / STEP,
			(point(p + Vector3.UP * STEP, part) - q) / STEP,
			(point(p + Vector3.BACK * STEP, part) - q) / STEP)


# Tag components using bind coordinates on both sides of each UV seam.
static func _sections(points: PackedVector3Array, indices: PackedInt32Array, anchor: Vector3) -> PackedFloat32Array:
	var keys := Islands.labels(points, indices)
	var bounds := {}
	for i in points.size():
		var key := keys[i]
		var extent: Vector2 = bounds.get(key, Vector2(INF, -INF))
		bounds[key] = Vector2(minf(extent.x, points[i].y), maxf(extent.y, points[i].y))
	var result := PackedFloat32Array()
	result.resize(points.size() * 4)
	for i in points.size():
		var p := points[i] - anchor
		var range_y: Vector2 = bounds[keys[i]] - Vector2.ONE * anchor.y
		var kind := Part.STRAP
		if range_y.y < -.45:
			kind = Part.METAL
		elif range_y.y > .08:
			kind = Part.SEAT
		elif range_y.x > -.40:
			kind = Part.PANEL
		for axis in 3:
			result[4 * i + axis] = p[axis]
		result[4 * i + 3] = kind
	return result

static func _finish(material: Material, profile: Dictionary) -> Material:
	var source := material as StandardMaterial3D
	if source == null or source.albedo_texture == null or not profile.has("trimColour") \
			or source.metallic_texture == null or source.metallic_texture != source.roughness_texture \
			or not source.normal_enabled or source.normal_texture == null:
		return material
	var mat := ShaderMaterial.new()
	mat.shader = Materials.SADDLE
	mat.set_shader_parameter("paint", source.albedo_texture)
	mat.set_shader_parameter("surface_map", source.metallic_texture)
	mat.set_shader_parameter("leather_normal", source.normal_texture)
	mat.set_shader_parameter("normal_strength", source.normal_scale)
	mat.set_shader_parameter("trim", Color(profile.trimColour))
	return mat

# Each skin bind always names the same bone, including after retargeting.
static func _ownership(skin: Skin, original: Skeleton3D, source_bone: int) -> PackedByteArray:
	var owned := PackedByteArray()
	owned.resize(skin.get_bind_count())
	for bind in owned.size():
		var name := skin.get_bind_name(bind)
		var joint := original.find_bone(name) if not name.is_empty() else skin.get_bind_bone(bind)
		while joint >= 0 and joint != source_bone:
			joint = original.get_bone_parent(joint)
		owned[bind] = 1 if joint == source_bone else 0
	return owned


func configure(target: Skeleton3D, profile: Dictionary, mount: Dictionary = {}) -> Array[String]:
	rig = target
	bone = rig.find_bone(str(profile.bone))
	if bone < 0:
		return ["Borrowed saddle attachment missing"]
	rest_inverse = rig.get_bone_global_rest(bone).affine_inverse()
	var source := GlbSceneCache.instantiate(str(profile.source))
	if source == null:
		return ["Borrowed saddle source missing"]
	var skeletons := source.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		source.free()
		return ["Borrowed saddle source skeleton missing"]
	var original := skeletons[0] as Skeleton3D
	var source_bone := original.find_bone(str(profile.sourceBone))
	if source_bone < 0:
		source.free()
		return ["Borrowed saddle ownership bone missing"]
	var anchor := original.get_bone_global_rest(source_bone).origin
	var point: Array = profile.positionNative
	var fit := Fit.new(profile, mount, maxf(0.001, rig.global_basis.y.length()))
	var destination := Vector3(point[0], point[1], point[2])
	for child: Node in original.get_children():
		if not child is MeshInstance3D:
			continue
		var mesh := child as MeshInstance3D
		if mesh.skin == null:
			continue
		var owned := _ownership(mesh.skin, original, source_bone)
		for surface: int in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var influences := joints.size() / vertices.size()
			var selected := PackedByteArray()
			selected.resize(vertices.size())
			for vertex: int in vertices.size():
				var ownership := 0.0
				for influence: int in influences:
					var index := vertex * influences + influence
					if owned[joints[index]]:
						ownership += weights[index]
				selected[vertex] = 1 if ownership > .95 else 0
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var kept := PackedInt32Array()
			var mapping := {}
			var order := PackedInt32Array()
			for triangle: int in range(0, indices.size(), 3):
				if not (selected[indices[triangle]] and selected[indices[triangle + 1]] and selected[indices[triangle + 2]]):
					continue
				for corner: int in 3:
					var index := indices[triangle + corner]
					if not mapping.has(index):
						mapping[index] = order.size()
						order.append(index)
					kept.append(mapping[index])
			if kept.is_empty():
				continue
			for attribute: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT,
					Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
				if arrays[attribute] == null:
					continue
				var original_values: Variant = arrays[attribute]
				var reduced: Variant = original_values.slice(0, 0)
				var stride := 4 if attribute == Mesh.ARRAY_TANGENT else 1
				for index: int in order:
					for component: int in stride:
						reduced.append(original_values[index * stride + component])
				arrays[attribute] = reduced
			vertices = arrays[Mesh.ARRAY_VERTEX]
			var sections := _sections(vertices, kept, anchor)
			arrays[Mesh.ARRAY_CUSTOM0] = sections
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
			for index: int in vertices.size():
				var local := vertices[index] - anchor
				var part := int(sections[4 * index + 3])
				var point_fit := fit.point(local, part)
				vertices[index] = destination + point_fit
				var basis := fit.differential(local, part, point_fit)
				if not normals.is_empty():
					normals[index] = (basis.inverse().transposed() * normals[index]).normalized()
				if not tangents.is_empty():
					var tangent := Vector3(tangents[index * 4], tangents[index * 4 + 1], tangents[index * 4 + 2])
					tangent = (basis * tangent).normalized()
					tangents[index * 4] = tangent.x
					tangents[index * 4 + 1] = tangent.y
					tangents[index * 4 + 2] = tangent.z
			arrays[Mesh.ARRAY_VERTEX] = vertices
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_TANGENT] = tangents
			arrays[Mesh.ARRAY_INDEX] = kept
			arrays[Mesh.ARRAY_BONES] = null
			arrays[Mesh.ARRAY_WEIGHTS] = null
			var output := MeshInstance3D.new()
			output.name = "BorrowedPonySaddle"
			var fitted := ArrayMesh.new()
			var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
			fitted.surface_set_material(0, _finish(mesh.get_active_material(surface), profile))
			output.mesh = fitted
			add_child(output)
			triangle_count += kept.size() / 3
			vertex_count += vertices.size()
	source.free()
	if triangle_count == 0:
		return ["No saddle-owned triangles found in imported source"]
	update_pose()
	return []

func update_pose() -> void:
	global_transform = rig.global_transform * rig.get_bone_global_pose(bone) * rest_inverse
