extends SceneTree
## Rendered frames of the "Quest complete" banner and the fading notices in
## the production main scene, at 1280x720 and 800x600, for a person to look
## at, then one of an achievement's notices and one of the journal at 150%. The server's own packets drive them; no server is involved.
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

## One frame each of the rest of the round: an achievement with a title to
## wear, and the journal with its record strip at a 150% interface scale.
func _extras(notices: Control) -> void:
	root.size = Vector2i(1280, 720)
	await _frames(8)
	var before := [["wolf_100", 99, 100, "the Wolfsbane"], ["isle_stories_all", 12, 20, ""],
		["long_hunt_all", 9, 75, ""], ["contracts_fixture", 31, 120, ""]]
	_app.call("_on_packet", 219, _catalogue(before))
	var after := before.duplicate(true)
	after[0][1] = 100
	_app.call("_on_packet", 219, _catalogue(after))
	await create_timer(0.5).timeout
	_expect(notices.notice_texts().size() == 2, "the achievement and its title are both said")
	await _capture("notice-achievement-1280x720.png")
	notices.clear()
	_app.call("_on_packet", 224, _journal([["The Cairn Road", 2, 5], ["The Salt Road", 4, 10],
		["The Long Hunt: The Bailiff", 0, 1]]))
	root.content_scale_factor = 1.5
	await _frames(6)
	var windows: Control = _main.extension_windows
	if not windows.quest_panel.visible:
		windows.toggle_quest_journal()
	await _frames(8)
	_expect(Rect2(Vector2.ZERO, windows.get_viewport_rect().size).encloses(windows.quest_panel.get_global_rect()),
		"the journal is inside the 150% canvas")
	await _capture("journal-1280x720-150pct.png")
	windows.quest_panel.hide()
	root.content_scale_factor = 1.0
	await _frames(4)

## The achievements catalogue (219): rows of [key, progress, target, title].
func _catalogue(rows: Array) -> PackedByteArray:
	var payload := PackedByteArray([0, rows.size() & 0xff, rows.size() >> 8])
	for row: Array in rows:
		for number: int in [int(row[1]), int(row[2])]:
			payload.append_array(PackedByteArray([number & 0xff, (number >> 8) & 0xff, 0, 0]))
		payload.append(1 if int(row[1]) >= int(row[2]) else 0)
		for text: String in [str(row[0]), "Wolfsbane", "Combat", "A hundred wolves.", str(row[3])]:
			payload.append_array(text.to_utf8_buffer())
			payload.append(0)
	return payload

## The quest journal (224): rows of [title, current, target].
func _journal(rows: Array) -> PackedByteArray:
	var payload := PackedByteArray([rows.size() & 0xff, rows.size() >> 8])
	for row: Array in rows:
		payload.append_array(PackedByteArray([0, int(row[1]), 0, 0, 0, int(row[2]), 0, 0, 0]))
		for text: String in [str(row[0]), "Read the marks cut into the cairn at the second ford.", "Landfall"]:
			payload.append_array(text.to_utf8_buffer())
			payload.append(0)
	return payload

func _run() -> void:
	create_timer(150).timeout.connect(func() -> void: quit(99))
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
	await _extras(notices)
	print("rendered quest notices: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	_main.queue_free()
	await _frames(2)
	quit(_failures)
