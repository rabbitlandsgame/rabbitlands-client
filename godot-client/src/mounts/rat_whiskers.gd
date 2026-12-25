extends RefCounted
## Fourteen curves rooted in the painted follicles of the riding rat.
## Each pair is the root and the reach in the head's bind pose. The
## muzzle is asymmetric, so mirrored roots would slide off the spots.
const FIBRES := [
	[Vector3(-0.14696, 1.31147, 1.7546), Vector3(-0.331, 0.096, 0.07)],
	[Vector3(-0.12804, 1.27593, 1.75464), Vector3(-0.282, -0.119, 0.129)],
	[Vector3(-0.19421, 1.31358, 1.6876), Vector3(-0.403, 0.109, -0.129)],
	[Vector3(-0.15824, 1.28295, 1.73225), Vector3(-0.433, -0.043, 0.015)],
	[Vector3(-0.15907, 1.26108, 1.71218), Vector3(-0.244, -0.124, -0.047)],
	[Vector3(-0.18556, 1.28101, 1.69268), Vector3(-0.367, -0.107, -0.07)],
	[Vector3(-0.20303, 1.29052, 1.65359), Vector3(-0.3, -0.011, -0.151)],
	[Vector3(0.0722, 1.31869, 1.76841), Vector3(0.335, 0.079, 0.105)],
	[Vector3(0.06944, 1.27585, 1.75645), Vector3(0.268, -0.108, 0.136)],
	[Vector3(0.11728, 1.31926, 1.71747), Vector3(0.384, 0.128, -0.108)],
	[Vector3(0.10264, 1.29667, 1.7358), Vector3(0.422, -0.048, 0.038)],
	[Vector3(0.12043, 1.25581, 1.68151), Vector3(0.249, -0.123, -0.052)],
	[Vector3(0.13132, 1.28677, 1.68393), Vector3(0.376, -0.102, -0.03)],
	[Vector3(0.14037, 1.26724, 1.64373), Vector3(0.319, 0.009, -0.13)],
]
const ARC := Vector3(0, .132, .174)
const STEPS := 10
const Materials := preload("res://src/mounts/mount_materials.gd")
static var _shared: WeakRef

static func attach(rig: Skeleton3D, actor_id: int) -> void:
	var head := rig.find_bone("head")
	if head < 0 or rig.has_node("Muzzle"):
		return
	var socket := BoneAttachment3D.new()
	socket.name = "Muzzle"
	rig.add_child(socket)
	socket.bone_idx = head
	var tuft := MeshInstance3D.new()
	tuft.name = "Whiskers"
	var mesh := _shared.get_ref() as ArrayMesh if _shared != null else null
	if mesh == null:
		mesh = _curves()
		_shared = weakref(mesh)
	tuft.mesh = mesh
	tuft.transform = rig.get_bone_global_rest(head).affine_inverse()
	tuft.extra_cull_margin = .10
	tuft.visibility_range_end = 14.0
	tuft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = Materials.WHISKERS
	material.set_shader_parameter("phase", float(actor_id % 17) * .37)
	tuft.material_override = material
	socket.add_child(tuft)

static func _curves() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var tangents := PackedVector3Array()
	var coordinates := PackedVector2Array()
	var indices := PackedInt32Array()
	for hair in FIBRES.size():
		var root: Vector3 = FIBRES[hair][0]
		var reach: Vector3 = FIBRES[hair][1]
		for j in STEPS + 1:
			# Start just under the painted surface and pin the root.
			var t := -.024 if j == 0 else float(j) / STEPS
			var point := root + reach * t + ARC * (t * (1.0 - t))
			var tangent := (reach + ARC * (1.0 - 2.0 * t)).normalized()
			var first := vertices.size()
			for side in [-1, 1]:
				vertices.append(point)
				tangents.append(tangent)
				coordinates.append(Vector2(t, side * (hair + 1)))
			if j > 0:
				indices.append_array([first - 2, first - 1, first, first, first - 1, first + 1])
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = tangents
	data[Mesh.ARRAY_TEX_UV] = coordinates
	data[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return mesh
