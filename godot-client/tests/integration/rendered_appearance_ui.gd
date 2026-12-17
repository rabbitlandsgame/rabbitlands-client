extends SceneTree
## Capture the same controls in character creation and the dressing room.
## Includes custom colors, palette-only servers, and fallback notices.
## Run once per renderer with a display (Forward+ and gl_compatibility).
##   --path . --audio-driver Dummy --resolution 1280x720 \
##   --script res://tests/integration/rendered_appearance_ui.gd -- --offline-hud-preview --out=<dir>
## Writes <dir>/<renderer>/NN-<state>.png (whole window) and a form-column
## crop of each, plus states.json describing what each frame shows.


const EDITOR = preload("res://src/ui/appearance_editor.gd")
var main: Control
var network: Node
var out_dir := ""
var states: Array = []
var failures := 0

func _init() -> void:
	call_deferred("run")

func _arg(name: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--%s=" % name):
			return argument.get_slice("=", 1)
	return fallback

func expect(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)

func run() -> void:
	if DisplayServer.get_name() == "headless":
		print("RENDERED_APPEARANCE_UI: needs a display")
		quit(2)
		return
	var renderer := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	if RenderingServer.get_current_rendering_method() != "":
		renderer = RenderingServer.get_current_rendering_method()
	out_dir = _arg("out", OS.get_environment("ELORIA_ARTIFACT_DIR")).path_join(renderer)
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1280, 720)
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(main)
	await process_frame
	network = root.get_node("Network")
	main.get_node("%LoginPanel").hide()
	main.get_node("%CreationPanel").show()
	await settle(8)
	var scroll := main.get_node("CreationPanel/Columns/FormPanel/Form/CreationFieldsScroll") as ScrollContainer
	var panel = main.get("creation_colours")
	var form = main.get("portrait_form")
	var workspace = main.get("creation_workspace")
	workspace.choose("Body")
	var grid := scroll.get_node("CreationFields/AppearanceGrid") as Control
	await scroll_to(scroll, grid)
	await shot("01-creation-v1", "The Body tab shows palette options for older servers.")
	network.call("_set_appearance_protocol", 3)
	await scroll_to(scroll, panel)
	await shot("02-creation-v3", "Skin tone, undertone and the Eloria palette appear on the Body tab.")
	workspace.choose("Saved")
	for button: Node in form.find_children("*", "Button", true, false):
		if (button as Button).text == "Rowan":
			(button as Button).pressed.emit()
	workspace.choose("Body")
	await settle(6)
	await scroll_to(scroll, panel)
	await shot("03-rowan-preset", "Rowan’s preset changes skin tone to 38 and undertone to 90.")
	workspace.choose("Hair")
	workspace.show_page("Color")
	panel.choices.hair.set_open(true)
	panel.choices.hair.color_picker.color_changed.emit(Color.from_ok_hsl(0.13, 0.30, 0.90))
	panel.choices.hair.call("_show_decoded")
	main.call("_refresh_creation_preview")
	await settle(6)
	await scroll_to(scroll, panel.choices.hair)
	expect(panel.choices.hair.reach_notice.visible, "a very light hair shows the reach notice")
	await shot("04-hair-wheel", "A pale blond swatch shows the lightest shade this hairstyle supports.")
	workspace.choose("Face")
	workspace.show_page("Eyes")
	panel.choices.eyes.set_open(true)
	panel.choices.eyes.color_picker.color_changed.emit(Color.from_ok_hsl(0.52, 0.55, 0.88))
	panel.choices.eyes.call("_show_decoded")
	main.call("_refresh_creation_preview")
	await settle(10)
	await scroll_to(scroll, panel.choices.eyes)
	expect(bool(main.get("creation_face_focus")), "the eye wheel frames the face")
	await shot("05-eye-wheel", "The camera moves in to show the new eye color and the wheel marks its lightness limits.")
	workspace.choose("Outfit")
	panel.choices.eyes.set_open(false)
	var skin: Color = panel.skin_slider.colour()
	panel.choices.shirt.set_open(true)
	panel.choices.shirt.color_picker.color_changed.emit(Color.from_ok_hsl(skin.ok_hsl_h, skin.ok_hsl_s, skin.ok_hsl_l))
	panel.choices.shirt.call("_show_decoded")
	main.call("_refresh_creation_preview")
	await settle(6)
	await scroll_to(scroll, panel.choices.shirt)
	expect(panel.choices.shirt.limit_notice.visible, "a shirt like the skin shows the contrast notice")
	await shot("06-shirt-contrast", "The shirt dye adjusts to keep it distinct from the skin.")
	workspace.choose("Hair")
	workspace.show_page("Grooming")
	panel.choices.shirt.set_open(false)
	form.finish_slider.value = 62
	await settle(4)
	await scroll_to(scroll, form.finish_row)
	await shot("07-finish-slider", "The hair finish slider sits between the named presets.")
	workspace.choose("Face")
	workspace.show_page("Details")
	(form.detail_controls.eyelid as HSlider).value = 30
	var freckles: Dictionary = form.detail_controls.freckles
	(freckles.auto as CheckBox).button_pressed = false
	(freckles.slider as HSlider).value = 61
	await settle(4)
	await scroll_to(scroll, form.detail_box)
	await shot("08-face-detail", "The Details tab shows a manual setting for freckles.")
	workspace.choose("Hair")
	workspace.show_page("Grooming")
	await scroll_to(scroll, form.detail_controls.hair_module)
	await shot("09-face-detail-end", "Grooming shows the high-detail hairstyle with its graphics hint.")
	network.call("_set_appearance_protocol", 2)
	workspace.choose("Body")
	await settle(4)
	await scroll_to(scroll, panel.notice)
	expect(panel.notice.is_visible_in_tree(), "Version 2 shows how to convert custom colors")
	await shot("10-version2-colours", "Version 2 offers to use the nearest palette colors.")
	workspace.choose("Hair")
	workspace.show_page("Grooming")
	await scroll_to(scroll, form.finish_notice)
	expect(form.finish_notice.is_visible_in_tree() and form.detail_notice.is_visible_in_tree(), "version 2 shows the finish and detail notices")
	await shot("11-version2-face", "Version 2 offers the nearest finish and a reset for unsupported details.")
	network.call("_set_appearance_protocol", 3)
	main.get_node("%CreationPanel").hide()
	await dressing_room()
	network.call("_set_appearance_protocol", 1)
	var file := FileAccess.open(out_dir.path_join("states.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(states, "  "))
	file.close()
	main.queue_free()
	await process_frame
	RLHeadLibrary.cancel_warm()
	while RLHeadLibrary.warming():
		await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	RLHeadLibrary.clear()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	print("RENDERED_APPEARANCE_UI_DONE %s %d frames, %d failures" % [renderer, states.size(), failures])
	quit.call_deferred(1 if failures else 0)

func dressing_room() -> void:
	var editor = EDITOR.new()
	# In game the dressing room sits under Main and takes its theme.
	main.add_child(editor)
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	var animations: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animations/luminous.json"))
	var look := PortraitCustomization.normalized({"hair_detail": 2, "hair_length": 70, "hair_volume": 72})
	look.merge({"skin": 1, "hair": AppearanceVariants.pack_hair(3, 14), "eyes": 1, "shirt": 0, "pants": 0, "boots": 0,
		"skin_tone": 10, "skin_undertone": 51, "hair_hue": 25, "hair_sat": 86, "hair_light": 39}, true)
	var version := func() -> int: return 3
	editor.open_for({"actor_id": 0, "actor_type": 0, "x": 0, "y": 0, "rotation": 0, "name": "", "kind": 1,
		"appearance": look}, registry.models["luminous_female"], animations, equipment,
		func(_command: String) -> int: return OK, version)
	await settle(10)
	await shot("12-dressing-room", "The dressing room shows Mira’s custom skin tone and undertone.", editor)
	editor.get("_workspace").choose("Hair")
	editor.get("_workspace").show_page("Color")
	var colours = editor.get("_colours")
	colours.choices.hair.set_open(true)
	await settle(4)
	var scroll := editor.get("_workspace").get("_scroll") as ScrollContainer
	await scroll_to(scroll, colours.choices.hair)
	await shot("13-dressing-room-wheel", "The hair palette, custom color and the shade visible on this hairstyle.", editor)
	editor.call("_close")
	editor.queue_free()
	await process_frame

func settle(frames: int) -> void:
	for frame: int in frames:
		await process_frame

func scroll_to(scroll: ScrollContainer, target: Control) -> void:
	await settle(3)
	expect(is_instance_valid(target) and target.is_visible_in_tree(), "The chosen section shows its target control")
	if scroll == null or target == null:
		return
	var offset := target.get_global_rect().position.y - scroll.get_global_rect().position.y + scroll.scroll_vertical
	scroll.scroll_vertical = maxi(0, int(offset) - 12)
	await settle(3)

func shot(name: String, caption: String, focus: Control = null) -> void:
	await settle(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(out_dir.path_join(name + ".png"))
	var column := focus.get("_panel") as Control if focus != null else main.get_node("%FormPanel") as Control
	var rect := column.get_global_rect().intersection(Rect2(Vector2.ZERO, Vector2(image.get_size())))
	var crop := image.get_region(Rect2i(rect))
	crop.save_png(out_dir.path_join(name + "-form.png"))
	states.append({"name": name, "caption": caption, "size": [image.get_width(), image.get_height()]})
