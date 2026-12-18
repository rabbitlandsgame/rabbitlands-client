extends MenuButton
## A visibility mask for the local preview. The equipment packet, class
## loadout, creator bytes and saved appearances remain independent of it.

signal selection_changed

const STYLE := preload("res://src/ui/appearance_style.gd")
const HEAD := 1
const CHEST := 2
const LEGS := 4
const FEET := 8
const BACK := 16
const HANDS := 32
const ALL := HEAD | CHEST | LEGS | FEET | BACK | HANDS
const GROUPS := {0: HANDS, 1: HANDS, 2: BACK, 3: HEAD, 4: LEGS, 5: CHEST, 6: FEET, 7: CHEST, 8: HANDS}
const LABELS := {HEAD: "Headgear", CHEST: "Upper armor", LEGS: "Leg armor", FEET: "Boots",
	BACK: "Cape", HANDS: "Weapons"}
const ONLY_BACK := 100
const WITH_ARMOR := 101

var _gear: CheckBox
var _available := 0
var _selected := ALL
var _back_label := "Cape"
var _last_menu := Vector3i(-1, -1, -1)


func setup(parent: Control, gear: CheckBox) -> void:
	_gear = gear
	name = "GearLayers"
	flat = false
	custom_minimum_size = Vector2(34, 32)
	accessibility_name = "Choose visible equipment"
	add_theme_constant_override("icon_max_width", 19)
	icon = STYLE.icon("Layers")
	icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(self)
	var menu := get_popup()
	menu.hide_on_checkable_item_selection = false
	menu.add_item("Show all gear", ALL)
	menu.add_item("Cape only", ONLY_BACK)
	menu.add_item("Cape & upper armor", WITH_ARMOR)
	menu.add_separator()
	for group: int in LABELS:
		menu.add_check_item(LABELS[group], group)
	menu.id_pressed.connect(_choose)
	menu.set_item_tooltip(menu.get_item_index(HANDS), "Includes your shield and quiver")
	menu.visibility_changed.connect(_place_menu)
	about_to_popup.connect(_sync)
	_sync()


func _place_menu() -> void:
	# Open toward the edge of the preview so changing the checkboxes
	# leaves the face and the clasps in view.
	var menu := get_popup()
	if menu.visible:
		menu.position.x = maxi(4, menu.position.x + roundi(size.x) - menu.size.x)


func reset() -> void:
	_selected = ALL
	_sync()


func _sync() -> void:
	var on := _selected if _gear.button_pressed else 0
	# Appearance sliders refresh the preview continuously. Rebuild the menu
	# only when the equipment choices or check marks actually change.
	var state := Vector3i(_available, on, int(_back_label == "Pack"))
	if state == _last_menu:
		return
	_last_menu = state
	disabled = _available == 0
	var menu := get_popup()
	var partial := (on & _available) != 0 and (on & _available) != _available
	tooltip_text = "Choose visible equipment" if not disabled else "No equipment to preview"
	if partial:
		tooltip_text += " (some hidden)"
	add_theme_color_override("icon_normal_color", STYLE.GOLD if partial else STYLE.MUTED)
	menu.set_item_disabled(menu.get_item_index(ONLY_BACK), not (_available & BACK))
	menu.set_item_text(menu.get_item_index(ONLY_BACK), _back_label + " only")
	menu.set_item_disabled(menu.get_item_index(WITH_ARMOR), (_available & (BACK | CHEST)) != (BACK | CHEST))
	menu.set_item_text(menu.get_item_index(WITH_ARMOR), _back_label + " & upper armor")
	menu.set_item_text(menu.get_item_index(BACK), _back_label)
	for group: int in LABELS:
		var index := menu.get_item_index(group)
		menu.set_item_disabled(index, not (_available & group))
		menu.set_item_checked(index, (on & _available & group) != 0)


func _choose(group: int) -> void:
	if group == ONLY_BACK:
		_selected = BACK
	elif group == WITH_ARMOR:
		_selected = BACK | CHEST
	elif group == ALL:
		_selected = ALL
	else:
		_selected = ((_selected & _available) if _gear.button_pressed else 0) ^ group
	var enabled := (_selected & _available) != 0
	if not enabled or (_selected & _available) == _available:
		_selected = ALL
	if enabled != _gear.button_pressed:
		_gear.button_pressed = enabled
	else:
		selection_changed.emit()
	_sync()


func visuals(loadout: Dictionary, enabled: bool, equipment: Dictionary) -> Dictionary:
	_available = 0
	_back_label = "Cape"
	for key: Variant in loadout:
		var slot := int(key)
		_available |= int(GROUPS.get(slot, 0))
		if slot == 2:
			var models: Dictionary = equipment.get("models", {})
			var item: Dictionary = models.get("2:%d" % int(loadout[key]), {})
			_back_label = "Pack" if item.get("kind") == "pack" else "Cape"
	if (_available & _selected) == 0:
		_selected = ALL
	_sync()
	if not enabled:
		return {}
	if _selected == ALL:
		return loadout
	var visible_parts := {}
	for key: Variant in loadout:
		if _selected & int(GROUPS.get(int(key), 0)):
			visible_parts[key] = loadout[key]
	return visible_parts
