class_name SpellAnimationLibrary
extends RefCounted
## Full-detail poses are shared by actors with the same imported source
## clips. A weak reference never pins a library after the last caster leaves.
const Stance := preload("res://src/actors/action_stance.gd")
const Gesture := preload("res://src/actors/spell_gesture.gd")
const PROFILES := {
	"fire": [2], "frost": [84], "magic": [83], "radiation": [85],
	"poison": [0], "drain": [86], "ether": [10], "dispel": [79],
	"transmute": [19], "recall": [18], "ward": [75],
	"heal": [1, 4, 12], "renew": [9], "bind": [5, 73, 87, 88, 89, 90, 91],
}
static var _libraries: Dictionary = {}

# A spear or throw leaves the extended palm. Keep two-handed pushes,
# heals and skeleton-free stand-ins on the actor's usual release point.
const LEAD_HAND := {0: &"hand_r", 83: &"hand_l", 84: &"hand_l"}

static func release_origin(actor: ReplicatedActor3D, effect: int) -> Vector3:
	if actor.current_action == &"cast_aggressive" and LEAD_HAND.has(effect):
		var skeleton := actor.get_skeleton()
		if skeleton != null:
			var hand := skeleton.find_bone(LEAD_HAND[effect])
			if hand >= 0:
				var palm := skeleton.global_transform * skeleton.get_bone_global_pose(hand)
				return palm * Vector3(0.0, 0.035, 0.0)
	return actor.spell_release_origin()

## `source_library` is the actor's full-hands library (LAT-L1,
## CrowdAnimationLibrary.full_library): a body that currently plays the
## fingerless crowd variant still sculpts from the full clip, so its variants
## keep their finger tracks for when it comes close. Without it, or for a clip
## it does not hold, the player's own clip is read, exactly as before.
static func install(player: AnimationPlayer, resolver: RefCounted,
		source_library: AnimationLibrary = null) -> Dictionary:
	if player.has_animation_library(&"spell_variants"):
		return _routes(player.get_animation_library(&"spell_variants"))
	var bases := {}
	for action: String in ["cast_aggressive", "cast_defensive", "heal"]:
		bases[action] = _base_clip(player, resolver.clip_for_action(action), source_library)
	var relaxed := _base_clip(player, "Idle_Subtle", source_library)
	var guard := _base_clip(player, "Fighting_Idle", source_library)
	var guarded := _in_guard(player)
	var library := _variants(bases, guard if guarded else relaxed)
	player.add_animation_library(&"spell_variants", library)
	# Only actors that switch between peace and combat need a second set.
	# Save the unmodified donors before the resolver starts selecting poses.
	player.set_meta(&"spell_support", {"bases": bases, "guarded": guarded, "alternate": relaxed if guarded else guard})
	return _routes(library)

static func _in_guard(player: AnimationPlayer) -> bool:
	var actor := player.get_parent() as ReplicatedActor3D
	return actor != null and actor._in_combat

static func _variants(bases: Dictionary, support: Animation) -> AnimationLibrary:
	var key := PackedInt64Array([support.get_instance_id() if support != null else 0])
	for base: Animation in bases.values():
		key.append(base.get_instance_id() if base != null else 0)
	var library: AnimationLibrary
	if _libraries.has(key):
		library = _libraries[key].get_ref()
	if library == null:
		for old: PackedInt64Array in _libraries.keys():
			if _libraries[old].get_ref() == null: _libraries.erase(old)
		library = AnimationLibrary.new()
		var stances := {}
		for profile: String in PROFILES:
			var action := SpellPresentation.action_for_effect(PROFILES[profile][0])
			var base: Animation = bases.get(action)
			if base == null: continue
			if not stances.has(action):
				var stance := base.duplicate() as Animation
				Stance.apply(stance, action, SpellPresentation.release_marker(action), support)
				stances[action] = stance
			var clip := (stances[action] as Animation).duplicate() as Animation
			Gesture.apply(clip, profile, SpellPresentation.release_marker(action))
			library.add_animation(profile, clip)
		_libraries[key] = weakref(library)
	return library

static func _routes(library: AnimationLibrary) -> Dictionary:
	var result := {}
	for profile: StringName in library.get_animation_list():
		if not PROFILES.has(profile): continue
		for effect: int in PROFILES[profile]:
			result[effect] = "spell_variants/" + str(profile)
	return result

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
	# Generated gestures already contain their full-detail shoulders,
	# wrists and fingers. Only a change of support needs another copy.
	if base_name.begins_with("spell_variants/"):
		high = false
		var state: Dictionary = player.get_meta(&"spell_support", {})
		if seat_name.is_empty() and not state.is_empty() and state.guarded != _in_guard(player) and state.alternate != null:
			if not player.has_animation_library(&"spell_alternate"):
				player.add_animation_library(&"spell_alternate", _variants(state.bases, state.alternate))
			return "spell_alternate/" + base_name.get_slice("/", 1)
	var support: Animation
	if seat_name.is_empty() and (GENERIC.has(base_name) or base_name in Gesture.CHANNELS):
		var stance := &"Fighting_Idle" if _in_guard(player) else &"Idle_Subtle"
		if player.has_animation(stance): support = player.get_animation(stance)
	if seat_name.is_empty() and not high and support == null:
		return base_name
	# Actors without a skeleton (or a missing source clip) keep the plain clip.
	if skeleton == null or not player.has_animation(base_name):
		return base_name
	var key := base_name.replace("/", "_") + ("_seated" if not seat_name.is_empty() else "") + ("_high" if high else "")
	if support != null: key = base_name + ("_guard" if _in_guard(player) else "_relaxed")
	if not player.has_animation_library("spell_poses"):
		player.add_animation_library("spell_poses", AnimationLibrary.new())
	var library := player.get_animation_library("spell_poses")
	if library.has_animation(key):
		return "spell_poses/" + key
	var source := player.get_animation(base_name)
	var clip := source.duplicate(true) as Animation
	if support != null:
		var family: String = GENERIC.get(base_name, base_name)
		var action := &"channel"
		if PROFILES.has(family): action = SpellPresentation.action_for_effect(PROFILES[family][0])
		var marker := SpellPresentation.release_marker(action)
		Stance.apply(clip, action, marker, support)
		Gesture.apply(clip, family, marker)
		library.add_animation(key, clip)
		return "spell_poses/" + key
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
