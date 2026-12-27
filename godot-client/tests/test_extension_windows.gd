extends SceneTree
## Guards the nine Eloria extension windows.
##
## Each is driven by one server-push state packet and renders that snapshot and
## nothing else. Every payload below is the exact output of the server's own
## builder in eloria/protocol.py, so a window can only pass here if it is
## reading what the real server sends.

var failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var main: Control = (load("res://src/app/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(main)
	await process_frame
	var game_view: Control = main.get_node("GameView") as Control
	game_view.show()
	(main.get_node("LoginPanel") as Control).hide()
	var app_state: Node = root.get_node("/root/AppState")
	app_state.set("authenticated", true)
	var windows: Control = main.get("extension_windows") as Control
	var resource_rail: Control = main.get_node("GameView/ResourceHud") as Control
	if not _expect(windows != null, "the extension windows are built"):
		quit(failures)
		return
	await process_frame
	# These assertions cover the original extension-window presentation. Keep
	# HUD presets from restyling its parchment or hiding objectives and party.
	var workspace: Control = main.get("hud_workspace")
	workspace.set_process(false)
	workspace.model.working.legacy = true
	workspace.model.working.parts.objectives.enabled = true
	workspace.model.working.parts.party.enabled = true
	workspace.apply_layout()
	await process_frame

	# Nothing is on screen until the server sends something.
	_expect(not windows.has_open_window(),
		"no extension window opens itself")
	_expect(not windows.navigation_label.visible
		and not windows.combat_panel.visible and not windows.events_panel.visible,
		"the always-on readouts stay hidden until the server reports state")

	# 230 navigation HUD.
	app_state.call("_on_packet", 230, _hex(
		"010203e1010c00666f75725f676174657300526565642062616e6b00"))
	await process_frame
	_expect(windows.navigation_label.visible
		and windows.navigation_label.text.contains("Reed bank")
		and windows.navigation_label.text.contains("770")
		and windows.navigation_label.text.contains("12"),
		"the navigation HUD names the waypoint, its tile and the distance: "
			+ windows.navigation_label.text)
	app_state.call("_on_packet", 230, _hex("000000000000000000"))
	await process_frame
	_expect(not windows.navigation_label.visible,
		"clearing the waypoint hides the navigation HUD rather than freezing it")

	# 227 combat HUD, including the defeat that ends the engagement.
	# Saved player preferences must not suppress this fixture's combat window.
	windows.call("set_combat_hud_enabled", true)
	app_state.call("_on_packet", 227, _hex(
		"016600120014001e002c00050052656564686f726e205374616700"))
	await process_frame
	_expect(windows.combat_panel.visible
		and windows.combat_target.text == "Reedhorn Stag"
		and is_equal_approx(windows.combat_player_bar.value, 18.0)
		and is_equal_approx(windows.combat_player_bar.max_value, 20.0)
		and is_equal_approx(windows.combat_target_bar.value, 30.0)
		and is_equal_approx(windows.combat_target_bar.max_value, 44.0)
		and windows.combat_player_hp.text == "18 / 20"
		and windows.combat_target_hp.text == "30 / 44"
		and windows.combat_event.text.contains("5"),
		"the combat HUD shows both health bars and the outcome")
	app_state.call("_on_packet", 227, _hex(
		"046600120014000000 2c00000052656564686f726e205374616700".replace(" ", "")))
	await process_frame
	# The box reports a fight and then has nothing left to say, so a defeat
	# leaves it up for its hold and fades it rather than vanishing mid-blow.
	_expect(windows.combat_panel.visible,
		"a defeat leaves the last frame up for the box's hold")
	windows.set("_combat_expiry_msec",
		Time.get_ticks_msec() - windows.COMBAT_FADE_MSEC - 1)
	windows.call("_process", 0.0)
	_expect(not windows.combat_panel.visible
		and is_equal_approx(windows.combat_panel.modulate.a, 1.0),
		"the combat box fades out once its hold has run out")
	# Pinned, it stays regardless; dismissed, it does not come back until the
	# settings panel puts it back.
	windows.call("set_combat_hud_pinned", true)
	_expect(windows.combat_panel.visible,
		"pinning the combat box keeps it on screen")
	windows.call("set_combat_hud_enabled", false)
	_expect(not windows.combat_panel.visible,
		"dismissing the combat box from its own menu hides it")
	windows.call("set_combat_hud_enabled", true)
	windows.call("set_combat_hud_pinned", false)
	windows.combat_panel.hide()

	# 232 special events.
	app_state.call("_on_packet", 232, _hex(
		"4861727665737420666573746976616c0050686173652032206f66203300"))
	await process_frame
	_expect(windows.events_panel.visible
		and windows.events_panel.size.y < 80.0
		and windows.events_text.text.contains("Harvest festival")
		and windows.events_text.text.contains("Phase 2 of 3"),
		"the special-event panel shows every line the server sent")
	(windows.events_panel.find_child("Dismiss", true, false) as Button).pressed.emit()
	windows.call("_sync_events")
	_expect(not windows.events_panel.visible, "resync respects a dismissed notice")
	var hunt_notice := "World boss · The Russet King".to_utf8_buffer()
	hunt_notice.append(0)
	hunt_notice.append_array("Landfall (396, 377) · #event_status".to_utf8_buffer())
	hunt_notice.append(0)
	app_state.call("_on_packet", 232, hunt_notice)
	await process_frame
	await process_frame
	_expect(windows.events_panel.visible and windows.events_panel.size.y < 80.0,
		"a new hunt phase reopens a compact notice clear of the chat input")
	app_state.call("_on_packet", 232, PackedByteArray([0]))
	await process_frame
	_expect(not windows.events_panel.visible,
		"an empty payload clears the panel rather than leaving stale text")

	# 224 quest journal.
	app_state.call("_on_packet", 224, _hex(
		"01000001000000030000004b696c6c205468656d20416c6c0044656665617420332"
		+ "07261747300466f757220476174657300"))
	await process_frame
	windows.toggle_quest_journal()
	await process_frame
	_expect(windows.quest_panel.visible and windows.quest_list.item_count == 1
		and windows.quest_list.get_item_text(0).contains("Kill Them All")
		and windows.quest_list.get_item_text(0).contains("1/3"),
		"the quest journal lists the entry with its progress")
	_expect(windows.quest_detail.text.contains("Defeat 3 rats")
		and windows.quest_detail.text.contains("Four Gates"),
		"selecting a quest shows its objective and location")
	var quest_frame := windows.quest_panel.get_theme_stylebox("panel") as StyleBoxTexture
	var quest_page_panel := windows.quest_panel.get_node(
		"Body/QuestColumns/QuestDetailSide/QuestParchment") as PanelContainer
	var quest_page := quest_page_panel.get_theme_stylebox("panel") as StyleBoxFlat
	var quest_page_texture := (quest_page_panel.get_node("ParchmentTexture")
		as PanelContainer).get_theme_stylebox("panel") as StyleBoxTexture
	_expect(str(windows.quest_panel.get_meta(&"visual_style", ""))
			== "eloria_field_journal"
		and quest_frame != null and quest_page != null
		and quest_page_texture != null
		and quest_frame.texture == windows.QUEST_CARVED_FRAME_TEXTURE
		and quest_page_texture.texture == windows.QUEST_PARCHMENT_TEXTURE
		and (windows.quest_panel.get_node("JournalBackdrop") as ColorRect).color
			.get_luminance() < 0.1,
		"the quest journal uses a carved brass frame around textured parchment")
	var quest_close := windows.quest_panel.get_node("Body/Header/Close") as Button
	var close_normal := quest_close.get_theme_stylebox("normal") as StyleBoxFlat
	var track_normal := windows.quest_track_button.get_theme_stylebox(
		"normal") as StyleBoxFlat
	_expect(close_normal != null and track_normal != null
		and close_normal.corner_radius_top_left >= 8
		and track_normal.corner_radius_top_left >= 8
		and close_normal.shadow_size >= 2 and track_normal.shadow_size >= 2,
		"the oxblood quest controls are rounded and raised rather than flat")
	_expect(windows.quest_panel.size.y >= 620.0
		and windows.quest_panel.position.x <= 32.0
		and windows.quest_count.text == "1 ACTIVE",
		"the quest log is a tall left-side journal with a live count")
	_expect(windows.quest_detail.text.contains("QUEST OBJECTIVES")
		and windows.quest_detail.text.contains("LOCATION")
		and windows.quest_detail.text.contains("PROGRESS"),
		"the parchment gives objective, location, and progress distinct hierarchy")

	# Tracking a quest. Which quest to watch is the player's own choice about
	# their screen; everything shown about it is the server's journal entry.
	_expect(not windows.tracked_quest.visible,
		"nothing is tracked until the player asks for it")
	windows._on_quest_track_pressed()
	await process_frame
	_expect(windows.tracked_quest.visible
		and windows.tracked_quest.get("heading").text == "Kill Them All"
		and windows.tracked_quest_text.text.contains("Defeat 3 rats")
		and windows.tracked_quest_text.text.contains("Progress: 1 / 3")
		and windows.tracked_quest_text.text.contains("Four Gates"),
		"the tracked readout states the quest, the objective and the progress")
	var tracked_rect: Rect2 = windows.tracked_quest.get_global_rect()
	_expect(tracked_rect.position.x >= 0.0 and tracked_rect.end.y <= 720.0
		and not tracked_rect.intersects(resource_rail.get_global_rect()),
		"the tracked readout fits 1280x720 clear of the resource rail")
	_expect(str(windows.tracked_quest.get_meta(&"visual_style", ""))
			== "compact_quest_tracker"
		and windows.tracked_quest.has_method("apply_presentation")
		and not windows.tracked_quest.get("details").visible,
		"the pinned tracker uses the shared slim card with optional full instructions")
	_expect(tracked_rect.position.x >= 1280.0 * 0.5
		and tracked_rect.end.x <= 1280.0 - windows.RESERVED_RIGHT_RAIL,
		"the tracked card sits upper-right immediately left of the resource rail")
	var short_tracker_height: float = windows.tracked_quest.size.y
	var long_quest: Dictionary = (app_state.get("quest_journal") as Array)[0].duplicate(true)
	long_quest["objective"] = ("Search the fallen waystones along the northern road.\n"
		+ "Ask the three wardens what they saw.\n"
		+ "Return with the recovered sigil before nightfall.")
	(app_state.get("quest_journal") as Array).assign([long_quest])
	windows.call("_sync_tracked_quest")
	await process_frame
	await process_frame
	_expect(not windows.tracked_quest.get("details").visible
		and windows.tracked_quest.size.y <= windows.QUEST_TRACKER_MAX_HEIGHT
		and windows.tracked_quest.get("objective").text == "Search the fallen waystones along the northern road."
		and windows.tracked_quest_text.text.contains("Return with the recovered sigil"),
		"long prose stays in full Instructions while the slim card keeps its current task"
			+ " (short %.1f, long %.1f)" % [short_tracker_height,windows.tracked_quest.size.y])
	windows._on_tracked_quest_compact(true)
	workspace.model.working.legacy = false
	workspace.apply_layout(); workspace._process(0)
	await process_frame; await process_frame
	_expect(windows._tracked_quest_compact and windows.tracked_quest.size.y < 70
		and windows.tracked_quest_text.text.contains("Return with the recovered sigil"),
		"modern HUD presets preserve natural ribbon height and the full instruction record")
	workspace.model.working.legacy = true
	workspace.apply_layout()
	windows._on_tracked_quest_compact(false)
	# The server restates the journal with the quest ready to turn in.
	app_state.call("_on_packet", 224, _hex(
		"01000103000000030000004b696c6c205468656d20416c6c00446566656174203"
		+ "3207261747300466f757220476174657300"))
	await process_frame
	_expect(windows.tracked_quest.visible
		and windows.tracked_quest_text.text.contains("Ready to turn in"),
		"the readout follows the server rather than the moment it was pinned")
	# A quest the server stops listing stops being tracked.
	app_state.call("_on_packet", 224, _hex("0000"))
	await process_frame
	_expect(not windows.tracked_quest.visible,
		"a quest the server no longer lists is no longer tracked")
	app_state.call("_on_packet", 224, _hex(
		"01000001000000030000004b696c6c205468656d20416c6c0044656665617420332"
		+ "07261747300466f757220476174657300"))
	await process_frame
	_expect(not windows.tracked_quest.visible,
		"the readout does not come back on its own when the quest returns")
	await _journal_round(app_state, windows)
	if "--quest-tracker-only" in OS.get_cmdline_user_args():
		print("Extension quest tracker subset: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
		main.queue_free(); await process_frame; quit(failures); return

	# 229 mail.
	app_state.call("_on_packet", 229, _hex(
		"01000300000000f1536500416c6963650048656c6c6f004d656574206d6520617420"
		+ "74686520676174652e00"))
	await process_frame
	windows.toggle_mail()
	await process_frame
	_expect(windows.mail_panel.visible and not windows.quest_panel.visible,
		"opening one window closes the other: they are mutually exclusive")
	_expect(windows.mail_list.item_count == 1
		and windows.mail_list.get_item_text(0).begins_with("*")
		and windows.mail_body.text.contains("Meet me at the gate."),
		"the inbox marks unread mail and shows the selected body")

	# Packet 225 from the server for a Leather Helm in the backpack
	# with a Twilight Helm equipped. This includes a two-value armor range.
	app_state.call("_on_packet", 225, _hex(
		"bf0001000000004c6561746865722048656c6d0041726d6f7200686561640041207072"
		+ "6f746563746976652068656c6d65742077697468207374697463686564206c65617468"
		+ "65722e0041726d6f7220322d352c20446566656e7365202d312c205765696768742031"
		+ "3420454d55005477696c696768742048656c6d0041726d6f72202b302f2d322c204465"
		+ "66656e7365202d312c204d616769632050726f74656374696f6e202d322c204d617820"
		+ "4574686572202d382c20576569676874202b313020454d5500"))
	await process_frame
	var inspection: Control = main.inventory_workspace
	_expect(windows.detail_panel.visible
		and inspection.inspection_title.text.contains("Leather Helm")
		and inspection.inspection_text.text.contains("A protective helmet with stitched leather.")
		and inspection.inspection_text.text.contains("Twilight Helm")
		and inspection.inspection_text.text.contains("Armor +0/-2, Defense -1"),
		"item detail shows the description and the equipped-item comparison")

	# 223 merchant.
	app_state.call("_on_packet", 223, _hex(
		"5b00fa0000001400000050000000010053616c696e61000000280000000c00000005"
		+ "000000140053756e6c65616600"))
	await process_frame
	_expect(windows.merchant_panel.visible
		and windows.merchant_header.text.contains("Salina")
		and windows.merchant_totals.text.contains("Gold: 250 gc")
		and windows.merchant_list.item_count == 1
		and windows.merchant_list.get_item_text(0).contains("40"),
		"the merchant window shows the NPC, the purse and the buy price")
	windows._on_merchant_mode("sell")
	await process_frame
	_expect(windows.merchant_list.get_item_text(0).contains("12"),
		"switching to sell shows the sell price instead")
	windows._on_merchant_mode("buy")
	_expect(windows.merchant_quantity is LineEdit,
		"merchant quantity is directly editable")
	windows.merchant_quantity.text = "37"
	_expect(windows._merchant_trade_command() == "#shop buy 91 0 37",
		"buy sends an exact typed quantity outside the old preset ladder")
	windows._on_merchant_mode("sell")
	_expect(windows.merchant_quantity.text == "1",
		"switching to a backpack selection resets the previous buy quantity")
	windows.merchant_quantity.text = "37"
	_expect(windows._merchant_trade_command() == "#shop sell 91 0 37",
		"sell sends the exact quantity typed for the backpack selection")
	for invalid: String in ["", "0", "-3", "2.5", "abc", "1000001"]:
		windows.merchant_quantity.text = invalid
		_expect(windows._merchant_trade_command().is_empty(),
			"invalid merchant quantity cannot submit: " + invalid)
	windows.merchant_quantity.text = "1"
	windows._on_merchant_mode("buy")

	# 222 marketplace.
	app_state.call("_on_packet", 222, _hex(
		"00fa000000030000000100070000000c0000002300000058020000140053756e6c65"
		+ "616600416c69636500"))
	await process_frame
	_expect(windows.market_panel.visible
		and windows.market_header.text.contains("250")
		and windows.market_header.text.contains("3")
		and windows.market_list.item_count == 1
		and windows.market_list.get_item_text(0).contains("Sunleaf")
		and windows.market_list.get_item_text(0).contains("Alice"),
		"the exchange shows gold, escrow and the listing")
	_expect(int(windows.market_list.get_item_metadata(0)) == 7,
		"a listing row carries the server's listing id, not its row index")
	_expect(not windows.market_search_row.visible and not windows.market_page_row.visible,
		"an older server's single page offers no search or paging it cannot serve")

	# market_window_v2, browse: page 2 of a "lea" search, one row the player's own.
	app_state.call("_on_packet", 222, _hex(
		"00fa000000040000000200070000000c0000002300000058020000140053756e6c65"
		+ "616600416c6963650009000000020000002800000000828b011800536c6174650077"
		+ "72656e001400000039000000146c656100015075726368617365642053756e6c6561"
		+ "6620666f7220373020476f6c6420436f696e732e000001020003000000180001536c"
		+ "617465000100000014000253756e6c65616600"))
	await process_frame
	_expect(windows.market_search_row.visible and windows.market_search.text == "lea"
		and windows.market_page_row.visible
		and windows.market_page_label.text.contains("21–22 of 57")
		and not windows.market_previous.disabled and not windows.market_next.disabled,
		"a paged state says where the page sits and offers both directions: "
			+ windows.market_page_label.text)
	_expect(windows.market_status.text == "Purchased Sunleaf for 70 Gold Coins.",
		"the server's answer is stated in the window")
	_expect(windows.market_list.item_count == 2
		and windows.market_list.get_item_text(0).contains("Alice")
		and windows.market_list.get_item_text(0).contains("10 minutes left")
		and windows.market_list.get_item_text(1).contains("your listing")
		and windows.market_list.get_item_text(1).contains("300 days left"),
		"rows say who sells and how long is left: "
			+ windows.market_list.get_item_text(1))
	_expect(windows.market_buy.visible and not windows.market_renew.visible
		and not windows.market_sell.visible and windows.market_quantity_box.visible
		and not windows.market_returns_box.visible,
		"browsing offers a quantity and Buy, nothing else")
	windows.market_list.select(0)
	windows._on_market_selected(0)
	windows.market_quantity.text = "3"
	windows._sync_market_footer()
	_expect(windows._market_buy_command() == "#auction buy 7 3"
		and windows.market_buy.text == "Buy 3"
		and windows.market_totals.text.contains("105"),
		"a partial buy sends the typed quantity and states its cost: "
			+ windows.market_totals.text)
	for invalid_quantity: String in ["", "0", "13", "2.5", "abc"]:
		windows.market_quantity.text = invalid_quantity
		windows._sync_market_footer()
		_expect(windows._market_buy_command().is_empty() and windows.market_buy.disabled,
			"an invalid quantity cannot buy: " + invalid_quantity)
	windows._market_set_all()
	_expect(windows._market_buy_command() == "#auction buy 7 12",
		"All asks for the whole listing")
	windows.market_list.select(1)
	windows._on_market_selected(1)
	_expect(windows._market_buy_command().is_empty() and windows.market_buy.disabled,
		"the player's own listing cannot be bought from the window")
	_expect(windows._market_view_command("browse", 40, "  lea  ") == "#auction ui browse 40 lea"
		and windows._market_view_command("mine", 0, "") == "#auction ui mine 0"
		and windows._market_view_command("browse", -20, "iron ore") == "#auction ui browse 0 iron ore",
		"paging and search ask for a page by offset and words")

	# My listings, first away from the Exchange, then beside its clerk.
	var mine := _hex(
		"013c05000004000000020009000000020000002800000000828b015700536c617465"
		+ "005772656e000c000000050000001200000080f40300100053756e6c656166005772"
		+ "656e000000000002000000140000000101020003000000570001536c617465000100"
		+ "000010000253756e6c65616600")
	app_state.call("_on_packet", 222, mine)
	await process_frame
	_expect(windows.market_collect.disabled and windows.market_tabs["sell"].disabled,
		"listings alone do not grant access to the Exchange")
	var access := {"view":"mine", "filters":{}, "history":[], "categories":[], "types":[], "can_trade":true}
	app_state.call("_on_packet", 222, mine + JSON.stringify(access).to_utf8_buffer() + PackedByteArray([0]))
	await process_frame
	_expect(windows.market_renew.visible and windows.market_cancel.visible
		and not windows.market_buy.visible and not windows.market_quantity_box.visible,
		"My listings offers Renew and Cancel instead of Buy")
	_expect(windows.market_list.item_count == 2
		and not windows.market_list.get_item_text(0).contains("Wren")
		and windows.market_list.get_item_text(1).contains("3 days left"),
		"my rows say how long each has left")
	_expect(windows.market_returns_box.visible and windows.market_returns.item_count == 2
		and windows.market_returns.get_item_text(0).contains("expired")
		and windows.market_returns.get_item_text(1).contains("canceled"),
		"expired and canceled items are shown waiting in return escrow")
	_expect(not windows.market_collect.disabled
		and windows.market_header.text.contains("4"),
		"Collect is offered while something waits")
	_expect(windows.market_list.get_selected_items() == PackedInt32Array([0])
		and windows._market_listing_command("renew") == "#auction renew 9",
		"renew names the selected listing")
	windows.market_list.select(1)
	windows._on_market_selected(1)
	_expect(windows._market_listing_command("cancel") == "#auction cancel 12"
		and windows.market_selection.text.contains("3 days"),
		"cancel names the selected listing, whose expiry is spelled out")

	# Sell: the pack by name, never a slot number typed by hand.
	var saved_inventory: Dictionary = (app_state.get("inventory") as Dictionary).duplicate(true)
	var saved_names: Dictionary = (app_state.get("inventory_names") as Dictionary).duplicate()
	app_state.set("inventory", {
		0: {"slot": 0, "image_id": 0, "quantity": 500},
		3: {"slot": 3, "image_id": 16, "quantity": 10},
		7: {"slot": 7, "image_id": 18, "quantity": 4},
		40: {"slot": 40, "image_id": 13, "quantity": 1}})
	app_state.set("inventory_names", {0: "Gold Coins", 3: "Sunleaf", 7: "Iron Ore",
		40: "Fox Fur"})
	windows._on_market_tab("sell")
	await process_frame
	_expect(windows.market_list.item_count == 2
		and windows.market_list.get_item_text(0).begins_with("Sunleaf")
		and windows.market_list.get_item_text(1).begins_with("Iron Ore")
		and windows.market_sell.visible and windows.market_price_box.visible
		and not windows.market_search_row.visible,
		"Sell lists the pack by name, without gold or what is worn")
	_expect(windows.market_quantity.text == "10" and windows._market_sell_command().is_empty()
		and windows.market_sell.disabled,
		"the whole stack is offered, and nothing lists until it is priced")
	windows.market_price.text = "25"
	windows._sync_market_footer()
	_expect(windows._market_sell_command() == "#auction sell 3 10 25"
		and not windows.market_sell.disabled and windows.market_totals.text.contains("250"),
		"listing sends the slot the server knows, the quantity and the unit price")
	for invalid_price: String in ["0", "-5", "abc", "2000000001"]:
		windows.market_price.text = invalid_price
		windows._sync_market_footer()
		_expect(windows._market_sell_command().is_empty(),
			"an invalid price cannot list: " + invalid_price)
	windows.market_price.text = "25"
	windows.market_quantity.text = "11"
	_expect(windows._market_sell_command().is_empty(),
		"no more can be listed than the pack holds")
	app_state.set("inventory", saved_inventory)
	app_state.set("inventory_names", saved_names)
	_expect(windows._market_time_left(2 * 86400) == "2 days left"
		and windows._market_time_left(86400 + 5) == "1 day left"
		and windows._market_time_left(5 * 3600) == "5 hours left"
		and windows._market_time_left(30) == "under 2 minutes left",
		"remaining time reads in the largest whole unit")

	# 241 the completed-quest archive: the half of the journal that answers
	# "what have I done", which no client-side log could survive a reinstall.
	windows.close_all()
	_expect(not windows.has_open_window(), "the item card and shop close before opening the journal")
	app_state.call("_on_packet", 241, _hex(
		"0200426567696e6e6572205475746f7269616c0049736c61205072696d6100596f75"
		+ "206c6561726e656420746f206d6f76652c2066696768742c2067617468657220616e"
		+ "64206d69782e00546865205765737465726e20526f6164004e796d6172610059"
		+ "6f752077616c6b65642074686520726f6164207765737420616e642063616d652062"
		+ "61636b2e00"))
	windows.toggle_quest_journal()
	await process_frame
	_expect(windows.quest_done_button.text.contains("2"),
		"the completed tab counts what the server says is finished")
	windows._on_quest_view(true)
	await process_frame
	_expect(windows.quest_list.item_count == 2
		and windows.quest_list.get_item_text(0).contains("Beginner Tutorial")
		and windows.quest_detail.text.contains("You learned to move")
		and windows.quest_track_button.disabled,
		"the completed view lists finished quests and cannot track them")
	windows._on_quest_view(false)
	await process_frame
	_expect(not windows.quest_done_button.button_pressed
		and windows.quest_active_button.button_pressed,
		"switching back to active leaves exactly one view selected")
	# Pressing the tab that is already down must not leave the window blank.
	windows._on_quest_view(false)
	await process_frame
	_expect(windows.quest_active_button.button_pressed,
		"pressing the selected tab keeps it selected")
	windows.close_all()

	# 240 party. The window's job is the member who is not on your screen, so
	# what matters is that an absent one is still drawn and still says so.
	app_state.call("_on_packet", 240, _hex(
		"0102037800b40028003c000003e0014b656c6c616e00666f75725f67617465730004"
		+ "5a0096000a0037009a00b6004d6172656e006d6972726f72686f6c6400000000"))
	await process_frame
	_expect(windows.party_panel.visible
		and windows.party_rows.get_child_count() == 2
		and windows.party_header.text.contains("1 of 2"),
		"the party window draws every member and counts who is online")
	var absent_row: Control = windows.party_rows.get_child(1) as Control
	_expect(_row_text(absent_row).contains("Maren")
		and _row_text(absent_row).contains("offline"),
		"an offline member keeps their row and is named as offline")
	var leader_row: Control = windows.party_rows.get_child(0) as Control
	_expect(bool(leader_row.get_meta("leader", false))
		and leader_row.tooltip_text.contains("four_gates"),
		"the leader is marked and their location is stated")
	var leader_health: ProgressBar = leader_row.get_node("Vitals/Health") as ProgressBar
	_expect(is_equal_approx(leader_health.value, 120.0)
		and is_equal_approx(leader_health.max_value, 180.0),
		"a member's health bar reads the server's numbers")

	# An invitation with no party is a real state: the window has to appear to
	# carry the answer buttons, with nothing else in it.
	app_state.call("_on_packet", 240, _hex("00004b656c6c616e004b00"))
	await process_frame
	_expect(windows.party_panel.visible and windows.party_invite_row.visible
		and windows.party_invite_label.text.contains("Kellan")
		and windows.party_rows.get_child_count() == 0,
		"a pending invitation opens the window with no members in it")

	# And the party going away closes it rather than leaving a stale roster.
	app_state.call("_on_packet", 240, _hex("0000000000"))
	await process_frame
	_expect(not windows.party_panel.visible and not windows.party_invite_row.visible,
		"no party and no invitation hides the window")

	# Bounds and the fixed resource rail, for every window at once.
	for panel: PanelContainer in [windows.combat_panel, windows.events_panel,
			windows.quest_panel, windows.mail_panel, windows.detail_panel,
			windows.merchant_panel, windows.market_panel, windows.party_panel]:
		var was_visible: bool = panel.visible
		panel.show()
		await process_frame
		var rect: Rect2 = panel.get_global_rect()
		_expect(rect.position.x >= 0.0 and rect.position.y >= 0.0
			and rect.end.x <= 1280.0 and rect.end.y <= 720.0,
			"%s fits within 1280x720 (%s)" % [panel.name, rect])
		_expect(not rect.intersects(resource_rail.get_global_rect()),
			"%s does not cover the fixed resource rail" % panel.name)
		panel.visible = was_visible
	var navigation_rect: Rect2 = windows.navigation_label.get_global_rect()
	_expect(navigation_rect.end.x <= 1280.0
		and not navigation_rect.intersects(resource_rail.get_global_rect()),
		"the navigation readout stays clear of the resource rail")

	# The cancel cascade: server-opened windows first, then the player's own.
	windows.close_all()
	app_state.call("_on_packet", 224, _hex("0000"))
	windows.toggle_quest_journal()
	app_state.call("_on_packet", 225, _hex("00000000000000410042004300440045004600470"
		+ "0"))
	await process_frame
	_expect(windows.detail_panel.visible and windows.quest_panel.visible,
		"a server-opened window does not close one the player opened")
	var escape: InputEventKey = InputMap.action_get_events(
		"cancel")[0].duplicate() as InputEventKey
	escape.pressed = true
	main.call("_unhandled_input", escape)
	await process_frame
	_expect(not windows.detail_panel.visible and windows.quest_panel.visible,
		"cancel closes the server-opened window first")
	main.call("_unhandled_input", escape)
	await process_frame
	_expect(not windows.quest_panel.visible,
		"a second cancel closes the window the player opened")

	# Disconnecting clears every window rather than leaving another session's
	# state on screen.
	app_state.call("_on_packet", 223, _hex(
		"5b00fa0000001400000050000000010053616c696e61000000280000000c00000005"
		+ "000000140053756e6c65616600"))
	await process_frame
	_expect(windows.merchant_panel.visible, "the merchant window is open")
	app_state.call("_on_connection_state_changed", "disconnected")
	await process_frame
	_expect(not windows.has_open_window() and not windows.navigation_label.visible
		and not windows.combat_panel.visible and not windows.events_panel.visible,
		"a disconnect clears every extension window")

	print("extension window tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	main.queue_free()
	await process_frame
	quit(failures)

## Every Label under one member row, joined. The row is built from several
## controls, so asserting against any single one of them would pin the layout
## rather than what the row says.
func _row_text(row: Control) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for child: Node in row.get_children():
		if child is Label:
			parts.append((child as Label).text)
		elif child is Container:
			parts.append(_row_text(child as Control))
	return " ".join(parts)

## The journal as somewhere to look: a record strip from the achievements
## catalog, people with work when nothing is in hand, a newly accepted
## quest pinned by itself, and a window that fits a 150% interface scale.
func _journal_round(app_state: Node, windows: Control) -> void:
	var strip: Label = windows.quest_record_strip
	if not windows.quest_panel.visible:
		windows.toggle_quest_journal()
	await process_frame
	_expect(strip != null and not strip.visible, "no record strip before a catalog has arrived")
	var rows := [["errand_run", 1, 1], ["isle_stories_three", 3, 3], ["isle_stories_all", 12, 20],
		["long_hunt_first", 1, 1], ["long_hunt_bailiff", 1, 1], ["long_hunt_column_1", 9, 15],
		["long_hunt_all", 9, 75], ["contracts_first", 1, 1], ["contracts_hand", 31, 40],
		["contracts_fixture", 31, 120]]
	app_state.call("_on_packet", 219, _catalogue(rows))
	await process_frame
	_expect(strip.visible and strip.text == "Isle stories 12 / 20 · Long Hunt 9 / 75 · Contracts 31",
		"the record strip states the three counts: " + strip.text)
	var header: Control = windows.quest_panel.get_node("Body/Header")
	var record: Control = strip.get_parent()
	_expect(record.get_parent() == header.get_parent() and record.get_index() == header.get_index() + 1
			and strip.get_index() == 0 and windows.rumour_button.get_parent() == record,
		"the record and Rumours share the row directly under the journal's header")
	# What a count is out of is the catalog's number, not the client's.
	rows[2] = ["isle_stories_all", 13, 23]
	rows[6] = ["long_hunt_all", 10, 90]
	rows[9] = ["contracts_fixture", 120, 120]
	app_state.call("_on_packet", 219, _catalogue(rows))
	await process_frame
	_expect(strip.text == "Isle stories 13 / 23 · Long Hunt 10 / 90 · Contracts 120+",
		"the totals follow the catalog, and a count at its last rung says it may be more: " + strip.text)
	app_state.call("_on_packet", 219, _catalogue([["errand_run", 1, 1], ["contracts_first", 1, 1]]))
	await process_frame
	_expect(strip.visible and strip.text == "Contracts 1+", "a catalog with one family shows one: " + strip.text)
	app_state.call("_on_packet", 219, _catalogue([["errand_run", 1, 1]]))
	await process_frame
	_expect(not strip.visible, "and one with none shows no strip")
	app_state.call("_on_packet", 219, _catalogue(rows))

	# Nothing in hand: the people in view who have work, by name.
	app_state.call("_on_packet", 224, _hex("0000"))
	await process_frame
	_expect(windows.quest_detail.text.contains("No active quests."), "an empty journal with nobody about says so")
	var actors: Dictionary = app_state.get("actors")
	actors[10] = {"name": "Nash", "kind": 2}
	actors[11] = {"name": "Mara [Vell]", "kind": 2}
	app_state.call("_on_packet", 199, PackedByteArray([3, 0, 10, 0, 11, 0, 12, 0]))
	await process_frame
	_expect(windows.quest_detail.text.contains("Nearby with work for you")
		and windows.quest_detail.text.contains("Mara [lb]Vell], Nash")
		and not windows.quest_detail.text.contains("No active quests."),
		"it names the people in view who have work, and nobody out of view: " + windows.quest_detail.text)
	app_state.call("_on_packet", 184, PackedByteArray([1, 0, 11, 0]))
	await process_frame
	_expect(windows.quest_detail.text.contains("Waiting to hear from you")
		and windows.quest_detail.text.find("Mara") < windows.quest_detail.text.find("Nash")
		and windows.quest_detail.text.count("Mara") == 1,
		"somebody waiting for a report is named first, and once: " + windows.quest_detail.text)
	_expect(windows.quest_track_button.disabled, "with nothing listed there is nothing to track")
	app_state.call("_on_packet", 199, PackedByteArray([0, 0]))
	app_state.call("_on_packet", 184, PackedByteArray([0, 0]))
	await process_frame
	_expect(windows.quest_detail.text.contains("No active quests."), "and it is the plain line again when they are gone")
	actors.erase(10)
	actors.erase(11)

	# A quest just accepted is pinned by itself when nothing else is.
	_expect(not windows.tracked_quest.visible and windows._tracked_quest_title.is_empty(), "nothing is pinned")
	app_state.call("_on_packet", 93, PackedByteArray([41, 0]))
	app_state.call("_on_packet", 0, _popup_line("The Cairn Road started. Read the marks on the cairn."))
	app_state.call("_on_packet", 224, _journal(["The Cairn Road"]))
	await process_frame
	await process_frame
	_expect(windows.tracked_quest.visible and windows._tracked_quest_title == "The Cairn Road"
		and windows.tracked_quest.get("heading").text == "The Cairn Road",
		"a quest accepted with nothing pinned is pinned by itself")
	_expect(windows.quest_track_button.text == "Untrack", "and the journal's button says so")
	# The journal first, the sentence second: the same.
	windows._on_quest_untrack_pressed()
	await process_frame
	app_state.call("_on_packet", 224, _journal(["The Cairn Road", "The Salt Road"]))
	await process_frame
	_expect(not windows.tracked_quest.visible, "a quest that is merely listed is not pinned")
	app_state.call("_on_packet", 0, _popup_line("The Salt Road started. Thin the wolves."))
	await process_frame
	await process_frame
	_expect(windows.tracked_quest.visible and windows._tracked_quest_title == "The Salt Road",
		"the sentence arriving after the journal pins it too")
	# Something already pinned keeps the pin.
	app_state.call("_on_packet", 0, _popup_line("The Ford Road started. Cross at the second ford."))
	app_state.call("_on_packet", 224, _journal(["The Cairn Road", "The Salt Road", "The Ford Road"]))
	await process_frame
	await process_frame
	_expect(windows._tracked_quest_title == "The Salt Road" and windows._quest_pin_wanted.is_empty(),
		"a quest accepted while another is pinned does not take the pin")
	# A line of progress is not an acceptance.
	windows._on_quest_untrack_pressed()
	app_state.call("_on_packet", 0, _popup_line("The Ford Road: 2 of 5 marks read."))
	app_state.call("_on_packet", 224, _journal(["The Cairn Road", "The Salt Road", "The Ford Road"]))
	await process_frame
	_expect(not windows.tracked_quest.visible, "progress on a quest does not pin it")
	app_state.call("_on_packet", 224, _hex("0000"))
	await process_frame

	# The window fits the canvas a 150% interface scale leaves (853 by 480,
	# and 853 by 640 in an 800 by 600 window), buttons and all.
	app_state.call("_on_packet", 224, _journal(["The Cairn Road", "The Salt Road", "The Ford Road"]))
	for case: Array in [[Vector2i(1280, 720), 1.5], [Vector2i(800, 600), 1.5], [Vector2i(800, 600), 1.0]]:
		root.size = case[0]
		root.content_scale_factor = case[1]
		for index in 4:
			await process_frame
		if not windows.quest_panel.visible:
			windows.toggle_quest_journal()
		for index in 4:
			await process_frame
		var canvas := Rect2(Vector2.ZERO, windows.get_viewport_rect().size)
		var tag := "%s at %d%%" % [case[0], int(case[1] * 100.0)]
		_expect(canvas.encloses(windows.quest_panel.get_global_rect()),
			"the journal is inside the canvas (%s): %s in %s" % [tag, windows.quest_panel.get_global_rect(), canvas])
		_expect(canvas.encloses(windows.quest_track_button.get_global_rect())
			and windows.quest_panel.get_global_rect().encloses(windows.quest_track_button.get_global_rect()),
			"its Track button is on screen and inside it (%s): %s" % [tag, windows.quest_track_button.get_global_rect()])
		_expect(windows.quest_list.size.y >= 60.0 and windows.quest_detail.size.y >= 60.0,
			"the list and the page both keep room (%s): %.0f and %.0f" % [tag, windows.quest_list.size.y, windows.quest_detail.size.y])
		_expect(canvas.encloses((windows.quest_panel.get_node("Body/Header/Close") as Control).get_global_rect()),
			"and it can be closed (%s)" % tag)
	root.content_scale_factor = 1.0
	root.size = Vector2i(1280, 720)
	for index in 4:
		await process_frame
	_expect(is_equal_approx(windows.quest_panel.size.y, windows.QUEST_JOURNAL_SIZE.y)
		and windows.quest_panel.size.x >= windows.QUEST_JOURNAL_SIZE.x and windows.quest_panel.position.x <= 32.0
		and windows.quest_list.custom_minimum_size.y == 170.0,
		"on a full canvas it is the tall journal it was: " + str(windows.quest_panel.size))
	app_state.call("_on_packet", 224, _hex("0000"))
	app_state.call("_on_packet", 219, _hex("000000"))
	await process_frame

## A line on the server's popup channel in the quest color.
func _popup_line(text: String) -> PackedByteArray:
	var payload := PackedByteArray([255, 127 + 6])
	payload.append_array(text.to_utf8_buffer())
	return payload

func _journal(titles: Array) -> PackedByteArray:
	var payload := PackedByteArray([titles.size() & 0xff, titles.size() >> 8])
	for title: String in titles:
		payload.append_array(PackedByteArray([0, 1, 0, 0, 0, 3, 0, 0, 0]))
		for text: String in [title, "Do the thing.", "Landfall"]:
			payload.append_array(text.to_utf8_buffer())
			payload.append(0)
	return payload

## The achievements catalog (219): rows of [key, progress, target].
func _catalogue(rows: Array) -> PackedByteArray:
	var payload := PackedByteArray([0, rows.size() & 0xff, rows.size() >> 8])
	for row: Array in rows:
		for number: int in [int(row[1]), int(row[2])]:
			payload.append_array(PackedByteArray([number & 0xff, (number >> 8) & 0xff, 0, 0]))
		payload.append(1 if int(row[1]) >= int(row[2]) else 0)
		for text: String in [str(row[0]), str(row[0]).capitalize(), "Quests", "Do it.", ""]:
			payload.append_array(text.to_utf8_buffer())
			payload.append(0)
	return payload

func _hex(value: String) -> PackedByteArray:
	var bytes := PackedByteArray()
	for index: int in range(0, value.length(), 2):
		bytes.append(value.substr(index, 2).hex_to_int())
	return bytes

func _expect(value: bool, label: String) -> bool:
	if not value:
		failures += 1
		push_error("FAIL: " + label)
	return value
