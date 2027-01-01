extends SceneTree

var checks := 0
var failures := 0
var view: EncyclopediaView
var window: Control
var saved: Array = []

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _init() -> void:
	run.call_deferred()

func data(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary

func run() -> void:
	root.get_node("Network").set_process(false)
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1280, 720)
	var background := TextureRect.new()
	background.texture = load("res://assets/ui/start_screen/02-amberwood-lantern-path-poster.jpg")
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.modulate = Color(0.28, 0.28, 0.28)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(background)
	var script: GDScript = load("res://src/ui/reference_window.gd")
	if script == null or not script.can_instantiate():
		expect(false, "reference window compiles")
		quit(1)
		return
	window = script.new()
	root.add_child(window)
	view = window.get("encyclopedia") as EncyclopediaView
	var recipes := ManufacturingCatalog.new()
	recipes.configure(data("res://data/manufacturing/recipes.json"))
	var spells := SpellCatalog.new()
	spells.configure(data("res://data/spells/catalog.json"))
	var atlas := ItemAtlas.new()
	atlas.configure(data("res://data/items/atlases.json"))
	view.configure_catalogues({"manufacturing": recipes, "spells": spells, "items": atlas,
		"harvesting": data("res://data/harvesting/catalog.json").get("resources", []),
		"books": data("res://data/knowledge/catalog.json").get("entries", []),
		"regions": data("res://data/maps/cartography.json").get("regions", [])
			+ data("res://data/maps/cartography-continent-v2.json").get("regions", []),
		"skills": ["attack", "defense", "harvesting", "alchemy", "magic", "potion", "summoning",
			"manufacturing", "crafting", "engineering", "tailoring", "ranging", "overall"]})
	view.bookmarks_changed.connect(func(marks: Array): saved = marks.duplicate(true))
	window.call("toggle_encyclopedia")
	await settle()
	expect(view.filtered_entries().size() == view.entry_count(), "all entries appear without filters")
	expect(view.entry_count() > recipes.count(), "guides and generated pages share the ledger")
	expect(view.ledger.columns == 6, "ledger exposes name, topic, type, level, book and bookmark")
	expect(view.search_edit.is_visible_in_tree(), "search is persistent")
	await capture("01-all-entries")
	view._filter_changed("topic", "crafting")
	expect(view.crafting_filter.visible and not view.type_filter.visible, "Crafting offers output types")
	for kind in ["Jewels", "Rings", "Medallions"]:
		view.crafting_filter.item_selected.emit(recipes.crafting_types().find(kind))
		var results := view.filtered_entries()
		expect(results.size() == {"Jewels": 7, "Rings": 11, "Medallions": 22}[kind], kind)
		for entry in results:
			expect(entry.crafting_type == kind and not entry.summary.is_empty(), "describes " + entry.title)
	await capture("01-crafting-medallions")
	view._filter_changed("query", "prevent drops")
	var phoenix := view.filtered_entries()
	expect(phoenix.size() == 1 and phoenix[0].title == "Medallion of the Phoenix", "search by effect")
	view._filter_changed("topic", "alchemy")
	expect(not view.crafting_filter.visible and view.type_filter.visible, "restore standard filter")
	view.show_index()
	view.search_edit.text = "iron "
	await create_timer(0.25).timeout
	expect(view.search_edit.text.ends_with(" "), "debounced search preserves the space before a second word")
	view.search_edit.text += "ore"
	await create_timer(0.25).timeout
	expect(not view.filtered_entries().is_empty(), "typing searches without submitting")
	view.show_index()
	view.call("_filter_changed", "type", "recipe")
	var stones := 0
	for i in recipes.count():
		if recipes.recipe(i).has("summonOutput"): stones += 1
	expect(stones == 50 and view.filtered_entries().size() == recipes.output_count() - stones,
		"only paired summon and stone outputs share a row")
	view.call("_filter_changed", "sort", "level")
	var previous := -1
	for entry: Dictionary in view.filtered_entries():
		expect(int(entry.level) >= previous, "numeric level sorting precedes pagination")
		previous = int(entry.level)
	view.entries_per_page = 4
	view.call("_filter_changed", "query", "steel smelting")
	expect(not view.filtered_entries().is_empty(), "multiword search indexes required books")
	for entry: Dictionary in view.filtered_entries():
		expect(str(entry.search).contains("steel") and str(entry.search).contains("smelting"), "all query words match")
	view.show_index()
	view.call("_filter_changed", "type", "recipe")
	view.call("_filter_changed", "book_filter", 1)
	for entry: Dictionary in view.filtered_entries():
		expect(not str(entry.book).is_empty(), "book-required filter excludes missing books")
	view.call("_filter_changed", "book_filter", 2)
	for entry: Dictionary in view.filtered_entries():
		expect(str(entry.book).is_empty(), "no-book filter is explicit")
	view.call("_filter_changed", "book_filter", 0)
	view.call("_filter_changed", "limit_level", true)
	view.call("_filter_changed", "max_level", 8)
	for entry: Dictionary in view.filtered_entries():
		expect(int(entry.level) >= 0 and int(entry.level) <= 8, "max-level filter uses actual metadata")
	view.call("_filter_changed", "topic", "alchemy")
	for entry: Dictionary in view.filtered_entries():
		expect(entry.category == "alchemy", "topic intersects the other filters")
	view.entries_per_page = 24
	view.show_index()
	view.search("  iRoN   oRe  ")
	var iron := {}
	for entry: Dictionary in view.filtered_entries():
		if entry.title == "Iron Bar": iron = entry
	expect(not iron.is_empty(), "ingredient names are searchable without title matches")
	view.show_index()
	view.open_category("alchemy", 0)
	view.call("_filter_changed", "type", "recipe")
	view.call("_filter_changed", "sort", "level")
	await settle()
	# Selection previews without losing the list or filters.
	var row: TreeItem = view.ledger.get_root().get_first_child()
	while row != null and not str(row.get_metadata(0)).ends_with(":iron-bar"):
		row = row.get_next()
	expect(row != null, "Iron Bar is present in the sorted page")
	if row != null:
		row.select(0)
		view.ledger.item_selected.emit()
		expect(view.ledger_column.visible and view.preview_title.text.contains("Iron Bar"), "selection updates the lower preview")
		expect(page_text(view.entry_page).contains("Recommended Alchemy level"), "preview distinguishes recommended level")
		expect(page_text(view.entry_page).contains("Iron Ore"), "preview contains recipe ingredients")
		await capture("02-alchemy-ledger")
		view.bookmark_entry_button.pressed.emit()
		expect(saved.size() == 1 and str(saved[0].key).ends_with(":iron-bar"), "visible bookmark control emits persistent page key")
		var state_key := view.page_key()
		view.full_article_button.pressed.emit()
		expect(not view.ledger_column.visible and view.page_key().ends_with(":iron-bar"), "open full article uses the reading area")
		await settle()
		var anchors: Container = view.entry_page.find_child("ArticleSections", true, false)
		expect(anchors != null and anchors.get_child(0).size.x > 20, "section links have visible clickable width")
		await capture("03-full-article")
		view.go_back()
		expect(view.page_key() == state_key and view.sort_filter.selected == 2, "Back restores filters, selection, page and sorting")
		view.show_index()
		view.bookmarks_button.pressed.emit()
		expect(view.filtered_entries().size() == 1, "bookmarks are browsable in the ledger")
		view.bookmark_entry_button.pressed.emit()
		expect(saved.is_empty() and view.filtered_entries().is_empty(), "removing the last bookmark shows an empty ledger")
	view.show_index()
	view.entries_per_page = 4
	view.open_category("alchemy", 0)
	var first := str(view.ledger.get_root().get_first_child().get_metadata(0))
	view.next_button.pressed.emit()
	expect(view.page_label.text.begins_with("Page 2/"), "pagination advances")
	expect(str(view.ledger.get_root().get_first_child().get_metadata(0)) != first, "next page changes rows")
	view.previous_button.pressed.emit()
	expect(str(view.ledger.get_root().get_first_child().get_metadata(0)) == first, "previous page returns to original rows")
	view.call("_filter_changed", "query", "zzzx-no-results")
	expect(view.filtered_entries().is_empty() and view.next_button.disabled and view.previous_button.disabled, "empty results disable paging")
	expect(view.entry_body.visible and not view.entry_page.visible, "empty results remove stale article preview")
	await capture("04-empty-results")
	view.show_index()
	view.entries_per_page = 24
	view.open_category("summoning")
	expect(view.filtered_entries().size() == stones, "one row per summon in Summoning")
	for entry in view.filtered_entries():
		var variants: Array = entry.variants
		expect(variants.size() == 2 and recipes.recipe(variants[1].index).summonOutput == entry.output,
			"stone calls the correct creature for " + str(entry.title))
	view.call("_filter_changed", "query", "Reedway Summoning Stone")
	expect(view.filtered_entries().size() == 1 and view.preview_title.text.contains("Otter"),
		"a differently named stone finds its summon")
	var preview := page_text(view.entry_page)
	expect(preview.contains("Summon Otter") and preview.contains("Bind Reedway Summoning Stone")
		and preview.contains("Crystal"), "preview shows both recipes, including the stone's extra ingredient")
	await capture("08-summoning-preview")
	var jumps := view.entry_page.get_node("AlternativeRecipes")
	jumps.get_child(1).pressed.emit()
	await settle()
	var scroll := view.content_scroll.scroll_vertical
	window.call("close")
	window.call("toggle_encyclopedia")
	await settle()
	expect(scroll > 0 and view.content_scroll.scroll_vertical == scroll,
		"closing and reopening keeps the player at the selected stone section")
	var ledger_location := view.current_location()
	view.full_article_button.pressed.emit()
	var article_location := view.current_location()
	window.call("toggle_encyclopedia")
	window.call("toggle_encyclopedia")
	expect(view.current_location() == article_location and not view.ledger_column.visible,
		"reopening retains the full article")
	view.reset_to_index()
	view.restore_location(article_location)
	var article := page_text(view.entry_page)
	expect(view.page_key() == "entry:summoning:otter" and article.contains("Summon Otter")
		and article.contains("Bind Reedway Summoning Stone"), "restored article includes both sections")
	await capture("09-summoning-article")
	view.go_back()
	expect(view.current_location() == ledger_location, "Back restores the saved search and selection")
	view.set_bookmarks([{"key": "entry:summoning:reedway-summoning-stone", "label": "Stone"}])
	view.open_page_key("entry:summoning:reedway-summoning-stone")
	expect(view.page_title().contains("Otter") and view.bookmark_entry_button.text.contains("Saved"),
		"old stone links and bookmarks resolve to the shared article")
	view.set_bookmarks([])
	view.restore_location({"page": {"kind": "entry", "category": "summoning", "id": "missing"}})
	expect(view.page_key() == "index", "a retired article falls back to the index")
	view.restore_location({"page": {"kind": "browse", "page": []}})
	expect(view.page_key() == "index", "malformed settings are ignored")
	view.open_category("summoning", 1)
	view.call("_filter_changed", "sort", "level_desc")
	view.next_button.pressed.emit()
	var last_row := view.ledger.get_root().get_child(view.ledger.get_root().get_child_count() - 1)
	last_row.select(0)
	view.ledger.item_selected.emit()
	var saved_list := view.current_location()
	view.reset_to_index()
	view.restore_location(saved_list)
	await settle()
	expect(view.current_location() == saved_list and view.ledger.get_scroll().y > 0,
		"restoring a sorted page brings a selected row below the fold into view")
	view.show_index()
	view.open_category("gathering", 0)
	view.call("_filter_changed", "type", "resource")
	var resources: Array = data("res://data/harvesting/catalog.json").resources
	expect(view.filtered_entries().size() == resources.size(), "one harvesting row per installed resource")
	for resource: Dictionary in resources:
		var matched := false
		for entry: Dictionary in view.filtered_entries():
			if str(entry.title) != str(resource.name): continue
			matched = true
			expect(int(entry.level) == int(resource.level) and str(entry.book) == str(resource.knowledge),
				"harvesting metadata matches the installed resource: " + str(resource.name))
		expect(matched, "resource is reachable: " + str(resource.name))
	view.call("_filter_changed", "book_filter", 1)
	expect(view.filtered_entries().is_empty(), "harvesting does not invent research prerequisites")
	view.call("_filter_changed", "book_filter", 2)
	expect(view.filtered_entries().size() == resources.size(), "no-book filter includes harvesting resources")
	view.call("_filter_changed", "limit_level", true)
	view.call("_filter_changed", "max_level", 0)
	var level_zero_titles: Array[String] = []
	for entry: Dictionary in view.filtered_entries():
		level_zero_titles.append(str(entry.title))
	level_zero_titles.sort()
	expect(level_zero_titles == ["Berries", "Sage", "Sunleaf"],
		"level-zero resources remain available through the recommended-level filter")
	view.call("_filter_changed", "max_level", 18)
	view.call("_filter_changed", "sort", "level")
	view.call("_filter_changed", "query", "iron ore")
	var harvest_row := view.ledger.get_root().get_first_child()
	while harvest_row != null and str(harvest_row.get_metadata(0)) != "entry:gathering:iron-ore":
		harvest_row = harvest_row.get_next()
	if harvest_row != null:
		harvest_row.select(0)
		view.ledger.item_selected.emit()
	expect(harvest_row != null and harvest_row.get_text(3) == "18" and harvest_row.get_text(4) == "None",
		"harvesting ledger shows the recommended level and explicit no-book requirement")
	expect(page_text(view.entry_page).contains("Recommended Harvesting level")
		and page_text(view.entry_page).contains("Knowledge needed")
		and page_text(view.entry_page).contains("Pickaxe"), "resource preview shows level, knowledge and tool")
	await capture("06-harvesting-ledger")
	var harvesting_key := view.page_key()
	view.full_article_button.pressed.emit()
	expect(view.page_key() == "entry:gathering:iron-ore", "resource full articles have stable page keys")
	var harvest_text := page_text(view.entry_page)
	expect(harvest_text.contains("not a minimum level") and harvest_text.contains("Iron Bar"),
		"resource article explains recommended levels and links to recipe uses")
	await capture("07-harvesting-article")
	view.go_back()
	expect(view.page_key() == harvesting_key, "Back restores harvesting filters and selection")
	view.search("iron bar")
	view.open_entry("alchemy", "iron-bar")
	var materials_link := false
	for pair: Array in (view.call("_entry", "alchemy", "iron-bar") as Dictionary).facts:
		if str(pair[0]) == "Required materials":
			materials_link = str(pair[1]).contains("entry:gathering:iron-ore")
	expect(materials_link, "recipe ingredient links resolve to harvesting resources")
	view.show_index()
	view.open_entry("perks", "perk-standard-bearer")
	expect(page_text(view.entry_page).contains("Tier"), "authored structured perk sections are preserved")
	expect(not view.matches("Mortar and Pestle").is_empty(), "tools are searchable")
	view.open_page_key("entry:world:world-weather-todo")
	expect(page_text(view.entry_page).contains("Night reduces"), "old bookmark IDs reach corrected material")
	expect(view.entry_page.find_child("ArticleSections", true, false) != null, "full articles keep section navigation")
	view.search("zzzx-no-results")
	view.open_page_key("cat:alchemy:0")
	expect(view.page_key() == "cat:alchemy:0", "legacy category bookmarks still resolve")
	expect(not view.filtered_entries().is_empty() and view.search_edit.text.is_empty(), "legacy category bookmarks clear unrelated search filters")
	view.call("_filter_changed", "sort", "level_desc")
	var browse_key := view.page_key()
	view.show_index()
	view.open_page_key(browse_key)
	expect(view.sort_filter.selected == 3, "filtered-view bookmarks round trip")
	root.size = Vector2i(1024, 720)
	await settle()
	var panel: PanelContainer = window.get("panel")
	expect(panel.position.x >= 0 and panel.position.x + panel.size.x <= 1024 - 96,
		"the dense window fits at 1024 width without covering the resource rail")
	expect(view.ledger.get_global_rect().end.x <= panel.get_global_rect().end.x, "ledger stays inside the window")
	await capture("05-ledger-1024")
	view.show_index()
	view.open_category("bestiary")
	var creatures := view.filtered_entries()
	expect(creatures.size() == 447 and view.ledger.get_column_title(4) == "Strength", "all creatures share a strength column")
	expect(view.sort_filter.get_item_text(view.sort_filter.selected) == "Strength ↑", "weakest first by default")
	var weakest := int(creatures.front().rating)
	for i in range(1, creatures.size()):
		expect(creatures[i - 1].rating <= creatures[i].rating, "strength sorts the entire catalogue")
	view.ledger.column_title_clicked.emit(4, MOUSE_BUTTON_LEFT)
	expect(view.filtered_entries()[0].rating == creatures[-1].rating, "first click reverses default")
	view.ledger.column_title_clicked.emit(4, MOUSE_BUTTON_LEFT)
	expect(view.ledger.get_root().get_first_child().get_icon(0) != null, "creature portraits load")
	await capture("06-bestiary")
	for alias in ["Kobold Seer", "Veinseam Diviner", "kobold_geomancer", "kobold_seer"]:
		view.call("_filter_changed", "query", alias)
		expect(view.filtered_entries().any(func(row: Dictionary): return row.id == "kobold_geomancer" and row.title == "Kobold Seer"),
			"the new name, previous name, spawn name and ID open the same record for " + alias)
	view.call("_filter_changed", "query", "")
	view.tier_filter.item_selected.emit(4)
	expect(view.filtered_entries().all(func(entry: Dictionary): return entry.rating >= 150 and entry.rating < 240),
		"Elite filter matches the server's Look thresholds")
	await capture("06-elite")
	view.tier_filter.item_selected.emit(0)
	view.ledger.column_title_clicked.emit(2, MOUSE_BUTTON_LEFT)
	view.ledger.column_title_clicked.emit(2, MOUSE_BUTTON_LEFT)
	creatures = view.filtered_entries()
	expect(creatures[0].health > creatures[-1].health, "health sorts numerically in descending order")
	view.open_page_key("entry:bestiary:rabbit")
	expect(page_text(view.entry_page).contains("12 HP") and page_text(view.entry_page).contains("Minor"),
		"rabbit article shows the new base health and rating")
	await capture("07-rabbit")
	view.open_page_key("entry:bestiary:dire_mammoth")
	expect(page_text(view.entry_page).contains("Hornmere · Winter only"),
		"seasonal visits are distinct from permanent homes")
	await capture("08-winter")
	var visitor := view.call("_entry", "bestiary", "dire_mammoth") as Dictionary
	expect(str(visitor.facts).contains("url=entry:maps:hornmere"), "visitors link to their seasonal home")
	view.open_page_key("entry:world:time")
	expect(page_text(view.entry_page).contains("4:30") and page_text(view.entry_page).contains("September"),
		"time guide explains the game clock and monthly seasons")
	expect(view.entry_ids_in("maps").count("pinebrow") == 1, "one map article per named habitat")
	view.open_page_key("entry:maps:pinebrow-deep-workings")
	expect(page_text(view.entry_page).contains("Typical strength 65") and page_text(view.entry_page).contains("774"),
		"the ordinary cave strength and the late hunt warning are both visible")
	await capture("09-workings")
	view.open_page_key("entry:maps:whitepeak")
	expect(page_text(view.entry_page).contains("477–488"), "seasonal map range")
	view.open_page_key("entry:maps:the-old-seam")
	expect(page_text(view.entry_page).contains("No wild residents"), "safe mining area")
	view.show_index()
	view.open_category("maps")
	expect(view.ledger.get_column_title(3) == "Peak" and view.ledger.get_column_title(4) == "Typical strength",
		"map list compares the usual population and the strongest resident")
	view.ledger.column_title_clicked.emit(4, MOUSE_BUTTON_LEFT)
	var grounds := view.filtered_entries()
	expect(grounds[0].rating == 0 and grounds[2].id == "warrenmead" and not grounds[-1].has("rating"),
		"quiet rooms sort first and unrated maps stay last")
	await capture("10-habitats")
	view.ledger.column_title_clicked.emit(3, MOUSE_BUTTON_LEFT)
	view.ledger.column_title_clicked.emit(3, MOUSE_BUTTON_LEFT)
	expect(view.filtered_entries()[0].id == "the-frozen-deep", "peak sort finds the Rime Matriarch")
	view.tier_filter.item_selected.emit(2)
	grounds = view.filtered_entries()
	expect(not grounds.is_empty() and grounds.all(func(g: Dictionary): return g.rating >= 45 and g.rating < 90),
		"map tier filter uses typical strength")
	await capture("11-hunt")
	view.tier_filter.item_selected.emit(0)
	view.show_index()
	expect(view.ledger.get_column_title(4) == "Book required", "normal ledger headers return")
	view.call("_filter_changed", "sort", "name_desc")
	view.call("_filter_changed", "topic", "bestiary")
	expect(view.filtered_entries()[0].rating == weakest,
		"topic rail uses strength order after another topic's sort")
	view.call("_filter_changed", "topic", "")
	expect(view.sort_filter.selected == 0, "other topics default to name order")
	view.call("_filter_changed", "type", "creature")
	expect(view.filtered_entries()[0].rating == weakest, "creature type starts at the weakest too")
	view.call("_filter_changed", "query", "stagheath autumn")
	expect(view.filtered_entries().any(func(entry: Dictionary): return entry.id == "autumn_antler_stag"),
		"map and season search includes visiting species")
	var tabs: TabContainer = window.get("tabs")
	tabs.current_tab = 0
	await settle()
	expect(panel.size.x <= 650, "other reference tabs retain compact sizing")
	print("encyclopedia ledger: %d checks, %d failures" % [checks, failures])
	window.queue_free()
	await process_frame
	quit(1 if failures else 0)

func settle() -> void:
	for i: int in range(5): await process_frame

func capture(name: String) -> void:
	await settle()
	var folder := "res://test-artifacts/encyclopedia-ledger"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	root.get_texture().get_image().save_png(folder.path_join(name + ".png"))

func page_text(node: Node) -> String:
	var text := ""
	if node is Label: text += node.text
	if node is Button: text += node.text
	if node is RichTextLabel: text += node.get_parsed_text()
	for child: Node in node.get_children(): text += " " + page_text(child)
	return text

