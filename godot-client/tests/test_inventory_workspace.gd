extends SceneTree
const Presets := preload("res://src/ui/inventory_presets.gd")
const FOLDER := "res://test-artifacts/inventory-designs"
var failures := 0
var checks := 0
var main: Control
var workspace: Control
var app: Node

func _init() -> void: call_deferred("run")

func expect(value: bool, label: String) -> void:
	checks += 1
	if value: print("PASS: ", label)
	else:
		failures += 1
		push_error(label)

func frames(count := 5) -> void:
	for index: int in count: await process_frame

func run() -> void:
	create_timer(100).timeout.connect(func() -> void: quit(99))
	var fresh := Presets.new()
	expect(fresh.active == "unified" and fresh.working.recipe == "unified", "Unified compact is the default for new players")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	root.get_node("Network").block_for_hud_preview()
	root.size = Vector2i(1280, 720)
	root.gui_embed_subwindows = true
	app = root.get_node("AppState")
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	main.get_node("GameView/ChatWindow").preferences_path = FOLDER.path_join("isolated_%d.cfg" % Time.get_ticks_usec())
	root.add_child(main)
	await frames(8)
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	workspace = main.inventory_workspace
	expect(workspace.model.active == "unified", "a fresh player profile opens Unified compact")
	app.set("inventory", {0: {"image_id": 1, "quantity": 24, "inventory_usable": true},
		1: {"image_id": 35, "quantity": 1, "inventory_usable": false},
		36: {"image_id": 8, "quantity": 1, "inventory_usable": false}})
	app.set("inventory_names", {0: "Hearth Bread", 1: "Iron Sword", 36: "Leather Armor"})
	app.set("stats", {"carried": 205, "capacity": 320})
	main.selected_inventory_slot = 0
	main.inventory_panel.show()
	main._sync_inventory()
	await _check_bulk_shortcuts()
	await _check_window_move_redraw()
	await _check_window_layer()
	var pack_buttons: Array = main.inventory_slot_buttons.duplicate()
	var worn_buttons: Array = main.equipment_slot_buttons.duplicate()
	var hud_before: Dictionary = main.hud_workspace.model.working.duplicate(true)
	var pouch = workspace.reagent_pouch
	expect(pouch.look_button.text.is_empty() and pouch.store_button.text.is_empty() and pouch.drop_button.text.is_empty() and pouch.mix_button.text.is_empty(), "pouch shortcuts use icons with no word labels")
	expect(pouch.look_button.icon != null and pouch.store_button.icon != null and pouch.drop_button.icon != null and pouch.mix_button.icon != null, "pouch shortcuts reuse the real game artwork")
	expect(pouch.auxiliary.global_position.x < pouch.contents.global_position.x, "gold and shortcuts occupy the space beneath Equipment")
	main.manufacturing_panel.hide()
	pouch.mix_button.pressed.emit()
	expect(main.manufacturing_panel.visible, "Mix opens the existing crafting window")
	main.manufacturing_panel.hide()
	main.inventory_panel.show()

	for id: String in Presets.BUILT_INS:
		workspace.choose_preset(id, true)
		await frames()
		var compact: bool = id in ["unified", "tabbed", "dock"]
		expect(workspace.bulk_actions.buttons.store.visible == not compact and workspace.bulk_actions.buttons.drop.visible == not compact and workspace.bulk_actions.buttons.mix.visible == not compact, id + " has the intended default text shortcuts")
		expect(main.inventory_slot_buttons.size() == 30 and main.equipment_slot_buttons.size() == 9, id + " retains all 30 pack and 9 wear slots")
		expect(main.inventory_slot_buttons == pack_buttons and main.equipment_slot_buttons == worn_buttons, id + " reuses live controls and their signals")

		expect(pouch.grid.columns == 6 and pouch.slots.size() == 12, id + " has two rows of six supplies")
		expect(pouch.slots[0].size == pack_buttons[0].size, id + " matches pouch and backpack cell sizes")
		if id == "unified":
			expect(pouch.gold.get_global_rect().position.y > main.equipment_grid.get_global_rect().end.y and pouch.gold.global_position.y == pouch.contents.global_position.y, "gold and pouch sit below the neck slot and fifth backpack row")
			expect(main.inventory_grid.columns == 6 and pack_buttons[29].position.y == 4 * 39, "default backpack has five rows of six")
			expect(pouch.slots[11].position.x == pack_buttons[29].position.x and pouch.slots[11].position.y == 39, "pouch columns align with the backpack")
		if id == "tabbed":
			expect(main.inventory_slot_buttons[0].custom_minimum_size.x >= 48, "Tabbed satchel uses larger item icons")
			var pack_end: float = workspace.groups.backpack.position.y + workspace.groups.backpack.size.y
			expect(is_equal_approx(workspace.groups.pouch.position.y - pack_end, 8.0), "Tabbed satchel places the pouch directly after the backpack without reserved blank space")
		if id == "dock":
			expect(main.inventory_slot_buttons[0].custom_minimum_size.x >= 60 and main.equipment_slot_buttons[0].custom_minimum_size.x >= 44, "Edge dock uses larger backpack and equipment icons")
			var equipment_rect: Rect2 = workspace.groups.equipment.get_rect()
			var pouch_rect: Rect2 = workspace.groups.pouch.get_rect()
			expect(is_equal_approx(equipment_rect.position.y, pouch_rect.position.y) and pouch_rect.position.x >= equipment_rect.end.x + 8, "Edge dock puts the pouch at the top right beside equipment")
			expect(workspace.groups.backpack.position.y >= maxf(equipment_rect.end.y, pouch_rect.end.y) + 8, "Edge dock keeps the backpack clear of both top-row sections")
		var bounds: Rect2 = main.inventory_panel.get_global_rect()
		expect(bounds.position.x >= -1 and bounds.position.y >= -1 and bounds.end.x <= main.game_view.size.x + 1 and bounds.end.y <= main.game_view.size.y + 1, id + " fits 1280x720")
		workspace.request_inspection(0, true)
		workspace.present_detail(_bread(), true)
		await frames()
		expect(workspace.inspection_title.text == "Hearth Bread" and workspace.inspection_text.text.contains("Restores 40 food"), id + " shows authoritative item details")
		if id == "popover": expect(main.extension_windows.detail_panel.visible, "popover uses a compact external card")
		else: expect(not main.extension_windows.detail_panel.visible, id + " has no separate item modal")
		workspace.close_inspection()
	expect(main.hud_workspace.model.working == hud_before, "inventory design selection preserves the player's HUD")
	workspace.choose_preset("tabbed", true)
	await frames()
	var pack_size: Vector2 = main.inventory_panel.size
	workspace.request_inspection(0, true)
	workspace.present_detail(_bread(), true)
	await frames()
	expect(main.inventory_panel.size.is_equal_approx(pack_size), "tabbed Pack and Inspect occupy the same rectangle")
	workspace.open_editor()
	var before: Dictionary = workspace.model.snapshot()
	workspace.change_part("backpack", "columns", 9)
	expect(main.inventory_grid.columns == 9, "column changes reflow the real grid live")
	workspace.undo_edit()
	expect(main.inventory_grid.columns == 6, "Undo restores grid geometry")
	workspace.undo_edit(true)
	expect(main.inventory_grid.columns == 9, "Redo restores the edit")
	workspace.change_option("background", Color("283228ee"))
	workspace.choose_preset("tray", true)
	workspace.finish_edit(false)
	expect(workspace.model.snapshot() == before, "Cancel restores the design and all preset caches")
	expect(not workspace.is_editing() and not main._world_input_blocked(), "leaving the editor restores gameplay input")
	workspace.open_editor()
	workspace.change_part("backpack", "cell", 40)
	var custom_id: String = workspace.model.save_custom("My satchel")
	workspace.finish_edit(true)
	var reloaded := Presets.new()
	reloaded.load_file(workspace.preferences_path)
	expect(reloaded.active == custom_id and reloaded.working.parts.backpack.cell == 40, "saved custom design survives reopening")
	workspace.choose_preset("unified", true)
	workspace.open_editor()
	workspace.change_part("backpack", "columns", 12)
	workspace.choose_preset("dock", true)
	workspace.choose_preset("unified")
	expect(workspace.model.working.parts.backpack.columns == 12, "switching presets retains per-preset edits")
	workspace.finish_edit(false)
	workspace.choose_preset("popover", true)
	workspace.request_inspection(0, true)
	workspace.present_detail(_bread(), true)
	await frames()
	workspace._pinned = true
	main.inventory_panel.hide()
	await frames()
	expect(main.extension_windows.detail_panel.visible, "a pinned card remains visible when inventory closes")
	workspace.close_inspection()
	await frames()
	expect(not main.extension_windows.detail_panel.visible, "closing the pinned card dismisses its independent window")
	main.inventory_panel.show()
	workspace.choose_preset("unified", true)
	var shortcuts: Array = main._inventory_quantities.duplicate()
	workspace._quantity_submitted("17")
	expect(main._selected_quantity() == 17 and main._inventory_quantities == shortcuts, "typing an amount preserves the player's six quantity shortcuts")
	app.get("inventory")[0].quantity = 2000000000
	workspace._quantity_all()
	expect(mini(main._selected_quantity(), 2000000000) == 2000000000 and workspace.quantity_value.text == "All", "All keeps the entire stack and shows its active mode")
	main.selected_inventory_slot = -1
	workspace._quantity_submitted("All")
	expect(main._selected_quantity() == 0xffffffff, "All survives losing focus and needs no inventory selection")
	main.selected_inventory_slot = 0
	main._on_quantity_box_pressed(1)
	expect(main._selected_quantity() == shortcuts[1], "choosing a shortcut clears the temporary quantity")
	main._on_quantity_box_pressed(0)
	app.get("inventory")[0].quantity = 24
	workspace.search.text = "bread"
	workspace.search.text_changed.emit("bread")
	expect(main.inventory_slot_buttons[0].self_modulate.a == 1 and main.inventory_slot_buttons[1].self_modulate.a < 1,
		"search dims nonmatches without moving or hiding server positions")
	workspace.search.text = ""
	workspace.search.text_changed.emit("")
	expect(main.inventory_slot_buttons[1].self_modulate.a == 1, "clearing search restores every slot")
	workspace.open_editor()
	var window_position: Vector2 = main.inventory_panel.position
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = workspace.header.get_global_rect().get_center()
	workspace.handle_editor_input(press)
	var motion := InputEventMouseMotion.new()
	motion.position = press.position - Vector2(80, 0)
	workspace.handle_editor_input(motion)
	expect(main.inventory_panel.position.x < window_position.x and workspace.model.working.anchor == "free", "the inventory header moves the whole window during editing")
	press.pressed = false
	workspace.handle_editor_input(press)
	workspace.finish_edit(false)
	main.classic_storage._attach_inventory()
	workspace.apply_layout()
	await frames()
	expect(main.classic_storage.is_inventory_docked() and main.inventory_panel.get_parent() == main.classic_storage.body,
		"storage can still dock the customized real inventory")
	expect(workspace.z_index == main.storage_panel.z_index + 1,
		"inventory dividers follow storage's window layer while docked")
	main.classic_storage._detach_inventory()
	workspace.apply_layout()
	await frames()
	expect(main.inventory_panel.get_parent() == main.game_view and main.inventory_grid.get_child_count() == 30,
		"undocking restores the customized inventory and all its controls")
	expect(workspace.z_index == main.inventory_panel.z_index + 1,
		"inventory dividers return to inventory's window layer after undocking")
	workspace.open_editor()
	workspace.editor.select_component("pouch")
	expect(workspace.editor.selected == "pouch", "Pouch is a selectable inventory customization section")
	workspace.change_part("pouch", "columns", 8)
	workspace.change_part("pouch", "cell", 58)
	workspace.change_part("pouch", "offset", Vector2(12, 9))
	workspace.change_part("pouch", "show_quantity", false)
	workspace.change_part("pouch", "icon_opacity", 0.5)
	workspace.apply_layout()
	expect(workspace.reagent_pouch.grid.columns == 8 and workspace.reagent_pouch.slots[0].custom_minimum_size == Vector2(58, 58), "pouch columns and slot size apply to the live controls")
	expect(not workspace.reagent_pouch.counts[0].visible and is_equal_approx(workspace.reagent_pouch.slots[0].get_theme_color("icon_normal_color").a, 0.5), "pouch quantity display and icon opacity are customizable")
	var pouch_design: Dictionary = workspace.model.working.duplicate(true)
	var normalised: Dictionary = Presets.normalise(pouch_design)
	expect(normalised.parts.pouch.offset == Vector2(12, 9) and normalised.parts.pouch.columns == 8, "pouch customization survives saved-design normalization")
	workspace.finish_edit(false)
	expect(workspace.model.working.parts.pouch != pouch_design.parts.pouch, "Cancel restores the previous pouch customization")
	var saved_pouch := Presets.new()
	saved_pouch.working = pouch_design
	var custom_pouch_id := saved_pouch.save_custom("Pouch layout")
	var pouch_file := FOLDER.path_join("pouch_roundtrip_%d.cfg" % Time.get_ticks_usec())
	expect(saved_pouch.save_file(pouch_file) == OK, "a custom pouch design saves to the player settings file")
	var loaded_pouch := Presets.new()
	loaded_pouch.load_file(pouch_file)
	expect(loaded_pouch.active == custom_pouch_id and loaded_pouch.working.parts.pouch == pouch_design.parts.pouch, "a saved custom pouch design reloads with all section options")
	var legacy_layout: Dictionary = Presets.preset("unified")
	legacy_layout.parts.erase("pouch")
	legacy_layout.parts.backpack.cell = 42
	var upgraded: Dictionary = Presets.normalise(legacy_layout)
	expect(upgraded.parts.pouch.columns == 6 and upgraded.parts.pouch.cell == 42 and upgraded.parts.backpack.cell == 42, "older player layouts gain the pouch while retaining their customization")
	legacy_layout.version = 1
	legacy_layout.parts.pouch = {"cell": 52, "columns": 4}
	upgraded = Presets.normalise(legacy_layout)
	expect(upgraded.parts.pouch.columns == 6 and upgraded.parts.pouch.cell == 42, "saved factory pouch adopts compact cells")
	legacy_layout.parts.pouch.cell = 58
	upgraded = Presets.normalise(legacy_layout)
	expect(upgraded.parts.pouch.columns == 4 and upgraded.parts.pouch.cell == 58, "custom pouch dimensions survive upgrade")
	var standalone := Presets.new()
	var ids: Array[String] = []
	for index: int in 5: ids.append(standalone.save_custom("Design %d" % index))
	expect(standalone.custom.size() == 5 and standalone.save_custom("Sixth").is_empty(), "custom designs stop at five without overwriting saved designs")
	expect(standalone.save_custom("Renamed", ids[0]) == ids[0] and standalone.custom.size() == 5, "a custom design can update at capacity")
	standalone.delete_custom(ids[0])
	expect(standalone.custom.size() == 4 and standalone.active == Presets.DEFAULT, "deleting the active custom design recovers a built-in layout")
	var config := ConfigFile.new()
	config.load(workspace.preferences_path)
	config.set_value("unrelated_settings", "sentinel", "preserved")
	config.save(workspace.preferences_path)
	workspace.store()
	config.load(workspace.preferences_path)
	expect(config.get_value("unrelated_settings", "sentinel", "") == "preserved", "inventory persistence keeps the other HUD and settings sections")
	workspace.request_inspection(0, true)
	var unrelated := _bread()
	unrelated.image_id = 999
	workspace.present_detail(unrelated, true)
	expect(workspace._detail_slot != 1, "mismatched late detail never targets a different inventory item")
	workspace.request_inspection(0, true)
	workspace.present_detail(_bread(), true)
	app.get("inventory_cooldowns")[0] = {"end_msec": Time.get_ticks_msec() + 30000}
	workspace.refresh_actions()
	expect((workspace.inspection_actions.get_node("use") as Button).disabled, "inspection Use follows an active cooldown")
	app.get("inventory_cooldowns")[0].end_msec = Time.get_ticks_msec() - 1
	workspace.refresh_actions()
	expect(not (workspace.inspection_actions.get_node("use") as Button).disabled, "inspection Use becomes available when cooldown expires")
	app.get("inventory_cooldowns").clear()
	app.get("inventory").erase(0)
	workspace.sync_inventory()
	var any_enabled := false
	for button: Button in workspace.inspection_actions.get_children(): any_enabled = any_enabled or (button.visible and not button.disabled)
	expect(not any_enabled, "inspection actions stop when the inspected item leaves its slot")
	# Malformed saved preferences cannot create non-finite positions or erase slots.
	var invalid := Presets.preset("unified")
	invalid.scale = NAN
	invalid.position = Vector2(INF, 1)
	invalid.parts.backpack.columns = -999
	invalid.parts.backpack.enabled = false
	var repaired := Presets.normalise(invalid)
	expect(is_finite(repaired.scale) and repaired.position.is_finite() and repaired.parts.backpack.columns >= 1 and repaired.parts.backpack.enabled, "invalid preferences recover safely")
	await _check_packet_refreshes()
	await _check_loadouts()
	print("INVENTORY WORKSPACE: ", checks, " checks, ", failures, " failures")
	main.queue_free()
	await frames()
	quit(1 if failures > 0 else 0)

func _check_loadouts() -> void:
	var panel: PanelContainer = workspace.gear_window
	expect(not workspace.gear_button.visible, "loadouts stay hidden on servers without support")
	var data := {"kind":"gear_sets_v1", "available":true}
	var cmd := EloriaProtocol.ServerMessage.ELORIA_MAGIC_STATE
	app._on_packet(cmd, JSON.stringify(data).to_utf8_buffer())
	expect(workspace.gear_button.visible and not panel.visible, "login offers sets without opening another window")
	data.merge({"rows":[], "current":["Militia Arming Sword", "Wooden Round Shield"], "notice":"", "failed":false, "show":true})
	for label: String in ["Melee", "Ranged", "Magic", "Work", "Mounted"]:
		data.rows.append({"label":label, "active":label == "Melee", "items":[], "reason":""})
	data.rows[0].items = data.current
	data.rows[1].items = ["Amberwood Yew Longbow", "Basic Quiver"]
	data.rows[3].items = ["Pickaxe"]
	data.rows[3].reason = "Withdraw Pickaxe from storage first."
	var sent: Array[String] = []
	panel.send_command = func(text: String) -> Error:
		sent.append(text)
		return OK
	app._on_packet(cmd, JSON.stringify(data).to_utf8_buffer())
	await frames()
	var rows: VBoxContainer = panel._row_list
	expect(panel.visible and rows.get_child_count() == 5 and panel.get_global_rect().end.y <= root.size.y - 88,
		"all five loadouts and the footer fit above the bottom HUD")
	var buttons := func(index: int) -> Array: return rows.get_child(index).find_children("*", "Button", true, false)
	expect(buttons.call(0)[0].disabled and buttons.call(3)[0].disabled, "already worn or unavailable sets cannot be worn")
	buttons.call(1)[0].pressed.emit()
	buttons.call(1)[1].pressed.emit()
	expect(sent == ["#gear wear 2"] and panel._confirm.visible, "one wear request and confirmation before replacing")
	panel._confirm.get_child(2).pressed.emit()
	buttons.call(2)[0].pressed.emit()
	expect(sent == ["#gear wear 2", "#gear replace 2", "#gear save 3"], "replacing and saving select the right server slot")
	panel.hide()
	sent.clear()
	app.set("storage", {"open": true, "read_only": true})
	main._sync_storage()
	var shortcut: Button = main.classic_storage.loadouts_button
	expect(not shortcut.visible, "remote storage has no loadout transfer shortcut")
	app.storage.read_only = false
	main._sync_storage()
	await frames()
	expect(shortcut.is_visible_in_tree() and main.storage_panel.get_global_rect().encloses(shortcut.get_global_rect()),
		"loadouts fit in the open storage window")
	await _click_action(shortcut, MOUSE_BUTTON_LEFT)
	expect(sent == ["#gear"], "the storage shortcut opens the same loadout list")
	data.at_storage = true
	data.rows[3].reason = ""
	data.rows[3].from_storage = ["Pickaxe"]
	data.rows[3].to_storage = data.current
	app._on_packet(cmd, JSON.stringify(data).to_utf8_buffer())
	await frames()
	var wear: Button = buttons.call(3)[0]
	expect(not wear.disabled and "Pickaxe" in wear.tooltip_text and "Wooden Round Shield" in wear.tooltip_text
		and "Storage" in panel._status.text, "stored sets preview both sides of the swap")
	await _click_action(wear, MOUSE_BUTTON_LEFT)
	expect(sent == ["#gear", "#gear wear 4"], "one Wear click requests the entire set without a withdrawal")
	data.show = false
	app.inventory_contents_changed.emit()
	await create_timer(0.3).timeout
	expect(sent.size() == 2, "a slow Wear reply is not overtaken by an inventory sync")
	data.notice = "Work equipped. Moved 2 items to storage."
	data.storage_changed = true
	app._on_packet(cmd, JSON.stringify(data).to_utf8_buffer())
	app.state_changed.emit(&"inventory")
	await create_timer(0.2).timeout
	expect(sent.size() == 2 and panel._status.text == data.notice, "a late item description keeps the swap result")
	app.inventory_contents_changed.emit()
	app.inventory_contents_changed.emit()
	await create_timer(0.25).timeout
	expect(sent == ["#gear", "#gear wear 4", "#gear sync"], "independent pack changes still refresh the sets once")
	data.notice = ""
	data.storage_changed = false
	data.at_storage = false
	data.rows[3].from_storage = []
	data.rows[3].to_storage = []
	data.rows[3].reason = "Visit a keeper or chest and open storage to use your saved Pickaxe."
	app._on_packet(cmd, JSON.stringify(data).to_utf8_buffer())
	expect(buttons.call(3)[0].disabled, "leaving transfer range disables a stored set in place")
	data.rows[3].from_storage = [5]
	expect(EloriaProtocol.decode_server(cmd, JSON.stringify(data).to_utf8_buffer()).type == "invalid",
		"reject malformed stored item names")
	data.rows[3].from_storage = []
	app.close_storage()
	panel.hide()
	app._on_packet(cmd, JSON.stringify(data).to_utf8_buffer())
	expect(not panel.visible, "late replies leave a closed loadout window alone")

## Inventory packets repaint data only: the design's theme and slot frames
## survive them, and a closed inventory catches up when it is shown.
func _check_packet_refreshes() -> void:
	workspace.close_inspection()
	main.inventory_panel.show()
	main.selected_inventory_slot = 1
	app.get("inventory")[2] = {"image_id": 1, "quantity": 7, "inventory_usable": true}
	main._sync_inventory()
	await frames(2)
	var design_theme: Theme = main.inventory_panel.theme
	var subtree_changes := [0]
	main.inventory_grid.theme_changed.connect(func() -> void: subtree_changes[0] += 1)
	var slot_changes := [0]
	main.inventory_slot_buttons[5].theme_changed.connect(func() -> void: slot_changes[0] += 1)
	var started := Time.get_ticks_usec()
	for index: int in 20: main._sync_inventory()
	var shown_us := float(Time.get_ticks_usec() - started) / 20.0
	expect(main.inventory_panel.theme == design_theme and subtree_changes[0] == 0 and slot_changes[0] == 0,
		"inventory packets keep the design's theme and slot frames: %d / %d" % [subtree_changes[0], slot_changes[0]])
	var normal: StyleBox = main.inventory_slot_buttons[2].get_theme_stylebox("normal")
	expect(normal == main.inventory_slot_buttons[3].get_theme_stylebox("normal") and normal != main.inventory_slot_buttons[1].get_theme_stylebox("normal")
		and main.equipment_slot_buttons[0].get_theme_stylebox("normal") == normal, "slots share the design's frames and the selected slot has its own")
	main.selected_inventory_slot = 2
	main._sync_inventory()
	expect(main.inventory_slot_buttons[1].get_theme_stylebox("normal") == normal and main.inventory_slot_buttons[2].get_theme_stylebox("normal") != normal,
		"the selected frame follows the selection")
	started = Time.get_ticks_usec()
	for index: int in 20:
		workspace._style_key = []
		workspace._style()
	var restyle_us := float(Time.get_ticks_usec() - started) / 20.0
	main.inventory_panel.hide()
	await frames(2)
	expect(not workspace.is_presented(), "a closed inventory is not presented")
	app.get("inventory")[2].quantity = 2500
	started = Time.get_ticks_usec()
	for index: int in 20: main._sync_inventory()
	var hidden_us := float(Time.get_ticks_usec() - started) / 20.0
	expect(workspace._sync_pending and main.inventory_quantity_labels[2].text == "2500", "a closed inventory defers its painting")
	main.inventory_panel.show()
	await frames(2)
	expect(not workspace._sync_pending and main.inventory_quantity_labels[2].text == "2.5K", "showing the inventory catches up")
	design_theme = main.inventory_panel.theme
	workspace.change_option("text", Color("f1e2c3"))
	expect(main.inventory_panel.theme != design_theme and main.inventory_panel.theme == main.extension_windows.detail_panel.theme
		and main.inventory_panel.theme.get_color("font_color", "Label") == Color("f1e2c3"), "a design change still rebuilds the shared theme")
	print("inventory_sync_us ", JSON.stringify({"shown_main_sync": shown_us, "hidden_main_sync": hidden_us, "forced_restyle": restyle_us}))

func _check_window_move_redraw() -> void:
	await frames()
	var draws := {"count": 0}
	var count_draw := func() -> void: draws.count += 1
	workspace.draw.connect(count_draw)
	var original: Vector2 = main.inventory_panel.position
	main.inventory_panel.position += Vector2(-60, 20)
	await frames()
	expect(draws.count > 0, "moving inventory redraws its divider at the new window position")
	workspace.draw.disconnect(count_draw)
	main.inventory_panel.position = original
	await frames()

func _check_window_layer() -> void:
	var book: Control = main.reference_window.panel
	book.show()
	WindowStack.activate(book)
	await frames()
	expect(workspace.z_index < book.z_index,
		"inventory dividers stay behind the encyclopedia when it is in front")
	WindowStack.activate(main.inventory_panel)
	await frames()
	expect(not workspace.z_as_relative and workspace.z_index == main.inventory_panel.z_index + 1
		and workspace.z_index > book.z_index,
		"raising inventory raises its dividers with it")
	WindowStack.activate(book)
	await frames()
	expect(workspace.z_index < book.z_index,
		"raising the encyclopedia covers the inventory dividers again")
	book.hide()

func _bread() -> Dictionary:
	return {"open": true, "image_id": 1, "name": "Hearth Bread", "category": "Food", "quantity": 24,
		"description": "Baked before dawn at the Four Gates ovens.", "stats": "Restores 40 food. Weight 2.", "equipped": false}

func _click_action(button: Button, mouse_button: int) -> void:
	var event := InputEventMouseButton.new()
	event.position = button.get_global_rect().get_center()
	event.global_position = event.position
	event.button_index = mouse_button
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)
	await frames(2)

func _check_bulk_shortcuts() -> void:
	workspace.choose_preset("unified", true)
	await frames()
	var pouch = workspace.reagent_pouch
	var bulk = workspace.bulk_actions
	var counts := {"store": 0, "drop": 0, "mix": 0, "single": 0}
	main.inventory_store_all.pressed.connect(func() -> void: counts.store += 1)
	main.inventory_drop_all.pressed.connect(func() -> void: counts.drop += 1)
	main.inventory_mix_all.pressed.connect(func() -> void: counts.mix += 1)
	pouch.drop_button.pressed.connect(func() -> void: counts.single += 1)
	app.set("storage", {"open": false, "read_only": false})
	pouch.sync()
	main._interaction_mode = "attack"
	main._set_inventory_tool("inspect")
	main.selected_inventory_slot = 0
	pouch.sync()
	await _click_action(pouch.grab_button, MOUSE_BUTTON_LEFT)
	expect(main._inventory_tool == "grab" and main._carry_enabled() and not main._has_carry(), "Grab arms the hand without lifting the previously selected item")
	expect(pouch.grab_button.button_pressed, "Grab shows its active state")
	expect(pouch.store_button.disabled, "Store remains unavailable without storage or a selected pouch item")
	await _click_action(pouch.store_button, MOUSE_BUTTON_MIDDLE)
	expect(main._store_options_menu.visible, "middle-click opens protection options on the disabled Store icon")
	main._store_options_menu.hide()
	await _click_action(pouch.store_button, MOUSE_BUTTON_RIGHT)
	expect(counts.store == 0 and not main._store_options_menu.visible, "right-click Store respects storage access and never opens options")
	main._bulk_exclusions.store = [true, false, false, false]
	main._sync_bulk_option_menus()
	expect(main._store_options_menu.is_item_checked(0) and main._inventory_slot_is_protected(5, "store") and not main._inventory_slot_is_protected(6, "store"), "Store menu and bulk action share protected slots")
	main._bulk_exclusions.store = [false, true, false, false]
	expect(main._inventory_slot_is_protected(24, "store") and main._inventory_slot_is_protected(29, "store") and not main._inventory_slot_is_protected(23, "store"), "last-row protection follows the fifth row")
	main._bulk_exclusions.store = [true, false, false, false]
	main.inventory_grid.columns = 12
	expect(main._inventory_slot_is_protected(11, "store") and not main._inventory_slot_is_protected(12, "store"), "protected rows follow the customized backpack columns")
	main._bulk_exclusions.store = [false, false, false, false]
	workspace.apply_layout()
	app.set("storage", {"open": true, "read_only": false})
	pouch.sync()
	await _click_action(pouch.store_button, MOUSE_BUTTON_RIGHT)
	expect(counts.store == 1, "right-click Store sends the all action even when no pouch item is selected")
	main._sync_storage()
	await frames()
	await _click_action(pouch.mix_button, MOUSE_BUTTON_LEFT)
	expect(main.manufacturing_panel.is_visible_in_tree() and main.storage_panel.is_visible_in_tree()
		and app.storage.open and counts.mix == 0, "left-click Mix opens crafting alongside storage without starting Mix All")
	main.manufacturing_panel.hide()
	app.set("storage", {"open": false, "read_only": false})
	main._sync_storage()
	pouch.sync()
	await _click_action(pouch.drop_button, MOUSE_BUTTON_MIDDLE)
	expect(main._drop_options_menu.visible, "middle-click Drop opens its protection options")
	main._drop_options_menu.hide()
	await _click_action(pouch.drop_button, MOUSE_BUTTON_RIGHT)
	expect(bulk.confirmation.visible and counts.drop == 0 and counts.single == 0, "right-click Drop starts the existing bulk confirmation without a single-item drop")
	bulk.confirmation.confirmed.emit()
	bulk.confirmation.hide()
	expect(counts.drop == 1, "confirmed bulk Drop uses the same protected all action as the text button")
	await _click_action(pouch.mix_button, MOUSE_BUTTON_MIDDLE)
	expect(bulk.mix_options.visible and bulk.mix_options.is_item_disabled(bulk.mix_options.get_item_index(2)), "middle-click Mix opens recipe and source options, with storage access checked")
	bulk.mix_options.hide()
	await _click_action(pouch.mix_button, MOUSE_BUTTON_RIGHT)
	expect(counts.mix == 1 and main.manufacturing_panel.visible, "right-click Mix starts Mix All, opening recipe selection when needed")
	main.manufacturing_panel.hide()
	main.inventory_panel.show()
	app.trade = {"open": true}
	pouch.sync()
	await _click_action(pouch.mix_button, MOUSE_BUTTON_RIGHT)
	expect(counts.mix == 1, "right-click cannot bypass the trade lock on Mix")
	app.trade = {"open": false}
	pouch.sync()
	workspace.open_editor()
	workspace.editor.select_component("actions")
	for action: String in ["store", "drop", "mix"]: workspace.change_part("actions", "show_" + action, true)
	expect(bulk.buttons.store.visible and bulk.buttons.drop.visible and bulk.buttons.mix.visible, "the inventory editor can restore every text bulk shortcut")
	await _click_action(pouch.mix_button, MOUSE_BUTTON_RIGHT)
	expect(counts.mix == 1, "editing the inventory never starts a bulk action")
	workspace.finish_edit(false)
	workspace.choose_preset("unified", true)
	main._sync_bulk_option_menus()
	await frames()
