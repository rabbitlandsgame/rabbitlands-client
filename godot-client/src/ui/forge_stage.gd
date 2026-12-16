extends Control
## All positions are local to the 764 by 476 letterbox. Input and timing
## belong to the parent. A lighting change is enough to show every beat.

const Bird := preload("res://src/ui/soot_sparrow.gd")
const CENTRES := [244.0, 382.0, 520.0]
const TINT := [Color("73dccd"), Color("ffce75"), Color("bcb6ff")]
const RIM := Color("c69051")
const DARK := Color("171623")

var part := "brass"
var partner := false
var motion := true
var hover := -1
var guide := -1
var active := -1
var singing := -1
var pulse := 0.0
var clock := 0.0


func strike(index: int, singer := -1) -> void:
	active = index
	singing = singer
	pulse = 1.0
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 764, 476), DARK)
	draw_rect(Rect2(3, 3, 758, 470), Color("493435"), false, 4)
	draw_rect(Rect2(5, 5, 754, 466), RIM, false, 1.6)
	draw_rect(Rect2(10, 10, 744, 456), Color("755340"), false, 1.0)
	for point in [Vector2(10,10), Vector2(754,10), Vector2(10,466), Vector2(754,466)]:
		_stud(point, 4.5)
	for x in [27.0, 737.0]:
		draw_line(Vector2(x, 303), Vector2(x, 391), Color("69473a"), 1)
		_diamond(Vector2(x, 347), 4.5, RIM)
	_hearth()
	_rack()
	_perch(96, 0)
	_perch(668, 1)
	for i in 3:
		_nail(i)


func _stud(p: Vector2, radius: float) -> void:
	draw_circle(p, radius + 1, DARK, true, -1, true)
	draw_circle(p, radius, RIM, true, -1, true)
	draw_circle(p - Vector2.ONE * radius * 0.32, radius * 0.45, Color("ffe4a6"), true, -1, true)


func _diamond(p: Vector2, radius: float, tint: Color) -> void:
	draw_colored_polygon(PackedVector2Array([p + Vector2.UP * radius, p + Vector2.RIGHT * radius,
		p + Vector2.DOWN * radius, p + Vector2.LEFT * radius]), tint)


func _hearth() -> void:
	draw_rect(Rect2(11, 64, 742, 219), Color("251c25"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 274
	for row in 9:
		for i in 13:
			var x := 12 + i * 61 - 30 * (row % 2)
			var tint := Color("382532").lerp(Color("824136"), rng.randf_range(0.0, 0.75))
			var a := maxi(x, 12)
			var b := mini(x + 59, 752)
			if b > a:
				draw_rect(Rect2(a, 73 + row * 23, b - a, 21), tint)
				draw_line(Vector2(a, 93 + row * 23), Vector2(b, 93 + row * 23), Color("d5703938"), 2)
	# The two recesses flank a darker hanging board.
	for x: float in [96.0, 668.0]:
		var p := Vector2(x, 182)
		for i in 11:
			var direction := Vector2.from_angle(PI + PI * (i + 0.5) / 11)
			draw_line(p + direction * 62, p + direction * 78, Color("9a5440"), 18)
		draw_circle(p, 62.5, DARK, true, -1, true)
		draw_rect(Rect2(x - 62, 182, 124, 96), DARK)
		for j in 13:
			draw_circle(Vector2(x, 210), 62 - j * 3.5, Color("ff73391a"))
		for j in 24:
			var spark := Vector2(x + rng.randf_range(-51, 51), rng.randf_range(155, 256))
			if motion:
				spark.y -= fmod(clock * 12.0 + j, 20.0)
			_diamond(spark, rng.randf_range(0.7, 2.5), Color("ffbe6ac9"))
	draw_rect(Rect2(171, 85, 422, 186), Color("161925"))
	for x in [17, 165, 585, 733]:
		draw_rect(Rect2(x, 78, 14, 198), Color("201b25"))
		draw_rect(Rect2(x + 2, 78, 3, 198), Color("67403a"))
		for y in [111, 256]:
			_stud(Vector2(x+7, y), 3.0)


func _rack() -> void:
	for y in [65, 270]:
		draw_rect(Rect2(11, y, 742, 16), Color("462727"))
		draw_rect(Rect2(11, y + 2, 742, 7), Color("824531"))
		draw_line(Vector2(11, y), Vector2(753, y), RIM, 2)
		draw_line(Vector2(11, y + 15), Vector2(753, y + 15), Color("ab6942"), 1.25)
		for x in [29, 160, 602, 735]:
			_stud(Vector2(x, y + 7), 4)
	for x in [313, 451]:
		draw_line(Vector2(x, 94), Vector2(x, 252), Color("5f4140"), 1.4)
		_diamond(Vector2(x, 173), 5, RIM)


func _perch(x: float, index: int) -> void:
	var perch := Vector2(x, 227)
	draw_rect(Rect2(x-48, 228, 96, 42), Color("4e2f32"))
	for i in 6:
		draw_rect(Rect2(x-46 + i*16, 230, 13, 39), Color("764138"))
	for y in [228, 252]:
		draw_rect(Rect2(x-52, y, 104, 11), Color("292631"))
		draw_rect(Rect2(x-52, y, 104, 2), Color("a97047"))
		for j in [-1, 0, 1]:
			_stud(Vector2(x + j * 39, y + 6), 2.5)
	if index and not partner:
		if part == "brass":
			_wheel(perch - Vector2(0, 32))
		else:
			# Flour dust on the unoccupied perch.
			for step in 9:
				draw_circle(perch + Vector2(-27 + step*7, -1), 3 + step%3, Color("ecceae"))
		return
	var breath := 0.5 * sin(clock * 3.4 + index) if motion else 0.0
	var sing := pulse if singing == index else 0.0
	var blink := motion and fmod(clock + index * 0.9, 3.9) < 0.11
	Bird.paint(self, perch, 1.03, "soot" if index == 0 else part, index == 1,
		sing if motion else 0.0, blink, breath)
	if sing > 0:
		for j in 2:
			var start := PI - 0.5 if index else -0.5
			draw_arc(perch + Vector2(-46 if index else 46, -67), 13 + j * 6,
				start, start + 1.0, 14, Color(Color("ffdf86"), sing), 2.5, true)


func _wheel(origin: Vector2) -> void:
	for i in 12:
		var angle := i * TAU / 12.0 + (clock * 0.24 if motion else 0.0)
		var spoke := Vector2.from_angle(angle)
		draw_line(origin + spoke * 21, origin + spoke * 31, RIM, 8)
		if i % 2 == 0:
			draw_line(origin, origin + spoke * 21, RIM, 4)
	draw_circle(origin, 23, Color("ffe399"), false, 6, true)
	_stud(origin, 8)


func _nail(index: int) -> void:
	var x: float = CENTRES[index]
	var tint: Color = TINT[index]
	var ringing := index == active and pulse > 0
	var hot := index == hover or index == guide or ringing
	var glow := pulse if ringing else 0.0
	if hot:
		draw_rect(Rect2(x-58, 87, 116, 177), Color(tint, 0.08 + glow * 0.16))
		draw_rect(Rect2(x-58, 87, 116, 177), tint, false, 1.8)
	var head := Vector2(x, 126)
	draw_line(Vector2(x, 72), head, Color("bd794c"), 3)
	_stud(Vector2(x, 72), 6)
	var swing := sin(14 * (1.0 - pulse)) * 0.09 * pulse if motion and ringing else 0.0
	draw_set_transform(head, swing)
	draw_chime(self, index, glow)
	draw_set_transform(Vector2.ZERO)
	if hot:
		draw_line(Vector2(x-39, 260), Vector2(x+39, 260), tint, 2.4)


## Use the same coloured shapes in the illustrated story and the playable rack.
static func draw_chime(canvas: Control, index: int, glow := 0.0) -> void:
	var tint: Color = TINT[index]
	var end := 104.0 - 16.0 * index
	var steel := Color("9c99ac").lerp(tint, 0.5)
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(-9,4), Vector2(10,4), Vector2(6,end-18),
		Vector2(0,end), Vector2(-6,end-18)]), steel.darkened(0.52))
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(-8,4), Vector2(2,4), Vector2(0,end),
		Vector2(-6,end-18)]), steel)
	canvas.draw_line(Vector2(-6,11), Vector2(-4,end-17), Color("ffe9ca"), 2, true)
	for n in index + 1:
		canvas.draw_line(Vector2(-8,31+6*n), Vector2(9,31+6*n), tint, 3, true)
	for r in [34, 28, 23]:
		canvas.draw_circle(Vector2.ZERO, r, Color(tint, 0.06 + glow * .21), true, -1, true)
	canvas.draw_circle(Vector2.ZERO, 20.5, DARK, true, -1, true)
	canvas.draw_circle(Vector2.ZERO, 19.5, tint, false, 2, true)
	match index:
		0: canvas.draw_circle(Vector2.ZERO, 10, tint, true, -1, true)
		1: canvas.draw_colored_polygon(PackedVector2Array([Vector2(0,-13), Vector2(13,0), Vector2(0,13), Vector2(-13,0)]), tint)
		2: canvas.draw_colored_polygon(PackedVector2Array([Vector2(0,-12), Vector2(12,9), Vector2(-12,9)]), tint)
