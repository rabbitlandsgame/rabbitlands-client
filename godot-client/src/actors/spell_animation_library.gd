class_name SpellAnimationLibrary
extends RefCounted
## Full-detail poses are shared by actors with the same imported source
## clips. A weak reference never pins a pose after the last caster leaves.
const Stance := preload("res://src/actors/action_stance.gd")
const Crowd := preload("res://src/actors/crowd_animation_library.gd")
const Gesture := preload("res://src/actors/spell_gesture.gd")
const PROFILES := {
	"fire": [2], "frost": [84], "magic": [83], "radiation": [85],
	"poison": [0, 73], "drain": [86], "ether": [10], "dispel": [79],
	"transmute": [19], "recall": [18], "ward": [75, 74, 76, 77, 78, 80],
	"shield": [3], "conceal": [6], "reveal": [92], "haste": [72], "focus": [81], "imbue": [82],
	"heal": [1, 4, 12], "renew": [9], "bind": [87],
	"disrupt": [5], "weaken": [88, 89, 90, 91],
}
static var _poses: Dictionary = {}

# A spear or throw leaves the extended palm. Keep two-handed pushes,
# heals and skeleton-free stand-ins on the actor's usual release point.
const LEAD_HAND := {0: &"hand_r", 73: &"hand_r", 5: &"hand_r", 83: &"hand_l", 84: &"hand_l"}

static func release_origin(actor: ReplicatedActor3D, effect: int) -> Vector3:
	if actor.current_action == &"cast_aggressive" and LEAD_HAND.has(effect):
		var skeleton := actor.get_skeleton()
		if skeleton != null:
			var hand := skeleton.find_bone(LEAD_HAND[effect])
			if hand >= 0:
				var palm := skeleton.global_transform * skeleton.get_bone_global_pose(hand)
				return palm * Vector3(0.0, 0.035, 0.0)
	return actor.spell_release_origin()

## The actor requests one visual. Tools can omit it to prepare all of
## them. Keep each player's list local. Adding a pose must not rebuild
## every other caster's animation mixer.
static func install(player: AnimationPlayer, resolver: RefCounted,
		source_library: AnimationLibrary = null, visual := -1) -> Dictionary:
	if not player.has_animation_library(&"spell_variants"):
		# Save the full-hand donors before the resolver selects a variant.
		var bases := {}
		for action: String in ["cast_aggressive", "cast_defensive", "heal"]:
			bases[action] = _base_clip(player, resolver.clip_for_action(action), source_library)
		for stance: String in ["Idle_Subtle", "Fighting_Idle"]:
			bases[stance] = _base_clip(player, stance, source_library)
		player.set_meta(&"spell_support", bases)
		player.add_animation_library(&"spell_variants", AnimationLibrary.new())
	var result := {}
	for family: String in PROFILES:
		if visual >= 0 and visual not in PROFILES[family]: continue
		var clip := _variant(player, family)
		if clip.is_empty(): continue
		for id: int in PROFILES[family]:
			result[id] = clip
	return result

static func _in_guard(player: AnimationPlayer) -> bool:
	var actor := player.get_parent() as ReplicatedActor3D
	if actor == null: return false
	# A combat flag can arrive between choosing a destination and the
	# release packet. Keep the stance the player aimed from.
	if actor.current_action in [&"cast_channel_enter", &"cast_channel", &"cast_exit"]:
		return player.get_meta(&"cast_guard", actor._in_combat)
	return actor._in_combat

# The family name stays the same across the guard and relaxed variants.
static func family_of(clip: String) -> String:
	return clip.get_slice("/", 1).get_slice("-", 0) if clip.begins_with("spell_variants/") else ""

static func _variant(player: AnimationPlayer, family: String) -> String:
	var guard := _in_guard(player)
	var key := family + ("-guard" if guard else "-relaxed")
	var library := player.get_animation_library(&"spell_variants")
	if not library.has_animation(key):
		var bases: Dictionary = player.get_meta(&"spell_support")
		var action := SpellPresentation.action_for_effect(PROFILES[family][0])
		var base: Animation = bases.get(action)
		if base == null: return ""
		var stance: Animation = bases.Fighting_Idle if guard else bases.Idle_Subtle
		library.add_animation(key, _pose(base, stance, family))
	return "spell_variants/" + key

# Copy tracks directly. Resource duplication serializes every key in
# all 195 tracks, including the constant position and scale channels.
static func _copy_clip(source: Animation) -> Animation:
	var clip := Animation.new()
	clip.length = source.length
	clip.loop_mode = source.loop_mode
	clip.step = source.step
	for track in source.get_track_count(): source.copy_track(track, clip)
	for marker in source.get_marker_names():
		clip.add_marker(marker, source.get_marker_time(marker))
		clip.set_marker_color(marker, source.get_marker_color(marker))
	return clip

static func _lookup(key: Array) -> Animation:
	if _poses.has(key):
		var cached: Animation = _poses[key].get_ref()
		if cached != null: return cached
	for old in _poses.keys():
		if _poses[old].get_ref() == null: _poses.erase(old)
	return null

static func _pose(base: Animation, support: Animation, family: String) -> Animation:
	var key := [base.get_instance_id(), support.get_instance_id() if support != null else 0, family]
	var existing := _lookup(key)
	if existing != null: return existing
	var action := &"channel"
	if PROFILES.has(family): action = SpellPresentation.action_for_effect(PROFILES[family][0])
	var marker := SpellPresentation.release_marker(action)
	var clip := _copy_clip(base)
	Stance.apply(clip, action, marker, support)
	Gesture.apply(clip, family, marker)
	_poses[key] = weakref(clip)
	return clip

static func _local_library(player: AnimationPlayer) -> AnimationLibrary:
	if not player.has_animation_library(&"spell_poses"):
		player.add_animation_library(&"spell_poses", AnimationLibrary.new())
	return player.get_animation_library(&"spell_poses")

## A destination can be selected at any point in the targeting animation.
## Give this player a replaceable release clip per posture. Its first arm
## keys come from the pose on screen. Keep the shared footwork intact.
static func from_channel(player: AnimationPlayer, skeleton: Skeleton3D, name: String, cancel: bool) -> String:
	if skeleton == null or not player.has_animation(name): return name
	var spine := skeleton.find_bone("spine_01")
	if spine < 0: return name
	var clip := _copy_clip(player.get_animation(name))
	for track in clip.get_track_count():
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D or clip.track_get_key_count(track) < 2: continue
		var joint := clip.track_get_path(track).get_concatenated_subnames()
		var bone := skeleton.find_bone(joint)
		if bone < 0: continue
		var ancestor := bone
		while ancestor >= 0 and ancestor != spine:
			ancestor = skeleton.get_bone_parent(ancestor)
		if ancestor != spine: continue
		var held := skeleton.get_bone_pose_rotation(bone)
		if joint in Gesture.ROTATIONS and clip.track_get_interpolation_type(track) == Animation.INTERPOLATION_CUBIC:
			var next: Quaternion = clip.track_get_key_value(track, 1)
			if cancel and clip.track_get_key_count(track) == 3:
				# An early cancellation should not keep raising the hands
				# to reach the authored midpoint of a full channel exit.
				var lowered: Quaternion = clip.track_get_key_value(track, 2)
				next = held.slerp(lowered, 0.64).normalized()
				clip.track_set_key_value(track, 1, next)
			clip.track_set_key_value(track, 0, -held if held.dot(next) < 0.0 else held)
		else:
			# Dense clavicle and finger keys ease into the gesture.
			for i in clip.track_get_key_count(track):
				var t := clip.track_get_key_time(track, i)
				if t >= 0.16: break
				var pose: Quaternion = clip.track_get_key_value(track, i)
				clip.track_set_key_value(track, i, held.slerp(pose, smoothstep(0.0, 0.16, t)).normalized())
	var library := _local_library(player)
	var key := "cancel" if cancel else "release"
	if "_seated" in name: key += "_seated"
	if library.has_animation(key): library.remove_animation(key)
	library.add_animation(key, clip)
	return "spell_poses/" + key

# Keep the semantic idle action. A new command can immediately interrupt
# the half-second step, and the normal loop follows without a second event.
static func recovery(player: AnimationPlayer, idle: String, guard: bool) -> String:
	if player.get_meta(&"cast_guard", guard) == guard: return idle
	var support := &"Idle_Subtle" if guard else &"Fighting_Idle"
	var key := "step_" + idle.replace("/", "_")
	var name := "spell_poses/" + key
	if player.has_animation(name): return name
	var source := Crowd.full_animation(player, support)
	var target := Crowd.full_animation(player, idle)
	if source == null or target == null: return idle
	var pair := [source.get_instance_id(), target.get_instance_id(), key]
	var step := _lookup(pair)
	if step == null:
		step = Stance.change_guard(source, target, guard)
		if step == null: return idle
		_poses[pair] = weakref(step)
	_local_library(player).add_animation(key, step)
	player.animation_set_next(name, idle)
	return name

static func _base_clip(player: AnimationPlayer, base_name: String,
		source_library: AnimationLibrary) -> Animation:
	if base_name.is_empty():
		return null
	if source_library != null and source_library.has_animation(base_name):
		return source_library.get_animation(base_name)
	return player.get_animation(base_name) if player.has_animation(base_name) else null

# Direct commands and location targeting can start before an effect
# ID is available. Keep these on the same stance as a named spell.
const GENERIC := {
	"Combat_Cast_Aggressive": "fire", "Combat_Cast_Defensive": "ward", "Combat_Heal": "heal",
}

## Instance-local variants: retain the seated support pose and the donor's
## release clock. No mesh, bind, source clip or shared library is modified.
static func presentation_clip(player: AnimationPlayer, skeleton: Skeleton3D,
		base_name: String, seat_name: String, high: bool) -> String:
	player.set_meta(&"cast_guard", _in_guard(player))
	# Generated gestures already contain their full-detail shoulders,
	# wrists and fingers. Only a change of support needs another copy.
	if base_name.begins_with("spell_variants/"):
		high = false
		if seat_name.is_empty() and player.has_meta(&"spell_support"):
			# The stance can change between selection and playback.
			return _variant(player, family_of(base_name))
	var support: Animation
	if seat_name.is_empty() and (GENERIC.has(base_name) or base_name in Gesture.CHANNELS):
		var stance := &"Fighting_Idle" if _in_guard(player) else &"Idle_Subtle"
		support = Crowd.full_animation(player, stance)
	if seat_name.is_empty() and not high and support == null:
		return base_name
	# Actors without a skeleton (or a missing source clip) keep the plain clip.
	if skeleton == null or not player.has_animation(base_name):
		return base_name
	var key := base_name.replace("/", "_") + ("_seated" if not seat_name.is_empty() else "") + ("_high" if high else "")
	if support != null: key = base_name + ("_guard" if _in_guard(player) else "_relaxed")
	var library := _local_library(player)
	if library.has_animation(key):
		return "spell_poses/" + key
	var source := Crowd.full_animation(player, base_name)
	if support != null:
		var family: String = GENERIC.get(base_name, base_name)
		library.add_animation(key, _pose(source, support, family))
		return "spell_poses/" + key
	var clip := _copy_clip(source)
	var spine := skeleton.find_bone("spine_01")
	if spine < 0: return base_name
	var upper: Array[String] = []
	for bone: int in skeleton.get_bone_count():
		var ancestor := bone
		while ancestor >= 0 and ancestor != spine:
			ancestor = skeleton.get_bone_parent(ancestor)
		if ancestor == spine: upper.append(skeleton.get_bone_name(bone))
	if not seat_name.is_empty() and player.has_animation(seat_name):
		var seat := player.get_animation(seat_name)
		# Replace all support channels, including root translation and scale.
		for track: int in range(clip.get_track_count() - 1, -1, -1):
			if clip.track_get_type(track) in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D] and str(clip.track_get_path(track).get_concatenated_subnames()) not in upper:
				clip.remove_track(track)
		for track: int in seat.get_track_count():
			if seat.track_get_type(track) not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D]: continue
			if str(seat.track_get_path(track).get_concatenated_subnames()) in upper: continue
			seat.copy_track(track, clip)
			var added := clip.get_track_count() - 1
			# Meditate is a loop. Keep its breathing over a one-shot's duration.
			var keys := clip.track_get_key_count(added)
			for key_index: int in range(keys - 1, -1, -1):
				clip.track_remove_key(added, key_index)
			var samples := ceili(clip.length * 30.0)
			for sample: int in range(samples + 1):
				var time := minf(sample / 30.0, clip.length)
				var phase := time * seat.length / clip.length if clip.loop_mode != Animation.LOOP_NONE else fposmod(time, seat.length)
				match seat.track_get_type(track):
					Animation.TYPE_ROTATION_3D: clip.rotation_track_insert_key(added, time, seat.rotation_track_interpolate(track, phase))
					Animation.TYPE_POSITION_3D: clip.position_track_insert_key(added, time, seat.position_track_interpolate(track, phase))
					Animation.TYPE_SCALE_3D: clip.scale_track_insert_key(added, time, seat.scale_track_interpolate(track, phase))
					_: pass
	if high:
		for track: int in clip.get_track_count():
			if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D: continue
			var bone := str(clip.track_get_path(track).get_concatenated_subnames())
			if bone not in ["arm_l", "arm_r", "forearm_l", "forearm_r"]: continue
			for key_index: int in clip.track_get_key_count(track):
				var rotation: Quaternion = clip.track_get_key_value(track, key_index)
				# Broader gestures retain endpoints and release timing.
				var phase := clip.track_get_key_time(track, key_index) / maxf(clip.length, 0.01)
				var envelope := pow(sin(phase * PI), 2.0)
				var side := 1.0 if bone.ends_with("_l") else -1.0
				clip.track_set_key_value(track, key_index, rotation * Quaternion(Vector3.FORWARD, side * 0.16 * envelope))
	library.add_animation(key, clip)
	return "spell_poses/" + key
