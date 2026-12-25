extends RefCounted
## Fit a strike to the creature's footprint or the near side of a mount. A
## per-swing adjustment runs after sampling the clip. It never writes an actor
## transform or edits an animation that other copies of this creature use.
const Foothold := preload("res://src/actors/creature_foothold.gd")
const Heron := preload("res://src/actors/heron_strike.gd")
const Punch := preload("res://src/actors/creature_punch.gd")
const Pounce := preload("res://src/actors/creature_pounce.gd")
const Glide := preload("res://src/actors/creature_glide.gd")
const Scuttle := preload("res://src/actors/creature_scuttle.gd")

# Distances from the mounted visual's pivot in metres. The first two
# values are the leading surface at ankle and chest height. The third
# gives the flank when the rider has turned to use a weapon.
const FRONT := {
	"moor_pony": Vector3(.08, .47, .26),
	"golden_plains_horse": Vector3(.70, 1.16, .36),
	"giant_rat": Vector3(.92, 1.43, .54),
	"crystalback_tortoise": Vector3(.26, .90, .75),
	"jadefeather_raptor": Vector3(.07, .63, .41),
	"rabbit": Vector3(.72, 1.02, .48),
	"cave_salamander": Vector3(.57, 1.28, .71),
	"lantern_stag": Vector3(.54, .71, .32),
	"cheetah": Vector3(1.10, 1.27, .34),
}

# A hovering attacker approaches between the forelegs or banks along
# the flank. Measure the leading edge at fin and dorsal height and the
# breadth where wings and antennae pass, in metres. A negative value
# means there is room inside the forward reach of the raised hoof.
const HOVER := {
	"moor_pony": Vector3(-.18, -.22, .40),
	"golden_plains_horse": Vector3(.37, .30, .53),
	"giant_rat": Vector3(.49, .78, .95),
	"crystalback_tortoise": Vector3(.37, .60, .44),
	"jadefeather_raptor": Vector3(-.16, -.16, .27),
	"rabbit": Vector3(.47, .44, .47),
	"cave_salamander": Vector3(.89, 1.10, .55),
	"lantern_stag": Vector3(.02, .05, .49),
	"cheetah": Vector3(.64, .70, .61),
}

# Forward extent of the posed surface, gain over guard and height of
# the leading edge, in world millimetres at the registered model scale.
const CONTACT := {
	"abyssal_armored_fish": Vector3i(951, 578, 419),
	"amber_lantern_moth": Vector3i(938, 499, 917),
	"amberwood_owl": Vector3i(878, 569, 788),
	"amethyst_scorpion": Vector3i(888, 513, 143),
	"armadillo": Vector3i(921, 682, 154),
	"ashen_wolf": Vector3i(923, 458, 455),
	"autumn_bramble_boar": Vector3i(929, 472, 489),
	"azure_axolotl": Vector3i(906, 406, 246),
	"azure_hyena": Vector3i(927, 520, 441),
	"baboon": Vector3i(970, 365, 320),
	"beaver": Vector3i(898, 611, 183),
	"berry_bramble_boar": Vector3i(919, 458, 441),
	"brambleback_boar": Vector3i(923, 445, 427),
	"briarhide_wolf": Vector3i(895, 445, 415),
	"bronze_diving_beetle": Vector3i(933, 174, 143),
	"bronze_tide_crab": Vector3i(955, 529, 122),
	"burrowing_landshark": Vector3i(946, 448, 216),
	"caecilian": Vector3i(955, 157, 78),
	"cave_salamander": Vector3i(903, 404, 223),
	"chameleon": Vector3i(961, 562, 132),
	"coal_kobold": Vector3i(968, 503, 562),
	"cobra": Vector3i(1006, 517, 579),
	"cockatrice": Vector3i(939, 279, 459),
	"crawling_hand": Vector3i(976, 450, 335),
	"crystal_carapace_beetle": Vector3i(914, 285, 111),
	"crystal_cave_spider": Vector3i(913, 500, 129),
	"crystal_dire_wolf": Vector3i(1149, 735, 80),
	"crystal_shore_crab": Vector3i(940, 551, 103),
	"crystalback_tortoise": Vector3i(906, 363, 322),
	"cuttlefish": Vector3i(949, 452, 301),
	"delta_mud_crab": Vector3i(962, 143, 141),
	"dire_wolf": Vector3i(1001, 514, 177),
	"donkey": Vector3i(945, 347, 420),
	"dormouse": Vector3i(902, 550, 121),
	"dragon_turtle": Vector3i(905, 362, 472),
	"ember_leaf_spirit": Vector3i(945, 757, 1040),
	"floating_eye": Vector3i(1097, 631, 546),
	"frilled_lizard": Vector3i(904, 404, 342),
	"gecko": Vector3i(894, 539, 137),
	"giant_amber_moth": Vector3i(1082, 580, 820),
	"giant_badger": Vector3i(906, 422, 227),
	"giant_centipede": Vector3i(1068, 586, 181),
	"giant_mole": Vector3i(890, 405, 183),
	"giant_snail": Vector3i(932, 443, 387),
	"glacier_crab": Vector3i(904, 440, 54),
	"goose": Vector3i(894, 480, 583),
	"gremlin": Vector3i(947, 460, 829),
	"hedgehog": Vector3i(875, 533, 71),
	"hippopotamus": Vector3i(947, 379, 372),
	"ice_snow_leopard": Vector3i(929, 440, 419),
	"ice_wolverine": Vector3i(907, 439, 217),
	"iguana": Vector3i(947, 444, 334),
	"imp": Vector3i(931, 441, 773),
	"iron_eater": Vector3i(943, 436, 788),
	"jackalope": Vector3i(962, 450, 882),
	"kangaroo": Vector3i(905, 419, 298),
	"leafwing_owl": Vector3i(881, 523, 491),
	"leopard": Vector3i(932, 432, 452),
	"living_spellbook": Vector3i(962, 595, 585),
	"lobster": Vector3i(952, 235, 140),
	"macaw": Vector3i(975, 476, 608),
	"magpie": Vector3i(891, 444, 293),
	"mallard_duck": Vector3i(882, 477, 446),
	"manymouth_crab": Vector3i(916, 430, 63),
	"merfolk": Vector3i(901, 735, 1506),
	"mire_goblin": Vector3i(1018, 564, 610),
	"mongoose": Vector3i(886, 633, 158),
	"moonlit_unicorn": Vector3i(923, 392, 1480),
	"moonshadow_lynx": Vector3i(947, 444, 602),
	"moor_pony": Vector3i(910, 477, 984),
	"moorland_dire_wolf": Vector3i(962, 477, 177),
	"moss_armored_hound": Vector3i(984, 492, 51),
	"moss_badger": Vector3i(902, 402, 64),
	"moss_horn_ram": Vector3i(939, 442, 568),
	"mossback_badger": Vector3i(906, 456, 92),
	"mossback_boar": Vector3i(912, 431, 619),
	"mossbound_hound": Vector3i(930, 439, 777),
	"mudskipper": Vector3i(898, 547, 129),
	"nautilus": Vector3i(923, 520, 259),
	"nightweave_spider": Vector3i(909, 528, 195),
	"opossum": Vector3i(891, 672, 96),
	"orangutan": Vector3i(1020, 360, 525),
	"pelican": Vector3i(954, 451, 505),
	"penguin": Vector3i(993, 493, 1192),
	"peryton": Vector3i(961, 247, 755),
	"pheasant": Vector3i(937, 439, 490),
	"plains_griffin": Vector3i(923, 446, 119),
	"platypus": Vector3i(886, 605, 81),
	"puma": Vector3i(958, 371, 555),
	"qilin": Vector3i(955, 289, 693),
	"rabbit": Vector3i(890, 544, 373),
	"raven": Vector3i(973, 430, 460),
	"red_fox": Vector3i(915, 664, 164),
	"river_capybara": Vector3i(903, 420, 399),
	"river_otter": Vector3i(899, 623, 332),
	"riverglass_otter": Vector3i(897, 418, 317),
	"rooster": Vector3i(950, 457, 529),
	"saltmarsh_crocodile": Vector3i(854, 309, 148),
	"seahorse": Vector3i(897, 713, 588),
	"shrew": Vector3i(876, 525, 64),
	"skunk": Vector3i(910, 699, 328),
	"slime": Vector3i(1068, 530, 396),
	"snapping_turtle": Vector3i(879, 358, 173),
	"sporefolk": Vector3i(900, 559, 730),
	"squirrel": Vector3i(888, 550, 172),
	"stalactite_maw": Vector3i(1140, 507, 230),
	"stoat": Vector3i(906, 600, 160),
	"sunmane_foal_dun": Vector3i(942, 324, 752),
	"sunmane_foal_grey": Vector3i(949, 278, 734),
	"swan": Vector3i(942, 252, 761),
	"tapir": Vector3i(947, 423, 364),
	"thornbark_wolf": Vector3i(1003, 507, 144),
	"thornhide_wolf": Vector3i(967, 482, 120),
	"turkey": Vector3i(891, 641, 465),
	"walrus": Vector3i(946, 454, 302),
	"wombat": Vector3i(896, 458, 167),
	"zebra": Vector3i(950, 350, 506),
}

var sequence := -1
var _id: String
var _player: AnimationPlayer
var _rig: Skeleton3D
var _punch: Punch
var _peck: Heron
var _name: StringName
var _clip: Animation
var _roots := PackedInt32Array()
var _shorten := 0.0
var _legs := PackedInt32Array()
var _tracks := PackedInt32Array()
var _shell := -1
var _shell_track := -1
var _full := 0.0
var _start := 0.0
var _travelled := 0.0
var _carried := 0.0
var _step_count := 0.0
var _lead := 0.0
var _strides := 0.0

func prepare(actor: ReplicatedActor3D, target: ReplicatedActor3D, command: int) -> bool:
	_id = actor._wild_id
	var striking := target != null and Punch.REACH.has(_id)
	var pecking := target != null and Heron.PECK.has(_id)
	if not striking and not pecking and not CONTACT.has(_id):
		return false
	_player = actor.animation_player
	_rig = actor.get_skeleton()
	if _player == null or _rig == null:
		return false
	# CONTACT measures the default visible model. A server-sized insect
	# can lose the small-animal display boost when it grows.
	var factor := actor._small_creature_scale * actor.server_scale / actor._creature_boost(1.0)
	var point := Vector3(CONTACT.get(_id, Vector3i.ZERO)) * (.001 * factor)
	var span := maxi(actor.footprint.x, actor.footprint.y)
	var edge := .5 * (1 + span) * actor._metres_per_tile
	var room := edge - .06
	var fraction := .85
	if target != null:
		var mount: Node3D = target._mount_visual
		var mount_id: String = target.mount_state.get("mount_id", "")
		if not is_instance_valid(mount) or not FRONT.has(mount_id):
			return false
		var delta := actor.global_position - mount.global_position
		delta.y = .0
		if delta.is_zero_approx() or delta.length() > edge * sqrt(2.0) + .84:
			return false
		var normal := delta.normalized()
		if striking:
			_punch = Punch.new()
			_punch.configure(_id, mount_id, mount, normal)
		var forward := normal.dot(-mount.global_basis.z.normalized())
		var side := absf(normal.dot(mount.global_basis.x.normalized()))
		var widths: Vector3 = FRONT[mount_id]
		if pecking:
			point.z = .68
		var high := smoothstep(.28, .55, point.z) if mount_id in [
			"crystalback_tortoise", "cave_salamander"] else smoothstep(.54, 1.14, point.z)
		var front := lerpf(widths.x, widths.y, high)
		# A little overlap at the leading edge reads as contact.
		room = delta.length() - maxf(front * forward, widths.z * side) + .03
		if _id in ["abyssal_armored_fish", "giant_amber_moth", "cuttlefish"]:
			var line: Vector3 = HOVER[mount_id]
			if _id == "giant_amber_moth":
				# The forewing reaches outside the arc of the legs.
				room = delta.length() - line.z + .03
			else:
				var distance := line.y if point.z > .36 else line.x
				room = delta.length() - lerpf(line.z, distance, clampf(forward, .0, 1.0)) + .03
			fraction = .98
		elif _id == "walrus" and mount_id in ["crystalback_tortoise", "cave_salamander"]:
			fraction = .99
			room -= .092
		elif _id in ["walrus", "burrowing_landshark", "slime", "stalactite_maw", "crawling_hand"] and mount_id in ["jadefeather_raptor", "moor_pony"]:
			# A low attack can go under the raised belly. The open maw
			# already meets the foreleg on the shield side.
			if _id != "stalactite_maw" or mount.rotation.y >= .0:
				fraction = .26
		elif _id == "caecilian" and mount_id != "moor_pony":
			fraction = .17
		elif _id in ["delta_mud_crab", "lobster"] and mount_id == "jadefeather_raptor":
			fraction = .17
		if _id in ["donkey", "zebra", "hippopotamus", "puma", "iron_eater", "qilin", "peryton", "tapir"]:
			if mount_id == "giant_rat":
				room -= .16 * side
				fraction = .944
			elif mount_id == "rabbit" and _id == "puma":
				room -= .165
				fraction = .945
			elif mount_id == "cave_salamander":
				room -= .08 if _id != "tapir" else .214
			elif mount_id == "jadefeather_raptor" and _id == "tapir":
				fraction = .31
		# The goblin ducks under the rat's chin. Allow for the
		# projecting crown of the goblin's head beside its fist.
		if _id == "mire_goblin" and mount_id == "giant_rat":
			room -= .07
		# A boar's tusks and a ram's curled horns straddle the strike
		# line. The near side meets the rat's cheek or the salamander's
		# jaw before the centre of the snout gets there.
		if _id in ["moss_horn_ram", "autumn_bramble_boar", "berry_bramble_boar",
				"brambleback_boar", "mossback_boar"]:
			if mount_id == "giant_rat":
				room -= .207 * side
			elif mount_id == "cave_salamander":
				fraction = .965
			elif mount_id == "lantern_stag" and _id == "moss_horn_ram":
				room -= .083
			# Leave enough of the bound to reach under the high belly.
			elif mount_id in ["moor_pony", "jadefeather_raptor"] and mount.rotation.y > 0.:
				fraction = .42 if point.z < .54 else .58
			elif mount_id == "cheetah":
				fraction = .59
		if _id == "imp" and mount_id == "crystalback_tortoise":
			fraction = .95
		if _id == "moor_pony" and mount_id in ["jadefeather_raptor", "lantern_stag"]:
			room -= .12
			if mount_id == "jadefeather_raptor" and mount.rotation.y > 0.:
				fraction = .30
		elif _id == "moor_pony" and mount_id == "cheetah":
			fraction = .45
		sequence = command
		if pecking:
			_peck = Heron.new()
			return _peck.bind(_id, _rig, mount_id, room)
	elif factor <= 1.0 or span == 1:
		return false
	# Keep a short spring even if the animal is already toe to toe.
	# On an armadillo preserve the rolling distance after touchdown.
	var advance := .52 * factor if _id == "armadillo" else point.y
	var limit := advance if _id == "armadillo" else fraction * advance
	if span > 1 and _id == "giant_centipede":
		limit = .93 * advance
	var metres := clampf(point.x - room, .0, limit)
	if metres < .005 and not striking:
		return false
	var scale := maxf(.001, _rig.global_basis.z.length())
	_full = advance / scale
	_shorten = metres / scale
	return true

func start(prior: float = 0.0) -> bool:
	if not is_instance_valid(_player) or not _player.is_playing() or not _roots.is_empty():
		return false
	_name = _player.assigned_animation
	_clip = _player.get_animation(_name)
	if not _clip or _clip.loop_mode != Animation.LOOP_NONE:
		return false
	if _peck != null:
		_start = _player.current_animation_position / _clip.length
		if _start > .34:
			return false
		_player.mixer_applied.connect(_apply)
		return true
	if _punch != null:
		if not _punch.bind(_id, _rig, _clip, _player.current_animation_position / _clip.length):
			return false
		if _full <= .0:
			_player.mixer_applied.connect(_apply)
			return true
	var many := _id == "giant_centipede"
	var stepping := Scuttle.STEPS.has(_id)
	var planted := _id in Foothold.SHELLS
	var turns := {}
	if many:
		_full = .0227 * 16
	elif planted:
		_full = .001 * Foothold.SHELLS[_id][0]
	elif stepping:
		_full = .001 * Scuttle.STEPS[_id][0]
	for track in _clip.get_track_count():
		var path := _clip.track_get_path(track)
		if path.get_subname_count() != 1:
			continue
		var joint: String = path.get_subname(0)
		var bone := _rig.find_bone(joint)
		if bone < 0:
			continue
		var kind := _clip.track_get_type(track)
		if kind == Animation.TYPE_POSITION_3D:
			# These tracks reset the offset on each sample. Include
			# detached skin roots as well as the main skeleton.
			if (many and joint == "body") or (not many and _rig.get_bone_parent(bone) < 0):
				_roots.append(bone)
				if planted:
					_shell = bone
					_shell_track = track
			elif stepping and joint == "body":
				_shell = bone
				_shell_track = track
		elif kind == Animation.TYPE_ROTATION_3D and planted:
			turns[joint] = track
		elif kind == Animation.TYPE_ROTATION_3D and (many or stepping):
			if (many and joint.begins_with("RL_Centipede_pair_")) or (stepping and
					Scuttle.STEPS[_id][2].has(Scuttle.chain(_id, joint))):
				_legs.append(bone)
				_tracks.append(track)
	if planted:
		for track in Foothold.tracks_for(_rig, _id, turns):
			_tracks.append(track)
			_legs.append(_rig.find_bone(_clip.track_get_path(track).get_subname(0)))
		_step_count = 1.0
		_lead = Foothold.BEGIN
		_strides = Foothold.TRAVEL
	if _roots.is_empty() or ((many or stepping or planted) and _legs.is_empty()):
		return false
	if many or stepping:
		_step_count = 39.0 if many else float(_clip.track_get_key_count(_tracks[0]) - 1)
		_lead = 2.0 if many else 1.0
		_strides = 16.0 if many else 2.0 * Scuttle.COUNT
	_start = _player.current_animation_position / _clip.length
	if _start > .34:
		return false
	# A cue can arrive halfway through a step. Only shorten the travel
	# that remains. Starting over would pull planted feet backwards.
	_travelled = _progress(_start)
	if _travelled >= .95:
		return false
	# A large creature may already be taking a shorter step for an
	# on-foot target. Keep the distance covered before the mount cue.
	_carried = prior * _travelled
	_shorten = clampf(_shorten, _carried, _carried + _full * (1.0 - _travelled))
	_player.mixer_applied.connect(_apply)
	return true

# AnimationPlayer signals the end before mixer_applied. Preserve the
# folded arm on that final key for the blend back to the idle pose.
func finish(clip: StringName) -> void:
	if _punch != null and clip == _name and _player.mixer_applied.is_connected(_apply):
		_punch.apply(_rig, 1.0)

func stop() -> void:
	if is_instance_valid(_player) and _player.mixer_applied.is_connected(_apply):
		_player.mixer_applied.disconnect(_apply)

func _apply() -> void:
	if _player.assigned_animation != _name or not _player.is_playing():
		stop()
		return
	var t := _player.current_animation_position / _clip.length
	if _peck != null:
		_peck.adjust(_rig, t, _start)
		return
	if _punch != null and _roots.is_empty():
		_punch.apply(_rig, t)
		return
	var progress := _progress(t)
	var cut := _shorten * progress
	if t < .5 and _travelled > 0.0:
		var amount := clampf((progress - _travelled) / (1.0 - _travelled), .0, 1.0)
		cut = lerpf(_carried, _shorten, amount)
	if not _legs.is_empty() and cut > .0:
		_short_steps(t, maxf(.0, progress - cut / _full))
	for bone in _roots:
		if bone == _shell:
			continue
		var pos := _rig.get_bone_pose_position(bone)
		pos.z -= cut
		_rig.set_bone_pose_position(bone, pos)
	if _punch != null:
		_punch.apply(_rig, t)

func _progress(t: float) -> float:
	if _id in Pounce.BOUNDS:
		return Pounce.progress(_id, t)
	if _id in Glide.PATHS:
		var timing: Vector4 = Glide.PATHS[_id][0]
		return smoothstep(timing.x, timing.y, t) - smoothstep(timing.z, timing.w, t)
	if _id == "armadillo":
		return clampf((minf(t, 1.0 - t) * 48.0 - 5.0) / 13.0, 0.0, 1.0)
	if _legs.is_empty():
		return 0.0
	return clampf((minf(t, 1.0 - t) * _step_count - _lead) / _strides, .0, 1.0)

func _short_steps(t: float, progress: float) -> void:
	# Sample the stepping legs at the distance actually covered. The
	# claws, mandibles and upper body stay on the attack's own clock.
	var phase := (_lead + progress * _strides) / _step_count
	var time := (phase if t <= .5 else 1.0 - phase) * _clip.length
	if _id in Foothold.SHELLS:
		# The tortoise's shell, unlike a crab's carapace, is also the
		# root. Sample both position and leg keys at the shortened step.
		# Ease into the returning contacts over the pause at full reach.
		var out := phase * _clip.length
		var back := _clip.length - out
		var recoil := smoothstep(.36, .64, t)
		var start := _clip.position_track_interpolate(_shell_track, out)
		var end := _clip.position_track_interpolate(_shell_track, back)
		_rig.set_bone_pose_position(_shell, start.lerp(end, recoil))
		for i in _legs.size():
			var first := _clip.rotation_track_interpolate(_tracks[i], out)
			var last := _clip.rotation_track_interpolate(_tracks[i], back)
			_rig.set_bone_pose_rotation(_legs[i], first.slerp(last, recoil).normalized())
		return
	if _shell >= 0:
		# The shell rides higher during the walking cycle. Keep that
		# height with the toes even when the claws are already closing.
		var shell := _rig.get_bone_pose_position(_shell)
		shell.y = _clip.position_track_interpolate(_shell_track, time).y
		_rig.set_bone_pose_position(_shell, shell)
	for i in _legs.size():
		var rot := _clip.rotation_track_interpolate(_tracks[i], time)
		_rig.set_bone_pose_rotation(_legs[i], rot.normalized())
