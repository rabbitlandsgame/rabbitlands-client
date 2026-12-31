extends SceneTree
const Protocol := preload("res://src/network/protocol.gd")
const Tiers := preload("res://src/state/item_instance_tiers.gd")
var failures := 0
var checks := 0
var main: Control
var window: PanelContainer
var state: Node
var requests: Array[Dictionary] = []

func _init() -> void: call_deferred("run")
func expect(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)
func frames(count: int = 5) -> void:
	for _index: int in count: await process_frame

func click_tab(bar: TabBar, index: int) -> void:
	await frames()
	var point := bar.get_global_transform() * bar.get_tab_rect(index).get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = point
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		root.push_input(click, true)
	await frames()

func sample() -> Dictionary:
	var essences := {}
	for family: String in ["Life","Death","Water","Magic","Fire","Frost","Earth","Wind"]:
		essences[family] = {"item": "Enriched " + family + " Essence", "favored_effects": []}
	return {"version":1,"enabled":true,"source":"backpack","storage_supported":true,"storage_available":true,"total":3,"offset":0,"crafting_supported":true,"available":{"Life":100,"Death":100,"Water":100,"Magic":100,"Fire":100,"Frost":100,"Earth":100,"Wind":100},
		"rules":{"essences":essences,"initial":{"weights":[70,25,4,1],"max_essences":5},"promotion":{"costs":{"Enriched Magic Essence":10,"Enriched Life Essence":10}},"catalysts":["Fire","Frost","Earth","Wind"]},
		"items":[{"instance_id":501,"slot":0,"name":"Militia Arming Sword","image_id":374,"tier":"normal","quality":100,"durability":90,"max_durability":100,"effects":[],"effect_names":[]},
		{"instance_id":502,"slot":1,"name":"Militia Arming Sword","image_id":374,"tier":"magic","quality":100,"durability":96,"max_durability":100,"effects":["Brutal: +20 physical damage.","Flamebound: +10 heat damage."],"effect_names":["Brutal","Flamebound"]},
		{"instance_id":503,"slot":2,"name":"Phoenix Helm","image_id":182,"tier":"rare","quality":110,"durability":96,"max_durability":100,"effects":["Plated: +20 armor.","Vital: +50 maximum health.","Spellguard: +25% less incoming spell damage.","Restorative: +10 ether per normal regeneration tick."],"effect_names":["Plated","Vital","Spellguard","Restorative"]}],
		"quote":null,"error":"","message":"","result":null}

func receive(value: Dictionary) -> void:
	value["request_id"] = window.get("_serial")
	state.call("_on_packet",185,JSON.stringify(value).to_utf8_buffer())

func choose(action: String) -> void:
	if not window.operation_buttons.has(action):
		expect(false,"operation offered: " + action)
		return
	(window.operation_buttons[action] as CheckBox).button_pressed = true

func check_fixed_workbench() -> void:
	var limited := sample()
	for index: int in [0, 1]:
		limited.items[index].limits = {"magic": 1, "rare": 2}
	expect(Protocol.decode_enchanting(JSON.stringify(limited).to_utf8_buffer()).type == "invalid", "two rolls on a one-handed blue weapon refused")
	limited.items[1].effects.pop_back()
	limited.items[1].effect_names.pop_back()
	receive(limited)
	window.copies.select(0)
	window.copies.item_selected.emit(0)
	await frames()
	var odds: HBoxContainer = window.get("_odds")
	expect(odds.get_child_count() == 2 and odds.get_child(1).modulate == Tiers.color("rare"), "two effects shown as yellow on a one-handed weapon")
	window.copies.select(1)
	window.copies.item_selected.emit(1)
	await frames()
	expect(window.operation_buttons.has("promote") and not window.operation_buttons.has("add"), "full blue weapon promotes with one effect")
	window.copies.select(0)
	window.copies.item_selected.emit(0)
	var geometry := sample()
	for count: int in [1, 3]:
		var copy: Dictionary = geometry.items[2].duplicate(true)
		copy.instance_id = 600 + count
		copy.slot = 3 if count == 1 else 4
		copy.tier = "magic" if count == 1 else "rare"
		copy.effects = copy.effects.slice(0, count)
		copy.effect_names = copy.effect_names.slice(0, count)
		geometry.items.append(copy)
	geometry.total = geometry.items.size()
	receive(geometry)
	await frames()
	var size_before := window.size
	var position_before := window.position
	var review_y: float = window.confirm_button.global_position.y
	expect(size_before.x <= 540, "Classic rows uses the compact workbench width")
	for index: int in geometry.items.size():
		window.copies.select(index)
		window.copies.item_selected.emit(index)
		await frames()
		expect(window.size == size_before and window.position == position_before, "%d effects retain the same outer window" % geometry.items[index].effects.size())
		expect(is_equal_approx(window.confirm_button.global_position.y, review_y), "%d effects retain the Review button position" % geometry.items[index].effects.size())
		if OS.get_cmdline_user_args().has("--capture"): await capture("fixed-%d-effects" % geometry.items[index].effects.size())
	window.copies.select(2)
	window.copies.item_selected.emit(2)
	choose("values")
	choose("reroll")
	var selected := 0
	for button: CheckBox in window.operation_buttons.values():
		if button.button_pressed: selected += 1
	expect(selected == 1 and window.operation_buttons.reroll.button_pressed, "operation radio buttons select exactly one action")
	window.get("_advanced_toggle").button_pressed = true
	await frames()
	expect(window.size == size_before, "opening advanced catalyst choices retains the outer size")
	window.get("_advanced_toggle").button_pressed = false
	window.copies.select(0)
	window.copies.item_selected.emit(0)
	receive(sample())
	await frames()

func run() -> void:
	create_timer(90).timeout.connect(func() -> void: quit(99))
	OS.set_environment("ELORIA_NO_MAP_CACHE","1")
	root.get_node("Network").block_for_hud_preview()
	root.size = Vector2i(1280,800)
	state = root.get_node("AppState")
	expect(Protocol.CLIENT_CAPABILITIES.has("equipment_enchanting_v1"),"enchanting capability advertised")
	expect(Protocol.decode_enchanting(JSON.stringify(sample()).to_utf8_buffer()).type == "enchanting","all-copy state decodes")
	var invalid := sample()
	invalid.items[0].tier = "magic"
	expect(Protocol.decode_enchanting(JSON.stringify(invalid).to_utf8_buffer()).type == "invalid","empty colored copy refused")
	var fixture := OS.get_environment("RL_ENCHANTING_WIRE_FIXTURE")
	if not fixture.is_empty():
		for raw: String in JSON.parse_string(FileAccess.get_file_as_string(fixture)):
			expect(Protocol.decode_server(185,raw.to_utf8_buffer()).type == "enchanting","actual server message decodes")
	var encoded := Protocol.mix_request(7,1,false,{"output":"Torch","ingredients":[{"name":"Militia Arming Sword","quantity":1}]},[502])
	expect(encoded.slice(encoded.size()-6,encoded.size()-1).get_string_from_utf8() == "[502]" and encoded[-1] == 0,"mix request includes exact equipment identities after recipe claim")
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	main.get_node("GameView/ChatWindow").preferences_path = "res://test-artifacts/equipment-enchanting/test.cfg"
	root.add_child(main)
	await frames(10)
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	state.set("authenticated",true)
	window = main.inventory_workspace.enchanting_window
	window.quote_delay = 3600.0 # Packet fixtures below explicitly deliver each quote.
	window.send_request = func(request: Dictionary) -> Error:
		requests.append(request.duplicate(true))
		return OK
	window.open(0)
	expect(not window.visible,"no entry to unsupported server")
	var announcement := sample()
	announcement.items = []
	announcement.total = 0
	state.call("_on_packet",185,JSON.stringify(announcement).to_utf8_buffer())
	expect(state.enchanting_recovery_available,"enchanting announcement offers recovery even before any equipment is inspected")
	expect(main.mixing_workspace.refine.visible,"enchanting announcement offers the Mixing Refine entry")
	var recovery: PanelContainer = main.inventory_workspace.recovery_window
	recovery.quote_delay = 3600.0
	var recovery_requests: Array[Dictionary] = []
	recovery.send_request = func(request: Dictionary) -> Error:
		recovery_requests.append(request.duplicate(true))
		return OK
	window.open(0)
	expect(not window.tabs.is_tab_disabled(0) and not window.tabs.is_tab_disabled(1),"recovery tabs are enabled before the equipment list returns")
	window.position = Vector2(50, 10)
	window.set("_placed", true)
	await frames()
	var navigation_position := window.position
	await click_tab(window.tabs, 0)
	expect(not window.visible and recovery.visible and recovery.salvage_body.visible,"clicking Break Down opens its panel from a fresh enchanting announcement")
	expect(recovery.position == navigation_position, "switching workbench tools preserves the dragged window position")
	expect(not recovery_requests.is_empty() and recovery_requests[-1].op == "list","Break Down requests recovery options")
	recovery.hide()
	window.open(0)
	receive(sample())
	await frames()
	expect(window.visible and window.selected_id == 501,"plain copy preselected by inspection slot")
	await check_fixed_workbench()
	expect(window.selected_title.text == "Militia Arming Sword","item name has no tier prefix")
	expect(window.operation_buttons.size() == 1 and window.get("_action") == "enchant","plain gear offers first enchanting as a radio option")
	expect(not window.confirm_button.disabled and window.quote.is_empty(),"Review is available before a quote; spending still needs the server token")
	expect((window.get("_odds") as HBoxContainer).visible,"enchantment odds stay visible next to the main action")
	expect(Rect2(Vector2.ZERO, Vector2(1184,712)).encloses(window.get_global_rect()),"plain enchanting with odds fits above the HUD")
	if OS.get_cmdline_user_args().has("--capture"): await capture("enchant-one")
	var primary: OptionButton = window.get("_primary_picker")
	primary.select(6)
	primary.item_selected.emit(6)
	expect((window.get("_families")["Earth"] as SpinBox).value == 1 and (window.get("_families")["Life"] as SpinBox).value == 0,"choosing a theme moves the selected essence amount")
	var requests_before := requests.size()
	window.call("_confirm")
	expect(requests.size() == requests_before,"no materials can be spent before review returns a token")
	for family: String in window.get("_families"):
		(window.get("_families")[family] as SpinBox).value = 0
	(window.get("_families")["Earth"] as SpinBox).value = 3
	(window.get("_families")["Wind"] as SpinBox).value = 2
	window.call("_review")
	expect(requests[-1].instance_id == 501 and requests[-1].essences == {"Earth":3,"Wind":2},"initial materials and exact copy sent")
	var data := sample()
	data.quote = {"token":"initial-token","action":"enchant","name":"Militia Arming Sword","summary":"Roll the count five times and keep the highest.","gold_fee":0,"chances":[{"count":1,"chance":.16807},{"count":2,"chance":.6057109375},{"count":3,"chance":.1772091124},{"count":4,"chance":.0490099501}],"inputs":[{"name":"Enriched Earth Essence","quantity":3},{"name":"Enriched Wind Essence","quantity":2}]}
	receive(data)
	expect(window.confirmation.visible,"Review automatically opens confirmation after the matching server quote")
	expect(not window.confirm_button.disabled and (window.get("_families")["Earth"] as SpinBox).value == 3,"preview preserves the chosen material controls")
	window.call("_ask_confirmation")
	expect(window.confirmation.dialog_text.contains("after confirmation") and window.confirmation.dialog_text.contains("3 Enriched Earth Essence"),"confirmation discloses random result and exact material spending")
	window.confirmation.hide()
	if OS.get_cmdline_user_args().has("--capture"): await capture("enchant")
	(window.get("_families")["Earth"] as SpinBox).value = 2
	expect(window.quote.is_empty() and not window.confirmation.visible,"changing essence count invalidates quote and closes review")
	(window.get("_families")["Earth"] as SpinBox).value = 5
	expect(window.confirm_button.disabled,"more than the configured total essence limit cannot be reviewed")
	(window.get("_families")["Earth"] as SpinBox).value = 2
	window.copies.select(1)
	window.copies.item_selected.emit(1)
	choose("promote")
	expect(window.explanation.text.contains("Both existing"),"promotion explains preservation")
	window.call("_preview")
	expect(requests[-1].action == "promote" and requests[-1].instance_id == 502,"promotion selects blue exact copy")
	receive(sample())
	window.copies.select(2)
	window.copies.item_selected.emit(2)
	expect(window.selected_title.get_theme_color("font_color") == Tiers.color("rare"),"yellow name conveys item tier")
	choose("values")
	window.dose.select(4)
	window.dose.item_selected.emit(4)
	window.call("_preview")
	expect(requests[-1].quantity == 5 and requests[-1].action == "values","five-Water numeric reroll request")
	receive(sample())
	choose("remove")
	window.target.select(2)
	window.target.item_selected.emit(2)
	window.call("_preview")
	expect(requests[-1].quantity == 3 and requests[-1].effect == "Vital","chosen Death removal uses three essences")
	receive(sample())
	choose("reroll")
	window.dose.select(2)
	window.dose.item_selected.emit(2)
	(window.effect_keep_buttons["Plated"] as CheckBox).button_pressed = true
	(window.effect_keep_buttons["Vital"] as CheckBox).button_pressed = true
	(window.get("_families")["Frost"] as SpinBox).value = 1
	window.call("_preview")
	expect(requests[-1].quantity == 5 and requests[-1].locks.size() == 2 and requests[-1].catalysts == {"Frost":1},"Magic locks and themed catalyst request")
	data = sample()
	data.quote = {"token":"reroll-token","action":"reroll","name":"Phoenix Helm","summary":"Preserve two chosen effects and reroll the rest.","gold_fee":0,"chances":[],"inputs":[{"name":"Enriched Magic Essence","quantity":5},{"name":"Enriched Frost Essence","quantity":1}]}
	receive(data)
	expect(window.dose.selected == 2 and window.get("_locks").size() == 2,"quote keeps locks and quantity controls")
	window.call("_select_catalyst", "Frost", true)
	(window.get("_families")["Frost"] as SpinBox).value = 2
	window.call("_select_catalyst", "Fire", true)
	expect(int((window.get("_families")["Fire"] as SpinBox).value) == 2 and int((window.get("_families")["Frost"] as SpinBox).value) == 0, "changing the single catalyst theme transfers its amount")
	window.call("_select_catalyst", "Frost", true)
	(window.get("_families")["Frost"] as SpinBox).value = 1
	window.call("_preview")
	receive(data)
	if OS.get_cmdline_user_args().has("--capture"): await capture("reroll")
	var inventory_before: Dictionary = state.inventory.duplicate(true)
	window.call("_confirm")
	expect(requests[-1].op == "confirm" and requests[-1].token == "reroll-token" and not requests[-1].has("effects"),"confirm sends only server token")
	expect(state.inventory == inventory_before,"client never optimistically changes materials or equipment")
	state.state_changed.emit(&"enchanting_recovery_available")
	expect(window.tabs.is_tab_disabled(0) and window.tabs.is_tab_disabled(1) and window.tabs.is_tab_disabled(2),"availability updates do not unlock navigation during confirmation")
	var serial: int = window.get("_serial")
	state.state_changed.emit(&"inventory")
	expect(int(window.get("_serial")) == serial,"inventory preceding receipt preserves pending request")
	var receipt := sample()
	receipt.items[2].effects[0] = "Plated: +21 armor."
	receipt.result = {"instance_id":503,"name":"Phoenix Helm","tier":"rare","effects":receipt.items[2].effects.duplicate()}
	receive(receipt)
	expect(window.status.text.contains("Spent") and window.status.tooltip_text.contains("+21 armor.")
		and window.status.tooltip_text.contains("+20 armor."), "receipt shows the spent materials and before/after effect changes")
	if OS.get_cmdline_user_args().has("--capture"): await capture("receipt")
	var chosen_ids: Array = []
	choose("reroll")
	window.dose.select(2)
	window.dose.item_selected.emit(2)
	(window.get("_families")["Frost"] as SpinBox).value = 1
	var refresh_id: int = window.selected_id
	var request_count := requests.size()
	state.state_changed.emit(&"inventory")
	state.state_changed.emit(&"inventory")
	await frames()
	expect(requests.size() == request_count + 1 and requests[-1].op == "list", "inventory changes coalesce into one automatic equipment refresh")
	expect(requests[-1].focus == refresh_id and window.confirm_button.disabled, "refresh preserves copy identity and invalidates old confirmation")
	receive(sample())
	expect(window.selected_id == refresh_id and window.dose.selected == 2, "automatic refresh retains equipment and reroll quantity")
	expect(int((window.get("_families")["Frost"] as SpinBox).value) == 1, "automatic refresh retains the selected catalyst")
	window.choose_ingredients({"output":"Torch","equipmentIngredients":[{"name":"Militia Arming Sword","quantity":1}]},func(ids: Array) -> void: chosen_ids.assign(ids))
	receive(sample())
	expect(window.copies.item_count == 2 and window.confirm_button.disabled,"craft picker filters matching copies and needs explicit selection")
	window.copies.select(1,false)
	window.copies.multi_selected.emit(1,true)
	expect(not window.confirm_button.disabled,"exact equipment selection enables one crafting attempt")
	window.call("_ask_confirmation")
	expect(window.confirmation.dialog_text.contains("critical failure") and window.confirmation.dialog_text.contains("Flamebound"),"equipment consumption confirmation includes effects and failure rules")
	window.confirmation.hide()
	window.call("_confirm")
	expect(chosen_ids == [502],"crafting receives the selected copy only")
	var original_catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/manufacturing/recipes.json"))
	var equipment_input := {"name":"Militia Arming Sword","quantity":1,"imageId":374}
	main.manufacturing_catalog.configure({"recipes":[{"id":0,"output":"Torch","skill":"crafting","level":0,"experience":1,"food":1,"mana":0,"ingredients":[equipment_input],"equipmentIngredients":[equipment_input],"tools":[]}]})
	main.manufacturing_source.button_pressed = false
	main.call("_start_mix",0,3,-1)
	expect(window.visible and window.get("_craft_recipe").output == "Torch" and main.get("_mix_pending").is_empty(),"Mix Now opens exact-copy selection before any request")
	main.manufacturing_queue_running = true
	main.call("_start_mix",0,1,0)
	expect(not main.manufacturing_queue_running and main.get("_mix_pending").is_empty(),"automatic queue cannot select equipment copies")
	main.manufacturing_catalog.configure(original_catalog)
	window.open(2)
	receive(sample())
	root.size = Vector2i(1024,720)
	root.content_scale_size = Vector2i(1024,720)
	await frames()
	expect(Rect2(Vector2.ZERO,Vector2(928,632)).encloses(window.get_global_rect()),"enchanting window fits outside HUD at smaller viewport")
	window.copies.select(0)
	window.copies.item_selected.emit(0)
	await frames()
	expect(Rect2(Vector2.ZERO,Vector2(928,632)).encloses(window.get_global_rect()),"plain enchanting including its pinned odds fits the smaller viewport")
	if OS.get_cmdline_user_args().has("--capture"): await capture("enchant-narrow")
	state.set("enchanting_recovery_available",false)
	window.call("_render")
	expect(window.tabs.is_tab_disabled(0) and window.tabs.is_tab_disabled(1),"recovery tabs wait for evidence of server support")
	state.call("_on_packet",186,JSON.stringify({"version":1,"enabled":false,"items":[],"recipes":[],"quote":null,"error":"","message":""}).to_utf8_buffer())
	expect(not window.tabs.is_tab_disabled(0) and not window.tabs.is_tab_disabled(1),"late recovery availability updates an already open enchanting window")
	await click_tab(window.tabs, 1)
	expect(not window.visible and main.inventory_workspace.recovery_window.visible and main.inventory_workspace.recovery_window.tabs.current_tab == 1,"shared Refine tab opens the refining window")
	expect(recovery.refine_body.visible and recovery_requests[-1].focus == 501 and recovery_requests[-1].source == "backpack","Refine shows its panel and keeps the selected equipment copy")
	main.inventory_workspace.recovery_window.hide()
	window.open(0)
	receive(sample())
	expect(window.tabs.current_tab == 2 and window.visible,"returning to enchanting restores the active tab")
	var locations: VBoxContainer = window.location_controls
	locations.storage.pressed.emit()
	expect(requests[-1].source == "storage" and requests[-1].op == "list" and window.selected_id == 0, "location change reloads copies without retaining backpack selection")
	var stored := sample()
	stored.source = "storage"
	stored.total = 30
	for row: Dictionary in stored.items: row.source = "storage"
	expect(Protocol.decode_enchanting(JSON.stringify(stored).to_utf8_buffer()).type == "enchanting", "stored equipment packet decodes")
	receive(stored)
	window.copies.select(0)
	window.copies.item_selected.emit(0)
	window.call("_preview")
	expect(requests[-1].source == "storage" and requests[-1].instance_id == 501, "enchant preview uses stored copy and materials")
	receive(stored)
	expect((window.get("_hero") as Dictionary).condition.text.contains("Storage copy #501"), "stored hero shows identity instead of slot")
	locations.next.pressed.emit()
	expect(requests[-1].offset == 24 and requests[-1].source == "storage", "enchanting pages through storage copies")
	stored.offset = 24
	receive(stored)
	await frames()
	expect(Rect2(Vector2.ZERO,Vector2(928,632)).encloses(window.get_global_rect()), "storage controls fit smaller enchanting viewport")
	await click_tab(window.tabs, 1)
	expect(main.inventory_workspace.recovery_window.get("_source") == "storage", "Refine tab keeps storage selected")
	main.inventory_workspace.recovery_window.hide()
	window.open()
	receive(sample())
	window.quote_delay = 0.01
	window.copies.select(2)
	window.copies.item_selected.emit(2)
	choose("values")
	await create_timer(0.05).timeout
	expect(requests[-1].op == "quote" and requests[-1].action == "values" and requests[-1].instance_id == 503,
		"radio operation changes automatically request the latest costs")
	var automatic := sample()
	automatic.quote = {"token":"auto-water","action":"values","name":"Phoenix Helm","summary":"Reroll numbers, keeping effect types.","gold_fee":0,"chances":[],"inputs":[{"name":"Enriched Water Essence","quantity":1}]}
	receive(automatic)
	expect(not window.confirmation.visible and not window.confirm_button.disabled, "automatic quotes update costs without opening a spending confirmation")
	window.confirm_button.pressed.emit()
	expect(window.confirmation.visible, "Review opens the authoritative confirmation after automatic costing")
	window.quote_delay = 3600.0
	window.dose.select(4)
	window.dose.item_selected.emit(4)
	window.call("_preview")
	var refused := sample()
	refused.error = "Materials changed; review the current costs."
	receive(refused)
	expect(window.dose.selected == 4 and window.quote.is_empty(), "a refused quote preserves draft choices while clearing its token")
	state.set("authenticated",false)
	state.state_changed.emit(&"connection")
	expect(not window.visible and window.quote.is_empty(),"disconnect closes and invalidates enchanting")
	state.call("_on_connection_state_changed", "disconnected")
	expect(not state.enchanting_recovery_available,"disconnect forgets recovery support for the next server")
	announcement.enabled = false
	announcement.rules = null
	state.call("_on_packet",185,JSON.stringify(announcement).to_utf8_buffer())
	expect(state.enchanting_recovery_available and not state.enchanting_available,"disabled enchanting still proves recovery protocol support independently of world settings")
	print("Equipment enchanting: %d checks, %d failures" % [checks,failures])
	main.queue_free()
	await frames(2)
	quit(failures)

func capture(label: String) -> void:
	await frames(8)
	await RenderingServer.frame_post_draw
	var folder := "res://test-artifacts/equipment-enchanting"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	root.get_texture().get_image().save_png(folder + "/" + label + ".png")
