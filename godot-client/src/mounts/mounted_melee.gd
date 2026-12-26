extends RefCounted
## A seated combat layer shared by the native and script ride solvers. The
## server action supplies the clock. Only the torso and arms are authored
## here, after solving the seat and before simulating the cape.
const Strike := preload("res://src/mounts/mounted_strike.gd")
const Arms := preload("res://src/actors/human_two_hand_pose.gd")
const Grip := preload("res://src/actors/human_grip.gd")
const Techniques := preload("res://src/world/technique_presentation.gd")
const ATTACKS := [&"attack_primary", &"attack_secondary", &"attack_flurry", &"attack_flurry_secondary"]
const ACTIONS := ATTACKS + [&"combat_idle", &"defend", &"pain"]
const SECONDARY := [&"attack_secondary", &"attack_flurry_secondary"]
const TWIN := [&"attack_flurry", &"attack_flurry_secondary"]
# These have substantial blades or counterweights behind the rear hand.
const DOUBLE_ENDED := [169, 171, 179]
const Reach := preload("res://src/mounts/mounted_weapon_reach.gd")
const LONG_HANDLE := [158, 186, 189, 193]
# Limit the sideways lean for broad hammer heads, chains, ring blades
# and the particularly deep counterweight on the gravity anchor.
const BROAD := [131, 132, 141, 143, 175, 178, 180, 181, 182, 191, 192]
const WIDE := ["lantern_stag", "jadefeather_raptor", "cave_salamander", "rabbit"]
# Degrees to face the edge, hammer head or spear shaft at an adjacent cell.
# Each seat has its own fore/aft offset from the actor's turning centre.
const BEARINGS := {
	"moor_pony": Vector3(64, 48, 55),
	"golden_plains_horse": Vector3(44, 34, 37),
	"crystalback_tortoise": Vector3(60, 44, 52),
	"rabbit": Vector3(60, 62, 66),
	"jadefeather_raptor": Vector3(71, 76, 86),
	"giant_rat": Vector3(35, 28, 27),
	"cave_salamander": Vector3(70, 73, 79),
	"lantern_stag": Vector3(72, 74, 80),
	"cheetah": Vector3(39, 31, 32),
}

# Aim at a short opponent. Each pair gives the maximum lean and how
# much its axis turns forward, both in degrees. The last value is the
# extra step in, in centimetres. Profiles follow the seated reach and
# clearance over the neck, ears, knees and shield of each fitted rider.
enum Motion { CUT, CROSS, HEAVY, SPEAR, STAFF, SWORD, BROAD_CUT, COVER }
const LOW_STRIKES := {
	"moor_pony": [Vector3(34, 10, 27), Vector3(45, 15, 31), Vector3(52, 6, 11), Vector3(47, 2, -13),
		Vector3(52, 9, 21), Vector3(45, -11, 28), Vector3(34, -14, 24), Vector3(42, 17, 32)],
	"golden_plains_horse": [Vector3(31, 0, 5), Vector3(48, 20, 17), Vector3(54, 24, -3), Vector3(53, 17, -21),
		Vector3(55, 26, 10), Vector3(48, -11, 4), Vector3(42, -14, 5), Vector3(48, 20, 23)],
	"crystalback_tortoise": [Vector3(35, 20, 28), Vector3(42, 41, 25), Vector3(52, 17, 17), Vector3(49, 13, -4),
		Vector3(53, 21, 28), Vector3(42, -1, 30), Vector3(44, -8, 36), Vector3(37, 40, 24)],
	"giant_rat": [Vector3(17, 0, 0), Vector3(39, 19, -15), Vector3(51, 13, -35), Vector3(52, 12, -37),
		Vector3(62, 17, -16), Vector3(41, -12, -19), Vector3(26, -31, -30), Vector3(38, 30, 3)],
	"cheetah": [Vector3(36, 70, 6), Vector3(48, 34, 16), Vector3(52, 27, -14), Vector3(52, 15, -34),
		Vector3(53, 27, -1), Vector3(44, 8, 10), Vector3(32, -1, -2), Vector3(48, 36, 22)],
	"cave_salamander": [Vector3(18, 0, 0), Vector3(30, 11, 2), Vector3(30, 26, -14), Vector3(21, -12, -23),
		Vector3(25, 15, 3), Vector3(23, -14, -6), Vector3(9, -14, -7), Vector3(28, 3, 8)],
	"rabbit": [Vector3(17, 0, 0), Vector3(46, 20, 17), Vector3(43, 33, -5), Vector3(36, -9, -19),
		Vector3(32, 31, 5), Vector3(30, -14, -5), Vector3(9, -14, -14), Vector3(44, 14, 24)],
	"jadefeather_raptor": [Vector3(21, 0, 22), Vector3(48, 17, -17), Vector3(48, 26, 34), Vector3(41, 1, 34),
		Vector3(38, 31, 34), Vector3(39, -14, 36), Vector3(9, -14, 30), Vector3(45, 5, -13)],
	"lantern_stag": [Vector3(21, 0, 0), Vector3(48, 13, 27), Vector3(48, 10, 11), Vector3(47, 1, 14),
		Vector3(39, 11, 24), Vector3(31, 0, 7), Vector3(18, -14, 2), Vector3(48, 10, 36)],
}

# Palm offsets in metres and shaft and torso rotations in degrees at impact.
const DRIVE := {
	Motion.CROSS: [Vector3(0.026, -0.012, 0.145), Vector4(12.4, -3.1, 30.2, 0), Vector3(13.6, 9.6, -10)],
	Motion.HEAVY: [Vector3(-0.042, 0.252, 0.045), Vector4(-16.5, 0.5, -29.4, -10.8), Vector3(4.8, -25.6, 1.9)],
	Motion.SPEAR: [Vector3(0.001, 0.196, 0.048), Vector4(-13.9, 5.2, -24.6, 3.4), Vector3(15.9, -12.2, -0.9)],
	Motion.STAFF: [Vector3(-0.146, 0.129, 0.03), Vector4(-11, 5.9, 12.3, -13.8), Vector3(17.3, -29.3, 4.4)],
	Motion.SWORD: [Vector3(-0.119, 0, 0.032), Vector4(-32, -8.3, -27.8, 0), Vector3(8.8, 3.6, 10.7)],
	Motion.BROAD_CUT: [Vector3(-0.12, 0.173, 0.15), Vector4(-32, -28.3, -35.4, 0), Vector3(-18, 16, 16)],
	Motion.COVER: [Vector3(0.073, 0.018, 0.093), Vector4(6, 6.1, 22.1, 0), Vector3(13.7, 7.4, -9.9)],
}
const WIDE_DRIVE := {
	Motion.CROSS: [Vector3(0.051, 0.024, -0.008), Vector4(-1.2, -4.6, -12.8, 0), Vector3(4.7, 3.4, -7.7)],
	Motion.HEAVY: [Vector3(-0.027, 0.082, 0.118), Vector4(-2.4, 4.6, 21.9, 15.7), Vector3(-8.3, -16, -16)],
	Motion.SPEAR: [Vector3(0.02, 0.17, 0.116), Vector4(-4.4, 9.9, 4.3, -6.2), Vector3(1.9, -14.7, 2)],
	Motion.STAFF: [Vector3(-0.12, 0.042, 0.057), Vector4(3.1, 5, 3.4, -25.2), Vector3(-15.7, -16, -11)],
	Motion.SWORD: [Vector3(-0.08, 0.025, 0.056), Vector4(-27.8, -9.1, -25.6, 0), Vector3(0.6, -1.8, -3.4)],
	Motion.BROAD_CUT: [Vector3(-0.118, 0.18, 0.131), Vector4(-31.8, -34, -66, 0), Vector3(-0.5, 12.1, 5.8)],
	Motion.COVER: [Vector3(0.064, -0.001, -0.021), Vector4(-0.9, 2.7, 6.5, 0), Vector3(2.3, 11.9, -7.9)],
}

var actor: ReplicatedActor3D
var rig: Skeleton3D
var left_strike := false
var clip_name := &""
var contact := 0.0
var _path := Strike.new()
var _right: Vector3i
var _left: Vector3i
var _spine: Array[int] = []
var _neck := -1
var _equipment := Vector2i(-1, -1)
var _fingers: Array = []
var _shield := false
var _two_handed := false
var _long := false
var _wide := false
var _bearings: Vector3
var _guard_turn := Vector3.ZERO
var _guard_basis := Basis.IDENTITY
var _mount := ""
var _gap := 0.0
var _paired := false
var _unarmed := false
var _pass := 0.0
var _block := 0.0
var _bash := 0.0
var _fold := 0.0
var _ground := false
var _corner := false
var _offset := Vector2.ZERO
var _rise := 0.0
var _lean := 0.0
var _slope := 0.0
var _dip := 0.0
var _stab := 0.0
var _fit := Reach.new()
var _offhand := 0
var _target_height := 0.0
var _step_in := 0.0
var _open_flank := 0.0
var _room := Vector2.ZERO
var _reach := Vector3.ZERO
var _drive: Array = []
var _striking := false
var _reverse := false
var _carry := false
var _held_palm: Vector3
var _held_torso: Vector3
var _held_angles: Vector4
var _held_lean := 0.0

func configure(owner_actor: ReplicatedActor3D, seat_rise: float) -> void:
	actor = owner_actor
	_rise = seat_rise
	var mount := str(actor.mount_state.get("mount_id", ""))
	_mount = mount
	_wide = mount in WIDE
	_bearings = BEARINGS.get(mount, Vector3(40, 33, 36))
	_guard_turn = Vector3(-4, 10, 7)
	if _wide:
		_guard_turn = Vector3(-3, 17, 8)
	if mount == "rabbit":
		_guard_turn = Vector3(-2, 15, 17)
	if mount == "crystalback_tortoise":
		_guard_turn.z += 6.0
	_guard_turn *= PI / 180.0
	rig = actor.get_skeleton()
	_right = Arms.arm_indices(rig, "r")
	_left = Arms.arm_indices(rig, "l")
	for name: String in ["spine_01", "spine_02", "spine_03"]:
		_spine.append(rig.find_bone(name))
	_neck = rig.find_bone("neck_01")

func begin(action: StringName, name: StringName, clip: Animation, keep_grip: bool) -> void:
	_carry = keep_grip and _two_handed
	if _carry:
		_held_palm = _path.palm
		_held_torso = _path.torso
		_held_angles = _path.angles
		_held_lean = _lean
	_slope = 0.0
	_dip = 0.0
	clip_name = name
	_striking = action in ATTACKS
	if _striking:
		_ground = false
		_corner = false
		_target_height = 0.0
	_sync_hands()
	if not _striking:
		contact = 0.0
		_choose_hand(false)
		return
	actor._trail_interrupted = false
	contact = float(clip.get_meta(&"contact_seconds", minf(.35, clip.length * .4)))
	if name.begins_with("Technique_"):
		for profile: Array in Techniques.PROFILES.values():
			if profile[1] == name:
				contact = float(profile[3])
				break
		if name == &"Technique_Riposte":
			contact = Techniques.contact_delay("riposte", "counter", 0.0)
	# A technique can decorate an attack command in the same packet batch.
	# Flurry sends a separate strike for each hand, including its last hit.
	if name == &"Technique_Flurry":
		# Each server blow has its own swing command. The ordinary cuts
		# randomise the first side of each pair, but all three flurry
		# blows must alternate, even across a pair boundary.
		_choose_hand(actor._swing_index > 0 and actor._swing_index % 2 == 0)
	else:
		_choose_hand(action in SECONDARY)

func _choose_hand(reverse: bool) -> void:
	_reverse = reverse
	left_strike = _use_left(reverse)
	_drive = []
	if _striking:
		_reach = _low_strike()

func _use_left(reverse: bool) -> bool:
	if _shield or _two_handed:
		return false
	return reverse if _paired or _unarmed else _equipment.x == 0

func _sync_hands() -> void:
	var held := Vector2i(int(actor._equipment_visuals.get(0, 0)), int(actor._equipment_visuals.get(1, 0)))
	# The actor appearance packet uses shield 11 for a bare left hand.
	# Unequip updates and local previews may omit the slot instead.
	if held.y == 11:
		held.y = 0
	if held == _equipment:
		return
	_carry = false
	release_stance()
	_equipment = held
	var offhand := held.y >= ReplicatedActor3D.FIRST_OFFHAND_WEAPON
	_paired = held.x > 0 and offhand
	# Both item slots use the right-hand profile once the hand is known.
	_offhand = held.y - ReplicatedActor3D.FIRST_OFFHAND_WEAPON + 114 if offhand else 0
	_shield = held.y > 0 and not offhand
	_unarmed = held.x == 0 and not offhand
	_two_handed = held.y == 0 and Arms.SUPPORT.has(held.x)
	_gap = float(Arms.SUPPORT[held.x][0].gap) if _two_handed else 0.0
	_long = held.x in LONG_HANDLE or held.x in DOUBLE_ENDED or _gap > .2
	_fingers.clear()
	_fit.configure(_mount, held.x, _offhand, _shield, _paired, rig.global_basis.z.length())
	var male: bool = actor._model_config.bodyTemplate == "luminous_male"
	_cache_grip(Grip.pose_for(male, "r", held.x))
	if _two_handed:
		_cache_grip(Grip.pose_for_opening(male, "l", Arms.SUPPORT[held.x][1]))
	else:
		_cache_grip(Grip.pose_for(male, "l", _offhand))
	_choose_hand(_reverse)

func _cache_grip(grip: Dictionary) -> void:
	for name: String in grip:
		var bone := rig.find_bone(name)
		if bone >= 0:
			_fingers.append([bone, grip[name]])

## A stationary mount presents its flank to leave a lane to the opponent.
func stance(_action: StringName) -> float:
	_sync_hands()
	if _ground:
		return _offset.x
	if unarmed():
		return _offset.x + deg_to_rad(_room.x)
	return _offset.x + _flank_angle()

func _flank_angle() -> float:
	var angle := _bearing() + _fit.flank_adjustment(_offset.x)
	return angle + signf(angle) * deg_to_rad(_room.x)

func _bearing() -> float:
	# Present the shield to the opponent and cut over its rim. Changing
	# flanks to bash would swing the animal's neck through the opponent.
	if _shield:
		if _mount == "giant_rat" and _fit.right:
			return deg_to_rad(-_bearings.x - 10.0)
		return deg_to_rad(-_bearings.x - (6.0 if _fit.set_back else 1.0))
	if _two_handed:
		return deg_to_rad(_bearings.z + _open_flank if _long else _bearings.y)
	# A chain needs room to go past the near shoulder on recovery.
	if (_equipment.x == 131 or (_equipment.x == 0 and _offhand == 131)) and _mount in ["giant_rat", "golden_plains_horse"]:
		return deg_to_rad((_bearings.x + 14.0) * (-1.0 if _equipment.x == 0 else 1.0))
	if _paired:
		if _mount == "giant_rat" and _fit.right and (_equipment.x in Reach.RIMS or _offhand in Reach.RIMS):
			return deg_to_rad(_bearings.x + 7.0)
		if _fit.set_back:
			return deg_to_rad(_bearings.x + 3.0)
		return deg_to_rad(_bearings.x)
	var angle := _bearings.x
	if _equipment.x == 0 and _fit.left and _mount in [
			"jadefeather_raptor", "giant_rat", "crystalback_tortoise", "golden_plains_horse"]:
		angle += 6.0
	if _equipment.x in [119, 120] and _mount in ["crystalback_tortoise", "moor_pony", "jadefeather_raptor"]:
		angle += 6.0
	return deg_to_rad(angle if _equipment.x > 0 else -angle)

## The short blades have less reach than the setback of these saddles.
## Take up that space once on entering guard, never on every swing.
func close_distance(approach := 0.0) -> float:
	var step := approach if _ground else minf(.385, _step_in + _fit.saddle_setback())
	if _ground:
		step -= _room.y
	elif unarmed():
		step = -_room.y
	elif _room.y > 0.0:
		step = minf(step, -_room.y)
	if _mount == "crystalback_tortoise" and _paired and _offhand == 143 \
			and not _ground and _target_height > .0 and _target_height < 1.34:
		step += .12
	if _short_reach():
		return _fit.close_guard(step, _target_height, _offset, _corner)
	var approach_offset := minf(Reach.FRONT_STEP, _offset.y) + (.36 if _corner else .0)
	return minf(.70 if _ground else .67, step + approach_offset)

func shield_strike() -> bool:
	return _shield and (clip_name == &"Technique_Shield_Bash" or (_unarmed and _striking))

func double_ended() -> bool:
	return _equipment.x in DOUBLE_ENDED

func trail_beat(action: StringName, time: float, duration: float) -> float:
	if action in TWIN and not mount_strike():
		return duration * (.46 * .45 if time < duration * .46 else .46 + .54 * .45)
	return contact

func unarmed() -> bool:
	return _unarmed and not _shield

func _active_weapon() -> int:
	return _offhand if left_strike else _equipment.x

func _low_strike() -> Vector3:
	if unarmed():
		return Vector3(7, 90, 0)
	if _unarmed or shield_strike():
		return Vector3(0 if _mount == "lantern_stag" else 12, 0, 0)
	var hand := _active_weapon()
	var row: Array = LOW_STRIKES.get(_mount, LOW_STRIKES.moor_pony)
	var motion := Motion.CUT
	if _two_handed:
		if hand in BROAD:
			return Vector3(0 if _mount == "lantern_stag" else 4, 0, 0)
		if not _long and clip_name == &"Technique_Thrust":
			return Vector3(10, 0, 0)
		motion = Motion.STAFF if double_ended() else (Motion.SPEAR if _long else Motion.HEAVY)
	elif _shield or (_paired and left_strike):
		motion = Motion.COVER if hand in BROAD or hand == 174 else Motion.CROSS
	elif hand not in [119, 120] and clip_name not in [&"Technique_Thrust", &"Technique_Precise", &"Technique_Charge_Strike"]:
		motion = Motion.BROAD_CUT if hand == 174 or hand in Reach.CLOSE_WEAPONS else Motion.SWORD
	if motion != Motion.CUT:
		_drive = WIDE_DRIVE[motion] if _wide else DRIVE[motion]
	if motion == Motion.STAFF and _mount == "giant_rat":
		# Drive past the ears and lower the front edge in the space outside the foreleg.
		_drive = [Vector3(-0.201, 0.323, 0.014), Vector4(-31.1, 15.8, 1.4, -4.3), Vector3(22.9, -37.5, 2.1)]
	var reach: Vector3 = row[motion]
	if _mount == "giant_rat" and motion == Motion.SPEAR:
		# The trident, saw lance and shield spear fan out around the
		# point. Keep their edges outside the ear and plant farther back.
		if hand in [136, 187]:
			reach = Vector3(58, 0, -54)
		elif hand == 193:
			reach = Vector3(62, -9, -78)
	if _equipment.y == 110: # Extra-long tower shield
		if _mount in ["giant_rat", "crystalback_tortoise"] and hand not in BROAD and not _fit.right and hand != 174:
			reach = Vector3(4, 0, 0)
		elif _mount == "rabbit" or _mount == "lantern_stag":
			reach.x -= 5
	if hand in [119, 120] and _mount == "lantern_stag":
		reach.x = minf(reach.x, 14)
	# Both weapons share the same footing, even if one grip is much shorter.
	if _paired:
		reach.z = .5 * (row[Motion.SWORD].z + row[Motion.CROSS].z)
		if _mount == "jadefeather_raptor":
			reach.z = 23
		elif _mount == "giant_rat":
			reach.z = -13
		elif _mount == "moor_pony":
			reach.z = 25
		if left_strike:
			match _mount:
				"giant_rat":
					reach.x = 37
					reach.y = 20
				"crystalback_tortoise": reach.y = 50
				"rabbit": reach.y = 15
				"cheetah": reach.y = 30
	# The segmented whip sword curves back below the wrist. Bring it
	# round the edge of the shell or alongside the long horse neck.
	if hand == 174:
		if _shield or (_paired and left_strike):
			reach.x = minf(reach.x, 27)
			reach.y = maxf(0.0, reach.y - 9)
			match _mount:
				"giant_rat":
					reach.x = 25
					reach.y = 8
				"crystalback_tortoise":
					reach.x = 24
					reach.y = 30
				"lantern_stag":
					reach.x = 34
				"cave_salamander":
					reach.x = 14
					reach.y = -10
		elif _mount == "crystalback_tortoise":
			reach.x = 36
			reach.y = -21
			if not _paired:
				reach.z = 25
		elif _mount == "golden_plains_horse" and not left_strike:
			reach.x = 32
			reach.y = -18
		elif _mount == "jadefeather_raptor":
			reach.x = 45 if left_strike else 21
			reach.y = -24 if left_strike else -15
			if not _paired:
				reach.z = -4 if left_strike else 38
	return reach

## Within a step, hand the attack to the mount below the rider's reach.
## Keep the same footing across both hands of a paired attack. Long shafts
## can still deliver a low point where a dagger or a shield cannot.
func _below_reach(height: float) -> bool:
	if height <= .40:
		return true
	if _two_handed and _long:
		return false
	if height <= .61:
		return true
	if _unarmed or _fit.right or _fit.left:
		return height < .83 + .32 * _rise
	if _equipment.x in BROAD or _offhand in BROAD or _equipment.y == 110:
		return height < .7 + .27 * _rise
	return false

## An unarmed rider gives the forward lane to the animal. A long
## muzzle sweeps back across that lane from the outside. The shorter
## pony steps toward its target while the rabbit strikes over both ears.
func _lead(height: float) -> Vector2:
	var high := smoothstep(1.2, 1.86, height)
	match _mount:
		"moor_pony": return Vector2(0.0, lerpf(-.06, -.205, high))
		"golden_plains_horse": return Vector2(19.0 * high, lerpf(.21, .39, high))
		"giant_rat": return Vector2(36.0, .455)
		"cheetah": return Vector2(24.0, .475)
		"crystalback_tortoise": return Vector2(0.0, .035)
		"cave_salamander": return Vector2(31.0, .445)
		"lantern_stag": return Vector2(0.0, lerpf(-.05, .255, high))
		"rabbit": return Vector2(0.0, .402)
	return Vector2.ZERO

## Keep the far side of the muzzle clear of the enemy. The sword can
## pass the near side of the neck at a different angle from the shaft
## of a two-handed weapon. Preserve this footing between blows, including
## a change of hand. Low strikes already have their own support profile.
## Values are the extra turn in degrees and the minimum setback in metres.
func _spacing(height: float) -> Vector2:
	if _ground:
		match _mount:
			"cave_salamander": return Vector2(0.0, .178 * smoothstep(.36, .57, height))
			"crystalback_tortoise": return Vector2(0.0, .096 * smoothstep(.39, .59, height))
			"giant_rat": return Vector2(0.0, .078 * smoothstep(.57, .8, height))
		return Vector2.ZERO
	if unarmed():
		return _lead(height)
	var size := smoothstep(.61, 1.12, height)
	var tall := smoothstep(1.4, 1.9, height)
	match _mount:
		"giant_rat":
			var angle := 10.0 if not _two_handed else 11.0
			var setback := .305 if not _two_handed else .35
			var room := maxf(.14, setback * smoothstep(.56, .85, height))
			return Vector2(angle * lerpf(.62, 1.0, size), room + .104 * tall)
		"cheetah":
			var room := .215 if _two_handed else .143
			return Vector2(5.0, room + .166 * tall) * size
		"golden_plains_horse":
			var room := .130 if _shield or _two_handed else .115
			return Vector2(4.0, room + .081 * tall) * size
		"jadefeather_raptor":
			if _shield:
				return Vector2(2, .10) * size
		"crystalback_tortoise", "cave_salamander":
			if _mount == "crystalback_tortoise" and _shield and _equipment.x == 143:
				return Vector2(.0, .048 * (1. - smoothstep(1.22, 1.34, height)))
			if height < 1.34:
				return Vector2(0.0, .213 if _mount == "crystalback_tortoise" else .15)
	return Vector2.ZERO

func prepare(height: float, diagonal: bool, can_plant := true, offset := Vector2.ZERO) -> void:
	_sync_hands()
	_target_height = height
	_ground = can_plant and _below_reach(height)
	_corner = diagonal
	_offset = offset
	_room = _spacing(height)

func ground_strike() -> bool:
	return _ground and _striking

func mount_strike() -> bool:
	return unarmed() or ground_strike()

func leads_left() -> bool:
	return _reverse if _ground else left_strike

## A high seat needs a deeper stroke against a mid-height opponent.
## Only the visual pose moves. The authoritative heading, range and
## contact clock still come from the same player action.
func aim(height: float, diagonal: bool, delta: float, can_plant := true, offset := Vector2.ZERO) -> void:
	if height <= 0.0:
		return
	prepare(height, diagonal, can_plant, offset)
	if _ground:
		_dip = 1.0
		_step_in = 0.0
		_open_flank = 0.0
		return
	var low := 1.0 - smoothstep(maxf(.41, .26 + .68 * _rise), 1.2 + 1.15 * _rise, height)
	var high := smoothstep(2.05, 2.90, height)
	var depth := deg_to_rad(_reach.x)
	_slope = move_toward(_slope, depth * low - .085 * high, delta * 4.4)
	_dip = move_toward(_dip, low, delta * 9.0)
	# Keep the same footing across a flurry, guard and recoil. A finishing
	# stroke keeps its reach even when the opponent has just disappeared.
	_open_flank = snappedf(22.0 * low, 1.0) if _mount == "giant_rat" and double_ended() else 0.0
	_step_in = snappedf(_reach.z * .01 * low, .025)

func release_stance() -> void:
	_target_height = 0.0
	_offset = Vector2.ZERO
	_room = Vector2.ZERO
	_step_in = 0.0
	_open_flank = 0.0
	_ground = false
	_corner = false

func low_cue() -> float:
	return _dip

func _stroke(reverse: bool) -> Array:
	if _shield or (_paired and left_strike):
		return Strike.WIDE_CROSS if _wide else Strike.CROSS
	if _two_handed:
		if _equipment.x in DOUBLE_ENDED:
			return Strike.WIDE_STAFF if _wide else Strike.STAFF
		if _long or clip_name == &"Technique_Thrust":
			return Strike.WIDE_SPEAR if _wide else Strike.SPEAR
		return Strike.WIDE_HEAVY if _wide else Strike.HEAVY
	if _unarmed:
		return Strike.WIDE_JAB if _wide else Strike.JAB
	if clip_name in [&"Technique_Thrust", &"Technique_Precise", &"Technique_Charge_Strike"] \
			or (_equipment.x in [119, 120] and not reverse):
		return Strike.WIDE_POINT if _wide else Strike.POINT
	if _wide:
		return Strike.WIDE_RETURN_CUT if reverse else Strike.WIDE_BLADE
	return Strike.RETURN_CUT if reverse else Strike.BLADE

func _plunge(beat: float) -> void:
	# Aim only the delivery. The windup and recovery meet the normal guard.
	var weight := _dip * smoothstep(-.54, 0.0, beat) * (1.0 - smoothstep(.024, .47, beat))
	if not _two_handed:
		weight = _dip * smoothstep(-.51, 0.0, beat) * (1.0 - smoothstep(.035, .48, beat))
	_path.palm += (_drive[0] as Vector3) * weight
	_path.angles += (_drive[1] as Vector4) * weight
	_path.torso += (_drive[2] as Vector3) * weight
	# Clear the high ridge along the salamander's back. The hooked tip
	# doubles back toward the rider even while the hand is well outside.
	if _mount == "cave_salamander":
		if _equipment.x == 174 and not _shield and not left_strike:
			_path.angles.y += 8.0 * weight
		elif _equipment.x == 190 or (_paired and left_strike):
			_path.palm.z -= .034 * weight
	elif _mount == "lantern_stag":
		# Let the basket and the pommel pass the shoulder on recovery.
		if _equipment.x in [116, 118] and not left_strike and not _shield:
			_path.palm.x -= .07 * weight
		elif _equipment.x == 144:
			_path.palm.z -= .029 * weight

## Cue the animal, then brace against its weight. Keep the shaft high
## and the shield outside the shoulder. Both hands retain their grips.
func _brace_for_strike(beat: float, reverse: bool) -> void:
	_path.sample(_stroke(reverse), -1.0)
	var drive := smoothstep(-.52, 0.0, beat)
	var wind := smoothstep(-.95, -.51, beat) * (1.0 - drive)
	var push := drive * (1.0 - smoothstep(.055, .68, beat))
	var side := -1.0 if reverse != left_strike else 1.0
	_path.torso += Vector3(-8.5, 5 * side, 3.0 * side) * wind
	_path.torso += Vector3(12.0, -6.0 * side, -4.0 * side) * push
	_path.palm += Vector3(-.018, .041, -.013) * wind + Vector3(-.025, .047, .025) * push
	_path.angles.y += 7.0 * wind + 4.0 * push
	_lean = 0.0
	_pass = 0.0
	_fold = 0.0
	_bash = 0.0
	_block = .65 * push

func _across() -> bool:
	return _shield or (_paired and left_strike)

func _short_reach() -> bool:
	return (_fit.right or _fit.left) and not _ground and _target_height > 0.0

func _stab_weight(beat: float) -> float:
	if not _striking or shield_strike() or not _short_reach() or not (_fit.left if left_strike else _fit.right):
		return 0.0
	var wind := -.88 if contact < .26 else -.64
	return smoothstep(wind, -.024, beat) * (1.0 - smoothstep(.047, .57, beat))

func _stab_drop() -> float:
	return clampf(.742 * _target_height - (1.0 + _rise), -.80, .19)

func _lean_axis() -> Vector3:
	var side := -1.0 if _shield or (_equipment.x == 0 and not _unarmed) else 1.0
	var forward := deg_to_rad(_reach.y) if _lean > 0.0 or unarmed() else 0.0
	var axis := Vector3(sin(forward), 0.0, cos(forward) * side)
	if _stab > 0.0:
		var yaw := _flank_angle() - .76 * _offset.x
		axis = axis.slerp(Vector3(cos(yaw), 0.0, sin(yaw)), _stab)
	return axis.normalized()

# Lateral offset from the centre of the target in rig metres. The
# trail tip is on the curved end of an open chain or the edge of a ring.
func _blade_offset(hand: int, across: bool) -> float:
	if across:
		return .048 if _mount == "giant_rat" and hand in Reach.SHORT_EDGES and _shield else .0
	match _mount:
		"golden_plains_horse":
			if hand == 131:
				return .034
			if hand == 184:
				return -.187
			return -.108
		"giant_rat":
			if hand == 131:
				return .042
			return -.114 if hand in Reach.RIMS else -.094
		"lantern_stag": return -.094
		"crystalback_tortoise": return .113 if hand in Reach.RIMS else .0
	return .0

func _aim_short_weapon(shoulder: Vector3, centre: Vector3) -> void:
	var across := _across()
	var side := -1.0 if left_strike else 1.0
	var yaw := _flank_angle()
	var toward := Vector3(-sin(yaw), .0, cos(yaw))
	var sideways := Vector3(toward.z, .0, -toward.x)
	var lean := Basis(_lean_axis(), _lean)
	var root := rig.get_bone_global_pose(_spine[0]).origin
	var arm := lean * (shoulder - root)
	var pivot := rig.to_local(actor._mount_visual.global_position)
	var hand := _active_weapon()
	var low := 1.0 - smoothstep(1.30, 1.60, _target_height)
	# Bend towards the target from the actual shoulder, allowing for
	# the slope of the saddle and a broad opponent's off-centre tile.
	var lane := .245 * _offset.x + _blade_offset(hand, across) * low * side
	var side_limit := .55
	if _fit.set_back and not across and not left_strike and _offset.x > .0:
		lane += .094 if hand in Reach.SHORT_EDGES else .0
		lane += 1.14 * _fit.shortfall
		side_limit += .102 if hand in Reach.SHORT_EDGES else .046
	var lateral := clampf(lane - (arm + root - pivot).dot(sideways), -side_limit, side_limit)
	var down := .148 * low if across and hand in Reach.SHORT_EDGES else .0
	var height := clampf(_stab_drop() - arm.y - down, -.849, .4)
	var direction := (toward * sqrt(maxf(.12, .866 * .866 - lateral * lateral - height * height))
		+ sideways * lateral + Vector3.UP * height).normalized()
	# Let the tip reach the mark with a bent elbow. The blade
	# crosses the forearm on opposite sides for the two guards.
	var cross := deg_to_rad((125. if _wide else 140.) if across else (-85. if _wide else -70.))
	var sweep := (sideways * side * sin(cross) + Vector3.UP * cos(cross)).slide(direction).normalized()
	var angle := deg_to_rad(30. if across else 28.)
	var pull := asin(.334 * sin(angle) / .596)
	var grip := lean.transposed() * (direction * cos(pull) - sweep * sin(pull))
	var blade := lean.transposed() * (direction * cos(angle) + sweep * sin(angle))
	_path.angles.z = lerpf(_path.angles.z, 40. if across else 47., _stab)
	_path.palm = _path.palm.lerp(shoulder - centre + .596 * grip, _stab)
	var arc := 4.0 * _stab * (1.0 - _stab)
	_path.palm += Vector3(side * (.136 if across else -.108), .037, -.043) * arc
	if across:
		_path.angles.z -= 13. * arc
		if _mount in ["golden_plains_horse", "lantern_stag"]:
			_path.angles.z -= 24. * smoothstep(.0, .58, _stab)
		elif _mount == "giant_rat":
			_path.angles.z -= 17. * smoothstep(.0, .58, _stab)
	var shaft := _direction(_path.angles.x, _path.angles.y).slerp(blade, _stab)
	_path.angles.x = rad_to_deg(atan2(shaft.x, shaft.z))
	_path.angles.y = rad_to_deg(asin(clampf(shaft.y, -1., 1.)))

# A curved weapon reaches around the near side of the target while
# its cutting edge turns down. Leave the guard and recovery untouched.
func _follow_curve(beat: float) -> void:
	var hand := _active_weapon()
	if hand == 174 and _shield and _mount == "jadefeather_raptor":
		_path.angles.x -= 12.0 * _dip * (1.0 - smoothstep(.04, .5, absf(beat)))
	if hand not in [143, 178] or _mount == "cave_salamander":
		return
	var turn := _dip * smoothstep(-.49, -.02, beat) * (1.0 - smoothstep(.12, .47, beat))
	if _across():
		match _mount:
			"moor_pony": _lean += .22 * turn
			"crystalback_tortoise", "giant_rat": _lean += .11 * turn
	else:
		_lean += (.36 if hand == 143 else .26) * turn
		_path.angles.y -= 12.0 * turn
		if _mount == "rabbit":
			_lean += .18 * turn

func _lean_to_reach() -> void:
	var across := _across()
	var dip := deg_to_rad(22.0 if across else 17.0) - atan2(_stab_drop(), 1.09)
	if _fit.set_back:
		dip += (.81 if _mount == "moor_pony" else .58) * absf(_offset.x)
		if not across and not left_strike and _offset.x > .0:
			dip += .74 * _fit.shortfall
	if across and _active_weapon() in Reach.SHORT_EDGES:
		var extra := .255
		match _mount:
			"giant_rat": extra = .132
			"lantern_stag": extra = .179
		dip += extra * (1.0 - smoothstep(1.30, 1.60, _target_height))
	_lean = lerpf(_lean, dip, _stab)
	var turn := Vector3(23, 61, -27) if across else Vector3(19, 25, 24)
	_path.torso = _path.torso.lerp(turn, _stab)

func _animate(action: StringName, time: float, duration: float) -> void:
	var phase := clampf(time / duration, 0.0, 1.0)
	var striking := action in ATTACKS
	var reverse := _reverse if clip_name == &"Technique_Flurry" else action in SECONDARY
	var beat := -1.0
	if striking:
		var hit := contact / duration
		if action in TWIN and not mount_strike():
			if phase >= .46:
				reverse = not reverse
				phase = (phase - .46) / .54
			else:
				phase /= .46
			if _reverse != reverse:
				_choose_hand(reverse)
			hit = .45
		beat = (phase - hit) / maxf(.001, hit if phase < hit else 1.0 - hit)
	_stab = _stab_weight(beat)
	if striking and _ground:
		_brace_for_strike(beat, reverse)
		return
	var bash := shield_strike()
	var backswing := reverse and (_shield or (_two_handed and not _long))
	_path.sample(_stroke(reverse), -1.0 if bash else (-beat if backswing else beat))
	_lean = _slope * smoothstep(-.77, 0.0, beat) * (1.0 - smoothstep(.05, .73, beat))
	if striking and not _drive.is_empty():
		_plunge(beat)
		if _dip > 0.0:
			_follow_curve(beat)
	if _stab > 0.0:
		_lean_to_reach()
	if striking and _mount == "giant_rat" and _equipment.y == 0:
		# The heel of an axe comes closest to this mount on the
		# backhand windup. Swing it around the shoulder before the cut.
		if _equipment.x in [125, 127, 130, 194] and reverse:
			var sweep := smoothstep(-.8, -.4, beat) * (1.0 - smoothstep(-.23, .09, beat))
			_path.palm += Vector3(-.061, .024, -.019) * sweep
		elif _equipment.x == 192:
			_path.palm.x -= .048 * (1.0 - smoothstep(.12, .5, absf(beat)))
	if striking and (_paired or _unarmed):
		var wind := 1.0 - smoothstep(.62, 1.0, absf(beat))
		_path.torso.y *= wind
		_path.torso.z *= wind
	# Let the long curved tip pass the guard on either side of impact.
	_pass = 0.0
	if _paired and left_strike and _offhand == 174:
		_pass = smoothstep(.05, .33, absf(beat)) * (1.0 - smoothstep(.61, .83, absf(beat)))
	_block = 0.0
	_bash = 0.0
	_fold = 1.0 - smoothstep(.39, .84, absf(beat)) if _shield and not bash else .0
	if bash:
		_bash = smoothstep(-.61, 0.0, beat) * (1.0 - smoothstep(.15, .67, beat))
		_block = smoothstep(-1.0, -.36, beat) * (1.0 - smoothstep(.26, 1.0, beat))
		_path.torso += Vector3(24, -21, -16) * _bash
	elif action == &"defend":
		_block = smoothstep(0.0, .25, phase) * (1.0 - smoothstep(.69, 1.0, phase))
		if clip_name in [&"Technique_Charge_Leap", &"Technique_Charge_Land"]:
			var leap := 1.0 - smoothstep(.0, .84, phase) if clip_name == &"Technique_Charge_Land" else smoothstep(0, .4, phase)
			_path.torso.x += 21.0 * leap
			if not _unarmed:
				_path.angles.y -= (9.0 if _two_handed else 21.0) * leap
				_path.palm.z += (.022 if _two_handed else .045) * leap
		elif clip_name in [&"Technique_Rally", &"Technique_Challenge"]:
			_path.torso.x -= 11.0 * _block
			_path.palm.y += (.14 if _unarmed or _two_handed else .30) * _block
			if not _unarmed:
				_path.angles.y += 17.0 * _block
		else:
			_path.torso += Vector3(10, -9, 0) * _block
			_path.palm.y += (.031 if _unarmed else .112) * _block
	elif action == &"pain":
		var recoil := smoothstep(0.0, .23, phase) * (1.0 - smoothstep(.26, .83, phase))
		_path.torso += Vector3(-14, 9, -7) * recoil
		_path.torso.x += 3.0 * sin(phase * TAU * 1.5) * phase
		_path.palm += Vector3(-.045, .048, -.036) * recoil
		_path.angles.y += 12.0 * recoil
	elif action == &"combat_idle":
		var breath := sin(TAU * phase)
		_path.palm += Vector3(.005 * breath, -.012 * breath, .011 * cos(TAU * phase))
		_path.angles.y += 2.6 * breath
		_path.torso.x += 1.5 * breath

func apply(action: StringName, time: float, duration: float, weight: float) -> bool:
	_sync_hands()
	_animate(action, time, duration)
	# Blend a held shaft as one object. Blending the solved arms separately
	# lets the supporting hand drift off the grip during the windup.
	if _carry and weight < 1.0:
		_path.palm = _held_palm.lerp(_path.palm, weight)
		_path.torso = _held_torso.lerp(_path.torso, weight)
		_path.angles = _held_angles.lerp(_path.angles, weight)
		_lean = lerpf(_held_lean, _lean, weight)
	var mirror := left_strike
	if mirror:
		_path.palm.x *= -1.0
		_path.angles.x *= -1.0
		_path.torso.y *= -1.0
		_path.torso.z *= -1.0
	# Distribute the turn, with the eyes tracking forward and down. Rotating
	# the spine in rig axes retains seat motion and never translates a joint.
	var turn := _path.torso * (PI / 180.0)
	_rotate(_spine[0], turn * .34)
	_rotate(_spine[1], turn * .37)
	_rotate(_spine[2], turn * .29)
	var bearing: float = actor._mount_visual.rotation.y
	_rotate(_neck, turn * Vector3(-.47, -.77, -.59) + Vector3(.46 if _ground else .13, -.7 * bearing, 0))
	var right := rig.get_bone_global_pose(_right.x).origin
	var left := rig.get_bone_global_pose(_left.x).origin
	var centre := (right + left) * .5
	if _stab > 0.0:
		_aim_short_weapon(left if mirror else right, centre)
	var grip := centre + _path.palm
	var shaft := _direction(_path.angles.x, _path.angles.y)
	var swivel := deg_to_rad(_path.angles.z)
	if mirror:
		Arms.place(rig, _left, left, Grip.LEFT_PALM, grip, shaft, swivel, 1.0)
		if _paired:
			var held := _path.cover
			held.x = -held.x
			held.y += (.224 if _mount == "lantern_stag" else .116) * _stab
			var angles := _path.cover_angles
			Arms.place(rig, _right, right, Arms.RIGHT_PALM, centre + held,
				_direction(-angles.x, angles.y), deg_to_rad(angles.z), 1.0)
		else:
			_guard(_right, right, centre, -1.0)
	else:
		Arms.place(rig, _right, right, Arms.RIGHT_PALM, grip, shaft, swivel, 1.0)
		if _two_handed:
			Arms.place(rig, _left, left, Grip.LEFT_PALM, grip - shaft * _gap, shaft, deg_to_rad(_path.angles.w), 1.0)
		elif _shield:
			var shield := Vector3(.359, -.178, .345) + Vector3(-.012, .151, .064) * _block
			shield += Vector3(.059, -.29, .102) * _bash
			shield = shield.lerp(Vector3(.529, -.254, -.135), _fold)
			Arms.place(rig, _left, left, Grip.LEFT_PALM, centre + shield, Vector3.UP, deg_to_rad(34.0 + 20.0 * _block + 14.0 * _fold), 1.0)
			var spread := _guard_turn
			if _wide:
				spread.y += deg_to_rad(11.0 * _block + 4.0 * _bash)
				spread.z += deg_to_rad(8.0 * _bash)
				if _mount == "lantern_stag":
					spread.y += deg_to_rad(7.0 * _block)
					spread.z += deg_to_rad(3.0 * _block)
			elif _mount == "giant_rat" and _equipment.y == 110:
				spread.z += deg_to_rad(2.0 * _bash)
			spread.x += deg_to_rad(8.0 * _bash)
			spread.y += deg_to_rad(17.0 * _fold)
			_rotate(_left.x, spread)
			_guard_basis = Basis.from_euler(spread)
		else:
			_guard(_left, left, centre, 1.0)
	# Incline the whole arm solution through the waist, retaining the two
	# grips and the guard. The legs stay fixed to the irons.
	if _lean != 0.0:
		# Lean toward the open flank. A rider guiding an unarmed strike
		# follows the mount's forward motion.
		var axis := _lean_axis()
		_rotate(_spine[0], Basis(axis, _lean).get_euler())
		if _lean > .2:
			_rotate(_neck, Basis(axis, -(_lean - .2) * .49).get_euler())
	_clear_knee(mirror)
	if _shield and _fold > 0.0:
		_lower_guard_elbow()
	if actor.hand_detail_full():
		for pair: Array in _fingers:
			rig.set_bone_pose_rotation(pair[0], pair[1])
	return _carry

## As the shield folds back, the elbow can cross the trailing edge of
## the cape. Lower it around the shoulder-to-wrist axis, leaving both the
## shield hand and the weapon strike on their original paths.
func _lower_guard_elbow() -> void:
	var shoulder := rig.get_bone_global_pose(_left.x).origin
	var elbow := rig.get_bone_global_pose(_left.y).origin
	var hand := rig.get_bone_global_pose(_left.z)
	var back := rig.get_bone_global_pose(_spine[2]).basis
	var frame := rig.get_bone_global_rest(_spine[2]).basis * back.transposed()
	var local := frame * (elbow - shoulder)
	var ease := 1.0 - pow(1.0 - _fold, 3)
	var bend := clampf(.50 - 1.6 * local.z, 0.0, .84) * ease
	var axis := (hand.origin - shoulder).normalized()
	if axis.is_zero_approx():
		return
	elbow = shoulder + (elbow - shoulder).rotated(axis, -bend)
	Arms.orient_arm(rig, _left, shoulder, elbow, hand.origin, hand.basis, 1.0)

func _clear_knee(mirror: bool) -> void:
	if _two_handed or _shield:
		return
	# During the left-hand cut, the right elbow folds back under
	# the shoulder. Keep the butt of a heavy weapon clear of the thigh.
	if _paired and mirror:
		if _equipment.x in BROAD:
			_open_elbow(_right, Arms.RIGHT_PALM, -8, -24)
		elif _equipment.x == 174:
			_open_elbow(_right, Arms.RIGHT_PALM, -2, -4)
		if _pass > 0.0:
			_rotate(_right.x, Vector3.UP * deg_to_rad(-16.0 * _pass))
		return
	var hand := _active_weapon()
	var broad := hand in BROAD
	if not broad and not (_mount == "lantern_stag" and not _drive.is_empty()):
		return
	var arm := _left if mirror else _right
	var grip := Grip.LEFT_PALM if mirror else Arms.RIGHT_PALM
	var side := 1.0 if mirror else -1.0
	_open_elbow(arm, grip, 6 * side, 18 * side if broad else 0.0)

func _open_elbow(arm: Vector3i, grip: Vector3, yaw: float, roll: float) -> void:
	var palm := rig.get_bone_global_pose(arm.z) * grip
	var drop := rig.get_bone_global_pose(arm.x).origin.y - palm.y
	var swing := smoothstep(.09, .36, drop) * (PI / 180.0)
	_rotate(arm.x, Vector3(0, yaw, roll) * swing)

func fit_props() -> void:
	if is_instance_valid(actor._weapon_carry):
		actor._weapon_carry.call("fit_mounted_guard", _block, _bash, _guard_basis)

func _guard(arm: Vector3i, shoulder: Vector3, centre: Vector3, side: float) -> void:
	var palm := Grip.LEFT_PALM if side > 0 else Arms.RIGHT_PALM
	var rest := Vector3(.158 * side, -.285, .348)
	var angle := 17.0
	if _mount == "lantern_stag":
		rest.x += .058 * side
	var shaft := _direction(18.0 * side, 74.0)
	if _paired or _unarmed:
		# Both hands converge on the same guard at a flurry handoff.
		var key: Array = Strike.WIDE_GUARD if _wide else Strike.GUARD
		if _unarmed:
			key = Strike.WIDE_FIST if _wide else Strike.FIST
		rest = key[0]
		rest.x *= -side
		rest.y += (.031 if _unarmed else .078) * _block
		if _mount == "rabbit" and _paired:
			rest.x += .036 * side
		angle = key[1].z
		shaft = _direction(-side * key[1].x, key[1].y)
	# Raise the free wrist away from the neck as the other hand extends.
	if _stab > 0.0:
		if _paired:
			rest += Vector3(.125, .095, -.107) * _stab
			shaft = shaft.slerp(_direction(71., 74.), _stab)
		else:
			rest += Vector3(.18 * side, .195, -.134) * _stab
	Arms.place(rig, arm, shoulder, palm, centre + rest, shaft, deg_to_rad(angle), 1.0)

func _rotate(bone: int, rotation: Vector3) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis.orthonormalized()
	var delta := parent.transposed() * Basis.from_euler(rotation) * parent
	rig.set_bone_pose_rotation(bone, (delta.get_rotation_quaternion() * rig.get_bone_pose_rotation(bone)).normalized())

static func _direction(yaw: float, pitch: float) -> Vector3:
	var y := deg_to_rad(yaw)
	var p := deg_to_rad(pitch)
	return Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p))
