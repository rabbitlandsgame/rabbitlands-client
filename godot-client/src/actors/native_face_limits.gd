extends RefCounted
## Keep the lid patches, brows and underlying skin joined in model space.
## Long, thin triangles at the eye corners and nose need a margin even for
## small edits. Combined slider extremes can also fold wider triangles.
## Give those more room to compress before constraining the movement.

const MIN_FRACTION := 0.34
const WIDE_FRACTION := 0.05
const ASPECT := 0.16
const MIN_EDGE := 0.00065
const REGION := AABB(Vector3(-.090, 1.500, .010), Vector3(.180, .212, .120))

var rest := PackedVector3Array()
var aligned := PackedVector3Array()
var corrections := {}
var _triangles := PackedInt32Array()
var _normals := PackedVector3Array()
var _areas := PackedFloat32Array()
var _narrow := PackedByteArray()
var _junctions: Array[Vector3i] = []
var _fractions := PackedFloat32Array()

func _init(meshes: Array[Mesh]) -> void:
	var ids := {}
	for mesh in meshes:
		for surface in mesh.get_surface_count():
			if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for i in range(0, indices.size() - 2, 3):
				var a := vertices[indices[i]]
				var b := vertices[indices[i + 1]]
				var c := vertices[indices[i + 2]]
				if not REGION.has_point((a + b + c) / 3.0):
					continue
				var ab := a.distance_squared_to(b)
				var bc := b.distance_squared_to(c)
				var ca := c.distance_squared_to(a)
				var longest := maxf(ab, maxf(bc, ca))
				var normal := (b - a).cross(c - a)
				var area := normal.length()
				if area < 1e-9:
					continue
				var small := minf(ab, minf(bc, ca)) <= MIN_EDGE * MIN_EDGE
				_narrow.append(1 if small or area < ASPECT * longest else 0)
				for point: Vector3 in [a, b, c]:
					if not ids.has(point):
						ids[point] = rest.size()
						rest.append(point)
					_triangles.append(ids[point])
				_normals.append(normal / area)
				_areas.append(area)
	_find_junctions()

## An atlas cut can split the edge of only one of two adjacent faces.
## Matching only the endpoints then opens a slit under a curved sculpt.
## Find the three open edges of each T-junction on the shared rest mesh
## once, before either landmark alignment or the player's face edits.
func _find_junctions() -> void:
	var count := {}
	for base in range(0, _triangles.size(), 3):
		for j in 3:
			var a := _triangles[base + j]
			var b := _triangles[base + (j + 1) % 3]
			var edge := Vector2i(mini(a, b), maxi(a, b))
			count[edge] = int(count.get(edge, 0)) + 1
	var neighbors := {}
	for edge: Vector2i in count:
		if count[edge] != 1:
			continue
		for id in [edge.x, edge.y]:
			if not neighbors.has(id):
				neighbors[id] = []
		neighbors[edge.x].append(edge.y)
		neighbors[edge.y].append(edge.x)
	for cut: int in neighbors:
		var ends: Array = neighbors[cut]
		if ends.size() != 2:
			continue
		var a: int = ends[0]
		var b: int = ends[1]
		if b not in neighbors[a]:
			continue
		var delta := rest[b] - rest[a]
		var t := (rest[cut] - rest[a]).dot(delta) / delta.length_squared()
		if t > .0 and t < 1.0 and rest[cut].distance_squared_to(rest[a].lerp(rest[b], t)) < 2.5e-13:
			_junctions.append(Vector3i(a, cut, b))
			_fractions.append(t)

func _join(source: PackedVector3Array, points: PackedVector3Array, replacements: Dictionary) -> void:
	for i in _junctions.size():
		var j := _junctions[i]
		points[j.y] = points[j.x].lerp(points[j.z], _fractions[i])
		# Publish the endpoints too. fit() skips near-zero vertex
		# displacements, which would put the cut on a different line.
		for index in [j.x, j.y, j.z]:
			replacements[source[index]] = points[index]

## Use the gradient of projected area at all three vertices. Sharing the
## adjustment avoids pushing a corner through a smaller adjacent triangle.
## Exact position keys keep duplicate UV vertices and lid patches joined.
func constrain(source: PackedVector3Array, points: PackedVector3Array) -> Dictionary:
	var replacements := {}
	_join(source, points, replacements)
	# At a tightly closed lid, fixing the skin side of the seam can flatten
	# a much smaller adjacent eye triangle. Give these coupled constraints
	# more passes only while a corner is still in danger of folding.
	for pass_index in 48:
		var changed := false
		for i in _normals.size():
			var a := _triangles[3 * i]
			var b := _triangles[3 * i + 1]
			var c := _triangles[3 * i + 2]
			var gc := _normals[i].cross(points[b] - points[a])
			var allowed := MIN_FRACTION if _narrow[i] else WIDE_FRACTION
			var missing := allowed * _areas[i] - gc.dot(points[c] - points[a])
			if missing <= 1e-10:
				continue
			var ga := _normals[i].cross(points[c] - points[b])
			var gb := -ga - gc
			var factor := missing / maxf(ga.length_squared() + gb.length_squared() + gc.length_squared(), 1e-12)
			points[a] += ga * factor
			points[b] += gb * factor
			points[c] += gc * factor
			for j in [a, b, c]:
				replacements[source[j]] = points[j]
			changed = true
		if not changed:
			break
		_join(source, points, replacements)
		if (pass_index + 1) % 8 == 0 and _clear(points):
			break
	return replacements


func _clear(points: PackedVector3Array) -> bool:
	for i in _normals.size():
		var a := points[_triangles[3 * i]]
		var b := points[_triangles[3 * i + 1]]
		var c := points[_triangles[3 * i + 2]]
		if _normals[i].dot((b - a).cross(c - a)) < 0.5 * WIDE_FRACTION * _areas[i]:
			return false
	return true
