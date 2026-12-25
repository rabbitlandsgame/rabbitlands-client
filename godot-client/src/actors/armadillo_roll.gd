extends RefCounted
## The armadillo braces, springs over its snout, rolls onto the two armoured
## bands and rebounds. All movement is in the private strike clip. The shell
## can stop on a held frame and blends through the same mixer as its legs.

const Fit := preload("res://src/actors/creature_skin_fit.gd")
static var _source_id := 0
static var _fitted_id := 0

# These five pieces share a rigid hips transform in every original clip.
# Assign only the existing hip weight of the bands and shoulders to the
# otherwise unused spine controls. Calf, ear and tail weights are unchanged.
static func prepare(model: Node3D, rig: Skeleton3D) -> bool:
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if not mesh or part.skin == null or mesh.get_surface_count() != 1 \
				or mesh.surface_get_array_len(0) != 3585 or mesh.get_blend_shape_count() > 0:
			continue
		if _source_id == mesh.get_instance_id() and is_instance_id_valid(_fitted_id):
			part.mesh = instance_from_id(_fitted_id) as ArrayMesh
			return true
		var slots := Fit.slots(part.skin, rig)
		if not slots.has_all(["hips", "spine_01", "spine_02"]):
			return false
		var copy := _plates(mesh, slots.hips, slots.spine_01, slots.spine_02)
		if copy == null:
			return false
		_source_id = mesh.get_instance_id()
		_fitted_id = copy.get_instance_id()
		part.mesh = copy
		return true
	return false

static func _plates(mesh: ArrayMesh, rear: int, centre: int, front: int) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ids := Fit.components(points, arrays[Mesh.ARRAY_INDEX])
	var sizes := {}
	for id in ids:
		sizes[id] = sizes.get(id, 0) + 1
	var pieces := sizes.values()
	pieces.sort()
	if pieces != [265, 351, 460, 1093, 1416]:
		return null
	var data: Array = mesh.get("_surfaces").duplicate(true)
	var skin: PackedByteArray = data[0].skin_data
	var boxes: Array = data[0].bone_aabbs
	if skin.size() != points.size() * 32 or boxes.size() <= maxi(centre, front):
		return null
	for i in points.size():
		var count: int = sizes[ids[i]]
		if count == 1093 or count == 351:
			continue
		var slot := centre if count == 460 else front
		for channel in 8:
			var at := i * 32 + channel * 2
			if skin.decode_u16(at) == rear and skin.decode_u16(at + 16) != 0:
				skin.encode_u16(at, slot)
				var box: AABB = boxes[slot]
				boxes[slot] = AABB(points[i], Vector3.ZERO) if box.size.x < 0 else box.expand(points[i])
	data[0].skin_data = skin
	data[0].bone_aabbs = boxes
	return Fit.fitted(mesh, data)

# 30 Hz, in native units. The first hinge sits under the rump shield,
# the second behind the shoulders. Reference the neutral mesh for both.
const REAR := Vector3(0, .300, -.1214)
const FRONT := Vector3(0, .3012, .0529)
const CENTRE := Vector3(0, .12, .007143)
const FOLD := {
	"leg_a_l_01": -14, "leg_a_l_02": -33, "leg_a_l_03": 23,
	"leg_a_r_01": -14, "leg_a_r_02": -33, "leg_a_r_03": 23,
	"leg_b_l_01": 14, "leg_b_l_02": -13, "leg_b_l_03": 12,
	"leg_b_r_01": 14, "leg_b_r_02": -13, "leg_b_r_03": 12,
	"neck_02": 31, "tail_03": -5, "tail_04": -70, "tail_05": -42, "tail_06": -27,
}
# Angles for a crouch of 18 mm, rocking back 5 mm. The rotations in
# each chain sum to zero to keep its toes flat.
const BRACE := {
	"leg_a_l_01": 8.33, "leg_a_l_02": -23.02, "leg_a_l_03": 14.69,
	"leg_a_r_01": 7.73, "leg_a_r_02": -22.72, "leg_a_r_03": 14.99,
	"leg_b_l_01": -11.79, "leg_b_l_02": 21.34, "leg_b_l_03": -9.55,
	"leg_b_r_01": -11.15, "leg_b_r_02": 22.61, "leg_b_r_03": -11.46,
	"neck_02": 9, "tail_04": 11,
}
# Pitch in degrees, centre height and travel in millimetres at scale .7.
# At each grounded key the arc length uses the mean of the two radii.
const ROLL := [
	Vector3(148, 144.7, 520), Vector3(164, 153.0, 561), Vector3(180, 162.1, 604),
	Vector3(196, 176.2, 651), Vector3(210, 184.6, 695), Vector3(221, 186.7, 730),
	Vector3(225, 185.8, 743),
]

static func _path(step: int, back: bool) -> Vector3:
	if step >= 18:
		return ROLL[step - 18]
	var t := clampf((step - 5) / 13.0, 0, 1)
	var height := lerpf(84, ROLL[0].y, t) + (667.0 if back else 780.0) * t * (1.0 - t)
	return Vector3(ROLL[0].x * t, height, ROLL[0].z * t)

static func _hinge(pivot: Vector3, degrees: float) -> Transform3D:
	var spin := Basis(Vector3.RIGHT, deg_to_rad(degrees))
	return Transform3D(spin, pivot - spin * pivot)

static func build(player: AnimationPlayer, resolver: AnimationResolver, library: AnimationLibrary,
		rig: Skeleton3D) -> void:
	var attack := resolver.clip_for_action(&"attack_primary")
	if not player.has_animation(attack) or library.has_animation(&"attack_primary"):
		return
	var source := player.get_animation(attack)
	var clip := source.duplicate() as Animation
	var angles := {}
	var frame := -1
	for i in source.get_track_count():
		var path := source.track_get_path(i)
		if path.get_subname_count() != 1:
			continue
		if source.track_get_type(i) == Animation.TYPE_ROTATION_3D:
			angles[String(path.get_subname(0))] = i
		elif source.track_get_type(i) == Animation.TYPE_POSITION_3D and path.get_subname(0) == &"RL_Motion_Frame":
			frame = i
	if frame < 0 or source.track_get_key_count(frame) != 49 or not angles.has("RL_Motion_Frame") \
			or not angles.has_all(FOLD.keys()):
		return
	var base := source.track_get_path(frame).get_concatenated_names()
	var names := ["hips", "spine_01", "spine_02"]
	var tracks := []
	var rest: Array[Transform3D] = []
	for name: String in names:
		var bone := rig.find_bone(name)
		if bone < 0:
			return
		var path := NodePath(base + ":" + name)
		rest.append(rig.get_bone_global_rest(bone))
		for type in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D]:
			var slot := clip.add_track(type)
			clip.track_set_path(slot, path)
			tracks.append(slot)
	# Resolve pitch in the parent frame at the planted first key. Even
	# left and right knees in this rig have different local bend axes.
	var axes := {}
	var bases: Array[Quaternion] = []
	for bone in rig.get_bone_count():
		var parent := rig.get_bone_parent(bone)
		var basis := Quaternion.IDENTITY if parent < 0 else bases[parent]
		var name := String(rig.get_bone_name(bone))
		var local := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
		if angles.has(name):
			local = source.track_get_key_value(angles[name], 0)
			axes[name] = (basis.inverse() * Vector3.RIGHT).normalized()
		bases.append((basis * local).normalized())
	var home: Vector3 = source.track_get_key_value(frame, 0)
	var root := rig.get_bone_parent(rig.find_bone("hips"))
	var from_root := rig.get_bone_global_rest(root).affine_inverse()
	for i in 49:
		var time := source.track_get_key_time(frame, i)
		var step := mini(i, 48 - i)
		var bend := smoothstep(5, 15, step)
		var back := i > 24
		var path := _path(step, back)
		var brace := smoothstep(0, 3, step) * (1.0 - smoothstep(3, 5, step))
		if back:
			brace *= .72
		var spin := Quaternion(Vector3.RIGHT, deg_to_rad(path.x))
		var shift := Vector3(0, path.y - 84.0 - 18.0 * brace, path.z - 5.0 * brace) / 700.0
		clip.track_set_key_value(frame, i, CENTRE + shift + spin * (home - CENTRE))
		clip.track_set_key_value(angles.RL_Motion_Frame, i, spin)
		var rear: Transform3D = _hinge(REAR, -32 * bend) * rest[0]
		var front: Transform3D = _hinge(FRONT, 33 * bend) * rest[2]
		var local := [from_root * rear,
			rear.affine_inverse() * rest[1], rest[1].affine_inverse() * front]
		for j in 3:
			clip.position_track_insert_key(tracks[2 * j], time, local[j].origin)
			var spin_local: Quaternion = local[j].basis.get_rotation_quaternion()
			clip.rotation_track_insert_key(tracks[2 * j + 1], time, spin_local)
		for name: String in angles:
			if name == "RL_Motion_Frame":
				continue
			var track: int = angles[name]
			var pose: Quaternion = source.track_get_key_value(track, 0)
			var weight := bend
			if name.begins_with("tail_"):
				weight = smoothstep(6, 14, step) if back else smoothstep(7, 16, step)
			var add := float(FOLD.get(name, 0)) * weight
			add += float(BRACE.get(name, 0)) * brace
			var turn := Quaternion(axes[name], deg_to_rad(add))
			clip.track_set_key_value(track, i, (turn * pose).normalized())
	library.add_animation(&"attack_primary", clip)
