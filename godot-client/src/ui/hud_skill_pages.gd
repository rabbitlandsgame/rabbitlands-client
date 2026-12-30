extends Button
## Keep the actual XP controls, their tooltips and both click handlers.
## When all selected stats fit, the page selector disappears.
const TextColors := preload("res://src/ui/text_colors.gd")
var _skills: Array[ProgressBar] = []
var _attributes := {}
var _height := 0.0
var _rows: Array[ProgressBar] = []
var _list: VBoxContainer
var _minimum: Vector2
var _row_height := 0.0
var _page := 0
var _capacity := 0
const NAMES := {"att":"Attack", "def":"Defend", "har":"Gather", "alc":"Alchemy",
	"mag":"Magic", "pot":"Potion", "sum":"Summ.", "man":"Make", "cra":"Craft",
	"eng":"Engin.", "tai":"Tailor", "ran":"Range", "oa":"Overall"}

func configure(list: VBoxContainer) -> void:
	_list = list
	_minimum = list.custom_minimum_size
	for row in list.get_children():
		if row is ProgressBar:
			_skills.append(row)
			row.set_meta("short", row.get_node("Name").text)
	if _skills.is_empty(): return
	_row_height = _skills.front().custom_minimum_size.y
	name = "SkillPages"
	focus_mode = Control.FOCUS_NONE
	add_theme_font_size_override("font_size", 12)
	tooltip_text = "Next stats\nClick a skill to watch XP. Right-click to train."
	pressed.connect(_advance)
	list.add_child(self)
	hide()
	_rows.assign(_skills)

func sync(main: Control, choices: Dictionary, attributes: Array) -> bool:
	var selected: Array[ProgressBar] = []
	for row: ProgressBar in _skills:
		if choices.get(row.get_meta("stat_key"), true):
			selected.append(row)
	for attribute: Dictionary in attributes:
		var key := "attribute:" + str(attribute.key)
		if not choices.get(key, false):
			continue
		var label := str(attribute.label)
		var row := _attributes.get(key) as ProgressBar
		if row == null:
			row = main._make_stat_row("")
			row.name = "AttributeRow" + str(attribute.key).validate_node_name()
			row.mouse_default_cursor_shape = Control.CURSOR_ARROW
			_list.add_child(row)
			_list.move_child(row, get_index())
			_attributes[key] = row
		# Use initials for the two magic stats so their short names stay distinct.
		var short_name := label.left(3).to_lower()
		if label.contains(" "):
			short_name = (label.left(1) + label.get_slice(" ", 1).left(2)).to_lower()
		row.set_meta("short", short_name)
		row.set_meta("long", label if not label.contains(" ") else label.left(1) + ". " + label.get_slice(" ", 1).left(3))
		var current := int(attribute.value)
		var base := int(attribute.get("base", current))
		var amount := row.get_node("Value") as Label
		amount.text = str(current)
		TextColors.bind(amount, TextColors.stat_role(current, base, "hud_skill"))
		row.tooltip_text = "%s  %d / %d" % [label, current, base]
		if current != base:
			row.tooltip_text += "  (%+d temporary)" % (current - base)
		selected.append(row)
	if selected == _rows:
		return false
	for old: ProgressBar in _rows:
		old.hide()
	_rows = selected
	_capacity = -1
	fit(_height)
	return true

func _advance() -> void:
	if _capacity <= 0: return
	_page = (_page + 1) % ceili(float(_rows.size()) / _capacity)
	_refresh()

func fit(height: float) -> void:
	_height = height
	var capacity := 0
	if height > 0:
		# Keep input targets 20 px high and reserve room for the selector.
		capacity = _rows.size() if height >= _rows.size() * 20 else maxi(1, floori((height - 28) / 20))
	if _capacity == capacity: return
	_capacity = capacity
	_page = 0
	_list.custom_minimum_size = Vector2(_minimum.x, 0) if capacity or _rows.size() != _skills.size() else _minimum
	for i in _rows.size():
		var row := _rows[i]
		row.custom_minimum_size.y = 20.0 if capacity else _row_height
		var caption := row.get_node("Name") as Label
		var short_name := str(row.get_meta("short"))
		caption.text = str(row.get_meta("long", NAMES.get(short_name, short_name))) if capacity else short_name
		caption.offset_right = -26
		caption.clip_text = true
		for label: Label in [caption, row.get_node("Value")]:
			label.add_theme_font_size_override("font_size", 12 if capacity else 10)
	_refresh()

func _refresh() -> void:
	visible = _capacity > 0 and _capacity < _rows.size()
	if visible:
		text = "Stats %d/%d" % [_page + 1, ceili(float(_rows.size()) / _capacity)]
	for i in _rows.size():
		_rows[i].visible = not visible or (i >= _page * _capacity and i < (_page + 1) * _capacity)
