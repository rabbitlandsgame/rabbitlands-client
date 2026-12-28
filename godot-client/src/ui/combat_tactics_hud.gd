extends Label
## The player's saved preset stays visible between fights and while inspecting
## companions. The movable target frame and compass can share the top edge.
const Style := preload("res://src/ui/combat_tactics_style.gd")
const Placement := preload("res://src/ui/quest_tracker_placement.gd")
var obstacles: Callable
var _next_layout := 0

func _ready() -> void:
	name = "TacticsHud"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 7
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_font_size_override("font_size", 14)
	add_theme_font_override("font", Style.heading_font())
	add_theme_color_override("font_color", Style.INK)
	var box := Style.box(Style.MOSS, Style.BRASS, 4)
	box.content_margin_left = 10
	box.content_margin_right = 10
	add_theme_stylebox_override("normal", box)
	AppState.state_changed.connect(_on_state)
	get_viewport().size_changed.connect(_layout)
	_sync()

func _on_state(path: StringName) -> void:
	if path in [&"combat_tactics", &"connection"]:
		_sync()

func _sync() -> void:
	var was_visible := visible
	visible = AppState.player_tactics_active
	set_process(visible)
	if not visible: return
	var caption := "Tactics live"
	if not AppState.player_tactics_profile.is_empty():
		caption += "  ·  " + AppState.player_tactics_profile
	if was_visible and text == caption: return
	text = caption
	reset_size()
	_layout()

func _process(_delta: float) -> void:
	if Time.get_ticks_msec() >= _next_layout:
		_layout()

func _layout() -> void:
	if not visible: return
	_next_layout = Time.get_ticks_msec() + 250
	var bounds := get_viewport_rect().grow(-6)
	var preferred := Rect2(Vector2(roundf(bounds.get_center().x - size.x * 0.5), bounds.position.y), size)
	var parts: Array[Rect2] = []
	if obstacles.is_valid(): parts = obstacles.call()
	global_position = Placement.place(preferred, bounds, parts, 4).position
