extends SceneTree

const TextColors := preload("res://src/ui/text_colors.gd")

var failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_expect(EloriaProtocol.CLIENT_CAPABILITIES.has("quest_offers_v1"), "capability advertised")
	var payload := PackedByteArray([2, 0, 10, 0, 11, 0])
	var decoded := EloriaProtocol.decode_server(199, payload)
	_expect(decoded.get("actor_ids") == [10, 11], "server actor ids decoded")
	_expect(EloriaProtocol.decode_server(199, PackedByteArray([1, 0])).type == "invalid", "truncated packet refused")
	var state: Node = root.get_node("AppState")
	state.call("_on_packet", 199, payload)
	_expect((state.get("quest_offer_actors") as Dictionary).has(10), "snapshot stored")
	state.call("_on_packet", 199, PackedByteArray([0, 0]))
	_expect((state.get("quest_offer_actors") as Dictionary).is_empty(), "empty snapshot removes offers")
	state.call("_on_packet", 199, payload)
	state.call("_on_packet", 6, PackedByteArray([10, 0]))
	_expect(not (state.get("quest_offer_actors") as Dictionary).has(10), "actor removal forgets offer")
	var actor := ReplicatedActor3D.new()
	root.add_child(actor)
	actor.configure({"actor_id": 10, "name": "Nash", "kind": 2, "x": 0, "y": 0,
		"rotation": 0, "health": 20, "max_health": 20}, CoordinateAdapter.new({"metresPerTile": 1.0}), {}, {})
	actor.set_occupation("Wayfinder")
	actor.set_quest_available(true)
	var marker := actor.get_node("QuestOfferMarker") as Label3D
	_expect(marker.text == "!" and marker.visible and marker.offset.y > 0, "gold exclamation appears above head")
	_expect((actor.get_node("OccupationLine") as Label3D).text == "<Wayfinder>", "Nash has the Wayfinder occupation")
	actor.set_nameplate_visible(false)
	_expect(marker.visible, "quest offer survives hidden names")
	actor.set_drawn(false)
	_expect(not marker.visible, "out of range actor hides marker")
	actor.set_quest_available(false)
	actor.set_drawn(true)
	_expect(not marker.visible, "accepted quest stays hidden after actor returns")
	actor.set_quest_available(true)
	_expect(marker.visible, "newly available quest shows again")
	await _handins(state, actor)
	actor.queue_free()
	await process_frame
	print("quest offer tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

## "A quest can be handed in here" (quest_handins_v1, message 184): the same
## layout as the offers, a second list, drawn as "?" in another colour.
func _handins(state: Node, actor: ReplicatedActor3D) -> void:
	_expect(EloriaProtocol.CLIENT_CAPABILITIES.has("quest_handins_v1"), "hand-in capability advertised")
	_expect(int(EloriaProtocol.ServerMessage.ELORIA_QUEST_HANDINS) == 184, "the hand-in list is message 184")
	# Made by hand from the wire spec: two actors, 10 and 11.
	var payload := PackedByteArray([0x02, 0x00, 0x0a, 0x00, 0x0b, 0x00])
	var decoded := EloriaProtocol.decode_server(184, payload)
	_expect(decoded.get("type") == "quest_handins" and decoded.get("actor_ids") == [10, 11],
		"hand-in actor ids decoded: " + str(decoded))
	_expect(EloriaProtocol.decode_server(184, PackedByteArray([0, 0])).get("actor_ids") == [],
		"an empty hand-in snapshot decodes")
	for bad: PackedByteArray in [PackedByteArray(), PackedByteArray([1]), PackedByteArray([1, 0]),
			PackedByteArray([1, 0, 10]), PackedByteArray([1, 0, 10, 0, 11, 0])]:
		var refused := EloriaProtocol.decode_server(184, bad)
		_expect(refused.type == "invalid" and refused.error == "quest_handins_length",
			"a hand-in packet of the wrong length is refused: " + str(bad))
	var changes: Array[StringName] = []
	var heard := func(path: StringName) -> void: changes.append(path)
	state.state_changed.connect(heard)
	state.call("_on_packet", 199, PackedByteArray([1, 0, 12, 0]))
	state.call("_on_packet", 184, payload)
	var handins: Dictionary = state.get("quest_handin_actors")
	_expect(handins.has(10) and handins.has(11) and handins.size() == 2 and changes.has(&"quest_handins"),
		"hand-in snapshot stored and announced")
	_expect((state.get("quest_offer_actors") as Dictionary).keys() == [12], "the offers are a list of their own")
	state.call("_on_packet", 184, PackedByteArray([1, 0, 10]))
	_expect(handins.size() == 2, "a refused packet leaves the marks as they were")
	state.call("_on_packet", 6, PackedByteArray([10, 0]))
	_expect(not handins.has(10) and handins.has(11), "actor removal forgets its hand-in")
	state.call("_on_packet", 184, PackedByteArray([0, 0]))
	_expect(handins.is_empty(), "an empty snapshot removes every hand-in")
	state.call("_on_packet", 184, payload)
	state.call("_on_packet", 9, PackedByteArray())
	_expect(handins.is_empty() and (state.get("quest_offer_actors") as Dictionary).is_empty(),
		"clearing the actors clears both lists")
	state.call("_on_packet", 184, payload)
	state.call("_on_connection_state_changed", "disconnected")
	_expect(handins.is_empty(), "a new login starts without hand-ins")
	state.state_changed.disconnect(heard)

	# The mark itself: "?" in the hand-in colour, on the offer's own label.
	actor.set_drawn(true)
	actor.set_quest_marker("handin")
	var marker := actor.get_node("QuestOfferMarker") as Label3D
	_expect(marker.text == "?" and marker.visible, "a hand-in is a question mark above the head")
	_expect(TextColors.color("world_quest_handin") != TextColors.color("world_quest")
		and marker.outline_modulate != Color(0.28, 0.13, 0.01), "in another colour than the offer")
	actor.set_quest_marker("offer")
	_expect(marker.text == "!" and marker.visible and marker.outline_modulate == Color(0.28, 0.13, 0.01),
		"and turns back into the offer's mark")
	actor.set_quest_marker("handin")
	actor.set_nameplate_visible(false)
	_expect(marker.text == "?" and marker.visible, "the hand-in mark survives hidden names")
	actor.set_quest_marker("")
	_expect(not marker.visible and marker.text.is_empty(), "no business, no mark")
	actor.set_quest_marker("nonsense")
	_expect(not marker.visible, "an unknown kind is no mark")
	actor.set_quest_available(true)
	_expect(marker.text == "!" and marker.visible, "the old call still draws the offer")
	actor.set_quest_available(false)
	_expect(not marker.visible, "and still clears it")

	# In the game: the two lists decide the mark, and the hand-in wins.
	root.get_node("Network").block_for_hud_preview()
	var main: Control = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	for index in 8:
		await process_frame
	main.set_process(false)
	state.set("authenticated", true)
	state.call("_on_packet", 199, PackedByteArray([2, 0, 10, 0, 12, 0]))
	state.call("_on_packet", 184, PackedByteArray([2, 0, 10, 0, 11, 0]))
	_expect(main._quest_marker_for(10) == "handin" and main._quest_marker_for(11) == "handin"
		and main._quest_marker_for(12) == "offer" and main._quest_marker_for(13) == "",
		"somebody on both lists shows the hand-in")
	var here := ReplicatedActor3D.new()
	root.add_child(here)
	main.actor_nodes[10] = here
	state.state_changed.emit(&"quest_handins")
	var here_marker := here.get_node_or_null("QuestOfferMarker") as Label3D
	_expect(here_marker != null and here_marker.text == "?", "the list reaches the person on screen")
	state.call("_on_packet", 184, PackedByteArray([0, 0]))
	_expect(here_marker != null and here_marker.text == "!", "with the hand-in made, their offer shows again")
	state.call("_on_packet", 199, PackedByteArray([0, 0]))
	_expect(here_marker != null and here_marker.text.is_empty() and not here_marker.visible, "and then nothing")
	main.actor_nodes.erase(10)
	state.set("authenticated", false)
	here.queue_free()
	main.queue_free()
	await process_frame

func _expect(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)
