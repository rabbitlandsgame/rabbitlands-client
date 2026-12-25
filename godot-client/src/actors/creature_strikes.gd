extends RefCounted
## Attacks with a change of support or timing. Re-key the joints on a
## private copy so the complete pose is available for seeking and blends.
const Foothold := preload("res://src/actors/creature_foothold.gd")
const Heron := preload("res://src/actors/heron_strike.gd")
const SkeletonLunge := preload("res://src/actors/skeleton_lunge.gd")
const Vault := preload("res://src/actors/creature_vault.gd")
const Rake := preload("res://src/actors/creature_rake.gd")
const MODELS := ["tidal_claw_construct", "manticore", "gnoll", "skeleton", "spectral_forest_knight"]

static func supports(id: String) -> bool:
	return id in MODELS or id in GESTURES or id in Rake.SWEEPS or id in Heron.PECK or id in Foothold.SHELLS \
		or id in Vault.TUCK or id in Vault.REACH

const CLAW := [&"Bone_024", &"Bone_023", &"Bone_022", &"Bone_021", &"Bone_020", &"Bone_019"]
# Normalized time out of 120, then cumulative pitch in degrees from
# the shoulder to the fingers. Unfold the elbow before dropping the
# wrist. Leave the five supporting legs and their contact keys alone.
const REACH := [
	[0, 0, 0, 0, 0, 0, 0],
	[14, 0, 0, 0, 0, 0, 0],
	[36, -4, 26, -20, -22, -8, -3],
	[44, -9, 29, -17, -34, -10, -4],
	[48, -22, 26, -7, -45, -8, 0],
	[50, -31, 21, 9, -44, -1, 10],
	[53, -47, 15, 45, -13, 26, 38],
	[56, -51, 10, 51, 4, 36, 45],
	[66, -49, 11, 52, 5, 36, 46],
	[75, -44, 10, 49, 7, 33, 38],
	[88, -25, 8, 22, 13, 18, 16],
	[106, 0, 0, 0, 0, 0, 0],
	[120, 0, 0, 0, 0, 0, 0],
]

static func build(id: String, player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary, skeleton: Skeleton3D) -> void:
	if not supports(id) or skeleton == null:
		return
	var original := resolver.clip_for_action(&"attack_primary")
	if not player.has_animation(original):
		return
	var source := player.get_animation(original)
	var owned := library.has_animation(&"attack_primary")
	var clip := library.get_animation(&"attack_primary") if owned else source.duplicate() as Animation
	var tracks := {}
	var base := ""
	for index in source.get_track_count():
		if source.track_get_type(index) != Animation.TYPE_ROTATION_3D:
			continue
		var path := source.track_get_path(index)
		if path.get_subname_count() == 1:
			tracks[path.get_subname(0)] = index
			base = path.get_concatenated_names()
	if id in GESTURES:
		_gesture(id, source, clip, skeleton, tracks, base)
	elif id in Vault.TUCK or id in Vault.REACH:
		Vault.build(id, source, clip, skeleton, tracks, base)
		if id in Vault.REACH:
			_hold(clip, .29, .34, .13)
	elif id == "tidal_claw_construct":
		for joint: StringName in CLAW:
			if not tracks.has(joint) or skeleton.find_bone(joint) < 0:
				return
		_slam(source, clip, skeleton, tracks)
	elif id == "skeleton":
		SkeletonLunge.build(source, clip, tracks)
		_hold(clip, .366, .45, .15)
	elif id in Foothold.SHELLS:
		Foothold.build(id, source, clip, skeleton, tracks)
	elif id in Heron.PECK:
		Heron.build(id, source, clip, skeleton, tracks)
	elif id in Rake.SWEEPS:
		Rake.build(id, source, clip, skeleton, tracks)
	elif id == "spectral_forest_knight":
		_sword(source, clip, skeleton, tracks)
	elif id == "gnoll":
		_rake(source, clip, skeleton, tracks)
	else:
		if not tracks.has(&"root"):
			return
		_spin(clip, skeleton, tracks[&"root"], base)
	if not owned:
		library.add_animation(&"attack_primary", clip)

# The spectral knight's original downward cut and rising return pass
# outside the target. Bring the shoulder across first and turn the wrist
# through the bottom of the arc. The sword stays in its hand socket.
static func _sword(source: Animation, clip: Animation, rig: Skeleton3D, tracks: Dictionary) -> void:
	var arm := [&"Bone_028", &"Bone_027", &"Bone_026"]
	for joint: StringName in arm:
		if not tracks.has(joint) or rig.find_bone(joint) < 0:
			return
	var chain := PackedInt32Array()
	var parent := rig.get_bone_parent(rig.find_bone(arm[0]))
	while parent >= 0:
		chain.append(parent)
		parent = rig.get_bone_parent(parent)
	chain.reverse()
	for key in source.track_get_key_count(tracks[arm[0]]):
		var at := source.track_get_key_time(tracks[arm[0]], key)
		var t := 120.0 * at / source.length
		var angles := Vector3(
			13. * (smoothstep(34., 55., t) - smoothstep(76., 106., t)),
			13. * (smoothstep(42., 56., t) - smoothstep(73., 97., t)),
			6. * (smoothstep(44., 55., t) - smoothstep(62., 81., t))
				+ 20. * (smoothstep(50., 57., t) - smoothstep(58., 67., t)))
		if angles == Vector3.ZERO:
			continue
		var frame := Quaternion.IDENTITY
		for bone in chain:
			var name := rig.get_bone_name(bone)
			var pose := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
			if tracks.has(name):
				pose = source.rotation_track_interpolate(tracks[name], at)
			frame = (frame * pose).normalized()
		for i in arm.size():
			var track: int = tracks[arm[i]]
			var pose := source.rotation_track_interpolate(track, at)
			var turn := Quaternion((frame.inverse() * Vector3.UP).normalized(), deg_to_rad(angles[i]))
			clip.rotation_track_insert_key(track, at, (turn * pose).normalized())
			frame = (frame * pose).normalized()

# The gnoll pivots from a wide guard. Advance the shoulder first and
# lift the forearm through the sweep, so the knuckles take the contact
# ahead of its long snout. Keep all leg keys on the same clock.
static func _rake(source: Animation, clip: Animation, rig: Skeleton3D, tracks: Dictionary) -> void:
	for name: StringName in [&"root", &"spine_01", &"spine_02", &"arm_1_r_01"]:
		if not tracks.has(name):
			return
	var hips := rig.find_bone(&"hips")
	if hips < 0:
		return
	var lean := rig.get_bone_rest(hips).basis.get_rotation_quaternion()
	var body: int = tracks[&"spine_01"]
	var arm: int = tracks[&"arm_1_r_01"]
	for key in source.track_get_key_count(body):
		var time := source.track_get_key_time(body, key)
		var t := 120.0 * time / source.length
		var drive := smoothstep(13.0, 31.0, t) - smoothstep(34.0, 53.0, t)
		var raise := smoothstep(20.0, 32.0, t) - smoothstep(35.0, 55.0, t)
		var parent := source.rotation_track_interpolate(tracks[&"root"], time) * lean
		var pose := source.rotation_track_interpolate(body, time)
		var twist := Quaternion(parent.inverse() * Vector3.UP, deg_to_rad(14.0 * drive))
		pose = (twist * pose).normalized()
		clip.rotation_track_insert_key(body, time, pose)
		parent = (parent * pose * source.rotation_track_interpolate(tracks[&"spine_02"], time)).normalized()
		var reach := Quaternion(Vector3.UP, deg_to_rad(8.0 * raise)) * Quaternion(Vector3.LEFT, deg_to_rad(22.0 * raise))
		var lifted := parent.inverse() * reach * parent * source.rotation_track_interpolate(arm, time)
		clip.rotation_track_insert_key(arm, time, lifted.normalized())
	_hold(clip, .251, .283, .118)

static func _hold(clip: Animation, start: float, peak: float, length: float) -> void:
	# Carry the sweep through a full beat at contact before pulling back. Move
	# later keys first so no new key displaces a neighbour.
	for track in clip.get_track_count():
		for key in range(clip.track_get_key_count(track) - 2, 0, -1):
			var t := clip.track_get_key_time(track, key) / clip.length
			var delay := length * smoothstep(start, peak, t) * (1.0 - smoothstep(peak + .047, .9, t))
			clip.track_set_key_time(track, key, (t + delay) * clip.length)

static func _slam(source: Animation, clip: Animation, skeleton: Skeleton3D, tracks: Dictionary) -> void:
	var base := skeleton.find_bone(&"Bone_001")
	if base < 0 or not tracks.has(&"Bone_000"):
		return
	var root: int = tracks[&"Bone_000"]
	var support := skeleton.get_bone_rest(base).basis.get_rotation_quaternion()
	var axis := Vector3.LEFT
	var frame := 1
	# Each pitch is relative to the native world pose, independent of
	# the angle already applied on the previous segment. The local X axis
	# of this model points left when the creature faces its target.
	for key in source.track_get_key_count(root):
		var time := source.track_get_key_time(root, key)
		var t := 120.0 * time / source.length
		while frame < REACH.size() - 1 and t > REACH[frame][0]:
			frame += 1
		var a: Array = REACH[frame - 1]
		var b: Array = REACH[frame]
		var w := inverse_lerp(a[0], b[0], t)
		var parent: Quaternion = source.track_get_key_value(root, key) * support
		var last := 0.0
		for segment in CLAW.size():
			var angle := lerpf(a[segment + 1], b[segment + 1], w)
			var track: int = tracks[CLAW[segment]]
			var pose := source.rotation_track_interpolate(track, time)
			var turn := Quaternion(parent.inverse() * axis, deg_to_rad(angle - last))
			clip.rotation_track_insert_key(track, time, (turn * pose).normalized())
			parent = (parent * pose).normalized()
			last = angle

static func _spin(clip: Animation, skeleton: Skeleton3D, rotation: int, path: String) -> void:
	var at := clip.find_track(clip.track_get_path(rotation), Animation.TYPE_POSITION_3D)
	if at < 0:
		return
	var start: Vector3 = clip.track_get_key_value(at, 0)
	var orientation: Quaternion = clip.track_get_key_value(rotation, 0)
	# Plant twice. The stinger crosses the target while the animal holds
	# its side-on stance. Turn out and back only while the paws are clear.
	for key in clip.track_get_key_count(at):
		var time := clip.track_get_key_time(at, key)
		var t := time / clip.length
		var out := clampf((t - .035) / .345, 0.0, 1.0)
		var back := clampf((t - .64) / .33, 0.0, 1.0)
		var stay := smoothstep(.0, 1.0, out) - smoothstep(.0, 1.0, back)
		var lift := .36 * (out * (1.0 - out) + back * (1.0 - back))
		var origin := start + Vector3(.093 * stay, lift, .405 * stay)
		var turn := Quaternion(Vector3.UP, deg_to_rad(120.0 * stay))
		var bank := Quaternion(Vector3.BACK, .85 * (out * (1.0 - out) - back * (1.0 - back)))
		clip.track_set_key_value(at, key, origin)
		clip.rotation_track_insert_key(rotation, time, (turn * bank * orientation).normalized())
	for side: String in ["l", "r"]:
		_tuck(clip, skeleton, path, "leg_a_" + side, 5.0, -3.0)
		_tuck(clip, skeleton, path, "leg_b_" + side, -1.0, -9.5)

static func _tuck(clip: Animation, skeleton: Skeleton3D, path: String, leg: String,
		upper: float, lower: float) -> void:
	for link in 2:
		var joint := leg + ("_01" if link == 0 else "_02")
		var at := NodePath(path + ":" + joint)
		var bone := skeleton.find_bone(joint)
		if bone < 0 or clip.find_track(at, Animation.TYPE_ROTATION_3D) >= 0:
			continue
		var track := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(track, at)
		var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
		var parent := skeleton.get_bone_parent(bone)
		var frame := skeleton.get_bone_global_rest(parent).basis.orthonormalized()
		var axis := frame.transposed() * Vector3.LEFT
		var angle := deg_to_rad(upper if link == 0 else lower)
		for t: float in [0.0, .046, .172, .221, .34, .637, .78, .816, .947, 1.0]:
			var tuck := 1.0 if (t >= .172 and t <= .221) or (t >= .78 and t <= .816) else .0
			var turn := Quaternion(axis, angle * tuck)
			clip.rotation_track_insert_key(track, clip.length * t, (turn * rest).normalized())

# Each row gives a joint, the four times of the gesture, and its rotation
# in the model's axes, in degrees. The limbs keep the original stroke.
const GESTURES := {
	"cobra": [
		[&"neck_02", Vector4(.22, .34, .50, .74), Vector3(1, 1, 0)],
		[&"neck_03", Vector4(.23, .36, .47, .68), Vector3(13, 2, 0)],
		[&"head_neck", Vector4(.26, .38, .42, .55), Vector3(8, 0, 0)],
	],
	"walrus": [
		[&"RL_fore_left_socket", Vector4(.04, .16, .20, .36), Vector3(-23, 0, 11)],
		[&"RL_fore_right_socket", Vector4(.06, .18, .22, .38), Vector3(-23, 0, -11)],
		[&"RL_fore_left_socket", Vector4(.54, .66, .72, .93), Vector3(-18, 0, 8)],
		[&"RL_fore_right_socket", Vector4(.56, .68, .74, .95), Vector3(-18, 0, -8)],
		[&"RL_Physical_Neck", Vector4(.16, .37, .41, .56), Vector3(8, 0, 0)],
		[&"RL_Physical_Skull", Vector4(.37, .47, .53, .73), Vector3(-17, -3, 0)],
	],
	"burrowing_landshark": [
		[&"head", Vector4(.30, .43, .50, .7), Vector3(17, 1, 0)],
		[&"tail_02", Vector4(.30, .48, .66, .84), Vector3(9, -5, 0)],
	],
	"crawling_hand": [
		[&"finger_2_01", Vector4(.32, .45, .56, .75), Vector3(1, 10, 0)],
		[&"finger_3_01", Vector4(.34, .46, .54, .73), Vector3(1, -10, 0)],
		[&"thumb_01", Vector4(.29, .43, .51, .68), Vector3(-10, 8, 0)],
	],
	"slime": [
		[&"arm_1_r_01", Vector4(.32, .46, .5, .69), Vector3(-4, -6, 0)],
		[&"arm_1_l_01", Vector4(.36, .52, .61, .77), Vector3(13, 2, 0)],
	],
	"stalactite_maw": [
		[&"tentacle_04_03", Vector4(.33, .48, .53, .7), Vector3(10, 0, 0)],
		[&"tentacle_04_04", Vector4(.4, .5, .55, .72), Vector3(8, 0, 0)],
	],
}

static func _gesture(id: String, source: Animation, clip: Animation, rig: Skeleton3D,
		tracks: Dictionary, base: String) -> void:
	for row: Array in GESTURES[id]:
		var joint: StringName = row[0]
		var index := rig.find_bone(joint)
		if index < 0:
			continue
		var keys: Vector4 = row[1]
		var angles: Vector3 = row[2] * (PI / 180.0)
		var path := NodePath(base + ":" + joint)
		var track := clip.find_track(path, Animation.TYPE_ROTATION_3D)
		var chain := PackedInt32Array()
		var parent := rig.get_bone_parent(index)
		while parent >= 0:
			chain.append(parent)
			parent = rig.get_bone_parent(parent)
		chain.reverse()
		if track < 0:
			track = clip.add_track(Animation.TYPE_ROTATION_3D)
			clip.track_set_path(track, path)
			var rest := rig.get_bone_rest(index).basis.get_rotation_quaternion()
			var samples := ceili(60.0 * clip.length)
			for i in samples + 1:
				clip.rotation_track_insert_key(track, i * clip.length / samples, rest)
		for i in clip.track_get_key_count(track):
			var at := clip.track_get_key_time(track, i)
			var t := at / clip.length
			var amount := smoothstep(keys.x, keys.y, t) - smoothstep(keys.z, keys.w, t)
			if amount <= 0.0:
				continue
			var frame := Quaternion.IDENTITY
			for bone in chain:
				var name := rig.get_bone_name(bone)
				var parent_pose := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
				if tracks.has(name):
					parent_pose = source.rotation_track_interpolate(tracks[name], at)
				frame = (frame * parent_pose).normalized()
			var local: Quaternion = clip.track_get_key_value(track, i)
			var turn := frame.inverse() * Quaternion.from_euler(angles * amount) * frame
			clip.track_set_key_value(track, i, (turn * local).normalized())
