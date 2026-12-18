extends RefCounted
## Shared hierarchy, type and focus rings for creation and the dressing room.
const ART := preload("res://src/ui/leaderboard_art.gd")
const COLORS := preload("res://src/ui/text_colors.gd")
const PAPER := Color("f1e9d7")
const GOLD := Color("e7c485")
const BRASS := Color("997643")
const MUTED := Color("b5c0c5")
const LINE := Color("485158")
const FIELD := Color("10161d")
const STONE := Color("1d252d")
const CHOSEN := Color("2e5056")
const PANEL := Color("141b22f9")
const SYMBOLS := ["Body", "Face", "Hair", "Outfit", "Saved", "Undo", "Redo", "Shuffle", "Reset",
	"Left", "Right", "Center", "Light", "Motion", "Gear", "Gallery", "Close", "Check", "Rename",
	"Layers", "Pause", "Play", "Compare", "Camera", "NextFrame"]
const ATLAS := "res://assets/ui/appearance/controls.svg"


static func icon(symbol: String) -> Texture2D:
	var index := SYMBOLS.find(symbol)
	if index < 0 or not ResourceLoader.exists(ATLAS):
		return null
	var texture := AtlasTexture.new()
	texture.atlas = load(ATLAS)
	texture.region = Rect2(32 * index + 3, 3, 26, 26)
	texture.filter_clip = true
	return texture


static func box(background: Color, border: Color = LINE, width: int = 1, padding: int = 6,
		radius: int = 4) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(padding)
	return style


static func frame(padding: int, width := 1, border := BRASS) -> StyleBoxFlat:
	var style := box(PANEL, border, width, padding, 6)
	style.shadow_color = Color(0, 0, 0, 0.53)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0, 4)
	return style


static func controls() -> Theme:
	var theme := Theme.new()
	var text := COLORS.color("login_label") if COLORS.is_overridden("login_label") else PAPER
	var focus := box(Color.TRANSPARENT, Color("ffe5a1"), 2, 0)
	theme.default_font_size = 15
	theme.set_color("font_color", "Label", text)
	var normal := box(STONE, LINE, 1, 6)
	var hover := box(Color("2a3841"), GOLD)
	var pressed := box(CHOSEN, GOLD, 2)
	var disabled := box(Color("181e24"), Color("333c44"))
	for kind: String in ["Button", "OptionButton", "CheckBox", "CheckButton"]:
		theme.set_font_size("font_size", kind, 14)
		theme.set_color("font_color", kind, text)
		theme.set_color("font_hover_color", kind, Color.WHITE)
		theme.set_color("font_pressed_color", kind, GOLD)
		theme.set_color("font_hover_pressed_color", kind, Color.WHITE)
		theme.set_color("font_disabled_color", kind, Color("86929d"))
		theme.set_color("icon_normal_color", kind, MUTED)
		theme.set_color("icon_pressed_color", kind, GOLD)
		theme.set_color("icon_hover_color", kind, Color.WHITE)
		theme.set_color("icon_hover_pressed_color", kind, Color.WHITE)
		theme.set_color("icon_disabled_color", kind, Color("727e89"))
		theme.set_stylebox("focus", kind, focus)
		if kind in ["Button", "OptionButton"]:
			theme.set_stylebox("normal", kind, normal if kind == "Button" else box(FIELD))
			theme.set_stylebox("hover", kind, hover)
			theme.set_stylebox("pressed", kind, pressed)
			theme.set_stylebox("hover_pressed", kind, pressed)
			theme.set_stylebox("disabled", kind, disabled)
	theme.set_stylebox("normal", "LineEdit", box(FIELD, LINE, 1, 10))
	theme.set_stylebox("focus", "LineEdit", focus)
	theme.set_color("font_color", "LineEdit", text)
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_color("caret_color", "LineEdit", GOLD)
	theme.set_stylebox("panel", "PopupMenu", box(FIELD, BRASS, 1, 6))
	theme.set_stylebox("hover", "PopupMenu", hover)
	theme.set_color("font_color", "PopupMenu", text)
	theme.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	theme.set_font_size("font_size", "PopupMenu", 15)
	theme.set_stylebox("slider", "HSlider", box(Color("3a4853"), LINE, 0, 3, 3))
	theme.set_stylebox("grabber_area", "HSlider", box(Color("be955e"), GOLD, 0, 3, 3))
	theme.set_stylebox("grabber_area_highlight", "HSlider", box(GOLD, GOLD, 0, 3, 3))
	theme.set_stylebox("focus", "HSlider", focus)
	theme.set_stylebox("scroll", "VScrollBar", box(Color("0e141a"), LINE, 0, 4))
	theme.set_stylebox("grabber", "VScrollBar", box(Color("667680"), LINE, 0, 4))
	theme.set_stylebox("grabber_highlight", "VScrollBar", box(GOLD, LINE, 0, 4))
	theme.set_stylebox("grabber_pressed", "VScrollBar", box(BRASS, LINE, 0, 4))
	theme.set_constant("v_separation", "GridContainer", 7)
	theme.set_constant("h_separation", "GridContainer", 10)
	return theme


static func label(parent: Node, text: String, size: int = 14, colour: Color = MUTED,
		heading: bool = false) -> Label:
	var item := Label.new()
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.text = text
	item.add_theme_font_size_override("font_size", size)
	item.add_theme_color_override("font_color", colour)
	if heading:
		item.add_theme_font_override("font", ART.title_font())
	parent.add_child(item)
	return item


static func button(parent: Node, caption: String, description: String = "", symbol: String = "") -> Button:
	var item := Button.new()
	item.text = caption
	item.tooltip_text = description
	item.accessibility_name = caption if not caption.is_empty() else description
	item.accessibility_description = description
	item.custom_minimum_size = Vector2(34, 34)
	if not symbol.is_empty():
		item.icon = icon(symbol)
		item.add_theme_constant_override("icon_max_width", 19)
		if caption.is_empty():
			item.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(item)
	return item


static func primary(button: Button) -> void:
	button.add_theme_stylebox_override("normal", box(Color("922e22"), Color("c38349"), 1, 9))
	button.add_theme_stylebox_override("hover", box(Color("ae3d2a"), GOLD, 1, 9))
	button.add_theme_stylebox_override("pressed", box(Color("68211b"), GOLD, 2, 9))
	button.add_theme_font_size_override("font_size", 16)
	button.custom_minimum_size.y = 42


static func row(parent: Node, separation := 6) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", separation)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(line)
	return line



static func tint_button(button: Button, pigment: Color) -> void:
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(22, 32)
	button.toggle_mode = true
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var selected := state in ["pressed", "hover_pressed"]
		var edge := Color.WHITE if state == "hover" else (GOLD if selected else LINE)
		button.add_theme_stylebox_override(state, box(pigment, edge, 3 if selected else 1, 2))


static func rule(parent: Node) -> HSeparator:
	var line := HSeparator.new()
	line.add_theme_stylebox_override("separator", box(LINE, LINE, 0, 0, 0))
	line.custom_minimum_size.y = 1
	parent.add_child(line)
	return line
