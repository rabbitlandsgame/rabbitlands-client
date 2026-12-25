extends RefCounted
## Secondary movement on swimming and soft-bodied rigs. The native
## clips own thrust and support. All angles are in actor-space degrees.
const Habit := preload("res://src/actors/creature_gestures.gd").Habit
const BEHAVIOURS := [Habit.FISH, Habit.FLUKE, Habit.SCULL, Habit.BELL,
	Habit.SERPENT, Habit.STALK, Habit.RINGS]
var gaze := Vector3.ZERO
var stroke := Vector2.ZERO
var fins := Vector2.ZERO
var style: int

func _init(behaviour: int) -> void:
	style = behaviour

static func _pulse(t: float, begin: float, up: float, hold: float, end: float) -> float:
	return smoothstep(begin, up, t) * (1.0 - smoothstep(hold, end, t))

func sample(action: StringName, phase: float, clock: float, side: float) -> void:
	var t := fmod(clock, 8.25)
	var wave := sin(clock * 2.2)
	var drift := sin(clock * 1.17)
	var flick := _pulse(t, 1.56, 1.95, 2.12, 2.67)
	var right := _pulse(t, .25, 1.24, 1.84, 2.93)
	var left := _pulse(t, 3.31, 4.66, 5.32, 6.31)
	var up := _pulse(t, 5.83, 6.64, 6.88, 7.77)
	var lift := 0.0
	var turn := 0.0
	var roll := 0.0
	var kick := 0.0
	var spread := 0.0
	match action:
		&"idle", &"alternate_idle", &"turn":
			lift = 4.4 * up + 2.2 * drift
			turn = 10.5 * right - 8.0 * left - 2.4 * wave
			roll = 4.0 * drift + 5.7 * flick
			kick = 9.0 * sin(2.2 * clock - 1.25) - 12.0 * flick
			spread = 4.5 * up + 3.0 * wave
		&"combat_idle":
			lift = -3.1 + 1.7 * wave
			turn = 4.1 * wave + 2.0 * drift
			roll = 3.0 * drift
			kick = 11.0 * sin(3.26 * clock)
			spread = 4.2 + 1.4 * wave
		&"attack_primary", &"attack_secondary":
			var pull := _pulse(phase, .0, .14, .21, .34)
			var stop := _pulse(phase, .58, .73, .78, .97)
			lift = 2.4 * pull + 2.0 * stop
			turn = 5.2 * pull - 6.4 * stop
			roll = 2.6 * pull - 3.5 * stop
			kick = -15.0 * pull + 12.0 * stop
			spread = -5.6 * pull + 7.0 * stop
		&"pain":
			var hit := _pulse(phase, .0, .2, .29, .73)
			var settle := _pulse(phase, .37, .61, .68, .97)
			lift = 5.0 * hit - settle
			turn = -8.5 * hit + 4.0 * settle
			roll = -5.3 * hit
			kick = 15.0 * (hit - settle)
			spread = -8.0 * hit
	gaze = Vector3(lift, side * turn, side * roll)
	fins = Vector2(spread + side * roll * .6, spread - side * roll * .6)
	stroke = Vector2.ZERO
	match style:
		Habit.FISH:
			stroke.y = side * kick * 1.4
		Habit.FLUKE:
			gaze.y *= .76
			stroke = Vector2(kick * .67, -side * turn * .36)
		Habit.SCULL:
			stroke = Vector2(1.15 * kick, -turn * side)
		Habit.BELL:
			# The bell has no face. Let the long tendrils trail the bank.
			gaze = Vector3(.42 * lift, 1.5 * turn * side, .47 * roll * side)
			stroke = Vector2(-.46 * kick, side * (.72 * turn - 1.24 * roll))
		Habit.SERPENT:
			gaze.y *= 1.65
			gaze.z += side * kick * .26
		Habit.STALK:
			gaze *= .53
			fins = Vector2(spread + turn, 1.5 * roll - turn * .63)
		Habit.RINGS:
			gaze = Vector3(0.0, turn * side, 0.0)
