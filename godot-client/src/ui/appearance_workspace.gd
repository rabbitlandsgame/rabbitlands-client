extends Node
## One editor over the two hosts' existing controls. All value changes still
## cross the original palette, color and negotiated protocol boundaries.
signal checkout_changed(open: bool)
signal comparison_changed
const STYLE := preload("res://src/ui/appearance_style.gd")
const FORM := preload("res://src/ui/portrait_customization_form.gd")
const COLOURS := preload("res://src/ui/appearance_colour_panel.gd")
const GALLERY := preload("res://src/ui/appearance_gallery.gd")
const PREVIEW := preload("res://src/ui/appearance_preview.gd")
const DESIGNS := preload("res://src/ui/appearance_designs.gd")
const BOOK := preload("res://src/ui/appearance_history.gd")
const SLOTS := preload("res://src/ui/appearance_slots.gd")
const TABS := ["Body", "Face", "Hair", "Outfit", "Saved"]
var history := BOOK.new()
var section := "Body"
var page := "Body"
var _portrait: FORM
var _colours: COLOURS
var _preview: PREVIEW
var _scroll: ScrollContainer
var _fields: VBoxContainer
var _read: Callable
var _write: Callable
var _tabs := {}
var _pages := {}
var _nav: HBoxContainer
var _subnav: HBoxContainer
var _heading: Label
var _look_button: Button
var _tools: HBoxContainer
var _compare: Button
var _comparing := false
var _undo: Button
var _redo: Button
var _shuffle: Button
var _reset: Button
var _restore: Button
var _random: Button
var _gallery: GALLERY
var _slots: SLOTS
var _warning: Label
var _review_class: Label
var _review_icon: TextureRect
var _review_body: Label
var _confirmation: Label
var _name: LineEdit
var _password: LineEdit
var _confirm: LineEdit
var _identity: Control
var _account: Array[Control] = []
var _last_tab := "Body"
var _version := -1
var _body := -1
var _active := false
var _loading := false
var _dragging := false
var _picking_color := false
var _rng := RandomNumberGenerator.new()


func setup(panel: VBoxContainer, scroll: ScrollContainer, portrait: FORM, colours: COLOURS,
		preview: PREVIEW, read_look: Callable, write_look: Callable,
		look_button: Button = null, random_button: Button = null) -> void:
	name = "AppearanceWorkspace"
	_scroll = scroll
	_fields = scroll.get_child(0) as VBoxContainer
	_fields.add_theme_constant_override("separation", 6)
	_scroll.follow_focus = true
	_portrait = portrait
	_colours = colours
	_preview = preview
	_read = read_look
	_write = write_look
	_look_button = look_button
	_random = random_button
	_make_navigation(panel)
	_gallery = GALLERY.new()
	_fields.add_child(_gallery)
	var grid := colours.get("_grid") as Control
	_fields.move_child(_gallery, grid.get_index())
	_gallery.mount_controls(panel)
	_gallery.picked.connect(_patch)
	_gallery.trial_changed.connect(_preview.try_details)
	_slots = SLOTS.new()
	_fields.add_child(_slots)
	_slots.setup(history, _snapshot)
	_slots.fit_height(scroll.size.y)
	scroll.resized.connect(func() -> void: _slots.fit_height(_scroll.size.y))
	_fields.move_child(_slots, grid.get_index())
	_slots.chosen.connect(_change)
	_slots.scope_changed.connect(_preview.section_changed)
	_warning = STYLE.label(_fields, "", 13)
	_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fields.move_child(_warning, grid.get_index())
	_make_tools(panel)
	if _creation():
		_configure_account()
	var sliders := _fields.find_children("*", "HSlider", true, false)
	sliders.append(_gallery.blend.amount)
	sliders.append(_gallery.crest)
	for slider: Node in sliders:
		var control := slider as HSlider
		control.drag_started.connect(func() -> void: _dragging = true)
		control.drag_ended.connect(func(_moved: bool) -> void:
			_dragging = false
			if _active:
				_record(_snapshot()))
	for choice: Control in colours.choices.values():
		choice.connect("toggled_open", _wheel.bind(choice))
		choice.connect("changed", _color_edit)
	_fields.resized.connect(_fit)
	panel.get_window().focus_exited.connect(_finish_gesture)
	panel.get_window().focus_exited.connect(_end_compare)
	set_process_input(false)


func _creation() -> bool:
	return is_instance_valid(_look_button)


func _make_navigation(panel: VBoxContainer) -> void:
	panel.add_theme_constant_override("separation", 9)
	var header := STYLE.row(panel)
	header.name = "EditorHeading"
	panel.move_child(header, 0)
	_heading = STYLE.label(header, "Create character" if _creation() else "Appearance", 22, STYLE.PAPER, true)
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heading.clip_text = true
	if _creation():
		_look_button.reparent(header, false)
		_look_button.text = "All looks"
		_look_button.icon = STYLE.icon("Gallery")
		_look_button.add_theme_constant_override("icon_max_width", 16)
		_look_button.custom_minimum_size.y = 34
	_compare = STYLE.button(header, "", "Hold to compare with your starting look", "Compare")
	_compare.name = "CompareLook"
	_compare.button_down.connect(_begin_compare)
	_compare.button_up.connect(_end_compare)
	_compare.focus_exited.connect(_end_compare)
	_undo = STYLE.button(header, "", "Undo last change (Ctrl+Z)", "Undo")
	_redo = STYLE.button(header, "", "Redo change (Ctrl+Y)", "Redo")
	_undo.name = "Undo"
	_redo.name = "Redo"
	_undo.pressed.connect(step.bind(-1))
	_redo.pressed.connect(step.bind(1))
	_nav = STYLE.row(panel, 4)
	_nav.name = "Sections"
	panel.move_child(_nav, 1)
	for key: String in TABS:
		var tab := STYLE.button(_nav, key, "Edit " + key.to_lower() if key != "Saved" else "Saved looks and presets", key)
		tab.name = key
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.custom_minimum_size.y = 42
		tab.pressed.connect(choose.bind(key))
		_tabs[key] = tab
	_subnav = STYLE.row(panel, 4)
	_subnav.name = "Pages"
	panel.move_child(_subnav, 2)
	for key: String in ["Faces", "Shape", "Eyes", "Nose & lips", "Details", "Styles", "Color", "Grooming"]:
		var tab := STYLE.button(_subnav, key)
		tab.name = key.to_pascal_case()
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.add_theme_font_size_override("font_size", 13)
		tab.pressed.connect(show_page.bind(key))
		_pages[key] = tab


func _configure_account() -> void:
	_identity = _fields.get_node("IdentityRow")
	for item: String in ["Title", "IdentitySection", "AppearanceSection"]:
		(_fields.get_node(item) as Control).hide()
	_name = _fields.get_node("CreateName")
	_password = _fields.get_node("CreatePassword")
	_confirm = _fields.get_node("CreateConfirm")
	var summary := STYLE.row(_fields, 12)
	summary.name = "CharacterSummary"
	_fields.move_child(summary, 0)
	_account.append(summary)
	_review_icon = TextureRect.new()
	_review_icon.custom_minimum_size = Vector2(64, 64)
	_review_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_review_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	summary.add_child(_review_icon)
	var identity := VBoxContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	summary.add_child(identity)
	_review_class = STYLE.label(identity, "", 20, STYLE.GOLD, true)
	_review_body = STYLE.label(identity, "", 15)
	var separator := STYLE.rule(_fields)
	_fields.move_child(separator, 1)
	_account.append(separator)
	(_fields.get_node("AccountSection") as Label).hide()
	_account_input(_name, "Character name", "3–20 characters", "Also used to sign in")
	_account_input(_password, "Password", "At least 4 characters", "Choose a password")
	_confirmation = _account_input(_confirm, "Confirm password", "", "Enter the password again")
	_password.text_changed.connect(_match_status)
	_confirm.text_changed.connect(_match_status)
	_name.text_submitted.connect(func(_text: String) -> void: _password.grab_focus())
	_password.text_submitted.connect(func(_text: String) -> void: _confirm.grab_focus())
	for key: String in ["RaceColumn/CreateRace", "SexColumn/CreateGender"]:
		(_identity.get_node(key) as Control).custom_minimum_size.x = 100


func _account_input(field: LineEdit, caption: String, hint: String, placeholder: String) -> Label:
	var row := STYLE.row(_fields)
	_fields.move_child(row, field.get_index())
	_account.append(row)
	_account.append(field)
	STYLE.label(row, caption, 15, STYLE.PAPER).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.custom_minimum_size.y = 44
	field.accessibility_name = caption
	field.accessibility_description = hint
	field.placeholder_text = placeholder
	return STYLE.label(row, hint, 13)


func _match_status(_text: String) -> void:
	var matches := _password.text == _confirm.text
	_confirmation.text = "" if _confirm.text.is_empty() else ("Passwords match" if matches else "Doesn’t match yet")
	_confirmation.add_theme_color_override("font_color", Color("99d7bd") if matches else STYLE.GOLD)


func review_class(title: String, icon: Texture2D) -> void:
	if _creation():
		_review_class.text = title
		_review_icon.texture = icon


func _make_tools(panel: VBoxContainer) -> void:
	_tools = STYLE.row(panel, 5)
	_tools.name = "AppearanceActions"
	panel.move_child(_tools, _scroll.get_index() + 1)
	_shuffle = STYLE.button(_tools, "Shuffle", "", "Shuffle")
	_reset = STYLE.button(_tools, "Reset", "", "Reset")
	_restore = STYLE.button(_tools, "Revert all", "Restore the appearance you started with")
	_shuffle.pressed.connect(shuffle)
	_reset.pressed.connect(reset_section)
	_restore.pressed.connect(func() -> void: _change(history.original))
	if _creation():
		_random.reparent(_tools, false)
		_random.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_random.add_theme_font_size_override("font_size", 13)
	for button: Button in [_shuffle, _reset, _restore]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true


func _fit() -> void:
	var compact := _fields.size.x < 430
	for key: String in _tabs:
		var tab := _tabs[key] as Button
		tab.icon = null if compact else STYLE.icon(key)
		tab.add_theme_font_size_override("font_size", 13 if compact else 14)
	_heading.add_theme_font_size_override("font_size", 18 if compact else 22)
	var caption := _fields.size.x >= (474 if _creation() else 345)
	_compare.text = "Compare" if caption else ""
	_compare.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT if caption else HORIZONTAL_ALIGNMENT_CENTER
	if _creation():
		_look_button.icon = null if compact else STYLE.icon("Gallery")
		_look_button.add_theme_font_size_override("font_size", 13 if compact else 14)


func _snapshot() -> Dictionary:
	return BOOK.snapshot(_body, _read.call())


## Comparison is a preview override only. Keep the form, history,
## local saves, and outgoing character data on the edited values.
func comparison() -> Dictionary:
	return history.original if _comparing else {}


func _begin_compare() -> void:
	if _comparing or not _active or _compare.disabled or not _compare.is_visible_in_tree():
		return
	_finish_gesture()
	_comparing = true
	_preview.original_visible(true)
	comparison_changed.emit()


func _end_compare() -> void:
	if not _comparing:
		return
	_comparing = false
	_preview.original_visible(false)
	if _active:
		comparison_changed.emit()


func start(actor_type: int, version: int) -> void:
	_active = true
	_dragging = false
	_picking_color = false
	_loading = false
	_body = actor_type
	_version = version
	history.begin(_snapshot())
	set_process_input(true)
	choose("Body")
	_fit()


func stop() -> void:
	_active = false
	_end_compare()
	_preview.try_details({})
	_picking_color = false
	set_process_input(false)
	_colours.close_wheels()
	_dragging = false


func protocol(actor_type: int, version: int) -> void:
	var changed := _body != actor_type or _version != version
	_body = actor_type
	_version = version
	if not _active or _loading:
		return
	if changed:
		choose(section)
	else:
		_arrange()


func observe(actor_type: int, look: Dictionary) -> void:
	if not _active:
		return
	_body = actor_type
	if not _loading and not _comparing and not _dragging and not _picking_color:
		_record(BOOK.snapshot(actor_type, look))
	_gallery.select(look)


func _record(snap: Dictionary) -> void:
	history.remember(snap)
	_buttons()


func _buttons() -> void:
	_undo.disabled = not history.can_step(-1)
	_redo.disabled = not history.can_step(1)
	_restore.disabled = history.at_original()
	_compare.disabled = _restore.disabled or history.original.is_empty()
	_reset.disabled = history.original.is_empty()


func _available_pages() -> Array:
	if section == "Face":
		var pages := ["Eyes"]
		if _version >= 1:
			pages = ["Faces", "Shape", "Eyes", "Nose & lips"] if _version >= 2 else ["Shape", "Eyes", "Nose & lips"]
		if _version >= 3:
			pages.append("Details")
		return pages
	if section == "Hair":
		return ["Styles", "Color", "Grooming"]
	return []


func choose(tab: String) -> void:
	if tab not in TABS and not (tab == "Account" and _creation()):
		return
	_end_compare()
	_colours.close_wheels()
	var checking := tab == "Account"
	if not checking:
		_last_tab = tab
	section = tab
	_nav.visible = not checking
	_look_button_visible(not checking)
	_compare.visible = not checking
	_undo.visible = not checking
	_redo.visible = not checking
	_tools.visible = not checking
	_shuffle.visible = tab != "Saved"
	_reset.visible = tab != "Saved"
	_shuffle.text = "Shuffle " + tab.to_lower()
	_reset.text = "Reset " + tab.to_lower()
	for item: Button in [_shuffle, _reset]:
		item.tooltip_text = item.text
		item.accessibility_name = item.text
	if _creation():
		_heading.text = "Name & finish" if checking else "Create character"
		if checking:
			var module := GALLERY.HAIR.selected(_read.call(), _body)
			var hair_name: String = GALLERY.HAIR.LABELS.get(module, "Bald" if module == 0 else "Classic")
			_review_body.text = "%s Human  ·  %s" % ["Female" if _body == 0 else "Male", hair_name]
			_match_status("")
		_random.visible = tab == "Saved"
		_identity.visible = tab == "Body"
		for field: Control in _account:
			field.visible = checking
		checkout_changed.emit(checking)
	for key: String in _tabs:
		(_tabs[key] as Button).set_pressed_no_signal(key == tab)
	var pages := _available_pages()
	_subnav.visible = pages.size() > 1
	for key: String in _pages:
		(_pages[key] as Button).visible = key in pages
	if not pages.is_empty():
		show_page(pages[0])
	else:
		show_page(tab)
	_preview.section_changed(tab)
	if checking:
		_name.grab_focus.call_deferred()


func _look_button_visible(value: bool) -> void:
	if _creation():
		_look_button.visible = value


func edit() -> void:
	choose(_last_tab)


func show_page(key: String) -> void:
	_colours.close_wheels()
	page = key
	for id: String in _pages:
		(_pages[id] as Button).set_pressed_no_signal(id == key)
	_arrange()
	_scroll.scroll_vertical = 0
	_scroll.set_deferred("scroll_vertical", 0)


func _arrange(refresh_slots := true) -> void:
	_portrait.show_page(page, _version)
	_colours.show_page(page)
	_slots.visible = page == "Saved"
	if _slots.visible and refresh_slots:
		_slots.open(_body, _version)
	_warning.visible = (_version >= 3 and page in ["Shape", "Eyes", "Nose & lips", "Details", "Styles", "Grooming"] \
		and LookProfile.quality() < 2)
	_warning.text = "High graphics shows all hair variations and fine facial details."
	_gallery.configure(page, _body, _version, _read.call())
	_buttons()


# The live preview batches color updates for 120 ms. Keep distinct typed
# and keyboard edits in history even if the next one arrives sooner.
# Wheel and slider drags record once when the gesture ends.
func _color_edit() -> void:
	if _active and not _loading and not _comparing and not _dragging and not _picking_color:
		_record(_snapshot())


func _wheel(open: bool, choice: ColourChoice) -> void:
	if open:
		_reveal.call_deferred(choice)


func _reveal(choice: ColourChoice) -> void:
	# Wait for the scroll range to include the expanded controls. A request
	# made in the same event as the click stops at the old bottom edge.
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if is_inside_tree() and is_instance_valid(choice) and choice.is_visible_in_tree() and choice.is_open():
		_scroll.scroll_vertical += roundi(choice.global_position.y - _scroll.global_position.y)


func step(direction: int) -> void:
	if not _active:
		return
	_end_compare()
	_dragging = false
	_picking_color = false
	_record(_snapshot())
	var target := history.step(direction)
	if target.is_empty():
		return
	_restore_look(target)
	_buttons()


func _change(target: Dictionary) -> void:
	if not _active or target.is_empty():
		return
	if not _dragging:
		_record(_snapshot())
	_restore_look(target)
	if not _dragging:
		_record(_snapshot())


func _restore_look(target: Dictionary) -> void:
	_loading = true
	_colours.close_wheels()
	var changed_body := _body != int(target.actor_type)
	_body = target.actor_type
	_write.call(_body, target.appearance.duplicate())
	_loading = false
	# Trying a look leaves the focused slot in place for keyboard navigation.
	_arrange(changed_body)


func _patch(fields: Dictionary) -> void:
	var look: Dictionary = _read.call()
	look.merge(fields, true)
	_change(BOOK.snapshot(_body, look))


func reset_section() -> void:
	if history.original.is_empty() or section not in DESIGNS.SECTIONS:
		return
	var fields := DESIGNS.from_section(section, history.original.appearance, _version)
	if section == "Hair" and _body != history.original.actor_type:
		# Keep the original family and pigment across bodies. Drop an
		# incompatible fitted variant so the family can use its current fit.
		var sex := "female" if _body == 0 else "male"
		if fields.get("hair_module", 0) > 1 and RLHeadHairModules.resolve(fields.hair_module, sex).is_empty():
			fields.hair_module = 0
		if _body == 0:
			for key: String in ["facial_hair", "stubble"]:
				if fields.has(key):
					fields[key] = 0
	_patch(fields)


func shuffle() -> void:
	if section in DESIGNS.SECTIONS:
		_patch(DESIGNS.shuffle(section, _read.call(), _body, _version, _rng))


func _finish_gesture() -> void:
	# Releasing outside the window can swallow both the mouse-up and the
	# slider's drag_ended signal. Never combine the next edit with this one.
	if not _active or not (_dragging or _picking_color):
		return
	_dragging = false
	_picking_color = false
	_record(_snapshot())


func _input(event: InputEvent) -> void:
	if not _active or not _nav.is_visible_in_tree():
		return
	# ColorPicker emits live changes as a pointer crosses its wheel. Keep
	# those previews live and make one undo step for the entire gesture.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed and _comparing:
			_end_compare()
		elif not event.pressed and _picking_color:
			_finish_gesture()
		elif event.pressed:
			_finish_gesture()
			for choice: Control in _colours.choices.values():
				var picker := choice.get("color_picker") as ColorPicker
				if picker.is_visible_in_tree() and picker.get_global_rect().has_point(event.position):
					_record(_snapshot())
					_picking_color = true
					break
		return
	if not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or not key.is_command_or_control_pressed():
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or key.keycode not in [KEY_Z, KEY_Y]:
		return
	get_viewport().set_input_as_handled()
	step(1 if key.keycode == KEY_Y or key.shift_pressed else -1)
