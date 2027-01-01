extends SceneTree

var failures := 0
var checks := 0
var main: Control
var app_state: Node

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _init() -> void:
	call_deferred("run")

func stock(recipe: Dictionary) -> void:
	app_state.inventory.clear()
	app_state.inventory_names.clear()
	for group: String in ["ingredients", "tools"]:
		for item: Dictionary in recipe.get(group, []):
			var slot: int = app_state.inventory.size()
			app_state.inventory[slot] = {"image_id":int(item.imageId), "quantity":int(item.quantity)}
			app_state.inventory_names[slot] = str(item.name)
	app_state.stats = {"food":45, "ether":1000, "animal_nexus":100, "summoning":30}
	app_state.known_knowledge.clear()
	if int(recipe.get("knowledgeIndex", -1)) >= 0:
		app_state.known_knowledge.append(int(recipe.knowledgeIndex))
	app_state.state_changed.emit(&"inventory")

func listed(recipe_index: int) -> bool:
	var list: ItemList = main.get("manufacturing_list")
	for row: int in range(list.item_count):
		if int(list.get_item_metadata(row)) == recipe_index:
			return true
	return false

func check_readiness(index: int, can_mix: bool, label: String) -> void:
	expect(listed(index), "still shows a stocked recipe " + label)
	main.selected_manufacturing_recipe = index
	main._sync_manufacturing_detail()
	expect(main.manufacturing_mix_one.disabled != can_mix, "Mix button " + label)
	if main.manufacturing_catalog.recipe(index).skill != "summoning":
		expect(main._practice_in_pack(index) == can_mix, "Training recommendation " + label)

func run() -> void:
	app_state = root.get_node("AppState")
	main = load("res://src/app/main.tscn").instantiate()
	# Exercise first-run defaults and persistence without reading or changing the player's filter.
	main.get_node("GameView/ChatWindow").preferences_path = "user://mix-ready-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
	root.add_child(main)
	await process_frame
	main.get_node("GameView").show()
	app_state.authenticated = true
	var catalog: ManufacturingCatalog = main.get("manufacturing_catalog")
	var medicine := -1
	var researched := -1
	var lens := -1
	var summon := -1
	for index: int in range(catalog.count()):
		var recipe := catalog.recipe(index)
		if recipe.skill == "potion" and recipe.output == "Bandage": medicine = index
		if int(recipe.knowledgeIndex) >= 0: researched = index
		if recipe.skill != "summoning":
			expect(int(recipe.mana) == 0, "%s costs no ether" % recipe.output)
		if recipe.output == "Quartz Lens" and lens < 0: lens = index
		if recipe.skill == "summoning" and recipe.output == "Crown Stag": summon = index
	expect(medicine >= 0 and researched >= 0 and lens >= 0 and summon >= 0,
		"served catalog has medicine, research, crafting and summoning examples")
	if medicine < 0 or researched < 0 or lens < 0 or summon < 0:
		quit(failures)
		return
	stock(catalog.recipe(medicine))
	await process_frame
	main.call("_on_manufacturing_button_pressed")
	var ready: CheckButton = main.get("manufacturing_ready_only")
	var list: ItemList = main.get("manufacturing_list")
	expect(ready.button_pressed and listed(medicine) and list.item_count < catalog.count(),
		"mixing defaults to recipes with ingredients, including the carried Bandage supplies")
	ready.button_pressed = false
	expect(list.item_count == catalog.output_count(), "turning off the option shows every output")
	main.manufacturing_skill = "crafting"
	main._sync_manufacturing()
	var types: OptionButton = main.manufacturing_type
	types.select(catalog.crafting_types().find("Rings"))
	types.item_selected.emit(types.selected)
	expect(types.visible and list.item_count == 11, "ring recipes include blanks and travel rings")
	main.manufacturing_filter.text = "Landfall"
	main._sync_manufacturing()
	expect(list.item_count == 1, "type and text search combine")
	main.manufacturing_filter.text = ""
	main.manufacturing_skill = ""
	main._sync_manufacturing()
	expect(not types.visible and types.selected == 0 and list.item_count == catalog.output_count(),
		"clearing the skill removes crafting restrictions")
	ready.button_pressed = true
	main.set("manufacturing_skill", "potion")
	var search: LineEdit = main.get("manufacturing_filter")
	search.text = "bandage"
	main.call("_sync_manufacturing")
	expect(list.item_count == 1 and listed(medicine), "readiness combines with skill and search filters")
	main.call("_on_manufacturing_selected", 0)
	main._settle_mix_run({"entry":-1, "output":"Bandage"}, 1)
	app_state.inventory[0].quantity = 1
	app_state.state_changed.emit(&"inventory")
	await process_frame
	expect(not listed(medicine) and list.item_count == 0, "spending Sage removes the recipe")
	expect(int(main.get("selected_manufacturing_recipe")) == -1
		and (main.get("manufacturing_mix_one") as Button).disabled,
		"a hidden recipe loses selection and cannot be mixed")
	main.mixing_workspace.sync()
	expect(main.manufacturing_status.text == "Made 1 Bandage." and "Unknown" not in main.manufacturing_status.tooltip_text,
		"the result stays visible after the last Sage disappears")
	expect((main.get("manufacturing_detail") as RichTextLabel).text.contains("No recipes match"),
		"an empty filtered list explains how to see recipes again")
	stock(catalog.recipe(medicine))
	await process_frame
	check_readiness(medicine, true, "after replenishing supplies")
	app_state.inventory.erase(2)
	app_state.inventory_names.erase(2)
	app_state.state_changed.emit(&"inventory")
	await process_frame
	check_readiness(medicine, false, "without the tool")
	stock(catalog.recipe(medicine))
	await process_frame
	app_state.stats.food = 0
	app_state.state_changed.emit(&"stats")
	await process_frame
	check_readiness(medicine, false, "without food")
	main.set("manufacturing_skill", "")
	search.text = ""
	stock(catalog.recipe(researched))
	await process_frame
	check_readiness(researched, true, "after learning the recipe")
	app_state.known_knowledge.clear()
	app_state.state_changed.emit(&"knowledge")
	await process_frame
	check_readiness(researched, false, "while missing knowledge")
	stock(catalog.recipe(lens))
	app_state.stats.ether = 0
	app_state.state_changed.emit(&"stats")
	await process_frame
	check_readiness(lens, true, "when crafting without ether")
	stock(catalog.recipe(summon))
	await process_frame
	check_readiness(summon, true, "with the right Nexus")
	app_state.stats.ether = 0
	app_state.state_changed.emit(&"stats")
	await process_frame
	check_readiness(summon, false, "when summoning without ether")
	app_state.stats.ether = 1000
	app_state.stats.animal_nexus = 0
	app_state.state_changed.emit(&"stats")
	await process_frame
	check_readiness(summon, false, "with low Animal Nexus")
	app_state.stats.animal_nexus = 100
	app_state.combat_state.active = true
	app_state.state_changed.emit(&"combat_state")
	await process_frame
	check_readiness(summon, false, "in combat when summoning is forbidden")
	app_state.combat_state.active = false
	app_state.state_changed.emit(&"combat_state")
	await process_frame
	check_readiness(summon, true, "after leaving combat")
	app_state.mix_state.near_storage = true
	app_state.state_changed.emit(&"mix_state")
	await process_frame
	var source: CheckButton = main.get("manufacturing_source")
	source.button_pressed = true
	expect(not ready.disabled and ready.button_pressed and list.item_count == 0,
		"the storage filter waits for the server before showing available recipes")
	app_state.mix_state.storage_known = true
	app_state.mix_state.storage_recipes = [main.manufacturing_catalog.wire_id(medicine)]
	app_state.state_changed.emit(&"mix_state")
	await process_frame
	expect(list.item_count == 1 and listed(medicine) and not listed(summon),
		"storage filters on the supplied list, independently of the pack")
	app_state.mix_state.near_storage = false
	app_state.state_changed.emit(&"mix_state")
	await process_frame
	expect(not ready.disabled and ready.button_pressed and not source.button_pressed,
		"leaving storage restores the player's readiness preference")
	ready.button_pressed = false
	main.call("_on_manufacturing_close_pressed")
	main.call("_on_manufacturing_button_pressed")
	expect(not ready.button_pressed and list.item_count == catalog.output_count(),
		"the selected option survives closing and reopening the window")
	main.queue_free()
	await process_frame
	print("Mixing readiness: %d checks, %d failures" % [checks, failures])
	quit(failures)
