extends SceneTree
## Rendered frames of the "Quest complete" banner and the fading notices in
## the production main scene, at 1280x720 and 800x600, for a person to look
## at. The server's own packets drive them; no server is involved.
##
## Run windowed (one GPU render at a time) with ELORIA_ARTIFACT_DIR set:
##   --audio-driver Dummy --rendering-method gl_compatibility
##   --script res://tests/integration/rendered_quest_notices.gd

var _artifacts := ""
var _failures := 0
var _main: Control
var _app: Node

func _init() -> void:
	_run.call_deferred()

func _expect(value: bool, label: String) -> void:
	if not value:
		_failures += 1
		push_error("FAIL: " + label)

func _frames(count := 4) -> void:
	for _index: int in count:
		await process_frame

func _say(text: String, channel := 0, colour := -1) -> void:
	var payload := PackedByteArray([channel])
	if colour >= 0:
		payload.append(127 + colour)
	payload.append_array(text.to_utf8_buffer())
	_app.call("_on_packet", EloriaProtocol.ServerMessage.RAW_TEXT, payload)

func _finish(quest_id: int) -> void:
	_app.call("_on_packet", EloriaProtocol.ServerMessage.QUEST_FINISHED,
		PackedByteArray([quest_id & 0xff, quest_id >> 8]))

func _capture(file_name: String) -> void:
	await _frames()
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	_expect(image != null and not image.is_empty(), file_name + " rendered")
	if image != null and not image.is_empty():
		_expect(image.save_png(_artifacts.path_join(file_name)) == OK, file_name + " saved")

func _run() -> void:
	create_timer(120).timeout.connect(func() -> void: quit(99))
	_artifacts = OS.get_environment("ELORIA_ARTIFACT_DIR")
	if _artifacts.is_empty():
		_artifacts = ProjectSettings.globalize_path("res://test-artifacts/quest-notices")
	_expect(DirAccess.make_dir_recursive_absolute(_artifacts) == OK, "artifact directory is writable")
	Engine.max_fps = 30
	root.size = Vector2i(1280, 720)
	root.get_node("Network").block_for_hud_preview()
	_app = root.get_node("AppState")
	_main = (load("res://src/app/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_main)
	# In a window main finishes its start-up over several frames.
	var deadline := Time.get_ticks_msec() + 60000
	while _main.get("quest_notices") == null and Time.get_ticks_msec() < deadline:
		await process_frame
	await _frames(6)
	(_main.get_node("%LoginPanel") as Control).hide()
	(_main.get_node("%LoginBackground") as Control).hide()
	(_main.get_node("%CreationPanel") as Control).hide()
	(_main.get_node("%GameView") as Control).show()
	var connection := _main.get_node_or_null("%ConnectionBanner") as Control
	if connection != null:
		connection.hide()
	# The HUD sandbox's Landfall arrival: a character, a party, chat and the
	# real ground under the notices, so the frames show them where they are
	# seen. Without the map (a checkout that has none) the HUD alone is shown.
	var preview: GDScript = load("res://prototypes/hud_preview_state.gd")
	preview.populate(_main, _app)
	_main._load_server_map()
	_main._sync_world()
	deadline = Time.get_ticks_msec() + 45000
	while _main.world_loader.world_root == null and Time.get_ticks_msec() < deadline:
		await process_frame
	while _main.arrival_curtain.is_showing() and Time.get_ticks_msec() < deadline:
		await process_frame
	await _frames(60)
	_main._end_arrival()
	await _frames(10)
	var notices: Control = _main.quest_notices
	notices.banner_hold = 30.0
	notices.notice_hold = 30.0
	for dimensions: Vector2i in [Vector2i(1280, 720), Vector2i(800, 600)]:
		root.size = dimensions
		await _frames(8)
		var tag := "%dx%d" % [dimensions.x, dimensions.y]
		# An isle story finished: the packet, then the reward sentence.
		_finish(40)
		_say("The Salt Road complete. Reward: 1,500 Attack experience, 250 Gold Coins, 3 Bandage, the Hardy perk.", 255, 6)
		await create_timer(0.7).timeout
		_expect(notices.banner.is_visible_in_tree() and not _main.popup_panel.visible,
			"the banner is up and no window is, at " + tag)
		_expect(root.get_visible_rect().encloses(notices.banner.get_global_rect()),
			"the banner is inside the canvas at " + tag)
		await _capture("banner-%s.png" % tag)
		notices.clear()
		await _frames(4)
		# Lines of progress: a short one and one that has to wrap.
		_say("The Salt Road: The wolves are thinned. Return to Mara Vell.", 255, 6)
		_say("The Cairn Road started. Walk the salt road east past the drowned mill, cross at the second ford "
			+ "and read the marks cut into the cairn. About 12 minutes left.", 255, 6)
		await create_timer(0.5).timeout
		_expect(notices.notice_texts().size() == 2 and not _main.popup_panel.visible,
			"two notices are up and no window is, at " + tag)
		_expect(root.get_visible_rect().encloses(notices.notices.get_global_rect()),
			"the notices are inside the canvas at " + tag)
		await _capture("notice-%s.png" % tag)
		notices.clear()
		await _frames(4)
		# A quest finished in a fight: the short banner, under the combat readout.
		_app.combat_state["active"] = true
		_app.state_changed.emit(&"combat_state")
		await _frames(6)
		_finish(41)
		_say("The Cairn Road complete. Reward: 900 Ranging experience, 120 Gold Coins, 2 Bandage, Torch.", 255, 6)
		await create_timer(0.7).timeout
		await _capture("banner-fight-%s.png" % tag)
		_app.combat_state["active"] = false
		_app.state_changed.emit(&"combat_state")
		# The readout lingers a few seconds after a fight; the next size
		# starts without it.
		_main.extension_windows.combat_panel.hide()
		notices.clear()
		await _frames(4)
	print("rendered quest notices: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	_main.queue_free()
	await _frames(2)
	quit(_failures)
