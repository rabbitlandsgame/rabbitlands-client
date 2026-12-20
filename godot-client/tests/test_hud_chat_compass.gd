extends SceneTree
## Real keyboard/mouse routing; capture protocol frames without opening a socket.
const SETTINGS_PATH := "res://test-artifacts/hud-chat-compass/settings.cfg"
var main: Control
var network: Node
var state: Node
var checks := 0
var failures := 0

func _init() -> void:
	call_deferred("run")

func expect(value: bool, label: String) -> void:
	checks += 1
	if value: print("PASS: ", label)
	else:
		failures += 1
		push_error(label)

func frames(count := 5) -> void:
	for index: int in count: await process_frame

func has_chat_frame(workspace: Control, surface: Control) -> bool:
	var inverse: Transform2D = main.game_view.get_global_transform().affine_inverse()
	var rect: Rect2 = inverse * surface.get_global_rect()
	for panel: Dictionary in workspace.frame_overlay.panels:
		if (panel.rect as Rect2).is_equal_approx(rect): return true
	return false

func press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	if code == KEY_SPACE:
		event.unicode = 32
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)
	await frames()

func click(control: Control, shift := false, ctrl := false) -> void:
	var point := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)
	await frames()

func run() -> void:
	create_timer(90).timeout.connect(func() -> void: quit(99))
	network = root.get_node("Network")
	network.set_script(load("res://tests/fixtures/minimap_drag_network_probe.gd"))
	network.block_for_hud_preview()
	state = root.get_node("AppState")
	root.size = Vector2i(1440, 900)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SETTINGS_PATH.get_base_dir()))
	ConfigFile.new().save(SETTINGS_PATH)
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	main.get_node("GameView/ChatWindow").preferences_path = SETTINGS_PATH
	root.add_child(main)
	await frames()
	InputMap.load_from_project_settings()
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	var workspace: Control = main.hud_workspace
	var chat: Control = main.chat_hud
	for id: String in ["heritage", "classic", "modular", "adventure", "minimal"]:
		workspace.choose_preset(id, true)
		main._on_client_setting_changed("Chat", "chat_combined", false)
		# Every preset also supports custom chat borders, even its floating designs.
		for key: String in ["chat", "system_chat"]:
			workspace.change_part(key, "enabled", true)
			workspace.change_part(key, "show_border", true)
		await frames()
		for key: String in ["chat", "system_chat"]:
			var surface: Control = workspace.parts[key]
			expect(surface.visible and has_chat_frame(workspace, surface), id + ": visible " + key + " has its border")
			surface.get_node("Frame/Layout/Header/Close").pressed.emit()
			await frames()
			expect(not surface.visible and not has_chat_frame(workspace, surface), id + ": closing " + key + " removes its border")
			surface.set_option("visible", true)
			await frames()
			expect(surface.visible and has_chat_frame(workspace, surface), id + ": reopening " + key + " restores its border")
		main._on_client_setting_changed("Chat", "chat_combined", true)
		await frames()
		expect(not main.system_chat_hud.visible and not has_chat_frame(workspace, main.system_chat_hud),
			id + ": combined feeds remove the hidden System border")
		main._on_client_setting_changed("Chat", "chat_combined", false)
		await frames()
		expect(main.system_chat_hud.visible and has_chat_frame(workspace, main.system_chat_hud),
			id + ": separate feeds restore the System border")
		workspace.change_part("chat", "enabled", false)
		chat.input.text = ""
		chat.dismiss()
		root.gui_release_focus()
		await frames()
		expect(not chat.visible, id + ": chat can start disabled")
		await press(KEY_T)
		expect(chat.is_visible_in_tree() and chat.input.has_focus(), id + ": T opens and focuses disabled chat")
		expect(has_chat_frame(workspace, chat), id + ": temporary chat restores its border")
		expect(not workspace.model.working.parts.chat.enabled and not chat.options.visible,
			id + ": temporary typing keeps the hidden HUD preference")
		chat.set_destination("pm:Mira")
		chat.input.text = "unfinished private draft"
		main._hide_chat_input()
		await frames()
		await press(KEY_T)
		expect(chat.input.text == "unfinished private draft" and chat.destination_key == "pm:Mira"
			and chat.is_visible_in_tree() and chat.input.has_focus(), id + ": reopening retains draft and recipient")
		chat.input.text = ""
		main._hide_chat_input()
		await frames()
		expect(not chat.visible, id + ": finishing empty temporary chat restores hidden state")
		expect(not has_chat_frame(workspace, chat), id + ": finishing temporary chat removes its border")
	# Existing players have a keys.ini listing the old default on disk.
	var keys := preload("res://src/ui/key_bindings.gd")
	var path := SETTINGS_PATH.get_base_dir().path_join("keys.ini")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("#KEYS_VERSION = 3\n#K_CHAT_FOCUS = T\n")
	file.close()
	keys.load_file(["chat_focus"], path)
	expect("#K_CHAT_FOCUS = T, ENTER, SPACE" in FileAccess.get_file_as_string(path), "old chat default gains both shortcuts")
	chat.set_destination("local")
	network.outgoing.clear()
	await press(KEY_SPACE)
	expect(chat.visible and chat.input.has_focus() and chat.input.text.is_empty(), "Space opens hidden chat without inserting a space")
	chat.input.text = "hello"
	chat.input.caret_column = 5
	await press(KEY_SPACE)
	expect(chat.input.text == "hello ", "Space types normally while composing")
	chat.input.insert_text_at_caret("world")
	await press(KEY_ENTER)
	expect(network.outgoing == [EloriaProtocol.chat("hello world")] and not chat.visible, "Enter sends once and restores hidden chat")
	await press(KEY_ENTER)
	expect(chat.visible and chat.input.has_focus() and chat.input.text.is_empty(), "Enter reopens hidden chat")
	await press(KEY_ESCAPE)
	# A custom binding from the same version must replace all defaults.
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string("#KEYS_VERSION = 3\n#K_CHAT_FOCUS = F6\n")
	file.close()
	keys.load_file(["chat_focus"], path)
	await press(KEY_ENTER)
	await press(KEY_SPACE)
	expect(not chat.visible, "custom binding keeps Enter and Space unbound from chat")
	await press(KEY_F6)
	expect(chat.visible and chat.input.has_focus(), "custom chat hotkey also reopens disabled chat")
	chat.dismiss()
	InputMap.load_from_project_settings()
	var actor := Node3D.new()
	root.add_child(actor)
	actor.position = main.adapter.tile_center(130, 214)
	state.local_actor_id = 99
	main.actor_nodes[99] = actor
	main._current_map_display_name = "Landfall"
	state.active_channels.assign([42, 0, 0])
	state.active_channel_index = 0
	for id: String in ["heritage", "classic", "modular", "adventure", "minimal"]:
		workspace.choose_preset(id, true)
		if id in ["modular", "adventure"]: workspace.change_part("compass", "enabled", true)
		root.gui_release_focus()
		await frames()
		var compass: Control = workspace.modern_compass
		network.outgoing.clear()
		var before: int = state.chat_lines.size()
		await click(compass)
		expect(network.outgoing.is_empty() and state.chat_lines.size() == before + 1
			and str(state.chat_lines.back().text) == "My Position: Landfall (130, 214)",
			id + ": actual compass click prints coordinates locally")
		chat.set_destination("channel:42")
		await click(compass, true)
		expect(network.outgoing.size() == 1 and network.outgoing[0] == EloriaProtocol.chat("@@42 My Position: Landfall (130, 214)"),
			id + ": Shift-click shares to the selected channel")
	# Other chat destinations, including PMs, must use the normal composer routing.
	for destination: String in ["local", "party", "guild", "pm:Mira"]:
		chat.set_destination(destination)
		chat.input.text = "draft stays here"
		network.outgoing.clear()
		await click(workspace.modern_compass, true)
		var message := "My Position: Landfall (130, 214)"
		var expected: PackedByteArray
		match destination:
			"party": expected = EloriaProtocol.chat("#p " + message)
			"guild": expected = EloriaProtocol.chat("#gm " + message)
			"pm:Mira": expected = EloriaProtocol.private_message("Mira " + message)
			_: expected = EloriaProtocol.chat(message)
		expect(network.outgoing.size() == 1 and network.outgoing[0] == expected
			and chat.input.text == "draft stays here" and chat.destination_key == destination,
			"Shift-click routes to " + destination + " without changing the draft")
	chat.set_destination("private")
	network.outgoing.clear()
	await click(workspace.modern_compass, true)
	expect(network.outgoing.is_empty(), "unspecified private recipient cannot receive coordinates")
	chat.set_destination("channel:99")
	await click(workspace.modern_compass, true)
	expect(network.outgoing.is_empty(), "unjoined channel cannot receive coordinates")
	await click(workspace.modern_compass, false, true)
	expect(network.outgoing.size() == 1 and network.outgoing[0] == EloriaProtocol.chat("@My Position: Landfall (130, 214)"),
		"Ctrl-click retains the legacy active numeric channel shortcut")
	network.outgoing.clear()
	main.actor_nodes.erase(99)
	await click(workspace.modern_compass, true)
	expect(network.outgoing.is_empty() and str(state.chat_lines.back().text).contains("not available"),
		"missing player position reports locally without sharing invalid coordinates")
	main.actor_nodes[99] = actor
	chat.set_destination("party")
	network.result = ERR_CONNECTION_ERROR
	await click(workspace.modern_compass, true)
	expect(str(state.chat_lines.back().text).begins_with("Could not share your position"),
		"sharing failures are shown locally")
	network.result = OK
	network.outgoing.clear()
	workspace.choose_preset("heritage", true)
	state.game_minute = 150
	state.game_minute_anchor_msec = 0
	main._update_legacy_clock_and_compass()
	await frames()
	expect(is_equal_approx(workspace.clock_art._angle, deg_to_rad(150)) and main.clock_text.text.begins_with("2:30"),
		"brass dial and digital readout follow the synchronized six-hour game day")
	await click(main.clock_face)
	expect(network.outgoing.size() == 2 and network.outgoing[0] == EloriaProtocol.get_date()
		and network.outgoing[1] == EloriaProtocol.get_time(), "brass clock retains click-to-request server date and time")
	network.outgoing.clear()
	workspace.open_editor()
	workspace.panel.position = Vector2(20, 300)
	await click(workspace.modern_compass, true)
	expect(network.outgoing.is_empty(), "HUD editing never shares coordinates")
	workspace.cancel_edit()
	workspace.choose_preset("current", true)
	await frames()
	expect(workspace.clock_art.visible and main.clock_face.self_modulate.a == 0 and not main.clock_hand.visible,
		"retired current selection retains the modern synchronized Classic dial")
	main.actor_nodes.erase(99)
	actor.queue_free()
	main.queue_free()
	await frames(2)
	print("HUD chat/compass: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
