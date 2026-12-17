extends VBoxContainer
## Fast picks for one section. Cards hold only textures and numeric edits.
## The single host actor remains the only 3D preview.
signal picked(fields: Dictionary)
const KIT := preload("res://src/ui/appearance_ui_kit.gd")
const STYLE := preload("res://src/ui/appearance_style.gd")
const DESIGNS := preload("res://src/ui/appearance_designs.gd")
const HAIR := preload("res://src/ui/appearance_hairstyles.gd")
const BASES := preload("res://src/ui/creation_base_library.gd")
const PORTRAITS := preload("res://src/ui/creation_base_portraits.gd")
const COLOURS := preload("res://src/actors/appearance_colours.gd")
var _portraits := PORTRAITS.new()
var _registry := {}
var _buttons: Array[Button] = []
var _grid: GridContainer
var _page := ""
var _actor_type := -1
var _version := -1
var _summary: Label
var _current := {}


func _init() -> void:
	name = "AppearanceGallery"
	add_theme_constant_override("separation", 7)
	resized.connect(_layout)


func configure(page: String, actor_type: int, version: int, look: Dictionary) -> void:
	if _actor_type == actor_type and _page == page and _version == version:
		select(look)
		return
	_page = page
	_actor_type = actor_type
	_version = version
	_buttons.clear()
	_grid = null
	_summary = null
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	visible = actor_type in [0, 1]
	if not visible:
		return
	match page:
		"Body":
			if version >= 1:
				_heading("Build")
				var row := STYLE.row(self, 4)
				for label: String in DESIGNS.BUILDS:
					var values := DESIGNS.build(label)
					var description := "Height %d%%, breadth %d%%" % [
						roundi(90 + 0.2 * values.height), roundi(85 + 0.3 * values.build)]
					_add(row, label, description, values)
				_heading("Complexion")
		"Faces":
			_faces()
		"Styles":
			_hairstyles()
		"Eyes", "Color":
			_swatches()
		"Outfit":
			_heading("Color sets")
			_make_grid(3)
			for label: String in DESIGNS.DYES:
				var recipe := DESIGNS.dyes(label, _version)
				var button := _add(_grid, label, "Set shirt, pants, and boots", recipe)
				button.custom_minimum_size.y = 48
				button.add_theme_font_size_override("font_size", 14)
				button.text = ""
				var caption := STYLE.label(button, label, 14, STYLE.PAPER)
				caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				caption.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
				caption.offset_top = 5
				var strip := STYLE.row(button, 2)
				strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
				strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
				strip.offset_top = -19
				strip.offset_bottom = -7
				strip.offset_left = 9
				strip.offset_right = -9
				add_chips(strip, recipe)
			_heading("Individual dyes")
		"Details":
			_heading("Makeup and freckles")
			_make_grid(3)
			for label: String in DESIGNS.FINISHES:
				var recipe := DESIGNS.finish(label)
				var button := _add(_grid, label, "Set freckles, eyeliner, wing and lip color", recipe)
				if recipe.lip_tint > 0:
					button.icon = KIT.swatch_icon(RLHeadPortraitMap.lip_tint_color(recipe.lip_tint))
			_heading("Fine detail")
		"Shape", "Nose & lips":
			_heading("Contours" if page == "Shape" else "Profile and mouth")
		"Grooming":
			_heading("Cut and finish")
		_:
			hide()
	_layout()
	select(look)


func _heading(title: String) -> void:
	var row := STYLE.row(self)
	STYLE.label(row, title, 17, STYLE.GOLD, true)
	_summary = STYLE.label(row, "", 13)
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_summary.clip_text = true


func _note(text: String) -> void:
	var note := STYLE.label(self, text, 13)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _make_grid(columns: int) -> void:
	_grid = GridContainer.new()
	_grid.columns = columns
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	add_child(_grid)


func _add(parent: Control, label: String, hint: String, fields: Dictionary) -> Button:
	var button := STYLE.button(parent, label, hint)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.toggle_mode = true
	button.clip_text = true
	button.set_meta("fields", fields)
	button.accessibility_name = label
	button.pressed.connect(_choose.bind(button))
	_buttons.append(button)
	return button


func _choose(button: Button) -> void:
	var fields := button.get_meta("fields") as Dictionary
	if button.has_meta("hair"):
		var hair := HAIR.apply(_current, fields)
		fields = {"hair": hair.hair, "hair_module": hair.hair_module}
	elif button.has_meta("colour"):
		var id := int(button.get_meta("colour"))
		if _page == "Color":
			fields = {"hair": AppearanceVariants.pack_hair(AppearanceVariants.hair_style(_current.hair), id),
				"hair_hue": 0, "hair_sat": 0, "hair_light": 0}
		else:
			fields = {"eyes": id, "eye_hue": 0, "eye_sat": 0, "eye_light": 0}
	button.set_pressed_no_signal(true)
	picked.emit(fields)


func _portrait(label: String, description: String, texture: Texture2D, fields: Dictionary) -> Button:
	var button := _add(_grid, "", description, fields)
	button.accessibility_name = label
	button.name = label.to_pascal_case()
	button.clip_contents = true
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 0)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(inner)
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 3)
	var image := TextureRect.new()
	image.name = "Portrait"
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	image.texture = texture
	inner.add_child(image)
	var nameplate := STYLE.label(inner, label, 13, STYLE.PAPER)
	nameplate.clip_text = true
	nameplate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nameplate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nameplate.custom_minimum_size.y = 24
	var marker := PanelContainer.new()
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(marker)
	marker.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	marker.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	marker.position = Vector2(-25, 3)
	marker.add_theme_stylebox_override("panel", STYLE.box(STYLE.GOLD, STYLE.BRASS, 0, 2, 2))
	var check := TextureRect.new()
	check.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	check.custom_minimum_size = Vector2(16, 16)
	check.texture = STYLE.icon("Check")
	check.modulate = STYLE.FIELD
	check.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.add_child(check)
	button.set_meta("marker", marker)
	return button


func _faces() -> void:
	_heading("Face shapes")
	_note("Choose the features only. Your coloring, hair and build stay as they are.")
	_make_grid(5)
	if _registry.is_empty():
		_registry = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	_portraits.configure()
	var used := {}
	for row: Dictionary in BASES.rows(_registry, _version):
		if row.look.actor_type != _actor_type:
			continue
		var fields := DESIGNS.face(row.look.appearance, _version)
		var key := JSON.stringify(fields)
		if used.has(key):
			continue
		used[key] = true
		_portrait(row.label, "Use %s's facial features" % row.label,
			_portraits.texture(row.portrait_id, row.look), fields)


func _hairstyles() -> void:
	_heading("Hairstyles")
	_make_grid(5)
	for card: Dictionary in HAIR.choices(_actor_type, _version):
		var hint := str(card.name)
		if card.high:
			hint += " · High graphics. Lower levels use the closest fitted cut."
		var button := _portrait(card.label, hint, HAIR.texture(_actor_type, card.id), card)
		button.set_meta("hair", card.id)
		button.accessibility_description = hint


func _swatches() -> void:
	var hair := _page == "Color"
	_heading("Hair color" if hair else "Iris color")
	_make_grid(10 if hair else 12)
	var sex := "female" if _actor_type == 0 else "male"
	for entry: Dictionary in AppearanceChoices.options("hair_color" if hair else "eyes"):
		var button := _add(_grid, "", entry.label, {})
		button.set_meta("colour", entry.id)
		button.accessibility_name = entry.label
		var colour: Color = COLOURS.palette_apparent(entry.id, sex) if hair else entry.color
		STYLE.tint_button(button, colour)


static func add_chips(parent: HBoxContainer, recipe: Dictionary) -> void:
	for part: String in DESIGNS.GARMENTS:
		var chip := ColorRect.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.color = DESIGNS.swatch(recipe, part)
		parent.add_child(chip)


func _layout() -> void:
	if _page == "Body":
		for button: Button in _buttons:
			button.add_theme_font_size_override("font_size", 12 if size.x < 402 else 14)
	if _grid == null:
		return
	if _page in ["Faces", "Styles"]:
		var columns := 4 if size.x < 420 else (6 if size.x >= 575 else 5)
		_grid.columns = columns
		var side := clampf(floorf((size.x + 6) / columns) - 6, 76, 121)
		for button: Button in _buttons:
			button.custom_minimum_size.y = side + 22
			var marker := button.get_meta("marker") as Control
			marker.offset_left = -23
			marker.offset_right = -3
	elif _page == "Eyes":
		_grid.columns = 6 if size.x < 400 else 12


func select(look: Dictionary) -> void:
	_current = look
	if not visible or _buttons.is_empty():
		return
	var found := ""
	var module := HAIR.selected(look, _actor_type) if _page == "Styles" else -1
	for button: Button in _buttons:
		var active := false
		if button.has_meta("hair"):
			active = module == int(button.get_meta("hair"))
		elif button.has_meta("colour"):
			var id := int(button.get_meta("colour"))
			active = (AppearanceVariants.hair_color_index(look.hair) == id and int(look.get("hair_hue", 0)) == 0) \
				if _page == "Color" else (look.eyes == id and int(look.get("eye_hue", 0)) == 0)
		else:
			active = DESIGNS.matches(look, button.get_meta("fields"))
		button.set_pressed_no_signal(active)
		if button.has_meta("marker"):
			(button.get_meta("marker") as Control).visible = active
		if active:
			found = button.accessibility_name
	if _page in ["Faces", "Styles"]:
		_summary.text = "%s  ·  %d options" % [found if not found.is_empty() else "Custom", _buttons.size()]
	elif _page in ["Color", "Eyes"]:
		_summary.text = found if not found.is_empty() else "Custom"
