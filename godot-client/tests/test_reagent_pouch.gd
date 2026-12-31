extends SceneTree
var failures := 0

func _init() -> void: call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	var state := root.get_node("AppState")
	state.inventory = {29: {"image_id": 1, "quantity": 2}, 133: {"image_id": 584, "quantity": 10000000}, 127: {"image_id": 0, "quantity": 1500000}}
	state.inventory_names = {29: "Bread", 133: "Life Essence"}
	var catalog := SpellCatalog.new()
	catalog.configure(JSON.parse_string(FileAccess.get_file_as_string("res://data/spells/catalog.json")))
	check(catalog.inventory_quantity(584, state.inventory) == 10000000, "spell costs see large pouch reserves")
	var crafting := ManufacturingCatalog.new()
	check(crafting._inventory_slot_for_name(state.inventory, state.inventory_names, "Life Essence", 1, false) == 133, "crafting resolves supplies from the pouch")
	check(crafting._inventory_slot_for_name(state.inventory, state.inventory_names, "Bread", 1, false) == 29, "crafting finds the last backpack slot")
	var market = load("res://src/ui/extension_windows.gd").new()
	var listed := false
	var last_slot := false
	for entry: Dictionary in market._market_sell_entries():
		if entry.name == "Life Essence" and entry.slot == 133: listed = true
		if entry.name == "Bread" and entry.slot == 29: last_slot = true
	check(listed and last_slot, "the Exchange lists pouch supplies and the last backpack slot")
	market.free()
	var pouch = load("res://src/ui/reagent_pouch.gd").new()
	root.add_child(pouch)
	await process_frame
	check(pouch.references.size() == 1 and pouch.slots.size() == 12, "pouch has exactly twelve type slots and excludes backpack items")
	check(pouch.counts[0].text == "10M" and pouch.slots[0].tooltip_text.contains("10,000,000"), "large balances fit small slots and retain exact tooltips")
	check(pouch.grouped(4294967295) == "4,294,967,295", "maximum reserve uses commas without rounding")
	pouch._select_index(0)
	pouch._sync_actions()
	check(pouch.selected_reference() == 133 and not pouch.look_button.disabled, "pouch actions retain authoritative item identity")
	check(pouch.gold_count.text == "1,500,000" and pouch.heading.text.contains("1/12"), "gold has a dedicated slot outside the type allowance")
	check(pouch.store_button.disabled, "deposit requires an open storage session")
	state.inventory.erase(133)
	state.state_changed.emit(&"inventory")
	check(pouch.references.size() == 0 and pouch.look_button.disabled, "consumption and transfer updates clear exhausted supplies")
	for reference: int in [128, 129, 130, 131, 132, 133, 134, 135, 136, 138, 139, 142]:
		state.inventory[reference] = {"quantity": reference}
	state.state_changed.emit(&"inventory")
	pouch.slots[11].pressed.emit()
	check(pouch.heading.text.contains("12/12") and pouch.selected_reference() == 142, "last supply slot resolves its server reference")
	pouch.queue_free()
	await process_frame
	print("reagent pouch: ", "PASS" if failures == 0 else "FAIL")
	quit(failures)
