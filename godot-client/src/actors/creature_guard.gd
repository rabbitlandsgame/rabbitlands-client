extends RefCounted
## Upper-body accents for native fighters. Output is in actor-space
## degrees, before the rig's motion limit and the action crossfade.
const Habit := preload("res://src/actors/creature_gestures.gd").Habit
const BEHAVIOURS := [Habit.STONE, Habit.FLOATING, Habit.BRACED, Habit.BRUTE,
	Habit.FENCER, Habit.WARD, Habit.REAVER, Habit.STAFF, Habit.PISTOL,
	Habit.SCOUT, Habit.BOUGH, Habit.HUSK, Habit.TWINS, Habit.GUARDIAN]
var gaze := Vector3.ZERO
var chest := Vector2.ZERO
var arms := Vector2.ZERO
var style: int
var blows := PackedVector3Array()
var previous := PackedVector3Array()

func _init(behaviour: int) -> void:
	style = behaviour
	if style == Habit.GUARDIAN:
		blows.resize(8)

func begin() -> void:
	if style == Habit.GUARDIAN:
		previous = blows

func blend(fraction: float) -> void:
	if style == Habit.GUARDIAN:
		for i in previous.size():
			blows[i] = previous[i].lerp(blows[i], fraction)

static func _beat(t: float, begin: float, peak: float, hold: float, end: float) -> float:
	return smoothstep(begin, peak, t) * (1.0 - smoothstep(hold, end, t))

func sample(action: StringName, phase: float, clock: float, side: float) -> void:
	gaze = Vector3.ZERO
	chest = Vector2.ZERO
	arms = Vector2.ZERO
	var solid := style in [Habit.STONE, Habit.BRACED]
	var t := clock * (.73 if solid else 1.0)
	match action:
		&"idle", &"turn", &"alternate_idle":
			_survey(t, solid)
		&"combat_idle":
			_ready(t, solid)
		&"attack_primary", &"attack_secondary":
			_swing(phase, solid)
		&"pain":
			var flinch := _beat(phase, .0, .21, .23, .63)
			var catch := _beat(phase, .35, .61, .67, .97)
			gaze = Vector3(9.0, 7.5, -5.0) * (flinch - .39 * catch)
			chest = Vector2(1.75 * flinch, 3.0 * flinch - 1.2 * catch)
			arms = Vector2(-2.2 * flinch, 5.3 * flinch + 1.5 * catch)
	if style == Habit.GUARDIAN:
		_guardian(action, phase, clock, side)
		return
	if style in [Habit.HUSK, Habit.SCOUT, Habit.BOUGH]:
		_character(action, clock)
	if style == Habit.TWINS:
		_twins(action, phase, t, side)
		return
	if style == Habit.BRACED and action != &"combat_idle":
		# This colossus bears its weight on both sets of knuckles.
		chest = Vector2.ZERO
		arms = Vector2.ZERO
	if style in [Habit.FENCER, Habit.WARD, Habit.REAVER, Habit.STAFF, Habit.PISTOL]:
		_armed(action, phase, t, side)
	if side < 0.0:
		gaze.y = -gaze.y
		gaze.z = -gaze.z
		chest.y = -chest.y
		arms = Vector2(arms.y, arms.x)

func _survey(t: float, solid: bool) -> void:
	var cycle := fmod(t, 8.3)
	var watch := _beat(cycle, .18, .85, 1.96, 2.88)
	var follow := _beat(cycle, .63, 1.14, 1.96, 3.31)
	var turn := _beat(cycle, 3.13, 3.52, 3.91, 4.38)
	var weigh := _beat(cycle, 4.66, 5.73, 6.22, 7.77)
	var air := sin(t * 2.63)
	gaze = Vector3(3.0 * watch - 9.5 * weigh + 1.2 * air,
		18.0 * watch - 10.0 * turn - 3.0 * follow, -4.0 * watch + 3.0 * turn)
	chest = Vector2(1.2 * air - 2.5 * weigh, 5.3 * follow - 1.7 * turn)
	arms = Vector2(7.8 * weigh + air, 3.8 * follow - air)
	if solid:
		# Stone plates settle in stages. No rapid breathing.
		gaze.x -= 1.2 * air
		chest.x = .7 * follow - 1.7 * weigh
		gaze *= .7
		arms *= .85
	elif style == Habit.FLOATING:
		gaze = Vector3(7.0 * air, 21.0 * watch - 16.0 * turn, 9.0 * weigh)
		chest = Vector2(2.5 * sin(t * 1.9), 6.8 * watch - 4.2 * turn)
		arms = Vector2(4.8 * sin(t * 2.12), 5.5 * sin(t * 2.12 + 1.78))

func _ready(t: float, solid: bool) -> void:
	var cycle := fmod(t, 5.25)
	var lean := _beat(cycle, .14, .94, 1.8, 2.6)
	var counter := _beat(cycle, 2.18, 2.9, 3.6, 4.96)
	var breath := sin(3.35 * t)
	var angle := lean - .82 * counter
	gaze = Vector3(-7.0 + 2.3 * breath, -3.5 * angle, 2.4 * counter)
	chest = Vector2(-1.4 + .9 * breath, 3.3 * angle)
	arms = Vector2(6.2 * lean - 2.0 * counter + breath, 4.7 * counter - 1.9 * lean - breath)
	if solid:
		gaze *= .7
		chest.x = -1.7 * counter - 1.0 * lean
	elif style == Habit.FLOATING:
		gaze.z = 6.0 * breath
		arms *= 1.36

func _swing(phase: float, solid: bool) -> void:
	# Take up the weight on one side. The authored contact window stays
	# clear, followed by an opposing shoulder and head on the recovery.
	var draw := _beat(phase, .0, .16, .19, .34)
	var recover := _beat(phase, .63, .76, .8, .98)
	gaze = Vector3(-4.0 * draw + 2.5 * recover, -3.4 * draw, 2.6 * recover)
	chest = Vector2(.9 * draw - .7 * recover, 4.8 * draw - 3.5 * recover)
	arms = Vector2(4.1 * draw, 3.0 * recover)
	if solid:
		chest *= .75

func _armed(action: StringName, phase: float, t: float, side: float) -> void:
	# Reverse the body lead between attacks. A shield stays on the left
	# and a staff, spear or sword on the right regardless of handed lead.
	var ready := action == &"combat_idle"
	var rest := action in [&"idle", &"turn", &"alternate_idle"]
	var cycle := fmod(t, 6.42)
	var check := _beat(cycle, .21, .82, 1.54, 2.41)
	var lift := _beat(cycle, 2.45, 3.47, 4.15, 5.26)
	var angle := check - lift
	var reset := _beat(cycle, 5.13, 5.37, 5.49, 5.94)
	if ready or rest:
		match style:
			Habit.FENCER, Habit.PISTOL:
				var feint := _beat(cycle, 1.3, 1.58, 1.72, 2.13) + reset
				gaze.z += 6.5 * angle
				if ready:
					chest.y += 3.2 * feint
					arms = Vector2(3.7 * angle, 6.7 * feint - 4.0 * check)
				else:
					arms = Vector2(2.7 * angle, -6.5 * lift + 2.7 * feint)
			Habit.WARD:
				# Sight over the rim, then bring the guard up and settle.
				gaze.x += 4.0 * check
				chest.y += 2.7 * angle
				arms = Vector2(-8.5 * lift + 2.4 * check, 3.0 * angle)
			Habit.REAVER:
				gaze.x -= 5.0 * lift
				chest.x += 1.8 * angle
				arms = Vector2(4.4 * check, -7.0 * lift + 1.5 * sin(t * 3.1))
			Habit.STAFF:
				# Open the free hand before tilting the staff towards it.
				var weave := _beat(cycle, .91, 1.97, 2.3, 3.76)
				arms = Vector2(-9.0 * (check + .46 * weave), -4.3 * weave + 2.3 * lift)
				gaze.x += 4.2 * weave
				chest.y += 3.1 * weave
		if side < 0.0:
			arms = Vector2(arms.y, arms.x)
	elif action in [&"attack_primary", &"attack_secondary"]:
		var lead := _beat(phase, 0.0, .118, .15, .285)
		var settle := _beat(phase, .76, .83, .87, 1.0)
		# Leave the calibrated guard, blade and shield contacts untouched.
		gaze = Vector3(-3.2 * lead, 3.6 * lead, 2.5 * settle)
		chest = Vector2(1.3 * lead, -4.9 * lead + 2.8 * settle)
		arms = Vector2(-3.6 * lead, 2.4 * settle)
		if style == Habit.PISTOL:
			# Its off-hand pistol reaches its mark before the sword.
			chest = Vector2(0.0, 2.8 * settle)
			arms = Vector2(0.0, 2.4 * settle)

func _character(action: StringName, t: float) -> void:
	var danger := action == &"combat_idle"
	if not danger and action not in [&"idle", &"turn", &"alternate_idle"]:
		return
	match style:
		Habit.HUSK:
			# A sag, two uneven catches and a slow return to hanging.
			var cycle := fmod(t, 6.18)
			var rise := _beat(cycle, 1.18, 1.43, 1.63, 2.02) + .5 * _beat(cycle, 1.66, 1.81, 1.99, 2.18)
			var drag := _beat(cycle, 2.25, 3.4, 4.14, 5.87)
			gaze = Vector3(-6.0 + 9.0 * rise, 12.0 * drag - 4.0 * rise, 10.0 * drag + 4.0 * rise)
			if danger:
				gaze.x += 3.0
				gaze.y *= .41
			chest = Vector2(-2.1 * drag + 1.8 * rise, -3.1 * drag)
			arms = Vector2(5.5 * drag, -9.5 * rise - 4.8 * drag)
		Habit.SCOUT:
			var cycle := fmod(t, 5.27)
			var look := _beat(cycle, .35, .61, 1.26, 1.7) - .72 * _beat(cycle, 1.63, 1.83, 2.49, 2.99)
			var recoil := _beat(cycle, 3.64, 3.95, 4.12, 4.56)
			gaze = Vector3(5.0 * recoil - 3.4 * look + sin(t * 4.0), (6.0 if danger else 17.0) * look, look * 6.2)
			chest = Vector2(2.2 * recoil, -2.6 * look + .9 * sin(t * 3.17))
			arms += Vector2(5.2 * recoil, -2.9 * recoil)
		Habit.BOUGH:
			# Long sweep in the trunk. The branches trail and return at
			# different times so the crown never moves as a rigid block.
			var breeze := sin(t * 1.37) + .45 * sin(t * 2.15)
			var bud := _beat(fmod(t, 8.4), 1.79, 2.95, 4.21, 6.18)
			gaze = Vector3(6.8 * bud - 2.0, breeze * (3.5 if danger else 6.8), 3.2 * cos(t * 1.55))
			chest = Vector2(1.4 * sin(t * 1.69), breeze * 1.9)
			arms = Vector2(4.3 * cos(t * 1.37), -3.7 * sin(t * 1.37 + .3) - 4.6 * bud)

func _twins(action: StringName, phase: float, t: float, side: float) -> void:
	# Each neck moves on a different beat. The left head checks behind
	# before the right one answers. Only the struck side flinches fully.
	var turn := _beat(fmod(t, 7.14), .12, .91, 1.81, 2.29)
	var answer := _beat(fmod(t, 7.14), 1.64, 2.01, 2.45, 3.41)
	var argue := _beat(fmod(t, 7.14), 4.1, 4.77, 5.57, 6.75)
	if action in [&"idle", &"turn", &"alternate_idle"]:
		gaze = Vector3(4.5 * turn - 3.8 * argue, 21.0 * turn - 13.0 * argue, 4.7 * argue)
		chest = Vector2(2.6 * answer + 4.0 * argue, 14.0 * answer + 15.0 * argue)
		arms = Vector2(-6.2 * turn, 4.5 * answer)
	elif action == &"combat_idle":
		gaze = Vector3(-9.0, 6.0 * turn, 3.0 * answer)
		chest = Vector2(-5.3 + 2.5 * sin(3.45 * t), -8.0 * answer)
	else:
		var brace := _beat(phase, 0.0, .16, .22, .64)
		var left := side > 0.0
		var dip := 11.0 if action == &"pain" else -7.0
		gaze = Vector3(dip, 6.4, 3.7) * brace * (1.0 if left else .32)
		chest = Vector2(dip, -7.0) * brace * (.32 if left else 1.0)

func _guardian(action: StringName, phase: float, t: float, side: float) -> void:
	# The original contacts alternate high left, high right, low left,
	# low right. Wind each shoulder back before its elbow uncoils, drive
	# the claws into the centre line, then pull the hand clear of the
	# next arc. The bottom pair pass below the upper pair.
	blows.fill(Vector3.ZERO)
	if action in [&"attack_primary", &"attack_secondary"]:
		var turn := 0.0
		var plunge := 0.0
		for arm in 4:
			var sign_x := -1.0 if arm % 2 == 0 else 1.0
			var high := arm < 2
			var contact: float = [.283, .451, .624, .757][arm]
			var u := phase - contact
			var cock := _beat(u, -.216, -.127, -.096, .0)
			var strike := _beat(u, -.102, -.012, .021, .16)
			var cut := _beat(u, -.056, .023, .052, .148)
			var release := _beat(u, .075, .149, .158, .233)
			var pitch := 16.0 * cock - 7.0 * cut + 5.0 * release
			var yaw := -12.0 * cock + (20.0 if high else 12.0) * strike
			var wrist := -7.0 * cock + 8.0 * strike
			if not high:
				# Give the lower knuckles room to clear the belt buckle.
				pitch = .38 * pitch + 17.0 * strike
				wrist = .42 * wrist + 6.0 * strike
			blows[arm * 2] = Vector3(pitch, sign_x * yaw, sign_x * (7.0 * cock - 4.0 * strike))
			blows[arm * 2 + 1] = Vector3(wrist, sign_x * cut * 3.0, 0.0)
			turn += sign_x * (6.0 * strike - 3.0 * cock)
			plunge = maxf(plunge, strike)
		chest = Vector2(-5.7 * plunge, turn)
		gaze = Vector3(2.4 * plunge, -turn, 3.0 * side * plunge)
	elif action in [&"idle", &"turn", &"alternate_idle", &"combat_idle"]:
		var watch := action == &"combat_idle"
		var gather := _beat(fmod(t, 5.74), .4, 1.5, 2.23, 4.5)
		for arm in 4:
			var sign_x := -1.0 if arm % 2 == 0 else 1.0
			var high := arm < 2
			var lift := 5.4 * sin(t * 2.43 + float(arm) * 1.67)
			var bend := 3.6 * cos(t * 2.43 + float(arm) * 1.67)
			if watch:
				lift += 24.0 if high else 8.0
				bend += 37.0 if high else 24.0
			else:
				bend += gather * (9.0 if high else 4.0)
			var open := 10.0 if watch and high else 2.7
			blows[arm * 2] = Vector3(lift, 0.0, sign_x * open)
			blows[arm * 2 + 1] = Vector3(bend, sign_x * (9.5 if watch else 0.0), 0.0)
