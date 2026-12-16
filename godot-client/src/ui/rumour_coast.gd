extends Control
## A little woodcut on the journal's rumour page. Rendered at the current
## canvas scale. A light, a fishing boat and a croft above the tide.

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
	draw_line(Vector2(0,107),Vector2(428,107),Color("bb8744"),2)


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
