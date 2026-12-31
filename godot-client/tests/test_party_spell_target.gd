extends SceneTree
## Drive actual HUD mouse routing, including roster rebuilds and the detailed
## local-player card. Only the outgoing spell request is substituted.
var app: Node
var main: Control
var windows: Control
var aim: Control
var workspace: Control
var requests: Array[Dictionary] = []
var failures := 0
var checks := 0

func _init() -> void:
	_run.call_deferred()

func _settle() -> void:
	for i: int in 6:
		await process_frame

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _member(nickname: String, home := "landfall") -> Dictionary:
	return {"name":nickname, "online":true, "map_id":home,
		"health":43, "max_health":100, "ether":12, "max_ether":30}

func _actor(nickname: String, kind := 1) -> Dictionary:
	return {"name":nickname, "kind":kind, "map":"landfall", "health":43, "max_health":100}

func _part(index: int, path: String) -> Control:
	return windows.party_rows.get_child(index).get_node(path)

func _click(surface: Control, button := MOUSE_BUTTON_LEFT) -> void:
	_check(surface.is_visible_in_tree() and surface.size.x > 0 and surface.size.y > 0,
		"Active click surface " + str(surface.get_path()))
	var point := surface.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = button
		event.pressed = down
		root.push_input(event, true)

func _cast(surface: Control, actor: int, spell := 1) -> void:
	aim.begin(spell, 2)
	requests.clear()
	_click(surface)
	_check(requests == [{"op":"cast", "id":spell, "power":2, "target_id":actor}],
		"One cast to %d via %s, got %s" % [actor, surface.name, requests])
	_check(aim.pending.is_empty() and app.selected_actor_id == actor and app.pending_spell_target.is_empty(),
		"A cast selects the recipient and finishes aiming")
	_click(surface)
	_check(requests.size() == 1, "Double clicking never submits a second cast")

func _summon_healing() -> void:
	var bar: Control = main.companion_bar
	var first := {"id":92, "species":"river_otter", "name":"Otter", "nickname":"Pip", "ability":"Splash",
		"order":"assist", "guard":"you", "here":true, "rank":0, "hp":10, "maximum":22,
		"life":200, "ready":0, "decay":1.47}
	var second := first.merged({"id":93, "nickname":"Dot"}, true)
	for pet: Dictionary in [first, second]:
		app.actors[pet.id] = _actor("Otter", ReplicatedActor3D.CREATURE_ACTOR_KIND)
		app.actors[pet.id].name_colour = ReplicatedActor3D.SUMMON_NAME_COLOUR
	app.companions = {"active":[first], "received_msec":Time.get_ticks_msec()}
	bar._dropped = Vector2(570, 190)
	bar._refresh()
	await _settle()
	_cast(bar._solo, 92)
	_check(bar._solo.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Casting restores header dragging")
	app.companions.active.append(second)
	bar._refresh()
	await _settle()
	var right: Button = bar._portraits.get_child(1)
	aim.begin(1, 2)
	_check(right.tooltip_text.is_empty(), "The heal prompt replaces order tooltips")
	requests.clear()
	_click(right)
	_check(requests == [{"op":"cast", "id":1, "power":2, "target_id":93}]
		and bar.selection == 92 and not right.button_pressed and not right.tooltip_text.is_empty(),
		"Heal the other otter without changing orders")
	_click(right)
	_check(bar.selection == 93 and right.button_pressed, "An unarmed click still selects the summon")
	_click(right)
	aim.begin(1, 2)
	requests.clear()
	second.here = false
	_click(right)
	second.here = true
	app.actors[93].health = 0
	_click(right)
	app.actors[93] = _actor("Otter", 2)
	_click(right)
	_check(requests.is_empty() and not aim.pending.is_empty() and bar._all.button_pressed,
		"Away, dead and replaced summons keep aim and All orders")
	_click(right, MOUSE_BUTTON_RIGHT)
	_check(requests == [{"op":"cancel"}] and aim.pending.is_empty(), "Right-click cancels over a summon")
	app.companions.clear()
	bar._refresh()
	app.actors.erase(92)
	app.actors.erase(93)

func _run() -> void:
	create_timer(60).timeout.connect(func() -> void: quit(99))
	var network := root.get_node("Network")
	network.block_for_hud_preview()
	network.set_script(load("res://tests/fixtures/viewport_actions_network.gd"))
	network.block_for_hud_preview()
	app = root.get_node("AppState")
	root.size = Vector2i(1280, 840)
	var folder := "res://test-artifacts/party-spell-target"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var settings := folder.path_join("settings.cfg")
	ConfigFile.new().save(settings)
	main = load("res://src/app/main.tscn").instantiate()
	main.get_node("GameView/ChatWindow").preferences_path = settings
	root.add_child(main)
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	root.content_scale_factor = 1.0
	await _settle()
	windows = main.extension_windows
	windows.preferences_path = settings
	workspace = main.hud_workspace
	aim = main.magic_selection
	aim.request_sender = func(data: Dictionary) -> Error:
		requests.append(data.duplicate(true))
		return OK
	app.authenticated = true
	app.current_map = "landfall"
	app.local_actor_id = 17
	var leader := _member("Jun")
	leader.merge({"is_self":true, "leader":true})
	var ally := _member("Mira")
	var offline := _member("Nico")
	offline.online = false
	var bot := _member("Mage 2 (Bot)")
	bot.is_bot = true
	app.actors = {17:_actor("Jun"), 21:_actor("MIRA", 4), 22:_actor("Mira", 2),
		23:_actor("Mage 2"), 24:_actor("Enid"), 25:_actor("Nico")}
	app.actors[23].guild_tag = "(Bot)"
	app.party = {"in_party":true, "members":[leader, ally, bot, offline, _member("Enid", "landfall_town")]}
	app.state_changed.emit(&"party")
	workspace.choose_preset("classic", true)
	var config: Dictionary = workspace.model.working.parts.party
	config.merge({"enabled":true, "show_self":true, "show_player_details":false,
		"dock_target":"none", "edge_dock":"none", "anchor":"top_left", "offset":Vector2(30, 85),
		"compact":false, "scale":1.2, "dimensions":Vector2(272, 360)}, true)
	workspace.apply_layout()
	windows._party_numbers = false
	windows._sync_party(true)
	await _settle()
	_click(_part(1, "Portrait"))
	_check(requests.is_empty() and app.selected_actor_id == -1, "Ordinary clicks do not cast or select")
	var ordinary_tooltip: String = windows.party_rows.get_child(1).tooltip_text
	aim.begin(1, 2)
	await _settle()
	_check(windows._party_spell_hover == windows.party_rows.get_child(1)
		and aim._hint.text.contains("Mira"), "Arming over a member highlights and names the recipient")
	_check(MouseCursors.choose(main._cursor_context()) == MouseCursors.WAND, "The roster uses the spell cursor")
	_check(windows.party_rows.get_child(1).tooltip_text.is_empty(), "Hover replaces the ordinary details tooltip")
	var panel: Rect2 = windows.party_panel.get_global_rect()
	aim._position_hint(panel.get_center())
	_check(aim._hint.get_global_rect().position.x > panel.end.x, "Hint clears the left-docked roster")
	var start: Vector2 = windows.party_panel.global_position
	windows.party_panel.global_position.x = root.get_visible_rect().size.x - panel.size.x - 24
	panel = windows.party_panel.get_global_rect()
	aim._position_hint(panel.get_center())
	_check(aim._hint.get_global_rect().end.x < panel.position.x, "Hint clears the right-docked roster")
	windows.party_panel.global_position = start
	_click(_part(1, "Vitals/Health"))
	await _settle()
	_check(windows.party_rows.get_child(1).tooltip_text == ordinary_tooltip, "Restore the member details after casting")
	_check(not is_instance_valid(windows._party_spell_hover), "Finishing the selection clears the hover")
	for path: String in ["Portrait", "Vitals/Identity/Name", "Vitals/Health", "Vitals/Ether"]:
		_cast(_part(1, path), 21)
	_cast(_part(0, "Portrait"), 17, 27)
	_cast(_part(2, "Vitals/Health"), 23, 24)
	aim.begin(1, 2)
	requests.clear()
	_click(_part(2, "RemoveBot"))
	_check(requests.is_empty() and not aim.pending.is_empty(), "Bot controls never double as cast targets")
	await _settle()
	_check(not is_instance_valid(windows._party_spell_hover), "Bot button has no spell highlight")
	_click(_part(3, "Vitals/Health"))
	_check(requests.is_empty() and aim._recipient_prompt().contains("offline"), "Offline rows explain and keep aiming")
	_click(_part(4, "Portrait"))
	_check(requests.is_empty() and aim._recipient_prompt().contains("unavailable"), "Wrong-map rows keep aiming")
	app.actors[21].map_handle = 9
	app.actors[21].map = "landfall_town"
	_click(_part(1, "Portrait"))
	_check(requests.is_empty(), "A visible neighbour on another map cannot receive the cast")
	app.actors[21].erase("map_handle")
	app.actors[21].map = "landfall"
	app.actors[26] = _actor("Mira")
	_click(_part(1, "Portrait"))
	_check(requests.is_empty(), "Ambiguous players never target the first match")
	app.actors.erase(26)
	app.actors.erase(21)
	_click(_part(1, "Portrait"))
	_check(requests.is_empty(), "A same-name NPC cannot replace a missing player")
	app.actors[61] = _actor("Mira")
	app.actors[61].health = 0
	await _settle()
	app.party.members = [leader, bot, ally]
	app.state_changed.emit(&"party")
	windows._on_party_option(0)
	await _settle()
	_click(_part(2, "Vitals/HealthNumber"))
	_check(requests == [{"op":"cast", "id":1, "power":2, "target_id":61}],
		"Heal follows the refreshed roster and actor ID, including a downed player")
	aim.begin(27, 2)
	requests.clear()
	_click(_part(2, "Vitals/EtherNumber"))
	_check(requests.is_empty() and not aim.pending.is_empty(), "Shield cannot revive a downed ally")
	app.actors[61].health = 30
	_click(_part(2, "Vitals/EtherNumber"))
	_check(requests.size() == 1 and requests[0].target_id == 61, "Retry with an eligible ally")
	aim.begin(4, 1)
	requests.clear()
	_click(_part(2, "Portrait"))
	_check(requests.is_empty() and not aim.pending.is_empty(), "A party click cannot poison an ally")
	_click(_part(2, "Portrait"), MOUSE_BUTTON_RIGHT)
	_check(requests == [{"op":"cancel"}] and aim.pending.is_empty(), "Right click cancels aiming")
	aim.begin(5, 1)
	requests.clear()
	_click(_part(2, "Portrait"))
	_check(requests.is_empty() and app.pending_spell_target == "location", "Location spells still need terrain")
	aim.cancel(false)
	config.show_player_details = true
	workspace.apply_layout()
	await _settle()
	_cast(workspace.party_summary, 17)
	# Quest crew rows carry the campaign ID. The name can also be in the party.
	app.actors[95] = _actor("Mira", 2)
	app.actors[95].health = 0
	app.campaign = {"kind":"contracts", "active":true, "map":"landfall", "contracts":{"encounter":{
		"workers":[{"name":"Mira", "actor_id":95, "health":0, "max_health":50, "downed":true}]}}}
	config.show_player_details = false
	config.compact = true
	workspace.apply_layout()
	windows._sync_party(true)
	await _settle()
	_cast(_part(3, "Portrait"), 95)
	app.campaign = {}
	windows._sync_party(true)
	await _settle()
	await _summon_healing()
	# Let the native cast lifecycle and encoder run all the way to send_frame.
	aim.request_sender = Callable()
	aim.begin(1, 3)
	network.frames.clear()
	var bar := _part(2, "Vitals/HealthNumber")
	_click(bar)
	_click(bar)
	var casts: Array = []
	for frame: PackedByteArray in network.frames:
		if frame[0] == 202:
			casts.append(JSON.parse_string(frame.slice(3).get_string_from_utf8()))
	_check(casts.size() == 1 and casts[0].op == "cast" and int(casts[0].id) == 1
		and int(casts[0].power) == 3 and int(casts[0].target_id) == 61, "One ordinary targeted spell reaches the wire")
	_check(aim.active_target_cast.get("target_id") == 61, "Approach stays active after a second click")
	aim._receive({"kind":"target_cast", "actor_id":17, "id":1, "phase":"finished"})
	_check(aim.active_target_cast.is_empty(), "Server completion clears the cast")
	main.free()
	await process_frame
	print("Party spell targeting: ", checks - failures, "/", checks)
	quit(failures)
