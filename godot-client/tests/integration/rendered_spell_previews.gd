extends SceneTree
## Exercise selection through the real spellbook and inspect rendered motion.
var failures := 0
var output := ""

func _init() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func settle() -> void:
	for frame: int in 5:
		await process_frame

func run() -> void:
	output = OS.get_environment("ELORIA_ARTIFACT_DIR")
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
	root.size = Vector2i(1280, 720)
	var main := (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await settle()
	main.get_node("LoginPanel").hide()
	main.get_node("GameView").show()
	var window = main.spells_window
	window.toggle()
	window.set_filter("all", false)
	for sample: Array in [[0, "heal"], [68, "fire"], [70, "frost"], [10, "life-drain"],
		[69, "burst"], [46, "allies"], [8, "transmute"], [9, "recall"]]:
		window.call("_on_spell_pressed", sample[0])
		await settle()
		await create_timer(0.25).timeout
		await RenderingServer.frame_post_draw
		var preview = window.effect_preview
		var before: Image = preview.viewport.get_texture().get_image()
		if not output.is_empty():
			root.get_texture().get_image().save_png(output.path_join("spellbook-%s.png" % sample[1]))
		await create_timer(0.30).timeout
		await RenderingServer.frame_post_draw
		var after: Image = preview.viewport.get_texture().get_image()
		check(before.get_data() != after.get_data(), "%s preview must animate" % sample[1])
		var description: Label = window.description_label
		var info: Control = window.panel.find_child("SpellInfoScroll", true, false)
		check(info.get_global_rect().intersects(description.get_global_rect()),
			"%s description is visible immediately" % sample[1])
		var pane = window.preview_pane
		pane._expand.pressed.emit()
		var cast = preview.rigs.source
		var scope: String = preview.definition.scope
		var key: String = sample[1]
		check(preview.rigs == window.techniques_panel.preview.rigs
			and preview.stage.is_ancestor_of(cast) and preview._camera.cull_mask == 1,
			"%s borrows the book's actors and omits gameplay labels" % key)
		check(cast.current_action == SpellPresentation.action_for_effect(int(preview.definition.visual)),
			"%s starts the actual gesture" % key)
		check(preview.rigs.target.visible == (scope in ["target", "allies", "burst"]),
			"%s has the appropriate recipient" % key)
		check(preview.effects.get_child_count() == (2 if scope == "allies" else 1),
			"%s has one effect per endpoint" % key)
		var exchange := preview.effects.get_child(0) as WorldEffect3D
		check(not exchange.impact_started and (exchange.flight != null) == (scope in ["target", "burst"]),
			"%s waits for release and uses the correct delivery" % key)
		await settle()
		await RenderingServer.frame_post_draw
		var gather: Image = preview.viewport.get_texture().get_image()
		await create_timer(0.78).timeout
		await RenderingServer.frame_post_draw
		check(exchange.impact_started and gather.get_data() != preview.viewport.get_texture().get_image().get_data(),
			"%s changes from casting to impact" % key)
		if not output.is_empty():
			root.get_texture().get_image().save_png(output.path_join("spellbook-large-%s.png" % key))
		pane._back.pressed.emit()
		await settle()
		check(not cast.is_visible_in_tree() and not cast.can_process(),
			"%s thumbnail idles both borrowed actors" % key)
	window.call("_on_spell_pressed", 68)
	window.preview_pane._expand.pressed.emit()
	window.preview_pane._pause.button_pressed = true
	window.power_picker.value = 10
	await settle()
	check(not window.preview_pane._pause.button_pressed and window.effect_preview.clock > 0.0
		and window.effect_preview.power_level == 10, "a new power replays the cast at the new tier")
	await create_timer(0.75).timeout
	await RenderingServer.frame_post_draw
	if not output.is_empty():
		root.get_texture().get_image().save_png(output.path_join("spellbook-large-power-10.png"))
	window.preview_pane._back.pressed.emit()
	await settle()
	await create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	if not output.is_empty():
		root.get_texture().get_image().save_png(output.path_join("spellbook-power-10.png"))
	root.size = Vector2i(960, 600)
	await settle()
	await RenderingServer.frame_post_draw
	var bounds: Rect2 = window.get_viewport_rect()
	var rect: Rect2 = window.panel.get_global_rect()
	check(rect.position.x >= 0 and rect.position.y >= 0
		and rect.end.x <= bounds.end.x - 96
		and rect.end.y < main.get_node("GameView/Quickbar").global_position.y,
		"compact spellbook fits above the bottom HUD and beside the right rail")
	check(window.panel.get_global_rect().encloses(window.effect_preview.get_global_rect()),
		"compact preview fits within the spellbook")
	if not output.is_empty():
		root.get_texture().get_image().save_png(output.path_join("spellbook-compact.png"))
	# Small windows scale the entire canvas. Increase the UI scale to
	# exercise the short inspector and return to the normal layout.
	window.call("_on_spell_pressed", 70)
	root.size = Vector2i(1280, 720)
	root.content_scale_factor = 1.5
	await settle()
	check(window._short and not window.requirements_rows.visible and window.cast_button.text == "Cast",
		"the short inspector keeps the spell action available")
	root.content_scale_factor = 1.0
	await settle()
	check(window.requirements_rows.visible and window.knowledge_label.visible
		and window.cast_button.text == "Cast Frost Bolt", "growing the book restores unmet requirements and action text")
	window.close()
	# Let queued UI work finish before tearing down the complete HUD.
	await settle()
	main.free()
	await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("rendered spell previews: ", "PASS" if failures == 0 else "FAIL")
	quit(failures)
