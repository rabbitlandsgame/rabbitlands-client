extends RefCounted
## Prepare only the affected root tracks, once per resident library.
## Keep scale and joint keys, corrective shapes, clip durations and loops.
## These keys are consumed by AnimationPlayer, including during crossfades,
## time slicing, seeking, a held death pose or a late corpse snapshot.
const Keys := preload("res://src/actors/creature_contact_keys.gd")

const Glide := preload("res://src/actors/creature_glide.gd")
const Pounce := preload("res://src/actors/creature_pounce.gd")

static func build(id: String, player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary) -> void:
	if (id not in Keys.HEIGHT and id not in Pounce.BOUNDS and id not in Glide.PATHS) or not player.has_animation(&"RESET"):
		return
	var reset := player.get_animation(&"RESET")
	var paths: Array[NodePath] = []
	for i in reset.get_track_count():
		if reset.track_get_type(i) != Animation.TYPE_POSITION_3D:
			continue
		var path := reset.track_get_path(i)
		if path.get_subname_count() != 1:
			continue
		var owner := player.get_node(player.root_node)
		var rig := owner.get_node_or_null(NodePath(path.get_concatenated_names())) as Skeleton3D
		if rig == null:
			continue
		var bone := rig.find_bone(path.get_subname(0))
		if bone >= 0 and rig.get_bone_parent(bone) < 0:
			paths.append(path)
	if paths.is_empty():
		return
	for action: StringName in Keys.HEIGHT.get(id, {}):
		var name := resolver.clip_for_action(action)
		if not player.has_animation(name) or library.has_animation(action):
			continue
		var source := player.get_animation(name)
		var clip := source.duplicate() as Animation
		var arc: Array = Keys.FALL.get(id, []) if action == &"death" else []
		var lift: Array = Keys.HEIGHT[id][action]
		for path in paths:
			_place_root(clip, source, reset, path, lift, arc)
		library.add_animation(action, clip)
	Pounce.build(id, player, resolver, library, paths)
	Glide.build(id, player, resolver, library, paths)

static func _place_root(clip: Animation, source: Animation, reset: Animation, path: NodePath,
		lift: Array, arc: Array) -> void:
	var position := source.find_track(path, Animation.TYPE_POSITION_3D)
	var rotation := source.find_track(path, Animation.TYPE_ROTATION_3D)
	var rest := reset.find_track(path, Animation.TYPE_POSITION_3D)
	var base: Vector3 = reset.track_get_key_value(rest, 0)
	var move := position
	if move < 0:
		move = clip.add_track(Animation.TYPE_POSITION_3D)
		clip.track_set_path(move, path)
	# Read the old authored keys directly, then replace stepped drops with a
	# continuous path. Keep the native key times, including the last hold.
	clip.track_set_interpolation_type(move, Animation.INTERPOLATION_LINEAR)
	# Sample the continuous, unshifted path before inserting any offsets.
	var samples := PackedVector3Array()
	for i in range(0, lift.size(), 2):
		var time := float(lift[i]) * .001 * clip.length
		samples.append(clip.position_track_interpolate(move, time) if position >= 0 else base)
	for i in clip.track_get_key_count(move):
		var time := clip.track_get_key_time(move, i)
		var origin: Vector3 = source.track_get_key_value(position, i)
		clip.track_set_key_value(move, i, origin + _shift(lift, arc, time / clip.length))
	# Extra support keys cover contacts between native samples and tracks
	# completely omitted at import (e.g. the guardian's fixed walk root).
	for i in range(0, lift.size(), 2):
		var phase := float(lift[i]) * .001
		var time := phase * clip.length
		var origin := samples[i >> 1]
		clip.position_track_insert_key(move, time, origin + _shift(lift, arc, phase))
	if arc.is_empty() or rotation < 0:
		return
	for i in clip.track_get_key_count(rotation):
		var time := clip.track_get_key_time(rotation, i)
		var turn := _tip(arc, time / clip.length)
		var pose: Quaternion = source.track_get_key_value(rotation, i)
		clip.track_set_key_value(rotation, i, (turn * pose).normalized())
	for key: Vector4 in arc:
		var time := key.x * clip.length
		var pose := source.rotation_track_interpolate(rotation, time)
		clip.rotation_track_insert_key(rotation, time, (_tip(arc, key.x) * pose).normalized())
		var origin := source.position_track_interpolate(position, time) if position >= 0 else base
		clip.position_track_insert_key(move, time, origin + _shift(lift, arc, key.x))

static func _shift(keys: Array, arc: Array, phase: float) -> Vector3:
	var t := clampf(phase, 0.0, 1.0) * 1000.0
	var i := 2
	while i + 2 < keys.size() and t > keys[i]:
		i += 2
	var rise := lerpf(keys[i - 1], keys[i + 1], inverse_lerp(keys[i - 2], keys[i], t))
	var travel := _fall(arc, phase).w if not arc.is_empty() else 0.0
	return Vector3(0.0, rise, travel) * .001

static func _fall(keys: Array, phase: float) -> Vector4:
	var i := 1
	while i + 1 < keys.size() and phase > keys[i].x:
		i += 1
	var a: Vector4 = keys[i - 1]
	var b: Vector4 = keys[i]
	return a.lerp(b, inverse_lerp(a.x, b.x, clampf(phase, 0.0, 1.0)))

static func _tip(keys: Array, phase: float) -> Quaternion:
	var at := _fall(keys, phase)
	var axis := Vector3(at.y, 0.0, at.z)
	if axis.length_squared() < .000001:
		return Quaternion.IDENTITY
	return Quaternion(axis.normalized(), deg_to_rad(axis.length()))
