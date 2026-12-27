extends Button
## Keep the actual XP controls, their tooltips and both click handlers.
## When all skills fit, the page selector disappears.
var _rows: Array[ProgressBar] = []
var _letters: Array[String] = []
var _list: VBoxContainer
var _minimum: Vector2
var _row_height := 0.0
var _page := 0
var _capacity := 0
const NAMES := {"att":"Attack", "def":"Defend", "har":"Gather", "alc":"Alchemy",
	"mag":"Magic", "pot":"Potion", "sum":"Summon", "man":"Make", "cra":"Craft",
	"eng":"Engin.", "tai":"Tailor", "ran":"Range", "oa":"Overall"}

func configure(list: VBoxContainer) -> void:
	_list = list
	_minimum = list.custom_minimum_size
	for row in list.get_children():
		if row is ProgressBar:
			_rows.append(row)
			_letters.append(row.get_node("Name").text)
	if _rows.is_empty(): return
	_row_height = _rows.front().custom_minimum_size.y
	name = "SkillPages"
	focus_mode = Control.FOCUS_NONE
	add_theme_font_size_override("font_size", 12)
	tooltip_text = "Next skills\nClick a skill to watch XP. Right-click to train."
	pressed.connect(_advance)
	list.add_child(self)
	hide()

func _advance() -> void:
	if _capacity <= 0: return
	_page = (_page + 1) % ceili(float(_rows.size()) / _capacity)
	_refresh()

func fit(height: float) -> void:
	if _rows.is_empty(): return
	var capacity := 0
	if height > 0:
		# Keep input targets 20 px high and reserve room for the selector.
		capacity = _rows.size() if height >= _rows.size() * 20 else maxi(1, floori((height - 28) / 20))
	if _capacity == capacity: return
	_capacity = capacity
	_page = 0
	_list.custom_minimum_size = Vector2(_minimum.x, 0) if capacity else _minimum
	for i in _rows.size():
		var row := _rows[i]
		row.custom_minimum_size.y = 20.0 if capacity else _row_height
		var caption := row.get_node("Name") as Label
		caption.text = NAMES.get(_letters[i], _letters[i]) if capacity else _letters[i]
		if capacity:
			caption.offset_right = -20
			caption.clip_text = true
		else:
			caption.offset_right = 0
			caption.clip_text = false
		for label: Label in [caption, row.get_node("Value")]:
			label.add_theme_font_size_override("font_size", 12 if capacity else 10)
	_refresh()

func _refresh() -> void:
	visible = _capacity > 0 and _capacity < _rows.size()
	if visible:
		text = "Skills %d/%d" % [_page + 1, ceili(float(_rows.size()) / _capacity)]
	for i in _rows.size():
		_rows[i].visible = not visible or (i >= _page * _capacity and i < (_page + 1) * _capacity)
