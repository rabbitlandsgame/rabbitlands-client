extends HBoxContainer
## Keep both endpoints while the player adjusts the last face choice.
## Only the resulting appearance fields enter the history and save data.
const STYLE := preload("res://src/ui/appearance_style.gd")
const DESIGNS := preload("res://src/ui/appearance_designs.gd")
signal changed(fields: Dictionary)
signal area_changed

var part := OptionButton.new()
var amount := HSlider.new()
var _value: Label
var _previous := {}
var _chosen := {}
var _label := ""
var _version := -1


func _init() -> void:
	name = "FaceBlend"
	add_theme_constant_override("separation", 8)
	part.name = "Features"
	part.accessibility_name = "Facial features to copy"
	part.tooltip_text = "Choose which features to take from a face below"
	part.custom_minimum_size.y = 34
	for area: String in DESIGNS.FEATURES:
		part.add_item(area)
	add_child(part)
	part.item_selected.connect(_area)
	STYLE.label(self, "Blend", 14)
	amount.name = "Blend"
	amount.accessibility_name = "Amount of the selected face"
	amount.custom_minimum_size = Vector2(68, 32)
	amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	amount.step = 1
	amount.value_changed.connect(_adjust)
	add_child(amount)
	_value = STYLE.label(self, "", 14)
	_value.custom_minimum_size.x = 44
	_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	reset()
	hide()


func start(version: int) -> void:
	_version = version
	part.select(0)
	reset()
	show()


func _area(_index: int) -> void:
	reset()
	area_changed.emit()


func reset() -> void:
	_previous = {}
	_chosen = {}
	_label = ""
	_show_amount(100)
	amount.editable = false
	amount.tooltip_text = "Pick a face to blend it with your current features"
	amount.accessibility_description = amount.tooltip_text


func area() -> String:
	return part.get_item_text(part.selected)


func choose(label: String, look: Dictionary, fields: Dictionary) -> Dictionary:
	var target := DESIGNS.face(fields, _version, area())
	if label != _label or _chosen != target:
		_previous = DESIGNS.face(look, _version, area())
		_chosen = target
		_label = label
	_show_amount(100)
	amount.editable = _previous != _chosen
	amount.tooltip_text = ("Blend your previous features (0%%) with %s's (100%%)" % label) \
		if amount.editable else "These features already match " + label
	amount.accessibility_description = amount.tooltip_text
	return target


func _show_amount(percent: int) -> void:
	amount.set_value_no_signal(percent)
	_value.text = "%d%%" % percent


func _adjust(value: float) -> void:
	if not amount.editable or _chosen.is_empty():
		return
	var percent := roundi(value)
	_show_amount(percent)
	changed.emit(DESIGNS.blend_face(_previous, _chosen, percent))


func selection(look: Dictionary) -> String:
	if _chosen.is_empty():
		return ""
	var percent := roundi(amount.value)
	if not DESIGNS.matches(look, DESIGNS.blend_face(_previous, _chosen, percent)):
		# Undo and redo restore the exact fields. Recover a corresponding
		# percentage on the same segment when possible.
		if DESIGNS.matches(look, _previous):
			percent = 0
		elif DESIGNS.matches(look, _chosen):
			percent = 100
		else:
			percent = -1
			for i: int in range(1, 100):
				if DESIGNS.matches(look, DESIGNS.blend_face(_previous, _chosen, i)):
					percent = i
					break
		if percent < 0:
			reset()
			return ""
		_show_amount(percent)
	return _label if percent > 0 else ""
