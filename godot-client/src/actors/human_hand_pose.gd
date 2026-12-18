extends RefCounted
## A relaxed fist for the free hand on a run. A held hand instead closes
## over its prop after the wrist settles into the carrying pose.
const FRAMES := preload("res://src/actors/human_hand_frames.gd")

static func pose_for(sex: String) -> Dictionary:
	if sex != "male" and sex != "female":
		return {}
	var fist := FRAMES.MALE_FIST if sex == "male" else FRAMES.FEMALE_FIST
	return FRAMES.pose(FRAMES.SOFT, fist, 0.82)

static func apply_to_clip(animation: Animation, sex: String) -> void:
	if animation == null:
		return
	var pose := pose_for(sex)
	for track: int in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := str(animation.track_get_path(track).get_concatenated_subnames()).get_slice(":", 0)
		if pose.has(bone):
			for key: int in animation.track_get_key_count(track):
				animation.track_set_key_value(track, key, pose[bone])

## Both hands guard the body. Only the leading fist tightens on the way
## into the strike, then relaxes before the next guard or walk transition.
static func unarmed(clip: Animation, profile: String, lead: String) -> void:
	var ready := FRAMES.MALE_GUARD if profile == "male" else FRAMES.FEMALE_GUARD
	var punch := FRAMES.MALE_STRIKE if profile == "male" else FRAMES.FEMALE_STRIKE
	var guard := FRAMES.pose(ready, punch, 0.0)
	var strike := FRAMES.finger_pose(ready, punch, Vector4.ONE, lead) if not lead.is_empty() else {}
	for track: int in clip.get_track_count():
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var joint := str(clip.track_get_path(track).get_concatenated_subnames())
		if not guard.has(joint):
			continue
		for key: int in clip.track_get_key_count(track):
			var rotation: Quaternion = guard[joint]
			if strike.has(joint):
				var t := clip.track_get_key_time(track, key) / clip.length
				var grip := smoothstep(.15, .34, t) * (1.0 - smoothstep(.62, .84, t))
				rotation = rotation.slerp(strike[joint], grip).normalized()
			clip.track_set_key_value(track, key, rotation)
