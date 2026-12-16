extends HBoxContainer
## A find belongs to the ground the player just crossed. The little sky is
## the one at the time of the find, even if the clock has since turned.

signal read_requested
var story: String
var _night: bool
var _heading: Label
var _words: Label
var _read: Button
var _sky: Control


func setup(notice: Dictionary) -> void:
	name = "Line"
	story = notice.title
	_night = notice.sky == "night"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 10)
	_sky = Control.new()
	_sky.custom_minimum_size = Vector2(42, 42)
	_sky.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sky.draw.connect(_draw_sky)
	add_child(_sky)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 2)
	add_child(column)
	_heading = Label.new()
	_heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heading.clip_text = true
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_heading.add_theme_font_size_override("font_size", 14)
	_heading.add_theme_color_override("font_color", Color("ffda83"))
	column.add_child(_heading)
	_words = Label.new()
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.text = notice.text
	_words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_words.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
	_words.add_theme_font_size_override("font_size", 14)
	_words.add_theme_color_override("font_color", Color("fff6db"))
	_words.add_theme_constant_override("line_spacing", 0)
	column.add_child(_words)
	_read = Button.new()
	_read.name = "Read"
	_read.text = "Read"
	_read.tooltip_text = "Read the full field notes for " + story + " in Quests."
	_read.custom_minimum_size = Vector2(60, 36)
	_read.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_read.focus_mode = Control.FOCUS_NONE
	_read.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_read.add_theme_font_size_override("font_size", 14)
	_read.add_theme_color_override("font_color", Color("ffda83"))
	_read.pressed.connect(func() -> void: read_requested.emit())
	add_child(_read)


func fit(space: float, fighting: bool, small: bool) -> void:
	custom_minimum_size.x = maxf(80.0, space)
	_sky.visible = not fighting and space >= 310
	_heading.text = ("Field note saved" if fighting else "Field note") + "   ·   " + story
	_words.visible = not fighting
	_words.max_lines_visible = 2 if small else 5
	_read.visible = not fighting and space >= 215


func _draw_sky() -> void:
	var pos := Vector2(21, 21)
	var brass := Color("e8ba61")
	var sky := Color("294362") if _night else Color("f3b667")
	_sky.draw_circle(pos, 20, brass)
	_sky.draw_circle(pos, 18.5, sky)
	_sky.draw_circle(Vector2(23, 15), 7, Color("fff3ba"))
	if _night:
		_sky.draw_circle(Vector2(26, 12), 6.5, sky)
		for p in [Vector2(10, 14), Vector2(15, 9), Vector2(32, 18)]:
			_sky.draw_circle(p, 1, Color.WHITE)
	# Two overlapping hills curve with the lower edge of the medallion.
	for i in 2:
		var points := PackedVector2Array()
		for j in 21:
			points.append(pos + Vector2.from_angle(j * PI / 20) * 18.5)
		points.append(Vector2(12 + 18 * i, 18 + 3 * i))
		_sky.draw_colored_polygon(points, Color("60764d") if i == 0 else Color("264a40"))
	_sky.draw_polyline(PackedVector2Array([Vector2(23, 25), Vector2(18, 29),
		Vector2(22, 32), Vector2(16, 38)]), Color("ffdb87"), 2, true)
