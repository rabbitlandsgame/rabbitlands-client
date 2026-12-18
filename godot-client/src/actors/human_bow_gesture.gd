extends RefCounted
## Local rotations for the two-finger draw. Place the nock between the
## index and middle fingers, let the string angles widen and release the
## hook. The limb solver can then aim without twisting a wrist in its cuff.
const FRAMES := preload("res://src/actors/human_hand_frames.gd")
const DRAW := &"Combat_Bow_Draw"
const HOLD := &"Combat_Bow_Hold"
const RELEASE := &"Combat_Bow_Release"

## Rotation vectors about local X and Z in degrees at eighths of each
## action. Both curves meet at full draw. Roll comes from the forearm.
const DRAW_L := [
	Vector2(7, 14), Vector2(5, 15), Vector2(-2, 18), Vector2(-9, 17), Vector2(-17, 17),
	Vector2(-21, 14), Vector2(-24, 13), Vector2(-25, 13), Vector2(-25, 13),
]
const DRAW_R := [
	Vector2(42, -29), Vector2(42, -29), Vector2(39, -24), Vector2(26, -24), Vector2(-2, -23),
	Vector2(-10, -25), Vector2(-5, -24), Vector2(-2, -12), Vector2(-3, -7),
]
const ATTACK_L := [
	Vector2(-25, 13), Vector2(-25, 12), Vector2(-25, 12), Vector2(-25, 12), Vector2(-22, 14),
	Vector2(-13, 9), Vector2(6, -3), Vector2(25, -13), Vector2(34, -17),
]
const ATTACK_R := [
	Vector2(-3, -7), Vector2(-4, -2), Vector2(-5, 9), Vector2(-4, 13), Vector2(-1, 10),
	Vector2(-2, 11), Vector2(-2, 20), Vector2(3, 31), Vector2(8, 36),
]

## The draw begins with the same hook for the first quarter. The first
## six joints then flex as the hand moves to the cheek. Use the same
## left-hand coordinate system as the other grips, then mirror once.
const HOOK := [
	[
		Quaternion(0.4819704, 0.5174049, -0.2305668, 0.6684577),
		Quaternion(0.2487239, -0.0715835, -0.1324714, 0.9567986),
		Quaternion(0.4242332, -0.0732523, 0.0255725, 0.9022230),
		Quaternion(0.2877402, 0.6459173, -0.3318373, 0.6244041),
		Quaternion(0.7249957, 0.0234311, 0.0255337, 0.6878810),
		Quaternion(0.2501100, -0.0116193, 0.0403003, 0.9673086),
	],
	[
		Quaternion(0.3424825, 0.6186349, -0.1473840, 0.6915740),
		Quaternion(0.5538870, -0.1489944, -0.0269087, 0.8187098),
		Quaternion(0.2764015, -0.0653215, 0.0020663, 0.9588175),
		Quaternion(0.2707335, 0.6532281, -0.3263758, 0.6272761),
		Quaternion(0.7247635, 0.0297569, 0.0315355, 0.6876321),
		Quaternion(0.2501100, -0.0116193, 0.0403003, 0.9673086),
	],
	[
		Quaternion(0.2984946, 0.6410183, -0.1473841, 0.6915739),
		Quaternion(0.6220488, -0.1328566, -0.0118834, 0.7715330),
		Quaternion(0.2450918, -0.0511874, 0.0105346, 0.9680903),
		Quaternion(0.2592918, 0.6578536, -0.3042853, 0.6382844),
		Quaternion(0.7005433, 0.0226408, 0.0264568, 0.7127598),
		Quaternion(0.2754413, -0.0103882, 0.0316312, 0.9607412),
	],
	[
		Quaternion(0.3206840, 0.6302105, -0.1833764, 0.6829126),
		Quaternion(0.5699252, -0.1113609, -0.0125384, 0.8140189),
		Quaternion(0.2542374, -0.0484830, 0.0105105, 0.9658687),
		Quaternion(0.2650227, 0.6555658, -0.3208894, 0.6301004),
		Quaternion(0.6750213, 0.0277146, 0.0337761, 0.7365035),
		Quaternion(0.2586350, -0.0097544, 0.0317845, 0.9654028),
	],
	[
		Quaternion(0.3261714, 0.6273880, -0.1893288, 0.6812864),
		Quaternion(0.5128011, -0.1001991, -0.0131324, 0.8525390),
		Quaternion(0.3035468, -0.0578863, 0.0103491, 0.9510002),
		Quaternion(0.2877402, 0.6459173, -0.3426841, 0.6185176),
		Quaternion(0.6287904, 0.0258165, 0.0356019, 0.7763303),
		Quaternion(0.2501100, -0.0116193, 0.0403003, 0.9673086),
	],
	[
		Quaternion(0.2816125, 0.6486123, -0.1534136, 0.6902614),
		Quaternion(0.4840899, -0.0902106, -0.0058107, 0.8703363),
		Quaternion(0.3916904, -0.0746953, 0.0099799, 0.9170058),
		Quaternion(0.2820926, 0.6484036, -0.3372736, 0.6214845),
		Quaternion(0.5730933, 0.0235298, 0.0375256, 0.8182922),
		Quaternion(0.3334470, -0.0154909, 0.0392393, 0.9418245),
	],
	[
		Quaternion(0.2702498, 0.6534283, -0.1413435, 0.6928337),
		Quaternion(0.4539341, -0.0845910, -0.0059222, 0.8869910),
		Quaternion(0.4459540, -0.0850433, 0.0096969, 0.8909538),
		Quaternion(0.2707335, 0.6532281, -0.3263758, 0.6272761),
		Quaternion(0.5659292, 0.0232356, 0.0377534, 0.8232612),
		Quaternion(0.3579816, -0.0166307, 0.0388623, 0.9327713),
	],
]
const SUPPORT := [
	Quaternion(0.1042723, 0.6993788, -0.1772852, 0.6845192),
	Quaternion(0.3165664, 0.0216297, 0.0352734, 0.9476675),
	Quaternion(0.2419107, 0.0023085, 0.0208374, 0.9700720),
	Quaternion(0.0339679, 0.7062931, -0.1014229, 0.6997926),
	Quaternion(0.1727624, 0.0175174, -0.0050959, 0.9847946),
	Quaternion(0.2410574, 0.0204326, 0.0210226, 0.9700680),
]

static func fit(clip: Animation, name: StringName, wrist: int,
		rest: Quaternion, fingers: Array, left: bool) -> void:
	var curve := (ATTACK_L if left else ATTACK_R) if name == RELEASE else (DRAW_L if left else DRAW_R)
	for key: int in clip.track_get_key_count(wrist):
		var t := clip.track_get_key_time(wrist, key) / clip.length
		var position := 8.0 if name == HOLD else t * 8.0
		var i := mini(int(position), 7)
		var tilt := (curve[i] as Vector2).lerp(curve[i + 1], position - i)
		var axis := Vector3(tilt.x, 0, tilt.y)
		var pivot := Quaternion(axis.normalized(), deg_to_rad(axis.length()))
		clip.track_set_key_value(wrist, key, (pivot * rest).normalized())
	for digit: int in fingers.size():
		var track: int = fingers[digit]
		for key: int in clip.track_get_key_count(track):
			var t := clip.track_get_key_time(track, key) / clip.length
			# The bow hand also has a safe default when hand detail is
			# reduced. WeaponCarryPose selects the actual handle size.
			var pose: Quaternion = FRAMES.MALE_SLIM[digit]
			if not left:
				pose = FRAMES.mirror(_drawing_hand(name, t, digit))
			clip.track_set_key_value(track, key, pose.normalized())

static func _drawing_hand(name: StringName, t: float, digit: int) -> Quaternion:
	var q: Quaternion
	if digit < 6:
		var step := maxf(0.0, t * 8.0 - 2.0) if name == DRAW else 6.0
		var i := mini(int(step), 5)
		q = (HOOK[i][digit] as Quaternion).slerp(HOOK[i + 1][digit], step - i)
	elif digit < 12:
		q = SUPPORT[digit - 6]
	else:
		q = FRAMES.SOFT[digit]
	if name == RELEASE:
		q = q.slerp(FRAMES.OPEN[digit], smoothstep(0.0, 0.17, t))
		q = q.slerp(FRAMES.WALK[digit], smoothstep(0.21, 0.95, t))
	return q
