extends RefCounted
## The tongue and the upper teeth in the source skin share influences.
## Group each rigid part across its UV cuts, fit the lid and teeth to one
## hinge, and let only the continuous soft palate flex with the tongue.
const Fit := preload("res://src/actors/creature_skin_fit.gd")
const COUNT := 4349
const HINGE := Vector3(.0, .258, .036) # relative to the lower chest
static var _source_id := 0
static var _result: WeakRef

static func apply(model: Node3D, rig: Skeleton3D) -> bool:
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if mesh == null or part.skin == null or mesh.get_surface_count() != 1 \
				or mesh.get_blend_shape_count() != 0 or mesh.surface_get_array_len(0) != COUNT:
			continue
		if _source_id == mesh.get_instance_id() and _result != null:
			var shared := _result.get_ref() as ArrayMesh
			if shared != null:
				part.mesh = shared
				return true
		var slots := Fit.slots(part.skin, rig)
		for joint: String in ["body", "lid", "tongue_01", "tongue_02"]:
			if not slots.has(joint):
				return false
		var data: Array = mesh.get("_surfaces").duplicate(true)
		var arrays := mesh.surface_get_arrays(0)
		if not _bind(data[0], arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX], slots):
			return false
		var fitted := Fit.fitted(mesh, data)
		_source_id = mesh.get_instance_id()
		_result = weakref(fitted)
		part.mesh = fitted
		return true
	return false

static func _bind(surface: Dictionary, points: PackedVector3Array, triangles: PackedInt32Array,
		slots: Dictionary) -> bool:
	var skin: PackedByteArray = surface.get("skin_data", PackedByteArray())
	var boxes: Array = surface.get("bone_aabbs", [])
	if skin.size() != COUNT * 16 or triangles.size() != 4252 * 3 or boxes.size() < slots.size():
		return false
	var groups := Fit.components(points, triangles)
	var bounds := {}
	for i in COUNT:
		var group := groups[i]
		var box: AABB = bounds.get(group, AABB(points[i], Vector3.ZERO))
		bounds[group] = box.expand(points[i])
	if bounds.size() != 61:
		return false
	var legs := {}
	for quadrant: String in ["a_l", "a_r", "b_l", "b_r"]:
		var joints := [slots.body]
		for segment: String in ["01", "02", "03"]:
			var joint := "leg_%s_%s" % [quadrant, segment]
			if not slots.has(joint):
				return false
			joints.append(slots[joint])
		legs[quadrant] = joints
	for i in COUNT:
		var box: AABB = bounds[groups[i]]
		var p := points[i]
		var joints: Array
		var weights: Array
		if box.position.y < .01:
			# Keep each set of toes on its own foot. Release the shank
			# progressively into the shoulder as the chest pitches.
			var center := box.get_center()
			var leg := ("a_" if center.z > .0 else "b_") + ("l" if center.x > .0 else "r")
			joints = legs[leg]
			var body := roundi(65535.0 * smoothstep(.08, .425, p.y))
			var upper := roundi((65535 - body) * smoothstep(.15, .51, p.y))
			var free := 65535 - body - upper
			var lower := roundi(free * smoothstep(.025, .41, p.y))
			weights = [body, upper, lower, free - lower]
		else:
			var base: int = slots.lid if box.position.y >= .54 else slots.body
			var total := 0
			var distal := 0
			if box.end.z > .47:
				total = roundi(65535.0 * smoothstep(-.032, .402, p.z))
				distal = roundi(total * smoothstep(.272, .454, p.z))
			joints = [base, slots.tongue_01, slots.tongue_02, 0]
			weights = [65535 - total, total - distal, distal, 0]
		for j in 4:
			var bind: int = joints[j]
			skin.encode_u16(16 * i + 2 * j, bind)
			skin.encode_u16(16 * i + 8 + 2 * j, weights[j])
			if weights[j] > 0:
				boxes[bind] = (boxes[bind] as AABB).expand(p)
	surface.skin_data = skin
	surface.bone_aabbs = boxes
	return true
