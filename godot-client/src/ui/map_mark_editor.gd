extends Control
## A private note on the current Tab map. The backdrop catches the click
## that closes the card so it cannot double as a walk or a spell cast.
signal submitted(remove: bool)

var tile: Vector2i
var original: Dictionary = {}
var map_id := ""
var field := LineEdit.new()
var _panel := PanelContainer.new()
var _title := Label.new()
var _remove := Button.new()
var _save := Button.new()
var _message := Label.new()

func _ready() -> void:
	name = "MapMarkEditor"
	hide()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	z_index = 10
	add_child(_panel)
	_panel.mouse_filter = MOUSE_FILTER_STOP
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("191711fa")
	frame.border_color = Color("b59354")
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(5)
	frame.set_content_margin_all(12)
	_panel.add_theme_stylebox_override("panel", frame)
	var stack := VBoxContainer.new()
	stack.custom_minimum_size.x = 278
	stack.add_theme_constant_override("separation", 9)
	_panel.add_child(stack)
	_title.add_theme_color_override("font_color", Color("f5cf86"))
	_title.add_theme_font_size_override("font_size", 17)
	stack.add_child(_title)
	field.name = "MarkName"
	field.max_length = ConsoleCommands.MARK_NAME_LIMIT
	field.placeholder_text = "Name this spot"
	field.text_changed.connect(func(value: String) -> void:
		_save.disabled = value.strip_edges().is_empty()
		_message.hide())
	field.text_submitted.connect(func(_value: String) -> void:
		if not _save.disabled:
			submitted.emit(false))
	stack.add_child(field)
	_message.add_theme_color_override("font_color", Color("ffb59d"))
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(_message)
	var actions := HBoxContainer.new()
	stack.add_child(actions)
	_remove.text = "Remove"
	_remove.name = "Remove"
	_remove.add_theme_color_override("font_color", Color("ffb59d"))
	_remove.pressed.connect(func() -> void: submitted.emit(true))
	actions.add_child(_remove)
	actions.add_spacer(false)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(hide)
	actions.add_child(cancel)
	_save.name = "Save"
	_save.text = "Save mark"
	_save.add_theme_color_override("font_color", Color("bcf1a4"))
	_save.pressed.connect(func() -> void: submitted.emit(false))
	actions.add_child(_save)
	_panel.resized.connect(_keep_inside)
	resized.connect(_keep_inside)

func open_at(at: Vector2, here: String, target: Vector2i, mark: Dictionary) -> void:
	tile = target
	map_id = here
	original = mark
	_title.text = "%s   ·   %d, %d" % ["New mark" if mark.is_empty() else "Edit mark", tile.x, tile.y]
	_remove.visible = not mark.is_empty()
	field.text = str(mark.get("label", ""))
	_save.disabled = field.text.strip_edges().is_empty()
	_message.hide()
	show()
	_panel.reset_size()
	var offset := Vector2(16, 12)
	if at.x + offset.x + _panel.size.x > size.x:
		offset.x = -_panel.size.x - 16
	if at.y + offset.y + _panel.size.y > size.y:
		offset.y = -_panel.size.y - 12
	_panel.position = (at + offset).round()
	_keep_inside()
	field.grab_focus()
	field.select_all()

func show_error(message: String) -> void:
	_message.text = message
	_message.show()

func _keep_inside() -> void:
	_panel.position = _panel.position.clamp(Vector2.ZERO, (size - _panel.size).max(Vector2.ZERO))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		accept_event()
		hide()
