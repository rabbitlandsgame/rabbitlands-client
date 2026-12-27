extends MenuButton
## The same actions can be reached by label when they aren't pinned to the bar.
## Rebuild on open so a disabled command never becomes a second entry point.
const LABELS := {
	"WalkButton":"Walk", "SitButton":"Sit", "MountsButton":"Mounts",
	"LookButton":"Look", "TradeButton":"Trade", "AttackButton":"Attack",
	"InventoryButton":"Pack", "SpellsButton":"Spells", "ManufacturingButton":"Mix",
	"EmotesButton":"Emotes", "QuestButton":"Quests", "MapButton":"Map",
	"LeaderboardsButton":"Rankings", "JukeboxButton":"Music", "InfoButton":"Info",
	"ExchangeButton":"Exchange", "StoragePreviewButton":"Storage",
	"BuddyButton":"Friends", "StatsButton":"Skills", "KnowledgeButton":"Knowledge",
	"ConsoleButton":"Console", "HelpButton":"Help", "EncyclopediaButton":"Encyclopedia",
	"RangingButton":"Ranging", "MinimapButton":"Minimap", "OptionsButton":"Settings",
	"ChatButton":"Chat", "DisconnectButton":"Disconnect",
}
var _commands: Array[Button] = []
var _captions := {}
var _labeled := false

func configure(buttons: Array[Button]) -> void:
	name = "MoreActions"
	text = "More"
	tooltip_text = "More actions and windows"
	flat = false
	focus_mode = Control.FOCUS_NONE
	_commands = buttons
	for button in _commands:
		_captions[button] = button.text
	add_theme_color_override("font_color", Color("f8d48a"))
	add_theme_font_size_override("font_size", 13)
	var menu := get_popup()
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("201a12fa")
	panel.border_color = Color("b19357")
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(5)
	panel.set_content_margin_all(7)
	panel.shadow_size = 5
	menu.add_theme_stylebox_override("panel", panel)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color("614a2a")
	hover.set_corner_radius_all(3)
	menu.add_theme_stylebox_override("hover", hover)
	menu.add_theme_color_override("font_color", Color("f2dfbe"))
	menu.add_theme_color_override("font_hover_color", Color("fff1bc"))
	menu.add_theme_constant_override("h_separation", 9)
	menu.add_theme_constant_override("v_separation", 6)
	menu.add_theme_font_size_override("font_size", 15)
	menu.about_to_popup.connect(_populate)
	menu.id_pressed.connect(_invoke)

func _populate() -> void:
	var menu := get_popup()
	menu.clear()
	for index in _commands.size():
		var command := _commands[index]
		if command.visible:
			continue
		var title: String = LABELS.get(str(command.name), command.name.trim_suffix("Button"))
		if command.name == &"SitButton" and command.button_pressed:
			title = "Stand"
		var item := menu.item_count
		if command.icon != null:
			menu.add_icon_item(command.icon, title, index)
			menu.set_item_icon_max_width(item, 22)
		else:
			menu.add_item(title, index)
		menu.set_item_disabled(item, command.disabled)
		menu.set_item_tooltip(item, command.tooltip_text)

func _invoke(index: int) -> void:
	if index < 0 or index >= _commands.size() or not visible:
		return
	var command := _commands[index]
	if not command.visible and not command.disabled:
		command.pressed.emit()

func reflow(cell: Vector2) -> void:
	var show_labels := visible and cell.x >= 76 and cell.y >= 28
	if visible:
		text = "More" if cell.x >= 56 else "…"
		custom_minimum_size = cell.floor()
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
	if show_labels == _labeled:
		return
	_labeled = show_labels
	for command in _commands:
		if command.icon == null:
			continue
		if show_labels:
			command.text = LABELS.get(str(command.name), _captions[command])
			command.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			command.add_theme_font_size_override("font_size", 12)
			command.add_theme_constant_override("h_separation", 4)
		else:
			command.text = _captions[command]
			command.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			command.remove_theme_font_size_override("font_size")
			command.remove_theme_constant_override("h_separation")
