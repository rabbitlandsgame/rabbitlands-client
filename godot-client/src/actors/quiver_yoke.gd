extends RefCounted
## Continue the front pressure fit around a Human cape. Operate once, when
## the outfit is first cached. The case and arrow sockets are stationary.
const OUT := Vector3(0, .8, -.6)
const ALONG := Vector3(0, .6, .8)
const RELAX := &"Resting_Strap"
const LIMITS := "res://data/actors/quiver_rest.json"
static var _limits := {}


## Only fits verified in the relaxed pose get a drop. A new item still
## uses the shoulder and chest fit throughout its full range of motion.
static func rest_weight(outfit: String, visual: int) -> float:
	if visual <= 0 or outfit.is_empty():
		return 0.0
	if _limits.is_empty() and FileAccess.file_exists(LIMITS):
		_limits = JSON.parse_string(FileAccess.get_file_as_string(LIMITS))
	var row: Array = _limits.get(outfit, [])
	return clampf(row[visual - 1] / 100.0, 0.0, 1.0) if visual <= row.size() else 0.0


## Fitted Human capes already use the production body's rest coordinates.
## Project the upper panel onto the shoulder plane in meters.
static func sample(points: PackedVector3Array, patch: PackedVector3Array) -> void:
	for p: Vector3 in points:
		if p.x < -.198 or p.x > -.048:
			continue
		var s := p.dot(ALONG)
		if s > .720 and s < .894:
			patch.append(Vector3(p.x, s, p.dot(OUT)))


static func _pressure(p: Vector3, patch: PackedVector3Array) -> float:
	var s := p.dot(ALONG)
	if s < .750 or s > .866 or p.x < -.188 or p.x > -.061:
		return 0.0
	var depth := p.dot(OUT)
	var result := 0.0
	for v: Vector3 in patch:
		if absf(p.x - v.x) < .021 and absf(s - v.y) < .021:
			# Allow for travel of the upper cloth as the bow arm rises.
			result = maxf(result, .016 + 1.18 * (v.z - depth))
	return result


## Fit on the wearer, then solve for the input of the shared body field.
## Its displacements are small, so fixed-point inversion converges quickly.
## If the target cannot be reached, leave the entire bend out of this fit.
static func _transfer(point: Vector3, motion: Vector3, map: Transform3D, frame: Dictionary) -> Vector3:
	var delta := map.basis * motion
	var rest := map * point
	var target := CharacterProportions.body_point(rest, frame) + delta
	var trial := rest + delta
	for iteration: int in 10:
		var error := target - CharacterProportions.body_point(trial, frame)
		if error.length_squared() <= 1e-13:
			return map.affine_inverse() * trial
		trial += error
	return Vector3.INF


static func fit(field: Dictionary, binding: Dictionary, arrays: Array,
		wrap: Array, plate: Array, weight: float, rest: Array) -> void:
	var base: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var armor: PackedVector3Array = plate[Mesh.ARRAY_VERTEX]
	var cape: PackedVector3Array = wrap[Mesh.ARRAY_VERTEX]
	var frame: Dictionary = field.frame
	var worn := PackedVector3Array()
	var mobile := PackedByteArray()
	var seam := PackedInt32Array()
	var first := {}
	var height := 0.0
	var start := .625
	var needed := PackedByteArray()
	needed.resize(base.size())
	worn.resize(base.size())
	mobile.resize(base.size())
	seam.resize(base.size())
	for i: int in base.size():
		# Only the flexible band lifts in the authored armor morph. Its
		# upward travel ends at a different rivet on each quiver.
		mobile[i] = int(base[i].y > 1.28 and armor[i].y - base[i].y > .00002)
	var faces: Array[Vector3i] = []
	for i: int in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if mobile[a] + mobile[b] + mobile[c] == 0:
			continue
		faces.append(Vector3i(a, b, c))
		needed[a] = 1
		needed[b] = 1
		needed[c] = 1
	for i: int in base.size():
		if not needed[i]:
			continue
		var map := CharacterProportions._body_vertex_map(arrays, i, binding)
		if absf(map.basis.determinant()) < .000001:
			return
		var skin := CharacterProportions.body_point(map * base[i], frame)
		var suit := CharacterProportions.body_point(map * armor[i], frame)
		var fabric := CharacterProportions.body_point(map * cape[i], frame)
		var point := map.affine_inverse() * (fabric + (suit - skin) * weight)
		worn[i] = point
		if not mobile[i]:
			seam[i] = i
			if base[i].z < -.04 and base[i].y > 1.305:
				start = maxf(start, point.dot(ALONG))
			continue
		if not first.has(point):
			first[point] = i
			if armor[i].y - base[i].y > .018 and height < .070:
				height = minf(.070, maxf(height, _pressure(point, field.yoke)))
		seam[i] = first[point]
	for i: int in faces.size():
		var face := faces[i]
		faces[i] = Vector3i(seam[face.x], seam[face.y], seam[face.z])
	if height < .004:
		height = 0.0
	var lift := PackedFloat32Array()
	lift.resize(base.size())
	for i: int in first.values():
		var p := worn[i]
		# Taper out at the crown, where the front fit already carries the
		# full depth of the armor. Adding that pressure twice leaves air.
		var along := p.dot(ALONG)
		var arc := smoothstep(start, start + .086, along)
		var crest := smoothstep(maxf(.783, start + .035), .884, along)
		arc *= 1.0 - smoothstep(-.006, .054, p.z)
		arc *= (1.0 - smoothstep(-.047, .044, p.x)) * smoothstep(1.298, 1.409, p.y)
		lift[i] = lerpf(height, minf(.010, height * .25), crest) * arc
	_limit_slope(faces, worn, lift)
	var up := PackedVector3Array()
	var tilt := PackedVector3Array()
	up.resize(base.size())
	tilt.resize(base.size())
	var gain := _safe_gain(faces, worn, lift, up, tilt, OUT)
	for i: int in base.size():
		if not mobile[i] or not needed[i] or lift[seam[i]] <= 0.0:
			continue
		var map := CharacterProportions._body_vertex_map(arrays, i, binding)
		var motion := OUT * (gain * lift[seam[i]])
		var moved := _transfer(cape[i], motion, map, frame)
		if not moved.is_finite():
			return
		cape[i] = moved
		worn[i] += motion
	wrap[Mesh.ARRAY_VERTEX] = cape
	_bend_highlights(wrap, up, tilt, seam, mobile, gain)
	# The cape has a closer cut with both arms down. Follow the same rest
	# weight with a separate bend. Draw and reach keep the full fit above.
	var fall := PackedFloat32Array()
	fall.resize(base.size())
	for i: int in first.values():
		var p := worn[i]
		var arc := smoothstep(-.197, -.059, p.z) * (1.0 - smoothstep(.003, .118, p.z))
		arc *= smoothstep(1.37, 1.475, p.y) * (1.0 - smoothstep(-.101, -.04, p.x))
		fall[i] = .050 * arc
	_limit_slope(faces, worn, fall)
	up.fill(Vector3.ZERO)
	tilt.fill(Vector3.ZERO)
	gain = _safe_gain(faces, worn, fall, up, tilt, Vector3.DOWN)
	# This normalized target adds a displacement to the already-worn
	# geometry. Its neutral position is the bare base, never a second cape.
	var relaxed := base.duplicate()
	for i: int in base.size():
		if not mobile[i] or not needed[i] or fall[seam[i]] <= 0.0:
			continue
		var map := CharacterProportions._body_vertex_map(arrays, i, binding)
		var moved := _transfer(base[i], Vector3.DOWN * (gain * fall[seam[i]]), map, frame)
		if not moved.is_finite():
			return
		relaxed[i] = moved
	rest[Mesh.ARRAY_VERTEX] = relaxed
	_bend_highlights(rest, up, tilt, seam, mobile, gain)


## Long thin leather edges fold if nearby corners move independently.
## Limit the slope both along the longest side and across its altitude.
## Sharing the adjustment at UV splits keeps both sides of a seam together.
static func _limit_slope(faces: Array[Vector3i], p: PackedVector3Array, lift: PackedFloat32Array) -> void:
	var corners: Array[Vector3i] = []
	var weights := PackedVector3Array()
	var changes := PackedVector3Array()
	var bounds := PackedFloat32Array()
	for tri: Vector3i in faces:
		var a := tri.x
		var b := tri.y
		var c := tri.z
		if maxf(lift[a], maxf(lift[b], lift[c])) <= 0.0:
			continue
		var lengths := Vector3(p[a].distance_squared_to(p[b]), p[b].distance_squared_to(p[c]),
			p[c].distance_squared_to(p[a]))
		var k := lengths.max_axis_index()
		a = tri[k]
		b = tri[(k + 1) % 3]
		c = tri[(k + 2) % 3]
		if lengths[k] <= 1e-14:
			continue
		var edge := p[b] - p[a]
		var leg := p[c] - p[a]
		var t := leg.dot(edge) / lengths[k]
		var free := Vector3(float(lift[a] > 0.0), float(lift[b] > 0.0), float(lift[c] > 0.0))
		for axis: int in 2:
			var row := Vector3(t - 1.0, -t, 1.0) if axis == 0 else Vector3(-1, 1, 0)
			var span := (leg - t * edge).length() if axis == 0 else edge.length()
			var movable := row * free
			if movable.length_squared() < 1e-7:
				continue
			corners.append(Vector3i(a, b, c))
			weights.append(row)
			changes.append(movable / movable.length_squared())
			bounds.append(.49 * span)
	for sweep: int in 18:
		var solved := true
		for i: int in corners.size():
			var tri := corners[i]
			var slope := weights[i].dot(Vector3(lift[tri.x], lift[tri.y], lift[tri.z]))
			var excess := slope - clampf(slope, -bounds[i], bounds[i])
			if absf(excess) <= .000002:
				continue
			solved = false
			for j: int in 3:
				lift[tri[j]] = maxf(0.0, lift[tri[j]] - changes[i][j] * excess)
		if solved:
			break


## All displacements are parallel. The signed area of each triangle is
## therefore linear in the final gain. Reserve at least 27% of the area
## projected onto its original plane, even when relaxation did not settle.
static func _safe_gain(faces: Array[Vector3i], p: PackedVector3Array, lift: PackedFloat32Array,
		up: PackedVector3Array, tilt: PackedVector3Array, direction: Vector3) -> float:
	var limit := 1.0
	for tri: Vector3i in faces:
		var ab := p[tri.y] - p[tri.x]
		var ac := p[tri.z] - p[tri.x]
		var u := lift[tri.y] - lift[tri.x]
		var v := lift[tri.z] - lift[tri.x]
		var n := ab.cross(ac)
		var change := direction.cross(u * ac - v * ab)
		var ratio := n.dot(change) / maxf(1e-14, n.length_squared())
		limit = maxf(limit, -ratio / .73)
		for j: int in 3:
			var a := tri[j]
			var b := tri[(j + 1) % 3]
			var span := maxf(.0002, p[a].distance_to(p[b]))
			limit = maxf(limit, absf(lift[a] - lift[b]) / (.57 * span))
			up[a] += n
			tilt[a] += change
	return 1.0 / limit


## Rotate the existing painted surface frame with the area-weighted bend.
## The same rotation at a split preserves authored hard edges and UV seams.
static func _bend_highlights(shape: Array, up: PackedVector3Array, tilt: PackedVector3Array,
		seam: PackedInt32Array, mobile: PackedByteArray, gain: float) -> void:
	if shape[Mesh.ARRAY_NORMAL] == null:
		return
	var normals: PackedVector3Array = shape[Mesh.ARRAY_NORMAL]
	var tangents := PackedFloat32Array()
	if shape[Mesh.ARRAY_TANGENT] != null:
		tangents = shape[Mesh.ARRAY_TANGENT]
	for i: int in normals.size():
		if not mobile[i]:
			continue
		var j := seam[i]
		if tilt[j].length_squared() < 1e-16 or up[j].length_squared() < 1e-16:
			continue
		var after := up[j] + tilt[j] * gain
		if after.length_squared() < 1e-16:
			continue
		var bend := Quaternion(up[j].normalized(), after.normalized())
		normals[i] = bend * normals[i]
		if tangents.size() == 4 * normals.size():
			var at := i * 4
			var t := bend * Vector3(tangents[at], tangents[at + 1], tangents[at + 2])
			for k: int in 3:
				tangents[at + k] = t[k]
	shape[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		shape[Mesh.ARRAY_TANGENT] = tangents
