extends RefCounted
## Fit the mane and folded wings to the bones that actually control them.
## Both wild and mounted poses use the same surface. The shared GLB and
## cached ArrayMesh remain immutable, including their CPU-side skin data.
const Fit := preload("res://src/actors/creature_skin_fit.gd")
const NECK := ["spine_2", "spine_5", "spine_6", "head"]
const WINGS := ["spine_02", "wing_1_l_01", "wing_1_l_02", "wing_1_r_01", "wing_1_r_02"]
static var _fits := {}

static func apply(model: Node3D, rig: Skeleton3D, id := "golden_plains_horse") -> void:
	var wings := id == "imp"
	var joints := WINGS if wings else NECK
	var count := 3944 if wings else 3889
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if mesh == null or part.skin == null or mesh.get_surface_count() != 1 \
				or mesh.get_blend_shape_count() != 0 or mesh.surface_get_array_len(0) != count:
			continue
		var fit: Dictionary = _fits.get(id, {})
		if fit.get("source", 0) == mesh.get_instance_id() and is_instance_id_valid(fit.mesh):
			part.mesh = instance_from_id(fit.mesh) as ArrayMesh
			continue
		var slots := PackedInt32Array()
		var names := Fit.slots(part.skin, rig)
		for joint: String in joints:
			if names.has(joint):
				slots.append(names[joint])
		if slots.size() != joints.size():
			continue
		var copy := _fit(mesh, slots, wings)
		_fits[id] = {"source": mesh.get_instance_id(), "mesh": copy.get_instance_id()}
		part.mesh = copy

static func _fit(mesh: ArrayMesh, slots: PackedInt32Array, wings: bool) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var packed: Array = mesh.get("_surfaces").duplicate(true)
	var bytes: PackedByteArray = packed[0].skin_data
	var boxes: Array = packed[0].bone_aabbs
	if bytes.size() != points.size() * 16:
		return mesh
	for slot in slots:
		if slot >= boxes.size():
			return mesh
	if wings:
		_wings(points, slots, bytes, boxes)
	else:
		_mane(points, slots, bytes, boxes)
	packed[0].skin_data = bytes
	packed[0].bone_aabbs = boxes
	return Fit.fitted(mesh, packed)

# The imp's wing fingers and membranes shared elbow and tail weights.
# Hold both at the spine and spread the bend over the two wing joints.
# In bind space this strip excludes the arms, ears and tail.
static func _wings(points: PackedVector3Array, wing: PackedInt32Array,
		bytes: PackedByteArray, boxes: Array) -> void:
	for i in points.size():
		var p := points[i]
		if p.y <= .355 or p.z >= .235:
			continue
		var base := 1 if p.x > 0.0 else 3
		var out := smoothstep(.0, .131, .235 - p.z)
		var tip := smoothstep(.0, .142, .142 - p.z)
		var weights := {wing[0]: 1.0 - out, wing[base]: out * (1.0 - tip), wing[base + 1]: out * tip}
		_blend(bytes, i * 16, weights, .0)
		for bind: int in weights:
			boxes[bind] = (boxes[bind] as AABB).expand(p)

# Some of the crest, including the lock between the ears, was rigidly
# attached to spine_2. Spread the turn down the actual neck instead.
static func _mane(points: PackedVector3Array, neck: PackedInt32Array,
		bytes: PackedByteArray, boxes: Array) -> void:
	for index in points.size():
		var p := points[index]
		# Blend away from the shoulder and throat, then from the withers
		# to the poll along the crest. Coordinates are in the bind mesh.
		var amount := smoothstep(.88, 1.36, p.y + .15 * (p.z - .48)) \
			* clampf((p.z - .24) / .13, 0.0, 1.0) * clampf((p.y - .88) / .08, 0.0, 1.0)
		if amount <= .0001:
			continue
		var s := p.z - .09 * maxf(0.0, p.y - 1.17)
		var slot := 0 if s < .65 else (1 if s < .94 else 2)
		var stations := Vector4(.24, .65, .94, 1.1)
		var mix := clampf(inverse_lerp(stations[slot], stations[slot + 1], s), 0.0, 1.0)
		var weights := {neck[slot]: amount * (1.0 - mix), neck[slot + 1]: amount * mix}
		_blend(bytes, index * 16, weights, 1.0 - amount)
		# Existing boxes remain conservative for the displaced weights.
		for bind: int in [neck[slot], neck[slot + 1]]:
			boxes[bind] = (boxes[bind] as AABB).expand(p)

# Keep four influences. Quantize cumulative sums so the final weight
# absorbs rounding and even a blended boundary sums to exactly 65535.
static func _blend(bytes: PackedByteArray, at: int, weights: Dictionary, retain: float) -> void:
	if retain > 0.0:
		for i in 4:
			var before := bytes.decode_u16(at + 8 + i * 2)
			if before == 0:
				continue
			var slot := bytes.decode_u16(at + i * 2)
			weights[slot] = weights.get(slot, 0.0) + before * retain / 65535.0
	var slots := weights.keys()
	slots.sort_custom(func(a: int, b: int) -> bool: return weights[a] > weights[b])
	var total := 0.0
	for i in mini(4, slots.size()):
		total += float(weights[slots[i]])
	var sum := 0.0
	var written := 0
	for i in 4:
		var slot: int = slots[i] if i < slots.size() else 0
		if i < slots.size():
			sum += float(weights[slot])
		var end := roundi(65535.0 * sum / total)
		bytes.encode_u16(at + i * 2, slot)
		bytes.encode_u16(at + 8 + i * 2, end - written)
		written = end
