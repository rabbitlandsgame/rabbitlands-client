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
