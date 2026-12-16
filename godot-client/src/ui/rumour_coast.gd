extends Control
## A little woodcut on the journal's rumour page. Rendered at the current
## canvas scale. A light, a fishing boat and a croft above the tide.

const ForgeStage := preload("res://src/ui/forge_stage.gd")
const SIGNATURE := 145
const FOURTH_KNOCK := 146
const SKIES := [
	["242742","624963","ffb26c","353656","223448","172438","6686a1"],
	["18334e","487878","ffd588","4d786a","295049","133639","4d9997"],
	["171b39","394678","b585a4","424c70","202e50","111d38","466090"],
	["3b364a","90615c","f8c365","725347","423d43","271f31","ad7160"]
]
const GOLD := Color("ffe39c")
const DARK := Color("121b29")
var seed_id := 0
var coast := 0
var show_case := false:
	set(value):
		if show_case != value:
			show_case = value
			queue_redraw()


func set_isle(story: int, evening: bool) -> void:
	seed_id = story
	coast = 2 if evening else [0, 1, 3][story % 3]
	queue_redraw()


func _shape(points: Array, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array(points), color)


func _draw() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_id * 8139 + 12
	var palette: Array[Color] = []
	for tone: String in SKIES[coast]:
		palette.append(Color(tone))
	# The right half is illustrated. Keep the left quiet for live place names.
	draw_set_transform(Vector2.ZERO, 0, Vector2(size.x / 428.0, size.y / 108.0))
	for i in 36:
		var stripe := palette[0].lerp(palette[1], i / 16.0) if i < 16 else palette[1].lerp(palette[2], (i-16) / 20.0)
		draw_rect(Rect2(0, i*2, 428, 2.25), stripe)
	var sun := Vector2(305 + seed_id % 31, 29 + seed_id % 10)
	for halo in [32, 23, 17]:
		draw_circle(sun, halo, Color(GOLD, 0.09))
	draw_circle(sun, 13, Color("fff0bc"))
	if coast == 2:
		draw_circle(sun+Vector2(5,-3), 12, palette[1])
		for i in 27:
			draw_circle(Vector2(rng.randf_range(180,420),rng.randf_range(3,35)),rng.randf_range(.35,1.05),GOLD)
	else:
		for i in 8:
			var x := rng.randf_range(190,391)
			var y := rng.randf_range(9,45)
			draw_line(Vector2(x,y), Vector2(x+rng.randf_range(7,36),y), Color(GOLD,0.31),1.6,true)
	for layer in 2:
		var hills: Array = [Vector2(0,74)]
		for i in 40:
			hills.append(Vector2(i*11,54 + layer*10 + sin(i*0.67+seed_id+layer)*6 + rng.randf_range(-5,4)))
		hills.append(Vector2(429,74))
		_shape(hills, palette[3+layer])
	draw_rect(Rect2(0,71,428,37),palette[6])
	for i in 65:
		var x := rng.randf_range(155,401)
		var y := rng.randf_range(71,107)
		draw_line(Vector2(x,y), Vector2(x+rng.randf_range(3,24),y), Color(palette[5],0.43),1.4)
	for i in 19:
		var width := rng.randf_range(2,9)+i*0.3
		var pos := Vector2(sun.x + rng.randf_range(-8,8),72+i*1.9)
		draw_line(pos-Vector2(width,0),pos+Vector2(width,0),Color(GOLD,0.62-i*.023),1.4)
	# Headland, the watch light and its keeper's house.
	_shape([Vector2(330,78),Vector2(341,73),Vector2(349,63),Vector2(368,57),
		Vector2(391,59),Vector2(403,54),Vector2(428,52),Vector2(428,83)],palette[5])
	_shape([Vector2(332,77),Vector2(354,69),Vector2(372,69),Vector2(394,63),
		Vector2(428,60),Vector2(428,87),Vector2(397,82)],DARK)
	var light := Vector2(368,26)
	_shape([light, Vector2(298,20), Vector2(298,34)], Color(GOLD,.20))
	_shape([Vector2(359,62),Vector2(364,31),Vector2(373,31),Vector2(377,61)],Color("f8d1a2"))
	_shape([Vector2(368,31),Vector2(373,31),Vector2(377,61),Vector2(369,61)],palette[4])
	draw_rect(Rect2(362,22,12,9),DARK)
	draw_rect(Rect2(364,23,7,6),GOLD)
	draw_circle(light,10,Color(GOLD,.21))
	_shape([Vector2(359,22),Vector2(368,15),Vector2(377,22)],DARK)
	draw_rect(Rect2(360,30,16,2),DARK)
	draw_rect(Rect2(365,42,2,4),DARK)
	draw_rect(Rect2(363,55,4,6),DARK)
	_house(Vector2(388,58),palette[4])
	for i in 4:
		_pine(Vector2(398+i*8,59-i),rng.randf_range(17,36),palette[5])
	# A tiny sail, reflected in a few broken lines.
	var boat := Vector2(262 + seed_id % 21, 84 + seed_id % 9)
	draw_line(boat,boat+Vector2(0,-25),DARK,1.4,true)
	_shape([boat+Vector2(-12,-4),boat+Vector2(-1,-24),boat+Vector2(-1,-5)],Color("ffe9bc"))
	_shape([boat+Vector2(1,-5),boat+Vector2(1,-20),boat+Vector2(9,-6)],Color("d68555"))
	_shape([boat+Vector2(-14,-2),boat+Vector2(14,-2),boat+Vector2(9,3),boat+Vector2(-8,3)],DARK)
	for i in 3:
		draw_line(boat+Vector2(-10+i*4,5+i*3),boat+Vector2(11-i*3,5+i*3),Color(DARK,.53),1.6)
	for i in 3:
		var bird := Vector2(247 + i*16, 20 + (seed_id+i*7) % 17)
		draw_polyline(PackedVector2Array([bird+Vector2(-5,-3),bird+Vector2(-2,-2),bird,
			bird+Vector2(2,-2),bird+Vector2(5,-3)]), DARK, 1.4, true)
	_shape([Vector2(0,52),Vector2(195,58),Vector2(217,80),Vector2(222,92),
		Vector2(249,103),Vector2(271,108),Vector2(0,108)],DARK)
	for i in 6:
		_pine(Vector2(164+i*12,73+4*i),rng.randf_range(22,52),DARK)
	draw_rect(Rect2(0,0,72,108), DARK)
	var edge := Color(DARK,0.0)
	draw_polygon(PackedVector2Array([Vector2(72,0),Vector2(254,0),Vector2(254,108),Vector2(72,108)]),
		PackedColorArray([DARK,edge,edge,DARK]))
	if show_case:
		_dispatch_case()
	elif seed_id == FOURTH_KNOCK:
		_forge(rng)
	elif seed_id == SIGNATURE:
		_register(rng)
	draw_line(Vector2(0,107),Vector2(428,107),Color("bb8744"),2)


## The same three chimes Pim plays. Keep the fourth sound a mystery.
func _forge(rng: RandomNumberGenerator) -> void:
	var bronze := Color("d18748")
	draw_rect(Rect2(283, 0, 145, 108), Color("372631"))
	# Fading light on the hearth bricks and sparks around the hanging nails.
	for row in 10:
		for col in 6:
			var x := 284 + col * 26 - (row % 2) * 13
			var width := mini(24, 428 - x)
			if width > 0:
				draw_rect(Rect2(x, row * 11, width, 10),
					Color("412c32").lerp(Color("984132"), rng.randf_range(0.0, 0.34) + 0.002 * row * row))
	for r in [74, 60, 46, 35, 30, 22]:
		draw_circle(Vector2(353, 112), r, Color("ff7c3130"))
	for i in 47:
		draw_circle(Vector2(rng.randf_range(290, 420), rng.randf_range(18, 99)),
			rng.randf_range(.4, 1.3), GOLD if i % 3 == 0 else Color("f9914b"))
	draw_rect(Rect2(274, 0, 17, 108), DARK)
	draw_rect(Rect2(279, 0, 7, 108), Color("834635"))
	_shape([Vector2(229,0), Vector2(253,0), Vector2(281,41), Vector2(281,69)], DARK)
	draw_rect(Rect2(274, 7, 154, 13), DARK)
	for y in [9, 17]:
		draw_line(Vector2(274,y), Vector2(428,y), bronze, 1.5)
	var scale_xy := size / Vector2(428, 108)
	var chime_scale := Vector2.ONE * minf(scale_xy.x, scale_xy.y) * 0.47
	for i in 3:
		var p := Vector2(313 + 43 * i, 45)
		draw_line(Vector2(p.x, 13), p, bronze, 2.0)
		draw_circle(Vector2(p.x, 13), 3, GOLD)
		draw_set_transform(p * scale_xy, 0, chime_scale)
		ForgeStage.draw_chime(self, i)
		draw_set_transform(Vector2.ZERO, 0, scale_xy)
	_shape([Vector2(212,108), Vector2(281,87), Vector2(311,99), Vector2(378,93),
		Vector2(428,88), Vector2(428,108)], DARK)


## Six names to a page. The last mark is a little different.
func _register(rng: RandomNumberGenerator) -> void:
	var tea := Color("c5874c")
	var ink := Color("472e3b")
	_shape([Vector2(159,108), Vector2(218,85), Vector2(428,79), Vector2(428,108)], DARK)
	for direction in [-1, 1]:
		var side := float(direction)
		var top := Vector2(286, 41)
		var bottom := Vector2(286, 96)
		var edge := top + Vector2(48 * side, -6)
		var corner := bottom + Vector2(62 * side, -6)
		_shape([top, edge + Vector2(4 * side, 1), corner + Vector2(6 * side, 6),
			bottom + Vector2.DOWN * 6], Color("933e2f"))
		_shape([top, edge, corner + Vector2(2 * side, 4), bottom + Vector2.DOWN * 3], tea)
		_shape([top, edge, corner, bottom], Color("ffe0a2") if side < 0 else Color("f9cb80"))
		_shape([top, top + Vector2(7 * side, -1), bottom + Vector2(8 * side, -1), bottom], tea)
		for line in 6:
			var p := top + Vector2(12 * side, 5 + line * 6)
			var end := p + Vector2((31 + line * 1.2) * side, -4)
			draw_line(p, end, tea, 1)
			var last := p
			for j in 7:
				var dot := p.lerp(end, j * .11) + Vector2(0, rng.randf_range(-3.8, 0))
				draw_line(last, dot, ink, 1, true)
				last = dot
	for i in 6:
		draw_circle(Vector2(302 + i * 4, 84 - i % 2 * 2), 1.25, ink)
	# Inkwell and feather beside the ledger.
	draw_rect(Rect2(363, 79, 25, 17), ink)
	draw_rect(Rect2(368, 73, 15, 6), ink)
	draw_rect(Rect2(366, 72, 19, 3), GOLD)
	draw_rect(Rect2(367, 82, 4, 8), Color("966156"))
	_shape([Vector2(378,65), Vector2(379,47), Vector2(394,29), Vector2(407,19),
		Vector2(404,38), Vector2(391,45), Vector2(401,42), Vector2(394,52)], Color("ffeac0"))
	draw_line(Vector2(374,77), Vector2(403,26), tea, 1.7, true)


## Four scores on a worn leather dispatch case, the first clue on the plaza.
func _dispatch_case() -> void:
	var edge := Color("48241c")
	var leather := Color("99412b")
	var rim := Color("d57839")
	var brass := Color("e3a249")
	_shape([Vector2(145,108),Vector2(182,88),Vector2(223,85),Vector2(257,108)], DARK)
	# Handle, concertina sides and flap.
	_shape([Vector2(182,47),Vector2(185,29),Vector2(211,25),Vector2(219,44),
		Vector2(211,44),Vector2(207,33),Vector2(192,35),Vector2(191,47)], edge)
	draw_polyline(PackedVector2Array([Vector2(184,40),Vector2(186,30),Vector2(210,26),Vector2(215,37)]),rim,2,true)
	_shape([Vector2(151,47),Vector2(246,35),Vector2(256,89),Vector2(164,103)],DARK)
	_shape([Vector2(154,47),Vector2(241,37),Vector2(254,87),Vector2(166,100)],edge)
	_shape([Vector2(164,51),Vector2(244,38),Vector2(253,86),Vector2(172,98)],leather)
	_shape([Vector2(156,48),Vector2(244,36),Vector2(248,61),Vector2(234,72),
		Vector2(184,79),Vector2(169,74)],edge)
	_shape([Vector2(155,47),Vector2(243,36),Vector2(247,57),Vector2(232,68),
		Vector2(183,75),Vector2(169,70)],Color("bf6237"))
	draw_line(Vector2(156,47), Vector2(242,36), Color("ffc172"), 2, true)
	_shape([Vector2(182,44),Vector2(194,43),Vector2(200,82),Vector2(188,84)],edge)
	draw_rect(Rect2(187,67,13,11),brass)
	draw_rect(Rect2(190,69,7,7),edge)
	draw_circle(Vector2(193,71),2,GOLD)
	for i in 4:
		var a := Vector2(212+8*i,45+i%2*2)
		var b := a + Vector2(-12,35-i%2*4)
		draw_line(a+Vector2.RIGHT,b+Vector2.RIGHT,Color("f4be79"),3,true)
		_shape([a, a+Vector2(-3,15), b, a+Vector2(-8,14)],DARK)
	for nail in [Vector2(171,53),Vector2(237,44),Vector2(176,92),Vector2(247,82)]:
		draw_circle(nail,1.7,brass)


func _house(p: Vector2, wall: Color) -> void:
	draw_rect(Rect2(p-Vector2(9,11),Vector2(18,12)),wall)
	_shape([p+Vector2(-12,-11),p+Vector2(-4,-19),p+Vector2(5,-19),p+Vector2(12,-11)],DARK)
	draw_rect(Rect2(p-Vector2(-4,22),Vector2(3,9)),DARK)
	for x in [-6,1]:
		draw_rect(Rect2(p+Vector2(x,-8),Vector2(3,4)),GOLD)


func _pine(base: Vector2, h: float, tone: Color) -> void:
	draw_line(base,base-Vector2(0,h),tone,2)
	for i in 3:
		var top := base-Vector2(0,h*(1.0-.21*i))
		_shape([top,top+Vector2(-h*.17,h*.46),top+Vector2(h*.17,h*.46)],tone)
