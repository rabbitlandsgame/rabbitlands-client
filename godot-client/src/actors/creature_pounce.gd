extends RefCounted
## Extend an in-place strike only between the paired support phases.
## Each clip already has its own compression, foreleg release and recoil.
## Carry the body forward over that release and back on a second, smaller
## bound. This moves the rendered skeleton only. World coordinates, attack
## clocks, original clips, the opening stance and the last hold are intact.
##
## Time is normalized to 120. Each entry gives the two takeoff/touchdown
## pairs, then lateral and forward travel and the two additional lifts, in
## native millimetres. The measured departure height is already in the clip.
const BOUNDS := {
	"burrowing_landshark": [Vector4i(33, 52, 80, 102), Vector4i(-5, 258, 51, 37)],
	"crawling_hand": [Vector4i(38, 56, 78, 96), Vector4i(0, 204, 71, 34)],
	"puma": [Vector4i(30, 48, 85, 100), Vector4i(-46, 66, 2, 21)],
	"cockatrice": [Vector4i(32, 50, 83, 104), Vector4i(0, 254, 49, 32)],
	"qilin": [Vector4i(31, 50, 82, 104), Vector4i(-7, 181, 42, 26)],
	"peryton": [Vector4i(30, 50, 81, 104), Vector4i(-6, 165, 49, 25)],
	"iron_eater": [Vector4i(30, 49, 82, 104), Vector4i(44, 159, 36, 28)],
	"tapir": [Vector4i(27, 45, 81, 101), Vector4i(0, 301, 71, 60)],
	"orangutan": [Vector4i(26, 50, 80, 104), Vector4i(88, 240, 52, 46)],
	"baboon": [Vector4i(27, 50, 82, 103), Vector4i(48, 228, 63, 52)],
	"donkey": [Vector4i(15, 33, 83, 103), Vector4i(0, 267, 60, 63)],
	"zebra": [Vector4i(15, 33, 82, 104), Vector4i(0, 250, 54, 56)],
	"sunmane_foal_dun": [Vector4i(32, 55, 81, 104), Vector4i(0, 498, 138, 128)],
	"sunmane_foal_grey": [Vector4i(31, 55, 81, 104), Vector4i(0, 428, 126, 114)],
	"hippopotamus": [Vector4i(20, 44, 75, 99), Vector4i(-29, 145, 29, 30)],
	"swan": [Vector4i(19, 40, 74, 94), Vector4i(0, 209, 66, 61)],
	"berry_bramble_boar": [Vector4i(22, 39, 73, 89), Vector4i(0, 372, 83, 63)],
	"mossback_boar": [Vector4i(22, 38, 72, 89), Vector4i(0, 342, 82, 66)],
	"brambleback_boar": [Vector4i(23, 38, 73, 88), Vector4i(0, 279, 70, 58)],
	"autumn_bramble_boar": [Vector4i(24, 37, 74, 87), Vector4i(0, 248, 53, 46)],
	"moss_horn_ram": [Vector4i(21, 38, 75, 90), Vector4i(0, 298, 94, 73)],
	"moonlit_unicorn": [Vector4i(44, 58, 83, 98), Vector4i(0, 136, 35, 31)],
	"moor_pony": [Vector4i(38, 58, 80, 98), Vector4i(0, 335, 90, 78)],
	"coal_kobold": [Vector4i(16, 35, 55, 73), Vector4i(0, 544, 112, 99)],
	"gremlin": [Vector4i(6, 22, 63, 81), Vector4i(0, 233, 47, 51)],
	"imp": [Vector4i(5, 37, 75, 104), Vector4i(0, 206, 66, 53)],
	"plains_griffin": [Vector4i(20, 45, 79, 103), Vector4i(-153, 599, 238, 217)],
	"saltmarsh_crocodile": [Vector4i(4, 41, 68, 116), Vector4i(0, 1047, 0, 0)],
	"rabbit": [Vector4i(30, 53, 79, 100), Vector4i(0, 566, 9, 66)],
	"river_otter": [Vector4i(29, 44, 73, 89), Vector4i(105, 1591, 143, 156)],
	"red_fox": [Vector4i(65, 80, 96, 109), Vector4i(68, 1808, 127, 113)],
	"jackalope": [Vector4i(30, 51, 80, 97), Vector4i(-60, 139, 3, 14)],
	"dire_wolf": [Vector4i(65, 78, 96, 109), Vector4i(0, 493, 45, 58)],
	"briarhide_wolf": [Vector4i(66, 79, 96, 109), Vector4i(0, 757, 51, 79)],
	"crystal_dire_wolf": [Vector4i(62, 78, 95, 109), Vector4i(-297, 571, 24, 62)],
	"moorland_dire_wolf": [Vector4i(65, 78, 96, 109), Vector4i(0, 517, 43, 55)],
	"mossbound_hound": [Vector4i(68, 80, 96, 109), Vector4i(0, 220, 28, 46)],
	"moss_armored_hound": [Vector4i(65, 79, 96, 109), Vector4i(0, 814, 70, 76)],
	"thornhide_wolf": [Vector4i(66, 79, 95, 109), Vector4i(0, 733, 66, 91)],
	"thornbark_wolf": [Vector4i(68, 79, 96, 109), Vector4i(0, 659, 49, 83)],
	"riverglass_otter": [Vector4i(30, 46, 74, 91), Vector4i(0, 843, 122, 129)],
	"stoat": [Vector4i(27, 45, 72, 92), Vector4i(-35, 905, 112, 119)],
	"mongoose": [Vector4i(26, 45, 73, 92), Vector4i(0, 796, 84, 97)],
	"opossum": [Vector4i(23, 47, 68, 94), Vector4i(0, 889, 120, 99)],
	"platypus": [Vector4i(28, 47, 79, 98), Vector4i(0, 793, 80, 73)],
	"beaver": [Vector4i(30, 46, 71, 89), Vector4i(18, 617, 57, 47)],
	"shrew": [Vector4i(28, 47, 70, 88), Vector4i(0, 659, 69, 76)],
	"squirrel": [Vector4i(26, 49, 68, 95), Vector4i(-64, 682, 143, 176)],
	"hedgehog": [Vector4i(36, 56, 73, 94), Vector4i(0, 625, 64, 68)],
	"dormouse": [Vector4i(24, 44, 72, 95), Vector4i(0, 662, 120, 132)],
	"giant_mole": [Vector4i(35, 52, 74, 91), Vector4i(0, 949, 143, 88)],
	"wombat": [Vector4i(30, 47, 75, 90), Vector4i(0, 303, 36, 36)],
	"gecko": [Vector4i(29, 45, 64, 85), Vector4i(0, 689, 44, 74)],
	"nightweave_spider": [Vector4i(15, 41, 66, 97), Vector4i(-92, 1596, 357, 262)],
	"crystal_cave_spider": [Vector4i(16, 39, 65, 90), Vector4i(-187, 1286, 161, 170)],
	"amethyst_scorpion": [Vector4i(23, 43, 72, 92), Vector4i(0, 1125, 118, 121)],
	"turkey": [Vector4i(14, 39, 61, 90), Vector4i(0, 577, 136, 109)],
	"magpie": [Vector4i(7, 39, 57, 94), Vector4i(0, 416, 169, 207)],
	"mallard_duck": [Vector4i(14, 39, 70, 95), Vector4i(0, 508, 90, 88)],
	"goose": [Vector4i(19, 40, 69, 92), Vector4i(0, 450, 74, 75)],
	"leafwing_owl": [Vector4i(7, 52, 56, 107), Vector4i(0, 646, -70, 90)],
	"amberwood_owl": [Vector4i(7, 52, 56, 107), Vector4i(0, 580, -92, 121)],
	"kangaroo": [Vector4i(3, 24, 83, 110), Vector4i(108, 242, 46, 72)],
	"skunk": [Vector4i(9, 35, 75, 103), Vector4i(-66, 771, 186, 203)],
	"chameleon": [Vector4i(27, 46, 70, 93), Vector4i(-11, 608, 70, 81)],
	"iguana": [Vector4i(25, 42, 69, 90), Vector4i(13, 203, 36, 42)],
	"sporefolk": [Vector4i(15, 43, 70, 102), Vector4i(138, 516, 145, 101)],
	"mire_goblin": [Vector4i(24, 44, 77, 98), Vector4i(-287, 688, 99, 146)],
	"raven": [Vector4i(11, 40, 63, 97), Vector4i(-7, 285, 165, 132)],
	"pheasant": [Vector4i(9, 38, 68, 98), Vector4i(11, 238, 65, 66)],
	"rooster": [Vector4i(11, 40, 68, 99), Vector4i(0, 224, 99, 59)],
	"macaw": [Vector4i(6, 39, 63, 98), Vector4i(0, 171, 114, 74)],
	"pelican": [Vector4i(9, 40, 69, 97), Vector4i(0, 204, 63, 48)],
	"penguin": [Vector4i(12, 38, 66, 94), Vector4i(-7, 147, 32, 29)],
	"river_capybara": [Vector4i(27, 43, 80, 99), Vector4i(-28, 941, 108, 181)],
	"mossback_badger": [Vector4i(27, 42, 82, 98), Vector4i(-5, 318, 40, 53)],
	"ice_wolverine": [Vector4i(27, 43, 81, 98), Vector4i(-80, 668, 87, 137)],
	"moss_badger": [Vector4i(28, 42, 82, 98), Vector4i(0, 728, 74, 136)],
	"azure_axolotl": [Vector4i(29, 41, 79, 94), Vector4i(-21, 765, 55, 110)],
	"frilled_lizard": [Vector4i(29, 42, 79, 94), Vector4i(-4, 154, 16, 29)],
	"azure_hyena": [Vector4i(27, 43, 82, 99), Vector4i(0, 388, 42, 99)],
	"giant_badger": [Vector4i(28, 42, 82, 99), Vector4i(-74, 477, 45, 123)],
	"cave_salamander": [Vector4i(29, 42, 79, 94), Vector4i(61, 533, 54, 85)],
	"ice_snow_leopard": [Vector4i(30, 48, 85, 100), Vector4i(-87, 473, 17, 95)],
	"moonshadow_lynx": [Vector4i(27, 50, 86, 100), Vector4i(-74, 291, 0, 57)],
	"leopard": [Vector4i(30, 49, 85, 100), Vector4i(-18, 83, 3, 28)],
	"ashen_wolf": [Vector4i(28, 41, 82, 99), Vector4i(47, 229, 23, 76)],
	"mudskipper": [Vector4i(24, 50, 77, 102), Vector4i(-17, 504, 84, 73)],
}

# Withdraw a lunge in progress without dragging the reaching paws all
# the way home. Use the same envelope and scale as the forward motion.
static func progress(id: String, phase: float) -> float:
	var ticks: Vector4i = BOUNDS[id][0]
	var t := phase * 120.0
	return _travel(_fraction(t, ticks.x, ticks.y)) - _travel(_fraction(t, ticks.z, ticks.w))

static func interrupt(id: String, phase: float) -> Vector2:
	var mark: Array = BOUNDS[id]
	var extent := progress(id, phase)
	if extent < .05:
		return Vector2.ZERO
	return Vector2(mark[1].y * .000125 * extent, .16 * sqrt(extent))

static func build(id: String, player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary, paths: Array[NodePath]) -> void:
	if not BOUNDS.has(id):
		return
	var name := resolver.clip_for_action(&"attack_primary")
	if not player.has_animation(name):
		return
	var owned := library.has_animation(&"attack_primary")
	var clip: Animation
	if id == "saltmarsh_crocodile":
		var run := resolver.clip_for_action(&"run")
		if not player.has_animation(run):
			return
		clip = _stride(player.get_animation(name), player.get_animation(run))
	elif owned:
		clip = library.get_animation(&"attack_primary")
	else:
		clip = player.get_animation(name).duplicate() as Animation
	var reset := player.get_animation(&"RESET")
	var mark: Array = BOUNDS[id]
	for path in paths:
		var track := clip.find_track(path, Animation.TYPE_POSITION_3D)
		# Apply one identical path to all skeleton roots. Some models have
		# a second root for detached details and neutral skin influences.
		if track < 0:
			track = clip.add_track(Animation.TYPE_POSITION_3D)
			clip.track_set_path(track, path)
			var rest := reset.find_track(path, Animation.TYPE_POSITION_3D)
			clip.position_track_insert_key(track, 0.0, reset.track_get_key_value(rest, 0))
		var steps := maxi(1, floori(clip.length * 30.0 + .0001))
		if id == "saltmarsh_crocodile":
			steps = 120
		if clip.track_get_key_count(track) <= 2:
			for i in range(1, steps):
				var seconds := i * clip.length / steps
				if _in_flight(mark[0], float(i) * 120. / steps, 120. / steps):
					clip.position_track_insert_key(track, seconds, clip.position_track_interpolate(track, seconds))
			clip.position_track_insert_key(track, clip.length, clip.position_track_interpolate(track, clip.length))
		for i in clip.track_get_key_count(track):
			var phase := clip.track_get_key_time(track, i) * 120.0 / clip.length
			var pos: Vector3 = clip.track_get_key_value(track, i)
			if id == "skunk":
				pos = _wheel(mark[0], phase) * pos
			clip.track_set_key_value(track, i, pos + _arc(phase, mark[0], mark[1]))
		if id == "skunk":
			_turn_tail(clip, path, mark[0])
	if not owned:
		library.add_animation(&"attack_primary", clip)

# The skunk fans its tail as it turns its back. Its motion frame is
# centred on the tile, behind the front paws. Turn during the airborne
# windows only and use the same rotation for the pivot and the body.
static func _wheel(ticks: Vector4i, phase: float) -> Quaternion:
	var out := smoothstep(ticks.x, ticks.y, phase)
	var back := smoothstep(ticks.z, ticks.w, phase)
	return Quaternion(Vector3.UP, deg_to_rad(172.0) * (out - back))

static func _turn_tail(clip: Animation, path: NodePath, ticks: Vector4i) -> void:
	var track := clip.find_track(path, Animation.TYPE_ROTATION_3D)
	if track < 0:
		return
	for i in clip.track_get_key_count(track):
		var phase := 120.0 * clip.track_get_key_time(track, i) / clip.length
		var pose: Quaternion = clip.track_get_key_value(track, i)
		clip.track_set_key_value(track, i, (_wheel(ticks, phase) * pose).normalized())

static func _in_flight(w: Vector4i, t: float, margin: float) -> bool:
	return (t >= w.x - margin and t <= w.y + margin) or (t >= w.z - margin and t <= w.w + margin)

# Nearly constant horizontal speed once the feet are clear. Ease in and
# brake over the toes at either end. Vertical travel is a ballistic arc.
static func _travel(t: float) -> float:
	const EDGE := .18
	var half := minf(t, 1.0 - t)
	var distance := half * half / (2.0 * EDGE) if half < EDGE else half - EDGE * .5
	var u := distance / (1.0 - EDGE)
	return u if t < .5 else 1.0 - u

static func _arc(phase: float, ticks: Vector4i, move: Vector4i) -> Vector3:
	var out := _fraction(phase, ticks.x, ticks.y)
	var back := _fraction(phase, ticks.z, ticks.w)
	var travel := _travel(out) - _travel(back)
	var lift := out * (1.0 - out) * move.z + back * (1.0 - back) * move.w
	return Vector3(move.x * travel, 4.0 * lift, move.y * travel) * .001

static func _fraction(phase: float, start: int, end: int) -> float:
	return clampf((phase - start) / (end - start), .0, 1.0)

# The crocodile's visible deformation is a sequence of relative position
# and normal shapes. Its walking bones alone move no vertices. Blend a
# running cycle into the bite and reverse the same steps on the way out.
# Sample the dense source at the strike cadence once per resident library.
static func _stride(source: Animation, gait: Animation) -> Animation:
	const START := 63. / 120.
	var clip := Animation.new()
	clip.length = source.length
	var times := PackedFloat32Array()
	var weights := PackedFloat32Array()
	for frame in 121:
		var t := frame / 120.
		var phase := fposmod(START + progress("saltmarsh_crocodile", t), 1.0)
		times.append(gait.length * phase)
		var out := smoothstep(1., 14., frame) - smoothstep(32., 41., frame)
		var back := smoothstep(68., 77., frame) - smoothstep(100., 113., frame)
		weights.append(out + back)
	for at in source.get_track_count():
		var path := source.track_get_path(at)
		var kind := source.track_get_type(at)
		var track := clip.add_track(kind)
		clip.track_set_path(track, path)
		if kind == Animation.TYPE_BLEND_SHAPE:
			var run := gait.find_track(path, kind)
			if run < 0:
				return source.duplicate() as Animation
			for frame in times.size():
				var time := clip.length * frame / 120.0
				var stride := gait.blend_shape_track_interpolate(run, times[frame])
				var shape := source.blend_shape_track_interpolate(at, time)
				clip.track_insert_key(track, time, lerpf(shape, stride, weights[frame]))
		elif kind == Animation.TYPE_ROTATION_3D:
			for frame in 61:
				var time := clip.length * frame / 60.0
				clip.rotation_track_insert_key(track, time, source.rotation_track_interpolate(at, time))
		elif kind == Animation.TYPE_POSITION_3D:
			for frame in times.size():
				var time := clip.length * frame / 120.0
				clip.position_track_insert_key(track, time, source.position_track_interpolate(at, time))
	return clip
