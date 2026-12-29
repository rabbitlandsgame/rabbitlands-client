extends Control
## A miniature on each move in the pact book. All three use the clues the
## player can read, including the real sigils from the spell catalogue.
const GOLD := Color("ecbf76")
const SEA := Color("7be1cc")
const PAPER := Color("e3c990")
const ROSE := Color("f79486")
const INK := Color("131820")

var species: String
var choice: String
var detail: String
var lane: int
var sigil: Texture2D

func setup(key: String, turn: Dictionary, column: int, spells: SpellCatalog) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = 99
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	species = key
	lane = column
	choice = turn.choices[lane]
	detail = turn.tiles[lane]
	if species == "living_spellbook" and spells:
		for id: int in spells.spell_ids():
			if spells.spell(id).get("name") == choice:
				sigil = spells.icon_for(id)
				break

func _draw() -> void:
	if size.x < 8: return
	var palette: Array = {
		"living_spellbook": [Color("182430"), Color("255151")],
		"manticore": [Color("412533"), Color("b16040")],
		"cerberus": [Color("1e2027"), Color("614132")],
		"vampire": [Color("211a36"), Color("623754")],
	}.get(species, [INK, INK])
	for i in 22:
		draw_rect(Rect2(0, i * size.y / 22.0, size.x, size.y / 22.0 + 1),
			palette[0].lerp(palette[1], float(i) / 21.0))
	var scale_factor := minf(1.0, size.x / 144.0)
	draw_set_transform(size * 0.5, 0, Vector2.ONE * scale_factor)
	for i in 19:
		var point := Vector2(sin(13.7 * i + lane) * 64, cos(8.7 * i - lane) * 40)
		draw_circle(point, 0.5 + (i % 3) * 0.3, Color(GOLD, 0.5))
	match species:
		"living_spellbook": _page()
		"manticore": _hunt()
		"cerberus": _gate()
		"vampire": _manor()
	draw_set_transform(Vector2.ZERO)
	draw_rect(Rect2(Vector2.ONE, size - Vector2.ONE * 2), Color(GOLD, 0.34), false, 1)
	for x: float in [9.0, size.x - 9.0]:
		_diamond(Vector2(x, 9), 2.5, GOLD)

func _diamond(at: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([at + Vector2.UP * radius, at + Vector2.RIGHT * radius,
		at + Vector2.DOWN * radius, at + Vector2.LEFT * radius]), color)

func _glow(at: Vector2, radius: float, color: Color) -> void:
	for i in range(6, 0, -1):
		draw_circle(at, radius * float(i) / 6.0, Color(color, 0.06))

func _page() -> void:
	_glow(Vector2.ZERO, 48, SEA)
	for side in [-1, 1]:
		var fold := PackedVector2Array([Vector2(0, -23), Vector2(14 * side, -30),
			Vector2(45 * side, -31), Vector2(45 * side, 22), Vector2(16 * side, 24), Vector2(0, 32)])
		draw_colored_polygon(fold, PAPER if side == 1 else Color("cda96f"))
		draw_polyline(fold, Color("754c34"), 1.5, true)
		for j in 7:
			var y := -21 + j * 6
			draw_line(Vector2(21 * side, y), Vector2(39 * side, y - 2), Color("896035"), 1.5)
		draw_line(Vector2(39 * side, 28), Vector2(7 * side, 32), GOLD, 2)
	draw_circle(Vector2.ZERO, 26, Color("314444"))
	draw_arc(Vector2.ZERO, 26, 0, TAU, 48, GOLD, 2, true)
	if sigil:
		draw_texture_rect(sigil, Rect2(-21, -21, 42, 42), false)
	else:
		_diamond(Vector2.ZERO, 18, SEA)
		_diamond(Vector2.ZERO, 14, INK)
	_diamond(Vector2(0, -31), 4, GOLD)

func _hunt() -> void:
	draw_circle(Vector2(27, -18), 14, Color("f5ae62"))
	for i in 2:
		var ridge := PackedVector2Array([Vector2(-71, 35)])
		for x in range(-71, 72, 8):
			ridge.append(Vector2(x, 12 + 9 * i + 10 * sin(x * 0.1 + lane + i) + 4 * cos(x)))
		ridge.append(Vector2(71, 35))
		draw_colored_polygon(ridge, Color("753945") if i == 0 else Color("371f30"))
	for side in [-1, 1]:
		draw_line(Vector2(8 * side, 14), Vector2(44 * side, 44), Color(GOLD, 0.6), 1.5, true)
	if detail == "Quills":
		for j in range(-1, 2):
			var tip := Vector2(j * 27 - 10, 28 - 8 * abs(j))
			var tail := tip + Vector2(23, -49)
			draw_line(tail, tip, INK, 6, true)
			draw_line(tail, tip, ROSE, 2, true)
			draw_colored_polygon(PackedVector2Array([tip + Vector2(-4, -15), tip,
				tip + Vector2(14, -8)]), PAPER)
	else:
		var direction := Vector2(0, -1) if detail == "Open" else Vector2((lane - 1) * 0.65, -1).normalized()
		_glow(Vector2.ZERO, 38, SEA)
		var tip := direction * 24
		draw_line(-tip, tip, SEA, 4, true)
		for side in [-1, 1]:
			draw_line(tip, tip - 18 * direction.rotated(side * 0.83), SEA, 4, true)

func _gate() -> void:
	var colors: Array[Color] = [Color("b0774d"), Color("93a8bb"), Color("8ed6d7")]
	var light := colors[lane]
	if detail == "Broken": light = Color("706356")
	if detail == "Fangs": light = ROSE
	if detail == "Exposed": light = SEA
	_glow(Vector2.ZERO, 40, light)
	for side in [-1, 1]:
		for i in 5:
			draw_rect(Rect2(35 * side - 7, i * 10 - 12, 14, 9), Color("69615f"))
		draw_line(Vector2(35 * side, -14), Vector2(0, -39), GOLD, 3, true)
	var frame := PackedVector2Array([Vector2(-26, 37), Vector2(-26, -10),
		Vector2(0, -30), Vector2(26, -10), Vector2(26, 37), Vector2(-26, 37)])
	draw_colored_polygon(frame, light.darkened(0.56))
	draw_polyline(frame, light, 2.0, true)
	for x in range(-20, 21, 10):
		draw_line(Vector2(x, -27 + abs(x) * 0.75), Vector2(x, 35), light, 1 if lane == 0 else 2, true)
	if lane == 0:
		for y in [-3, 23]: draw_line(Vector2(-26, y), Vector2(26, y), INK, 4)
	elif lane == 2:
		for y in [4, 24]: _diamond(Vector2(0, y), 9, light)
	if detail == "1 / 2" or detail == "Broken":
		draw_polyline(PackedVector2Array([Vector2(12,-18), Vector2(-7,2), Vector2(3,6),
			Vector2(-19,35)]), INK, 5, true)
	if choice.begins_with("Hit"):
		var focus := Vector2(0, 3)
		draw_circle(focus, 21, INK)
		draw_arc(focus, 18, 0.6, TAU - 0.6, 44, light, 5, true)
		_diamond(focus, 9, light)
	_diamond(Vector2(0, -35), 6, GOLD)

func _manor() -> void:
	var shine := SEA if detail == "Free" else GOLD
	draw_circle(Vector2(31, -24), 13, PAPER)
	draw_circle(Vector2(35, -27), 11, Color("34223f"))
	for x in [-44, 42]:
		draw_rect(Rect2(x-8, 9, 16, 29), INK)
		draw_colored_polygon(PackedVector2Array([Vector2(x-10, 9), Vector2(x, -17), Vector2(x+10, 9)]), INK)
		draw_rect(Rect2(x-2, 15, 4, 8), shine)
	_glow(Vector2.ZERO, 39, shine)
	if choice in ["Cellar", "Gallery", "Chapel"]:
		draw_rect(Rect2(-28,-4,56,42), INK)
		draw_arc(Vector2(0,-4), 26, PI, TAU, 36, INK, 7, true)
		draw_arc(Vector2(0,-4), 23, PI, TAU, 36, shine, 2, true)
		match choice:
			"Cellar":
				for j in 6: draw_rect(Rect2(-20+j*2, 31-j*5, 41-j*4, 3), shine)
			"Gallery":
				draw_rect(Rect2(-14,-7,28,38), shine, false, 2)
				draw_circle(Vector2(0,4),6,shine)
				draw_arc(Vector2(0,24),10,PI,TAU,16,shine,4,true)
			"Chapel":
				draw_arc(Vector2(0,12),12,PI,TAU,18,shine,4,true)
				draw_line(Vector2(-15,16),Vector2(15,16),shine,4)
				draw_circle(Vector2(0,22),3,shine)
	elif choice == "Ward":
		for r in [18, 24]: draw_arc(Vector2.ZERO,r,0,TAU,40,PAPER,2,true)
		_diamond(Vector2.ZERO, 15, SEA)
		_diamond(Vector2.ZERO, 10, INK)
	elif choice == "Lantern":
		draw_arc(Vector2(0,-20),8,PI,TAU,16,GOLD,3,true)
		draw_rect(Rect2(-13,-16,26,37), INK)
		draw_rect(Rect2(-10,-13,20,30), GOLD)
		for y in [-18,22]:draw_line(Vector2(-17,y),Vector2(17,y),PAPER,4)
		_diamond(Vector2(0,4),9,Color("fff3dc"))
	else:
		draw_colored_polygon(PackedVector2Array([Vector2(-28,24),Vector2(-17,31),
			Vector2(28,-32),Vector2(10,-20)]),GOLD)
		draw_line(Vector2(-21,26),Vector2(26,-30),Color("986535"),2,true)
