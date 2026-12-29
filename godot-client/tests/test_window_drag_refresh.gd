extends SceneTree
## A HUD refresh between two mouse events must never restore the last drop.
var main: Control
var failures := 0
var checks := 0

func _init() -> void:
	run.call_deferred()

func frames(count := 3) -> void:
	for i: int in count: await process_frame

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func button(at: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	event.global_position = at
	return event

func move(at: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = at
	event.global_position = at
	return event

func check_inventory_input() -> void:
	# Exercise actual GUI capture across the screen, including frames where
	# a HUD refresh arrives and the player releases without moving again.
	var panel: Control = main.inventory_panel
	var header: Control = main.inventory_workspace.header
	var grab := header.get_global_rect().position + Vector2(60, 12)
	var offset := grab - panel.global_position
	root.push_input(button(grab, true), true)
	expect(main._inventory_dragging, "inventory header captures the press")
	for at: Vector2 in [Vector2(210, 100), Vector2(360, 180), Vector2(140, 95)]:
		root.push_input(move(at), true)
		main.hud_workspace.queue_layout()
		await frames()
		expect(panel.global_position.distance_to(at - offset) < 1, "inventory keeps its grab offset at %s" % at)
	root.push_input(button(Vector2(140, 95), false), true)
	main.inventory_workspace.queue_layout()
	await frames()
	expect(not main._inventory_dragging and panel.global_position.distance_to(Vector2(140, 95) - offset) < 1,
		"release after a refresh saves the visible position")

func check_drag(panel: Control, handle: Control, label: String, refit := Callable()) -> void:
	var start := panel.global_position
	var grab := handle.get_global_rect().get_center()
	var delta := Vector2(150 if start.x < 200 else -150, 0)
	handle.gui_input.emit(button(grab, true))
	handle.gui_input.emit(move(grab + delta))
	var held := panel.global_position
	expect(held.distance_to(start) > 20, label + " follows the pointer")
	if refit.is_valid(): refit.call()
	main.hud_workspace.queue_layout()
	await frames()
	expect(panel.global_position.distance_to(held) < 1, label + " stays put during HUD refresh %s -> %s" % [held, panel.global_position])
	handle.gui_input.emit(button(grab + delta, false))
	if refit.is_valid(): refit.call()
	main.hud_workspace.queue_layout()
	await frames()
	expect(panel.global_position.distance_to(held) < 1, label + " remembers drop %s -> %s" % [held, panel.global_position])

func check_dialog(panel: Control, refit: Callable) -> void:
	panel.show()
	refit.call()
	await frames()
	var handle: Control
	for child: Control in panel.find_children("*", "Control", true, false):
		if child.mouse_default_cursor_shape == Control.CURSOR_MOVE:
			handle = child
			break
	expect(handle != null, panel.name + " has a drag handle")
	if handle != null: await check_drag(panel, handle, panel.name, refit)
	panel.hide()

func check_edges(panel: Control, handle: Control) -> void:
	var grab := handle.get_global_rect().get_center()
	handle.gui_input.emit(button(grab, true))
	for corner: Vector2 in [Vector2(-500, -500), Vector2(5000, 5000)]:
		handle.gui_input.emit(move(corner))
		var held := panel.get_global_rect()
		main.hud_workspace.queue_layout()
		await frames()
		expect(main.game_view.get_global_rect().grow(1).encloses(held), panel.name + " stays on screen")
		expect(panel.global_position.distance_to(held.position) < 1, panel.name + " keeps the same boundary on refresh")
	handle.gui_input.emit(button(Vector2(5000, 5000), false))
	await frames()

func run() -> void:
	root.get_node("Network").block_for_hud_preview()
	root.content_scale_size = Vector2i(1912, 1264)
	root.size = Vector2i(1912, 1264)
	main = load("res://src/app/main.tscn").instantiate()
	main.get_node("GameView/ChatWindow").preferences_path = "user://drag-%d.cfg" % Time.get_ticks_usec()
	root.add_child(main)
	await frames(10)
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	var inventory: Control = main.inventory_workspace
	main.inventory_panel.show()
	await frames()
	await check_inventory_input()
	await check_edges(main.inventory_panel, inventory.header)
	for id: String in inventory.model.BUILT_INS:
		inventory.choose_preset(id, true)
		await frames()
		await check_drag(main.inventory_panel, inventory.header, id)
	var storage: Node = main.classic_storage
	storage.bank.show()
	storage._attach_inventory()
	await frames()
	await check_drag(storage.bank, inventory.header, "docked inventory", storage.layout_dock)
	storage._detach_inventory()
	storage.bank.hide()
	main.inventory_panel.hide()
	main.manufacturing_panel.show()
	var mixing: Control = main.mixing_workspace
	for id: String in mixing.model.BUILT_INS:
		mixing.choose_preset(id, true)
		await frames()
		await check_drag(main.manufacturing_panel, mixing.header, id)
	await check_edges(main.manufacturing_panel, mixing.header)
	main.manufacturing_panel.hide()
	for window: Control in [inventory.gear_window, inventory.enchanting_window, inventory.recovery_window, storage.instance_ledger]:
		# As on open, register these dialogs without requesting any server data.
		main.window_stack.register(window)
		await check_dialog(window, window._fit)
	var extensions: Control = main.extension_windows
	await check_dialog(extensions.contracts_board.panel, extensions.contracts_board._fit)
	extensions.achievements_panel.sync({})
	await check_dialog(extensions.achievements_panel, extensions.achievements_panel._fit)
	await check_dialog(main.reference_window.panel, main.reference_window._fit_reference_panel)
	await check_dialog(main.summoning_window.panel, main.summoning_window._fit)
	await check_dialog(main.companion_bar, main.companion_bar._fit)
	await check_dialog(main.leaderboards_window.panel, main.leaderboards_window._layout)
	var hud: Control = main.hud_workspace
	for key: String in ["chat", "system_chat", "party", "spells"]:
		var panel: Control = hud.parts[key]
		panel.show()
		await frames()
		var handle: Control
		match key:
			"party": handle = panel.get_node("Body/Header")
			"spells": handle = main.casting_bar.grip
			_: handle = panel._header
		await check_drag(panel, handle, key)
		await check_edges(panel, handle)
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	hud.choose_preset("modular", true)
	main.inventory_panel.show()
	inventory.choose_preset("unified", true)
	inventory.change_option("scale", 1.75)
	await frames()
	await check_drag(main.inventory_panel, inventory.header, "auto-fit")
	await check_drag(main.inventory_panel, inventory.header, "free")
	print("Window drag refresh: %d checks, %d failures" % [checks, failures])
	main.queue_free()
	await frames()
	quit(failures)
