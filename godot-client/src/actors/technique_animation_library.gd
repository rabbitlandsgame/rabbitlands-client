extends RefCounted
## In-place timing recipes over the shipped shared rig library. No source GLB,
## bind, skin, or rest pose is edited. All clips are one-shot.
## One action per event. Each active interval passes through its contact
## pose at TechniquePresentation's existing delay, then eases to guard.
## The last (optional) field is the incoming pose blend in seconds. A zero
## keeps the source moving continuously through a change of playback rate.
# Start on a short sample of the guard for the leg solver. Keep the
# original contact frames, trimming the backwards turn around them.
const RECIPES := {
	"Technique_Heavy": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_A", 0.18, 0.78, 0.665, 0.17],
		["Sword_Regular_A", 0.15, 0.665, 0.555, 0.0], ["Sword_Regular_A", 0.16, 0.555, 0.435, 0.0],
		["Fighting_Idle", 0.36, 0.0, 0.12, 0.32]],
	"Technique_Executioner": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_C", 0.23, 0.327, 0.353, 0.16],
		["Sword_Regular_C", 0.18, 0.353, 0.406, 0.0], ["Sword_Regular_C", 0.16, 0.406, 0.465, 0.0],
		["Fighting_Idle", 0.36, 0.0, 0.12, 0.32]],
	"Technique_Sunder": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_B", 0.13, 0.615, 0.525, 0.13],
		["Sword_Regular_B", 0.14, 0.525, 0.465, 0.0], ["Sword_Regular_B", 0.14, 0.465, 0.37, 0.0],
		["Fighting_Idle", 0.30, 0.0, 0.10, 0.28]],
	# Only the in-place dodge belongs in the actor library. The world
	# already receives the actual flee destination in movement packets.
	"Technique_Step_Back": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Dodge_back", 0.39, 0.01, 0.40, 0.14], ["Fighting_Idle", 0.56, 0.0, 0.10, 0.39]],
	"Technique_Retreat": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Block", 0.21, 0.01, 0.19, 0.16],
		["Sword_Block", 0.42, 0.19, 0.53, 0.0], ["Fighting_Idle", 0.32, 0.0, 0.10, 0.30]],
	# Activate and landing are separate events. Both actions can be
	# hard restarts, so pass through the same guard at touchdown.
	"Technique_Charge_Leap": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Jump_Start", 0.13, 0.35, 0.90, 0.13], ["Jump_air", 0.12, 0.10, 0.60, 0.11],
		["Fighting_Idle", 0.16, 0.0, 0.0, 0.15]],
	"Technique_Charge_Land": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Jump_Land", 0.15, 0.0, 0.65, 0.14],
		["Fighting_Idle", 0.20, 0.0, 0.1, 0.19]],
	"Technique_Charge_Strike": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Jump_Land", 0.09, 0.0, 0.45, 0.09],
		["Sword_Regular_C", 0.12, 0.046, 0.115, 0.11], ["Sword_Regular_C", 0.12, 0.115, 0.141, 0.0],
		["Fighting_Idle", 0.26, 0.0, 0.1, 0.24]],
	"Technique_Precise": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_C", 0.25, 0.02, 0.116, 0.135],
		["Sword_Regular_C", 0.12, 0.116, 0.141, 0.0], ["Fighting_Idle", 0.28, 0.0, 0.1, 0.25]],
	"Technique_Shield_Bash": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Shield_OneShot", 0.16, 0.14, 0.38, 0.14],
		["Shield_OneShot", 0.13, 0.38, 0.64, 0.0], ["Shield_OneShot", 0.16, 0.64, 0.42, 0.0],
		["Fighting_Idle", 0.28, 0.0, 0.12, 0.27]],
	"Technique_Brace": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Defend", 0.17, 0.0, 0.36, 0.16], ["Defend", 0.50, 0.36, 0.64, 0.0],
		["Fighting_Idle", 0.24, 0.0, 0.1, 0.23]],
	"Technique_Cleave": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_B", 0.16, 0.265, 0.398, 0.15],
		["Sword_Regular_B", 0.13, 0.398, 0.473, 0.0], ["Sword_Regular_B", 0.16, 0.473, 0.61, 0.0],
		["Fighting_Idle", 0.37, 0.0, 0.12, 0.33]],
	"Technique_Flurry": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_A", 0.18, 0.365, 0.55, 0.12],
		["Sword_Regular_A", 0.10, 0.55, 0.65, 0.0], ["Fighting_Idle", 0.22, 0.0, 0.1, 0.20]],
	"Technique_Low_Cut": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_C", 0.12, 0.331, 0.37, 0.12],
		["Sword_Regular_C", 0.13, 0.37, 0.42, 0.0], ["Sword_Regular_C", 0.14, 0.42, 0.485, 0.0],
		["Fighting_Idle", 0.30, 0.0, 0.1, 0.27]],
	"Technique_Thrust": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Regular_C", 0.24, 0.68, 0.835, 0.12],
		["Sword_Regular_C", 0.16, 0.835, 0.955, 0.0], ["Fighting_Idle", 0.30, 0.0, 0.1, 0.27]],
	"Technique_Riposte": [["Fighting_Idle", 0.01, 0.0, 0.0],
		["Sword_Block", 0.11, 0.15, 0.65, 0.10],
		["Sword_Regular_A", 0.15, 0.425, 0.55, 0.13], ["Sword_Regular_A", 0.13, 0.55, 0.66, 0.0],
		["Fighting_Idle", 0.30, 0.0, 0.1, 0.27]],
	"Technique_Challenge": [["Angry", 0.85, 0.0, 1.0]],
	"Technique_Rally": [["Power_Up", 1.15, 0.0, 1.0]],
	"Technique_Breath": [["Tired_Hunched", 1.15, 0.0, 1.0]],
}

## The shields at socket 1:106..125 share one fighting grip. This normal
## is the thin axis of the shield in hand_l space, measured on the equipped
## meshes. The character faces +Z before its actor transform.
const SHIELD_CENTER := Vector3(0.008, 0.04, 0.10)
const SHIELD_NORMAL := Vector3(-0.77, 0.20, 0.605)

const Arm := preload("res://src/actors/action_arm.gd")
const Stance := preload("res://src/actors/action_stance.gd")

static func _rotation_tracks(clip: Animation, chain: Array) -> Dictionary:
	var tracks := {}
	for i in clip.get_track_count():
		if clip.track_get_type(i) == Animation.TYPE_ROTATION_3D:
			tracks[clip.track_get_path(i).get_concatenated_subnames()] = i
	if not tracks.has_all(chain): return {}
	var count := clip.track_get_key_count(tracks[chain.back()])
	for joint in chain:
		if clip.track_get_key_count(tracks[joint]) != count: return {}
	return tracks

# The jump and swing donors can omit the constant root until the
# importer fills it in after the recipes are baked.
static func _root(clip: Animation, tracks: Dictionary, at: float) -> Quaternion:
	return clip.rotation_track_interpolate(tracks.root, at) if tracks.has(&"root") else Stance.ROOT_REST

# Keep the elbow bent beside the ribs as the sword crosses the body.
# On the return cut, draw the off hand back and lift the blade over it.
# Work in skeleton space so turning the chest does not turn the shield
# through the lead knee. A bare hand uses the same counterbalance.
static func swing(clip: Animation, contact: float, backhand: bool) -> void:
	const TORSO := [&"pelvis", &"spine_01", &"spine_02", &"spine_03"]
	const OFF_ARM := [&"upperarm_l", &"lowerarm_l", &"hand_l"]
	var tracks := _rotation_tracks(clip, TORSO + OFF_ARM + [&"clavicle_l", &"clavicle_r", &"upperarm_r", &"hand_r"])
	if tracks.is_empty(): return
	var start := Quaternion.IDENTITY
	var guard: Array[Quaternion] = []
	for bone in OFF_ARM:
		guard.append(clip.track_get_key_value(tracks[bone], 0))
	for i in clip.track_get_key_count(tracks.hand_l):
		var at := clip.track_get_key_time(tracks.hand_l, i)
		var chest := _root(clip, tracks, at)
		for joint in TORSO:
			chest = (chest * clip.track_get_key_value(tracks[joint], i)).normalized()
		var left: Quaternion = (chest * clip.track_get_key_value(tracks.clavicle_l, i)).normalized()
		if i == 0: start = left
		var pull := smoothstep(0.14, contact + 0.07, at) * (1.0 - smoothstep(0.64, clip.length, at))
		var shoulder := Quaternion(Vector3.FORWARD, 0.22 * pull) * left
		if backhand:
			pull = smoothstep(0.0, 0.16, at) * (1.0 - smoothstep(0.25, contact + 0.14, at))
			var tuck := Vector3(0.25, 0.64, 0.0)
			shoulder = Quaternion(tuck.normalized(), tuck.length() * pull) * start.slerp(left, 0.5)
			var load := smoothstep(0.0, 0.15, at) * (1.0 - smoothstep(0.19, contact, at))
			var arc := Vector3(0.0, -0.41, 0.31)
			var right: Quaternion = (chest * clip.track_get_key_value(tracks.clavicle_r, i)).normalized()
			var lift := Quaternion(right.inverse() * arc.normalized(), arc.length() * load)
			var sword: Quaternion = clip.track_get_key_value(tracks.upperarm_r, i)
			clip.track_set_key_value(tracks.upperarm_r, i, (lift * sword).normalized())
		else:
			# Leave the point up through the draw and finish the roll at contact.
			var draw := smoothstep(0.01, 0.17, at) * (1.0 - smoothstep(0.20, contact, at))
			var wrist: Quaternion = clip.track_get_key_value(tracks.hand_r, i)
			clip.track_set_key_value(tracks.hand_r, i, (Quaternion(Vector3.UP, -0.52 * draw) * wrist).normalized())
		clip.track_set_key_value(tracks.upperarm_l, i, (left.inverse() * shoulder * guard[0]).normalized())
		clip.track_set_key_value(tracks.lowerarm_l, i, guard[1])
		clip.track_set_key_value(tracks.hand_l, i, guard[2])

# A sword sweep sends the shaft through the advancing knee. Pull the
# grip back outside the hip, then extend along the line of the spear.
static func thrust(clip: Animation, contact: float) -> void:
	const TORSO := [&"pelvis", &"spine_01", &"spine_02", &"spine_03", &"clavicle_r"]
	const ARM := [&"upperarm_r", &"lowerarm_r", &"hand_r"]
	var tracks := _rotation_tracks(clip, TORSO + ARM)
	if tracks.is_empty(): return
	for i in clip.track_get_key_count(tracks.hand_r):
		var at := clip.track_get_key_time(tracks.hand_r, i)
		var weight := smoothstep(0.0, 0.135, at) * (1.0 - smoothstep(contact + 0.17, clip.length - 0.035, at))
		if weight <= 0.0: continue
		var parent := _root(clip, tracks, at)
		for bone in TORSO:
			parent = (parent * clip.track_get_key_value(tracks[bone], i)).normalized()
		var reach := smoothstep(contact - 0.125, contact + 0.012, at) * (1.0 - smoothstep(contact + 0.045, contact + 0.24, at))
		var grip := Vector3(0.32, -0.55, -0.22).lerp(Vector3(0.12, -0.62, 0.76), reach)
		var pose := Arm.solve(parent, grip, -1.0, 0.0, Vector3(1, 0.46, -0.46))
		# Spear shafts run along hand-local +Z. Supinate the forearm
		# before bending the wrist to keep the point at torso height.
		var line := (parent * pose[0] * pose[1]).inverse() * Vector3(0.29, 0.19, 1.0).normalized()
		var roll := atan2(line.x, line.z)
		pose[1] *= Quaternion(Vector3.UP, roll * 0.78)
		pose[2] = Quaternion(Vector3.UP, roll * 0.22) * Quaternion(Vector3.RIGHT, -asin(clampf(line.y, -1.0, 1.0)))
		for j in ARM.size():
			var track: int = tracks[ARM[j]]
			var original: Quaternion = clip.track_get_key_value(track, i)
			clip.track_set_key_value(track, i, original.slerp(pose[j], weight).normalized())

static func orient_shield(clip: Animation, bash: bool) -> void:
	var chain := [&"pelvis", &"spine_01", &"spine_02", &"spine_03",
		&"clavicle_l", &"upperarm_l", &"lowerarm_l", &"hand_l"]
	var tracks := _rotation_tracks(clip, chain)
	if tracks.is_empty(): return
	var count := clip.track_get_key_count(tracks.hand_l)
	for i in count:
		var t := clip.track_get_key_time(tracks.hand_l, i)
		var weight := smoothstep(0.0, 0.16, t) * (1.0 - smoothstep(0.68, 0.90, t))
		var shove := 0.0
		if bash:
			weight = smoothstep(0.0, 0.14, t) * (1.0 - smoothstep(0.37, 0.56, t))
			shove = smoothstep(0.13, 0.30, t) * (1.0 - smoothstep(0.30, 0.48, t))
		if weight <= 0.0: continue
		# Roll the forearm with the grip, leaving only a small residual
		# for the wrist. Bake the correction once on the generated clip.
		var parent := _root(clip, tracks, t)
		for bone: StringName in chain:
			var track: int = tracks[bone]
			var q: Quaternion = clip.track_get_key_value(track, i)
			match bone:
				&"spine_01", &"spine_02":
					q = Quaternion(parent.inverse() * Vector3.RIGHT, shove * 0.16) * q
				&"upperarm_l":
					# Drive the elbow up and out, then extend the guard
					# along the line of the incoming blow.
					var axis := Vector3(-0.55, -0.22, 0.60).normalized()
					q = Quaternion(parent.inverse() * axis, 0.84 * shove) * q
				&"lowerarm_l":
					var roll := 0.71 * weight + 0.09 * shove if bash else 0.86 * weight
					q = Quaternion(Vector3.RIGHT, -0.38 * shove) * q * Quaternion(Vector3.UP, -roll)
				&"hand_l":
					var correction := Quaternion(q * SHIELD_NORMAL.normalized(), parent.inverse() * Vector3.BACK)
					q = Quaternion.IDENTITY.slerp(correction, weight) * q
			q = q.normalized()
			if bone in [&"spine_01", &"spine_02", &"upperarm_l", &"lowerarm_l", &"hand_l"]:
				clip.track_set_key_value(track, i, q)
			parent = (parent * q).normalized()
