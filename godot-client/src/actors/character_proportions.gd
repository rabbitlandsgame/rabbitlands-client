class_name CharacterProportions
extends RefCounted
## Cosmetic body scale lives on the complete visual hierarchy: body, rig,
## garments, sockets, hair and cloth receive the same affine transform. No
## gameplay dimensions or authored meshes on disk are changed.
const REST_COORDS := preload("res://src/actors/mesh_rest_coordinates.gd")
const FACE_LIMITS := preload("res://src/actors/native_face_limits.gd")
# One portrait typically needs one large skinned body and three small patches.
# Filtering the body for a jacket can require a second body, but reuses the
# eyes, eyebrows and scalp. Keep these budgets independent so the patches
# cannot evict the much more expensive body and its fitted beard.
const FACE_BODY_LIMIT := 24
const FACE_PATCH_LIMIT := FACE_BODY_LIMIT * 3
const FACE_FIELDS := ["jaw", "cheekbones", "nose", "face_length", "eye_size", "eye_tilt",
	"eye_spacing", "nose_width", "lip_fullness", "brow_depth"]
const SOURCE_META := &"portrait_face_source"
const RESULT_META := &"portrait_face_result"
const LODS := preload("res://src/actors/wardrobe_shirt_fit.gd")
static var _meshes: Dictionary = {}
static var _patches: Dictionary = {}
const BODY_CACHE_LIMIT := 64
const BODY_SOURCE_META := &"human_body_refinement_source"
const BODY_RESULT_META := &"human_body_refinement_result"
static var _body_meshes: Dictionary = {}
static var _body_unchanged: Dictionary = {}
static var _skin_sources: Dictionary = {}

static func value(appearance: Dictionary, key: String) -> float:
	var raw: Variant = appearance.get(key, 50)
	if raw is not int and raw is not float:
		return 50.0
	var number := float(raw)
	return clampf(number, 0.0, 100.0) if is_finite(number) else 50.0

static func visual_scale(appearance: Dictionary) -> Vector3:
	var height := lerpf(0.90, 1.10, value(appearance, "height") / 100.0)
	var breadth := lerpf(0.85, 1.15, value(appearance, "build") / 100.0)
	return Vector3(breadth, height, breadth)

## Stable normalized field order is shared by the cheap face and High finish.
## Legacy Vector3 callers retain exactly the original three sculpt controls.
static func face_shape(appearance: Dictionary) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	for key: String in FACE_FIELDS:
		result.append((value(appearance, key) - 50.0) / 50.0)
	# Keep the ten-value cache key for older and neutral faces.
	for key: String in PortraitCustomization.V3_CONTROLS:
		if value(appearance, key) != 50.0:
			for extra: String in PortraitCustomization.V3_CONTROLS:
				result.append((value(appearance, extra) - 50.0) / 50.0)
			break
	return result

static func face_is_neutral(shape: Variant) -> bool:
	if shape is Vector3:
		return (shape as Vector3).is_zero_approx()
	if shape is not PackedFloat32Array:
		return true
	for component: float in shape:
		if not is_zero_approx(component):
			return false
	return true

static func _face_parameters(shape: Variant) -> PackedFloat32Array:
	if shape is PackedFloat32Array and shape.size() >= FACE_FIELDS.size():
		return shape
	var result := PackedFloat32Array()
	result.resize(FACE_FIELDS.size())
	if shape is Vector3:
		for index: int in 3:
			result[index] = shape[index]
	elif shape is PackedFloat32Array:
		for index: int in mini(shape.size(), result.size()):
			result[index] = shape[index]
	return result

static func clear() -> void:
	_meshes.clear()
	_patches.clear()
	_body_meshes.clear()
	_body_unchanged.clear()
	_skin_sources.clear()

## The two source bodies need the same unposed skin coordinates even
## when remote actors skip body refinement at Low. Add the packed stream
## once, before any equipment cut, keeping the stock mesh immutable.
static func prepare_skin(model: Node3D, template: String, fitted: Mesh = null) -> void:
	var body := model.find_child("body", true, false) as MeshInstance3D
	if body == null or body.mesh == null:
		return
	var original := body.mesh
	var source := fitted if fitted != null else original
	var patches: Array[MeshInstance3D] = []
	for part: String in ["eyes", "eyebrows", "scalp"]:
		var patch := model.find_child(part, true, false) as MeshInstance3D
		if patch != null and patch.mesh != null and patch.mesh.get_surface_count() > 0:
			patches.append(patch)
	var entry: Dictionary = _skin_sources.get(template, {})
	if entry.get("source") != source and entry.get("skin") != source:
		var material := original.surface_get_material(0)
		var base := source.surface_get_material(0)
		if material == null or base == null:
			return
		var limits: FACE_LIMITS
		if template in ["luminous_female", "luminous_male"]:
			var meshes: Array[Mesh] = [source]
			for patch in patches:
				meshes.append(patch.mesh)
			limits = FACE_LIMITS.new(meshes)
			for point in limits.rest:
				limits.aligned.append(_base_landmarks(point, template == "luminous_female"))
			limits.corrections = limits.constrain(limits.rest, limits.aligned)
		# A bridged body uses a separate atlas on the head. Bind only that
		# surface and its patches, leaving the shared torso untouched.
		var face_material := base.resource_name if limits != null else TorsoBodyCover.RACE_HEAD_MATERIAL
		var skin := _native_skin(source, face_material, template, limits)
		# Reuse the canonical skin texture and body cut on the prepared copy.
		# Neither the rig nor the wardrobe cache owns this new surface.
		if fitted != null:
			skin.surface_set_material(0, material)
			skin.set_meta(&"fitted_hand_source_count", original.surface_get_array_index_len(0))
		entry = {"source": source, "skin": skin, "limits": limits}
		_skin_sources[template] = entry
	body.mesh = entry.skin
	# The native eye, brow and skin patches share triangles along the
	# eyelids. Align their landmarks together before the first wardrobe cut.
	for patch in patches:
		var material := patch.mesh.surface_get_material(0)
		var key := template + "/" + str(patch.name)
		var prepared: Dictionary = _skin_sources.get(key, {})
		if material != null and prepared.get("source") != patch.mesh and prepared.get("skin") != patch.mesh:
			prepared = {"source": patch.mesh,
				"skin": _native_skin(patch.mesh, material.resource_name, template, entry.limits)}
			_skin_sources[key] = prepared
		if prepared.has("skin"):
			patch.mesh = prepared.skin

## The two native atlases and the RL heads use different neutral proportions.
## Warp the shared, unposed Human mesh once. Leave its UVs, bone weights,
## headwear boundary and all CUSTOM0 paint coordinates in the original frame.
static func _native_skin(source: Mesh, material: String, template: String, limits: FACE_LIMITS) -> Mesh:
	var rest := REST_COORDS.for_material(source, material)
	if template not in ["luminous_female", "luminous_male"] or rest.get_blend_shape_count() > 0:
		return rest
	var alignment := {"align": template, "corrections": limits.corrections}
	if template == "luminous_male":
		alignment["native_seams"] = {}
	var edit := fit(rest, Transform3D.IDENTITY, alignment, Vector3.ZERO, false)
	# ArrayMesh quantizes normals and weights when publishing. Only copy the
	# changed vertices from that encoding. An otherwise harmless extra pass
	# can cause the neck, hands and split seams to drift by another unit.
	var surfaces: Array = rest.get("_surfaces")
	var encoded: Array = edit.get("_surfaces")
	for index in surfaces.size():
		var packed: Dictionary = surfaces[index].duplicate()
		var changed: Dictionary = encoded[index]
		var count := int(packed.vertex_count)
		var format := int(packed.format)
		if format != int(changed.format) or count != int(changed.vertex_count) \
				or format & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES:
			return rest
		var points: PackedVector3Array = rest.surface_get_arrays(index)[Mesh.ARRAY_VERTEX]
		var moved: PackedVector3Array = edit.surface_get_arrays(index)[Mesh.ARRAY_VERTEX]
		var dst: PackedByteArray = packed.vertex_data
		var src: PackedByteArray = changed.vertex_data
		var start := RenderingServer.mesh_surface_get_format_offset(format, count, Mesh.ARRAY_NORMAL)
		var stride := RenderingServer.mesh_surface_get_format_normal_tangent_stride(format, count)
		var seams: Dictionary = alignment.get("native_seams", {}).get(index, {})
		for i in count:
			if points[i] == moved[i] and not seams.has(i):
				continue
			for byte in 12:
				dst[12 * i + byte] = src[12 * i + byte]
			for byte in stride:
				dst[start + stride * i + byte] = src[start + stride * i + byte]
		packed.vertex_data = dst
		packed.aabb = changed.aabb
		if changed.has("bone_aabbs"):
			packed.bone_aabbs = changed.bone_aabbs
		surfaces[index] = packed
	var fitted := REST_COORDS.copy_layout(rest as ArrayMesh)
	fitted.set("_surfaces", surfaces)
	fitted.set_meta(&"native_face_template", template)
	return fitted

static func _base_landmarks(point: Vector3, female: bool) -> Vector3:
	if point.z < .022 or point.y < 1.510 or point.y > 1.690 or absf(point.x) > .077:
		return point
	var x := absf(point.x)
	var side := signf(point.x)
	var y := point.y - (1.6359 if female else 1.6396)
	var mask := smoothstep(.022, .055, point.z) * (1.0 - smoothstep(.052, .077, x)) \
		* smoothstep(1.510, 1.529, point.y) * (1.0 - smoothstep(1.668, 1.690, point.y))
	var orbit := smoothstep(.004, .022, x) * (1.0 - smoothstep(.011, .044, absf(y)))
	var move := Vector3.ZERO
	# Recenter the slightly asymmetric native pupils. Lid rims share the pivot, so
	# fitting the vertical opening leaves the eye and the lashes seated.
	var eye_inset := .0051 + .0042 * smoothstep(.027, .055, x) if female else (.0030 if side < 0 else .0011)
	move.x = -side * orbit * eye_inset
	move.y = (-y * (.115 if female else .092) * (1.0 - smoothstep(.008, .024, absf(y))) \
		+ (.0003 if female else .0033)) * orbit
	move.z += (-.0014 if female else .0021) * orbit
	var lip_y := y + (.069 if female else .063)
	var lip := (1.0 - smoothstep(.017, .038, x)) * exp(-pow(lip_y / .022, 4))
	# Recenter the native lip seam. Lifting just its middle used to give
	# even a neutral expression a downturned mouth beside the RL head.
	var corner := smoothstep(.006, .024, x) * (1.0 - smoothstep(.025, .045, x))
	move.y += (.0033 if female else .0026) * lip + .0036 * corner * exp(-pow(lip_y / .017, 4))
	move.x -= side * (.0043 if female else .0036) * corner * exp(-pow(lip_y / .019, 4))
	# Match the projection of the lips and bridge independently. A narrow
	# correction under the nose preserves both the cheek and the lid rim.
	var lower := exp(-pow((y + .073) / .034, 4) - pow(x / .035, 4))
	move.z += .0027 * lip + (-.0068 if female else .0009) * lower
	var chin := exp(-pow((y + .093) / .027, 2.0)) * smoothstep(.003, .023, x)
	move.y -= (.0082 - .0042 * smoothstep(.019, .046, x) if female else .0014) \
		* exp(-pow((y + .105) / .019, 2.0))
	var nose := exp(-pow((y + .027) / .021, 2.0) - pow(x / .016, 4))
	move.z += nose * (.0095 if female else -.0016)
	move.y += (.0006 if female else -.0018) * nose
	var fitted := point + move * mask
	if female:
		# Carry the cheek into the low, narrow jaw. This contour lies
		# behind the lip plane. Fade before the throat and ear roots.
		var contour := smoothstep(.022, .046, point.z) * (1.0 - smoothstep(.042, .077, x)) \
			* smoothstep(1.510, 1.533, point.y) * (1.0 - smoothstep(1.648, 1.685, point.y))
		fitted.x += side * (.009 + .009 * smoothstep(.013, .041, x)) * chin * contour
	else:
		fitted.x += side * .0022 * chin * mask
	return fitted

## Restore before body-cover filtering, so neither that cache nor this one
## ever treats a previous face shape as its authored source.
static func restore(root: Node3D) -> void:
	if root == null:
		return
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.has_meta(RESULT_META) and instance.mesh == instance.get_meta(RESULT_META):
			instance.mesh = instance.get_meta(SOURCE_META) as Mesh
		instance.remove_meta(SOURCE_META)
		instance.remove_meta(RESULT_META)

static func apply(root: Node3D, skeleton: Skeleton3D, appearance: Dictionary, model := "") -> void:
	if root == null or skeleton == null:
		return
	var shape := face_shape(appearance)
	if face_is_neutral(shape):
		restore(root)
		return
	var frame := face_frame(root, skeleton, model)
	if frame.is_empty():
		return
	if model.begins_with("ssarathi_"):
		frame.muzzle = true
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		# Eyes, lids and brows use the same rest-position field. An eye control
		# must move its skin opening with the eye patch rather than separating
		# them. Skull/headwear perimeter and neck remain fixed.
		var part := instance.name.to_lower()
		if part not in ["body", "char1", "mesh_node", "eyes", "eyebrows", "scalp"] or instance.mesh == null:
			continue
		var source := instance.mesh
		if instance.has_meta(RESULT_META) and source == instance.get_meta(RESULT_META):
			source = instance.get_meta(SOURCE_META) as Mesh
		var to_head: Transform3D = frame.to_head * _to_root(skeleton, root).affine_inverse() * _to_root(instance, root)
		var key := "%s|%s|%s|%s|%s|%s" % [source.get_instance_id(), shape, to_head, frame.eye_y, frame.scale, model]
		var body := part in ["body", "char1", "mesh_node"]
		var cache := _meshes if body else _patches
		if not cache.has(key):
			if not frame.has("corrections") and frame.has("template"):
				var prepared: Dictionary = _skin_sources.get(frame.template, {})
				var limits := prepared.get("limits") as FACE_LIMITS
				if limits != null:
					var from_head := to_head.affine_inverse()
					var moved := PackedVector3Array()
					# The shell, eyelids and brows sample many points twice.
					# Reuse the uncorrected head-space result for the normal
					# derivative as well as the vertex position in fit().
					var samples := {}
					for point in limits.aligned:
						var target := face_point(to_head * point, frame, shape)
						samples[point] = target
						moved.append(from_head * target)
					frame.sample_transform = to_head
					frame.samples = samples
					frame.corrections = limits.constrain(limits.aligned, moved)
			var limit := FACE_BODY_LIMIT if body else FACE_PATCH_LIMIT
			if cache.size() >= limit:
				cache.erase(cache.keys()[0])
			cache[key] = fit(source, to_head, frame, shape, body)
		instance.set_meta(SOURCE_META, source)
		instance.mesh = cache[key] as Mesh
		instance.set_meta(RESULT_META, instance.mesh)

## Work in the shared visual root rather than cancelling world transforms.
## This keeps shape-cache identity independent of map position and avoids
## precision loss when a character stands far from the origin.
static func _to_root(node: Node3D, root: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current: Node = node
	while current != null and current != root:
		if current is Node3D:
			result = (current as Node3D).transform * result
		current = current.get_parent()
	return result

## Head-local reference from the actual eyes, using indexed vertices only.
## Raw glTF groups share an attribute array covering the entire body.
static func face_frame(root: Node3D, skeleton: Skeleton3D, model := "") -> Dictionary:
	var head := skeleton.find_bone("Head")
	if head < 0:
		return {}
	var to_head := skeleton.get_bone_global_rest(head).affine_inverse()
	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)
	var found := false
	var aligned := ""
	var side_low := [Vector3(INF, INF, INF), Vector3(INF, INF, INF)]
	var side_high := [Vector3(-INF, -INF, -INF), Vector3(-INF, -INF, -INF)]
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var eyes := node as MeshInstance3D
		if eyes.name.to_lower() != "eyes" or eyes.mesh == null:
			continue
		var transform := to_head * _to_root(skeleton, root).affine_inverse() * _to_root(eyes, root)
		var source := eyes.get_meta(SOURCE_META, eyes.mesh) as Mesh
		aligned = str(source.get_meta(&"native_face_template", ""))
		for surface: int in range(source.get_surface_count()):
			var arrays := source.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var used := indices if not indices.is_empty() else PackedInt32Array(range(vertices.size()))
			for index: int in used:
				var point: Vector3 = transform * vertices[index]
				# The Votary eye material includes a patch behind the right
				# temple. Keep it on the rig, outside the orbital landmarks.
				if model == "votary_male" and point.z < .030:
					continue
				low = low.min(point)
				high = high.max(point)
				var side := 0 if point.x < 0.0 else 1
				side_low[side] = (side_low[side] as Vector3).min(point)
				side_high[side] = (side_high[side] as Vector3).max(point)
				found = true
	if not found:
		return {}
	# A one-sided eye patch still needs two finite pivots. Reflect only
	# its measurement, never the imported skin or eye geometry.
	for side in 2:
		if not (side_low[side] as Vector3).is_finite():
			var opposite_min: Vector3 = side_low[1 - side]
			var opposite_max: Vector3 = side_high[1 - side]
			side_low[side] = Vector3(-opposite_max.x, opposite_min.y, opposite_min.z)
			side_high[side] = Vector3(-opposite_min.x, opposite_max.y, opposite_max.z)
			low = low.min(side_low[side])
			high = high.max(side_high[side])
	var eye_y := (low.y + high.y) * .5
	var size := clampf((high.x-low.x)/.10,.8,1.4)
	# The two retained Human sources have distinct mouth/eye spacing. These
	# measured rest landmarks keep fullness on the lips, not the philtrum.
	var mouth_y := lerpf(.01560,.00328,clampf((size-.8824)/(.2679),0,1))
	if not aligned.is_empty():
		size = 1.1503 if aligned == "luminous_female" else .8824
		mouth_y = .00738 if aligned == "luminous_female" else .01870
	var result := {"to_head": to_head, "eye_y": eye_y, "mouth_y": mouth_y,
		"eye_z": (low.z + high.z) * 0.5,
		"eye_left": (side_low[0] + side_high[0]) * 0.5,
		"eye_right": (side_low[1] + side_high[1]) * 0.5,
		"scale": size}
	if not aligned.is_empty():
		result.template = aligned
	return result

## Bounded shared rest field for the front face and coherent eye/lid opening.
## The neck, rear skull and cap perimeter remain fixed. All the parts use
## the same coordinates before skinning, including the rims of the eyes.
static func face_point(point: Vector3, frame: Dictionary, shape: Variant) -> Vector3:
	if frame.has("align"):
		return _base_landmarks(point, frame.align == "luminous_female")
	var size: float = frame.scale
	var y := (point.y - float(frame.eye_y)) / size
	var x := point.x / size
	var z := (point.z - float(frame.eye_z)) / size
	var front := smoothstep(-0.055, -0.005, z)
	var sides := 1.0 - smoothstep(0.055, 0.080, absf(x))
	var bottom := smoothstep(-0.16, -0.12, y)
	# Eye spacing scales the offsets, but must never extend a wide jaw
	# down onto the collar. Keep the whole neck outside that support.
	if frame.has("eye_left"):
		bottom *= smoothstep(-.152, -.126, point.y - float(frame.eye_y))
	var upper := 1.0 - smoothstep(0.045, 0.072, y)
	var fine := shape is PackedFloat32Array and (shape as PackedFloat32Array).size() == 23
	if fine and shape[22] != 0.0 and z < -.030 and absf(point.x) > .055:
		# Scale the pinna about the concha, with a smooth root on the skull.
		var dy := point.y - float(frame.eye_y) + .017
		var extent := smoothstep(.055, .075, absf(point.x)) * smoothstep(-.125, -.095, z) \
			* (1.0 - smoothstep(-.06, -.030, z)) * (1.0 - smoothstep(.029, .057, absf(dy)))
		return point + Vector3(signf(x) * .002, .20 * dy, .0005) * float(shape[22]) * extent
	if front * sides * bottom * upper <= 0.0:
		return point
	var parameters := _face_parameters(shape)
	var top := 1.0 - smoothstep(-0.015, 0.0, y)
	var mask := front * sides * top * bottom
	var jaw := exp(-pow((y + 0.095) / 0.034, 2.0))
	var cheeks := exp(-pow((y + 0.035) / 0.023, 2.0))
	var centre := 1.0 - smoothstep(0.012, 0.028, absf(x))
	var nose := exp(-pow((y + 0.035) / 0.025, 2.0)) * centre
	var muzzle := frame.has("muzzle")
	if muzzle:
		# Push the tip of the whole snout from the paired eye anchors.
		# Its nostrils travel together, with no central Human nose peak.
		nose = smoothstep(.010, .079, z) * (1.0 - smoothstep(.024, .059, absf(x)))
	var width := smoothstep(0.0, 0.035, absf(x))
	var delta := Vector3.ZERO
	delta.x = signf(x) * width * (0.012 * jaw * parameters[0] + 0.008 * cheeks * parameters[1]) * mask
	delta.z = 0.010 * nose * parameters[2] * mask
	# Length pivots beneath the eyes, so the brow/hairline does not stretch.
	delta.y += y * 0.13 * parameters[3] * mask
	var side := -1.0 if x < 0.0 else 1.0
	var eye: Vector3 = frame.get("eye_left" if side < 0.0 else "eye_right",
		Vector3(side * .030 * size, frame.eye_y, frame.eye_z))
	var ex := (point.x - eye.x) / size
	var ey := (point.y - eye.y) / size
	# Each eye has its own pivot, but their influences meet at a stationary
	# central bridge. Fading before x=0 avoids a sign-dependent centre crack.
	var orbital_side := smoothstep(.005, .020, absf(x))
	var orbit := exp(-pow(ex / .030, 4.0) - pow(ey / .024, 4.0)) * front * sides * bottom * upper * orbital_side
	var angle := side * parameters[5] * .14
	var rotated := Vector2(ex, ey).rotated(angle)
	delta.x += (ex * .20 * parameters[4] + rotated.x - ex + side * .0045 * parameters[6]) * orbit
	delta.y += (ey * .38 * parameters[4] + rotated.y - ey) * orbit
	# Broad orbital depth keeps the eyeball/lid/brow relationship coherent;
	# narrow pigment bands cannot create a convincing hooded eye by themselves.
	var brow := exp(-pow(ex / .033, 4.0) - pow((ey - .016) / .018, 2.0)) * front * sides * upper
	delta.z += .0052 * parameters[9] * brow
	delta.y -= .0012 * parameters[9] * brow
	delta.z -= .0009 * parameters[9] * exp(-pow(x/.007,2.0)-pow((y-.020)/.018,2.0)) * front * upper
	var nasal_width := exp(-pow((y + .032) / .025, 2.0) - pow(x / .024, 4.0)) * front * sides
	if muzzle:
		nasal_width = nose * .72 * mask
	delta.x += x * .28 * parameters[7] * nasal_width
	var lip_offset := (point.y-float(frame.get("mouth_y",float(frame.eye_y)-.064*size)))/size
	var lip := exp(-pow(x / .032, 4.0) - pow(lip_offset / .014, 4.0)) * front * sides
	delta.y += lip_offset * .30 * parameters[8] * lip
	delta.z += .0028 * parameters[8] * lip
	delta.x += x * .06 * parameters[8] * lip
	if fine:
		# PC/3 offsets use the same signs as the imported identity shapes.
		# Compress the strongest changes on the lower density native meshes.
		var lids := orbit * exp(-pow(ey / .015, 4.0))
		var opening := .20 * parameters[10] + .24 * parameters[11]
		delta.y += ey * opening * lids
		delta.x += ex * .08 * parameters[11] * orbit
		delta.z -= .0032 * parameters[12] * orbit
		delta.y += .0042 * parameters[13] * brow * smoothstep(.003, .017, ey)
		var bridge := centre * front * exp(-pow((y + .010) / .023, 2.0))
		var tip := centre * front * exp(-pow((y + .031) / .017, 2.0))
		delta.y += .0034 * parameters[16] * tip - .0045 * parameters[14] * nasal_width
		delta.z += .0046 * parameters[15] * bridge + .0014 * parameters[16] * tip
		delta.x += x * .19 * parameters[17] * lip
		var peaks := exp(-pow((absf(x) - .007) / .0055, 2.0) - pow((lip_offset - .006) / .006, 2.0))
		delta.y += .0019 * parameters[18] * peaks * lip
		var cheek := exp(-pow((absf(x) - .045) / .020, 2.0) - pow((y + .055) / .026, 2.0)) * mask
		delta += Vector3(side * .0058, -.0015, .0054) * parameters[19] * cheek
		var chin := jaw * mask * (1.0 - smoothstep(.021, .049, absf(x)))
		delta.z += .0093 * parameters[20] * chin
		delta.x += side * .0068 * parameters[21] * chin * smoothstep(0.0, .024, absf(x))
	point += delta * size
	return point

static func face_jacobian(point: Vector3, frame: Dictionary, shape: Variant) -> Basis:
	var moved := face_point(point, frame, shape)
	var epsilon := .00005
	return Basis((face_point(point + Vector3.RIGHT * epsilon, frame, shape) - moved) / epsilon,
		(face_point(point + Vector3.UP * epsilon, frame, shape) - moved) / epsilon,
		(face_point(point + Vector3.BACK * epsilon, frame, shape) - moved) / epsilon)

## Shared inverse for fitted grooming coverage and High's source-coordinate
## lookup. The bounded rest field is independent of normals, UV and pose.
static func inverse_face_point(point: Vector3, frame: Dictionary, shape: Variant) -> Vector3:
	var result := point
	for _iteration: int in 8:
		var residual := point - face_point(result, frame, shape)
		if residual.length_squared() < .0000000000000001:
			break
		var jacobian := face_jacobian(result, frame, shape)
		var step := jacobian.inverse() * residual if absf(jacobian.determinant()) > .05 else residual * .5
		result += step.limit_length(.020)
	return result

static func fit(source: Mesh, to_head: Transform3D, frame: Dictionary, shape: Variant, finish_normals: bool = true) -> Mesh:
	var result := ArrayMesh.new()
	result.resource_name = source.resource_name + " Portrait Face"
	for blend: int in range(source.get_blend_shape_count()):
		result.add_blend_shape(source.get_blend_shape_name(blend))
	if source is ArrayMesh:
		result.blend_shape_mode = (source as ArrayMesh).blend_shape_mode
	var from_head := to_head.affine_inverse()
	var corrections: Dictionary = frame.get("corrections", {})
	var samples: Dictionary = frame.samples if frame.get("sample_transform") == to_head else {}
	for surface: int in range(source.get_surface_count()):
		var arrays := source.surface_get_arrays(surface)
		var blends := source.surface_get_blend_shape_arrays(surface)
		var lods := LODS._surface_lods(source, surface)
		if not frame.has("align"):
			compact(arrays, blends, lods)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
		var normal_to_head := to_head.basis.inverse().transposed()
		var normal_from_head := from_head.basis.inverse().transposed()
		for index: int in range(vertices.size()):
			var point := to_head * vertices[index]
			var moved: Vector3 = samples[vertices[index]] if samples.has(vertices[index]) else face_point(point, frame, shape)
			if moved.is_equal_approx(point) and not corrections.has(vertices[index]):
				continue
			vertices[index] = corrections.get(vertices[index], from_head * moved)
			# Transform the authored normal through the sculpt's Jacobian. This
			# retains the source's smooth/painted shading and UV seams.
			var epsilon := 0.0001
			var jacobian := Basis((face_point(point + Vector3.RIGHT * epsilon, frame, shape) - moved) / epsilon,
				(face_point(point + Vector3.UP * epsilon, frame, shape) - moved) / epsilon,
				(face_point(point + Vector3.BACK * epsilon, frame, shape) - moved) / epsilon)
			if normals.size() == vertices.size():
				normals[index] = (normal_from_head * jacobian.inverse().transposed() * normal_to_head * normals[index]).normalized()
			if tangents.size() == vertices.size() * 4:
				var tangent := Vector3(tangents[index * 4], tangents[index * 4 + 1], tangents[index * 4 + 2])
				tangent = (from_head.basis * jacobian * to_head.basis * tangent).normalized()
				for component: int in range(3):
					tangents[index * 4 + component] = tangent[component]
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		if not tangents.is_empty():
			arrays[Mesh.ARRAY_TANGENT] = tangents
		if frame.has("native_seams"):
			frame.native_seams[surface] = _shade_native_seams(arrays)
		if finish_normals and not face_is_neutral(shape):
			_finish_face_normals(arrays, to_head, frame)
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays, blends, lods,
			REST_COORDS.surface_flags(source.surface_get_format(surface)))
		result.surface_set_material(surface, source.surface_get_material(surface))
		result.surface_set_name(surface, source.surface_get_name(surface))
	return result

## At the native male ear the side of the jaw is split by a sliver
## with a front-facing normal. On the bridge, lower lid and throat,
## narrow atlas cuts instead point down into the skin. Share light
## only across matching surface positions, retaining each island's
## own tangent. Leave the mouth, inner eye and far side untouched.
static func _shade_native_seams(arrays: Array) -> Dictionary:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var sides := {}
	var slivers: Array[int] = []
	for i in points.size():
		var p := points[i]
		if p.y < 1.490 or p.y > 1.665:
			continue
		var n := normals[i]
		if absf(p.x) >= .060 and absf(p.x) <= .070 and p.z >= -.012 and p.z <= -.001 \
				and p.y >= 1.574 and p.y <= 1.627:
			if n.z > .86:
				slivers.append(i)
			elif n.x * signf(p.x) > .76 and n.z > -.35:
				sides[p] = sides.get(p, Vector3.ZERO) + n
			continue
		var throat := p.y < 1.510 and absf(p.x) < .023 and p.z > .012
		var bridge := p.y > 1.620 and absf(p.x) < .018 and p.z > .066
		var lid := p.y > 1.630 and p.y < 1.640 and p.x < -.020 and p.x > -.043 and p.z > .060
		if (throat or bridge or lid) and n.z > .2:
			slivers.append(i)
			if n.y > -.6:
				sides[p] = sides.get(p, Vector3.ZERO) + n * n.z * n.z
	var changed := {}
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	for i in slivers:
		if not sides.has(points[i]):
			continue
		var n: Vector3 = sides[points[i]].normalized()
		if normals[i].dot(n) > .99999:
			continue
		if not tangents.is_empty():
			var tangent := Vector3(tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2]).slide(n)
			if tangent.length_squared() < .00001:
				continue
			tangent = tangent.normalized()
			for axis in 3:
				tangents[4 * i + axis] = tangent[axis]
		normals[i] = n
		changed[i] = true
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangents
	return changed

## Reconcile shading with the sculpted front face. Area weighting replaces
## inconsistent imported seam normals while refusing opposite-facing mouth
## surfaces and preserving the authored neck, ears, eyelids and scalp.
## This runs only while constructing an existing custom-face derivative.
static func _finish_face_normals(arrays: Array, to_head: Transform3D, frame: Dictionary) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if normals.size() != points.size() or indices.is_empty():
		return
	# A fitted face may share a surface with an entire body. Only triangles
	# touching the visible face can contribute to the normals below. Keep the
	# original index order so weighted seams still add up identically.
	var normal_to_head := to_head.basis.inverse().transposed()
	var groups := {}
	# 0 = unseen, 1 = outside the face, 2 = include in normal blending.
	var front := PackedByteArray()
	front.resize(points.size())
	for index: int in indices:
		if front[index] != 0:
			continue
		front[index] = 1
		var point := to_head * points[index]
		if point.y < frame.eye_y - 0.13 or point.y > frame.eye_y or absf(point.x) > 0.09 or point.z < frame.eye_z - 0.05:
			continue
		if (normal_to_head * normals[index]).normalized().z < 0.15:
			continue
		front[index] = 2
		var key := Vector3i(roundi(point.x * 100000.0), roundi(point.y * 100000.0), roundi(point.z * 100000.0))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(index)
	if groups.is_empty():
		return
	var geometric := PackedVector3Array()
	geometric.resize(points.size())
	for triangle: int in range(0, indices.size() - 2, 3):
		var a := indices[triangle]
		var b := indices[triangle + 1]
		var c := indices[triangle + 2]
		if front[a] != 2 and front[b] != 2 and front[c] != 2:
			continue
		var face_normal := (points[b] - points[a]).cross(points[c] - points[a])
		if face_normal.dot(normals[a] + normals[b] + normals[c]) < 0.0:
			face_normal = -face_normal
		geometric[a] += face_normal
		geometric[b] += face_normal
		geometric[c] += face_normal
	var original := normals.duplicate()
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	for group: Array in groups.values():
		for index: int in group:
			var sum := Vector3.ZERO
			for other: int in group:
				# Preserve a crease sharper than 75 degrees instead of averaging
				# a visible lip with the inner mouth at the same location.
				if original[index].dot(original[other]) > 0.258819:
					sum += geometric[other]
			if sum.is_zero_approx():
				continue
			var point := to_head * points[index]
			var blend := smoothstep(frame.eye_y - 0.13, frame.eye_y - 0.09, point.y) * (1.0 - smoothstep(frame.eye_y - 0.015, frame.eye_y, point.y))
			blend *= 1.0 - smoothstep(0.07, 0.09, absf(point.x))
			blend *= smoothstep(frame.eye_z - 0.05, frame.eye_z - 0.02, point.z)
			if blend <= 0.0:
				continue
			normals[index] = original[index].lerp(sum.normalized(), blend).normalized()
			if tangents.size() == points.size() * 4:
				var tangent := Vector3(tangents[index * 4], tangents[index * 4 + 1], tangents[index * 4 + 2])
				tangent -= normals[index] * tangent.dot(normals[index])
				if tangent.is_zero_approx():
					tangent = normals[index].cross(Vector3.RIGHT if absf(normals[index].x) < 0.9 else Vector3.UP)
				tangent = tangent.normalized()
				for component: int in range(3):
					tangents[index * 4 + component] = tangent[component]
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangents

## Compact unused attribute slots before caching. All surface and LOD indices,
## blend arrays and four/eight skin influences retain their original meaning.
static func compact(arrays: Array, blends: Array, lods: Dictionary) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		return
	var used := {}
	for index: int in indices:
		used[index] = true
	for chain: PackedInt32Array in lods.values():
		for index: int in chain:
			used[index] = true
	var order: Array = used.keys()
	order.sort()
	if order.size() == vertices.size():
		return
	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	for index: int in range(order.size()):
		remap[int(order[index])] = index
	var groups: Array = [arrays]
	groups.append_array(blends)
	for group: Array in groups:
		for channel: int in range(Mesh.ARRAY_INDEX):
			if group[channel] == null or group[channel].is_empty():
				continue
			var original: Variant = group[channel]
			var stride: int = original.size() / vertices.size()
			var reduced: Variant = original.duplicate()
			reduced.resize(order.size() * stride)
			for index: int in range(order.size()):
				for component: int in range(stride):
					reduced[index * stride + component] = original[int(order[index]) * stride + component]
			group[channel] = reduced
	for index: int in range(indices.size()):
		indices[index] = remap[indices[index]]
	arrays[Mesh.ARRAY_INDEX] = indices
	for distance: Variant in lods:
		var chain: PackedInt32Array = lods[distance]
		for index: int in range(chain.size()):
			chain[index] = remap[chain[index]]
		lods[distance] = chain

## The refinement is a shared continuous field, evaluated in the wearer's
## canonical rest space after equipment has acquired its final rebound Skin.
## It never edits a bone, a socket, a source Mesh or an equipment file.
static func restore_body_refinement(root: Node3D) -> void:
	if root == null:
		return
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.has_meta(BODY_RESULT_META) and instance.mesh == instance.get_meta(BODY_RESULT_META):
			_swap_body_mesh(instance, instance.get_meta(BODY_SOURCE_META) as Mesh)
		instance.remove_meta(BODY_SOURCE_META)
		instance.remove_meta(BODY_RESULT_META)

static func apply_body_refinement(root: Node3D, skeleton: Skeleton3D, config: Dictionary) -> void:
	if root == null or skeleton == null or str(config.get("culture", "")) != "luminous" or str(config.get("bodyTemplate", "")) not in ["luminous_male", "luminous_female"]:
		return
	var frame := body_frame(skeleton, str(config.get("gender", "male")))
	if frame.is_empty():
		return
	var skeleton_to_root := _to_root(skeleton, root)
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null or instance.skin == null or instance.has_meta(&"occlusion_silhouette_clone") or instance.has_meta("portrait_groom") or _is_appearance_hair(instance, root):
			continue
		if instance.has_meta(&"rl_head"):  # RLHeadRig's head/beard/hair: fitted to the body already
			continue
		# Approved cape profiles were fitted on the refined production body.
		# Applying this field again changes the reviewed neckline and sheet.
		if instance.has_meta("cape_approved_profile"):
			continue
		if instance.has_meta(BODY_RESULT_META) and instance.mesh == instance.get_meta(BODY_RESULT_META):
			continue
		var source := instance.mesh
		var to_rig := skeleton_to_root.affine_inverse() * _to_root(instance, root)
		var binding := body_binding(instance.skin, skeleton, to_rig)
		if binding.is_empty():
			continue
		# Both Human hands use rest-space pigment correction. The female
		# shirt also uses these coordinates for the animated neck opening.
		var rest_coordinates := instance.name == &"body" or instance.has_meta(&"equipment_forearm_skin")
		var key := "%s|%s|%s|%s" % [source.get_instance_id(), frame.sex, var_to_bytes([to_rig, binding.rests]).hex_encode(), rest_coordinates]
		if _body_unchanged.has(key):
			continue
		if not _body_meshes.has(key):
			var candidate := fit_body_mesh(source, binding, frame, rest_coordinates)
			if candidate == source:
				if _body_unchanged.size() >= BODY_CACHE_LIMIT:
					_body_unchanged.erase(_body_unchanged.keys()[0])
				_body_unchanged[key] = true
				continue
			if _body_meshes.size() >= BODY_CACHE_LIMIT:
				_body_meshes.erase(_body_meshes.keys()[0])
			_body_meshes[key] = candidate
		var fitted := _body_meshes[key] as Mesh
		instance.set_meta(BODY_SOURCE_META, source)
		_swap_body_mesh(instance, fitted)
		instance.set_meta(BODY_RESULT_META, fitted)

static func body_cache_metrics() -> Dictionary:
	var bytes := 0
	var refined := 0
	var packed := 0
	var seen := {}
	for mesh: Mesh in _body_meshes.values():
		if seen.has(mesh.get_instance_id()) or not mesh.resource_name.ends_with(" Human Body Refinement"):
			continue
		seen[mesh.get_instance_id()] = true
		refined += 1
		for surface: int in range(mesh.get_surface_count()):
			var stored: Dictionary = RenderingServer.mesh_get_surface(mesh.get_rid(), surface)
			for key: String in ["vertex_data", "attribute_data", "skin_data", "index_data", "blend_shape_data"]:
				var stream: Variant = stored.get(key)
				if stream is PackedByteArray:
					packed += stream.size()
			for lod: Dictionary in stored.get("lods", []):
				var indices: Variant = lod.get("index_data")
				if indices is PackedByteArray:
					packed += indices.size()
			var groups: Array = [mesh.surface_get_arrays(surface)]
			groups.append_array(mesh.surface_get_blend_shape_arrays(surface))
			for arrays: Array in groups:
				for channel: Variant in arrays:
					if channel != null:
						bytes += channel.to_byte_array().size()
	return {"entries": _body_meshes.size(), "unchanged_entries": _body_unchanged.size(), "refined_meshes": refined, "array_bytes": bytes, "packed_buffer_bytes": packed, "limit": BODY_CACHE_LIMIT}

static func _is_appearance_hair(node: Node, root: Node) -> bool:
	var current := node
	while current != null and current != root:
		if str(current.name).begins_with("AppearanceHair_"):
			return true
		current = current.get_parent()
	return false

static func _swap_body_mesh(instance: MeshInstance3D, mesh: Mesh) -> void:
	var values := {}
	if instance.mesh != null:
		for shape: int in range(instance.mesh.get_blend_shape_count()):
			values[instance.mesh.get_blend_shape_name(shape)] = instance.get_blend_shape_value(shape)
	instance.mesh = mesh
	for shape: int in range(mesh.get_blend_shape_count()):
		var name: StringName = mesh.get_blend_shape_name(shape)
		if values.has(name):
			instance.set_blend_shape_value(shape, values[name])

## A garment can have thousands of vertices, each sampled again for its
## normal and tangent. Only visit joints whose influence reaches this
## 10 cm cell in the rig's rest plane. The final tests remain in 3D.
static func _body_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x * 10.0), floori(p.y * 10.0))


static func _index_influence(cells: Dictionary, start: Vector3, end: Vector3,
		radius: float, value: Variant) -> void:
	var margin := Vector3.ONE * (radius + 0.0001)
	var lo := _body_cell(start.min(end) - margin)
	var hi := _body_cell(start.max(end) + margin)
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var cell := Vector2i(x, y)
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(value)


static func body_frame(skeleton: Skeleton3D, sex: String) -> Dictionary:
	var points := {}
	for name: String in ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "upperarm_l", "lowerarm_l", "hand_l", "middle_01_l", "upperarm_r", "lowerarm_r", "hand_r", "middle_01_r"]:
		var bone := skeleton.find_bone(name)
		if bone < 0:
			return {}
		points[name] = skeleton.get_bone_global_rest(bone).origin
	var anchors := {}
	for bone: int in range(skeleton.get_bone_count()):
		var point := skeleton.get_bone_global_rest(bone).origin
		_index_influence(anchors, point, point, .02, point)
	var limbs := {}
	for side: String in ["l", "r"]:
		for part: int in range(3):
			var names: Array[String] = ["upperarm_", "lowerarm_", "hand_", "middle_01_"]
			var start: Vector3 = points[names[part] + side]
			var end: Vector3 = points[names[part + 1] + side]
			var span := end - start
			_index_influence(limbs, start, end, .10 if part == 2 else .18, {"start": start,
				"axis": span.normalized(), "inverse_length": 1.0 / span.length(), "length": span.length(), "part": part})
	return {"sex": sex, "points": points, "anchors": anchors, "neck_y": (points.neck_01 as Vector3).y, "chest_y": (points.spine_03 as Vector3).y, "waist_y": (points.spine_01 as Vector3).y + 0.07, "spine": [points.pelvis, points.spine_01, points.spine_02, points.spine_03, points.neck_01], "limbs": limbs}

## Exact identity near every named joint protects fingertips, the palm grip,
## elbows, shoulder pivots and cape-chain anchors. Radial shape changes taper
## between them; no arm, finger or body segment gets longer.
static func body_point(point: Vector3, frame: Dictionary) -> Vector3:
	var neck_y: float = frame.neck_y
	if point.y < 0.80 or point.y > neck_y + 0.24:
		return point
	var delta := Vector3.ZERO
	var torso := smoothstep(0.88, 1.03, point.y) * (1.0 - smoothstep(neck_y - 0.105, neck_y - 0.025, point.y))
	torso *= 1.0 - smoothstep(0.16, 0.27, absf(point.x))
	if torso > 0.0:
		var centre_z := 0.0
		var spine: Array = frame.spine
		for index: int in range(spine.size() - 1):
			var a: Vector3 = spine[index]
			var b: Vector3 = spine[index + 1]
			if point.y >= a.y and point.y <= b.y:
				centre_z = lerpf(a.z, b.z, (point.y - a.y) / maxf(b.y - a.y, 0.001))
				break
		torso *= 1.0 - smoothstep(0.23, 0.50, absf(point.z - centre_z))
		var chest := exp(-pow((point.y - float(frame.chest_y)) / 0.13, 2.0))
		var waist := exp(-pow((point.y - float(frame.waist_y)) / 0.09, 2.0))
		var male: bool = frame.sex == "male"
		var wide := (0.025 if male else 0.016) * chest - (0.030 if male else 0.016) * waist
		var deep := (0.035 if male else 0.022) * chest - (0.022 if male else 0.012) * waist
		delta += Vector3(point.x * wide, 0, (point.z - centre_z) * deep) * torso
	var cell := _body_cell(point)
	if frame.limbs.has(cell):
		for limb: Dictionary in frame.limbs[cell]:
			delta += _limb_delta(point, limb)
	if delta.length_squared() < 0.000000000001:
		return point
	var keep := 1.0
	if frame.anchors.has(cell):
		for anchor: Vector3 in frame.anchors[cell]:
			var distance_squared := point.distance_squared_to(anchor)
			if distance_squared < 0.0004:
				keep = minf(keep, smoothstep(0.000016, 0.0004, distance_squared))
	return point + delta * keep

static func _limb_delta(point: Vector3, limb: Dictionary) -> Vector3:
	var start: Vector3 = limb.start
	var axis: Vector3 = limb.axis
	var along: float = (point - start).dot(axis) * float(limb.inverse_length)
	if along <= 0.0 or along >= 1.0:
		return Vector3.ZERO
	var radial := point - (start + axis * (float(limb.length) * along))
	var radius := radial.length()
	var part: int = limb.part
	if radius >= (.10 if part == 2 else .18):
		return Vector3.ZERO
	var support := 1.0 - smoothstep(0.09 if part != 2 else 0.055, 0.18 if part != 2 else 0.10, radius)
	support *= smoothstep(0.0, 0.12, along) * (1.0 - smoothstep(0.88, 1.0, along))
	var amount := 0.0
	if part == 0:
		amount = 0.027 * exp(-pow((along - 0.34) / 0.25, 2.0)) - 0.018 * exp(-pow((along - 0.80) / 0.15, 2.0))
	elif part == 1:
		amount = 0.018 * exp(-pow((along - 0.25) / 0.22, 2.0)) - 0.035 * exp(-pow((along - 0.78) / 0.17, 2.0))
	else:
		amount = -0.028 * pow(sin(PI * along), 2.0)
	return radial * amount * support

static func _body_jacobian(point: Vector3, moved: Vector3, frame: Dictionary) -> Basis:
	var epsilon := 0.0001
	return Basis((body_point(point + Vector3.RIGHT * epsilon, frame) - moved) / epsilon,
		(body_point(point + Vector3.UP * epsilon, frame) - moved) / epsilon,
		(body_point(point + Vector3.BACK * epsilon, frame) - moved) / epsilon)

## At rest, the final garment map is to_rig * sum(weight * rest * bind).
## Inverting that SAME map writes the shared field back into the garment's
## authored coordinates, including assets with different bone-space fitting.
static func body_binding(skin: Skin, skeleton: Skeleton3D, to_rig: Transform3D) -> Dictionary:
	var rests: Array[Transform3D] = []
	for bind: int in range(skin.get_bind_count()):
		var bone := skeleton.find_bone(skin.get_bind_name(bind))
		if bone < 0:
			bone = skin.get_bind_bone(bind)
		if bone < 0 or bone >= skeleton.get_bone_count():
			return {}
		rests.append(skeleton.get_bone_global_rest(bone) * skin.get_bind_pose(bind))
	if rests.is_empty():
		return {}
	var common := true
	for rest: Transform3D in rests:
		if not rest.is_equal_approx(rests[0]):
			common = false
			break
	var constant := to_rig * rests[0]
	return {"rests": rests, "to_rig": to_rig, "common": common, "constant": constant, "inverse": constant.affine_inverse(), "normal_to_rig": constant.basis.inverse().transposed()}

static func _body_vertex_map(arrays: Array, index: int, binding: Dictionary) -> Transform3D:
	if binding.common:
		return binding.constant
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var stride := bones.size() / maxi(vertices.size(), 1)
	var x := Vector3.ZERO
	var y := Vector3.ZERO
	var z := Vector3.ZERO
	var origin := Vector3.ZERO
	for influence: int in range(stride):
		var at := index * stride + influence
		if weights[at] <= 0.0:
			continue
		var rest: Transform3D = binding.rests[bones[at]]
		x += rest.basis.x * weights[at]
		y += rest.basis.y * weights[at]
		z += rest.basis.z * weights[at]
		origin += rest.origin * weights[at]
	return binding.to_rig * Transform3D(Basis(x, y, z), origin)

static func _body_target(point: Vector3, normal: Vector3, tangent: Vector3,
		map: Transform3D, frame: Dictionary, binding: Dictionary, samples: Dictionary) -> Array:
	var rest_point := map * point
	# Authored UV/material seams and generated backings repeat corner positions.
	# Reuse the field and Jacobian at micrometre-equivalent rest positions;
	# normals/tangents still transform independently for every corner.
	var key := Vector3i(roundi(rest_point.x * 1000000.0), roundi(rest_point.y * 1000000.0), roundi(rest_point.z * 1000000.0))
	var sample: Array = samples.get(key, [])
	if sample.is_empty():
		var moved := body_point(rest_point, frame)
		var changed := moved != rest_point
		var jacobian := _body_jacobian(rest_point, moved, frame) if changed else Basis.IDENTITY
		sample = [moved - rest_point, jacobian, jacobian.inverse().transposed(), changed]
		if changed and binding.common:
			var common_inverse: Transform3D = binding.inverse
			var common_normal: Basis = binding.normal_to_rig
			sample.append(common_inverse.basis * (sample[0] as Vector3))
			sample.append(map.basis.transposed() * (sample[2] as Basis) * common_normal)
			sample.append(common_inverse.basis * jacobian * map.basis)
		samples[key] = sample
	if not bool(sample[3]):
		return [point, normal, tangent, false]
	if binding.common:
		var next_normal := ((sample[5] as Basis) * normal).normalized()
		var next_tangent := ((sample[6] as Basis) * tangent).normalized() if not tangent.is_zero_approx() else tangent
		if not next_tangent.is_zero_approx():
			next_tangent = (next_tangent - next_normal * next_tangent.dot(next_normal)).normalized()
		return [point + (sample[4] as Vector3), next_normal, next_tangent, true]
	var jacobian: Basis = sample[1]
	var inverse: Transform3D = binding.inverse if binding.common else map.affine_inverse()
	var normal_to_rig: Basis = binding.normal_to_rig if binding.common else map.basis.inverse().transposed()
	var next_normal := (map.basis.transposed() * (sample[2] as Basis) * normal_to_rig * normal).normalized()
	var next_tangent := (inverse.basis * jacobian * map.basis * tangent).normalized() if not tangent.is_zero_approx() else tangent
	if not next_tangent.is_zero_approx():
		next_tangent = (next_tangent - next_normal * next_tangent.dot(next_normal)).normalized()
	return [inverse * (rest_point + (sample[0] as Vector3)), next_normal, next_tangent, true]

## The hands have hard shading splits at the UV chart borders. Use one
## area-weighted normal per shared corner of the skin. Keep the triangles,
## UVs, finger weights and positions intact, including the palm and grip.
static func _smooth_hands(arrays: Array) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var sums := {}
	for i: int in range(0, indices.size() - 2, 3):
		var a := indices[i]
		if absf(points[a].x) < .685:
			continue
		var b := indices[i + 1]
		var c := indices[i + 2]
		var area := (points[b] - points[a]).cross(points[c] - points[a])
		if area.dot(normals[a] + normals[b] + normals[c]) < 0.0:
			area = -area
		for index: int in [a, b, c]:
			var key := points[index]
			sums[key] = sums.get(key, Vector3.ZERO) + area
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	for i: int in points.size():
		if absf(points[i].x) < .723:
			continue
		var total: Vector3 = sums.get(points[i], Vector3.ZERO)
		if total.length_squared() < 1.0e-17:
			continue
		var weight := smoothstep(.723, .758, absf(points[i].x))
		var n := normals[i].lerp(total.normalized(), weight).normalized()
		normals[i] = n
		if tangents.size() == points.size() * 4:
			var t := Vector3(tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2])
			t = t - n * t.dot(n)
			if t.is_zero_approx():
				t = n.cross(Vector3.RIGHT if absf(n.x) < .9 else Vector3.UP)
			t = t.normalized()
			for axis: int in 3:
				tangents[4 * i + axis] = t[axis]
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangents

static func fit_body_mesh(source: Mesh, binding: Dictionary, frame: Dictionary, rest_coordinates: bool = false) -> Mesh:
	var result := ArrayMesh.new()
	result.resource_name = source.resource_name + " Human Body Refinement"
	for shape: int in range(source.get_blend_shape_count()):
		result.add_blend_shape(source.get_blend_shape_name(shape))
	if source is ArrayMesh:
		result.blend_shape_mode = (source as ArrayMesh).blend_shape_mode
	var any_moved := false
	var samples := {}
	for surface: int in range(source.get_surface_count()):
		var arrays := source.surface_get_arrays(surface)
		var shapes := source.surface_get_blend_shape_arrays(surface)
		var lods := LODS._surface_lods(source, surface)
		compact(arrays, shapes, lods)
		if rest_coordinates and arrays[Mesh.ARRAY_CUSTOM0] == null:
			REST_COORDS.add(arrays)
		var original := arrays.duplicate(true)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
		for index: int in range(points.size()):
			var map := _body_vertex_map(original, index, binding)
			# Lower legs and boots are outside the field. A morph may move
			# its rest vertex into range, so keep the full path for morphs.
			if shapes.is_empty():
				var height := (map * points[index]).y
				if height < 0.80 or height > float(frame.neck_y) + 0.24:
					continue
			if absf(map.basis.determinant()) < 0.000001:
				continue
			var tangent := Vector3(tangents[index * 4], tangents[index * 4 + 1], tangents[index * 4 + 2]) if tangents.size() == points.size() * 4 else Vector3.ZERO
			var next := _body_target(points[index], normals[index], tangent, map, frame, binding, samples)
			points[index] = next[0]
			normals[index] = next[1]
			any_moved = any_moved or bool(next[3])
			if tangents.size() == points.size() * 4:
				for component: int in range(3):
					tangents[index * 4 + component] = (next[2] as Vector3)[component]
			# Normalized morph arrays carry complete positions; relative arrays
			# carry deltas. Preserve that representation after the same field.
			for shape_arrays: Array in shapes:
				var shape_points: PackedVector3Array = shape_arrays[Mesh.ARRAY_VERTEX]
				if shape_points.size() != points.size():
					continue
				var shape_normals: PackedVector3Array = shape_arrays[Mesh.ARRAY_NORMAL] if shape_arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
				var relative := result.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_RELATIVE
				var shape_point: Vector3 = shape_points[index] + (original[Mesh.ARRAY_VERTEX][index] if relative else Vector3.ZERO)
				var shape_normal: Vector3 = (shape_normals[index] + original[Mesh.ARRAY_NORMAL][index]).normalized() if relative and shape_normals.size() == points.size() else (shape_normals[index] if shape_normals.size() == points.size() else original[Mesh.ARRAY_NORMAL][index])
				var shape_tangents: PackedFloat32Array = shape_arrays[Mesh.ARRAY_TANGENT] if shape_arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
				var shape_tangent := Vector3.ZERO
				if shape_tangents.size() == points.size() * 4:
					shape_tangent = Vector3(shape_tangents[index * 4], shape_tangents[index * 4 + 1], shape_tangents[index * 4 + 2])
					if relative:
						var authored_tangents: PackedFloat32Array = original[Mesh.ARRAY_TANGENT]
						shape_tangent += Vector3(authored_tangents[index * 4], authored_tangents[index * 4 + 1], authored_tangents[index * 4 + 2])
				var shape_next := _body_target(shape_point, shape_normal, shape_tangent, map, frame, binding, samples)
				shape_points[index] = (shape_next[0] as Vector3) - (points[index] if relative else Vector3.ZERO)
				shape_arrays[Mesh.ARRAY_VERTEX] = shape_points
				if shape_normals.size() == points.size():
					shape_normals[index] = (shape_next[1] as Vector3) - (normals[index] if relative else Vector3.ZERO)
					shape_arrays[Mesh.ARRAY_NORMAL] = shape_normals
				if shape_tangents.size() == points.size() * 4:
					var shape_next_tangent: Vector3 = shape_next[2]
					if relative:
						shape_next_tangent -= Vector3(tangents[index * 4], tangents[index * 4 + 1], tangents[index * 4 + 2])
					for component: int in range(3):
						shape_tangents[index * 4 + component] = shape_next_tangent[component]
					shape_arrays[Mesh.ARRAY_TANGENT] = shape_tangents
				any_moved = any_moved or bool(shape_next[3])
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		if not tangents.is_empty():
			arrays[Mesh.ARRAY_TANGENT] = tangents
		if rest_coordinates and shapes.is_empty():
			_smooth_hands(arrays)
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays, shapes, lods,
			REST_COORDS.with_rest(source.surface_get_format(surface)) if rest_coordinates else REST_COORDS.surface_flags(source.surface_get_format(surface)))
		result.surface_set_material(surface, source.surface_get_material(surface))
		result.surface_set_name(surface, source.surface_get_name(surface))
	return result if any_moved or rest_coordinates else source
