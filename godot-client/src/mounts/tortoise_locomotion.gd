extends RefCounted
## In-place four-beat mounted gait on the existing tortoise's physical chains.
## The imported mesh, native animations, rest and skin remain untouched.
var rig: Skeleton3D
var neutral: Array[Transform3D] = []
var legs: Array[Dictionary] = []
var root := -1
var root_rest := Transform3D.IDENTITY
var center := Vector3.ZERO
var tuning: Dictionary
var last_targets := {}
var max_reach_error := 0.0
var rebound_paw_vertices := 0

func configure(skeleton: Skeleton3D, settings: Dictionary) -> Array[String]:
	rig = skeleton
	tuning = settings
	root = rig.find_bone(str(settings.rootBone))
	if root < 0: return ["Tortoise body root missing"]
	root_rest = rig.get_bone_global_rest(root)
	var point: Array = settings.bodyCenter
	center = Vector3(point[0], point[1], point[2])
	for bone: int in rig.get_bone_count(): neutral.append(rig.get_bone_rest(bone))
	for spec: Dictionary in settings.legs:
		var chain := PackedInt32Array()
		for name: String in spec.chain:
			var bone := rig.find_bone(name)
			if bone < 0: return ["Tortoise leg joint missing: " + name]
			chain.append(bone)
		legs.append({"name":spec.name,"chain":chain,"phase":spec.phase,"side":spec.side,
			"foot":rig.get_bone_global_rest(chain[2]).origin + Vector3(0,0,float(spec.trackOffsetZ)),
			"basis":rig.get_bone_global_rest(chain[2]).basis.orthonormalized()})
	return []

func fit_paws(mesh: MeshInstance3D) -> void:
	# Retain the loose GLB's positions, normals, LODs and shared resources.
	# Only the mounted instance gets different skin weights on its paws.
	if mesh.skin == null or mesh.mesh is not ArrayMesh:
		return
	var source := mesh.mesh as ArrayMesh
	var heights: Array = tuning.pawBlendHeight
	var bind_bones := PackedInt32Array()
	for bind: int in mesh.skin.get_bind_count():
		var bone := rig.find_bone(mesh.skin.get_bind_name(bind))
		bind_bones.append(bone if bone >= 0 else mesh.skin.get_bind_bone(bind))
	# Map each leg chain to its paw once. Accessory influences higher
	# on the leg are preserved by the original blend.
	var owner := PackedInt32Array()
	owner.resize(bind_bones.size())
	owner.fill(-1)
	for leg: Dictionary in legs:
		var chain: PackedInt32Array = leg.chain
		var paw := bind_bones.find(chain[2])
		if paw < 0:
			continue
		for slot in bind_bones.size():
			var bone := bind_bones[slot]
			while bone >= 0 and bone != chain[0]:
				bone = rig.get_bone_parent(bone)
			if bone == chain[0]:
				owner[slot] = paw

	var surfaces: Array = source.get("_surfaces")
	var touched := false
	var sole_height := {}
	for surface: int in source.get_surface_count():
		var packed: Dictionary = surfaces[surface].duplicate()
		if not packed.has("skin_data"):
			continue
		var arrays := source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		@warning_ignore("integer_division")
		var count := joints.size() / points.size()
		var skin: PackedByteArray = packed.skin_data
		assert(skin.size() == joints.size() * 4)
		for vertex in points.size():
			var height := points[vertex].y
			if height >= float(heights[1]):
				continue
			var first := vertex * count
			var strongest := -1
			for at in range(first, first + count):
				if owner[joints[at]] >= 0 and (strongest < 0 or weights[at] > weights[strongest]):
					strongest = at
			if strongest < 0:
				continue
			var paw := owner[joints[strongest]]
			var leg_weight := 0.0
			for at in range(first, first + count):
				if owner[joints[at]] == paw:
					leg_weight += weights[at]
			if leg_weight <= .10:
				continue
			# Some rear claws have a secondary torso influence. The sole
			# moves rigidly with the paw, fading back to the normal leg
			# blend by the ankle, so a roll cannot sweep a planted claw.
			if height <= float(heights[0]):
				sole_height[paw] = minf(sole_height.get(paw, INF), height)
			# A wide, gradual transition keeps the outer ankle from
			# stretching abruptly between the shin and the moving foot.
			var blend := clampf(inverse_lerp(float(heights[1]), float(heights[0]), height), 0.0, 1.0)
			# Across the inner ankle the torso can have the largest single
			# weight, while the shin and foot together own most of the
			# vertex. Use that combined influence for a continuous join.
			var influence := blend * smoothstep(.10, .70, leg_weight)
			var target := -1
			var least := strongest
			for at in range(first, first + count):
				if joints[at] == paw:
					target = at
					break
				if weights[at] < weights[least]:
					least = at
			if target < 0:
				target = least
			var offset := first * 4
			var remainder := 65535
			for slot in count:
				var index := first + slot
				if index == target:
					continue
				var fraction := blend if owner[joints[index]] == paw else influence
				var weight := mini(remainder, roundi(weights[index] * (1.0 - fraction) * 65535.0))
				skin.encode_u16(offset + (count + slot) * 2, weight)
				remainder -= weight
			skin.encode_u16(offset + (target - first) * 2, paw)
			skin.encode_u16(offset + (count + target - first) * 2, remainder)
			rebound_paw_vertices += 1
			touched = true
		packed.skin_data = skin
		surfaces[surface] = packed
	if touched:
		var fitted := preload("res://src/actors/mesh_rest_coordinates.gd").copy_layout(source)
		fitted.set("_surfaces", surfaces)
		mesh.mesh = fitted
	# The four claws have slightly different rest heights. Use the actual
	# lowest weighted vertex of each sole as the contact point.
	for leg: Dictionary in legs:
		var paw := bind_bones.find(leg.chain[2])
		if sole_height.has(paw):
			leg.foot.y -= float(sole_height[paw])

func apply(gait: String, seconds: float, duration: float) -> void:
	var spec: Dictionary = tuning.gaits[gait]
	var phase := fposmod(seconds / duration, 1.0)
	for bone: int in neutral.size():
		rig.set_bone_pose_position(bone, neutral[bone].origin)
		rig.set_bone_pose_rotation(bone, neutral[bone].basis.get_rotation_quaternion())
		rig.set_bone_pose_scale(bone, neutral[bone].basis.get_scale())
	var roll := deg_to_rad(float(spec.roll)) * sin(TAU * phase)
	var rotation := Basis(Vector3.BACK, roll)
	var lift := -.105 + float(spec.bob) * (1.0 - cos(TAU * phase * 2.0))
	var frame := Transform3D(rotation, center - rotation * center + Vector3.UP * lift)
	var root_pose := frame * root_rest
	var parent := rig.get_bone_parent(root)
	var parent_rest := rig.get_bone_global_rest(parent) if parent >= 0 else Transform3D.IDENTITY
	var local := parent_rest.affine_inverse() * root_pose
	rig.set_bone_pose_position(root, local.origin)
	rig.set_bone_pose_rotation(root, local.basis.get_rotation_quaternion())
	rig.force_update_all_bone_transforms()
	last_targets.clear()
	for leg: Dictionary in legs:
		var step := fposmod(phase - float(leg.phase), 1.0)
		var stance := float(spec.stance)
		var stride := float(spec.stride)
		var offset := stride * (.5 - step / stance)
		var height := 0.0
		if step > stance:
			var swing := (step - stance) / (1.0 - stance)
			# C1 join to the straight support segment, with zero vertical
			# velocity at lift-off and touchdown.
			var slope := -(1.0 - stance) / stance
			var progress := (-2.0 * swing ** 3 + 3.0 * swing ** 2) + slope * (2.0 * swing ** 3 - 3.0 * swing ** 2 + swing)
			offset = stride * (-.5 + progress)
			height = float(spec.lift) * sin(PI * swing) ** 2
		var target: Vector3 = leg.foot + Vector3(0, height, offset)
		var chain: PackedInt32Array = leg.chain
		var a := rig.get_bone_global_pose(chain[0]).origin
		var b := rig.get_bone_global_pose(chain[1]).origin
		var c := rig.get_bone_global_pose(chain[2]).origin
		var first := a.distance_to(b)
		var second := b.distance_to(c)
		var direction := (target - a).normalized()
		var reach := clampf(a.distance_to(target), absf(first - second) + .00001, first + second - .00001)
		max_reach_error = maxf(max_reach_error, absf(reach - a.distance_to(target)))
		var along := (first * first + reach * reach - second * second) / (2.0 * reach)
		var pole := Vector3(float(leg.side), 0, 0)
		var bend := (pole - direction * pole.dot(direction)).normalized()
		var knee := a + direction * along + bend * sqrt(maxf(0.0, first * first - along * along))
		_aim(chain[0], chain[1], knee)
		_aim(chain[1], chain[2], a + direction * reach)
		_set_basis(chain[2], leg.basis)
		rig.force_update_all_bone_transforms()
		last_targets[leg.name] = {"position":target,"support":step <= stance,"phase":step}

func _set_basis(bone: int, basis: Basis) -> void:
	var parent := rig.get_bone_parent(bone)
	var parent_basis := rig.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	rig.set_bone_pose_rotation(bone, (parent_basis.inverse() * basis).get_rotation_quaternion().normalized())

func _aim(bone: int, child: int, target: Vector3) -> void:
	var pose := rig.get_bone_global_pose(bone)
	var before := rig.get_bone_global_pose(child).origin - pose.origin
	_set_basis(bone, Basis(Quaternion(before.normalized(), (target - pose.origin).normalized())) * pose.basis.orthonormalized())
	rig.force_update_all_bone_transforms()
