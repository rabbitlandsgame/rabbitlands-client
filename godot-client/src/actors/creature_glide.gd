extends RefCounted
## Movement through the air and water. Time comes from the existing
## release of the hands, fins, tentacles or wings. Distances are native
## millimetres. Keep the tail of a recovery free for a return to guard.
## The columns are departure / contact / release / return, followed by
## lateral bend, rise, forward travel and the depth of the wind-up.
const PATHS := {
	"walrus": [Vector4(.18, .435, .59, .945), Vector4(7, 0, 325, 22)],
	"cobra": [Vector4(.20, .35, .55, .82), Vector4(0, 0, 109, 0)],
	"slime": [Vector4(.32, .45, .51, .80), Vector4(0, 3, 143, 12)],
	"stalactite_maw": [Vector4(.30, .46, .59, .89), Vector4(0, 0, 225, 20)],
	"abyssal_armored_fish": [Vector4(.18, .45, .61, .92), Vector4(81, 105, 552, 55)],
	"giant_amber_moth": [Vector4(.19, .41, .625, .925), Vector4(-162, -113, 316, 35)],
	"cuttlefish": [Vector4(.17, .44, .66, .93), Vector4(-54, 48, 193, 24)],
	"caecilian": [Vector4(.20, .46, .625, .94), Vector4(19, 0, 112, 5)],
	"seahorse": [Vector4(.18, .445, .64, .94), Vector4(54, 70, 594, 28)],
	"nautilus": [Vector4(.24, .46, .63, .96), Vector4(-90, 41, 375, 46)],
	"amber_lantern_moth": [Vector4(.18, .40, .59, .88), Vector4(61, -78, 94, 11)],
	"merfolk": [Vector4(.13, .395, .57, .92), Vector4(32, 56, 201, 27)],
	"ember_leaf_spirit": [Vector4(.14, .325, .47, .80), Vector4(81, -51, 394, 72)],
	"living_spellbook": [Vector4(.20, .45, .61, .93), Vector4(-46, 63, 292, 31)],
	"floating_eye": [Vector4(.18, .45, .61, .95), Vector4(48, 41, 184, 38)],
	"giant_snail": [Vector4(.03, .48, .63, .99), Vector4(0, 0, 270, 0)],
}

static func build(id: String, player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary, paths: Array[NodePath]) -> void:
	if not PATHS.has(id):
		return
	# The large moth has a second, unused root from the export.
	if id == "cobra":
		paths = paths.filter(func(p: NodePath) -> bool: return p.get_subname(0) == &"root")
	if id == "giant_amber_moth":
		paths = paths.filter(func(p: NodePath) -> bool: return p.get_subname(0) == &"RL_Motion_Frame")
	if paths.size() != 1:
		return
	var name := resolver.clip_for_action(&"attack_primary")
	if not player.has_animation(name):
		return
	var owned := library.has_animation(&"attack_primary")
	var source := library.get_animation(&"attack_primary") if owned else player.get_animation(name)
	var clip := source.duplicate() as Animation
	var reset := player.get_animation(&"RESET")
	var path := paths[0]
	var position := _track(clip, path, Animation.TYPE_POSITION_3D)
	var original := source.find_track(path, Animation.TYPE_POSITION_3D)
	var neutral := reset.find_track(path, Animation.TYPE_POSITION_3D)
	var lean := id == "merfolk"
	var rotation := _track(clip, path, Animation.TYPE_ROTATION_3D) if lean else -1
	var base := reset.find_track(path, Animation.TYPE_ROTATION_3D)
	if neutral < 0 or (lean and base < 0):
		return
	var timing: Vector4 = PATHS[id][0]
	var motion: Vector4 = PATHS[id][1] * .001
	var linger := id == "ember_leaf_spirit" or lean
	if linger:
		_linger(source, clip, lean)
	if lean:
		_tail(clip, reset)
	var times := PackedFloat32Array()
	if original >= 0:
		for i in source.track_get_key_count(original):
			times.append(source.track_get_key_time(original, i))
	if times.size() < 3:
		var steps := maxi(1, roundi(clip.length * 30.0))
		for i in steps + 1:
			times.append(i * clip.length / steps)
	for at in times:
		var t := at / clip.length
		var start := smoothstep(timing.x, timing.y, t)
		var end := smoothstep(timing.z, timing.w, t)
		var reach := start - end
		var pull := smoothstep(.0, timing.x, t) * (1.0 - start)
		var swing := sin((start + end) * PI)
		var shift := Vector3(motion.x * swing, motion.y * reach, motion.z * reach - motion.w * pull)
		if id == "slime":
			shift.x += .078 * reach
		var pos: Vector3 = reset.track_get_key_value(neutral, 0)
		if original >= 0:
			var sample := _tide_time(t, lean) * clip.length if linger else at
			pos = source.position_track_interpolate(original, sample)
		if lean:
			# Lead the merfolk's hand with the shoulder. Keep the base of
			# the tail behind the hips throughout the forward thrust.
			# Clear the edge of the lower fin as it turns on its side.
			shift.y += .010 * smoothstep(.0, .069, t) * (1.0 - smoothstep(.922, 1.0, t))
			var centre := Vector3.UP * .27
			var pose: Quaternion = reset.track_get_key_value(base, 0)
			var turn := Quaternion(Vector3.RIGHT, .107 * reach - .063 * pull)
			pos = centre + turn * (pos - centre)
			clip.rotation_track_insert_key(rotation, at, (turn * pose).normalized())
		clip.position_track_insert_key(position, at, pos + shift)
	if id == "giant_snail":
		_crawl(clip, player, resolver, timing)
	if owned:
		library.remove_animation(&"attack_primary")
	library.add_animation(&"attack_primary", clip)

static func _track(clip: Animation, path: NodePath, type: Animation.TrackType) -> int:
	var track := clip.find_track(path, type)
	if track < 0:
		track = clip.add_track(type)
		clip.track_set_path(track, path)
	return track

# Give the leading hand time to land, using the original recovery
# holds. Keep the face, corrective shapes and torso on the same clock.
static func _tide_time(t: float, hand: bool) -> float:
	if hand:
		return t + .045 * smoothstep(.05, .30, t) - .135 * smoothstep(.325, .615, t) \
			+ .09 * smoothstep(.615, .95, t)
	return t + .04 * smoothstep(.05, .26, t) - .145 * smoothstep(.26, .52, t) \
		+ .105 * smoothstep(.52, .95, t)

static func _linger(source: Animation, clip: Animation, hand: bool) -> void:
	for track in source.get_track_count():
		for i in source.track_get_key_count(track):
			var t := source.track_get_key_time(track, i) / source.length
			var time := _tide_time(t, hand) * source.length
			match source.track_get_type(track):
				Animation.TYPE_ROTATION_3D:
					clip.track_set_key_value(track, i, source.rotation_track_interpolate(track, time))
				Animation.TYPE_POSITION_3D:
					clip.track_set_key_value(track, i, source.position_track_interpolate(track, time))
				Animation.TYPE_BLEND_SHAPE:
					clip.track_set_key_value(track, i, source.blend_shape_track_interpolate(track, time))

# Carry the propulsion wave down the merfolk's eight serial tail links.
# Preserve the first link's original counter-rotation and progressively
# increase the excursion towards the tip. Relax the fin after the hand.
static func _tail(clip: Animation, reset: Animation) -> void:
	for at in reset.get_track_count():
		if reset.track_get_type(at) != Animation.TYPE_ROTATION_3D:
			continue
		var path := reset.track_get_path(at)
		if path.get_subname_count() != 1 or not String(path.get_subname(0)).begins_with("tail_0"):
			continue
		var joint := String(path.get_subname(0)).get_slice("_", 1).to_int()
		if joint < 2 or joint > 8 or clip.find_track(path, Animation.TYPE_ROTATION_3D) >= 0:
			continue
		var rest: Quaternion = reset.track_get_key_value(at, 0)
		var track := _track(clip, path, Animation.TYPE_ROTATION_3D)
		var lag := float(joint - 2) / 6.0
		for i in 35:
			var t := float(i) / 34.0
			var beat := sin(TAU * (1.55 * t - .51 * lag))
			var wake := smoothstep(.0, .23, t) * (1.0 - smoothstep(.69, 1.0, t))
			var flick := Quaternion(Vector3.BACK, beat * (.072 + .115 * lag) * wake)
			var drive := Quaternion(Vector3.RIGHT, sin(TAU * (t - .32 * lag)) * .047 * wake)
			clip.rotation_track_insert_key(track, t * clip.length, (rest * flick * drive).normalized())

static func _crawl(clip: Animation, player: AnimationPlayer, resolver: AnimationResolver,
		timing: Vector4) -> void:
	var name := resolver.clip_for_action(&"walk")
	if not player.has_animation(name):
		return
	var gait := player.get_animation(name)
	var reset := player.get_animation(&"RESET")
	for track in gait.get_track_count():
		var path := gait.track_get_path(track)
		if gait.track_get_type(track) != Animation.TYPE_POSITION_3D or path.get_subname_count() != 1:
			continue
		if not String(path.get_subname(0)).begins_with("RL_Snail_Body_"):
			continue
		var neutral := reset.find_track(path, Animation.TYPE_POSITION_3D)
		if neutral < 0 or clip.find_track(path, Animation.TYPE_POSITION_3D) >= 0:
			continue
		var slot := _track(clip, path, Animation.TYPE_POSITION_3D)
		var home: Vector3 = reset.track_get_key_value(neutral, 0)
		for i in 55:
			var t := i / 54.0
			var out := smoothstep(timing.x, timing.y, t)
			var back := smoothstep(timing.z, timing.w, t)
			var weight := 4.0 * (out * (1.0 - out) + back * (1.0 - back))
			var phase := fposmod(1.8 * (out - back), 1.0)
			var point := gait.position_track_interpolate(track, phase * gait.length)
			clip.position_track_insert_key(slot, t * clip.length, home.lerp(point, weight))
