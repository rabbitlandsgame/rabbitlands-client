extends HBoxContainer
## OKHSL on the same steps used to save a look. Keep the wheel, typed
## numbers, and a drag target for each channel visible together.

signal selected(value: Vector3i)

const TITLES := ["Hue", "Saturation", "Lightness"]
const STEPS := [1.5, 1.0, 1.0]
const SAMPLES := 24

var _wheel: ColorPicker
var _ring := HueRing.new()
var _ranges: Array[HSlider] = []
var _tracks: Array[Gradient] = []
var _last := Vector3i.ZERO
var _syncing := false


func setup(wheel: ColorPicker, title: String) -> void:
	name = "ColorChannels"
	add_theme_constant_override("separation", 8)
	_wheel = wheel
	wheel.sliders_visible = false
	wheel.add_theme_constant_override("h_width", 22)
	wheel.add_theme_constant_override("margin", 1)
	var dial := MarginContainer.new()
	dial.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	dial.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(dial)
	dial.add_child(wheel)
	var guide := Control.new()
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dial.add_child(guide)
	_ring.channel = title
	_ring.hide()
	guide.add_child(_ring)
	_ring.chosen.connect(func(value: Vector3i) -> void:
		var restore_focus := _ring.has_focus()
		selected.emit(value)
		if restore_focus and is_visible_in_tree():
			_ranges[2].grab_focus())
	var controls := VBoxContainer.new()
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(controls)
	for index: int in 3:
		_add_channel(controls, index, title + " " + TITLES[index].to_lower())
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	var side := clampi(roundi(size.x * 0.50) - 55, 128, 216)
	_ring.position = Vector2.ONE
	_ring.size = Vector2(side, side)
	if _wheel.get_theme_constant("sv_width") == side:
		return
	_wheel.add_theme_constant_override("sv_width", side)
	_wheel.add_theme_constant_override("sv_height", side)


func _add_channel(controls: VBoxContainer, index: int, caption: String) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = TITLES[index].left(1)
	label.custom_minimum_size.x = 12
	label.tooltip_text = TITLES[index]
	row.add_child(label)
	var slider := HSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(52, 28)
	slider.step = STEPS[index]
	slider.max_value = 358.5 if index == 0 else 100.0
	slider.tooltip_text = caption
	slider.accessibility_name = caption
	var texture := GradientTexture2D.new()
	texture.width = 128
	texture.height = 9
	texture.gradient = Gradient.new()
	var style := StyleBoxTexture.new()
	style.texture = texture
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	slider.add_theme_stylebox_override("slider", style)
	slider.add_theme_stylebox_override("grabber_area", StyleBoxEmpty.new())
	slider.add_theme_stylebox_override("grabber_area_highlight", StyleBoxEmpty.new())
	row.add_child(slider)
	var number := SpinBox.new()
	number.custom_minimum_size.x = 88
	number.suffix = "°" if index == 0 else "%"
	number.tooltip_text = caption
	number.accessibility_name = caption + " value"
	number.get_line_edit().accessibility_name = number.accessibility_name
	number.get_line_edit().select_all_on_focus = true
	row.add_child(number)
	controls.add_child(row)
	slider.share(number)
	_ranges.append(slider)
	_tracks.append(texture.gradient)
	slider.value_changed.connect(_choose)


func _choose(_value: float) -> void:
	if _syncing:
		return
	var value := Vector3i.ZERO
	for i: int in 3:
		value[i] = roundi(_ranges[i].value / STEPS[i]) + 1
	selected.emit(value)


func show_value(value: Vector3i) -> void:
	if value == _last:
		return
	_syncing = true
	for i: int in 3:
		_ranges[i].value = float(value[i] - 1) * STEPS[i]
	_syncing = false
	# The hue and saturation tracks stay legible even at black or white.
	var hue := float(value.x - 1) / 240.0
	var saturation := float(value.y - 1) / 100.0
	for i: int in 3:
		if _last != Vector3i.ZERO and (i == 0 or (value.x == _last.x and (i == 1 or value.y == _last.y))):
			continue
		var colors := PackedColorArray()
		var stops := PackedFloat32Array()
		for j: int in SAMPLES + 1:
			var p := float(j) / SAMPLES
			colors.append(Color.from_ok_hsl(p if i == 0 else hue,
				1.0 if i == 0 else (p if i == 1 else saturation), p if i == 2 else 0.58))
			stops.append(p)
		_tracks[i].offsets = stops
		_tracks[i].colors = colors
	_ring.show_for(value)
	_last = value


## At black and white the native OKHSL wheel has no visible hues.
## Keep that exact selection until the player picks a hue or activates
## the center to change lightness alone. Leave the lightness bar exposed.
class HueRing extends BaseButton:
	signal chosen(value: Vector3i)

	const COUNT := 12
	const STEP := TAU / COUNT
	const LIGHTNESS := 58
	const SATURATION := 80
	var current := Vector3i.ZERO
	var channel := ""
	var _sector := -1

	func _init() -> void:
		name = "HueRing"
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Pick a hue at 58% lightness. Use the center to keep hue and saturation."
		pressed.connect(_choose)
		mouse_exited.connect(func() -> void: _highlight(-1))
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func show_for(value: Vector3i) -> void:
		current = value
		visible = value.z <= 6 or value.z >= 96
		if visible:
			accessibility_name = "%s %s to %d%%" % [_action(), channel.to_lower(), LIGHTNESS]
			queue_redraw()
		else:
			_sector = -1

	func _action() -> String:
		return "Lighten" if current.z <= 6 else "Darken"

	func _has_point(point: Vector2) -> bool:
		return point.distance_to(size * .5) <= size.x * .5

	func _highlight(index: int) -> void:
		if index != _sector:
			_sector = index
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouse:
			var offset: Vector2 = event.position - size * .5
			var hue := posmod(roundi(offset.angle() / STEP), COUNT)
			_highlight(hue if offset.length() >= size.x * .275 else -1)
		elif event.is_action("ui_accept"):
			_highlight(-1)

	func _choose() -> void:
		var value := current
		value.z = LIGHTNESS + 1
		if _sector >= 0:
			value.x = 1 + roundi(240.0 * _sector / COUNT)
			value.y = SATURATION + 1
		chosen.emit(value)

	func _draw() -> void:
		var center := size * .5
		var radius := center.x
		var ink := Color.WHITE if current.z <= 6 else Color("162533")
		draw_circle(center, radius, Color.from_ok_hsl(0.0, 0.0, (current.z - 1) * .01), true, -1, true)
		for i: int in COUNT:
			var hue := float(i) / COUNT
			var color := Color.from_ok_hsl(hue, SATURATION * .01, LIGHTNESS * .01)
			var start := STEP * (i - .5) + .018
			var end := STEP * (i + .5) - .018
			draw_arc(center, radius * .75, start, end, 16, color, radius * .40, true)
			if i == _sector:
				draw_arc(center, radius * .50, start, end, 16, ink, 2.0, true)
		var font := get_theme_default_font()
		var pixels := clampi(roundi(size.x * .105), 13, 16)
		var baseline := (font.get_ascent(pixels) - font.get_descent(pixels)) * .5
		draw_string(font, Vector2(0, center.y + baseline), _action(), HORIZONTAL_ALIGNMENT_CENTER,
			size.x, pixels, ink)
		if has_focus() or (_sector < 0 and is_hovered()):
			draw_circle(center, radius * .49, ink, false, 1.5, true)
