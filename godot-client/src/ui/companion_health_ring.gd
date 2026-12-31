extends Button
## One portrait per active actor. The single-summon version is part of the
## draggable title. Group portraits are direct order recipient selectors.
const Parts := preload("res://src/ui/crafting_window_parts.gd")
const HEALTHY := Color("6ac081")
const WOUNDED := Color("efb24b")
const LOW := Color("ff856d")

var actor_id := -1
var pet_name := ""
var hp := -1
var maximum := 0
var tint := HEALTHY
var low := false
var _portrait: Texture2D
var _title: Label
var _numbers: Label
var _solo: bool

func _init(solo := false) -> void:
	_solo = solo
	if solo:
		custom_minimum_size = Vector2(42, 42)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		focus_mode = Control.FOCUS_NONE
		flat = true
		return
	custom_minimum_size.y = 90
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle_mode = true
	add_theme_stylebox_override("normal", Parts.style(Color("564a34"), Color("1c251f")))
	add_theme_stylebox_override("hover", Parts.style(Parts.AMBER, Color("333626")))
	var selected := Parts.style(Color("9ee0c7"), Color("254840"))
	selected.set_border_width_all(2)
	for state in ["pressed", "hover_pressed"]:
		add_theme_stylebox_override(state, selected)
	# Focus should never paint over the recipient highlight.
	var focus := Parts.style(Parts.AMBER, Color.TRANSPARENT)
	focus.set_expand_margin_all(-3)
	add_theme_stylebox_override("focus", focus)
	var captions := VBoxContainer.new()
	captions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	captions.add_theme_constant_override("separation", 0)
	add_child(captions)
	captions.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	captions.offset_left = 4
	captions.offset_right = -4
	captions.offset_top = 54
	_title = Parts.label(captions, "", 12)
	_numbers = Parts.label(captions, "", 12)
	_title.modulate = Parts.AMBER
	for label: Label in [_title, _numbers]:
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func bind_pet(id: int, title: String, portrait: Texture2D, selected: bool) -> void:
	actor_id = id
	pet_name = title
	if _portrait != portrait:
		_portrait = portrait
		queue_redraw()
	if not _solo:
		_title.text = title
		set_pressed_no_signal(selected)

func show_health(current: int, total: int) -> void:
	if hp == current and maximum == total: return
	hp = current
	maximum = total
	var fraction := float(hp) / maximum
	low = fraction <= 0.25
	tint = LOW if low else (WOUNDED if fraction < 0.55 else HEALTHY)
	if not _solo:
		_numbers.text = "%d/%d" % [hp, maximum]
		_numbers.modulate = LOW if low else Parts.IVORY
	queue_redraw()

func _draw() -> void:
	if maximum <= 0: return
	var center := Vector2(roundf(size.x * 0.5), size.y * 0.5 if _solo else 29.0)
	var radius := 18.0 if _solo else 23.0
	var width := 4.0 if _solo else 5.0
	draw_circle(center, radius + width * 0.5, Color("0a100e"), true, -1.0, true)
	if _portrait != null:
		var half := Vector2.ONE * (radius - 3)
		draw_texture_rect(_portrait, Rect2(center - half, half * 2), false)
	if hp > 0:
		draw_arc(center, radius, -PI / 2, -PI / 2 + TAU * hp / maximum, 64, tint, width, true)
	if low:
		var badge := center - Vector2.ONE * (radius - 6)
		draw_circle(badge, 7, LOW, true, -1.0, true)
		draw_string(get_theme_font("font"), badge + Vector2(-6, 4), "!",
			HORIZONTAL_ALIGNMENT_CENTER, 12, 12, Color("23140f"))
