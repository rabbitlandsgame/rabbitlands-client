extends SceneTree
## Exercise both the old backpack request and negotiated calls, including
## shared artwork, training targets, storage and masteries.

var failures := 0
var summoned: Array = []
var behavior_requests := 0

class OrderHost extends Control:
	var summoning_window: Control
	var full_map := Control.new()
	var chat_hud := Control.new()
	var system_chat_hud := Control.new()
	var dialogue_panel := Control.new()
	var magic_selection := {"pending":{}}
	func _ready() -> void:
		for part: Control in [full_map, chat_hud, system_chat_hud, dialogue_panel]:
			add_child(part)
			part.hide()
	func _on_summoning_button_pressed() -> void: summoning_window.toggle()
	func _has_carry() -> bool: return false

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var app_state: Node = root.get_node("/root/AppState")
	var stats: Dictionary = app_state.get("stats") as Dictionary
	var inventory: Dictionary = app_state.get("inventory") as Dictionary
	var slot_names: Dictionary = app_state.get("inventory_names") as Dictionary
	stats.clear()
	inventory.clear()
	slot_names.clear()

	var catalog := ManufacturingCatalog.new()
	catalog.configure(_json("res://data/manufacturing/recipes.json"))
	var atlas := ItemAtlas.new()
	atlas.configure(_json("res://data/items/atlases.json"))

	var window: Control = (load("res://src/ui/summoning_window.gd")
		as GDScript).new() as Control
	root.add_child(window)
	await process_frame
	window.call("configure", catalog, atlas,
		func(selection: Array[Dictionary]) -> void: summoned.append(selection),
		func() -> void: behavior_requests += 1)
	var panel: PanelContainer = window.get_node("SummoningWindow") as PanelContainer

	_expect(not panel.visible, "the summoning window starts closed")
	window.call("toggle")
	await process_frame
	_expect(panel.visible and bool(window.call("is_open")), "toggle opens it")
	var rect: Rect2 = panel.get_global_rect()
	_expect(rect.position.x >= 0.0 and rect.position.y >= 0.0
		and rect.size.x <= 840 and rect.size.y <= 510
		and rect.end.x <= 1280.0 - float(window.get("RESERVED_RIGHT_RAIL"))
		and rect.end.y <= 720.0,
		"it fits 1280x720 clear of the resource rail: %s" % rect)

	var listed: Array[int] = window.call("summon_recipes")
	var rows: Dictionary = window.get("_rows")
	var by_name := {}
	for i in listed:
		var recipe := catalog.recipe(i)
		by_name[recipe.output] = i
		_expect(int(recipe.outputImageId) < 0 and recipe.skill == "summoning", "no stones in the creature roster")
		_expect(rows[i].icon is AtlasTexture, "portrait for " + str(recipe.output))
	_expect(rows.size() == 50 and listed.size() == rows.size(), "one row per species")
	var otter: int = by_name["Otter"]
	var stag: int = by_name["Crown Stag"]
	var tortoise: int = by_name["Crystalback Tortoise"]
	var stock_ids: Array[int] = [otter, stag, tortoise]
	_expect(window.call_button.disabled, "no call before supplies")
	stats.merge({"summoning": 0, "animal_nexus": 0, "food": 10, "ether": 5}, true)
	var slots := _stock(inventory, slot_names, catalog, stock_ids)
	window.sync()
	_expect(not window.call_button.disabled, "starter supplies enable Otter")
	_expect(window.training_target("Otter") == window.call_button, "lesson leads to the action")
	window.call_button.pressed.emit()
	_expect(summoned.size() == 1 and summoned[0].size() == 3, "legacy click sends the complete selection")
	_expect(summoned[0][1] == {"slot":slots.Reed, "quantity":2}, "spends two reed")
	window._pending = false
	window._timer.stop()
	app_state.combat_state["active"] = true
	window.sync()
	_expect(window.call_button.disabled and not window.behavior_button.disabled, "orders remain available in combat")
	app_state.combat_state["active"] = false
	window.behavior_button.pressed.emit()
	_expect(behavior_requests == 1, "advanced behavior remains available at level zero")
	stats.merge({"summoning": 19, "ether": 40}, true)
	rows[tortoise].pressed.emit()
	_expect(window.call_button.disabled and "Nexus" in window.blocking_reasons(tortoise)[0], "Animal Nexus remains mandatory")
	stats.animal_nexus = 2
	window.sync()
	_expect(not window.call_button.disabled and ManufacturingCatalog.success_percent(catalog.recipe(tortoise), 19) == 35, "native level 24 is recommended")
	var book = load("res://src/ui/companion_book.gd")
	_expect(book.eligibility(catalog.recipe(tortoise), true).has("Reach Summoning 24 to use this stone"),
		"trading a stone cannot skip the species level")
	stats.summoning = 7
	window.sync()
	_expect(window.call_button.disabled, "zero chance blocks a request")
	stats.summoning = 30
	rows[stag].pressed.emit()
	_expect(not window.call_button.disabled, "named shared artwork resolves the hide")
	slot_names.clear()
	window.sync()
	_expect(window.call_button.disabled and str(window.blocking_reasons(stag)).contains("shares legacy artwork"), "ambiguous supplies stay unusable")
	_stock(inventory, slot_names, catalog, stock_ids)
	var calls: Array = []
	var commands: Array = []
	window.send_command = func(command: String) -> Error:
		commands.append(command)
		return OK
	window.send_mix = func(id: int, bank: bool, recipe: Dictionary) -> Error:
		calls.append([id, bank, recipe.output])
		return OK
	var bind_id := -1
	for i in catalog.count():
		if catalog.recipe(i).output == "Reedway Summoning Stone": bind_id = catalog.wire_id(i)
	var entry := {"recipe":catalog.wire_id(otter), "stone":bind_id, "species":"river_otter", "name":"Otter",
		"chance":97, "bind_chance":97, "bind_loss":0.6, "loss":0.6, "mana":4, "rank":4, "style":"flow",
		"role":"Skirmisher", "ability":"Splash", "description":"Block one strike.", "seconds":14, "nickname":"Finn", "reason":"", "effect":"splash",
		"attack":5, "defense":5, "hp":22, "cost":2, "fights":52, "stones":1, "stone_name":"Reedway Summoning Stone"}
	app_state.companion_book = {"rows":[entry], "unlock":30, "paths":{"packmaster":"Command more companions."},
		"ranks":[[3,"Familiar"],[10,"Trained"],[25,"Bonded"],[50,"Veteran"],[100,"Legendary"]]}
	app_state.companions = {"active":[], "allies":[], "path":"", "favorite":"", "capacity":4, "used":0}
	var message: Dictionary = app_state.companions.merged({"kind":"companions_v1", "available":true,
		"notice":"", "failed":false, "book":app_state.companion_book})
	var packet := EloriaProtocol.ServerMessage.ELORIA_MAGIC_STATE
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(message).to_utf8_buffer()).type != "invalid",
		"a negotiated book can pass through the magic-state channel")
	app_state.companion_book.scaling = {"level":101, "attack":150.5, "defense":62.875}
	entry.native = [22, 3, 8]
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(message).to_utf8_buffer()).type == "magic_state",
		"accept wild stats and the fractional multipliers")
	rows[otter].pressed.emit()
	_expect("Attack 150.5%" in window._profile.text and "Defense 62.875%" in window._profile.text,
		"keep full precision in the next-call percentages")
	var labels: Array = window._detail.find_children("*", "Label", true, false)
	_expect(labels.any(func(node: Label) -> bool: return "Next call" in node.text and "5 attack" in node.text)
		and labels.any(func(node: Label) -> bool: return "Wild" in node.text and "3 attack" in node.text),
		"show next-call and wild combat levels separately")
	var malformed := message.duplicate(true)
	malformed.book.scaling.attack = "150%"
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(malformed).to_utf8_buffer()).type == "invalid",
		"reject nonnumeric multipliers")
	malformed = message.duplicate(true)
	malformed.book.rows[0].native.pop_back()
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(malformed).to_utf8_buffer()).type == "invalid",
		"reject an incomplete wild profile")
	entry.rank = 6
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(message).to_utf8_buffer()).type == "invalid",
		"reject a rank outside the server's progression before drawing it")
	entry.rank = 4
	var focused := message.duplicate(true)
	focused.used = 2
	focused.active = [{"id":92, "species":"river_otter", "name":"Otter", "nickname":"", "ability":"Splash",
		"effect":"splash", "order":"assist", "guard":"you", "behavior":"Assist", "here":true, "rank":0,
		"hp":22, "maximum":22, "cost":2, "life":200, "ready":0, "decay":1.47, "next_tick":9,
		"focus":{"actor":76, "seconds":8.5}}]
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(focused).to_utf8_buffer()).type == "magic_state",
		"an active companion can include a visible Focus target")
	for invalid: Variant in [null, {}, {"actor":"Rabbit", "seconds":8}, {"actor":76, "seconds":16}]:
		focused.active[0].focus = invalid
		_expect(EloriaProtocol.decode_server(packet, JSON.stringify(focused).to_utf8_buffer()).type == "invalid",
			"reject invalid Focus target data before drawing it")
	inventory.clear()
	slot_names.clear()
	stats.ether = 4
	app_state.mix_state = {"near_storage":true, "storage_known":true, "storage_recipes":[bind_id, catalog.wire_id(otter)]}
	rows[otter].pressed.emit()
	_expect(window.call_button.disabled and not window.stone_button.disabled, "no loose ingredients needed for a stone")
	window.storage.button_pressed = true
	_expect(not window.call_button.disabled and not window.bind_button.disabled, "storage plus bonded price")
	window.bind_button.pressed.emit()
	_expect(calls == [[bind_id, true, "Reedway Summoning Stone"]], "claims exact stone recipe")
	window._changed(&"mix_state")
	window.stone_button.pressed.emit()
	_expect(commands.has("#companion stone river_otter"), "stone use is explicit")
	_expect(window.stone_button.disabled, "a second order waits for the server")
	app_state.companions.active = [{"id":92, "species":"river_otter"}]
	window._changed(&"companions")
	_expect(not panel.visible, "successful call reveals the companion")
	window.toggle()
	app_state.companions.used = 4
	window.sync()
	_expect(window.call_button.disabled and window.stone_button.disabled and not window.bind_button.disabled, "capacity only applies to calls")
	window._switch(1)
	_expect(window._detail.find_children("*", "LineEdit", true, false).size() == 1, "a veteran can be named")
	window._switch(2)
	await process_frame
	_expect(panel.get_global_rect().end.x <= 1184, "path view stays inside play area")
	# Keep the catalog's IDs stable through search, filtering and comparisons.
	var trial := entry.duplicate(true)
	trial.merge({"species":"manticore", "name":"Manticore", "recipe":catalog.wire_id(by_name.Manticore),
		"stone":-1, "ability":"Tail Volley", "role":"Ranged", "family":"Dragons & kin", "chance":0,
		"pact":{"method":"trial", "rite":"The quill hunt", "offering":"", "habitat":"",
			"learned":false, "seen":false, "strict":true},
		"trial":{"intro":"Dodge quills", "turn":0}}, true)
	app_state.companion_book.rows.append(trial)
	var lion := entry.duplicate(true)
	lion.merge({"species":"stormmane_lion", "name":"Stormmane Lion",
		"recipe":catalog.wire_id(by_name["Stormmane Lion"]), "stone":-1,
		"pact":{"method":"hunt", "target":"Tidal Lion", "rite":"Mark a hunting ground",
			"resident":"Greywater", "sole":false,
			"offering":"Bright Feather", "habitat":"Hornmere", "learned":false, "seen":false, "strict":false},
		"crest":{"name":"Lightning Stormmane Lion", "boss":"Duskmane", "guardian":"Rime Matriarch",
			"habitat":"Landfall Underground", "earned":false, "worn":false}}, true)
	app_state.companion_book.rows.append(lion)
	window._switch(0)
	window._filters.search.text = "tidal hornmere greywater"
	window._filters.changed.emit()
	labels = window._detail.find_children("*", "Label", true, false)
	_expect(window._chosen == by_name["Stormmane Lion"] and labels.any(
		func(node: Label) -> bool: return "wild Tidal Lion" in node.text) and labels.any(
		func(node: Label) -> bool: return "Greywater" in node.text), "find and display the island hunt by name")
	window._switch(1)
	window._filters.search.text = "matriarch"
	window._filters.changed.emit()
	labels = window._detail.find_children("*", "Label", true, false)
	_expect(labels.any(func(node: Label) -> bool: return "Rime Matriarch" in node.text and "Stormmane Lion" in node.text),
		"the crest guide names the guardian and required companion")
	malformed = message.duplicate(true)
	malformed.book.rows.back().crest.erase("habitat")
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(malformed).to_utf8_buffer()).type == "invalid",
		"reject incomplete island crest directions")
	malformed = message.duplicate(true)
	malformed.book.rows.back().pact.target = 5
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(malformed).to_utf8_buffer()).type == "invalid",
		"reject a non-text island target")
	malformed = message.duplicate(true)
	malformed.book.rows.back().pact.erase("sole")
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(malformed).to_utf8_buffer()).type == "invalid",
		"reject an incomplete resident hint")
	window._switch(0)
	window._filters.search.text = "quill hunt"
	window._filters.changed.emit()
	_expect(window._chosen == by_name.Manticore and window._filters.counter.text.begins_with("1 shown"), "find a pact by its title")
	var start: Button = window._detail.find_child("StartTrial", true, false)
	_expect(start.disabled and not is_instance_valid(window.call_button), "a locked pact cannot call or use a stone")
	stats.summoning = 173
	stats.animal_nexus = 6
	window.sync()
	start = window._detail.find_child("StartTrial", true, false)
	_expect(not start.disabled, "qualified keeper can play the trial")
	start.pressed.emit()
	_expect(commands.back() == "#companion trial manticore 0 start", "the first turn is versioned")
	trial.trial.merge({"turn":1, "choices":["Left", "Middle", "Right"], "tiles":["Open", "Quills", "Quills"],
		"hearts":3, "done":0, "goal":2, "feedback":"", "clue":"First volley"}, true)
	window.sync()
	await process_frame
	var move: Button = window._detail.find_child("TrialMove1", true, false)
	move.pressed.emit()
	_expect(commands.back() == "#companion trial manticore 1 1", "submit a lane and the displayed turn")
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(message).to_utf8_buffer()).type == "magic_state",
		"accept a trial with three lanes")
	trial.trial.tiles.pop_back()
	_expect(EloriaProtocol.decode_server(packet, JSON.stringify(message).to_utf8_buffer()).type == "invalid",
		"reject an incomplete trial before drawing")
	trial.trial.tiles.append("Quills")
	window._switch(3)
	window._filters.reset()
	window._filters.search.text = "splash"
	window._filters.changed.emit()
	await process_frame
	var pin: Button = window._detail.find_child("PinCompanion", true, false)
	_expect(window._pinned == by_name.Manticore and window._chosen == otter and not pin.disabled,
		"compare filtered results with the pinned companion")
	_expect(window._page.get_global_rect().encloses(pin.get_global_rect()), "pin button fits without scrolling")
	window._filters.search.text = "no such species"
	window._filters.changed.emit()
	_expect(not window._detail.find_child("PinCompanion", true, false), "empty search removes stale actions")
	app_state.companions.clear()
	app_state.companion_book.clear()

	window.call("close")
	_expect(not panel.visible and not bool(window.call("is_open")),
		"close hides it")

	_check_summon_actor_packets()
	var bar: GDScript = load("res://src/ui/companion_bar.gd")
	var order := {"here":true, "focus":{"actor":76.0, "seconds":8.5}}
	var quarry := {76:{"name":"Rabbit", "health":10, "max_health":10}}
	_expect(bar.focus_line(order, 0.0, quarry) == "Focus · Rabbit · 10/10 HP", "the bar identifies the ordered quarry")
	quarry[76].health = 1
	_expect(bar.focus_line(order, 5.0, quarry) == "Focus · Rabbit · 1/10 HP", "the order follows a wounded quarry")
	_expect(bar.focus_line(order, 8.5, quarry) == "" and bar.focus_line(order, 5.0, {}) == "",
		"the bar drops expired and missing targets")
	quarry[76].health = 0
	_expect(bar.focus_line(order, 5.0, quarry) == "", "the bar drops defeated targets")

	var host := OrderHost.new()
	host.summoning_window = window
	root.add_child(host)
	var controls: Control = bar.new()
	host.add_child(controls)
	var sent := []
	controls.send_command = func(text: String) -> Error:
		sent.append(text)
		return OK
	var first: Dictionary = focused.active[0].duplicate(true)
	first.erase("focus")
	var second := first.duplicate(true)
	second.merge({"id":93, "order":"free", "ready":20}, true)
	app_state.companions = {"active":[first, second], "received_msec":Time.get_ticks_msec()}
	controls.configure(host, catalog)
	var left: Button = controls._portraits.get_child(0)
	var right: Button = controls._portraits.get_child(1)
	var actor := {"kind":ReplicatedActor3D.CREATURE_ACTOR_KIND,
		"name_colour":ReplicatedActor3D.SUMMON_NAME_COLOUR, "health":5}
	app_state.actors[93] = actor
	controls._fold.pressed.emit()
	controls._draw_time()
	_expect(left.is_visible_in_tree() and right.is_visible_in_tree() and not controls._extra.visible
		and left.hp == 22 and right.hp == 5 and right.low and controls._status.text == "1 low HP",
		"two Otters have independent live rings even with orders folded")
	host.chat_hud.size = Vector2(440, 276)
	host.chat_hud.show()
	host.system_chat_hud.position = Vector2(18, 500)
	host.system_chat_hud.size = Vector2(440, 100)
	host.system_chat_hud.show()
	controls._show_trail({"name":"Ogre", "pact":{"seen":false, "method":"hunt", "target":"Ogre",
		"habitat":"Pinebrow", "offering":"Iron Ingot"}})
	controls._fit()
	await process_frame
	_expect(controls._trail.visible and not controls._short_trail.visible, "folding reveals the tracked pact")
	controls._fold.pressed.emit()
	await process_frame
	await process_frame
	_expect(controls._short_trail.visible and not controls._trail.visible
		and not controls.get_rect().intersects(host.system_chat_hud.get_rect()),
		"at 720p the pact controls fit above system chat with expanded orders")
	controls._dismiss.pressed.emit()
	right.pressed.emit()
	_expect(controls.selection == 93 and right.button_pressed and not left.button_pressed
		and controls._dismiss.text == "Dismiss", "a portrait changes the recipient and cancels dismissal")
	controls._buttons.focus.pressed.emit()
	right.pressed.emit()
	_expect(controls._all.button_pressed and not controls.choosing_target and not right.button_pressed,
		"the selected portrait returns to All and cancels aim")
	actor.health = 12
	app_state.state_changed.emit(&"actors")
	controls._process(0.0)
	_expect(not right.low and right.tint == right.WOUNDED and controls._status.text.ends_with("ready"),
		"healing restores the group summary")
	second.here = false
	controls._refresh()
	_expect(right.hp == 22 and right._title.text.begins_with("Away"),
		"an away companion uses the roster instead of a world actor with the same ID")
	second.here = true
	app_state.actors.erase(93)
	left.pressed.emit()
	first.focus = {"actor":76, "seconds":15.0}
	app_state.actors[76] = {"name":"Rabbit", "health":10, "max_health":10}
	controls._refresh()
	app_state.actors[76].health = 4
	app_state.state_changed.emit(&"actors")
	controls._process(0.0)
	_expect(controls._notice.text == "Focus · Rabbit · 4/10 HP",
		"a focused quarry's HP catches up to a hit in the next frame")
	first.erase("focus")
	app_state.actors.erase(76)
	controls._buttons.focus.pressed.emit()
	controls._all.button_pressed = true
	controls._all.pressed.emit()
	_expect(sent.is_empty() and not controls.choosing_target and controls._highlighted == "mixed",
		"All cancels aim and shows mixed orders without directing the pack")
	controls._buttons["free"].pressed.emit()
	controls._dismiss.pressed.emit()
	app_state.companions.active.pop_front()
	controls._refresh()
	controls._dismiss.pressed.emit()
	controls._buttons.recall.pressed.emit()
	_expect(sent == ["#companion free all", "#companion recall 93"] and not controls._all.visible,
		"one group command, then a changed roster cancels dismissal and selects the survivor")
	_expect(controls._solo.is_visible_in_tree() and not controls._portraits.visible and controls._solo.actor_id == 93,
		"the final companion gets a single compact ring")
	host.free()
	app_state.companions.clear()

	# Leave AppState as this suite found it.
	stats.clear()
	inventory.clear()
	slot_names.clear()

	print("summoning window tests: ",
		"PASS" if failures == 0 else "FAIL (%d)" % failures)
	window.queue_free()
	await process_frame
	quit(failures)

## The wire, decoded by the client's own decoder.
##
## A summon is a creature the server coloured EL blue1, and that colour byte
## is the only thing on an actor packet that says so - which is what the world
## click is gated on, because touching your own summon is how the behaviour
## popup opens. The guild tag is appended the way the enhanced player packet
## appends one, with its own colour marker: a creature name routinely contains
## a space, so the marker is the only separator the decoder can trust.
func _check_summon_actor_packets() -> void:
	var summon := _creature_packet(400, _display_name(4, "Mirrorfin Otter", 6, "ELO"))
	_expect(str(summon.get("type", "")) == "actor_spawn",
		"the summon packet decodes: " + str(summon))
	_expect(int(summon.get("name_colour", 0)) == 4,
		"a summon's name carries EL blue1: %d" % int(summon.get("name_colour", 0)))
	_expect(str(summon.get("name", "")) == "Mirrorfin Otter",
		"the creature's own name survives the tag: " + str(summon.get("name", "")))
	_expect(str(summon.get("guild_tag", "")) == "ELO",
		"and it wears the summoner's guild tag: " + str(summon.get("guild_tag", "")))
	_expect(int(summon.get("guild_colour", 0)) == 6,
		"with the colour the server chose for it")
	_expect(ReplicatedActor3D.is_summon(summon),
		"so the client knows a summon when it is clicked")
	var pending := ReplicatedActor3D.new()
	root.add_child(pending)
	pending.configure(summon, CoordinateAdapter.new(), {}, {}, {}, false)
	var spirit := pending.get_node_or_null("StandIn") as MeshInstance3D
	_expect(pending.stand_in_visible() and spirit != null and spirit.mesh is ImmediateMesh,
		"a streaming companion shows a summoning wisp")
	pending.set_crowd_hidden(true)
	_expect(not pending.stand_in_visible(), "the wisp respects the crowd limit")
	pending.free()

	# Wildlife is the same packet without the colour byte, and it must not
	# open a behaviour popup.
	var wildlife := _creature_packet(400, _display_name(0, "Mirrorfin Otter"))
	_expect(str(wildlife.get("name", "")) == "Mirrorfin Otter"
		and str(wildlife.get("guild_tag", "")).is_empty(),
		"a two-word creature name is never split into a guild tag: "
		+ str(wildlife.get("name", "")) + "/" + str(wildlife.get("guild_tag", "")))
	_expect(not ReplicatedActor3D.is_summon(wildlife),
		"and wildlife is not a summon")

	# An invasion creature is coloured too, in a different colour.
	var invasion := _creature_packet(400, _display_name(14, "Mirrorfin Otter"))
	_expect(not ReplicatedActor3D.is_summon(invasion),
		"nor is an invasion creature, which is red rather than blue")

## The bytes the server's `creature_display_name()` writes: an optional colour
## marker, the name, and - for a summon wearing one - a space, the tag's own
## marker and the tag. Assembled as bytes rather than as a String because both
## markers are above 127, which `to_ascii_buffer()` cannot carry.
func _display_name(name_colour: int, creature: String,
		guild_colour: int = 0, guild_tag: String = "") -> PackedByteArray:
	var bytes := PackedByteArray()
	if name_colour > 0:
		bytes.append(127 + name_colour)
	bytes.append_array(creature.to_ascii_buffer())
	if not guild_tag.is_empty():
		bytes.append(32)
		bytes.append(127 + guild_colour)
		bytes.append_array(guild_tag.to_ascii_buffer())
	return bytes

## The bytes the server's `actor_packet()` writes for a creature whose actor
## type is above the 8-bit ceiling: ADD_NEW_ACTOR_EXTENDED, name terminated.
func _creature_packet(actor_type: int, display_name: PackedByteArray) -> Dictionary:
	var payload := PackedByteArray()
	payload.resize(17)
	payload.encode_u16(0, 4242)          # actor id
	payload.encode_u16(2, 100)           # x
	payload.encode_u16(4, 120)           # y
	payload.encode_u16(6, 0)             # unused
	payload.encode_s16(8, 0)             # rotation
	payload.encode_u16(10, actor_type)
	payload.encode_u8(12, 0)             # frame
	payload.encode_u16(13, 22)           # max health
	payload.encode_u16(15, 22)           # health
	payload.append(5)                    # PKABLE_COMPUTER_CONTROLLED
	payload.append_array(display_name)
	payload.append(0)
	return EloriaProtocol.decode_actor(payload, false, true)

## Puts every ingredient the listed summons need into its own inventory slot,
## keyed by the image id the catalog actually carries. Returns image id to
## slot, so the assertions can name an ingredient without naming a number.
func _stock(inventory: Dictionary, names: Dictionary,
		catalog: ManufacturingCatalog, listed: Array[int]) -> Dictionary:
	var slot_of: Dictionary = {}
	for index: int in listed:
		for ingredient_value: Variant in catalog.recipe(index).get("ingredients", []) as Array:
			var ingredient: Dictionary = ingredient_value as Dictionary
			var item: String = str(ingredient.get("name", ""))
			if slot_of.has(item):
				continue
			var slot: int = slot_of.size()
			slot_of[item] = slot
			# Generous, so a shortfall is never what a test is measuring.
			inventory[slot] = {
				"image_id": int(ingredient.get("imageId", -1)), "quantity": 20}
			# The server names every slot it sends, which is what lets two
			# items sharing one picture be told apart.
			names[slot] = item
	return slot_of

func _json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed as Dictionary if parsed is Dictionary else {}

func _expect(value: bool, label: String) -> bool:
	if not value:
		failures += 1
		push_error("FAIL: " + label)
	return value
