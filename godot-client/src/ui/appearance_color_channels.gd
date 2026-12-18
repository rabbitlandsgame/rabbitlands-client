extends HBoxContainer
## OKHSL on the same steps used to save a look. Keep the wheel, typed
## numbers, and a drag target for each channel visible together.

signal selected(value: Vector3i)

const TITLES := ["Hue", "Saturation", "Lightness"]
const STEPS := [1.5, 1.0, 1.0]
const SAMPLES := 24

var _wheel: ColorPicker
var _hint := Label.new()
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
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.hide()
	guide.add_child(_hint)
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
	_hint.position = Vector2(1, roundi(side * 0.69))
	_hint.size = Vector2(side, 24)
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
	# The actual OKHSL disc is solid black or white at the extremes.
	_hint.visible = value.z <= 6 or value.z >= 96
	if _hint.visible:
		var dark := value.z <= 6
		_hint.text = "Raise lightness" if dark else "Lower lightness"
		_hint.add_theme_color_override("font_color", Color.WHITE if dark else Color("162533"))
	_last = value
