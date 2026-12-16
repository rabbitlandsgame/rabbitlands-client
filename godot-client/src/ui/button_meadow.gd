extends Control
## An illustrated page. Only the small rabbit layer redraws during a hop.
## All hit testing and drawing share the same local coordinates at any UI scale.

const Trail := preload("res://src/state/button_trail.gd")
const INK := Color("382f29")
const CREAM := Color("fff2c5")
const SUN := Color("ffe28c")
const BERRY := Color("ba483a")
const BROOK := Color("276d99")
const PALETTES := {
	"coat": ["34543a", "92ac57", "a4bb62", "466831", "ffe5a5"],
	"T02": ["404d32", "a9a450", "b5b661", "536735", "f7ce84"],
	"T05": ["302e45", "606b66", "6c7772", "2a4e47", "efad73"],
	"T04": ["274c40", "70a36b", "86b475", "306345", "e8e7c2"],
	"T09": ["1e283c", "425a68", "4c6575", "233f48", "b1eafa"],
	"letter": ["4f5133", "adad59", "d4c270", "777d42", "ffdc90"],
}

signal picked(tile: int)
var trail: Trail
var chapter := "coat"
var scarf := ""
var marked := -1
var hovered := -1
var reduced := false
var _rabbit: Control
var _hop: Tween
var _from: Vector2
var _via: Vector2
var _t := 1.0
var _facing := 1.0
var _dragging := false
var _palette: Array[Color] = []
var _sod := StyleBoxFlat.new()
var _glow := StyleBoxFlat.new()


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rabbit = Control.new()
	_rabbit.name = "Button"
	_rabbit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rabbit)
	_rabbit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rabbit.draw.connect(_draw_rabbit)
	_sod.set_corner_radius_all(8)
	_glow.set_corner_radius_all(8)
	_glow.set_border_width_all(2)
	resized.connect(refresh)
	mouse_exited.connect(func() -> void:
		hovered = -1
		_dragging = false
		queue_redraw())


func show_trail(model: Trail, key: String, ribbon: String, low_motion: bool) -> void:
	trail = model
	chapter = key
	scarf = ribbon
	reduced = low_motion
	_palette.clear()
	for value: String in PALETTES[key]:
		_palette.append(Color(value))
	hovered = -1
	marked = -1
	_dragging = false
	_facing = 1.0
	refresh()


func put_on(ribbon: String) -> void:
	scarf = ribbon
	_rabbit.queue_redraw()


func refresh() -> void:
	if _hop != null:
		_hop.kill()
	_t = 1.0
	queue_redraw()
	if is_instance_valid(_rabbit):
		_rabbit.queue_redraw()


func hop() -> void:
	refresh()
	var n := trail.moves.length()
	if n == 0:
		return
	_from = point(trail.stops[n-1])
	_via = point(trail.entrances[n])
	if _via.x != _from.x:
		_facing = signf(_via.x - _from.x)
	if reduced:
		return
	_t = 0.0
	var duration := 0.29 if _via != point(trail.at) else 0.22 if _via.distance_to(_from) > _span() * 1.5 else 0.15
	_hop = create_tween()
	_hop.tween_method(_animate, 0.0, 1.0, duration)


func _animate(value: float) -> void:
	_t = value
	_rabbit.queue_redraw()


func _span() -> float:
	return floorf(minf((size.x - 34.0) / trail.width, (size.y - 30.0) / trail.height))


func _origin() -> Vector2:
	return ((size - Vector2(trail.width, trail.height) * _span()) * 0.5).round()


func point(index: int) -> Vector2:
	return _origin() + (Vector2(trail.coord(index)) + Vector2(0.5, 0.5)) * _span()


func cell(pos: Vector2) -> int:
	return trail.tile(Vector2i(((pos - _origin()) / _span()).floor()))


func _gui_input(event: InputEvent) -> void:
	if trail == null or _span() <= 0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			hovered = cell(event.position)
			if hovered >= 0:
				picked.emit(hovered)
		accept_event()
	elif event is InputEventMouseMotion:
		var index := cell(event.position)
		if index == hovered:
			return
		hovered = index
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if index >= 0 else Control.CURSOR_ARROW
		if _dragging and event.button_mask & MOUSE_BUTTON_MASK_LEFT and index >= 0:
			# Drag through a rail or a tunnel without undoing on the landing.
			if index != trail.at and trail.cells[index] not in ["#", "="]:
				picked.emit(index)
		queue_redraw()


static func _oval(canvas: Control, center: Vector2, x: float, y: float, tint: Color, angle := 0.0) -> void:
	var points := PackedVector2Array()
	for k in 20:
		var p := Vector2.from_angle(TAU * k / 20.0) * Vector2(x, y)
		points.append(center + p.rotated(angle))
	canvas.draw_colored_polygon(points, tint)


func _flower(pos: Vector2, color: Color, r: float) -> void:
	for petal in 5:
		draw_circle(pos + Vector2.from_angle(petal * TAU / 5.0) * r, r * 0.83, color)
	draw_circle(pos, r * 0.75, Color("e7a346"))


func _hedge(seed_value: int) -> void:
	_oval(self, Vector2(0, 7), 31, 23, Color("19261688"))
	for k in 9:
		var pos := Vector2.from_angle(TAU * k / 9.0) * Vector2(19, 16)
		var r := 11.0 + (seed_value + k) % 4
		draw_circle(pos + Vector2(0, 3), r + 1, _palette[0].darkened(0.26))
		draw_circle(pos, r, _palette[3])
	draw_circle(Vector2(0, -4), 18, _palette[3])
	for k in 21:
		var p := Vector2.from_angle(k * 2.4) * (4.8 * sqrt(k)) - Vector2(0, 4)
		var tint := _palette[3].lerp(_palette[2], 0.12 + 0.14 * ((k + seed_value) % 4))
		_oval(self, p, 4, 7, tint, k + seed_value)
	if seed_value % 3 == 0:
		_flower(Vector2(-8, -9), _palette[4], 3)
		_flower(Vector2(12, 6), _palette[4], 2)


func _fence(index: int) -> void:
	var coord := trail.coord(index)
	var across := trail.tile(coord + Vector2i.RIGHT)
	var before := trail.tile(coord + Vector2i.LEFT)
	if across >= 0 and before >= 0 and trail.cells[across] != "#" and trail.cells[before] != "#":
		draw_set_transform(point(index), PI * 0.5, Vector2.ONE * (_span() / 64.0))
	for y in [-8, 6]:
		draw_rect(Rect2(-30, y, 60, 9), Color("503724"))
		draw_rect(Rect2(-29, y, 58, 6), Color("c88548"))
		draw_rect(Rect2(-29, y, 58, 2), Color("ffcf7c"))
	for x in [-22, 21]:
		draw_rect(Rect2(x-5, -18, 10, 39), Color("613d2a"))
		draw_rect(Rect2(x-4, -18, 7, 35), Color("b9763b"))
		draw_rect(Rect2(x-4, -18, 8, 5), Color("f1bd70"))
		draw_circle(Vector2(x, -5), 1.7, INK)
		draw_circle(Vector2(x, 9), 1.7, INK)


func _burrow(used: bool) -> void:
	_oval(self, Vector2(0, 3), 27, 19, Color("67472e"))
	_oval(self, Vector2.ZERO, 26, 17, Color("deb56b"))
	_oval(self, Vector2(0, 1), 21, 13, Color("271f23"))
	for x in [-18, 0, 17]:
		draw_circle(Vector2(x, -15 + abs(x) * 0.26), 2, SUN if not used else INK)
	if not used:
		for d in [-3, 3]:
			draw_polyline(PackedVector2Array([Vector2(-7, d-2), Vector2(0, d+2), Vector2(7, d-2)]), SUN, 2, true)


func _flag(side: String) -> void:
	var active := trail.total == trail.found
	var color := BERRY if side == "a" else BROOK
	_oval(self, Vector2(0, 21), 18, 5, Color("2a1d1b66"))
	draw_line(Vector2(-15, 21), Vector2(-15, -24), INK, 5, true)
	draw_line(Vector2(-16, 21), Vector2(-16, -24), SUN, 2, true)
	var cloth := PackedVector2Array([Vector2(-12,-22), Vector2(24,-22), Vector2(19,-8),
		Vector2(24,6), Vector2(-12,6)])
	draw_colored_polygon(cloth, color)
	cloth.append(cloth[0])
	draw_polyline(cloth, SUN if active else CREAM, 1.5, true)
	draw_circle(Vector2(-15,-24), 3, SUN)
	draw_string(get_theme_default_font(), Vector2(-4,0), side.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 21, Color.WHITE)
	if active:
		_spark(Vector2(9,16), 7, CREAM)


func _spark(pos: Vector2, radius: float, color: Color) -> void:
	var points := PackedVector2Array()
	for k in 8:
		points.append(pos + Vector2.from_angle(k * TAU / 8.0) * radius * (0.32 if k % 2 else 1.0))
	draw_colored_polygon(points, color)


func _find() -> void:
	draw_circle(Vector2.ZERO, 25, Color("fff46a33"))
	draw_circle(Vector2.ZERO, 20, Color("fff7ae45"))
	_oval(self, Vector2(0, 16), 13, 4, Color("42342077"))
	match chapter:
		"coat":
			draw_circle(Vector2(0,1), 17, Color("784623"))
			draw_circle(Vector2.ZERO, 15, SUN)
			draw_circle(Vector2.ZERO, 12, Color("bd7826"))
			draw_circle(Vector2(0,1), 10.5, Color("edaa3d"))
			for x in [-4, 4]:
				for y in [-4, 4]:
					draw_circle(Vector2(x,y), 2.45, Color("764523"))
			draw_arc(Vector2.ZERO, 14.0, -2.9, -1.3, 10, Color.WHITE, 2, true)
		"T02":
			for i in [-1, 1, 0]:
				var mid := Vector2(i * 9, (-7 if not i else 1))
				_oval(self, mid, 9, 14, Color("28462a"), i * 0.8)
				_oval(self, mid, 7, 12, Color("d6ed65") if not i else Color("98ce4c"), i * 0.8)
				draw_line(Vector2(0,17), mid, Color("418543"), 2, true)
		"T05":
			draw_circle(Vector2.ZERO, 17, Color("d68233"))
			draw_circle(Vector2.ZERO, 15, SUN)
			for r in [4, 9, 13]:
				draw_arc(Vector2.ZERO, r, 0, TAU, 24, Color("9b5a2d"), 2, true)
			draw_polyline(PackedVector2Array([Vector2(11,10), Vector2(15,14), Vector2(21,12)]), SUN, 4, true)
		"T04":
			draw_rect(Rect2(-6,-19,12,13), INK)
			draw_rect(Rect2(-5,-20,10,7), Color("d67c44"))
			draw_rect(Rect2(-7,-15,14,6), CREAM)
			draw_circle(Vector2(0,4), 15, INK)
			draw_circle(Vector2(0,4), 13, CREAM)
			draw_circle(Vector2(0,5), 11, Color("b8304a"))
			draw_circle(Vector2(-4,0), 3, Color.WHITE)
		"T09":
			_spark(Vector2.ZERO, 22, Color("fac76a"))
			_spark(Vector2.ZERO, 15, Color("fffdce"))
	_spark(Vector2(16,-14), 5, Color.WHITE)


func _postcard() -> void:
	# A closed page is a view of Ilyon's gate, at that chapter's time of day.
	var dusk := chapter in ["T05", "T09"]
	var sky := {"T02":"7eb6bf", "T04":"769eae", "T05":"383856", "T09":"172445", "letter":"be5464"}
	var horizon := {"T02":"ffe5a7", "T04":"f9dfb0", "T05":"ef9970", "T09":"7891b7", "letter":"ffe8a4"}
	var light := Color(horizon[chapter])
	var scale_to_page := size / Vector2(485, 374)
	draw_set_transform(Vector2.ZERO, 0, scale_to_page)
	for y in 96:
		var sky_color := Color(sky[chapter]).lerp(light, minf(1.0, y / 46.0))
		draw_rect(Rect2(0, y * 4, 485, 5), sky_color)
	var sun := Vector2(128, 80)
	if dusk:
		for k in 42:
			var p := Vector2((k * 73) % 485, (k * k * 31) % 133)
			_spark(p, k % 3 + 1.5, Color("f9f5d1ce"))
	for r in range(96, 32, -5):
		draw_circle(sun, r, Color("ffe5bd0e"))
	draw_circle(sun, 32, Color("fff1bb"))
	if not dusk:
		for x in [32, 214, 421]:
			var pos := Vector2(x, 50 + x % 81)
			_oval(self, pos, 65, 8, Color("fff7e298"))
			_oval(self, pos + Vector2(-8, -8), 23, 10, Color("fff7e285"))
			_oval(self, pos + Vector2(20, -5), 21, 8, Color("fff7e280"))
	for layer in 4:
		var points := PackedVector2Array([Vector2(-4, 377)])
		for i in 51:
			var hill := sin(i * 0.18 + 1.6 * layer) * 24.0 + cos(i * 0.28 + 1.2) * 9.0
			points.append(Vector2(i * 10 - 4, 143 + 25 * layer + hill))
		points.append(Vector2(496, 377))
		draw_colored_polygon(points, _palette[0].lerp(light, 0.68 - layer * 0.17))
	var wall := _palette[0].darkened(0.35)
	for x in range(270, 485, 39):
		var p := Vector2(x, 197 + 10 * sin(x * 0.03))
		var tall := 26 + x % 48
		draw_colored_polygon(PackedVector2Array([p-Vector2(17, 0), p-Vector2(0, tall), p+Vector2(17, 0)]), wall)
	draw_rect(Rect2(312, 144, 190, 49), wall)
	for x in range(312, 485, 17):
		draw_rect(Rect2(x, 137, 10, 11), wall)
	for x in [334, 422]:
		draw_rect(Rect2(x-21, 106, 42, 94), wall)
		draw_colored_polygon(PackedVector2Array([Vector2(x-27, 106), Vector2(x, 64),
			Vector2(x+27, 106)]), _palette[0].darkened(0.55))
		draw_line(Vector2(x, 64), Vector2(x, 37), INK, 2, true)
		draw_colored_polygon(PackedVector2Array([Vector2(x, 37), Vector2(x-30, 44),
			Vector2(x, 52)]), BROOK if chapter == "letter" and x == 422 else BERRY)
		for k in [-1, 1]:
			var lantern := Vector2(x + 9 * k, 122)
			draw_rect(Rect2(lantern, Vector2(5, 13)), SUN)
			draw_circle(lantern + Vector2(2, 7), 12, Color("ffad4040"))
	draw_rect(Rect2(357, 168, 42, 44), light)
	draw_circle(Vector2(378, 168), 21, light)
	for x in range(0, 490, 4):
		var rise := 192 + 10 * sin(x * 0.01)
		draw_rect(Rect2(x, rise, 5, 190), _palette[3])
	draw_colored_polygon(PackedVector2Array([Vector2(370,186), Vector2(386,186), Vector2(349,218),
		Vector2(423,261), Vector2(267,350), Vector2(213,349), Vector2(357,262), Vector2(310,219)]),
		_palette[1].lerp(light, 0.44))
	_oval(self, Vector2(180, 366), 367, 109, _palette[1])
	for x in range(-7, 246, 54):
		var pos := Vector2(x, 190 + x % 17)
		draw_line(pos, pos + Vector2(-6, 90), Color("5d422e"), 12)
		draw_line(pos, pos + Vector2(-6, 90), Color("bd8952"), 6)
	for y in [221, 245]:
		draw_line(Vector2(0, y), Vector2(222, y - 5), Color("69492e"), 12)
		draw_line(Vector2(0, y-3), Vector2(222, y-8), Color("bc8b56"), 5)
	for i in 45:
		var pt := Vector2((i * 157) % 485, 270 + i * 53 % 100)
		if pt.x < 214 and pt.x > 78:
			continue
		_oval(self, pt, 4, 12, _palette[3], -0.42)
		_oval(self, pt + Vector2(6, 3), 3, 9, _palette[0], 0.74)
		if i % 3 == 0:
			_flower(pt + Vector2(2,-10), _palette[4], 4)
	if chapter == "letter":
		# Ten pennants, one for each exit on the runner's new watch.
		for i in 10:
			var left := Vector2(i * 49, 31 * sin(PI * i / 10.0))
			var right := Vector2((i + 1) * 49, 31 * sin(PI * (i + 1) / 10.0))
			var pennant := PackedVector2Array([left.lerp(right, 0.14), left.lerp(right, 0.86),
				left.lerp(right, 0.5) + Vector2(-5, 27), left.lerp(right, 0.14)])
			draw_colored_polygon(pennant.slice(0, 3), BERRY if i % 2 == 0 else BROOK)
			draw_polyline(pennant, CREAM, 1.6, true)
			draw_line(left, right, INK, 2.5, true)
		for i in 13:
			var p := Vector2(22 + i * 20, 145 + 26 * sin(i * 1.4))
			_spark(p, 4.0 + i % 5, CREAM)
	for x in [-6, 440, 492, 49, 265, 386, 222, 115, 326, 179]:
		draw_set_transform(Vector2(x, 358 + x % 42) * scale_to_page, 0, scale_to_page * 1.6)
		_hedge(x + 18)
	draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	if trail == null:
		if not _palette.is_empty():
			_postcard()
		return
	if _span() <= 0.0:
		return
	var span := _span()
	draw_rect(Rect2(Vector2.ZERO, size), _palette[0])
	# A little leaf litter outside the clipped turf and a shadow under its edge.
	for k in 160:
		var pos := Vector2(fmod(k * 71.69, size.x), fmod(k * k * 17.1, size.y))
		_oval(self, pos, 3 + k % 3, 9, _palette[3].lerp(_palette[1], 0.12), k * 2.4)
		if k % 8 == 0:
			_flower(pos, _palette[4], 2)
	var place := Rect2(_origin(), Vector2(trail.width, trail.height) * span)
	draw_rect(place.grow(4), Color("151c18a0"))
	var next := {}
	for direction: String in trail.links[trail.at]:
		if trail.legal(direction):
			next[trail.links[trail.at][direction].x] = true
	for index in trail.cells.length():
		var xy := trail.coord(index)
		var pos := point(index)
		var soil := Rect2(pos - Vector2.ONE * (span * 0.5 - 1), Vector2.ONE * (span - 2))
		_sod.bg_color = _palette[1 + (xy.x + xy.y) % 2]
		if trail.tracks.has(index):
			_sod.bg_color = _sod.bg_color.lerp(_palette[0], 0.52)
		draw_style_box(_sod, soil)
		for k in 3:
			var tip := pos + Vector2(sin(88 * k + index) * 0.39, cos(25 * k + index * 11) * 0.39) * span
			draw_line(tip, tip + Vector2(3, -3), Color("fff7cd45"), 1.6, true)
			draw_line(tip, tip + Vector2(-2, -4), Color("3055254a"), 1.7, true)
		if next.has(index) or marked == index or (hovered == index and trail.tracks.has(index)):
			var high := marked == index
			_glow.border_color = Color("fffacc") if not high else Color("ffcc41")
			_glow.bg_color = Color("fffcc851") if high or hovered == index else Color("ffef9628")
			_glow.set_border_width_all(4 if high else 2)
			draw_style_box(_glow, soil.grow(-2))
			if next.has(index) and trail.cells[index] == ".":
				draw_circle(pos, 4.5, Color("fffad4dd"))
	for index in trail.cells.length():
		var pos := point(index)
		draw_set_transform(pos, 0.0, Vector2.ONE * (span / 64.0))
		match trail.cells[index]:
			"#": _hedge(index)
			"=": _fence(index)
			"o": _burrow(trail.tracks.has(index))
			"a", "b": _flag(trail.cells[index])
			"*":
				if not trail.tracks.has(index):
					_find()
			".":
				if index % 3 == 0 and not trail.tracks.has(index):
					_flower(Vector2(-16, 17), _palette[4], 1.7)
	draw_set_transform(Vector2.ZERO)
	for i in range(1, trail.stops.size()):
		var start := point(trail.stops[i-1])
		var end := point(trail.entrances[i])
		var count := 6 if start.distance_to(end) > span * 1.5 else 3
		for n in count:
			var spot := start.lerp(end, (n + 0.5) / float(count))
			spot += (end - start).normalized().orthogonal() * (3 if n % 2 else -3)
			draw_circle(spot, 2, Color("ffe2a2c4"))
	for index: int in trail.stops:
		if index == trail.at or trail.cells[index] == "o":
			continue
		draw_set_transform(point(index), 0, Vector2.ONE * span / 64)
		_oval(self, Vector2(0,3), 6.5, 5.5, CREAM)
		for n in [-1, 0, 1]:
			draw_circle(Vector2(n * 6, -7 + abs(n) * 2), 2.4, CREAM)
	draw_set_transform(Vector2.ZERO)
	if marked != -1:
		var aim := point(marked)
		var s := span * 0.5 - 8
		draw_arc(aim, s, 0, TAU, 40, INK, 5, true)
		draw_arc(aim, s, 0, TAU, 40, SUN, 3, true)
		_spark(aim - Vector2(s * 0.71, s * 0.71), 10, Color.WHITE)


func _draw_rabbit() -> void:
	if trail == null:
		if not _palette.is_empty():
			var portrait := chapter == "letter"
			if portrait:
				# Two little recruits hiding behind the hedge.
				_facing = -1.0
				_paint_rabbit(Vector2(384, 297), 0.92, 0.0)
				_paint_rabbit(Vector2(431, 304), 0.76, 0.0)
				_facing = 1.0
			_paint_rabbit(Vector2(145, 248) * size / Vector2(485, 374), size.y / (104.0 if portrait else 126.0), 0.0)
		return
	if _span() <= 0.0:
		return
	var pos := point(trail.at)
	var scale_factor := _span() / 64.0
	var lift := 0.0
	if _t < 1.0:
		if _via == pos:
			pos = _from.lerp(pos, _t)
			lift = sin(PI * _t)
		elif _t < 0.5:
			pos = _from.lerp(_via, 2.0 * _t)
			scale_factor *= 1.0 - _t * 1.8
		else:
			scale_factor *= 0.1 + (_t - 0.5) * 1.8
	_paint_rabbit(pos, scale_factor, lift)


func _paint_rabbit(pos: Vector2, scale_factor: float, lift: float) -> void:
	_oval(_rabbit, pos + Vector2(0, scale_factor * 20), (21 - lift * 6) * scale_factor,
		6 * scale_factor, Color("20231a80"))
	_rabbit.draw_set_transform(pos + Vector2(0, (2 - 12 * lift) * scale_factor),
		_facing * -lift * 0.1, Vector2(_facing, 1) * scale_factor)
	# A lop ear, a brass collar button and a long back foot.
	var fur := Color("fff5dc")
	var shade := Color("dac098")
	var ear := Color("e28d7b")
	var ribbon := BERRY if scarf == "a" else BROOK
	_rabbit.draw_circle(Vector2(-20, 8), 7, INK)
	_rabbit.draw_circle(Vector2(-20, 8), 5.4, fur)
	_oval(_rabbit, Vector2(-5, 5), 15, 15, INK)
	_oval(_rabbit, Vector2(-5, 5), 13, 13, shade)
	_oval(_rabbit, Vector2(-8, 5), 10, 11, fur)
	_oval(_rabbit, Vector2(-6 - 5 * lift, 16), 11, 5, INK)
	_oval(_rabbit, Vector2(-6 - 5 * lift, 16), 9.3, 3, fur)
	_oval(_rabbit, Vector2(9 + lift * 6, 15), 6, 4.5, INK)
	_oval(_rabbit, Vector2(9 + lift * 6, 15), 4.7, 3, fur)
	if scarf != "":
		_rabbit.draw_colored_polygon(PackedVector2Array([Vector2(-5,5), Vector2(-22,2),
			Vector2(-18,-2), Vector2(-22,-7), Vector2(1,-1)]), ribbon)
		_oval(_rabbit, Vector2(6,5), 11, 6, INK)
		_oval(_rabbit, Vector2(6,5), 10, 4.5, ribbon)
	for i in 2:
		var center := Vector2(-3 + 12 * i - 4 * lift, -16 - 3 * i)
		var angle := -0.77 + 0.58 * i - lift * 0.38
		_oval(_rabbit, center, 6, 13, INK, angle)
		_oval(_rabbit, center, 4.5, 11.5, fur, angle)
		_oval(_rabbit, center, 2.4, 8, ear, angle)
	_oval(_rabbit, Vector2(8,-4), 14.8, 12.5, INK)
	_oval(_rabbit, Vector2(8,-4), 13.2, 10.9, fur)
	_oval(_rabbit, Vector2(16,0), 6, 5.5, fur)
	_rabbit.draw_circle(Vector2(12,-6), 3.6, INK)
	_rabbit.draw_circle(Vector2(13,-7), 1.3, Color.WHITE)
	_oval(_rabbit, Vector2(6,0), 3.7, 2.1, Color("f2ad8b"))
	_rabbit.draw_circle(Vector2(21,-2), 2.2, Color("924837"))
	_rabbit.draw_line(Vector2(21,0), Vector2(19,2), INK, 1, true)
	if scarf != "":
		_rabbit.draw_circle(Vector2(4,7), 3, Color("73452c"))
		_rabbit.draw_circle(Vector2(4,7), 2, SUN)
	_rabbit.draw_set_transform(Vector2.ZERO)
