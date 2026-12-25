extends SceneTree
var failures := 0
var checks := 0

func _init() -> void:
	call_deferred("run")

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	root.size = Vector2i(1280, 720)
	var state := root.get_node("AppState")
	state.authenticated = true
	state.local_actor_id = 42
	state.actor_mounts[42] = {"mode": "on_foot", "selected_mount_id": "moor_pony", "mount_id": "",
		"owned_mount_ids": preload("res://src/mounts/mount_profiles.gd").PATHS.keys(), "mount_coats":{}, "blocked_reason": "", "gait": "on_foot"}
	var window: Variant = (load("res://src/ui/mounts_window.gd") as Script).new()
	root.add_child(window)
	var sent: Array[String] = []
	window.send_command = func(text: String) -> void: sent.append(text)
	window.open()
	for frame: int in 4:
		await process_frame
	expect(window.panel.get_rect().end.y <= 680, "mount window fits above the fixed bottom bar")
	expect(window.is_open() and window.cards.size() == 9, "all nine enabled mounts appear")
	expect(window.grid.columns == 3, "mount collection uses a compact three-column grid")
	for card: Variant in window.cards.values():
		expect(card.size.x <= window.scroll.size.x, "mount cards fit horizontally")
	var chips: HBoxContainer = window.swatches
	var coats := preload("res://src/mounts/mount_coats.gd")
	expect(chips.visible and chips.get_child_count() == coats.IDS.size(), "a swatch per coat")
	var base_colour: Color = chips.get_child(0).colour
	for id: String in window.cards:
		window.choose(id)
		var pair: Array = coats.catalogue().originalSwatches.get(id, [])
		expect(pair.size() == 2 and chips.get_child(0).colour == Color(pair[0]), id + " has original swatch colours")
		for index in range(1, coats.IDS.size()):
			var preset := coats.preset(id, coats.IDS[index])
			var chip: Variant = chips.get_child(index)
			expect(chip.colour == Color(preset.colour) and chip.accent == Color(preset.accent)
				and chip.pattern == int(preset.pattern) and chip.tooltip_text == coats.LABELS[coats.IDS[index]],
				id + " swatch matches " + coats.IDS[index])
	window.choose("moor_pony")
	window.search.text = "raptor"
	window.search.text_changed.emit(window.search.text)
	expect(window.cards.jadefeather_raptor.visible and not window.cards.moor_pony.visible, "search filters mounts by name")
	expect(sent.is_empty(), "search never sends a mount command")
	var original_view: SubViewport = window.portraits.jadefeather_raptor.viewport
	var small_height: float = window.portraits.jadefeather_raptor.size.y
	window.inspect_button.pressed.emit()
	for frame: int in 6: await process_frame
	var big: Variant = window.portraits.jadefeather_raptor
	expect(window.grid.columns == 1 and big.size.y > small_height * 2, "inspect fills the collection area")
	expect(big.viewport == original_view and not window.search.visible, "inspection reuses the visible portrait")
	window.turn_bar.get_child(0).pressed.emit()
	expect(is_equal_approx(big.yaw, -22.5), "turn left rotates the staged camera")
	expect(chips.get_child(0).button_pressed and chips.get_child(0).colour != base_colour, "original follows species")
	chips.get_child(3).pressed.emit()
	expect(chips.get_child(3).button_pressed and window.coat_choice.selected == 3, "swatch and menu agree")
	window.coat_choice.item_selected.emit(4)
	expect(chips.get_child(4).button_pressed and not chips.get_child(3).button_pressed, "menu changes the swatch")
	window._choose_coat(3)
	expect(is_equal_approx(big.yaw, -22.5) and big.coat.current == "dappled", "trying a coat preserves view")
	window.turn_bar.get_child(1).pressed.emit()
	expect(is_zero_approx(big.yaw), "reset returns to the card view")
	window.turn_bar.get_child(2).pressed.emit()
	expect(is_equal_approx(big.yaw, 22.5), "turn right rotates the staged camera")
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(-60, 0)
	window.cards.jadefeather_raptor.gui_input.emit(drag)
	expect(big.yaw < 22.5, "drag changes the camera angle")
	var touch := InputEventScreenDrag.new()
	touch.relative = -drag.relative
	window.cards.jadefeather_raptor.gui_input.emit(touch)
	expect(is_equal_approx(big.yaw, 22.5), "touch and mouse have the same rotation scale")
	drag.device = InputEvent.DEVICE_ID_EMULATION
	window.cards.jadefeather_raptor.gui_input.emit(drag)
	expect(is_equal_approx(big.yaw, 22.5), "a touch drag is counted once")
	expect(big.viewport.render_target_update_mode == SubViewport.UPDATE_ONCE, "only one redraw per turn")
	window.inspect_button.pressed.emit()
	for frame: int in 6: await process_frame
	expect(window.search.visible and window.search.text == "raptor" and is_zero_approx(big.yaw), "return restores search and framing")
	expect(window.grid.columns == 3 and big.coat.current == "dappled" and sent.is_empty(), "preview survives inspection locally")
	window.search.text = "rat"
	window.search.text_changed.emit(window.search.text)
	expect(window.cards.giant_rat.visible and not window.cards.moor_pony.visible, "Giant Rat can be found by name")
	window.search.text = "missing mount"
	window.search.text_changed.emit(window.search.text)
	expect(window.empty_label.visible and window.ride.disabled and window.inspect_button.disabled, "empty search cannot ride a hidden selection")
	var drafts: Dictionary = window.coat_drafts.duplicate()
	window._choose_coat(4)
	window._apply_coat()
	expect(window.coat_choice.disabled and chips.get_child(4).disabled and window.apply_coat.disabled
		and drafts == window.coat_drafts and sent.is_empty(), "empty search cannot change or submit a hidden coat")
	window.search.clear()
	window.search.text_changed.emit("")
	for frame: int in 4: await process_frame
	window.choose("golden_plains_horse")
	expect(not window.ride.disabled, "horse can be chosen by this player")
	expect(state.actor_mounts[42].selected_mount_id == "moor_pony", "browsing never predicts server selection")
	window._ride()
	expect(sent == ["#mount ride golden_plains_horse"], "Ride asks server to select and call the chosen horse")
	state.actor_mounts[42].mode = "summoning"
	state.actor_mounts[42].mount_id = "golden_plains_horse"
	state.state_changed.emit(&"mount_states")
	for frame: int in 4:
		await process_frame
	expect(window.panel.get_rect().end.y <= 680, "calling status keeps the window above the bottom bar")
	state.actor_mounts[42].mode = "on_foot"
	state.actor_mounts[42].mount_id = ""
	state.state_changed.emit(&"mount_states")
	window._dismount()
	expect(sent.size() == 1, "disabled dismount never starts an unintended call")
	state.actor_mounts[42].mode = "mounted"
	state.actor_mounts[42].mount_id = "golden_plains_horse"
	state.actor_mounts[42].selected_mount_id = "golden_plains_horse"
	state.state_changed.emit(&"mount_states")
	expect(window.ride.disabled and not window.dismount.disabled, "mounted snapshot confirms horse and enables dismount")
	window.choose("moor_pony")
	window._ride()
	expect(sent.back() == "#mount ride moor_pony", "mounted rider can switch back to pony")
	window.choose("crystalback_tortoise")
	window._ride()
	expect(sent.back() == "#mount ride crystalback_tortoise", "third mount uses the same authoritative selection command")
	window.choose("rabbit")
	window._ride()
	expect(sent.back() == "#mount ride rabbit", "rabbit uses normal authoritative switching")
	window.choose("jadefeather_raptor")
	window._ride()
	expect(sent.back() == "#mount ride jadefeather_raptor", "raptor uses normal authoritative switching")
	window.choose("giant_rat")
	window._ride()
	expect(sent.back() == "#mount ride giant_rat", "Giant Rat uses normal authoritative switching")
	state.actor_mounts[42].mount_id = "giant_rat"
	state.actor_mounts[42].selected_mount_id = "giant_rat"
	state.state_changed.emit(&"mount_states")
	expect(window.status.text == "Riding Giant Rat" and window.ride.disabled, "server snapshot confirms riding the Giant Rat")
	for id: String in ["cave_salamander","lantern_stag","cheetah"]:
		window.choose(id)
		window._ride()
		expect(sent.back() == "#mount ride "+id,"new mount uses production ride command")
	window._choose_coat(3)
	expect(window.portraits.cheetah.coat.current == "dappled" and not window.apply_coat.disabled,"coat preview is available")
	expect(not state.actor_mounts[42].mount_coats.has("cheetah"),"preview does not predict server confirmation")
	window._apply_coat()
	expect(sent.back() == "#mount coat cheetah dappled","apply asks server to save coat")
	state.actor_mounts[42].mount_coats.cheetah = "dappled"
	state.state_changed.emit(&"mount_states")
	expect(window.apply_coat.disabled,"confirmed coat no longer needs applying")
	window._dismount()
	expect(sent.back() == "#mount", "Dismount uses normal server command")
	state.actor_mounts[42].blocked_reason = "combat"
	state.state_changed.emit(&"mount_states")
	expect(window.ride.disabled, "server combat block disables switching")
	root.size = Vector2i(596, 720)
	root.content_scale_size = Vector2i(596, 720)
	for frame: int in 8: await process_frame
	expect(not chips.visible and window.coat_choice.visible and window.coat_choice.selected == 3,
		"narrow window keeps the selected coat and readable menu")
	root.size = Vector2i(800,720)
	root.content_scale_size = Vector2i(800,720)
	for frame: int in 8: await process_frame
	expect(chips.visible and chips.get_child(3).button_pressed, "swatches return on a larger screen")
	expect(window.panel.get_global_rect().end.x <= 704, "compact mount grid fits a smaller game window")
	for card: Variant in window.cards.values():
		expect(card.size.x <= window.scroll.size.x, "all mounts fit horizontally in smaller windows")
	state.actor_mounts[42].selected_mount_id = "giant_rat"
	window.close()
	window.open()
	for frame: int in 8: await process_frame
	var card_rect: Rect2 = window.cards["giant_rat"].get_global_rect()
	var scroll_rect: Rect2 = window.cards["giant_rat"].get_parent().get_parent().get_global_rect()
	expect(scroll_rect.encloses(card_rect), "reopening reveals the saved Giant Rat card on small screens")
	root.size = Vector2i(1024,610)
	root.content_scale_size = Vector2i(1024,610)
	for frame: int in 8: await process_frame
	for card: Variant in window.cards.values():
		expect(card.size.x <= window.scroll.size.x, "shorter game windows keep readable cards")
	window.inspect_button.pressed.emit()
	for frame: int in 6: await process_frame
	expect(window.panel.get_rect().end.y <= 570 and window.grid.columns == 1, "inspect fits a short window")
	window.close()
	window.open()
	for frame: int in 6: await process_frame
	expect(window.search.visible and window.grid.columns == 3, "new visit opens the collection")
	window.close()
	expect(not window.is_open(), "window closes")
	for portrait: Variant in window.portraits.values():
		expect(portrait.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "closed window stops portrait rendering")
	window.free()
	state.actor_mounts.clear()
	state.authenticated = false
	print("MOUNTS_WINDOW_CHECKS ", checks, " failures=", failures)
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	quit(1 if failures else 0)
