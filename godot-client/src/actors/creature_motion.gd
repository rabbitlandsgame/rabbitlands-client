extends SkeletonModifier3D
## An additive layer on the actor's animation clock. No timers, world
## motion or changes to the skeleton at rest. A held or parked body keeps
## its exact phase. Each actor in a group listens on a different beat.
const Gestures := preload("res://src/actors/creature_gestures.gd")
const Habit := Gestures.Habit
const Mimic := preload("res://src/actors/mimic_jaw.gd")
const Magic := preload("res://src/actors/creature_magic.gd")
const Swim := preload("res://src/actors/creature_swim.gd")
const Guard := preload("res://src/actors/creature_guard.gd")

var _rig: Skeleton3D
var _actor: ReplicatedActor3D
var _player: AnimationPlayer
var _head := PackedInt32Array()
var _tail := PackedInt32Array()
var _pair := PackedInt32Array()
var _bird_rig := false
var _magic_pose: Magic
var _swim_pose: Swim
var _guard_pose: Guard
var _armored := false
var _habit: int
var _intensity := 1.0
var _gaze_scale := 1.0
var _clock := 0.0
var _notice_at := -60.0
var _noticed_yaw := 0.0
var _brace_at := -60.0
var _brace_duration := .6
var _jolt_at := -60.0
var _tempo := 1.0
var _side := 1.0
var _strike_side := 1.0
var _flinch_side := 1.0
var _action := &""
var _fade := 0.0
var _elapsed := 0.0
var _aim := Vector3.ZERO
var _sweep := Vector2.ZERO
var _listen := Vector2.ZERO
var _from_aim := Vector3.ZERO
var _from_sweep := Vector2.ZERO
var _from_listen := Vector2.ZERO
var _axes := Basis.IDENTITY

func setup(actor: ReplicatedActor3D, id: String) -> void:
	_actor = actor
	_player = actor.animation_player
	_rig = actor.get_skeleton()
	var profile: Array = Gestures.RIGS[id]
	if id == "sapling_sprite" and _rig.find_bone("RL_Sapling_stem") >= 0:
		profile = [Habit.BOUGH, ["RL_Sapling_neck", "RL_Sapling_head"], ["RL_Sapling_trunk", "RL_Sapling_chest"],
			["RL_Sapling_elbow_l", "RL_Sapling_elbow_r"]]
	elif id == "arcane_crystal_automaton" and _rig.find_bone("RL_Automaton_case") >= 0:
		profile = [Habit.FLOATING, ["RL_Automaton_collar", "RL_Automaton_axis"], []]
	_habit = profile[0]
	if _habit in Guard.BEHAVIOURS:
		_guard_pose = Guard.new(_habit)
	elif _habit in Swim.BEHAVIOURS:
		_swim_pose = Swim.new(_habit)
	elif _habit in Magic.BEHAVIOURS:
		_magic_pose = Magic.new(_habit)
	_bird_rig = _habit in [Habit.GROUND_BIRD, Habit.CORVID, Habit.DISPLAY, Habit.WATERFOWL, Habit.OWL]
	_armored = _habit in [Habit.CLAW, Habit.STING, Habit.PALP, Habit.MANDIBLE, Habit.MANTIS]
	_head = _chain(profile[1])
	_tail = _chain(profile[2])
	if profile.size() > 3:
		_pair = _chain(profile[3])
	if profile.size() > 4:
		_intensity = profile[4]
	if profile.size() > 5:
		_gaze_scale = profile[5]
	if _habit == Habit.MIMIC and not Mimic.apply(actor._native_model, _rig):
		_intensity = .0
	var seed_value := hash([id, actor.actor_id])
	_clock = float(seed_value % 1831) * .01
	_tempo = .92 + float((seed_value >> 12) % 17) * .01
	_side = -1.0 if seed_value & 1 else 1.0
	_strike_side = _side
	_flinch_side = _side

func _chain(names: Array) -> PackedInt32Array:
	var result := PackedInt32Array()
	for joint: String in names:
		var index := _rig.find_bone(joint)
		if index < 0:
			return PackedInt32Array()
		result.append(index)
	return result

func start(action: StringName, blend: float) -> void:
	if _guard_pose != null:
		_guard_pose.begin()
	_from_aim = _aim
	_from_sweep = _sweep
	_from_listen = _listen
	_elapsed = 0.0
	_fade = blend
	_action = action
	if action not in [&"idle", &"turn", &"alternate_idle", &"walk"]:
		_notice_at = -60.0
	if action != &"combat_idle": _brace_at = -60.0
	_jolt_at = -60.0
	if action in [&"attack_primary", &"attack_secondary"]:
		_strike_side = -_strike_side
		_side = _strike_side
	elif action == &"pain":
		_flinch_side = -_flinch_side
		_side = _flinch_side
	active = action not in [&"death", &"sit", &"stand", &"seated_idle"]

func _process_modification_with_delta(delta: float) -> void:
	if not is_instance_valid(_player) or not _player.active or not _player.is_playing() \
			or _actor._cinematic_active or _player.assigned_animation == &"RESET":
		return
	if delta > 0.0:
		_clock += delta * _tempo
		# animation_finished selects the next action before the rig is
		# drawn. That last attack frame still has the old support pose.
		# Start raising the guard on its first real player tick.
		if _elapsed > .0 or _player.current_animation_position > .00001:
			_elapsed += delta
	# A late or reduced-rate update can land well into a strike on
	# the first evaluated frame. Never carry the previous guard pose
	# over the point of contact (in particular the scorpion's tail).
	if _elapsed < _fade and _action in [&"attack_primary", &"attack_secondary"]:
		var age := _player.current_animation_position - _player.get_section_start_time()
		_elapsed = maxf(_elapsed, age / maxf(.01, absf(_player.get_playing_speed())))
	var phase := _player.current_animation_position / maxf(.001, _player.current_animation_length)
	_aim = Vector3.ZERO
	_sweep = Vector2.ZERO
	_listen = Vector2.ZERO
	var listening := _action == &"walk" and _clock - _notice_at < 2.2
	if not listening and _action not in [&"idle", &"alternate_idle", &"turn", &"combat_idle",
			&"attack_primary", &"attack_secondary", &"pain"] and _elapsed >= _fade:
		active = false
		return
	if _guard_pose != null:
		_guard_pose.sample(_action, phase, _clock, _side)
		_aim = _guard_pose.gaze
		_sweep = _guard_pose.chest
		_listen = _guard_pose.arms * _intensity
	elif _magic_pose != null:
		_magic_pose.sample(_action, phase, _clock, _side)
		_aim = _magic_pose.gaze
		_sweep = _magic_pose.sweep
		_listen = _magic_pose.pair * _intensity
	elif _swim_pose != null:
		_swim_pose.sample(_action, phase, _clock, _side)
		_aim = _swim_pose.gaze
		_sweep = _swim_pose.stroke
		_listen = _swim_pose.fins * _intensity
	elif _bird_rig:
		_bird(phase)
	elif _habit in [Habit.MOTH, Habit.HUNTER]:
		_flight(phase)
	elif _habit == Habit.TRUNK:
		_elephant(phase)
	elif _armored:
		_carapace(phase)
	else:
		match _action:
			&"idle", &"turn", &"alternate_idle":
				_listen_idle()
			&"walk":
				# Let the existing gait carry the body. Just lift the head.
				if listening: _notice_pose(.62)
			&"combat_idle":
				_guard()
			&"pain":
				_flinch(phase)
			&"attack_primary", &"attack_secondary":
				_attack(phase)
	_aim *= _intensity * _gaze_scale
	if _bird_rig:
		_listen *= _intensity
		_sweep *= _intensity
	else:
		_sweep *= .83 * _intensity
	if _elapsed < _fade:
		var q := smoothstep(0.0, _fade, _elapsed)
		if _guard_pose != null:
			_guard_pose.blend(q)
		_aim = _from_aim.lerp(_aim, q)
		_sweep = _from_sweep.lerp(_sweep, q)
		_listen = _from_listen.lerp(_listen, q)
	_axes = _rig.global_basis.orthonormalized().transposed() * _actor.global_basis.orthonormalized()
	_pose()

static func _pulse(t: float, start_time: float, peak: float, release: float, end: float) -> float:
	return smoothstep(start_time, peak, t) * (1.0 - smoothstep(release, end, t))

## A nearby passer-by interrupts foraging with a short, bounded glance.
## Stay on the animation clock so paused bodies never accrue gestures.
func notice(local: Vector3) -> void:
	if _habit not in [Habit.HARE, Habit.GRAZE, Habit.HOUND, Habit.NOSE, Habit.BURROW] \
			or _action not in [&"idle", &"turn", &"alternate_idle", &"walk"] \
			or local.z > maxf(.6, absf(local.x) * .6) or _clock - _notice_at < 12.0:
		return
	_noticed_yaw = clampf(rad_to_deg(atan2(-local.x, -local.z)), -25, 25)
	_notice_at = _clock
	active = true

func brace(seconds: float) -> void:
	if _action == &"combat_idle":
		_brace_at = _clock
		_brace_duration = maxf(.1, seconds * _tempo)

func jolt() -> void:
	# A full pain clip would cancel this strike. Only add the small
	# upper-body follow-through to a grounded animal already attacking.
	if _action in [&"attack_primary", &"attack_secondary"] and _clock - _jolt_at >= .32:
		_jolt_at = _clock

func _listen_idle() -> void:
	var t := _clock
	var cycle := fmod(t, 8.8)
	var check := _pulse(cycle, .28, .89, 1.48, 2.26)
	var glance := _pulse(cycle, 2.27, 2.62, 3.08, 3.82)
	var dip := _pulse(cycle, 4.16, 5.21, 6.36, 7.3)
	var notice := _pulse(cycle, 7.16, 7.51, 7.65, 8.54)
	var sniff := dip * sin(13.3 * t)
	var breath := sin(2.42 * t)
	var lift := 4.0 * check + 6.0 * notice
	var turn := 19.0 * check - 12.0 * glance + sin(t * 1.8) * 2.5
	var tilt := check * 3.0 - glance * 2.4
	var swish := sin(2.65 * t) * (6.0 + 12.0 * glance)
	match _habit:
		Habit.GRAZE:
			lift -= 19.0 * dip + sniff
			turn -= 5.0 * dip
			swish = sin(5.7 * t) * (3.0 + 19.0 * dip)
		Habit.TUSK:
			lift += 2.2 * sniff - 5.0 * dip
			turn *= .62
			tilt *= 1.7
		Habit.PROWL:
			lift = 2.0 * check - 5.0 * dip + 3.0 * notice
			turn += 9.0 * dip
			swish = sin(1.73 * t) * (11.0 + 7.0 * check)
		Habit.HOUND:
			lift += 1.5 * sniff - 7.0 * dip
			tilt += 6.2 * check
			swish += 9.0 * check * sin(t * 6.4)
		Habit.HARE, Habit.NOSE:
			# Short double checks with the ears or whiskers still for a
			# moment between them. The second turn is deliberately smaller.
			var prick := _pulse(cycle, .14, .38, 1.21, 1.65)
			var swivel := _pulse(cycle, 1.69, 1.88, 2.12, 2.5)
			var scent := _pulse(cycle, 3.2, 3.61, 4.7, 5.2)
			var search := _pulse(cycle, 5.7, 6.13, 6.44, 6.83)
			lift = 8.0 * prick + 3.0 * notice - 10.5 * scent + 2.2 * (scent + search) * sin(t * 17.)
			turn = 14.0 * prick - 10.5 * swivel + 6.5 * scent - 13.5 * search
			tilt = 4.5 * prick - 3.8 * swivel - 6.0 * notice + sin(t * 3.2)
			swish = 8.0 * sin(6.75 * t) * (prick + search) + 4.0 * sin(t * 2.7)
			if _habit == Habit.NOSE:
				lift -= 3.0
				turn *= .73
		Habit.SHELL:
			lift = 9.5 * check - 3.5 * dip + 2.0 * notice
			turn = 13.0 * check - 8.5 * glance + 5.0 * sin(1.08 * t)
			tilt = -4.0 * glance
			swish = 7.5 * sin(1.47 * t)
		Habit.LIZARD:
			var bob := _pulse(cycle, 3.92, 4.13, 4.25, 4.58) + .75 * _pulse(cycle, 4.6, 4.78, 4.87, 5.16)
			lift = 4.0 * check - 6.5 * bob + 2.0 * notice
			turn = 15.0 * check - 12.5 * _pulse(cycle, 2.18, 2.42, 4.96, 5.47) + 7.0 * notice
			tilt = 3.0 * turn / 15.0
			swish = -8.0 * sin(t * 1.24) - check * 6.0
		Habit.BURROW, Habit.SCENT:
			lift += sniff * 3.0 - dip * 8.0 + check * 5.0
			turn += 7.0 * dip + 3.2 * sniff
			tilt += 3.8 * notice
	_aim = Vector3(lift + 1.7 * breath, _side * turn, _side * tilt)
	_sweep = Vector2(-1.6 - 1.5 * sin(t * 3.5), _side * swish)
	_listen = Vector2(_pulse(cycle, .05, .19, .23, .53), _pulse(cycle, 2.06, 2.21, 2.3, 2.54)) * 17.0
	_notice_pose(1.0)

func _notice_pose(strength: float) -> void:
	var age := _clock - _notice_at
	if age >= 0.0 and age < 2.2:
		var focus := _pulse(age, .0, .29, 1.26, 2.2) * strength
		var pitch := 10.0 if _habit in [Habit.GRAZE, Habit.HARE] else 6.0
		_aim = _aim.lerp(Vector3(pitch + sin(_clock * 3.0), _noticed_yaw, -0.15 * _noticed_yaw), focus)
		_listen += Vector2(_pulse(age, .0, .12, .19, .47), _pulse(age, .1, .24, .35, .58)) * 14.0 * strength
		_sweep.y *= 1.0 - .78 * focus

func _bird(phase: float) -> void:
	# Lift from the collar before the head settles. Birds scan in short
	# holds. A slower breast movement and folded wing shuffle follow.
	var t := _clock
	var cycle := fmod(t, 7.6)
	var one := _pulse(cycle, .24, .48, 1.13, 1.51)
	var two := _pulse(cycle, 1.56, 1.83, 2.49, 2.94)
	var tip := _pulse(cycle, 3.11, 3.64, 4.1, 4.68)
	var peck := _pulse(cycle, 4.89, 5.16, 5.23, 5.65)
	var lift := _pulse(cycle, 5.43, 5.81, 6.29, 6.74)
	var tuck := _pulse(cycle, 6.24, 6.46, 6.5, 6.94)
	var breath := sin(t * 3.42)
	var still := _action in [&"idle", &"turn", &"alternate_idle"]
	var watch := _action == &"combat_idle"
	if still:
		_aim = Vector3(3.0 * one - 11.0 * tip - 16.0 * peck + 6.5 * lift,
			_side * (26.0 * one - 19.0 * two + 7.0 * tip), _side * (one * 3.0 - two * 6.0))
		match _habit:
			Habit.CORVID:
				_aim.z += _side * 12.0 * tip
				_aim.y += _side * (11.0 * one + 9.0 * tip)
			Habit.WATERFOWL:
				_aim.x = 4.0 * two - 9.0 * tip + 5.5 * lift
				_aim.y += _side * (12.0 * lift + 4.0 * sin(2.41 * t))
			Habit.OWL:
				_aim.y *= 1.62
				_aim.z *= 2.3
				_aim.x = 4.0 * two - 10.0 * tip
		_aim.x += 1.45 * breath
		_sweep = Vector2(.85 * breath + 1.7 * tuck, _side * (one - two))
		_listen = Vector2(tuck * 2.5, tuck * 2.2)
	elif watch:
		_aim = Vector3(-5.5 + 2.35 * breath, _side * (6.0 * one - 7.0 * two + 3.0 * sin(2.5 * t)), 2.5 * lift)
		_sweep = Vector2(.94 * breath, 0.0)
		_listen = Vector2.ONE * (.92 + .65 * breath)
	elif _action in [&"attack_primary", &"attack_secondary", &"pain"]:
		var beat := _pulse(phase, .0, .18, .21, .38)
		_aim = Vector3(3.8, 5.0 * _side, 1.5) * beat
		_listen = Vector2.ONE * beat * 1.7
	if _habit == Habit.DISPLAY and (still or watch):
		_sweep = Vector2(-1.8 - 3.5 * lift, sin(t * 1.8) * (2.2 + 4.0 * tuck))

func _carapace(phase: float) -> void:
	# Work above the planted walking legs. The native lunge owns contact.
	# A raised counter-claw and the return stroke alternate between rounds.
	var cycle := fmod(_clock, 6.4)
	var test := _pulse(cycle, .13, .79, .98, 1.65)
	var feel := _pulse(cycle, 1.37, 1.61, 2.63, 3.35)
	var warn := _pulse(cycle, 4.3, 4.85, 5.14, 5.9)
	var twitch := _pulse(cycle, 2.01, 2.13, 2.17, 2.32) + _pulse(cycle, 2.37, 2.48, 2.59, 2.83)
	var swing := sin(3.17 * _clock)
	var left := 0.0
	var right := 0.0
	var lift := 0.0
	var yaw := 0.0
	var sting := 0.0
	match _action:
		&"idle", &"turn", &"alternate_idle":
			left = 7.5 * test + 4.5 * warn + 2.0 * twitch
			right = 5.0 * feel + 4.0 * twitch + 3.5 * warn
			lift = 3.5 * test - 1.8 * feel + 1.0 * swing
			yaw = 6.5 * test - 5.0 * feel + 2.5 * twitch
			sting = 8.0 * test - 5.0 * feel + 2.25 * swing
		&"combat_idle":
			left = 6.0 + 2.3 * swing + 3.5 * test
			right = 3.5 - 1.6 * swing + 4.5 * feel
			lift = 2.8 + 1.5 * swing
			yaw = 3.0 * sin(_clock * 2.37)
			sting = -7.0 + 3.5 * swing
		&"pain":
			var recoil := _pulse(phase, .0, .2, .27, .74)
			left = 8.5 * recoil
			right = 3.0 * recoil
			lift = 5.0 * recoil
			yaw = -6.0 * recoil
			sting = 9.0 * recoil
		&"attack_primary", &"attack_secondary":
			var rear := _pulse(phase, .0, .15, .19, .32)
			var recover := _pulse(phase, .57, .73, .76, .97)
			left = 4.2 * rear
			right = 4.5 * recover + rear
			lift = 2.4 * rear
			yaw = 1.75 * (rear - recover)
			sting = 3.5 * recover
		_:
			return
	_aim = Vector3(lift, yaw * _side, .38 * yaw * _side)
	_listen = Vector2(left, right) if _side > 0.0 else Vector2(right, left)
	match _habit:
		Habit.PALP:
			_aim *= .28
			_listen *= 1.6
		Habit.MANDIBLE:
			# Keep the two teeth moving as a pair until they settle.
			_listen = Vector2.ONE * (left + right) * .60
		Habit.MANTIS:
			_aim *= 1.5
		Habit.STING:
			_sweep = Vector2(sting, yaw * 1.6 * _side)
	_listen *= _intensity

func _flight(phase: float) -> void:
	# Float into a turn, steady the gaze, then bank in the opposite
	# direction. Leave the actual wingbeat cycle and dive to the clip.
	var t := fmod(_clock, 7.5)
	var first := _pulse(t, .1, 1.35, 1.92, 2.8)
	var second := _pulse(t, 1.95, 3.1, 4.13, 5.34)
	var focus := _pulse(t, 5.01, 5.41, 5.72, 6.36)
	var breath := sin(_clock * 2.1)
	var lift := 0.0
	var angle := 0.0
	var bank := 0.0
	var flare := 0.0
	match _action:
		&"idle", &"turn", &"alternate_idle":
			lift = 3.6 * first - 5.8 * focus + breath
			angle = 14.0 * first - 11.0 * second
			bank = 5.0 * _pulse(t, .0, .63, 1.26, 2.0) - 7.5 * _pulse(t, 1.6, 2.35, 2.85, 3.84)
			flare = 2.0 * focus + .85 * breath
		&"combat_idle":
			lift = -4.5 + breath
			angle = 4.6 * breath
			flare = 2.3 + 1.5 * first + 1.25 * second
			bank = sin(_clock * 3.25) * 2.8
		&"pain":
			var catch := _pulse(phase, .0, .18, .25, .79)
			lift = 6.5 * catch
			angle = -5.0 * catch
			bank = 8.0 * catch
			flare = -2.0 * catch
		&"attack_primary", &"attack_secondary":
			var gather := _pulse(phase, .0, .12, .19, .36)
			var brake := _pulse(phase, .51, .68, .74, .94)
			lift = 2.6 * gather + 1.6 * brake
			angle = 3.0 * (gather - brake)
			bank = 6.0 * gather - 8.5 * brake
			flare = 2.25 * brake
		_:
			return
	_aim = Vector3(lift, _side * angle, -_side * bank * .54)
	if _habit == Habit.MOTH:
		_sweep = Vector2(_side * angle * .35, _side * bank)
		_listen = Vector2(4.2 * flare + bank, 4.2 * flare - bank)
	else:
		_sweep = Vector2(-absf(flare), _side * (bank - angle * .6 + breath * 3.6))
		_listen = Vector2(flare + bank * .28, flare - bank * .28)
	_listen *= _intensity

func _elephant(phase: float) -> void:
	# The free tip curls back toward the body. A warning fan of the
	# ears starts on one side, then both cheeks settle against the neck.
	var t := fmod(_clock, 9.4)
	var curl := _pulse(t, 1.2, 2.43, 3.32, 4.76)
	var air := _pulse(t, 5.22, 6.13, 6.61, 7.46)
	var fan := _pulse(t, 5.9, 6.63, 6.79, 7.52)
	var swing := sin(1.85 * _clock)
	match _action:
		&"idle", &"turn", &"alternate_idle":
			_aim = Vector3(6.0 * air + 2.0 * swing, _side * (12.0 * curl - 9.0 * air), 0.0)
			_sweep = Vector2(19.0 * air - 41.0 * curl, _side * (6.0 * swing + 6.0 * curl))
			_listen = Vector2(air * 12.0 + 3.5 * curl, fan * 11.0)
		&"combat_idle":
			_aim = Vector3(6.0 + 2.0 * swing, _side * 5.0 * swing, 0.0)
			_sweep = Vector2(-17.0 - 7.0 * swing, 4.0 * _side * sin(_clock * 2.6))
			_listen = Vector2.ONE * (8.0 + 2.4 * swing)
		&"pain":
			_flinch(phase)
			_sweep.x *= 4.5
			_listen *= .6
		&"attack_primary", &"attack_secondary":
			_attack(phase)
			_sweep = Vector2(-_listen.x, _sweep.y * .3)

func _guard() -> void:
	var pace := _clock * 3.82
	var focus := sin(pace)
	var air := cos(pace * .49)
	var low := -4.0 if _habit in [Habit.HOUND, Habit.PROWL, Habit.TUSK] else -8.5
	_aim = Vector3(low + 1.9 * focus, _side * (air * 4.5 + 2.5), air * 2.2)
	_sweep = Vector2(-3.0, 9.5 * sin(pace * .76))
	_listen = Vector2(4.0 + 3.0 * focus, 5.0 - 2.0 * focus)
	var load := _pulse((_clock - _brace_at) / _brace_duration, .0, .38, .84, 1.12)
	_aim.x -= 5.8 * load
	_aim.y *= 1.0 - load
	_sweep.y *= 1.0 - load
	_listen += Vector2.ONE * 8.0 * load

func _flinch(phase: float) -> void:
	var recoil := _pulse(phase, .0, .18, .24, .66)
	var catch := _pulse(phase, .34, .62, .68, 1.0)
	_aim = Vector3(12.4 * recoil - 4.0 * catch, _side * (-9.0 * recoil + 3.0 * catch),
		_side * (5.0 * recoil - 1.8 * catch))
	_sweep = Vector2(-4.0 * recoil, 11.0 * _side * (recoil - catch))
	_listen = Vector2.ONE * recoil * 18.0

func _attack(phase: float) -> void:
	var brace := _pulse(phase, .0, .18, .23, .41)
	var pull := _pulse(phase, .42, .61, .65, .9)
	_aim = Vector3(2.0 * brace, _side * (5.0 * brace - 4.0 * pull), _side * 2.0 * brace)
	_sweep = Vector2(0.0, _side * (-10.0 * brace + 12.0 * pull))
	_listen = Vector2.ONE * (12.0 * brace + 7.0 * pull)
	var age := (_clock - _jolt_at) / _tempo
	if age < .30:
		var impact := _pulse(age, 0.0, .055, .075, .23) - .28 * _pulse(age, .1, .21, .23, .30)
		# Keep the authored bite on its target during contact.
		impact *= 1.0 - _pulse(phase, .19, .31, .46, .55)
		_aim += Vector3(6.0, -_side * 4.5, _side * 3.0) * impact

func _bend_rings() -> void:
	# The front rings are siblings. Integrate a turn along the row of
	# hinges without stretching their spacing or tipping the belly.
	if _head.size() < 2 or absf(_aim.y) < .001:
		return
	var parent := _rig.get_bone_parent(_head[0])
	var frame := _rig.get_bone_global_pose(parent).basis
	var axis := (frame.inverse() * _axes.y).normalized()
	var increment := deg_to_rad(_aim.y) / float(_head.size() - 1)
	var raw := _rig.get_bone_pose_position(_head[0])
	var bent := raw
	for i in range(1, _head.size()):
		var joint := _head[i]
		var end := _rig.get_bone_pose_position(joint)
		bent += (end - raw).rotated(axis, (i - .5) * increment)
		_rig.set_bone_pose_position(joint, bent)
		var orient := Quaternion(axis, i * increment) * _rig.get_bone_pose_rotation(joint)
		_rig.set_bone_pose_rotation(joint, orient.normalized())
		raw = end

func _special() -> void:
	match _habit:
		Habit.PACK:
			if _head.size() == 3:
				_turn(_head[0], Vector3(_listen.x, _listen.x * 1.3, _listen.x * .55))
				_turn(_head[1], _aim)
				_turn(_head[2], Vector3(_listen.y, -_listen.y * 1.3, -_listen.y * .55))
		Habit.CHIMERA:
			if _head.size() == 2:
				_turn(_head[0], _aim)
				_turn(_head[1], Vector3(_listen.y, -_listen.y * .92, _listen.x * .5))
		Habit.KNUCKLE:
			if _head.size() == 3:
				_turn(_head[0], Vector3(_aim.x, .0, .0))
				_turn(_head[1], Vector3(_aim.y, .0, .0))
				_turn(_head[2], Vector3(.0, -_aim.z, _aim.z * .64))
		Habit.MIMIC:
			# The GLB's lid pivot is behind the box. Rotate around
			# the back seam of the chest and keep the tongue separate.
			if _head.size() == 1 and _tail.size() == 2:
				var at := _rig.get_bone_pose_position(_head[0])
				var turn := Quaternion(Vector3.LEFT, deg_to_rad(_aim.x))
				var pose := _rig.get_bone_pose_rotation(_head[0])
				_rig.set_bone_pose_position(_head[0], Mimic.HINGE + turn * (at - Mimic.HINGE))
				_rig.set_bone_pose_rotation(_head[0], (turn * pose).normalized())
				var tongue := _rig.get_bone_pose_position(_tail[0])
				tongue.z += _aim.y
				_rig.set_bone_pose_position(_tail[0], tongue)
		Habit.MAW, Habit.JELLY:
			if not _head.is_empty():
				var root := _head[0]
				var height := 1.0 + .01 * _aim.x
				var width := 1.0 / sqrt(height)
				var pos := _rig.get_bone_pose_position(root)
				pos.y *= height
				_rig.set_bone_pose_position(root, pos)
				var scale := _rig.get_bone_pose_scale(root)
				_rig.set_bone_pose_scale(root, scale * Vector3(width, height, width))
		_:
			_gaze()

func _gaze() -> void:
	if _head.is_empty():
		return
	var amount := _aim / float(_head.size())
	for bone in _head:
		_turn(bone, amount)

func _pose() -> void:
	if _habit == Habit.RINGS:
		_bend_rings()
		return
	if _habit == Habit.TWINS and _head.size() == 2:
		_turn(_head[0], _aim)
		_turn(_head[1], Vector3(_sweep.x, _sweep.y, -.25 * _sweep.y))
	elif _magic_pose != null:
		_special()
	else:
		_gaze()
	if _habit == Habit.BELL:
		for i in _tail.size():
			var swing := _sweep * (.76 + .24 * sin(i * 2.6))
			_turn(_tail[i], Vector3(swing.x, 0.0, swing.y))
		return
	if _habit == Habit.TRUNK:
		for i in _tail.size():
			var w := float(i + 1) / 21.0
			_turn(_tail[i], Vector3(_sweep.x * w, 0.0, _sweep.y * (.25 - i * .033)))
		if _pair.size() == 2:
			_turn(_pair[0], Vector3(0.0, -_listen.x, -.16 * _listen.x))
			_turn(_pair[1], Vector3(0.0, _listen.y, .16 * _listen.y))
		return
	for i in _tail.size():
		var angle := _sweep * (.60 if i == 0 else .40)
		if _habit == Habit.MOTH:
			_turn(_tail[i], Vector3(0.0, _sweep.x, _sweep.y))
		else:
			_turn(_tail[i], Vector3(angle.x, angle.y, 0.0))
	if _habit == Habit.GUARDIAN and _pair.size() == 8:
		for i in _pair.size():
			_turn(_pair[i], _guard_pose.blows[i] * _intensity)
	elif _pair.size() == 2:
		if _guard_pose != null:
			_turn(_pair[0], Vector3(-_listen.x, _listen.x * .38, 0.0))
			_turn(_pair[1], Vector3(-_listen.y, -_listen.y * .38, 0.0))
		elif _habit == Habit.PAGES:
			_turn(_pair[0], Vector3(0.0, 0.0, -_listen.x))
			_turn(_pair[1], Vector3(0.0, 0.0, _listen.y))
		elif _habit in [Habit.FLUKE, Habit.FISH]:
			_turn(_pair[0], Vector3(0.0, _listen.x * .33, -_listen.x))
			_turn(_pair[1], Vector3(0.0, -_listen.y * .33, _listen.y))
		elif _bird_rig:
			_turn(_pair[0], Vector3(-_listen.x, -_listen.x, 0.0))
			_turn(_pair[1], Vector3(-_listen.y, _listen.y, 0.0))
		elif _habit == Habit.MANDIBLE:
			_turn(_pair[0], Vector3(_listen.x * .22, _listen.x, 0.0))
			_turn(_pair[1], Vector3(_listen.y * .22, -_listen.y, 0.0))
		elif _armored:
			_turn(_pair[0], Vector3(_listen.x, _listen.x * .48, 0.0))
			_turn(_pair[1], Vector3(_listen.y, -_listen.y * .48, 0.0))
		else:
			_turn(_pair[0], Vector3(_listen.x, 0.0, -_listen.x * .48))
			_turn(_pair[1], Vector3(_listen.y, 0.0, _listen.y * .48))

func _turn(bone: int, angles: Vector3) -> void:
	if angles.length_squared() < .000001:
		return
	var parent := _rig.get_bone_parent(bone)
	var basis := _rig.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var frame := basis.transposed() * _axes
	var turn := Basis.from_euler(angles * (PI / 180.0))
	var local := (frame * turn * frame.transposed()).get_rotation_quaternion()
	var pose := _rig.get_bone_pose_rotation(bone)
	_rig.set_bone_pose_rotation(bone, (local * pose).normalized())
