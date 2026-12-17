class_name CombatAnimationLibrary
extends RefCounted
## Authored timing curves over the shared rig's poses. Keeping these recipes
## separate preserves the source GLB and lets every race share immutable clips.
## Each segment is [source clip, seconds, source start fraction, end fraction,
## optional incoming blend seconds, optional Bézier timing handles].
enum SwordSet { NONE, STANDARD, HUMAN }

const RECIPES := {
	# The tails of the one-shot source clips return to their first frames.
	# Stop on the raised or lowered pose, before that loop-back. Keep one
	# planted stance through the release instead of jumping to a squat.
	"Combat_Channel_Enter": [["Spell_Simple_Enter", 0.36, 0.0, 0.70],
		["Spell_Simple_Idle", 0.12, 0.0, 0.0, 0.12]],
	"Combat_Channel": [["Spell_Simple_Idle", 2.4, 0.0, 1.0]],
	"Combat_Channel_Exit": [["Spell_Simple_Exit", 13.0 / 24.0, 0.0, 0.90]],
	"Combat_Recoil": [["Fighting_Idle", 10.0 / 24.0, 0.0, 0.24]],
	"Combat_Recoil_Idle": [["Idle_Subtle", 10.0 / 24.0, 0.0, 0.10]],
	"Combat_Cast_Aggressive": [["Spell_Simple_Enter", 0.34, 0.0, 0.70],
		["Spell_Simple_Idle", 0.49, 0.0, 0.25, 0.11], ["Spell_Simple_Exit", 0.40, 0.0, 0.90, 0.12]],
	"Combat_Cast_Defensive": [["Spell_Simple_Enter", 0.34, 0.0, 0.70],
		["Spell_Simple_Idle", 0.40, 0.0, 0.25, 0.11], ["Spell_Simple_Exit", 0.38, 0.0, 0.90, 0.12]],
	"Combat_Heal": [["Spell_Simple_Enter", 0.36, 0.0, 0.70],
		["Spell_Simple_Idle", 0.97, 0.0, 0.50, 0.12], ["Spell_Simple_Exit", 0.45, 0.0, 0.90, 0.12]],
	"Combat_Slash_A": [["Sword_Regular_A", 0.22, 0.0, 0.40],
		["Sword_Regular_A", 0.12, 0.40, 0.82], ["Sword_Regular_A", 0.10, 0.82, 1.0],
		["Sword_Regular_A_Rec", 0.38, 0.0, 1.0]],
	"Combat_Slash_B": [["Sword_Regular_B", 0.24, 0.0, 0.42],
		["Sword_Regular_B", 0.14, 0.42, 0.82], ["Sword_Regular_B", 0.10, 0.82, 1.0],
		["Sword_Regular_B_Rec", 0.38, 0.0, 1.0]],
	"Combat_Bow_Draw": [["Bow_Pull_Back", 0.18, 0.0, 0.24],
		["Bow_Pull_Back", 0.42, 0.24, 1.0]],
	"Combat_Bow_Hold": [["Bow_Pull_Hold", 0.8, 0.0, 1.0]],
	"Combat_Bow_Release": [["Bow_Release", 0.08, 0.0, 0.32],
		["Bow_Release", 0.36, 0.32, 1.0]]}
# The standard weapon actions get one cut per command. Human characters
# use their own fitted cuts and keep the full original combinations for
# the two Flurry aliases. Both paths retain the original clip names.
const SINGLE_CUTS := {
	"Combat_Slash_A": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_A", 0.205, 0.469, 0.486, 0.20],
		["Sword_Regular_A", 0.135, 0.486, 0.545, 0.0, Vector2(0.10, 0.525)],
		["Sword_Regular_A", 0.17, 0.545, 0.626, 0.0, Vector2(0.44, 0.985)],
		["Fighting_Idle", 0.30, 0.0, 0.0, 0.30]],
	"Combat_Slash_B": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_B", 0.20, 0.390, 0.411, 0.20],
		["Sword_Regular_B", 0.14, 0.411, 0.470, 0.0, Vector2(0.22, 0.63)],
		["Sword_Regular_B", 0.18, 0.470, 0.549, 0.0, Vector2(0.36, 0.985)],
		["Fighting_Idle", 0.33, 0.0, 0.0, 0.33]],
}
const LOOPS := ["Combat_Channel", "Combat_Bow_Hold"]
const Stance := preload("res://src/actors/action_stance.gd")
const TechniqueClips = preload("res://src/actors/technique_animation_library.gd")

static func _recipes(sword_set: SwordSet) -> Dictionary:
	var result := RECIPES.merged(TechniqueClips.RECIPES)
	if sword_set == SwordSet.STANDARD: result.merge(SINGLE_CUTS, true)
	return result

static func source_clips(wanted: PackedStringArray, sword_set := SwordSet.NONE) -> PackedStringArray:
	var sources := wanted.duplicate()
	var recipes := _recipes(sword_set)
	for name: String in recipes:
		if not wanted.is_empty() and not wanted.has(name):
			continue
		for segment: Array in recipes[name]:
			if not sources.has(segment[0]):
				sources.append(segment[0])
	return sources

# Open the off-hand elbow and roll both forearms. The unmodified guard
# holds a shield across the blade. Adjust only the imported working copy
# so all recipes that use it can start and finish in the same stance.
static func _open_guard(guard: Animation) -> void:
	Stance.apply(guard, &"Fighting_Idle")
	var adjustments := {
		&"upperarm_l": Quaternion.from_euler(Vector3(0.35, 0.28, 0.24)),
		&"lowerarm_l": Quaternion(Vector3.RIGHT, -0.56) * Quaternion(Vector3.UP, -0.91),
		&"hand_l": Quaternion(Vector3.RIGHT, -0.15),
		&"lowerarm_r": Quaternion(Vector3.UP, 0.46),
	}
	for i in guard.get_track_count():
		if guard.track_get_type(i) != Animation.TYPE_ROTATION_3D: continue
		var bone := guard.track_get_path(i).get_concatenated_subnames()
		if not adjustments.has(bone): continue
		for k in guard.track_get_key_count(i):
			var q: Quaternion = guard.track_get_key_value(i, k)
			guard.track_set_key_value(i, k, (q * adjustments[bone]).normalized())

static func install(library: AnimationLibrary, wanted: PackedStringArray, sword_set := SwordSet.NONE) -> void:
	if sword_set != SwordSet.NONE and library.has_animation(&"Fighting_Idle"):
		_open_guard(library.get_animation(&"Fighting_Idle"))
	var recipes := _recipes(sword_set)
	for name: String in recipes:
		if not wanted.is_empty() and not wanted.has(name):
			continue
		var recipe: Array = recipes[name]
		var complete := true
		for segment: Array in recipe:
			complete = complete and library.has_animation(segment[0])
		if not complete:
			continue
		var first: Animation = library.get_animation(recipe[0][0])
		var clip := Animation.new()
		# Godot clamps zero-length animations to one millisecond.
		var seconds := 0.0
		for segment: Array in recipe:
			seconds += float(segment[1])
		clip.length = seconds
		clip.loop_mode = Animation.LOOP_LINEAR if name in LOOPS else Animation.LOOP_NONE
		for track: int in first.get_track_count():
			var type: Animation.TrackType = first.track_get_type(track)
			if type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
				continue
			var path: NodePath = first.track_get_path(track)
			var output: int = clip.add_track(type)
			clip.track_set_path(output, path)
			var cursor := 0.0
			var previous: Variant = null
			for segment: Array in recipe:
				var source: Animation = library.get_animation(segment[0])
				var source_track: int = source.find_track(path, type)
				if source_track < 0:
					cursor += float(segment[1])
					continue
				var duration: float = segment[1]
				var blend: float = segment[4] if segment.size() > 4 else 0.08
				var frames: int = maxi(2, ceili(duration * 60.0))
				var start_value: Variant = previous
				for frame: int in range(frames + 1):
					var fraction: float = float(frame) / frames
					# Shape acceleration without moving an event boundary.
					var progress := fraction
					if segment.size() > 5:
						var timing: Vector2 = segment[5]
						progress = bezier_interpolate(0.0, timing.x, timing.y, 1.0, fraction)
					var sample_time: float = lerpf(segment[2], segment[3], progress) * source.length
					var value: Variant
					match type:
						Animation.TYPE_ROTATION_3D: value = source.rotation_track_interpolate(source_track, sample_time)
						Animation.TYPE_POSITION_3D: value = source.position_track_interpolate(source_track, sample_time)
						_: value = source.scale_track_interpolate(source_track, sample_time)
					# Brief continuity blend when adjacent source clips have different poses.
					if start_value != null and fraction * duration < blend:
						var weight: float = smoothstep(0.0, blend, fraction * duration)
						value = start_value.slerp(value, weight) if type == Animation.TYPE_ROTATION_3D else start_value.lerp(value, weight)
					clip.track_insert_key(output, cursor + fraction * duration, value)
					previous = value
				cursor += duration
		if name in Stance.STRIDES and (sword_set == SwordSet.STANDARD or not SINGLE_CUTS.has(name)):
			# The final two segments are follow-through and return.
			var impact := seconds - float(recipe[-1][1])
			if name != "Technique_Charge_Land": impact -= float(recipe[-2][1])
			Stance.apply(clip, name, impact)
			if SINGLE_CUTS.has(name):
				clip.add_marker(&"contact", impact)
				TechniqueClips.swing(clip, impact, name == "Combat_Slash_B")
			if name == "Technique_Thrust": TechniqueClips.thrust(clip, impact)
		elif name in Stance.GUARDS:
			Stance.apply(clip, name)
		if name in ["Technique_Shield_Bash", "Technique_Brace"]:
			TechniqueClips.orient_shield(clip, name == "Technique_Shield_Bash")
		elif name == "Technique_Step_Back":
			Stance.step_back(clip)
		elif name in ["Combat_Recoil", "Combat_Recoil_Idle"]:
			_recoil(clip)
		library.add_animation(name, clip)

# The imported contact pose leads with the other foot and ends with
# a second hit. Apply the recoil to the current stance in local joint
# axes, with the head following the chest.
const RECOIL := {
	&"spine_01": Vector3(-0.12, 0.02, -0.085),
	&"spine_02": Vector3(-0.13, 0.04, -0.065),
	&"spine_03": Vector3(-0.13, 0.05, -0.045),
	&"neck_01": Vector3(-0.08, -0.02, -0.025),
	&"upperarm_l": Vector3(-0.10, 0.09, 0.11),
	&"upperarm_r": Vector3(-0.15, -0.06, 0.05),
}

static func _recoil(clip: Animation) -> void:
	for i in clip.get_track_count():
		if clip.track_get_type(i) != Animation.TYPE_ROTATION_3D: continue
		var bone := clip.track_get_path(i).get_concatenated_subnames()
		if not RECOIL.has(bone): continue
		var lag := 0.035 if bone == &"neck_01" else 0.0
		for k in clip.track_get_key_count(i):
			var t := clip.track_get_key_time(i, k) - lag
			var kick := smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.08, 0.285, t))
			var settle := smoothstep(0.17, 0.29, t) * (1.0 - smoothstep(0.29, 0.38, t))
			var offset := Quaternion.from_euler(RECOIL[bone] * (kick - 0.12 * settle))
			var guard: Quaternion = clip.track_get_key_value(i, k)
			clip.track_set_key_value(i, k, (guard * offset).normalized())
