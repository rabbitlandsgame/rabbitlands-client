extends RefCounted
## A rider's cape spreads over the rump. Transfer the imported quiver and
## arrows together onto the upper fold. Leave the part of the strap across
## the chest alone and ease the turn across the two returns of the sling.
const SHAPE := &"Riding_Sling"


static func fit(arrays: Array, cape: Array, plate: Array, weight: float, stature: float) -> Array:
	var base: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var jacket: PackedVector3Array = plate[Mesh.ARRAY_VERTEX]
	var cloth: PackedVector3Array = cape[Mesh.ARRAY_VERTEX]
	var points := base.duplicate()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL].duplicate()
	var tangents := PackedFloat32Array()
	if arrays[Mesh.ARRAY_TANGENT] != null:
		tangents = arrays[Mesh.ARRAY_TANGENT].duplicate()
	var shirt := weight <= 0.0
	var pivot := Vector3(-.105, 1.410, -.268)
	var offset := Vector3(-0.073, 0.121, -0.037) if shirt else Vector3(-0.062, 0.108, -0.02)
	var tilt := Basis(Vector3.BACK, deg_to_rad(44 if shirt else 40))
	tilt = Basis(Vector3.RIGHT, deg_to_rad(-4.0)) * tilt
	tilt = Basis(Vector3.UP, deg_to_rad(-10 if shirt else -8)) * tilt
	for i in base.size():
		var point := (cloth[i] + (jacket[i] - base[i]) * weight) / stature
		var depth := -point.z - weight * .030
		if depth <= -.047:
			continue
		var crown := smoothstep(1.180, 1.380, point.y)
		var lower := .198 + .118 * smoothstep(.085, .268, point.x)
		var t := clampf((depth + .047) / (lerpf(lower, .165, crown) + .047), 0.0, 1.0)
		var share := lerpf(t, smoothstep(0.0, 1.0, t), .14)
		var carried := pivot + offset + tilt * (point - pivot)
		# The waist return follows the outside of the ribs, then bends
		# back down behind the elbow. Hold the crest on the shoulder.
		var wrap := clampf((point.x - .099) / .191, 0.0, 1.0)
		var side := lerpf(wrap, smoothstep(0.0, 1.0, wrap), .20) * (1.0 - crown)
		carried -= Vector3(.080, .174, .0) * side * (1.0 - smoothstep(.120, .450, depth))
		carried.y -= .065 * smoothstep(1.38, 1.52, point.y) * (1.0 - smoothstep(.088, .194, depth))
		# Normalised morphs accumulate from base. Apply the change to the
		# position drawn with both clearance morphs, without adding them twice.
		points[i] += (carried - point) * (share * stature)
		normals[i] = normals[i].lerp(tilt * normals[i], share).normalized()
		if not tangents.is_empty():
			var tangent := Vector3(tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2])
			tangent = tangent.lerp(tilt * tangent, share).slide(normals[i]).normalized()
			for axis in 3:
				tangents[4 * i + axis] = tangent[axis]
	var result := []
	result.resize(Mesh.ARRAY_MAX)
	result[Mesh.ARRAY_VERTEX] = points
	result[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		result[Mesh.ARRAY_TANGENT] = tangents
	return result
