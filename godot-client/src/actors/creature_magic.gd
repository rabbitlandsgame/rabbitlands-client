extends RefCounted
## Motions for unusual silhouettes, including several heads that react
## to a single sound. The primary attack still owns the impact frame.
const Habit := preload("res://src/actors/creature_gestures.gd").Habit
const BEHAVIOURS := [Habit.PACK, Habit.CHIMERA, Habit.MANTICORE, Habit.BLADE,
	Habit.KNUCKLE, Habit.EYE, Habit.PAGES, Habit.MIMIC, Habit.JELLY, Habit.MAW, Habit.TIDAL]
var gaze := Vector3.ZERO
var sweep := Vector2.ZERO
var pair := Vector2.ZERO
var style: int

func _init(behaviour: int) -> void:
	style = behaviour

static func _pulse(t: float, begin: float, up: float, hold: float, end: float) -> float:
	return smoothstep(begin, up, t) * (1.0 - smoothstep(hold, end, t))

func sample(action: StringName, phase: float, clock: float, side: float) -> void:
	var t := fmod(clock, 8.4)
	var air := sin(clock * 2.85)
	var inhale := 0.0
	var follow := 0.0
	var emphasis := 0.0
	var look := 0.0
	var hit := false
	var still := false
	match action:
		&"idle", &"alternate_idle", &"turn":
			still = true
			inhale = _pulse(t, .15, .88, 1.37, 2.12) + .56 * _pulse(t, 6.8, 7.36, 7.49, 8.2)
			follow = _pulse(t, .68, 1.45, 1.87, 2.65) + _pulse(t, 4.73, 5.2, 5.58, 6.55)
			emphasis = _pulse(t, 3.32, 3.57, 3.72, 4.27) + .63 * _pulse(t, 4.23, 4.43, 4.53, 4.93)
			look = .22 * air + inhale - .81 * _pulse(t, 2.02, 2.51, 3.89, 4.74)
		&"combat_idle":
			inhale = .45 + .22 * sin(3.55 * clock)
			follow = .38 + .24 * sin(3.55 * clock - .94)
			emphasis = .7 * _pulse(fmod(clock, 3.23), .47, .93, 1.1, 1.48)
			look = .38 * air
		&"pain":
			inhale = _pulse(phase, .0, .16, .22, .51)
			follow = _pulse(phase, .17, .31, .37, .66)
			emphasis = .59 * _pulse(phase, .44, .65, .71, .95)
			look = -inhale + .3 * emphasis
			air = .0
		&"attack_primary", &"attack_secondary":
			hit = true
			inhale = _pulse(phase, .0, .18, .22, .39)
			follow = _pulse(phase, .1, .25, .29, .43)
			emphasis = _pulse(phase, .58, .72, .76, .93)
			look = .63 * (inhale - emphasis)
			air = .0
		_:
			air = .0
	gaze = Vector3.ZERO
	sweep = Vector2.ZERO
	pair = Vector2.ZERO
	var turn := look * side
	match style:
		Habit.PACK, Habit.CHIMERA:
			# First scout pricks up, second answers, then the middle
			# head locks on. Don't queue multiple hits on the wire.
			var first := 8.2 * inhale - 5.3 * emphasis
			var reply := 7.2 * follow - 3.8 * emphasis
			gaze = Vector3(-5.2 * follow + 4.0 * emphasis + 1.25 * air, 8.0 * turn, 3.0 * turn)
			pair = Vector2(first, reply) if side > 0.0 else Vector2(reply, first)
			if style == Habit.CHIMERA:
				sweep = Vector2(6.0 * follow + 3.0 * air, -15.0 * turn)
			else:
				sweep = Vector2(-.8 * air, turn * 8.0 + air * 4.0)
		Habit.MANTICORE:
			if not hit:
				gaze = Vector3(3.6 * inhale + air - 4.0 * follow, 15.0 * turn, 2.0 * turn)
				sweep = Vector2(-8.0 * inhale - 4.0 * emphasis, 13.0 * turn)
				pair = Vector2(2.0 * follow, 2.0 * inhale)
		Habit.TIDAL:
			if not hit:
				gaze = Vector3(air + 5.0 * inhale, 9.0 * turn, -2.5 * turn)
				sweep = Vector2(4.0 * follow - 9.0 * emphasis, -5.0 * turn)
		Habit.BLADE:
			# Turn the flat of the blade into the parry. Clear the
			# tip before the cut, then leave the low recovery alone.
			if hit:
				gaze.y = 29.0 * side * inhale
			else:
				gaze = Vector3(2.0 * air - 13.0 * inhale, 48.0 * turn, -12.0 * turn)
		Habit.EYE:
			gaze.y = turn * 18.0
			if still:
				gaze.y += side * (11.0 * emphasis - 12.0 * follow)
				gaze.z = side * 2.5 * inhale
		Habit.PAGES:
			gaze.y = 13.0 * turn
			if not hit:
				gaze.z = -3.0 * turn
				pair = Vector2(3.0 * follow - 2.0 * emphasis, 3.0 * inhale - 2.0 * emphasis)
		Habit.KNUCKLE:
			# The centre fingers carry the wrist. Tap left, right
			# and finally roll the thumb inward to start a grasp.
			gaze = Vector3(9.0 * inhale, 7.5 * follow, 8.0 * emphasis)
			if side < 0.0:
				gaze = Vector3(gaze.y, gaze.x, gaze.z)
			if action == &"pain":
				gaze = Vector3.ZERO
		Habit.MIMIC:
			if hit:
				var open := _pulse(phase, .045, .35, .5, .73)
				var lash := _pulse(phase, .31, .48, .55, .84)
				gaze = Vector3(18.0 * open - 2.6 * emphasis, .21 * lash, 0.0)
				sweep = Vector2(-10.0 * lash, 3.0 * turn)
			else:
				gaze.x = 7.6 * inhale - 2.8 * emphasis + air
				sweep = Vector2(8.0 * follow - 6.0 * emphasis, 7.0 * turn)
		Habit.JELLY, Habit.MAW:
			# Stretch after compression. Settle a little past rest.
			var pulse := -7.2 * inhale + 5.7 * follow - 4.2 * emphasis + 2.3 * air
			if hit:
				pulse += 6.0 * _pulse(phase, .27, .39, .46, .59)
			if style == Habit.MAW:
				gaze.x = pulse * .34
				sweep.x = 3.0 * inhale - 4.0 * emphasis
			else:
				gaze.x = pulse
				pair = Vector2(2.0 * follow, 2.0 * inhale)
