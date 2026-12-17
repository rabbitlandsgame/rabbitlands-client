extends SceneTree
var failures := 0
var requests: Array[Dictionary] = []

class ChannelActor extends ReplicatedActor3D:
	var channel_yaws: Array[float] = []
	func play_action(action: StringName, _restart := false) -> void:
		current_action = action
		if action == &"cast_channel_enter": channel_yaws.append(rotation.y)

func _init() -> void: call_deferred("run")
func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("FAIL: " + message)

func run() -> void:
	var catalog := SpellCatalog.new()
	catalog.configure(JSON.parse_string(FileAccess.get_file_as_string("res://data/spells/catalog.json")))
	var model = preload("res://src/ui/spell_loadout.gd").new()
	model.configure(catalog)
	check(model.mode == "wheel", "the ring is the default casting interface")
	DirAccess.make_dir_recursive_absolute("res://test-artifacts/magic-casting")
	model.path = "res://test-artifacts/magic-casting/loadout-%d.cfg" % Time.get_ticks_usec()
	model.load_profile("server-one/alice")
	model.assign_slot(0, 1, 4)
	model.assign_slot(1, 1, 2)
	model.remember_power(1, 3)
	model.set_wheel_power(5)
	model.set_ring_size(125)
	model.ring_preferences.scopes["heal"] = "burst"
	model.ring_preferences.powers["heal"] = 4
	model.ring_preferences.pins["Healing"] = ["heal", "dispel"]
	model.save_ring_preferences()
	check(model.slots[0].power == 4 and model.slots[1].power == 2, "two copies of a spell retain independent powers")
	model.load_profile("server-one/bob")
	check(model.slots[0].id == 0 and model.slots[0].power == 1, "a new character starts with defaults")
	check(model.wheel_power == 1, "a new character starts with wheel power one")
	check(model.ring_size == 100, "a new character starts at the normal ring size")
	check(model.ring_preferences.scopes.is_empty(), "ring choices are isolated per character")
	model.load_profile("server-one/alice")
	check(model.slots[0] == {"id": 1, "power": 4} and model.power_for(1) == 3, "character preferences survive reload")
	check(model.wheel_power == 5, "wheel power persists independently of book and slot powers")
	check(model.ring_size == 125, "ring size survives character profile reload")
	check(model.ring_preferences.scopes.get("heal") == "burst" and model.ring_preferences.powers.get("heal") == 4 and model.ring_preferences.pins.get("Healing") == ["heal", "dispel"], "ring target, power and pins survive profile reload")
	model.assign_slot(-1, 6, 4)
	model.assign_slot(0, 999999, 4)
	check(model.slots[0].id == 1, "invalid drops cannot overwrite a slot")
	model.assign_slot(1, -1, 1)
	check(model.slots[1].id == -1, "slots can be cleared")
	model.assign_slot(2, 21, 5)
	model.assign_slot(3, 3, 2)
	model.assign_slot(4, 22, 6)
	check(model.slots[0] == {"id": 1, "power": 4} and model.slots[2] == {"id": 21, "power": 5}, "assigning another target type preserves existing family slots")
	check(model.slots[1].id == -1 and model.slots[3] == {"id": 3, "power": 2}, "assignment leaves empty slots and other families intact")
	model.load_profile("server-one/alice")
	check(model.slots[0] == {"id": 1, "power": 4} and model.slots[2] == {"id": 21, "power": 5} and model.slots[4] == {"id": 22, "power": 6}, "independent target types and powers survive a profile reload")
	DirAccess.remove_absolute(model.path)
	var selection = load("res://src/ui/magic_selection.gd").new()
	selection.catalog = catalog
	selection.request_sender = func(data: Dictionary) -> Error:
		requests.append(data.duplicate(true))
		return OK
	selection.target_validator = func(_spell_id: int, actor_id: int) -> bool: return actor_id == 42
	var remembered: Array[Dictionary] = []
	selection.cast_submitted.connect(func(id: int, power: int): remembered.append({"id": id, "power": power}))
	root.add_child(selection)
	root.get_node("AppState").actors[42] = {"name": "Practice ally", "alive": true, "health": 40, "kind": 1}
	var sent_before := requests.size()
	selection.begin(1, 4, 42)
	check(requests.size() == sent_before and not selection.pending.is_empty(),
		"a target spell waits for a click even when a valid actor is selected")
	selection.confirm_actor(42)
	check(requests.back() == {"op": "cast", "id": 1, "power": 4, "target_id": 42}, "the clicked recipient receives the cast")
	check(selection.pending.is_empty() and root.get_node("Network").magic_pending.is_empty(), "the click completes the selection")
	check(root.get_node("AppState").selected_actor_id == 42, "casting retains the selected recipient")
	selection.begin(1, 4, 42)
	check(requests.size() == sent_before + 1 and not selection.pending.is_empty(), "every target cast is clicked again")
	selection.confirm_actor(42)
	selection.begin(1, 4, 99)
	check(not selection.pending.is_empty() and requests.size() == sent_before + 2, "an invalid selection arms targeting the same way")
	check(remembered.size() == 2, "arming a target does not replace quickbar memory")
	selection.begin(69, 3)
	check(requests.back().op == "cancel" and selection.pending.id == 69, "a new spell replaces pending targeting")
	selection.confirm_location(Vector2i(8, 9))
	check(requests.back() == {"op": "cast", "id": 69, "power": 3, "x": 8, "y": 9}, "area confirmation preserves spell and power")
	check(remembered.back() == {"id": 69, "power": 3}, "ground confirmation stores the actual submitted spell")
	selection.target_mode = "aimed"
	var before := requests.size()
	selection.begin(1, 2, 42)
	check(requests.size() == before and not selection.pending.is_empty(), "Aimed mode waits even with a selected target")
	selection.confirm_actor(42)
	check(requests.back().target_id == 42 and requests.back().power == 2, "explicit target click casts the chosen variant")
	selection.begin(5, 1)
	selection.cancel()
	before = requests.size()
	selection.confirm_location(Vector2i(1, 1))
	check(requests.size() == before and root.get_node("AppState").pending_spell_target.is_empty(), "cancelled aiming cannot cast later")
	selection.begin(0, 2)
	check(requests.back() == {"op": "cast", "id": 0, "power": 2}, "self spells cast immediately in both modes")
	before = remembered.size()
	selection.begin(8, 4)
	check(remembered.size() == before, "asking for utility options does not replace quickbar memory")
	selection.call("_receive", {"kind": "transmute", "id": 8, "entries": [{"name": "Scrap", "rarity": "Common", "available": 1, "required_power": 1, "unit_gold": 3, "slot": 0, "item_id": 1}]})
	selection.call("_confirm")
	check(remembered.back() == {"id": 8, "power": 4}, "confirmed utility casts remember their chosen power and target type")
	selection.popup.hide()
	before = remembered.size()
	selection.request_sender = func(_data: Dictionary) -> Error: return ERR_CANT_CONNECT
	selection.begin(0, 9)
	check(remembered.size() == before, "a failed send cannot replace quickbar memory")
	selection.queue_free()
	await process_frame
	# Instantiate the real application to verify the bar-to-cast integration.
	var main := (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	main.magic_selection.request_sender = func(data: Dictionary) -> Error:
		requests.append(data.duplicate(true))
		return OK
	var app_state := root.get_node("AppState")
	app_state.stats = {"magic": 200, "magic_nexus": 10, "ether": 1000}
	app_state.actors[77] = {"name": "Wild creature", "kind": 3, "alive": true, "health": 100}
	check(not main.call("_spell_target_candidate", 1, 77), "a healing shortcut does not automatically select hostile wildlife")
	check(main.call("_spell_target_candidate", 6, 77), "a damage shortcut accepts a living selected creature")
	check(not main.call("_spell_target_candidate", 14, 77), "Ether Drain does not automatically target a creature")
	app_state.select_actor(-1)
	main.spell_loadout.assign_slot(0, 0, 4)
	root.get_node("AppState").spell_power["heal"] = {"limit": 3}
	app_state.state_changed.emit(&"spell_power")
	await process_frame
	main.call("_cast_spell_slot", 0)
	check(requests.back().id == 0 and requests.back().power == 3, "the live bar uses saved power capped to the server limit")
	check(main.spell_loadout.slots[0].power == 4, "a capped cast preserves the slot's requested power")
	check(main.casting_bar.buttons[0].get_node("Target").text == "S" and main.casting_bar.buttons[0].get_node("Power").text == "3", "the live icon shows saved target and power in its corners")
	main.spells_window.call("_on_spell_pressed", 1)
	main.spells_window.power_picker.value = 2
	main.call("_cast_spell_by_id", 1)
	check(main.magic_selection.pending.power == 2, "book casting uses its own remembered power")
	main.magic_selection.cancel()
	# Replacing an armed spell sends cancel. Its reply can arrive after the
	# next Fire Bolt is armed, as can a result from an earlier cast.
	var reply_animations: Array[Dictionary] = []
	var record_animation := func(data: Dictionary): reply_animations.append(data)
	app_state.actor_animation_requested.connect(record_animation)
	main.call("_begin_prepared_cast", 68, 1)
	check(reply_animations.is_empty(), "choosing a target spell waits for its recipient before channeling")
	main.magic_selection.cancel()
	for reply: PackedByteArray in [PackedByteArray([2, 0]), PackedByteArray([1, 68]),
			PackedByteArray([2, 68]), PackedByteArray([4, 1]), PackedByteArray([5, 5])]:
		main.call("_begin_prepared_cast", 1, 1)
		main.call("_begin_prepared_cast", 68, 1)
		reply_animations.clear()
		app_state.call("_on_packet", EloriaProtocol.ServerMessage.SPELL_CAST, reply)
		check(app_state.pending_spell_target == "actor", "an older spell reply cannot disarm Fire Bolt targeting")
		check(reply_animations.is_empty(), "an older spell reply cannot interrupt the new aiming pose")
		check(main.call("_actor_click_action", 77, app_state.actors[77], false) == "spell",
			"the Fire Bolt target click must cast instead of ordering a melee approach")
		main.magic_selection.confirm_actor(77)
		check(requests.back() == {"op": "cast", "id": 68, "power": 1, "target_id": 77},
			"Fire Bolt still submits the clicked creature after an older reply")
		app_state.call("_on_packet", EloriaProtocol.ServerMessage.SPELL_CAST, PackedByteArray([1, 68]))
		check(app_state.pending_spell_target.is_empty() and not reply_animations.is_empty(),
			"the submitted cast's result completes and animates normally")
	for spell_id: int in [69, 5]:
		main.call("_begin_prepared_cast", spell_id, 1)
		app_state.call("_on_packet", EloriaProtocol.ServerMessage.SPELL_CAST, PackedByteArray([4, 1]))
		check(app_state.pending_spell_target == "location", "an older actor prompt cannot replace ground aiming")
		main.magic_selection.confirm_location(Vector2i(8, 9))
		check(requests.back() == {"op": "cast", "id": spell_id, "power": 1, "x": 8, "y": 9},
			"ground aiming retains its spell and clicked location")
	main.magic_selection.cancel()
	for status: int in [4, 5, 2]:
		app_state.call("_on_packet", EloriaProtocol.ServerMessage.SPELL_CAST, PackedByteArray([status, 1]))
		check(app_state.pending_spell_target == {4: "actor", 5: "location", 2: ""}[status],
			"server targeting still works without a locally armed cast")
	app_state.actor_animation_requested.disconnect(record_animation)
	var caster_fixture := ChannelActor.new()
	caster_fixture.actor_id = 91
	var hands := CombatPresentation3D.new()
	hands.actor = caster_fixture
	caster_fixture.combat_presentation = hands
	caster_fixture.add_child(hands)
	main.world_root.add_child(caster_fixture)
	main.actor_nodes[91] = caster_fixture
	app_state.actors[91] = {"actor_id": 91, "kind": 1, "health": 100, "alive": true}
	var cast_state := {"kind": "target_cast", "phase": "channel", "id": 68, "actor_id": 91,
		"target_id": 77, "power": 1, "rotation": 16384}
	main.call("_on_magic_state", cast_state)
	await process_frame
	var expected_yaw: float = main.adapter.rotation_to_godot(16384)
	check(caster_fixture.channel_yaws.size() == 1 and is_equal_approx(caster_fixture.channel_yaws[0], expected_yaw),
		"the server's facing is applied before the channel animation starts")
	check(is_equal_approx(caster_fixture.desired_facing_yaw(), expected_yaw), "channel facing remains the rendered target yaw")
	check(hands._spell_color == WorldEffect3D.palette_for(2), "the Fire Bolt channel uses its projectile color")
	cast_state.phase = "cancelled"
	main.call("_on_magic_state", cast_state)
	await process_frame
	check(caster_fixture.current_action == &"cast_exit", "a cancelled pending cast exits its channel")
	main.call("_on_actor_animation_requested", {"actor_id": 91, "action": "cast_channel_enter",
		"visual_effect": 18, "power": 6})
	check(hands._spell_color == WorldEffect3D.palette_for(18) and hands.spell_power == 6,
		"location targeting uses the prompt's visual and power")
	main.call("_on_actor_animation_requested", {"actor_id": 91, "action": "cast_channel_enter"})
	check(hands._spell_color.a == 0.0 and hands.spell_power == 1, "a legacy channel clears any old tint or power")
	main.magic_selection.active_target_cast = {"id": 68, "power": 1, "target_id": 77}
	main.game_view.show()
	var escape := InputEventKey.new()
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	main.call("_unhandled_input", escape)
	check(main.magic_selection.active_target_cast.is_empty() and requests.back().op == "cancel",
		"Escape cancels a target cast that is already approaching or channeling")
	main.actor_nodes.erase(91)
	app_state.actors.erase(91)
	caster_fixture.free()
	var bar: Control = main.casting_bar
	check(bar.buttons.size() == 12 and bar.visible_slot_count == 6, "six icons are shown by default while all twelve saved shortcuts remain available")
	bar.buttons[1].spell_dropped.emit(69, 3)
	check(main.spell_loadout.slots[1] == {"id": 69, "power": 3}, "dragging a variant assigns the actual casting slot")
	main.spells_window.edit_prepared_slot(1)
	check(main.spells_window.selected_spell_id == 69 and main.spells_window.power_picker.value == 3, "editing a slot restores its spell and saved power")
	main.spells_window.close()
	main.game_view.show()
	check(main.spell_loadout.mode == "wheel" and main.spell_wheel.get_script() == load("res://src/ui/quick_spell_ring.gd"), "the real client defaults to the production Quick ring")
	main.spell_loadout.set_mode("wheel")
	check(main.magic_selection.target_mode == "prepared", "wheel mode uses selected recipients")
	main.call("_input", key_event(KEY_SHIFT))
	check(main.spell_wheel.visible, "live input opens the character wheel on Left Shift")
	before = requests.size()
	for step in range(3): main.call("_input", scroll_event(MOUSE_BUTTON_WHEEL_UP))
	check(main.spell_loadout.wheel_power == 4 and requests.size() == before, "live scroll adjusts power without casting")
	main.call("_input", key_event(KEY_1))
	main.call("_unhandled_input", key_event(KEY_1))
	check(main.spell_wheel.stage == "effects" and requests.size() == before, "Left Shift+1 enters Healing without firing a quick slot")
	var cycle_target := InputEventMouseButton.new()
	cycle_target.button_index = MOUSE_BUTTON_RIGHT
	cycle_target.pressed = true
	main.call("_input", cycle_target)
	main.call("_input", key_event(KEY_1))
	check(main.magic_selection.pending.get("id") == 1, "live wheel routes Heal Target into the existing targeting controller")
	check(main.magic_selection.pending.get("power") == 3, "live wheel casts its scrolled power capped to the selected effect")
	main.call("_input", key_event(KEY_SHIFT, false))
	check(main.magic_selection.pending.get("id") == 1, "releasing Left Shift after a choice preserves armed targeting")
	main.magic_selection.cancel()
	var quick_key := key_event(KEY_1)
	quick_key.shift_pressed = false
	quick_key.alt_pressed = true
	before = requests.size()
	main.call("_input", quick_key)
	main.call("_unhandled_input", quick_key)
	check(not main.spell_wheel.visible and requests.size() == before + 1 and requests.back().id == 0, "Alt+1 casts the live quickbar in wheel mode")
	test_quick_slot_variants(main)
	# Let deferred HUD layout finish before freeing the application.
	for frame in range(3): await process_frame
	main.free()
	await process_frame
	await test_wheel(catalog)
	await test_wheel_power(catalog)
	await test_wheel_mouse_routing()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("magic casting prototype: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

func test_quick_slot_variants(main) -> void:
	var state := root.get_node("AppState")
	state.stats = {"magic": 200, "magic_nexus": 10, "ether": 1000}
	state.spell_power["heal"] = {"limit": 10}
	var model = main.spell_loadout
	model.path = "res://test-artifacts/magic-casting/variants-%d.cfg" % Time.get_ticks_usec()
	model.load_profile("server-one/variants")
	var bar = main.casting_bar
	var variants := [{"id": 0, "power": 4}, {"id": 1, "power": 2},
		{"id": 1, "power": 5}, {"id": 22, "power": 3}, {"id": 21, "power": 6}]
	for index in range(variants.size()):
		bar.buttons[index].spell_dropped.emit(variants[index].id, variants[index].power)
	model.assign_slot(6, 3, 2)
	model.assign_technique(10, "charge")
	model.assign_slot(11, -1, 1)
	var saved: Array = model.slots.duplicate(true)
	for index in range(variants.size()):
		var entry: Dictionary = variants[index]
		bar.buttons[index].pressed.emit()
		if entry.id == 1:
			check(main.magic_selection.pending.get("power") == entry.power, "each Target slot arms its own power")
			main.magic_selection.confirm_actor(42)
		elif entry.id == 21:
			main.magic_selection.confirm_location(Vector2i(8, 9))
		check(requests.back().id == entry.id and requests.back().power == entry.power, "slot %d casts its own target type and power" % index)
		check(model.slots == saved, "casting slot %d preserves every saved assignment" % index)
		check(bar.buttons[index].get_node("Target").text == ["S", "T", "T", "A", "B"][index]
			and bar.buttons[index].get_node("Power").text == str(entry.power), "each slot displays its own badges after casting")
	# Ring and book casts must leave the whole bar alone too.
	main.spell_wheel.spell_chosen.emit(22, 7)
	check(requests.back().id == 22 and requests.back().power == 7 and model.slots == saved, "a ring cast preserves duplicate quick spells")
	model.remember_power(0, 8)
	main.call("_cast_spell_by_id", 0)
	check(requests.back().id == 0 and requests.back().power == 8 and model.slots == saved, "a book cast preserves duplicate quick spells")
	state.spell_power["heal"] = {"limit": 2}
	bar.refresh()
	bar.buttons[0].pressed.emit()
	check(requests.back().power == 2 and model.slots == saved, "a temporary cap changes the cast without overwriting any slot")
	state.spell_power["heal"] = {"limit": 10}
	bar.refresh()
	check(bar.buttons[0].get_node("Power").text == "4" and bar.buttons[2].get_node("Power").text == "5", "lifting a cap restores each slot's own saved power")
	model.load_profile("server-one/variants")
	check(model.slots == saved, "all spell variants, empty slots and techniques survive reload after casting")
	main.spells_window.edit_prepared_slot(2)
	check(main.spells_window.selected_spell_id == 1 and main.spells_window.power_picker.value == 5, "editing a duplicate restores that slot's own power")
	main.spells_window.power_picker.value = 3
	main.spells_window._assign_button.pressed.emit()
	saved[2] = {"id": 1, "power": 3}
	check(model.slots == saved, "editing and assigning a duplicate changes only the chosen slot")
	main.spells_window.close()
	DirAccess.remove_absolute(model.path)

func key_event(code: Key, pressed := true, echo := false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	if code == KEY_SHIFT: event.location = KEY_LOCATION_LEFT
	event.pressed = pressed
	event.shift_pressed = true
	event.echo = echo
	return event

func test_wheel(catalog: SpellCatalog) -> void:
	var model = load("res://src/ui/spell_loadout.gd").new()
	model.configure(catalog)
	model.set_mode("wheel")
	var wheel = load("res://src/ui/spell_wheel.gd").new()
	wheel.loadout = model
	wheel.anchor_provider = func() -> Vector2: return Vector2(510, 310)
	var chosen: Array[int] = []
	wheel.spell_chosen.connect(func(id: int, _power: int): chosen.append(id))
	root.add_child(wheel)
	await process_frame
	wheel.handle_event(key_event(KEY_SHIFT))
	check(wheel.visible and wheel.center.is_equal_approx(Vector2(510, 310)), "wheel is anchored around the character")
	wheel.handle_event(key_event(KEY_1, true, true))
	check(wheel.stage == "classes", "key repeat cannot skip a wheel stage")
	wheel.handle_event(key_event(KEY_1))
	wheel.handle_event(key_event(KEY_SHIFT, false))
	check(not wheel.visible and chosen.is_empty(), "releasing Left Shift without a leaf never casts")
	wheel.handle_event(key_event(KEY_SHIFT))
	wheel.handle_event(key_event(KEY_1))
	wheel.handle_event(key_event(KEY_1))
	check(wheel.entries[0].id == 0 and wheel.entries[1].id == 1 and wheel.entries[2].id == 22 and wheel.entries[3].id == 21, "target positions are Self, Target, Allies, Burst")
	wheel.handle_event(key_event(KEY_5))
	check(wheel.visible and chosen.is_empty(), "unavailable scopes cannot accidentally cast")
	wheel.handle_event(key_event(KEY_2))
	wheel.handle_event(key_event(KEY_2))
	wheel.handle_event(key_event(KEY_SHIFT, false))
	check(chosen == [1] and not wheel.visible, "a complete Left Shift sequence emits one exact spell, including repeated keys and release")
	wheel.open_wheel()
	wheel.buttons[0].pressed.emit()
	wheel.buttons[0].pressed.emit()
	wheel.buttons[2].pressed.emit()
	check(chosen == [1, 22], "mouse buttons choose the same class, family, and target as keys")
	wheel.open_wheel()
	wheel.choose(2)
	wheel.change_page(1)
	check(wheel.page == 1 and not wheel.entries.is_empty(), "all Offense families are paginated")
	wheel.choose(0)
	wheel.go_back()
	check(wheel.stage == "effects" and wheel.page == 1, "back from a target preserves the current family page")
	wheel.handle_event(key_event(KEY_ESCAPE))
	check(not wheel.visible and chosen.size() == 2, "Escape dismisses without selecting")
	wheel.handle_event(key_event(KEY_SHIFT))
	wheel.call("_notification", Control.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not wheel.visible and not wheel.handle_event(key_event(KEY_SHIFT, false)), "focus loss clears Left Shift ownership")
	wheel.can_open = func() -> bool: return false
	check(not wheel.handle_event(key_event(KEY_SHIFT)) and not wheel.visible, "typing or a modal can suppress opening")
	wheel.can_open = Callable()
	wheel.open_wheel(true)
	var window_shortcut := key_event(KEY_TAB)
	window_shortcut.alt_pressed = true
	wheel.handle_event(window_shortcut)
	check(not wheel.visible, "Alt+Tab releases the wheel")
	# Walk the actual visible menus, including singleton utility families, and
	# assert every catalog spell is reachable exactly once.
	var reachable: Array[int] = []
	for class_index in range(wheel.CLASSES.size()):
		var family_count: int = wheel.effects_for(wheel.CLASSES[class_index]).size()
		for family_index in range(family_count):
			wheel.open_wheel()
			wheel.choose(class_index)
			wheel.change_page(family_index / wheel.PAGE_SIZE)
			var choice_count := chosen.size()
			wheel.choose(family_index % wheel.PAGE_SIZE)
			if chosen.size() > choice_count: reachable.append(chosen.back())
			else:
				for entry: Dictionary in wheel.entries:
					if entry.has("id"): reachable.append(int(entry.id))
	var expected := catalog.spell_ids()
	expected.sort()
	reachable.sort()
	check(reachable == expected, "every catalog spell is reachable exactly once through the wheel")
	model.set_mode("aimed")
	check(not wheel.visible and not wheel.handle_event(key_event(KEY_SHIFT)), "other casting modes retain their Left Shift bindings")
	wheel.free()
	await process_frame

func test_wheel_mouse_routing() -> void:
	var lab := (load("res://src/dev/magic_practice.tscn") as PackedScene).instantiate()
	root.add_child(lab)
	lab.set_wheel_variant("baseline")
	lab.loadout.profile = ""
	lab.loadout.set_wheel_power(1)
	lab.loadout.set_mode("wheel")
	root.get_node("AppState").select_actor(2)
	await process_frame
	root.push_input(key_event(KEY_SHIFT), true)
	check(lab.wheel.visible, "viewport input opens the practice wheel")
	var initial_tile: Vector2i = lab.actors[1].tile
	await click_at(lab.wheel.buttons[0].get_global_rect().get_center())
	check(lab.wheel.stage == "effects", "GUI routes a class click to the wheel")
	await click_at(lab.wheel.buttons[0].get_global_rect().get_center())
	check(lab.wheel.stage == "targets", "GUI routes a family click to the wheel")
	var scroll := scroll_event(MOUSE_BUTTON_WHEEL_UP)
	scroll.position = lab.wheel.buttons[1].get_global_rect().get_center()
	scroll.global_position = scroll.position
	root.push_input(scroll, true)
	await process_frame
	check(lab.loadout.wheel_power == 2 and lab.wheel.visible, "scrolling over a target node adjusts power without choosing it")
	await click_at(lab.wheel.buttons[1].get_global_rect().get_center())
	check(not lab.wheel.visible and lab.actors[2].health != 55 and not lab.selector.pending.is_empty(),
		"choosing the Target variant waits for the recipient's click")
	lab.selector.confirm_actor(2)
	check(lab.actors[2].health == 55, "the click casts once at the scrolled power")
	check(lab.actors[1].tile == initial_tile, "wheel clicks cannot move the character underneath")
	root.push_input(key_event(KEY_SHIFT, false), true)
	check(lab.actors[2].health == 55, "Left Shift release after a mouse choice never casts twice")
	var entry := LineEdit.new()
	lab.add_child(entry)
	entry.grab_focus()
	root.push_input(key_event(KEY_SHIFT), true)
	check(not lab.wheel.visible, "a focused text field prevents Left Shift opening the wheel")
	root.push_input(key_event(KEY_SHIFT, false), true)
	lab.free()
	await process_frame

func scroll_event(button: MouseButton) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.shift_pressed = true
	return event

func test_wheel_power(catalog: SpellCatalog) -> void:
	var model = load("res://src/ui/spell_loadout.gd").new()
	model.configure(catalog)
	model.set_mode("wheel")
	model.remember_power(1, 7)
	model.assign_slot(0, 1, 6)
	var wheel = load("res://src/ui/spell_wheel.gd").new()
	wheel.loadout = model
	var casts: Array[Dictionary] = []
	wheel.spell_chosen.connect(func(id: int, power: int): casts.append({"id": id, "power": power}))
	root.add_child(wheel)
	var app_state := root.get_node("AppState")
	app_state.spell_power["heal"] = {"limit": 3}
	app_state.spell_power["blink"] = {"limit": 4}
	wheel.open_wheel(true)
	for step in range(2): wheel.handle_event(scroll_event(MOUSE_BUTTON_WHEEL_UP))
	check(model.wheel_power == 3 and wheel.stage == "classes" and casts.is_empty(), "scroll up adjusts power before choosing a class")
	wheel.choose(0)
	wheel.choose(0)
	wheel.handle_event(scroll_event(MOUSE_BUTTON_WHEEL_UP))
	check(model.wheel_power == 3 and wheel._power_label.text.contains("3 / 3"), "target ring shows and respects the server power cap")
	check(wheel.buttons[1].text.contains("P3"), "target nodes show the actual wheel power")
	model.set_wheel_power(10)
	wheel.handle_event(scroll_event(MOUSE_BUTTON_WHEEL_DOWN))
	check(model.wheel_power == 2, "scroll down starts from effective capped power")
	check(model.power_for(1) == 7 and model.slots[0].power == 6, "scrolling leaves book and quick-slot powers independent")
	wheel.choose(1)
	check(casts == [{"id": 1, "power": 2}], "leaf selection carries the chosen power explicitly")
	wheel.handle_event(scroll_event(MOUSE_BUTTON_WHEEL_UP))
	check(model.wheel_power == 2, "scrolling after a final choice cannot alter its pending cast")
	wheel.handle_event(key_event(KEY_SHIFT, false))
	check(not wheel.handle_event(scroll_event(MOUSE_BUTTON_WHEEL_UP)), "a closed wheel leaves normal scrolling available")
	wheel.open_wheel()
	check(model.wheel_power == 2, "reopening the wheel retains its power")
	wheel.choose(4)
	wheel.choose(0)
	check(casts.back() == {"id": 5, "power": 2}, "single-variant utility spells receive the scrolled power")
	wheel.open_wheel()
	for step in range(20): wheel.handle_event(scroll_event(MOUSE_BUTTON_WHEEL_UP))
	check(model.wheel_power == 10, "generic wheel power never exceeds ten")
	for step in range(20): wheel.handle_event(scroll_event(MOUSE_BUTTON_WHEEL_DOWN))
	check(model.wheel_power == 1, "wheel power never falls below one")
	wheel.choose(2)
	wheel.handle_event(key_event(KEY_BRACKETRIGHT))
	wheel.handle_event(scroll_event(MOUSE_BUTTON_WHEEL_UP))
	check(wheel.page == 1 and model.wheel_power == 2, "scrolling Offense adjusts power without changing pages")
	wheel._previous.pressed.emit()
	check(wheel.page == 0 and model.wheel_power == 2, "page buttons still navigate without adjusting power")
	check(casts.size() == 2, "power and page adjustments never cast")
	wheel.free()
	await process_frame

func click_at(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.shift_pressed = true
		root.push_input(event, true)
		await process_frame
