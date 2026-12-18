extends VBoxContainer
## Explicit local storage. Trying a favorite goes through the same editable
## preview and history as a single slider. It never presses Create or Apply.
signal chosen(look: Dictionary)
signal scope_changed(section: String)
enum Edit { NONE, RENAME, REPLACE, FORGET }
const STYLE := preload("res://src/ui/appearance_style.gd")
const HAIR := preload("res://src/ui/appearance_hairstyles.gd")
const GALLERY := preload("res://src/ui/appearance_gallery.gd")
const BOOK := preload("res://src/ui/appearance_history.gd")
var _book: BOOK
var _read: Callable
var _body := -1
var _version := -1
var _rows: VBoxContainer
var _note: Label
var _heading: Label
var _scope: OptionButton
var _section := ""
var _pending := -1
var _edit := Edit.NONE
var _thumb_height := 34


func setup(book: BOOK, read: Callable) -> void:
	_book = book
	_read = read
	name = "SavedLooks"
	add_theme_constant_override("separation", 7)
	var header := STYLE.row(self)
	_heading = STYLE.label(header, "", 17, STYLE.GOLD, true)
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	STYLE.label(header, "Try", 13)
	_scope = OptionButton.new()
	_scope.name = "TrySection"
	_scope.accessibility_name = "Part of the saved look to try"
	_scope.tooltip_text = "Try one part or the full look. Save and Replace always keep the full look."
	header.add_child(_scope)
	_scope.add_item("Full look")
	_scope.set_item_metadata(0, "")
	for section: String in BOOK.DESIGNS.SECTIONS:
		_scope.add_item(section + " only")
		_scope.set_item_metadata(_scope.item_count - 1, section)
	_scope.item_selected.connect(_select_section)
	_note = STYLE.label(self, "", 14, STYLE.MUTED)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 6)
	add_child(_rows)


## Keep the preset row within reach on short screens. Let the portraits
## grow with the panel without rebuilding the editor or losing focus.
func fit_height(height: float) -> void:
	var compact := height < 420.0
	add_theme_constant_override("separation", 4 if compact else 7)
	_rows.add_theme_constant_override("separation", 4 if compact else 6)
	var reserved := 188.0 if compact else 204.0
	_thumb_height = clampi(floori((height - reserved) / BOOK.SLOTS), 27, 52)
	for row: Node in _rows.get_children():
		var image := row.get_node_or_null("Thumbnail/Style") as TextureRect
		if image != null:
			image.custom_minimum_size = Vector2(maxi(_thumb_height, 38), _thumb_height)


func open(actor_type: int, version: int) -> void:
	_body = actor_type
	_version = version
	_pending = -1
	_edit = Edit.NONE
	_section = ""
	_scope.select(0)
	scope_changed.emit("Saved")
	_heading.text = "Saved looks  ·  " + ("Female" if actor_type == 0 else "Male")
	_note.text = "Saved on this device. Select a name to edit it."
	_rebuild()


func _select_section(index: int) -> void:
	_section = _scope.get_item_metadata(index)
	scope_changed.emit("Saved" if _section.is_empty() else _section)
	_note.text = "Saved on this device. Select a name to edit it." if _section.is_empty() \
		else "Save and Replace always keep the full look."
	_rebuild()


func _try(value: Dictionary) -> void:
	var target := BOOK.preview(_read.call(), value, _version, _section)
	if not target.is_empty():
		chosen.emit(target)


func _rebuild() -> void:
	_scope.disabled = _pending >= 0
	for child: Node in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	for slot: int in BOOK.SLOTS:
		var row := STYLE.row(_rows, 4)
		row.name = "Look%d" % (slot + 1)
		var entry := _book.entry(_body, slot)
		var value := _book.transferable(entry.get("look", {}))
		var custom: String = entry.get("title", "")
		var number := STYLE.label(row, "%02d" % (slot + 1), 13, STYLE.GOLD)
		number.custom_minimum_size.x = 20
		if _pending == slot and _edit == Edit.RENAME:
			_title_editor(row, slot, custom)
			continue
		if _pending == slot:
			var clearing := _edit == Edit.FORGET
			var prompt := STYLE.label(row, "Forget this look?" if clearing else "Replace this look?", 14, STYLE.PAPER)
			prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			STYLE.button(row, "Cancel").pressed.connect(_ask.bind(-1, Edit.NONE))
			var accept := STYLE.button(row, "Forget" if clearing else "Replace")
			accept.name = "Confirm"
			accept.pressed.connect(_store.bind(slot, clearing))
			continue
		if value.is_empty():
			var empty := STYLE.label(row, "Empty slot")
			empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var save := STYLE.button(row, "Save current", "Save this appearance on this device", "Saved")
			save.name = "Save"
			save.pressed.connect(_store.bind(slot, false))
			continue
		var module := HAIR.selected(value.appearance, _body)
		var chip := VBoxContainer.new()
		chip.name = "Thumbnail"
		chip.add_theme_constant_override("separation", 1)
		row.add_child(chip)
		var image := TextureRect.new()
		image.name = "Style"
		image.texture = HAIR.texture(_body, module)
		image.material = HAIR.new(_body, value.appearance).tint()
		image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		image.custom_minimum_size = Vector2(maxi(_thumb_height, 38), _thumb_height)
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		chip.add_child(image)
		var strip := STYLE.row(chip, 1)
		strip.custom_minimum_size.y = 5
		GALLERY.add_chips(strip, value.appearance)
		var caption: String = HAIR.LABELS.get(module, "Bald") if custom.is_empty() else custom
		var title := STYLE.button(row, caption, "Rename look %d · %s" % [slot + 1, caption], "Rename")
		title.name = "Rename"
		title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		title.accessibility_name = title.tooltip_text
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		title.alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.add_theme_constant_override("icon_max_width", 16)
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.pressed.connect(_ask.bind(slot, Edit.RENAME))
		var part := "full look" if _section.is_empty() else _section.to_lower()
		var load_button := STYLE.button(row, "Try", "Preview the saved " + part)
		load_button.name = "Try"
		load_button.disabled = not BOOK.available(value, _version, _section)
		if load_button.disabled:
			load_button.tooltip_text = "This server cannot save all the details of this " + part + "."
		load_button.pressed.connect(_try.bind(value))
		STYLE.button(row, "Replace").pressed.connect(_ask.bind(slot, Edit.REPLACE))
		STYLE.button(row, "", "Forget look %d" % (slot + 1), "Close").pressed.connect(_ask.bind(slot, Edit.FORGET))
		for child: Node in row.get_children():
			if child is Button and child != title and not child.text.is_empty():
				var action := "Try " + part + " from" if child == load_button else str(child.text)
				child.accessibility_name = "%s look %d, %s" % [action, slot + 1, title.text]


func _title_editor(row: HBoxContainer, slot: int, title: String) -> void:
	var field := LineEdit.new()
	field.name = "Title"
	field.max_length = BOOK.TITLE_LIMIT
	field.text = title
	field.placeholder_text = "Name this look"
	field.accessibility_name = "Name of look %d on this device" % (slot + 1)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.select_all_on_focus = true
	row.add_child(field)
	var accept := STYLE.button(row, "Save", "Save this name on this device")
	accept.name = "Confirm"
	accept.pressed.connect(func() -> void: _rename(slot, field.text))
	field.text_submitted.connect(func(text: String) -> void: _rename(slot, text))
	STYLE.button(row, "Cancel").pressed.connect(_ask.bind(-1, Edit.NONE))


func _rename(slot: int, text: String) -> void:
	var error := _book.rename_slot(_body, slot, text)
	_note.text = "Saved the name on this device." if error == OK else "Could not rename this look."
	_ask(-1, Edit.NONE)


func _ask(slot: int, edit: Edit) -> void:
	var previous := _pending
	_pending = slot
	_edit = edit
	_rebuild()
	_focus(slot if slot >= 0 else previous)


func _focus(slot: int) -> void:
	if slot < 0 or slot >= _rows.get_child_count():
		return
	var row := _rows.get_child(slot)
	for child: Node in row.get_children():
		if child is LineEdit or (child is Button and not child.disabled):
			child.grab_focus.call_deferred()
			break


func _store(slot: int, clearing: bool) -> void:
	var error := _book.forget(_body, slot) if clearing else _book.save(slot, _read.call())
	_pending = -1
	_edit = Edit.NONE
	if error != OK:
		_note.text = "Could not update the saved look on this device."
	else:
		_note.text = ("Slot %d cleared." if clearing else "Saved look %d on this device.") % (slot + 1)
	_rebuild()
	_focus(slot)
