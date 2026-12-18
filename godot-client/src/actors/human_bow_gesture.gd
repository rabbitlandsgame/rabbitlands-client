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
	Vector2(22, 12), Vector2(19, 13), Vector2(5, 16), Vector2(-9, 17), Vector2(-15, 17),
	Vector2(-15, 14), Vector2(-13, 13), Vector2(-11, 13), Vector2(-11, 13),
]
const DRAW_R := [
	Vector2(11, -41.5), Vector2(10.5, -41.5), Vector2(4, -37), Vector2(1, -37), Vector2(-13, -36),
	Vector2(-14, -31.5), Vector2(-8, -24), Vector2(-4.5, -13.5), Vector2(-4.5, -9.5),
]
const ATTACK_L := [
	Vector2(-11, 13), Vector2(-11, 12), Vector2(-11, 12), Vector2(-11, 12), Vector2(-13, 14),
	Vector2(-13, 9), Vector2(6, -3), Vector2(25, -13), Vector2(34, -17),
]
const ATTACK_R := [
	Vector2(-4.5, -9.5), Vector2(-4, -2), Vector2(-5, 9), Vector2(-4, 13), Vector2(-1, 10),
	Vector2(-2, 11), Vector2(-2, 20), Vector2(3, 31), Vector2(8, 36),
]

## The draw begins with the same hook for the first quarter. The first
## six joints then flex as the hand moves to the cheek. Use the same
## left-hand coordinate system as the other grips, then mirror once.
const HOOK := [
	[
		Quaternion(0.4774369, 0.5215911, -0.2247247, 0.6704443),
		Quaternion(0.2487239, -0.0715835, -0.1324714, 0.9567986),
		Quaternion(0.4242332, -0.0732523, 0.0255725, 0.9022230),
		Quaternion(0.2535412, 0.6600912, -0.2987037, 0.6409154),
		Quaternion(0.7249957, 0.0234311, 0.0255337, 0.6878810),
		Quaternion(0.2501100, -0.0116193, 0.0403003, 0.9673086),
	],
	[
		Quaternion(0.3151721, 0.6329850, -0.1170777, 0.6973446),
		Quaternion(0.5538870, -0.1489944, -0.0269087, 0.8187098),
		Quaternion(0.2764015, -0.0653215, 0.0020663, 0.9588175),
		Quaternion(0.2535412, 0.6600912, -0.3098438, 0.6356047),
		Quaternion(0.7247635, 0.0297569, 0.0315355, 0.6876321),
		Quaternion(0.2501100, -0.0116193, 0.0403003, 0.9673086),
	],
	[
		Quaternion(0.2645372, 0.6557618, -0.1109879, 0.6983396),
		Quaternion(0.6220488, -0.1328566, -0.0118834, 0.7715330),
		Quaternion(0.2450918, -0.0511874, 0.0105346, 0.9680903),
		Quaternion(0.2564189, 0.6589787, -0.3014974, 0.6396060),
		Quaternion(0.7005433, 0.0226408, 0.0264568, 0.7127598),
		Quaternion(0.2754413, -0.0103882, 0.0316312, 0.9607412),
	],
	[
		Quaternion(0.3040771, 0.6383891, -0.1654370, 0.6874788),
		Quaternion(0.5699252, -0.1113609, -0.0125384, 0.8140189),
		Quaternion(0.2542374, -0.0484830, 0.0105105, 0.9658687),
		Quaternion(0.2650227, 0.6555658, -0.3208894, 0.6301004),
		Quaternion(0.6750213, 0.0277146, 0.0337761, 0.7365035),
		Quaternion(0.2586350, -0.0097544, 0.0317845, 0.9654028),
	],
	[
		Quaternion(0.2787797, 0.6498349, -0.1383191, 0.6934438),
		Quaternion(0.5128011, -0.1001991, -0.0131324, 0.8525390),
		Quaternion(0.3035468, -0.0578863, 0.0103491, 0.9510002),
		Quaternion(0.2650227, 0.6555658, -0.3208894, 0.6301003),
		Quaternion(0.6287904, 0.0258165, 0.0356019, 0.7763303),
		Quaternion(0.2501100, -0.0116193, 0.0403003, 0.9673086),
	],
	[
		Quaternion(0.1945424, 0.6798211, -0.0620039, 0.7043806),
		Quaternion(0.4840899, -0.0902106, -0.0058107, 0.8703363),
		Quaternion(0.3916904, -0.0746953, 0.0099799, 0.9170058),
		Quaternion(0.2390810, 0.6654651, -0.2959045, 0.6422126),
		Quaternion(0.5730933, 0.0235298, 0.0375256, 0.8182923),
		Quaternion(0.3334470, -0.0154909, 0.0392393, 0.9418245),
	],
	[
		Quaternion(0.1647039, 0.6876599, -0.0312203, 0.7064148),
		Quaternion(0.4539341, -0.0845910, -0.0059222, 0.8869910),
		Quaternion(0.4459540, -0.0850433, 0.0096969, 0.8909538),
		Quaternion(0.2186472, 0.6724559, -0.2761542, 0.6509496),
		Quaternion(0.5659292, 0.0232356, 0.0377534, 0.8232612),
		Quaternion(0.3579816, -0.0166307, 0.0388623, 0.9327713),
	],
]
const SUPPORT := [
	Quaternion(-0.0002478, 0.7071092, -0.0741595, 0.7032048),
	Quaternion(0.4296984, 0.0257672, 0.0323745, 0.9020240),
	Quaternion(0.3089902, 0.0037564, 0.0206256, 0.9508341),
	Quaternion(-0.0400459, 0.7059745, -0.0277190, 0.7065606),
	Quaternion(0.4686251, 0.0150853, -0.0102597, 0.8832088),
	Quaternion(0.4058457, 0.0237727, 0.0171551, 0.9134713),
	Quaternion(0.3040644, 0.9260947, 0.2152370, 0.0597197),
	Quaternion(0.4492035, 0.0135378, 0.1123862, 0.8862292),
	Quaternion(0.3463878, -0.2260652, -0.2424120, 0.8775799),
]

static func wrist_pose(name: StringName, left: bool, t: float, rest: Quaternion) -> Quaternion:
	var curve := (ATTACK_L if left else ATTACK_R) if name == RELEASE else (DRAW_L if left else DRAW_R)
	var position := 8.0 if name == HOLD else t * 8.0
	var i := mini(int(position), 7)
	var tilt := (curve[i] as Vector2).lerp(curve[i + 1], position - i)
	var axis := Vector3(tilt.x, 0, tilt.y)
	var pivot := Quaternion(axis.normalized(), deg_to_rad(axis.length()))
	return (pivot * rest).normalized()


static func hook(t: float, digit: int) -> Quaternion:
	return FRAMES.mirror(_drawing_hand(DRAW, t, digit))


static func fit(clip: Animation, name: StringName, wrist: int,
		rest: Quaternion, fingers: Array, left: bool) -> void:
	for key: int in clip.track_get_key_count(wrist):
		var t := clip.track_get_key_time(wrist, key) / clip.length
		clip.track_set_key_value(wrist, key, wrist_pose(name, left, t, rest))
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
	else:
		q = SUPPORT[digit - 6]
	if name == RELEASE:
		q = q.slerp(FRAMES.OPEN[digit], smoothstep(0.0, 0.17, t))
		q = q.slerp(FRAMES.WALK[digit], smoothstep(0.21, 0.95, t))
	return q
