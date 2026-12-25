extends RefCounted
## These animals breathe by rotating their two spine joints. Counter
## that motion at the shoulder so the chest can rise between planted
## paws. Build the local transforms once, not once per animal per frame.
const BRACED := [
	"arachne", "burrowing_landshark", "centaur", "cerberus", "chameleon", "cheetah",
	"donkey", "dormouse", "frilled_lizard", "gecko", "hedgehog", "iguana",
	"iron_eater", "jackalope", "leopard", "manticore", "peryton", "puma",
	"qilin", "rabbit", "shrew", "sphinx", "squirrel", "stoat",
	"tapir", "zebra",
]

static func build(id: String, player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary, skeleton: Skeleton3D) -> void:
	if skeleton == null or id not in BRACED:
		return
	var first := skeleton.find_bone("spine_01")
	var second := skeleton.find_bone("spine_02")
	if first < 0 or second < 0 or skeleton.get_bone_parent(second) != first:
		return
	for action: StringName in [&"idle", &"combat_idle"]:
		var name := resolver.clip_for_action(action)
		if not player.has_animation(name):
			continue
		var source := player.get_animation(name)
		var clip := library.get_animation(action) if library.has_animation(action) else null
		if clip == null:
			clip = source.duplicate() as Animation
		if id == "arachne":
			_hold_lower_body(clip)
		else:
			_anchor(clip, skeleton, first, second)
		if not library.has_animation(action):
			library.add_animation(action, clip)

# Several of Arachne's rear tips follow the tail and lower spine.
# Keep their support pose while preserving her breath, hands and head.
static func _hold_lower_body(clip: Animation) -> void:
	for i in clip.get_track_count():
		if clip.track_get_type(i) != Animation.TYPE_ROTATION_3D:
			continue
		var path := clip.track_get_path(i)
		if path.get_subname_count() != 1 or clip.track_get_key_count(i) == 0:
			continue
		var bone := String(path.get_subname(0))
		if bone in ["spine_01", "spine_02", "upper_spine_01"] or bone.begins_with("tail_"):
			var rest: Quaternion = clip.track_get_key_value(i, 0)
			for j in range(1, clip.track_get_key_count(i)):
				clip.track_set_key_value(i, j, rest)

static func _anchor(clip: Animation, rig: Skeleton3D, first: int, second: int) -> void:
	var a := -1
	var b := -1
	for i in clip.get_track_count():
		if clip.track_get_type(i) != Animation.TYPE_ROTATION_3D:
			continue
		var path := clip.track_get_path(i)
		if path.get_subname_count() != 1:
			continue
		match path.get_subname(0):
			&"spine_01":
				a = i
			&"spine_02":
				b = i
	if a < 0 or b < 0:
		return
	var root := String(clip.track_get_path(a).get_concatenated_names())
	var lower := rig.get_bone_rest(first)
	var upper := rig.get_bone_rest(second)
	var start := lower * upper
	var anchors: Array[Transform3D] = []
	for i in clip.track_get_key_count(a):
		var time := clip.track_get_key_time(a, i)
		lower.basis = Basis(clip.rotation_track_interpolate(a, time))
		upper.basis = Basis(clip.rotation_track_interpolate(b, time))
		var pose := lower * upper
		if i == 0:
			start = pose
		anchors.append(pose.affine_inverse() * start)
	for index in rig.get_bone_children(second):
		var name := rig.get_bone_name(index)
		if not name.begins_with("leg_"):
			continue
		var path := NodePath(root + ":" + name)
		if clip.find_track(path, Animation.TYPE_POSITION_3D) >= 0 \
				or clip.find_track(path, Animation.TYPE_ROTATION_3D) >= 0:
			continue
		var move := clip.add_track(Animation.TYPE_POSITION_3D)
		var turn := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(move, path)
		clip.track_set_path(turn, path)
		var arm := rig.get_bone_rest(index)
		for i in anchors.size():
			var time := clip.track_get_key_time(a, i)
			var result := anchors[i] * arm
			clip.position_track_insert_key(move, time, result.origin)
			clip.rotation_track_insert_key(turn, time, result.basis.get_rotation_quaternion())
