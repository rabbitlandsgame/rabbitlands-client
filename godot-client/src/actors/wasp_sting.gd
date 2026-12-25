extends RefCounted
## Lift off, bring the abdomen under the thorax, then fly back to the
## original six contacts. The four repaired wing panels have independent
## roots, so they follow the same flight path as the insect's skeleton.
const Fit := preload("res://src/actors/creature_skin_fit.gd")
const PIVOT := &"RL_Wasp_Body"
const TAIL := &"RL_Wasp_Abdomen"
const WINGS := [
	&"RL_PanelRepair_fore_minus", &"RL_PanelRepair_fore_plus",
	&"RL_PanelRepair_hind_minus", &"RL_PanelRepair_hind_plus",
]
static var _source_id := 0
static var _fitted_id := 0

# Each rigid segment stays with its joint. The old skin also followed
# leg controls from the unused skeleton. That stretched the middle
# shins and pulled the head toward the feet. Identify each island by
# a point in rest millimetres and the number of vertices, across seams.
const PIECES := {
	Vector3i(-8, 36, -493): [178, "Abdomen"],
	Vector3i(-19, 288, -2): [51, "Waist"],
	Vector3i(-316, 225, 509): [117, "Head_Attachment"],
	Vector3i(-67, 273, 356): [103, "Head_Attachment"],
	Vector3i(-34, 253, 386): [269, "Head_Attachment"],
	Vector3i(271, 335, 497): [113, "Head_Attachment"],
	Vector3i(19, 272, 356): [100, "Head_Attachment"],
	Vector3i(-114, 180, 211): [68, "fore_minus_0"],
	Vector3i(-113, 206, 123): [68, "mid_minus_0"],
	Vector3i(-58, 194, 43): [59, "hind_minus_0"],
	Vector3i(79, 179, 211): [73, "fore_plus_0"],
	Vector3i(77, 205, 123): [61, "mid_plus_0"],
	Vector3i(27, 193, 40): [64, "hind_plus_0"],
	Vector3i(-165, 34, 290): [101, "fore_minus_1"],
	Vector3i(-167, 31, 99): [72, "mid_minus_1"],
	Vector3i(-254, 35, -66): [98, "hind_minus_1"],
	Vector3i(132, 36, 289): [106, "fore_plus_1"],
	Vector3i(137, 30, 101): [78, "mid_plus_1"],
	Vector3i(176, 33, -69): [93, "hind_plus_1"],
}

static func prepare(model: Node3D, rig: Skeleton3D) -> bool:
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if not mesh or part.skin == null or mesh.get_surface_count() != 1 \
				or mesh.surface_get_array_len(0) != 3863 or mesh.get_blend_shape_count() != 0:
			continue
		if _source_id == mesh.get_instance_id() and is_instance_id_valid(_fitted_id):
			part.mesh = instance_from_id(_fitted_id) as ArrayMesh
			return true
		var slots := Fit.slots(part.skin, rig)
		var arrays := mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var ids := Fit.components(points, arrays[Mesh.ARRAY_INDEX])
		var sockets := {}
		for i in points.size():
			var marker := Vector3i((points[i] * 1000.0).round())
			if not PIECES.has(marker):
				continue
			var row: Array = PIECES[marker]
			var name := "RL_Wasp_" + str(row[1])
			if not slots.has(name) or row[0] != ids.count(ids[i]):
				return false
			var slot: int = slots[name]
			var toe := -1
			if name.ends_with("_1"):
				toe = slots.get(name.trim_suffix("_1") + "_2", -1)
				if toe < 0:
					return false
			sockets[ids[i]] = Vector2i(slot, toe)
		if sockets.size() != PIECES.size():
			return false
		var data: Array = mesh.get("_surfaces").duplicate(true)
		var skin: PackedByteArray = data[0].skin_data
		var boxes: Array = data[0].bone_aabbs
		if skin.size() != points.size() * 16:
			return false
		for i in points.size():
			if not sockets.has(ids[i]):
				continue
			var pair: Vector2i = sockets[ids[i]]
			if maxi(pair.x, pair.y) >= boxes.size():
				return false
			var at := i * 16
			var ankle := 0
			if pair.y >= 0 and points[i].y < .078:
				ankle = roundi(.62 * 65535 * clampf((.078 - points[i].y) / .048, .0, 1.0))
				skin.encode_u16(at + 2, pair.y)
				boxes[pair.y] = (boxes[pair.y] as AABB).expand(points[i])
			skin.encode_u16(at, pair.x)
			skin.encode_u16(at + 8, 65535 - ankle)
			skin.encode_u16(at + 10, ankle)
			skin.encode_u32(at + 12, 0)
			boxes[pair.x] = (boxes[pair.x] as AABB).expand(points[i])
		data[0].skin_data = skin
		data[0].bone_aabbs = boxes
		var copy := Fit.fitted(mesh, data)
		_source_id = mesh.get_instance_id()
		_fitted_id = copy.get_instance_id()
		part.mesh = copy
		return true
	return false

# Continue supporting the insect while the stinger swings back under
# the body. Apply one arc to the flight root and all four wing roots.
static func interrupt(t: float) -> Vector2:
	var curl: float = _path(t).curl
	var opening := sqrt(curl)
	return Vector2(.17 * opening, .20 * opening)

static func build(player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary, rig: Skeleton3D) -> void:
	var strike := resolver.clip_for_action(&"attack_primary")
	if not player.has_animation(strike) or library.has_animation(&"attack_primary"):
		return
	var source := player.get_animation(strike)
	var turns := {}
	var positions := {}
	var path := ""
	for track in source.get_track_count():
		var node := source.track_get_path(track)
		if node.get_subname_count() != 1:
			continue
		path = node.get_concatenated_names()
		if source.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			turns[node.get_subname(0)] = track
		elif source.track_get_type(track) == Animation.TYPE_POSITION_3D:
			positions[node.get_subname(0)] = track
	var root := rig.find_bone("CreatureRig")
	if root < 0 or rig.get_bone_parent(root) >= 0 or turns.has(&"CreatureRig") \
			or positions.has(&"CreatureRig") or not positions.has(PIVOT) \
			or not turns.has(TAIL) or not turns.has_all(WINGS) or not positions.has_all(WINGS):
		return
	var count := source.track_get_key_count(positions[PIVOT])
	var joints := {TAIL: -75.0, &"RL_Wasp_Head": 12.0}
	# Leave the middle open for the descending abdomen.
	for pair: String in ["fore", "mid", "hind"]:
		for sign_name: String in ["plus", "minus"]:
			joints[StringName("RL_Wasp_%s_%s_0" % [pair, sign_name])] = 0.0
	for joint: StringName in joints.keys() + WINGS:
		if not turns.has(joint) or source.track_get_key_count(turns[joint]) != count:
			return
	for panel: StringName in WINGS:
		if source.track_get_key_count(positions[panel]) != count:
			return
	var clip := source.duplicate() as Animation
	var move := clip.add_track(Animation.TYPE_POSITION_3D)
	var tilt := clip.add_track(Animation.TYPE_ROTATION_3D)
	for track in [move, tilt]:
		clip.track_set_path(track, NodePath(path + ":CreatureRig"))
	var rest := rig.get_bone_rest(root)
	for i in count:
		var seconds := source.track_get_key_time(positions[PIVOT], i)
		var frame := _path(seconds / source.length)
		var pitch: Quaternion = frame.turn
		var centre: Vector3 = source.track_get_key_value(positions[PIVOT], i)
		var shift: Vector3 = frame.travel + centre - pitch * centre
		clip.position_track_insert_key(move, seconds, shift + pitch * rest.origin)
		clip.rotation_track_insert_key(tilt, seconds, pitch * rest.basis.get_rotation_quaternion())
		for name: StringName in joints:
			var rotation := Quaternion(Vector3.RIGHT, deg_to_rad(joints[name] * frame.curl))
			if joints[name] == 0.0:
				var side := 1.0 if String(name).contains("plus") else -1.0
				var tuck := 17.0 if String(name).contains("hind") else 8.0
				rotation = Quaternion(Vector3.BACK, side * deg_to_rad(tuck * frame.air))
			var local: Quaternion = source.track_get_key_value(turns[name], i)
			clip.track_set_key_value(turns[name], i, (rotation * local).normalized())
		for j in WINGS.size():
			var pos: int = positions[WINGS[j]]
			var turn: int = turns[WINGS[j]]
			var point: Vector3 = source.track_get_key_value(pos, i)
			var basis: Quaternion = source.track_get_key_value(turn, i)
			var wing := _beat(j, seconds, frame)
			clip.track_set_key_value(pos, i, shift + pitch * point)
			clip.track_set_key_value(turn, i, (pitch * wing * basis).normalized())
	library.add_animation(&"attack_primary", clip)

# Fractions of the native strike. Gain height before pitching, then
# straighten before touching down. The wings keep beating
# through the retreat. The front pair leads the hind pair.
static func _path(t: float) -> Dictionary:
	var air := smoothstep(.10, .35, t) * (1.0 - smoothstep(.67, .94, t))
	var curl := smoothstep(.30, .49, t) * (1.0 - smoothstep(.56, .74, t))
	var drive := smoothstep(.28, .48, t) * (1.0 - smoothstep(.56, .78, t))
	var bank := sin((t - .1) * TAU * 1.24) * air
	var pitch := 16.0 * air + 23.0 * curl
	var turn := Quaternion(Vector3.BACK, deg_to_rad(-9.0 * bank)) \
		* Quaternion(Vector3.RIGHT, deg_to_rad(-pitch))
	var travel := Vector3(.05 * bank, .50 * air - .111 * drive, .041 * air + .326 * drive)
	return {"turn": turn, "travel": travel, "curl": curl, "air": air, "pitch": pitch,
		"wing": smoothstep(.025, .19, t) * (1.0 - smoothstep(.86, .99, t))}

static func _beat(panel: int, seconds: float, frame: Dictionary) -> Quaternion:
	var fore := panel < 2
	var side := 1.0 if panel % 2 == 0 else -1.0
	var beat := sin(TAU * 6.65 * seconds - (.0 if fore else .47))
	var stroke := beat * (35.0 if fore else 28.0) - 7.0
	var amount: float = frame.wing
	return Quaternion(Vector3.FORWARD, deg_to_rad(side * stroke * amount)) \
		* Quaternion(Vector3.UP, deg_to_rad(side * (51.0 if fore else 38.0) * amount)) \
		* Quaternion(Vector3.RIGHT, deg_to_rad(frame.pitch * .57))
