extends SceneTree
## The Quests button shares the lower dock with six resource meters.
## Check the real hit target when increasing text size wraps the menu.

var failures := 0
var checks := 0

func _init() -> void:
	_run.call_deferred()

func _wait() -> void:
	for frame in 10:
		await process_frame

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	root.size = Vector2i(1280, 720)
	root.get_node("Network").block_for_hud_preview()
	var main := (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main.set_process(false)
	root.get_node("AppState").authenticated = true
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	for panel: Control in main.window_stack._windows:
		panel.hide()
	await _wait()
	var hud: Control = main.hud_workspace
	hud.choose_preset("heritage", true)
	var meters: Control = hud._root("resources")
	var buttons: Control = hud._root("utilities")
	var quest: Button = main.get_node("%QuestButton")
	var offset: Vector2 = hud.model.working.parts.resources.dock_offset
	for factor in [1.0, 1.25, 1.5, 1.0]:
		main._ui_scale = factor
		main._apply_ui_scale()
		await _wait()
		var point := quest.get_global_rect().get_center()
		var motion := InputEventMouseMotion.new()
		motion.position = point
		motion.global_position = point
		root.push_input(motion, true)
		await process_frame
		_check(root.gui_get_hovered_control() == quest, "Quests takes the click at %s" % factor)
		_check(meters.get_global_rect().end.y <= buttons.get_global_rect().position.y + 0.1,
			"meters stay clear of both shortcut rows at %s" % factor)
		_check(hud.model.working.parts.resources.dock_offset == offset, "preserve the saved offset")
	main.queue_free()
	await _wait()
	print("Quests at large sizes: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
