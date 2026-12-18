extends "res://tests/test_creation_base_flow.gd"
## Real UI event routing, cross-host look persistence and animation playback.
## Launch with -- --no-map-cache. Only simulated connection state is used.
const WORKSPACE := preload("res://src/ui/appearance_workspace.gd")
const PREVIEW := preload("res://src/ui/appearance_preview.gd")
const EDITOR := preload("res://src/ui/appearance_editor.gd")
const HISTORY := preload("res://src/ui/appearance_history.gd")
var workspace: WORKSPACE
var stage: PREVIEW
var folder: String
var requests: Array[String] = []


func click(button: BaseButton) -> void:
	var label := str(button.name) + " " + button.accessibility_name
	check(button.is_visible_in_tree() and not button.disabled, "Available " + label)
	var point := button.get_global_rect().get_center()
	pointer(point, true, button)
	pointer(point, false, button)
	await settle()


func pointer(point: Vector2, pressed: bool, button: Control) -> void:
	if pressed:
		var hover := InputEventMouseMotion.new()
		hover.position = point
		hover.global_position = point
		root.push_input(hover, true)
		var target := root.gui_get_hovered_control()
		check(target == button or (target != null and button.is_ancestor_of(target)),
			"Mouse reaches " + str(button.name) + " at " + str(point) + " (found " + str(target) + ")")
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.position = point
	event.global_position = point
	event.pressed = pressed
	root.push_input(event, true)


func compare_look() -> void:
	var button := workspace._compare
	var edited := form_state()
	var step := workspace.history._index
	var before := workspace.history.original.duplicate(true)
	var state := stage.gear.button_pressed
	check(not button.disabled and not stage._original.visible, "Comparison is offered after an edit")
	pointer(button.get_global_rect().get_center(), true, button)
	await settle()
	check(workspace.comparison() == before and stage._original.visible
		and HISTORY.snapshot(main.get("_creation_preview_actor_type"), stage._actor._appearance) == before,
		"Holding shows the starting character with a visible label")
	check_preview_budget("held")
	check(form_state() == edited and workspace.history._index == step and stage.gear.button_pressed == state,
		"The edited controls, history and gear stay put")
	pointer(Vector2(3, 3), false, button)
	await settle()
	check(workspace.comparison().is_empty() and not stage._original.visible
		and workspace.history.original == before and workspace.history._index == step and form_state() == edited
		and HISTORY.snapshot(edited.actor_type, stage._actor._appearance) == HISTORY.snapshot(edited.actor_type, edited.appearance),
		"Releasing outside returns to the edited look without another undo step")
	check_preview_budget("released")


func shortcut(code: Key, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.ctrl_pressed = true
	event.shift_pressed = shift
	root.push_input(event, true)
	await settle()


func size_check(resolution: Vector2i) -> void:
	root.content_scale_size = resolution
	root.size = resolution
	await settle()
	var bounds := Rect2(Vector2.ZERO, Vector2(resolution))
	var panel := main.get_node("%FormPanel") as Control
	for node: Control in [panel, stage, stage._top, stage._bottom, workspace._nav,
			workspace._tools, workspace._restore, workspace._compare, stage.views, panel.find_child("NameCharacter", true, false)]:
		check(bounds.encloses(node.get_global_rect()), "%s contains %s (%s)" % [
			resolution, node.name, node.get_global_rect()])
	check(stage.get_global_rect().encloses(stage._top.get_global_rect()), "Gear menus fit " + str(resolution))
	var title := workspace._heading
	check(title.get_theme_font("font").get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT,
		-1, title.get_theme_font_size("font_size")).x <= title.size.x,
		"Full character title " + str(resolution))
	stage.inspect.button_pressed = true
	stage.motion.select(PREVIEW.MOTIONS.find(&"attack_secondary"))
	stage.expression.select(stage.expression.OPTIONS.keys().find("blink"))
	stage.light.select(2)
	stage._resize()
	await settle()
	check(stage.get_global_rect().encloses(stage._bottom.get_global_rect()), "Close-up fits " + str(resolution))
	check(stage.get_global_rect().encloses(stage._top.get_global_rect()), "Long motion label fits " + str(resolution))
	stage.pause.button_pressed = true
	await settle()
	check(stage.step.is_visible_in_tree() and stage.get_global_rect().encloses(stage._bottom.get_global_rect()),
		"Step, camera, and expression fit together at %s (%s in %s, visible %s)" % [
			resolution, stage._bottom.get_global_rect(), stage.get_global_rect(), stage.step.is_visible_in_tree()])
	stage.pause.button_pressed = false
	stage.motion.select(0)
	stage.expression.reset()
	stage.light.select(0)
	stage.inspect.button_pressed = false
	if resolution.x >= 1280 and resolution.y >= 720:
		var age := workspace._portrait.controls.skin_age as Control
		check(workspace._scroll.get_global_rect().encloses(age.get_global_rect()),
			"The last body slider fits without scrolling " + str(resolution))
	var compact := resolution.x < 960
	check(main.get("_creation_class_menu").is_visible_in_tree() == compact
		and main.get_node("%ClassRail").is_visible_in_tree() != compact, "One class selector " + str(resolution))
	for button: Button in workspace._gallery._buttons:
		check(button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT,
			-1, button.get_theme_font_size("font_size")).x <= button.size.x - 10.0,
			button.text + " build label fits " + str(resolution))


func check_wheel_history(lost_focus: bool) -> void:
	var saved := appearance()
	var choice: Control = workspace._colours.choices.hair
	var picker: ColorPicker = choice.get("color_picker")
	choice.call("set_open", true)
	await settle()
	var event := InputEventMouseButton.new()
	event.pressed = true
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = picker.get_global_rect().intersection(workspace._scroll.get_global_rect()).get_center()
	workspace._input(event)
	check(workspace._picking_color, "A press inside the color wheel starts a single edit")
	for value: Color in [Color("cb9f6e"), Color("856549"), Color("714236")]:
		picker.color_changed.emit(value)
		main.call("_refresh_creation_preview")
	if lost_focus:
		root.focus_exited.emit()
	else:
		event.pressed = false
		event.position = Vector2.ZERO
		workspace._input(event)
	check(not workspace._picking_color and not workspace._dragging
		and appearance() != saved, "The entire color gesture finishes even if the window lost focus")
	await click(workspace._undo)
	check(appearance() == saved, "One undo restores the prior hair color")


func check_hue_ring(shirt: ColourChoice, outfit: Dictionary) -> void:
	var colors := preload("res://src/actors/appearance_colours.gd")
	var field := shirt.hex_input
	var ring := shirt.channels._ring
	for code: String in ["#000000", "#FFFFFF"]:
		field.grab_focus()
		field.text = code
		field.text_changed.emit(code)
		field.release_focus()
		var history := workspace.history
		check(history._edits[history._index] == workspace._snapshot(),
			"Record a submitted color before a second edit or preview refresh")
		await settle()
		var plain := appearance()
		var rgb := colors.triple(plain, "shirt")
		check(ring.is_visible_in_tree() and field.text == code and ring.accessibility_name != "",
			"Show a way back to color without changing " + code)
		var expected := Vector3i(rgb.x, rgb.y, 59)
		if code == "#000000":
			var point := ring.get_global_rect().get_center() + Vector2.DOWN * ring.size.y * .375
			pointer(point, true, ring)
			pointer(point, false, ring)
			expected = Vector3i(61, 81, 59)
		else:
			ring.grab_focus()
			for pressed: bool in [true, false]:
				var key := InputEventKey.new()
				key.keycode = KEY_ENTER
				key.pressed = pressed
				root.push_input(key, true)
		await settle()
		check(not ring.visible and colors.triple(appearance(), "shirt") == expected
			and shirt.color_picker.color.is_equal_approx(shirt.current_colour()),
			"Hue selection and keyboard lightness return to the standard wheel")
		await click(workspace._undo)
		check(appearance() == plain, "Undo restores the exact original dye " + code)
		await click(workspace._undo)
		check(appearance() == outfit, "Hue selection adds a single edit")
		shirt.set_open(true)
		await settle()


func color_codes(shirt: ColourChoice, outfit: Dictionary) -> void:
	var colors := preload("res://src/actors/appearance_colours.gd")
	var field := shirt.hex_input
	check(field.text == "#" + shirt.current_colour().to_html(false).to_upper()
		and not field.accessibility_name.is_empty(), "Hex field shows the saved color")
	for code: String in ["", "#ee", "12345", "12345678", "##f69", "#zz4455"]:
		field.text = code
		field.text_changed.emit(code)
		field.text_submitted.emit(code)
		check(appearance() == outfit, "Invalid or transparent input preserves the shirt " + code)
	for code: String in ["  #45c  ", "249F73"]:
		field.grab_focus()
		field.text = code
		field.text_changed.emit(code)
		if code.begins_with(" "):
			field.text_submitted.emit(code)
		field.release_focus()
		await settle()
		var next := appearance()
		check(colors.triple(next, "shirt") == colors.quantise(Color.html(code.strip_edges()))
			and next.hair == outfit.hair and next.pants_hue == outfit.pants_hue,
			"Typed color goes through the same palette and limits as the wheel")
		check(field.text == "#" + shirt.current_colour().to_html(false).to_upper()
			and shirt.color_picker.color.is_equal_approx(shirt.current_colour()),
			"Read back the reproducible dye after entering a code")
		await click(workspace._undo)
		check(appearance() == outfit, "One undo per submitted color")
		shirt.set_open(true)
		await settle()
	var hue: HSlider = shirt.channels._ranges[0]
	var light: HSlider = shirt.channels._ranges[2]
	hue.value = 189
	main.call("_refresh_creation_preview")
	light.value = 60
	main.call("_refresh_creation_preview")
	await settle()
	check(shirt.wire().x == 127 and shirt.wire().z == 61 and
		shirt.color_picker.color.is_equal_approx(shirt.current_colour()),
		"Channel sliders and the wheel use the same saved color")
	await click(workspace._undo)
	check(shirt.wire().x == 127 and shirt.wire().z == outfit.shirt_light, "Undo preserves the preceding hue edit")
	await click(workspace._undo)
	check(appearance() == outfit, "Channel changes are reversible")
	shirt.set_open(true)
	await settle()
	# Selecting a palette row while Custom is open must also move the
	# wheel. Otherwise the next drag starts at the previous color.
	var index := (shirt.picker.selected + 2) % shirt.picker.item_count
	shirt.picker.select(index)
	shirt.picker.item_selected.emit(index)
	await settle()
	check(not shirt.is_custom() and shirt.color_picker.color.is_equal_approx(shirt.current_colour())
		and field.text == "#" + shirt.current_colour().to_html(false).to_upper(),
		"The palette, hex field, and open wheel agree")
	await click(workspace._undo)
	check(appearance() == outfit, "Palette pick makes one change")
	shirt.set_open(true)
	await settle()
	var start := light.get_global_rect().get_center()
	var tip := start + Vector2(light.size.x * 0.35, 0)
	pointer(start, true, light)
	for distance: float in [0.30, 0.67, 1.0]:
		var drag := InputEventMouseMotion.new()
		drag.position = start.lerp(tip, distance)
		drag.global_position = drag.position
		drag.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(drag, true)
		await process_frame
	pointer(tip, false, light)
	await settle()
	check(shirt.wire().z > 76 and not workspace._dragging,
		"Dragging the lightness track updates the selected dye")
	await click(workspace._undo)
	check(appearance() == outfit, "One undo for a whole channel drag")
	shirt.set_open(true)
	await settle()
	var pants := shirt._matches.get_node("Pants") as Button
	check(not pants.accessibility_name.is_empty(), "Named match target")
	await click(pants)
	check(colors.triple(appearance(), "shirt") == colors.triple(outfit, "pants")
		and colors.triple(appearance(), "boots") == colors.triple(outfit, "boots"),
		"Matching a custom dye copies the saved value without round-tripping through RGB")
	await click(workspace._undo)
	check(appearance() == outfit, "One undo restores the original shirt")
	shirt.set_open(true)
	await settle()


func mix_features(shaped: Dictionary) -> void:
	var controls := workspace._gallery.blend
	check(controls.is_visible_in_tree() and controls.amount.editable
		and controls.amount.value == 100, "Pick a different face to begin blending")
	var options := controls.part
	var index := options.get_item_index(3)
	options.select(index)
	options.item_selected.emit(index)
	check(controls.area() == "Nose" and not controls.amount.editable
		and appearance() == shaped, "Switching the group leaves all edits intact")
	var button := workspace._gallery._buttons[2]
	var goal := WORKSPACE.DESIGNS.face(button.get_meta("fields"), 4, "Nose")
	var start := WORKSPACE.DESIGNS.face(shaped, 4, "Nose")
	await click(button)
	var changed := shaped.merged(goal, true)
	check(start != goal and appearance() == changed, "Copy just the nose")
	var amount := controls.amount
	var center := amount.get_global_rect().get_center()
	pointer(center, true, amount)
	for extent: float in [0.23, -0.15, 0.0]:
		var drag := InputEventMouseMotion.new()
		drag.position = center + Vector2(extent * amount.size.x, 0.0)
		drag.global_position = drag.position
		drag.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(drag, true)
		await process_frame
	pointer(center, false, amount)
	await settle()
	var percent := roundi(amount.value)
	var mixed := shaped.merged(WORKSPACE.DESIGNS.blend_face(start, goal, percent), true)
	check(absi(50 - percent) < 3 and mixed != changed and mixed != shaped
		and appearance() == mixed and button.button_pressed, "Live blend stays between the two chosen noses")
	await click(workspace._undo)
	check(appearance() == changed and amount.value == 100, "Undo one blended drag")
	await click(workspace._redo)
	check(appearance() == mixed, "Redo the mixed features")
	amount.value = 0
	await settle()
	check(appearance() == shaped, "The left endpoint restores the face before the last pick")
	amount.value = 100
	await settle()
	check(appearance() == changed, "The chosen nose survives a return to the old one")
	await click(workspace._undo)
	check(appearance() == shaped, "Return to the full face for the next edit")


func check_crest() -> void:
	var gallery := workspace._gallery
	var card: Button
	for button: Button in gallery._buttons:
		if int(button.get_meta("hair")) == 23:
			card = button
	check(card != null, "The fitted mohawk is selectable")
	if card == null:
		return
	await click(card)
	check(stage._crest and stage.inspect.button_pressed, "Give the whole crest room in the close-up")
	var slider := gallery.crest
	var first := appearance()
	check(int(first.hair_module) == 23 and slider.is_visible_in_tree() and slider.value == first.hair_length,
		"Choosing the mohawk offers a height adjustment immediately")
	slider.drag_started.emit()
	slider.value = 0
	await settle()
	check(appearance().hair_length == 0 and gallery._crest_size.text == "30%", "Short crest")
	var shot := stage._camera.transform
	slider.value = 100
	slider.drag_ended.emit(true)
	await settle()
	check(appearance() == first.merged({"hair_length": 100}, true)
		and gallery._crest_size.text == "320%", "Long crest keeps width and dye")
	check(shot.is_equal_approx(stage._camera.transform), "Changing the crest keeps a stable shot")
	await click(workspace._undo)
	check(appearance() == first and slider.value == first.hair_length, "One undo for the full drag")
	await click(workspace._redo)
	await click(gallery._crest_reset)
	check(appearance().hair_length == 50 and gallery._crest_size.text == "100%", "Center the crest")
	await click(workspace._pages.Grooming)
	var form := workspace._portrait
	check(not slider.is_visible_in_tree() and form._labels.hair_length.text == "Crest height"
		and form._labels.hair_volume.text == "Crest width", "Grooming labels describe the crest")
	check(form.controls.hair_length.value == 50 and form.controls.hair_length.get_meta("readout").text == "100%",
		"Both views use the same saved length")
	await click(workspace._pages.Styles)


func edits() -> void:
	var original := appearance()
	check(workspace._compare.disabled, "The unchanged appearance has nothing to compare")
	var cls: int = main.get("selected_creation_class")
	var previous := stage.gear.button_pressed
	await click(stage.gear)
	check(stage.gear.button_pressed != previous and main.get("creation_class_gear_visible") == not previous,
		"Gear overlay controls preview visibility")
	await click(stage.gear)
	await click(workspace._tabs.Face)
	check(workspace.page == "Faces" and stage.inspect.button_pressed and not stage.gear.button_pressed,
		"Face automatically frames and uncovers the head")
	var first := workspace._gallery._buttons[0]
	var tint := (first.get_meta("portrait") as TextureRect).material
	check(tint is ShaderMaterial, "Face cards use the current coloring")
	for entry: Button in workspace._gallery._buttons:
		check((entry.get_meta("portrait") as TextureRect).material == tint,
			"All face cards share the same color settings")
	await click(first)
	var shaped := appearance()
	check((first.get_meta("portrait") as TextureRect).material == tint, "Face selection leaves the colors in place")
	check(first.button_pressed and shaped != original, "Face card applies a distinct shape")
	await compare_look()
	for key: String in ["skin", "hair", "eyes", "shirt", "pants", "boots", "build", "skin_age"]:
		check(original[key] == shaped[key], "Face shape leaves " + key)
	await shortcut(KEY_Z)
	check(appearance() == original, "Ctrl+Z undoes a face")
	await shortcut(KEY_Z, true)
	check(appearance() == shaped, "Ctrl+Shift+Z reapplies it")
	await mix_features(shaped)
	await click(workspace._tabs.Hair)
	await check_crest()
	for button: Button in workspace._gallery._buttons:
		if button.get_meta("hair") == 21:
			await click(button)
			break
	check(not workspace._gallery.crest.is_visible_in_tree()
		and workspace._portrait._labels.hair_length.text == "Hair length", "Other hairstyles use the usual sizing")
	var pinned := appearance()
	check(int(pinned.hair_module) > 1, "A hairstyle pins a fitted variant")
	await click(stage.pause)
	var preview := stage._actor
	var position := preview.animation_player.current_animation_position
	await compare_look()
	check(preview == stage._actor and stage.pause.button_pressed and preview.animation_player.current_animation_position == position,
		"Alternating a pinned style with native hair keeps the same paused rig")
	if stage.pause.button_pressed:
		await click(stage.pause)
	await click(workspace._pages.Grooming)
	var hair := main.get_node("%CreateHair") as OptionButton
	hair.select(hair.get_item_index(2))
	hair.item_selected.emit(hair.selected)
	await settle()
	check(appearance().hair_module == 0 and AppearanceVariants.hair_style(appearance().hair) == 2,
		"A deliberate family pick automatically selects its fitted variation")
	await click(workspace._undo)
	check(appearance() == pinned, "Picking a family is a single undo step")
	await click(workspace._pages.Color)
	await click(workspace._gallery._buttons[1])
	check(appearance().hair_module == pinned.hair_module, "A tint keeps the pinned style")
	await check_wheel_history(false)
	await check_wheel_history(true)
	await click(workspace._tabs.Outfit)
	check(not stage.inspect.button_pressed and not stage.gear.button_pressed, "Outfit uncovers all garments")
	await click(workspace._gallery._buttons[2])
	var outfit := appearance()
	check(outfit.shirt_hue > 0 and outfit.pants_hue > 0 and outfit.boots_hue > 0, "All three dyes applied")
	var shirt: ColourChoice = workspace._colours.choices.shirt
	shirt.set_open(true)
	await settle()
	await check_hue_ring(shirt, outfit)
	await color_codes(shirt, outfit)
	check(shirt._dyes.get_child_count() == shirt.picker.item_count, "Each named shirt dye gets a swatch")
	var swatch := shirt._dyes.get_child(0) as Button
	await click(swatch)
	check(appearance().shirt_hue == 0 and appearance().shirt == shirt.picker.get_item_id(0)
		and swatch.button_pressed and not swatch.accessibility_name.is_empty(),
		"A swatch replaces a custom dye with the exact named color")
	check(appearance().pants_hue == outfit.pants_hue and appearance().boots_hue == outfit.boots_hue,
		"A shirt swatch does not affect pants or boots")
	await click(workspace._undo)
	check(appearance() == outfit, "Undo recovers the custom dye after a swatch pick")
	await click(workspace._reset)
	check(appearance().shirt == original.shirt and appearance().hair == outfit.hair, "Outfit reset keeps hair")
	await shortcut(KEY_Z)
	check(appearance() == outfit, "Undo recovers the full dye set")
	await click(workspace._tabs.Body)
	check(stage.gear.button_pressed == previous, "Leaving customization restores gear")
	var slider := workspace._portrait.controls.height as HSlider
	slider.drag_started.emit()
	for value: int in [53, 59, 62, 68]:
		slider.value = value
		main.call("_refresh_creation_preview")
	slider.drag_ended.emit(true)
	await click(workspace._undo)
	check(appearance() == outfit, "One undo covers a whole drag")
	await shortcut(KEY_Y)
	check(appearance().height == 68, "Ctrl+Y redoes a whole drag")
	var saved := appearance()
	await click(workspace._tabs.Saved)
	await click(workspace._slots._rows.get_node("Look1/Save"))
	var record := workspace.history.recall(0, 0)
	check(record == HISTORY.snapshot(0, saved), "The slot stores only appearance values")
	var rows := workspace._slots._rows
	var edits := workspace.history._index
	await click(rows.get_node("Look1/Rename"))
	var title := rows.get_node("Look1/Title") as LineEdit
	check(title.has_focus() and title.max_length == HISTORY.TITLE_LIMIT, "Name field takes keyboard focus")
	title.insert_text_at_caret("Night")
	await shortcut(KEY_Z)
	check(title.has_focus() and workspace.history._index == edits and appearance() == saved,
		"Undo in a name field stays in the field")
	title.text = "Moonlit Harbor"
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	root.push_input(enter, true)
	await settle()
	check((rows.get_node("Look1/Rename") as Button).text == "Moonlit Harbor" and
		workspace.history.recall(0, 0) == record and workspace.history._index == edits and appearance() == saved,
		"Naming a look leaves the preview, appearance and history alone")
	await click(workspace._restore)
	check(appearance() == original and workspace._restore.disabled, "Revert returns to the initial look")
	var scope := workspace._slots._scope
	check(scope.item_count == 5 and scope.selected == 0, "Saved looks start with Full look")
	var expected := original.duplicate()
	for section: String in ["Hair", "Outfit"]:
		for index: int in scope.item_count:
			if scope.get_item_metadata(index) == section:
				scope.select(index)
				scope.item_selected.emit(index)
				break
		await settle()
		check(not stage.gear.button_pressed and stage.inspect.button_pressed == (section == "Hair"),
			"Saved parts use the same view as " + section)
		await click(rows.get_node("Look1/Try"))
		expected.merge(HISTORY.DESIGNS.from_section(section, saved, 4), true)
		check(appearance() == expected, "Trying " + section + " preserves edits on all other tabs")
	check(workspace.history.recall(0, 0) == record, "Trying parts never edits the slot")
	await click(workspace._undo)
	check(appearance() == original.merged(HISTORY.DESIGNS.from_section("Hair", saved, 4), true),
		"Undo changes just the last part")
	await click(workspace._undo)
	check(appearance() == original, "Undo restores the full starting look")
	scope.select(0)
	scope.item_selected.emit(0)
	await settle()
	var try_look := workspace._slots._rows.get_node("Look1/Try") as Button
	try_look.grab_focus()
	await click(try_look)
	check(is_instance_valid(try_look) and try_look.has_focus(), "Trying a saved look retains keyboard focus")
	check(appearance() == saved, "Trying a saved look restores all fields")
	var legacy := workspace.history.original.duplicate(true)
	legacy.appearance.merge({"skin": 0, "skin_tone": 0, "skin_undertone": 0,
		"pants": 11, "pants_hue": 0, "pants_sat": 0, "pants_light": 0}, true)
	check(workspace.history.save(1, legacy) == OK, "A legacy dressing room look can be stored")
	workspace.choose("Saved")
	await settle()
	await click(workspace._slots._rows.get_node("Look2/Try"))
	check(appearance().skin_tone == AppearanceColours.SOFT_TAN_POSITION and appearance().skin != 0
		and appearance().pants == 11, "Legacy Soft tan and merged pants dye transfer to creation")
	await click(workspace._undo)
	check(appearance() == saved, "Undo restores the previous dyes")
	workspace.history.forget(0, 1)
	check(main.get("selected_creation_class") == cls, "Look edits preserve the starting class")
	check_preview_budget("applying a saved look")


func finish() -> void:
	var before := appearance()
	var form := main.get_node("%FormPanel")
	await click(form.find_child("NameCharacter", true, false))
	var name := main.get_node("%CreateName") as LineEdit
	var password := main.get_node("%CreatePassword") as LineEdit
	var confirm := main.get_node("%CreateConfirm") as LineEdit
	check(name.has_focus() and password.secret and confirm.secret, "Finish focuses name and masks both passwords")
	name.text = "ab"
	await click(form.find_child("Create", true, false))
	check(main.get_node("%CreateStatus").is_visible_in_tree() and main.get("pending_create_username").is_empty(),
		"Invalid name shows validation locally")
	password.text = "test-only"
	confirm.text = "test-only"
	confirm.text_changed.emit(confirm.text)
	check(workspace._confirmation.text == "Passwords match", "Matching input gets feedback")
	await click(form.find_child("EditAppearance", true, false))
	check(workspace.section == "Saved" and not password.is_visible_in_tree() and before == appearance(),
		"Edit returns to the current tab with the appearance intact")
	await click(workspace._tabs.Body)
	var sex := main.get_node("%CreateGender") as OptionButton
	sex.select(sex.get_item_index(1))
	sex.item_selected.emit(sex.selected)
	await settle()
	check(workspace._body == 1 and workspace.history.recall(1, 0).is_empty(), "Look slots are separated by body")
	await click(workspace._undo)
	check(sex.get_selected_id() == 0 and appearance() == before, "Undo restores body and all appearance fields")
	check(name.text == "ab" and password.text == confirm.text and password.text == "test-only", "Undo excludes account fields")
	flow.open(false)
	await settle()
	flow.picker._select_card("human_08")
	await settle()
	flow.picker._dismiss()
	await settle()
	check(appearance() == before and stage.visible, "Canceling a preview keeps edits and restores camera controls")


func layers_and_pause() -> void:
	var layers := stage.layers
	var actor := stage._actor
	var loadout: Dictionary = main.call("_creation_class_loadout")
	var initial := loadout.duplicate()
	var appearance_before := appearance()
	stage.gear.button_pressed = true
	await click(layers)
	var menu := layers.get_popup()
	check(menu.visible and not menu.is_item_disabled(menu.get_item_index(layers.ONLY_BACK)),
		"Opening the gear menu offers a cape-only view")
	menu.id_pressed.emit(layers.ONLY_BACK)
	menu.hide()
	await settle()
	var cape: Dictionary = {2: initial[2]}
	check(actor._equipment_visuals == cape, "A cape over the starting shirt has no other gear")
	var shirt_cape := (actor._equipment_nodes[2][0] as MeshInstance3D).mesh
	menu.id_pressed.emit(layers.WITH_ARMOR)
	await settle()
	check(actor._equipment_visuals == {2: initial[2], 5: initial[5]}
		and (actor._equipment_nodes[2][0] as MeshInstance3D).mesh != shirt_cape,
		"The same cape refits immediately over armor")
	await click(stage.gear)
	check(actor._equipment_visuals.is_empty(), "Gear hides a partial selection")
	await click(stage.gear)
	check(actor._equipment_visuals.size() == 2, "Gear restores the partial selection")
	menu.id_pressed.emit(layers.ALL)
	await settle()
	check(actor._equipment_visuals == initial and main.call("_creation_class_loadout") == initial
		and appearance() == appearance_before, "Show all restores the original gear without modifying the look")
	menu.id_pressed.emit(layers.HANDS)
	check(not actor._equipment_visuals.has(0) and not actor._equipment_visuals.has(8),
		"Hiding weapons also removes the quiver")
	menu.id_pressed.emit(layers.ALL)
	stage._perform(PREVIEW.MOTIONS.find(&"run"))
	await settle()
	var normal_mode := actor.process_mode
	await click(stage.pause)
	var player: Dictionary = actor._cape_cloth.call("approved_motion_stats")
	var drape: PackedVector3Array = actor._cape_cloth.get("_preview_pose")
	check(not player.fallback and drape.size() == 12 and drape == player.controls,
		"An in-place run uses the gameplay cape motion (%s / %s, fallback %s, %d points, stable %s)" % [
			player.profile, player.clip, player.fallback, drape.size(), drape == player.controls])
	menu.id_pressed.emit(layers.CHEST)
	await settle()
	player = actor._cape_cloth.call("approved_motion_stats")
	var distance := 0.0
	if drape.size() == 12 and player.controls.size() == 12:
		for i: int in 12:
			distance = maxf(distance, drape[i].distance_to(player.controls[i]))
	else:
		distance = INF
	check(distance < 0.00001 and actor._cape_cloth.get("_preview_pose") == drape,
		"Pausing preserves the running cape across armor changes (max change %.3f m)" % distance)
	menu.id_pressed.emit(layers.ALL)
	await settle()
	var orbit := stage._yaw
	var position := actor.animation_player.current_animation_position
	var held := actor.get_skeleton().get_bone_global_pose(4)
	await camera_views()
	stage._turn(0.45)
	await settle()
	check(stage.pause.button_pressed and actor.process_mode == Node.PROCESS_MODE_DISABLED
		and stage._yaw != orbit and actor.animation_player.current_animation_position == position
		and actor.get_skeleton().get_bone_global_pose(4) == held, "The camera turns while the whole rig holds still")
	var player_clock := actor.animation_player
	var current_time := fposmod(position + PREVIEW.FRAME_TIME * player_clock.speed_scale,
		player_clock.current_animation_length)
	await click(stage.step)
	check(absf(player_clock.current_animation_position - current_time) < 0.0001
		and stage.pause.button_pressed and actor.process_mode == Node.PROCESS_MODE_DISABLED,
		"Stepping advances the running animation by one frame and leaves it paused")
	var advanced: PackedVector3Array = actor._cape_cloth.get("_preview_pose")
	check(advanced.size() == 12 and advanced != drape and
		actor._cape_cloth.call("approved_motion_stats").controls == advanced,
		"The cape advances with the rig")
	menu.id_pressed.emit(layers.ONLY_BACK)
	await settle()
	check(actor._cape_cloth.get("_preview_pose") == advanced
		and absf(player_clock.current_animation_position - current_time) < 0.0001,
		"Removing armor keeps the manually advanced pose")
	menu.id_pressed.emit(layers.ALL)
	await settle()
	await click(stage.pause)
	await settle()
	check(actor.process_mode == normal_mode and actor.animation_player.current_animation_position != position,
		"Resume continues motion")
	stage._perform(PREVIEW.MOTIONS.find(&"attack_primary"))
	stage.pause.button_pressed = true
	var time := stage._timer.time_left
	menu.id_pressed.emit(layers.CHEST)
	await settle()
	check(stage._phase == &"ranged_draw" and stage._timer.paused and stage._timer.time_left == time,
		"Pausing the draw also holds the release timer")
	menu.id_pressed.emit(layers.ALL)
	await click(stage.step)
	check(stage._timer.paused and absf(stage._timer.time_left - time + PREVIEW.FRAME_TIME) < 0.0001,
		"Stepping the bow also advances the timer")
	for next: StringName in [&"ranged_hold", &"ranged_attack", &"idle"]:
		stage._timer.start(PREVIEW.FRAME_TIME * .25)
		await click(stage.step)
		check(stage._phase == next and actor.current_action == next and stage.pause.button_pressed
			and stage._timer.paused, "Step across the clip boundary to " + str(next))
		if next == &"ranged_hold":
			check(absf(stage._timer.time_left - (0.65 - PREVIEW.FRAME_TIME * .75)) < 0.0001,
				"Only the remainder of this frame counts toward the hold")
	check(stage._timer.is_stopped(), "The last frame clears the shot timer")
	stage._perform(0)
	check(actor.process_mode == normal_mode and not stage._timer.paused and not stage.pause.button_pressed,
		"A new animation restores playback")


func camera_views() -> void:
	await click(stage.views)
	var menu := stage.views.get_popup()
	check(menu.visible and menu.position.y >= 0 and absf(menu.position.y + menu.size.y + 6 - stage.views.get_global_rect().position.y) <= 1.0,
		"Camera choices open above the footer (%s %s)" % [menu.position, menu.size])
	menu.hide()
	var whole := 0.0
	var upper := 0.0
	var yaws: Array[float] = []
	for id: int in PREVIEW.VIEWS:
		check(menu.get_item_index(id) != -1, "Offers " + PREVIEW.VIEWS[id])
		menu.id_pressed.emit(id)
		await settle()
		check(stage._view == id and stage.inspect.button_pressed == (id == PREVIEW.View.FACE)
			and stage.pause.button_pressed, "Held view " + PREVIEW.VIEWS[id])
		var camera := stage._camera.position
		var target := stage._actor.position
		var distance := Vector2(camera.x - target.x, camera.z - target.z).length()
		if id <= PREVIEW.View.RIGHT:
			whole = distance
			if not yaws.has(stage._yaw):
				yaws.append(stage._yaw)
		else:
			check(distance < whole, "Closer framing for " + PREVIEW.VIEWS[id])
		if id == PREVIEW.View.CHEST:
			upper = camera.y
		if id == PREVIEW.View.CAPE:
			check(camera.z > target.z and is_equal_approx(camera.y, upper), "Cape faces out with the shoulders in view")
		if id == PREVIEW.View.LEGS:
			check(camera.y < upper and camera.z < target.z, "Lower camera faces the boots")
	check(yaws.size() == 4, "Four full-length views")
	stage._center()


func expressions() -> void:
	var before := appearance()
	await click(stage.inspect)
	var menu := stage.expression
	if ReplicatedActor3D.rl_heads_classic() or not ReplicatedActor3D.rl_heads_renderer_supported() \
			or stage._quality < 2:
		check(stage._actor.rl_head() == null and not menu.visible, "Classic heads hide expression controls")
		await click(stage.inspect)
		check(appearance() == before, "The classic close-up leaves the look intact")
		return
	check(menu.is_visible_in_tree(), "The fitted head offers close-up expressions")
	if not menu.visible:
		await click(stage.inspect)
		return
	var face := stage._actor.rl_head().expression()
	await click(stage.pause)
	var time := stage._actor.animation_player.current_animation_position
	# Freeze a natural blink at full closure. A user can still try
	# another expression without restarting the body animation.
	face.hold_neutral(true)
	face.hold_neutral(false)
	face.blink()
	face.advance(RLFaceExpression.BLINK_CLOSE)
	check(face.blink_amount() > 0.99, "The pause can fall on a closed eyelid")
	var smile := menu.OPTIONS.keys().find("smile")
	menu.select(smile)
	menu.item_selected.emit(smile)
	check(face.auto_blink and is_zero_approx(face.blink_amount()) and
		is_zero_approx(float(face.weights().get("ex_blink_l", 0.0))) and
		float(face.weights().get("ex_smile", 0.0)) > 0.1, "A paused smile releases a captured blink")
	for pose: String in menu.OPTIONS:
		var index := menu.OPTIONS.keys().find(pose)
		menu.select(index)
		menu.item_selected.emit(index)
		await settle()
		check(stage.get_global_rect().encloses(stage._bottom.get_global_rect()), "Face menu fits " + pose)
		check(face.is_held_neutral() == (pose == "still"), "Neutral pose state for " + pose)
		check(face.is_talking() == (pose == "talk"), "Speech state for " + pose)
		if pose in ["blink", "smile", "grin", "angry", "surprise", "talk"]:
			var key: String = {"blink":"ex_blink_l", "smile":"ex_smile", "grin":"ex_grin",
				"angry":"ex_brow_down", "surprise":"ex_eyes_wide", "talk":"ex_jaw_open"}[pose]
			check(float(face.weights().get(key, 0.0)) > 0.1, "Paused preview shows " + pose)
	check(stage.pause.button_pressed and time == stage._actor.animation_player.current_animation_position,
		"Expressions leave the rest of the rig at the held frame")
	await click(stage.inspect)
	check(not menu.visible and not face.is_held_neutral() and not face.is_talking(),
		"The body view releases the face")
	await click(stage.pause)
	check(appearance() == before, "Facial expressions do not edit the saved appearance")
	menu.reset()


func motion() -> void:
	var actor := stage._actor
	var origin := actor.position
	for option: int in range(1, PREVIEW.MOTIONS.size()):
		stage.motion.select(option)
		stage.motion.item_selected.emit(option)
		await settle()
		check(actor.current_action == PREVIEW.MOTIONS[option], "Actor plays " + PREVIEW.MOTION_NAMES[option])
		check(actor.position.distance_to(origin) < 0.001, "Motion stays on stage")
		if actor.current_action in [&"walk", &"run"]:
			check(actor.animation_player.speed_scale > 0.85, "Travel previews run at authored pace")
	stage._perform(PREVIEW.MOTIONS.find(&"attack_flurry"))
	stage._advance()
	check(actor.current_action == &"attack_flurry_secondary", "Flurry previews both cuts")
	stage._advance()
	check(actor.current_action == &"idle", "Flurry returns to idle")
	main.call("_set_creation_class", 1)
	stage.gear.button_pressed = true
	await settle()
	for action: StringName in PREVIEW.MELEE:
		check(stage.motion.is_item_disabled(PREVIEW.MOTIONS.find(action)), "Bow disables " + str(action))
	await layers_and_pause()
	stage._perform(PREVIEW.MOTIONS.find(&"attack_primary"))
	for action: StringName in [&"ranged_draw", &"ranged_hold", &"ranged_attack"]:
		check(actor.current_action == action, "Ranger preview " + action)
		stage._advance()
	check(actor.current_action == &"idle" and stage._timer.is_stopped(), "Ranger returns to idle")
	stage._perform(PREVIEW.MOTIONS.find(&"attack_primary"))
	await click(stage.gear)
	check(actor.current_action == &"idle" and stage._timer.is_stopped(), "Hiding gear cancels the shot")
	var day := stage._key.light_color
	stage.light.select(2)
	stage.light.item_selected.emit(2)
	check(stage._key.light_color != day, "Light choice changes the preview lighting")
	var yaw := stage._yaw
	var event := InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.relative = Vector2(95, 4)
	check(stage.input(event) and stage._yaw != yaw, "Dragging rotates the preview")
	check_preview_budget("motion and lights")


func send(command: String) -> int:
	requests.append(command)
	return OK


func dressing() -> void:
	var model: Dictionary = main.get("models").luminous_female
	var saved := workspace.history.recall(0, 0)
	var data := {"actor_id": 1, "actor_type": 0, "x": 0, "y": 0, "rotation": 0,
		"kind": 1, "name": "", "appearance": workspace.history.original.appearance.duplicate(),
		"equipment_visuals": main.call("_creation_class_loadout")}
	data.appearance.pants = 11
	var before := data.duplicate(true)
	var editor := EDITOR.new()
	main.add_child(editor)
	editor._workspace.history._folder = folder
	editor.open_for(data, model, main.call("_animation_for_model", model),
		main.get("equipment_config"), send, func() -> int: return 4)
	await settle()
	var controls := editor._workspace
	for key: String in ["PreviewGround", "OldcraftStage"]:
		var stand := editor._stage.get_node(key) as Node3D
		var offset := stand.position - editor._actor.position
		check(Vector2(offset.x, offset.z).length() < 0.0001, key + " is centered on the player")
	var layers := editor._preview_controls.layers
	layers.get_popup().id_pressed.emit(layers.ONLY_BACK)
	await settle()
	check(editor._actor._equipment_visuals == {2: before.equipment_visuals[2]}
		and data == before and requests.is_empty(), "A cape-only preview also leaves the live player untouched")
	layers.get_popup().id_pressed.emit(layers.ALL)
	await click(controls._tabs.Saved)
	await click(controls._slots._rows.get_node("Look1/Try"))
	check(HISTORY.snapshot(0, editor._values()) == saved, "A created look also works in the dressing room")
	await click(editor._preview_controls.pause)
	var preview := editor._actor
	var held := controls._compare
	pointer(held.get_global_rect().get_center(), true, held)
	await settle()
	check(editor._preview_controls._original.visible and editor._actor._appearance.pants == 11
		and HISTORY.snapshot(0, editor._values()) == saved and data == before and requests.is_empty(),
		"Dressing room comparison uses the current player's appearance without sending it")
	pointer(held.get_global_rect().get_center(), false, held)
	await settle()
	check(not editor._preview_controls._original.visible and HISTORY.snapshot(0, editor._actor._appearance) == saved,
		"Dressing room comparison ends on release")
	check(editor._actor == preview and editor._preview_controls.pause.button_pressed,
		"The dressing room stays paused while comparing hairstyles")
	await click(controls._undo)
	check(editor._values().pants == 11, "Undo restores a legacy dye byte")
	await click(controls._redo)
	check(requests.is_empty() and data == before, "Previewing never sends or changes the live player")
	editor._apply()
	check(requests.size() == 1 and requests[0].begins_with("#appearance ") and not "test-only" in requests[0],
		"Only explicit Apply calls the sender")
	editor._close()
	await settle()
	check(editor._actor == null and editor._viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED,
		"Closing releases the actor and pauses the viewport")
	editor.queue_free()


func run() -> void:
	var state := root.get_node("AppState")
	network = root.get_node("Network")
	var previous: String = state.get("connection_state")
	var protocol: int = network.call("appearance_protocol_version")
	state.set("connection_state", "connected")
	network.call("_set_appearance_protocol", 4)
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await settle()
	main.set("map_registry", {})
	flow = main.get("creation_base_flow")
	_scene_viewport_budget = main.find_children("*", "SubViewport", true, false).size()
	main.call("_on_new_character_pressed")
	await settle()
	await choose("human_03")
	workspace = main.get("creation_workspace")
	stage = main.get("creation_stage")
	folder = "user://test_appearance_workspace_%d" % OS.get_process_id()
	workspace.history._folder = folder
	for size: Vector2i in [Vector2i(800, 600), Vector2i(920, 620), Vector2i(960, 640), Vector2i(1920, 1080), Vector2i(1280, 720)]:
		await size_check(size)
	await expressions()
	await edits()
	await finish()
	await motion()
	main.get_node("%CreationPanel").hide()
	await settle()
	await dressing()
	workspace.history.forget(0, 0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	main.queue_free()
	await settle()
	state.set("connection_state", previous)
	network.call("_set_appearance_protocol", protocol)
	RLHeadLibrary.cancel_warm()
	while RLHeadLibrary.warming():
		await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	RLHeadLibrary.clear()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	await settle()
	print("Appearance workspace: %d checks, %d failures" % [checks, failures.size()])
	quit.call_deferred(0 if failures.is_empty() else 1)
