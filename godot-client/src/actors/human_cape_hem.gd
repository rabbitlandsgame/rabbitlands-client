extends RefCounted
## The two Human patterns have one free sheet each below the belt. Sample
## the pieces actually worn, including the moving thigh flaps and the heel
## of a sabaton. The probes keep their garment's bone weights and binds.
## Cache the small set of rear points per garment. A new wearer needs only
## the current bone transforms. All fitted Humans use the same bone order.

## Measurements in meters in the cape's spine frame. The lower part of
## each pattern is shared by all outfits. Use the inner folds at the waist,
## knee and hem. The armor pattern hangs farther back at all three heights.

const CELL := Vector2(.14, .10)
const LANES := [-.222, 0.0, .222]
const HEIGHTS := [.975, .635, .325]
const DEPTHS := [.202, .200, .149]
const PLATE := .043
const CLEARANCE := .020
static var _patterns: Dictionary = {}


class Profile:
	var bones := PackedInt32Array()
	var indices := PackedInt32Array()
	var local := PackedVector3Array()
	var weights := PackedFloat32Array()
	var ends := PackedInt32Array()

	func add(rig: Skeleton3D, skin: Skin, arrays: Array, index: int) -> void:
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var binds: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var shares: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var stride := binds.size() / vertices.size()
		var first := indices.size()
		var total := 0.0
		for slot: int in stride:
			var k := index * stride + slot
			var weight := shares[k]
			var bind := binds[k]
			if weight <= 0.0 or bind < 0 or bind >= skin.get_bind_count():
				continue
			var name := skin.get_bind_name(bind)
			var bone := skin.get_bind_bone(bind) if name.is_empty() else rig.find_bone(name)
			if bone < 0 or bone >= rig.get_bone_count():
				continue
			var i := bones.find(bone)
			if i < 0:
				i = bones.size()
				bones.append(bone)
			indices.append(i)
			total += weight
			weights.append(weight)
			local.append(skin.get_bind_pose(bind) * vertices[index])
		if total < .999:
			# Only skin complete samples. An absent bind must not pull a
			# point toward the world origin.
			indices.resize(first)
			weights.resize(first)
			local.resize(first)
			return
		ends.append(indices.size())

	func sample(rig: Skeleton3D, inverse: Transform3D, points: PackedVector3Array) -> void:
		var palette: Array[Transform3D] = []
		for bone: int in bones:
			palette.append(inverse * rig.get_bone_global_pose(bone))
		var at := 0
		for stop: int in ends:
			var point := Vector3.ZERO
			while at < stop:
				point += (palette[indices[at]] * local[at]) * weights[at]
				at += 1
			if point.z < 0.0:
				points.append(point)


static func clear() -> void:
	_patterns.clear()


static func _measure(rig: Skeleton3D, parts: Array, boots: bool) -> Profile:
	var key := PackedInt64Array()
	var pieces: Array[MeshInstance3D] = []
	for part: Node in parts:
		var piece := part as MeshInstance3D
		if piece == null or piece.skin == null or piece.mesh == null:
			continue
		# Human pants and boots use the lined variant even with starter clothes.
		var backing := &"boot_backing_with_legs" if boots else &"leg_backing_with_boots"
		if piece.has_meta("suppress_generated_backing") or not bool(piece.get_meta(backing, true)):
			continue
		pieces.append(piece)
		key.append(piece.mesh.get_instance_id())
		key.append(piece.skin.get_instance_id())
	if key.is_empty():
		return null
	key.append(int(boots))
	if _patterns.has(key):
		return _patterns[key] as Profile
	# Mesh arrays stay local to measurement and never enter the cache.
	var cells: Dictionary = {}
	var result := Profile.new()
	for piece: MeshInstance3D in pieces:
		for surface: int in piece.mesh.get_surface_count():
			var arrays := piece.mesh.surface_get_arrays(surface)
			if arrays.size() < Mesh.ARRAY_MAX or arrays[Mesh.ARRAY_VERTEX] == null:
				continue
			if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i: int in vertices.size():
				var v := vertices[i]
				# A sharp turn can raise a low cuff into the outer fold.
				# Include the full heel as the foot rolls off the ground.
				if v.z > -.078 or v.y > 1.115 or (not boots and v.y < .04):
					continue
				var cell := Vector2i(floori(v.x / CELL.x), floori(v.y / CELL.y))
				if not cells.has(cell) or v.z < float(cells[cell][0]):
					cells[cell] = [v.z, piece.skin, arrays, i]
	for row: Array in cells.values():
		result.add(rig, row[1], row[2], row[3])
	if _patterns.size() >= 320:
		_patterns.erase(_patterns.keys()[0])
	_patterns[key] = result
	return result


var guards: Profile
var shoes: Profile
var armor := false
var _previous := PackedVector3Array()
var _preview_base := PackedVector3Array()
var _held_guards: Profile
var _held_shoes: Profile
var _held_armor := false


func fit(rig: Skeleton3D, legs: Array, boots: Array, armored: bool) -> void:
	guards = _measure(rig, legs, false)
	shoes = _measure(rig, boots, true)
	armor = armored


func reset() -> void:
	_previous.clear()


## Save the fold before the current legwear pushes it out. A paused
## preview can gain or lose a layer, including the entire plated torso.
func remember_gear(pose: PackedVector3Array) -> void:
	_preview_base = pose.duplicate()
	_held_guards = guards
	_held_shoes = shoes
	_held_armor = armor


func for_preview(rig: Skeleton3D, frame: Transform3D, pose: PackedVector3Array) -> PackedVector3Array:
	if guards == _held_guards and shoes == _held_shoes and armor == _held_armor:
		return pose
	# Start from the same fold every time, so removing the armor also
	# releases the extra clearance and repeated swaps never add up.
	var fitted := _preview_base.duplicate() if _preview_base.size() == pose.size() else pose.duplicate()
	project(rig, frame, fitted)
	return fitted


## The live solver can transfer contact to the opposite strip in one step.
## Spread that change over a few steps without feeding it into the simulation.
## The authored clips already carry their own timing. Seed the next live
## step from the last recorded pose before applying boot clearance.
func follow(pose: PackedVector3Array, step: float) -> void:
	if step > 0.0 and _previous.size() == pose.size():
		var knee := 1.0 - exp(-26.0 * step)
		var edge := 1.0 - exp(-19.0 * step)
		for chain: int in 3:
			var i := chain * 4 + 2
			pose[i] = _previous[i].lerp(pose[i], knee)
			pose[i + 1] = _previous[i + 1].lerp(pose[i + 1], edge)
	_previous = pose.duplicate()


## Let the rising heel gather the cloth ahead of contact. The center fold
## moves more than the far corner. A smooth ramp avoids a jump when the
## ankle crosses the edge. These ankle positions include the starter boots.
static func sweep(pose: PackedVector3Array, left: Vector3, right: Vector3) -> void:
	for chain: int in 3:
		var i := chain * 4 + 3
		var hem := pose[i]
		var x := .227 * (chain - 1) + .8 * hem.x
		var move := maxf(_heel_pull(hem, x, left), _heel_pull(hem, x, right))
		pose[i] += Vector3(0.0, .38, -1.0) * move
		pose[i - 1] += Vector3(0.0, .20, -.515) * move


static func _heel_pull(hem: Vector3, x: float, ankle: Vector3) -> float:
	var height := smoothstep(.05, .25, ankle.y - .28 * hem.y)
	var share := 1.0 - smoothstep(.14, .675, absf(x - ankle.x))
	var depth := hem.z - ankle.z - .078
	# Round off max(0, depth) with a quadratic over the ankle's approach.
	const RAMP := .21
	var overlap := clampf(depth + RAMP, 0.0, 2.0 * RAMP)
	return height * share * (maxf(depth - RAMP, 0.0) + overlap * overlap / (4.0 * RAMP))


func project(rig: Skeleton3D, frame: Transform3D, pose: PackedVector3Array) -> void:
	if guards == null and shoes == null:
		return
	var points := PackedVector3Array()
	var inverse := frame.affine_inverse()
	if guards != null:
		guards.sample(rig, inverse, points)
	if shoes != null:
		shoes.sample(rig, inverse, points)
	# Compare each strip with the rear of the pieces in the spine frame.
	# A neighboring strip shares the pull of a nearby plate. Use the largest
	# required clearance once, so overlapping layers cannot add their pushes.
	for chain: int in 3:
		var start := chain * 4
		var bottom := .305 + pose[start + 3].y
		for row: int in 3:
			var i := start + 1 + row
			var at := pose[i]
			var x := float(LANES[chain]) + at.x
			var y := float(HEIGHTS[row]) + at.y
			var z := at.z - float(DEPTHS[row]) - (PLATE if armor else 0.0) + CLEARANCE
			var push := 0.0
			for p: Vector3 in points:
				var need := z - p.z
				# The braided corners curve forward beyond the last chain.
				if row == 2:
					need += .012 * smoothstep(.215, .305, absf(p.x))
				if need <= push or p.y < bottom - .14:
					continue
				need *= 1.0 - smoothstep(.10, .255, absf(p.x - x))
				need *= 1.0 - smoothstep(.17, .41, absf(p.y - y))
				need *= smoothstep(-.14, -.015, p.y - bottom)
				push = maxf(push, need)
			at.z -= push
			pose[i] = at
