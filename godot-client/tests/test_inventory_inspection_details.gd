extends SceneTree
## Authoritative equipment/instance text must survive every compact layout.
const Presets := preload("res://src/ui/inventory_presets.gd")
const Wire := preload("res://src/network/protocol.gd")
var failures := 0
var checks := 0
var main: Control

func _init() -> void: run.call_deferred()

func expect(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)

func frames(count := 5) -> void:
	for index: int in count: await process_frame

func detail_packet() -> Dictionary:
	var fields: Array[String] = ["Phoenix Helm", "Armor", "head",
		"A phoenix-forged helm.\nObject #9856; Durability 79/100; Quality 93; Bound to Fixture; Created by Smith\nInstance effects:\nMindfire: 20% chance on a landed hit to burn up to 12 mana and deal that much bonus damage.\nStoneward: 20% chance when hit to gain 5 temporary evasion, up to 15.\nSiphoning: 25% chance on a landed hit to steal up to 12 mana from the target.\nFrostbind: 15% chance on a landed hit to paralyze the target for 3 seconds.",
		"Armor 8-12, Accuracy +2, Defense +3, Weight 4 EMU, Durability 79/100, Quality 93",
		"Iron Helm", "Armor +3/+5, Accuracy +2, Defense +1, Weight +1 EMU"]
	var payload := PackedByteArray()
	payload.resize(7)
	payload.encode_u16(0, 118)
	payload.encode_u32(2, 1)
	payload[6] = 0
	for value: String in fields:
		payload.append_array(value.to_utf8_buffer())
		payload.append(0)
	var parsed: Dictionary = Wire.decode_item_detail(payload)
	parsed["open"] = true
	return parsed

func run() -> void:
	create_timer(90).timeout.connect(func() -> void: quit(99))
	root.get_node("Network").block_for_hud_preview()
	root.size = Vector2i(1280, 720)
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	main.get_node("GameView/ChatWindow").preferences_path = "user://inspection-fixture.cfg"
	root.add_child(main)
	await frames(8)
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	var app := root.get_node("AppState")
	app.set("inventory", {0: {"image_id": 118, "quantity": 1, "inventory_usable": false}})
	app.set("inventory_names", {0: "Phoenix Helm"})
	main.selected_inventory_slot = 0
	main.inventory_panel.show()
	main._sync_inventory()
	var workspace: Control = main.inventory_workspace
	var detail := detail_packet()
	expect(detail.type == "item_detail", "current item-detail packet decodes")
	for id: String in Presets.BUILT_INS:
		for ui_scale: float in [1.0, 0.75]:
			workspace.choose_preset(id, true)
			workspace.model.working.scale = ui_scale
			workspace.request_inspection(0, true)
			workspace.present_detail(detail, true)
			workspace.apply_layout()
			await frames()
			var label := "%s at %.2f" % [id, ui_scale]
			var text: RichTextLabel = workspace.inspection_text
			expect(workspace.groups.inspection.is_visible_in_tree(), label + " exposes the inspection surface")
			expect(text.text.contains(str(detail.stats)), label + " retains all equipment stats, durability and quality")
			expect(text.text.contains(str(detail.description)), label + " retains object identity and all four complete effects")
			expect(text.text.contains(str(detail.comparison)), label + " retains the equipped-item comparison")
			expect(text.scroll_active and text.size.x > 0 and text.size.y > 0, label + " gives overflowing details a usable scrolling region")
			var bar := text.get_v_scroll_bar()
			expect(bar.max_value > bar.page, label + " scrolls the long instance detail instead of clipping it")
			text.scroll_to_line(text.get_line_count() - 1)
			await frames(2)
			expect(bar.value > 0, label + " reaches the last instance effect")
			workspace.close_inspection()
	# Loot/storage replies do not bind inventory actions to an unrelated slot.
	workspace.request_inspection(0, false)
	workspace.request_external_inspection()
	workspace.present_detail(detail, true)
	await frames()
	expect(workspace._detail_slot == -1 and main.extension_windows.detail_panel.visible,
		"external loot/storage details use the full inspection card")
	expect(workspace.inspection_text.text.contains(str(detail.description)), "external details retain all instance effects")
	expect(workspace.inspection_text.text.begins_with("Compared with Iron Helm") and workspace.inspection_category.text.begins_with("Trade-offs"),
		"loot shows gains and heavier weight before long effect descriptions")
	expect(workspace.comparison_heading("Damage +0/+2, Weight -2 EMU") == "Stat gains" \
		and workspace.comparison_heading("Armor -2/+1") == "Trade-offs" \
		and workspace.comparison_heading("Weight +1 EMU") == "Stat costs", "range endpoints and weight have the right signs")
	workspace.equipment_received()
	var guide := {"tutorial":"field_dispatch", "key":"helm", "control":"inventory", "item":"Phoenix Helm", "active":true}
	expect(workspace.guide_inspection(guide).get("slot") == 0, "the open pack can inspect the exact named lesson item")
	var message := "New dispatch: A Clear Shot. Equip the Amberwood Yew Longbow and Basic Quiver."
	expect("Amberwood Longbow" in main._formatted_chat_line({"channel":255, "text":message})
		and message in main._formatted_chat_line({"kind":"local", "text":message}),
		"match the displayed bow name in dispatches and leave nearby players' words intact")
	workspace.wearing(0)
	workspace.equipment_received()
	expect(main.quest_notices.notice_texts().is_empty(), "the request alone does not celebrate a swap")
	app.set("inventory", {38: {"image_id":118, "quantity":1}})
	app.set("inventory_names", {})
	workspace.equipment_received()
	expect(main.quest_notices.notice_texts().is_empty(), "wait for names when the gear grid arrives before labels")
	app.set("inventory_names", {38: "Phoenix Helm"})
	workspace.equipment_received()
	app.call("_on_packet", 226, "fa00000014000000500000000000".hex_decode())
	expect(app.inventory_names.get(38) == "Phoenix Helm" and workspace.guide_inspection(guide).is_empty(),
		"an empty backpack refresh keeps the equipped name without offering the old slot")
	expect("Equipped  ·  Phoenix Helm" in main.quest_notices.notice_texts() and not workspace.inspection_text.text.contains("Iron Helm"),
		"server-chosen wear position confirms the item and retires the old comparison")
	print("INVENTORY INSPECTION DETAILS: ", checks, " checks, ", failures, " failures")
	main.queue_free()
	await frames()
	quit(1 if failures > 0 else 0)
