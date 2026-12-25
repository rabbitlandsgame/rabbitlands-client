extends RefCounted
## Bake weight shifts and short planted steps into a private strike.
## No limb solve is needed on each frame of a crowded fight.
const PAIRS := ["leg_b_r_03", "leg_a_l_03", "leg_b_l_03", "leg_a_r_03"]
const SHELLS := {
	"snapping_turtle": [298, .017, PAIRS],
	"dragon_turtle": [201, .016, PAIRS],
	"crystalback_tortoise": [618, .047, ["Bone_010", "Bone_017", "Bone_007", "Bone_013"]],
}
const STEPS := 6
const BEGIN := .03333333
const TRAVEL := .32
const SAMPLES := 120

# A pair of feet supports the shell while the opposite diagonal
# advances to its next contact. The next pair takes off only after
# touchdown. Retrace those contacts as the head returns to guard.
static func build(id: String, source: Animation, clip: Animation, rig: Skeleton3D, tracks: Dictionary) -> void:
	var parts: Array = SHELLS[id]
	var stride: float = .001 * parts[0] / STEPS
	var feet: Array = parts[2]
	var bones: Array[Vector3i] = []
	var bases: Array[Quaternion] = []
	for name: String in feet:
		var end := rig.find_bone(name)
		if end < 0:
			return
		var mid := rig.get_bone_parent(end)
		var top := rig.get_bone_parent(mid)
		if not tracks.has(name) or not tracks.has(rig.get_bone_name(mid)) or not tracks.has(rig.get_bone_name(top)):
			return
		bones.append(Vector3i(top, mid, end))
		var base := rig.get_bone_parent(top)
		bases.append(rig.get_bone_global_rest(base).basis.orthonormalized().get_rotation_quaternion())
	var root := clip.find_track(NodePath(clip.track_get_path(tracks[feet[0]]).get_concatenated_names()
			+ ":" + str(rig.get_bone_name(0))), Animation.TYPE_POSITION_3D)
	if root < 0:
		return
	# The source keys do not necessarily lie on this sampling grid.
	# Remove them only on the driven links, retaining the jaw clock.
	for i in [root] + tracks_for(rig, id, tracks):
		for index in range(clip.track_get_key_count(i) - 1, -1, -1):
			clip.track_remove_key(i, index)
	for i in SAMPLES + 1:
		var t := float(i) / SAMPLES
		var time := t * clip.length
		var beat := clampf((minf(t, 1.0 - t) - BEGIN) / TRAVEL, .0, 1.) * STEPS
		var position := source.position_track_interpolate(root, time)
		position.z += stride * beat
		clip.position_track_insert_key(root, time, position)
		for j in 4:
			var pair := j >> 1
			var last := floorf((beat - float(pair)) * .5) * 2. + pair
			var target := _landing(last)
			var start := _landing(last - 2.)
			var s := clampf(beat - last, .0, 1.)
			var z := stride * (beat - lerpf(start, target, smoothstep(.0, 1., s)))
			var y: float = -4.0 * s * (1. - s) * parts[1]
			plant(source, clip, rig, tracks, bones[j], time, bases[j], Vector3(0, y, z))

static func _landing(step: float) -> float:
	if step < .0:
		return .0
	return STEPS if step >= STEPS - 2 else step + 1.5

static func tracks_for(rig: Skeleton3D, id: String, tracks: Dictionary) -> Array:
	var result := []
	for name: String in SHELLS[id][2]:
		var bone := rig.find_bone(name)
		for i in 3:
			var key := rig.get_bone_name(bone)
			if tracks.has(key):
				result.append(tracks[key])
			bone = rig.get_bone_parent(bone)
	return result

# Fold back at the hock while keeping the toes in their original pose.
static func plant(source: Animation, clip: Animation, rig: Skeleton3D, tracks: Dictionary,
		leg: Vector3i, time: float, hips: Quaternion, shift: Vector3) -> void:
	var a: int = tracks[rig.get_bone_name(leg.x)]
	var b: int = tracks[rig.get_bone_name(leg.y)]
	var c: int = tracks[rig.get_bone_name(leg.z)]
	var upper := hips * source.rotation_track_interpolate(a, time)
	var lower := upper * source.rotation_track_interpolate(b, time)
	var toes := lower * source.rotation_track_interpolate(c, time)
	var first := upper * rig.get_bone_rest(leg.y).origin
	var last := lower * rig.get_bone_rest(leg.z).origin
	var rest := first + last
	var target := rest - shift
	var span := clampf(target.length(), absf(first.length() - last.length()) + .00001, first.length() + last.length())
	var along := (first.length_squared() - last.length_squared() + span * span) / (2.0 * span)
	var high := sqrt(maxf(.0, first.length_squared() - along * along))
	var pole := first.slide(rest.normalized()).normalized()
	pole = Quaternion(rest.normalized(), target.normalized()) * pole
	var knee := along * target.normalized() + high * pole
	upper = Quaternion(first.normalized(), knee.normalized()) * upper
	lower = Quaternion(last.normalized(), (target.normalized() * span - knee).normalized()) * lower
	clip.rotation_track_insert_key(a, time, (hips.inverse() * upper).normalized())
	clip.rotation_track_insert_key(b, time, (upper.inverse() * lower).normalized())
	clip.rotation_track_insert_key(c, time, (lower.inverse() * toes).normalized())
