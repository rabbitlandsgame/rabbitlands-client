extends RefCounted
## A soot sparrow, her flour-dusted neighbour and Pim's spring-driven bird.
## The origin is the perch. The same little print fits a rumour or the forge.

const LINE := Color("161824")
const INK := Color("272639")
const GOLD := Color("f9bf62")


static func _fan(c: CanvasItem, origin: Vector2, tip: Vector2, width: float, fill: Color) -> void:
	var normal := origin.direction_to(tip).orthogonal() * width
	var middle := origin.lerp(tip, 0.46)
	c.draw_colored_polygon(PackedVector2Array([origin, middle + normal, tip, middle - normal]), fill)


static func paint(c: CanvasItem, perch: Vector2, factor: float, style: String, left: bool,
		sing := 0.0, blink := false, breath := 0.0) -> void:
	var brass := style == "brass"
	var flour := style == "flock"
	var back := Color("d78b37") if brass else Color("79798b") if flour else Color("394054")
	var shadow := Color("814327") if brass else Color("454258") if flour else Color("242437")
	var chest := Color("ffd783") if brass else Color("f7ecd9") if flour else Color("c65e38")
	var rim := Color("fff0b6") if brass else Color("fff1ce") if flour else Color("8292a6")
	var metal := Color("ffc666") if brass else Color("bba68d") if flour else Color("53647a")
	var facing := Vector2(-factor if left else factor, factor)
	c.draw_set_transform(perch, 0, facing)
	for dx: float in [-9.0, 8.0]:
		c.draw_line(Vector2(dx - 4, -19), Vector2(dx, 0), LINE, 4, true)
		c.draw_line(Vector2(dx - 4, -19), Vector2(dx, 0), GOLD, 2, true)
		for toe in 3:
			c.draw_line(Vector2(dx, -2), Vector2(dx + toe * 5 - 3, 1), GOLD, 2, true)
	c.draw_set_transform(perch + Vector2(0, (-2.0 * breath - 3.0 * sing) * factor), 0, facing)
	# A wedge of long feathers and a rim of reflected fire.
	_fan(c, Vector2(-9, -24), Vector2(-69, -47 - 7 * sing), 8, LINE)
	_fan(c, Vector2(-13, -30), Vector2(-63, -55 - 7 * sing), 6, back)
	_fan(c, Vector2(-9, -20), Vector2(-64, -32 - 7 * sing), 8, shadow)
	_fan(c, Vector2(-21, -31), Vector2(-57, -47 - 7 * sing), 3, metal)
	c.draw_circle(Vector2(0, -39), 34, LINE, true, -1, true)
	c.draw_circle(Vector2(0, -39), 32, back, true, -1, true)
	c.draw_circle(Vector2(9, -35), 26, chest, true, -1, true)
	c.draw_arc(Vector2(8, -35), 25, -0.28, 1.4, 24, Color("ffe2a5"), 2.5, true)
	var head := Vector2(18, -64 - 4 * sing)
	if brass:
		c.draw_line(Vector2(-19, -54), Vector2(-31, -78), LINE, 6, true)
		c.draw_line(Vector2(-19, -54), Vector2(-31, -78), GOLD, 3, true)
		for ring: Vector2 in [Vector2(-37, -76), Vector2(-27, -82)]:
			c.draw_circle(ring, 6.0, LINE, false, 5, true)
			c.draw_circle(ring, 6.0, GOLD, false, 2.5, true)
	else:
		for i in 3:
			_fan(c, head + Vector2(-8, -6), head + Vector2(-24 + 8 * i, -23 - i * 4), 5, back if i == 2 else shadow)
	c.draw_circle(head, 25.5, LINE, true, -1, true)
	c.draw_circle(head, 23.5, back, true, -1, true)
	c.draw_arc(head, 23, -2.33, -0.18, 24, rim, 2.3, true)
	c.draw_circle(head + Vector2(-1, 6), 16, shadow, true, -1, true)
	c.draw_arc(head + Vector2(-2, 4), 16, 0.72, 2.86, 18, metal, 5.0, true)
	# The two halves of the beak open independently.
	var lip := head + Vector2(20, 1)
	c.draw_colored_polygon(PackedVector2Array([lip + Vector2(-2, -4), lip + Vector2(16, 1 - sing * 7),
		lip + Vector2(1, 3)]), Color("ffe091"))
	c.draw_colored_polygon(PackedVector2Array([lip + Vector2(1, 3), lip + Vector2(13, 2 + sing * 6),
		lip + Vector2(-1, 8)]), Color("eb873b"))
	var eye := head + Vector2(8, -3)
	if blink:
		c.draw_arc(eye, 5, 0.14, PI - 0.14, 16, LINE, 3.0, true)
	else:
		c.draw_circle(eye, 7.4, GOLD, true, -1, true)
		c.draw_circle(eye, 6.1, Color("120f1d"), true, -1, true)
		c.draw_circle(eye + Vector2(2, -2), 2.1, Color.WHITE, true, -1, true)
	# The leading flight feather pivots up when the bird sings.
	var wing := Vector2(-13, -39)
	c.draw_circle(wing, 17.5, shadow, true, -1, true)
	for i in 3:
		var tip := Vector2(-48 + i * 6, -30 + i * 6 - 9 * sing)
		_fan(c, wing + Vector2(11, -7 + i * 4), tip, 8, shadow)
		c.draw_line(wing + Vector2(1, -6 + i * 5), tip + Vector2(6, 0), metal, 2, true)
	c.draw_arc(wing, 14, -2.33, 0.34, 20, rim, 2.4, true)
	if brass:
		for i in 8:
			var tooth := Vector2.from_angle(i * TAU / 8 + 0.26 * sing)
			c.draw_line(wing + tooth * 7, wing + tooth * 11, GOLD, 3, true)
		c.draw_circle(wing, 7.0, GOLD, false, 3, true)
		c.draw_circle(wing, 2.7, GOLD, true, -1, true)
	elif flour:
		for fleck: Vector2 in [Vector2(-28,-43), Vector2(-10,-48), Vector2(-19,-35), head + Vector2(-7,-15), head + Vector2(1,-19)]:
			c.draw_circle(fleck, 2, Color("fff6e3"), true, -1, true)
	else:
		for i in 3:
			c.draw_line(Vector2(5 + i * 6, -31), Vector2(8 + i * 6, -27), Color("faaf53"), 2, true)
	c.draw_set_transform(Vector2.ZERO)
