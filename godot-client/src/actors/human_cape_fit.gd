extends RefCounted
## Each Human cape shares the native materials, binds and motion player.
## The same point drives both sides of a trim seam, and the lining is an inward
## offset from that point. Mounted armor uses the seated garment directly.
## A shirt uses its own closer cut, at rest and in motion.

const Hem := preload("res://src/actors/human_cape_hem.gd")
const DATA := preload("res://src/actors/cape_approved_data.gd")
const SLING := preload("res://src/actors/cape_quiver_fit.gd")
const PATH := "res://data/actors/cape_motion/human-fit.bin"
const MAGIC := "RLCAPE08"
const DRAW := &"Bow_Clearance"
const REACH := &"Reach_Clearance"
const IDLE := &"Resting_Yoke"
const STOCK := &"Stock_Clearance"
const CORRECTIONS := [DRAW, REACH, IDLE, STOCK, &"Trigger_Elbow", &"Support_Elbow",
	&"Stock_Raise", &"Bow_Ready"]
const RIDING := [&"Holding_Reins"]
const RELAXED := [&"idle", &"turn", &"combat_idle", &"walk", &"run",
	&"ranged_draw", &"ranged_hold", &"ranged_attack"]
const REFERENCE := &"cape_mounted_source"
const OUTFIT := &"cape_outfit"
const THICKNESS := 0.0034
const MAX_RECORD := 1024 * 1024
const CACHE_LIMIT := 32
const YOKE_CARRY := [0.0, 1.0, .68, .40]

## The offline fitting pass plays a candidate in its staging folder.
## Decoded rows and layouts always belong to the same archive.
static var archive_path := PATH:
	set(value):
		if archive_path != value:
			clear()
			archive_path = value

static var _records: Dictionary = {}
static var _start := 0
static var _layouts: Dictionary = {}
static var _meshes: Dictionary = {}


## Convert the upper arms into the two shoulder lifts in the same frame as
## the fitter. Inward is positive on both sides. A crossbow can bring both
## elbows in front of the chest on the way to the firing position. That brief
## pose needs its own clearance, especially over broad shoulder plates.
class Shoulders:
	var spine: int
	var right: Vector2i
	var left: Vector2i

	func _init(rig: Skeleton3D) -> void:
		spine = rig.find_bone("spine_03")
		right = Vector2i(rig.find_bone("upperarm_r"), rig.find_bone("lowerarm_r"))
		left = Vector2i(rig.find_bone("upperarm_l"), rig.find_bone("lowerarm_l"))

	func _direction(rig: Skeleton3D, arm: Vector2i, frame: Basis) -> Vector3:
		var elbow := rig.get_bone_global_pose(arm.y).origin
		return (frame * (elbow - rig.get_bone_global_pose(arm.x).origin)).normalized()

	func pose(node: MeshInstance3D, rig: Skeleton3D, draw: float, stock: float) -> void:
		var low := 0.0
		var trigger := 0.0
		var support := 0.0
		var crossing := 0.0
		if (draw > 0.0 or stock > 0.0) and rig != null and spine >= 0 and node.skin != null and \
				node.skin.get_bind_count() > 12 and mini(right.x, right.y) >= 0 and mini(left.x, left.y) >= 0:
			# Bind 12 is the torso after the twelve free cloth links.
			var frame := (rig.get_bone_global_pose(spine).basis * node.skin.get_bind_pose(12).basis).inverse()
			var r := _direction(rig, right, frame)
			if draw > 0.0:
				# The drawing elbow sweeps inward, then opens out at full draw.
				var high := smoothstep(-.53, .305, r.dot(Vector3(.4, .8, .43)))
				high *= 1.0 - .455 * (1.0 - smoothstep(-.31, .14, r.x)) * smoothstep(-.3, .02, r.y)
				low = draw * (1.0 - high)
			if stock > 0.0:
				var l := _direction(rig, left, frame)
				l.x = -l.x
				var lift := Vector3(.5, 1.0, .35)
				var a := smoothstep(-.435, .535, r.dot(lift))
				var b := smoothstep(-.435, .34, l.dot(lift))
				crossing = stock * smoothstep(1.057, 1.4, r.z + l.z + .4 * (r.y + l.y))
				var room := (stock - crossing) / maxf(1.0, a + b)
				trigger = a * room
				support = b * room
		_set_weight(node, 0, draw - low)
		_set_weight(node, 3, maxf(0.0, stock - crossing - trigger - support))
		_set_weight(node, 4, trigger)
		_set_weight(node, 5, support)
		_set_weight(node, 6, crossing)
		_set_weight(node, 7, low)

	func _set_weight(node: MeshInstance3D, index: int, value: float) -> void:
		if not is_equal_approx(node.get_blend_shape_value(index), value):
			node.set_blend_shape_value(index, value)


static func bow_amount(node: MeshInstance3D) -> float:
	return node.get_blend_shape_value(0) + node.get_blend_shape_value(7)


static func stock_amount(node: MeshInstance3D) -> float:
	return node.get_blend_shape_value(3) + node.get_blend_shape_value(4) \
		+ node.get_blend_shape_value(5) + node.get_blend_shape_value(6)


static func clear() -> void:
	Hem.clear()
	_records.clear()
	_layouts.clear()
	_meshes.clear()
	_start = 0


## On a deep bend the simulated waist can rise through the shoulder blades.
## Keep the yoke's first moving row on the back of the garment. Let the two
## lower rows carry progressively less of the correction. These distances
## are in the mesh's spine frame, independent of the actor's world scale.
static func yoke_offset(displacement: Vector3) -> Vector3:
	var excess := maxf(absf(displacement.x) - .075,
		maxf(displacement.y - .025, displacement.z - .095))
	if excess <= 0.0:
		return Vector3.ZERO
	var side := .092 * tanh(displacement.x / .092)
	var lift := .058 * tanh(displacement.y / .058)
	var forward := minf(displacement.z, .068 - .96 * lift - .47 * absf(side))
	var bounded := Vector3(side, lift, forward)
	return (bounded - displacement) * smoothstep(0.0, .065, excess)


## A shoulder pulling sideways or upward leaves less room to travel forward
## across the ribs. The center fold runs over the spine and has less slack.
## Keep the first free row behind the torso even when a bent leg pushes a
## chain toward the body. Do not constrain its backward swing.
static func forward_limit(shift: Vector3, chain: int, draw := 0.0) -> float:
	var room := .057 if chain == 1 else .086
	if draw > 0.0 and chain != 1:
		# Lowering a bow can pull a side panel down and out over the
		# pointed back of a pauldron. Keep slack for that corner until
		# the shoulder relaxes, even on the first tick of the transition.
		var outward := -shift.x if chain == 0 else shift.x
		room -= .05 * draw * smoothstep(.035, .071, outward) * (1.0 - smoothstep(-.004, .008, shift.y))
	return minf(room - .91 * absf(shift.x) - .89 * maxf(shift.y, 0.0) - shift.z, 0.0)


## Project all three strips in the cape's spine frame. The nearer hip
## determines how much room is left for the belt when the pelvis turns.
## Leg and boot clearance follows this pass, after the final fold shape.
static func fit_drape(pose: PackedVector3Array, hip: float, draw: float, simulated: bool) -> void:
	var belt := .018 + hip + .65 * maxf(hip, 0.0)
	var links := YOKE_CARRY.size()
	for chain: int in 3:
		var start := chain * links
		var first := pose[start + 1]
		var relief := yoke_offset(first) if simulated else Vector3.ZERO
		var waist := first + relief
		relief.z += minf(forward_limit(waist, chain, draw), belt - waist.z)
		waist = first + relief
		if simulated:
			# The coarse chest capsule can bow the waist away from an
			# already fitted back. Relax this row toward the fold below
			# it as the cloth settles. Keep the hem free to trail a turn.
			var knee := pose[start + 2]
			var still := 1.0 - smoothstep(.048, .181, maxf(absf(knee.x), absf(knee.y)))
			var target := waist
			target.z += still * maxf(.034 + .59 * knee.z - waist.z, 0.0)
			target.z += minf(forward_limit(target, chain, draw), belt - target.z)
			waist.z = maxf(waist.z, target.z)
		for link: int in range(2, links):
			var shift := pose[start + link] + relief * float(YOKE_CARRY[link])
			# During a fast twist the hem can fly sideways and rise as
			# high as the belt. Leave less room to swing forward then.
			var lift := maxf(shift.y, absf(shift.x) * .5) / float(link - 1)
			var limit := lerpf(.157, -.059, smoothstep(.009, .173, lift))
			shift.z = minf(shift.z, limit)
			pose[start + link] = shift
		pose[start + 1] = waist
		_smooth_fold(pose, start, chain, belt, draw)


## The weave has a little free travel, then pulls taut. Leave more
## freedom below the hands and round off the end of a sideways swing.
static func _sway(x: float, slack: float, room: float) -> float:
	var pull := absf(x) - slack
	return x if pull <= 0.0 else signf(x) * (slack + room * tanh(pull / room))


static func _smooth_fold(pose: PackedVector3Array, start: int, chain: int, belt: float, draw: float) -> void:
	var waist := pose[start + 1]
	var knee := pose[start + 2]
	var hem := pose[start + 3]
	waist.x = _sway(waist.x, .013, .032)
	knee.x = _sway(knee.x, .030, .079)
	# A running stride can drag the waist down as the knee comes up.
	# Spread the bend over both rows to avoid folding the cloth in half.
	var tension := smoothstep(.046, .167, maxf(-waist.z, .82 * (knee.y - waist.y)))
	var back := .17 * waist.z + .19 * knee.z - .018
	waist.z += tension * maxf(0.0, back - waist.z)
	waist.y += tension * maxf(0.0, .16 * knee.y - waist.y)
	waist.z += minf(forward_limit(waist, chain, draw), belt - waist.z)
	var target := waist.lerp(hem, .52)
	knee.z += tension * .76 * minf(0.0, target.z - .043 - knee.z)
	knee.y += tension * .73 * minf(0.0, maxf(target.y, .024) - knee.y)

	# A flying hem rises as it trails the runner. Let the knee and waist
	# take most of a sudden pull so the edge stays clear of the heel.
	hem.x = _sway(hem.x, .057, .119)
	var taut := smoothstep(.086, .412, maxf(absf(hem.x), -hem.z))
	hem.y += taut * maxf(0.0, .139 - hem.y)
	knee.y += taut * maxf(0.0, .055 - knee.y)
	var dip := maxf(0.0, knee.z - hem.z - .128)
	var excess := dip - .082 * tanh(dip / .082)
	waist.z -= .28 * excess
	knee.z -= .70 * excess
	hem.z += .30 * excess
	pose[start + 1] = waist
	pose[start + 2] = knee
	pose[start + 3] = hem


static func mounted_source(mesh: Mesh) -> Mesh:
	return mesh.get_meta(REFERENCE, mesh) as Mesh if mesh != null else null


static func for_outfit(template: String, torso: int, source: Mesh, quiver := false) -> Mesh:
	if source == null or source.get_surface_count() != 3:
		return source
	if template not in ["luminous_male", "luminous_female"]:
		return source
	var name := "%s-%d" % [template.trim_prefix("luminous_"), torso]
	var fit := _cached("shirt" if torso == 0 else "armor", name, source, false, quiver)
	return fit if fit != null else source


static func for_rider(on_foot: Mesh) -> Mesh:
	if on_foot == null or not on_foot.has_meta(OUTFIT):
		return null
	var name := str(on_foot.get_meta(OUTFIT))
	var layout := "rider-shirt" if name.ends_with("-0") else "rider-armor"
	return _cached(layout, "rider-" + name, mounted_source(on_foot), true)


static func _cached(layout: String, name: String, source: Mesh, riding: bool, quiver := false) -> Mesh:
	var key := "%s/%d/%d" % [name, source.get_instance_id(), int(quiver)]
	if _meshes.has(key):
		return _meshes[key] as Mesh
	var mesh := _load_fit(layout, name, source, riding, quiver)
	if mesh == null:
		return null
	if not riding:
		mesh.set_meta(REFERENCE, source)
		mesh.set_meta(OUTFIT, name)
	if _meshes.size() >= CACHE_LIMIT:
		_meshes.erase(_meshes.keys()[0])
	_meshes[key] = mesh
	return mesh


static func _load_fit(layout: String, name: String, source: Mesh, riding: bool, quiver := false) -> ArrayMesh:
	# Decode one torso at a time. Missing or newer equipment keeps its normal
	# shared fit, including when the optional data has not arrived yet.
	if not FileAccess.file_exists(archive_path):
		return null
	var file := FileAccess.open(archive_path, FileAccess.READ)
	if file == null:
		return null
	if _records.is_empty():
		if file.get_buffer(MAGIC.length()).get_string_from_ascii() != MAGIC:
			return null
		var length := file.get_32()
		if length <= 0 or length > MAX_RECORD or file.get_position() + length > file.get_length():
			return null
		var index: Variant = bytes_to_var(file.get_buffer(length))
		if not index is Dictionary or not index.has("shirt") or not index.has("armor"):
			return null
		_records = index
		_start = file.get_position()
	if not _records.has(name):
		return null
	if not _layouts.has(layout):
		var shared := _read(file, layout)
		if not _valid_layout(shared):
			return null
		_layouts[layout] = shared
	var corrections := RIDING if riding else CORRECTIONS
	var fit := _read(file, name, 5 + corrections.size() * 2)
	if fit.is_empty() or fit[0].size() != fit[1].size():
		return null
	var cut: Array = _layouts[layout]
	if cut[0].size() + fit[0].size() == 0:
		return null
	for k: int in corrections.size():
		var index := 5 + 2 * k
		if not fit[index] is PackedVector3Array or not fit[index + 1] is PackedVector3Array:
			return null
		if fit[index].size() != fit[0].size() or fit[index + 1].size() != fit[1].size():
			return null
	for i: int in 3:
		var layer: Array = cut[2 + i]
		if not fit[2 + i] is PackedFloat32Array or layer[4].size() + fit[2 + i].size() != layer[3].size():
			return null

	# Each job owns its arrays. Only the caller creates and publishes the
	# mesh, in the archive's stable order, once every surface is ready.
	var jobs: Array[Dictionary] = []
	for k: int in corrections.size() + 1:
		jobs.append({})
	var build := func(k: int) -> void: jobs[k].layers = _layers(cut, fit, k, name, quiver)
	if OS.get_thread_caller_id() == OS.get_main_thread_id() and OS.get_processor_count() > 1:
		var task := WorkerThreadPool.add_group_task(build, jobs.size(), -1, true, "Cape fit")
		WorkerThreadPool.wait_for_group_task_completion(task)
	else:
		for k: int in jobs.size():
			build.call(k)
	for job: Dictionary in jobs:
		if not job.has("layers") or job.layers.size() != 3:
			return null
	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for correction: StringName in corrections:
		mesh.add_blend_shape(correction)
	for i: int in 3:
		var shapes: Array[Array] = []
		for k: int in corrections.size():
			shapes.append(jobs[k + 1].layers[i])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, jobs[0].layers[i], shapes, {},
			Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		mesh.surface_set_material(i, source.surface_get_material(i))
		mesh.surface_set_name(i, source.surface_get_name(i))
	mesh.set_meta(DATA.EMBROIDERY_UV, true)
	return mesh


static func _layers(cut: Array, fit: Array, pose: int, name: String, quiver: bool) -> Array:
	# Keep the shared hem immutable. Each pose has its own shoulder piece.
	var points: PackedVector3Array = cut[0].duplicate()
	var normals: PackedVector3Array = cut[1].duplicate()
	var start := points.size()
	points.append_array(fit[0])
	normals.append_array(fit[1])
	# On foot, travel is the base shape. Only points beyond the shared hem
	# need deltas. A rider has a separate correction for holding the reins.
	if pose > 0:
		var index := 5 + 2 * (pose - 1)
		var lift: PackedVector3Array = fit[index]
		var turn: PackedVector3Array = fit[index + 1]
		for j: int in lift.size():
			points[j + start] += lift[j]
			normals[j + start] += turn[j]
	if quiver:
		SLING.fit(name, points, normals)
	if not name.ends_with("-0") and not name.begins_with("rider-"):
		_clear_worn_armor(points, normals)
	var surfaces := []
	for i: int in 3:
		var layer: Array = cut[2 + i]
		var arrays := _shape(points, normals, layer[0])
		if arrays.is_empty():
			return []
		surfaces.append(arrays)
		if pose > 0:
			continue
		var weights: PackedFloat32Array = layer[4].duplicate()
		weights.append_array(fit[2 + i])
		var bones: PackedInt32Array = layer[3]
		if quiver:
			bones = bones.duplicate()
			SLING.anchor_skin(points, layer[0], bones, weights)
		arrays[Mesh.ARRAY_TEX_UV] = layer[1]
		arrays[Mesh.ARRAY_TEX_UV2] = DATA.embroidery_uv(arrays[Mesh.ARRAY_VERTEX])
		arrays[Mesh.ARRAY_INDEX] = layer[2]
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	return surfaces


## The fitted jackets can stand up to 9 mm farther out than the armor
## used for the original cape fitting. Carry that space around the top
## of the shoulders with half a millimeter to spare. Keep the front
## clasps and moving hem on their original paths. Refit the shared
## stations before building each cached pose's lining and trim.
static func _clear_worn_armor(points: PackedVector3Array, normals: PackedVector3Array) -> void:
	const BACK := .0095
	const RISE := .0095
	for i: int in points.size():
		var p := points[i]
		if p.y <= 1.083 or p.z >= -.011:
			continue
		var rear := _ramp(-p.z, .011, .082)
		var panel := _ramp(p.y, 1.083, 1.268)
		var shoulder := _ramp(p.y, 1.387, 1.503)
		points[i] = p + Vector3(0, RISE * shoulder.x, -BACK * panel.x) * rear.x
		# Apply the inverse transpose of the YZ deformation to the
		# normal so the inner layer keeps its full thickness on the bend.
		var yy := 1.0 + RISE * shoulder.y * rear.x
		var yz := -RISE * shoulder.x * rear.y
		var zy := -BACK * panel.y * rear.x
		var zz := 1.0 + BACK * panel.x * rear.y
		var n := normals[i]
		normals[i] = Vector3((yy * zz - yz * zy) * n.x,
			zz * n.y - zy * n.z, yy * n.z - yz * n.y).normalized()


## Value and first derivative of a smooth step in meters.
static func _ramp(value: float, low: float, high: float) -> Vector2:
	var t := clampf((value - low) / (high - low), 0.0, 1.0)
	return Vector2(t * t * (3.0 - 2.0 * t), 6.0 * t * (1.0 - t) / (high - low))


## Every outfit with the same cut uses the same triangles and joint order.
## Validate those buffers once, before sharing them across the whole wardrobe.
static func _valid_layout(cut: Array) -> bool:
	if cut.is_empty() or cut[0].size() != cut[1].size():
		return false
	for i: int in 3:
		if not cut[2 + i] is Array:
			return false
		var layer: Array = cut[2 + i]
		if layer.size() != 5 or not layer[0] is PackedInt32Array or not layer[1] is PackedVector2Array \
				or not layer[2] is PackedInt32Array or not layer[3] is PackedInt32Array \
				or not layer[4] is PackedFloat32Array:
			return false
		var count: int = layer[0].size()
		if count != layer[1].size() or layer[2].is_empty() or layer[2].size() % 3 != 0 \
				or layer[3].size() != count * 8 or layer[4].size() > count * 8:
			return false
		if not _valid_indices(layer[2], count) or not _valid_indices(layer[3], 17):
			return false
	return true


static func _valid_indices(values: PackedInt32Array, size: int) -> bool:
	for value: int in values:
		if value < 0 or value >= size:
			return false
	return true


static func _read(file: FileAccess, key: String, field_count := 5) -> Array:
	if not _records.get(key) is Vector3i:
		return []
	var block: Vector3i = _records[key]
	if block.x < 0 or block.y <= 0 or _start + block.x + block.y > file.get_length() \
			or block.z <= 0 or block.z > MAX_RECORD or block.y > MAX_RECORD:
		return []
	file.seek(_start + block.x)
	var data := file.get_buffer(block.y).decompress(block.z, FileAccess.COMPRESSION_ZSTD)
	if data.size() != block.z:
		return []
	var fields: Variant = bytes_to_var(data)
	if not fields is Array or fields.size() != field_count \
			or not fields[0] is PackedVector3Array or not fields[1] is PackedVector3Array:
		return []
	return fields


static func _shape(points: PackedVector3Array, directions: PackedVector3Array,
		ids: PackedInt32Array) -> Array:
	var count := ids.size()
	if count == 0:
		return []
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	vertices.resize(count)
	normals.resize(count)
	tangents.resize(count * 4)
	for i: int in count:
		# Negative entries are the inside of the panel. The seam along the
		# rolled edge shares the positive outer points exactly.
		var id := ids[i]
		var point := id if id >= 0 else -1 - id
		if point >= points.size():
			return []
		var normal := directions[point].normalized()
		if not normal.is_finite() or normal.is_zero_approx() or not points[point].is_finite():
			return []
		vertices[i] = points[point] if id >= 0 else points[point] - THICKNESS * normal
		if id < 0:
			normal = -normal
		normals[i] = normal
		var tangent := Vector3.RIGHT - normal * normal.x
		if tangent.length_squared() < 1.0e-8:
			tangent = normal.cross(Vector3.UP)
		tangent = tangent.normalized()
		tangents[i * 4] = tangent.x
		tangents[i * 4 + 1] = tangent.y
		tangents[i * 4 + 2] = tangent.z
		tangents[i * 4 + 3] = 1.0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	return arrays
