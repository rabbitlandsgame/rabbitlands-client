extends RefCounted
## Group triangle islands on the bind mesh. A UV or a normal seam can
## duplicate a corner, so the index buffer alone would split one piece in two.

static func _root(parents: PackedInt32Array, vertex: int) -> int:
	while parents[vertex] != vertex:
		parents[vertex] = parents[parents[vertex]]
		vertex = parents[vertex]
	return vertex


static func labels(points: PackedVector3Array, indices: PackedInt32Array) -> PackedInt32Array:
	var parents := PackedInt32Array()
	parents.resize(points.size())
	var first := {}
	for i in points.size():
		var p := points[i]
		if not first.has(p):
			first[p] = i
		parents[i] = first[p]
	for i in range(0, indices.size(), 3):
		var key := _root(parents, indices[i])
		parents[_root(parents, indices[i + 1])] = key
		parents[_root(parents, indices[i + 2])] = key
	for i in points.size():
		parents[i] = _root(parents, i)
	return parents
