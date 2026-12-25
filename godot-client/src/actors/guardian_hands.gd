extends RefCounted
## The guardian's inner wrist joints bind the outer claws. The two hands
## nearly touch in bind pose but separate by half a metre during a rake.
## Transfer those influences to the correct wrist and fade out the old
## cross-wrist corrective over the distal forearm. Reuse the fitted mesh
## between guardians, never modifying the scene or its shared source mesh.

const Fit := preload("res://src/actors/creature_skin_fit.gd")
static var _original := 0
static var _result: WeakRef
const POINTS := 3962
const SHAPES := 42
const STRIDE := 16 # four 16-bit indices followed by four 16-bit weights

static func apply(model: Node3D, rig: Skeleton3D) -> void:
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if mesh == null or part.skin == null or mesh.get_surface_count() != 1 \
				or mesh.get_blend_shape_count() != SHAPES or mesh.surface_get_array_len(0) != POINTS \
				or mesh.blend_shape_mode != Mesh.BLEND_SHAPE_MODE_NORMALIZED:
			continue
		if _original == mesh.get_instance_id() and _result != null:
			var shared := _result.get_ref() as ArrayMesh
			if shared != null:
				part.mesh = shared
				return
		var slots := Fit.slots(part.skin, rig)
		var data: Array = mesh.get("_surfaces").duplicate(true)
		for side in ["l", "r"]:
			var elbow := int(slots.get("arm_1_%s_02" % side, -1))
			var wrist := int(slots.get("arm_1_%s_03" % side, -1))
			var other := int(slots.get("arm_2_%s_03" % side, -1))
			if mini(elbow, mini(wrist, other)) < 0 or not _fit(data[0], elbow, wrist, other):
				return
		var fitted := Fit.fitted(mesh, data)
		_result = weakref(fitted)
		_original = mesh.get_instance_id()
		part.mesh = fitted
		return

static func _fit(surface: Dictionary, elbow: int, wrist: int, other: int) -> bool:
	var skin: PackedByteArray = surface.get("skin_data", PackedByteArray())
	var base: PackedByteArray = surface.get("vertex_data", PackedByteArray())
	var shapes: PackedByteArray = surface.get("blend_shapes", PackedByteArray())
	var boxes: Array = surface.get("bone_aabbs", [])
	# The supported surface has a float3 position block and 8 bytes of
	# packed normals/tangents per vertex, also in each normalized shape.
	if skin.size() != POINTS * STRIDE or base.size() != POINTS * 20 \
			or shapes.size() != SHAPES * base.size() or boxes.size() <= maxi(elbow, wrist):
		return false
	var transferred := 0
	for i in POINTS:
		var offset := i * STRIDE
		var best := -1
		var total := 0
		for j in 4:
			var at := offset + 2 * j
			var joint := skin.decode_u16(at)
			var value := skin.decode_u16(at + 8)
			if joint == other and value > 0:
				skin.encode_u16(at, wrist)
				joint = wrist
				transferred += 1
			if joint == wrist or joint == elbow:
				total += value
				if best < 0 or value > skin.decode_u16(best + 8):
					best = at
		if total < 66:
			continue
		var p := i * 12
		var height := base.decode_float(p + 4)
		if height >= .52:
			continue
		var reach := pow(clampf((.52 - height) / .25, 0.0, 1.0), .77)
		var fade := smoothstep(0.0, 1.0, reach)
		var moved := 0
		for j in 4:
			var at := offset + j * 2
			var joint := skin.decode_u16(at)
			if joint == elbow or joint == wrist:
				continue
			var value := skin.decode_u16(at + 8)
			var shift := roundi(value * .64 * fade)
			skin.encode_u16(at + 8, value - shift)
			moved += shift
		skin.encode_u16(best + 8, skin.decode_u16(best + 8) + moved)
		var point := Vector3(base.decode_float(p), height, base.decode_float(p + 8))
		boxes[wrist] = (boxes[wrist] as AABB).expand(point)
		boxes[elbow] = (boxes[elbow] as AABB).expand(point)
		for shape in SHAPES:
			var at := shape * base.size() + p
			for axis in 3:
				shapes.encode_float(at, lerpf(shapes.decode_float(at), point[axis], fade))
				at += 4
	if transferred == 0:
		return false
	surface.skin_data = skin
	surface.bone_aabbs = boxes
	surface.blend_shapes = shapes
	return true
