extends RefCounted
## Crosses and names on the Tab map. Retain exactly the rectangles we draw
## so a click on a displaced name refers to its own tile, even after zooming.

const FONT_SIZE := 14
const INK := Color(0.025, 0.035, 0.025, 0.98)
const RADIUS := 7.0
var _targets: Array[Dictionary] = []

func clear() -> void:
	_targets.clear()

func place(canvas: Control, mark: Dictionary, point: Vector2, colour: Color,
		occupied: Array[Rect2]) -> void:
	# Leave the very centre open so the player's dot is still visible.
	for width: float in [4.0, 2.0]:
		for direction: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			canvas.draw_line(point + direction * 2.0, point + direction * 6.0,
				INK if width > 2.0 else colour, width, true)
	_targets.append({"mark": mark, "point": point, "colour": colour, "area": Rect2()})
	occupied.append(Rect2(point - Vector2.ONE * RADIUS, Vector2.ONE * RADIUS * 2.0))

func at(point: Vector2) -> Dictionary:
	var best := {}
	var nearest := 9.0
	for item: Dictionary in _targets:
		if item.area.has_point(point):
			return item.mark
		var distance := point.distance_to(item.point)
		if distance < nearest:
			best = item.mark
			nearest = distance
	return best

func draw_names(canvas: Control, bounds: Rect2, occupied: Array[Rect2]) -> void:
	if _targets.is_empty() or bounds.size.x < 32.0:
		return
	var font := canvas.get_theme_default_font()
	# Newest first. In a crowd keep the cross, tooltip and sidebar entry
	# for any name that cannot fit without obscuring another label.
	for index: int in range(_targets.size() - 1, -1, -1):
		var item := _targets[index]
		var label := str(item.mark.get("label", "Mark"))
		var width := minf(210.0, bounds.size.x - 12.0)
		var extent := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
		if extent.x > width:
			var length := mini(label.length(), 48)
			while length > 0:
				length -= 1
				extent = font.get_string_size(label.left(length) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
				if extent.x <= width:
					break
			label = label.left(length) + "…"
		var area := _place_name(item.point, extent + Vector2(6, 2), bounds, occupied)
		if not area.has_area():
			continue
		item.area = area
		occupied.append(area)
		var point: Vector2 = item.point
		var nearest := point.clamp(area.position, area.end)
		if point.distance_to(nearest) > 19.0:
			var start := point + point.direction_to(nearest) * (RADIUS + 2)
			canvas.draw_line(start, nearest, INK, 3, true)
			canvas.draw_line(start, nearest, item.colour, 1, true)
		var origin := area.position + Vector2(3, 1 + font.get_ascent(FONT_SIZE))
		canvas.draw_string_outline(font, origin, label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, INK)
		canvas.draw_string(font, origin, label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, item.colour)

static func _place_name(point: Vector2, extent: Vector2, bounds: Rect2, occupied: Array[Rect2]) -> Rect2:
	var right := 10.0
	var left := -extent.x - right
	var centre := -extent.x * .5
	var top := -extent.y - 6.0
	var middle := -extent.y * .5
	for offset: Vector2 in [Vector2(right, 1), Vector2(left, 1),
			Vector2(right, -extent.y), Vector2(left, -extent.y),
			Vector2(centre, 11), Vector2(centre, top - 5),
			Vector2(right, middle), Vector2(left, middle),
			Vector2(right, 25), Vector2(left, 25), Vector2(right, top - 18), Vector2(left, top - 18),
			Vector2(centre, 35), Vector2(centre, top - 29)]:
		var area := Rect2((point + offset).round(), extent)
		if not bounds.encloses(area):
			continue
		var clear := true
		for obstacle: Rect2 in occupied:
			if area.intersects(obstacle):
				clear = false
				break
		if clear:
			return area
	return Rect2()
