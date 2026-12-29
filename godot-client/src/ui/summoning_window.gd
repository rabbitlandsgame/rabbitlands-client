extends Control
## Summoning uses the same ID, product and ingredient claim as the mixing
## window. Only a legacy connection submits a selection of backpack slots.
const Parts := preload("res://src/ui/crafting_window_parts.gd")
const Book := preload("res://src/ui/companion_book.gd")
const Collection := preload("res://src/ui/companion_collection.gd")
const PactPage := preload("res://src/ui/companion_pact_page.gd")
const RESERVED_RIGHT_RAIL := 96.0
const TEAL := Color("8bdac7")
const RUST := Color("ffc096")
const RANK_HELP := ["Give this species a name.", "Respond faster and catch up sooner.",
	"Spend 20% less ether on calls and stones.", "Choose stronger or more frequent abilities.",
	"Show a golden crest and a legendary arrival."]
var catalog: ManufacturingCatalog
var spell_catalog: SpellCatalog
var panel: PanelContainer
var rows_box: VBoxContainer
var status_label: Label
var behavior_button: Button
var call_button: Button
var bind_button: Button
var stone_button: Button
var favorite_button: Button
var storage: CheckButton
var _summon: Callable
var _behavior: Callable
var _rows := {}
var _scroll: ScrollContainer
var _title: Label
var _profile: Label
var _detail: VBoxContainer
var _tab := 0
var _chosen := -1
var _pinned := -1
var _filters := Collection.new()
var _page: ScrollContainer
var _pending := false
var _calling := ""
var _prior_ids := {}
var _timer := Timer.new()
var _name_draft := ""
var _have_selection := false
var _tabs: Array[Button] = []
var send_command: Callable = func(text: String) -> Error: return Network.send_chat(text)
var send_mix: Callable = func(id: int, bank: bool, recipe: Dictionary) -> Error: return Network.mix_request(id, 1, bank, recipe)

func _ready() -> void:
	name = "SummoningLayer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	AppState.state_changed.connect(_changed)
	get_viewport().size_changed.connect(_fit)
	panel.minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	_timer.one_shot = true
	_timer.timeout.connect(func() -> void:
		_pending = false
		_calling = ""
		if is_open():
			_refresh()
			sync())
	add_child(_timer)

func configure(recipes: ManufacturingCatalog, _atlas: ItemAtlas, summon: Callable, behavior: Callable) -> void:
	catalog = recipes
	_summon = summon
	_behavior = behavior
	_populate()
	sync()

func is_open() -> bool:
	return panel.visible

func toggle() -> void:
	if panel.visible:
		close()
		return
	panel.show()
	panel.move_to_front()
	_have_selection = false
	_filters.reset(false)
	_pinned = -1
	_page.scroll_vertical = 0
	_tab = 0
	_fit()
	_select_initial()
	sync()
	_refresh()

func close() -> void:
	panel.hide()
	_name_draft = ""
	_calling = ""

func _refresh() -> void:
	if not AppState.companions.is_empty():
		send_command.call("#companion sync")

func _select_initial() -> void:
	if catalog == null or _rows.is_empty(): return
	var item: String = str(AppState.lantern_tutorial.get("item", ""))
	var favorite: String = str(AppState.companions.get("favorite", ""))
	var pick: int = _rows.keys()[0]
	for index: int in _rows:
		var definition := catalog.recipe(index)
		if definition.output == item and AppState.lantern_tutorial.get("active", false):
			pick = index
			break
		if favorite != "" and Book.details(definition).get("species") == favorite:
			pick = index
	_chosen = pick
	if _chosen == _rows.keys()[0]:
		_scroll.set_deferred("scroll_vertical", 0)
	else:
		_scroll.ensure_control_visible.call_deferred(_rows[_chosen])

func training_target(creature: String) -> Control:
	if creature.is_empty(): return behavior_button
	if catalog.recipe(_chosen).get("output") == creature and is_instance_valid(call_button) and call_button.is_visible_in_tree():
		return call_button
	for i: int in _rows:
		if catalog.recipe(i).output == creature: return _rows[i]
	return panel

func summon_recipes() -> Array[int]:
	var found: Array[int] = []
	if catalog:
		for i in catalog.count():
			if Book.is_call(catalog.recipe(i)): found.append(i)
		found.sort_custom(func(a: int, b: int) -> bool:
			return int(catalog.recipe(a).level) < int(catalog.recipe(b).level))
	return found

func _from_storage() -> bool:
	return storage.visible and storage.button_pressed and bool(AppState.mix_state.get("near_storage", false))

func blocking_reasons(index: int) -> Array[String]:
	if not catalog or catalog.recipe(index).is_empty(): return ["Unknown recipe"]
	return Book.availability(catalog, index, _from_storage()).reasons

func _changed(part: StringName) -> void:
	if part == &"connection" and AppState.companions.is_empty():
		_pending = false
		_timer.stop()
		close()
		return
	if part == &"mix_state" and not AppState.mix_state.get("running", false):
		_pending = false
		_timer.stop()
	if not panel.visible: return
	if part == &"companions" and not _calling.is_empty():
		# A successful call belongs in the world. Leave a refused call,
		# a spoiled mix or a stone being crafted in the book to try again.
		for pet: Dictionary in AppState.companions.active:
			if pet.species == _calling and not _prior_ids.has(int(pet.id)):
				_pending = false
				_timer.stop()
				close()
				return
		if AppState.companions.get("failed", false):
			_calling = ""
			_pending = false
			_timer.stop()
	if part == &"companions" and not _have_selection and AppState.companions.has("book"):
		_select_initial()
	if part in [&"companions", &"pact_tracking", &"stats", &"inventory", &"inventory_state", &"knowledge", &"combat_state", &"mix_state", &"lantern_tutorial"]:
		if part == &"stats" and not _timer.is_stopped(): return
		sync()

func _line(parent: Node, value: String, tone := Parts.IVORY, pixels := 13) -> Label:
	var note := Parts.label(parent, value, pixels)
	note.modulate = tone
	if pixels > 13: note.add_theme_font_size_override("font_size", pixels)
	return note

func _heading(row: HBoxContainer, title: String) -> Label:
	var label := _line(row, title, Parts.AMBER, 16)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

func _fit() -> void:
	if not is_open(): return
	var room := get_viewport_rect().size - Vector2(RESERVED_RIGHT_RAIL + 16, 102)
	panel.size = Vector2(minf(room.x, 836), minf(room.y, 502))
	var center := (room - panel.size) * 0.5 + Vector2(8, 19)
	WindowDrag.place_default(panel, center.clamp(Vector2(8, 8), (room - panel.size + Vector2(8, 8)).max(Vector2(8, 8))))

func _build() -> void:
	panel = PanelContainer.new()
	panel.name = "SummoningWindow"
	panel.hide()
	add_child(panel)
	panel.theme = theme.duplicate() if theme != null else Theme.new()
	panel.theme.set_color("font_color", "Label", Color.WHITE)
	panel.add_theme_stylebox_override("panel", Parts.style(Parts.BRONZE, Color("151510"), 7))
	var body := VBoxContainer.new()
	body.name = "SummoningBody"
	body.add_theme_constant_override("separation", 4)
	panel.add_child(body)
	var header := HBoxContainer.new()
	header.name = "SummoningHeader"
	body.add_child(header)
	_title = _heading(header, "Summoning")
	_title.custom_minimum_size.x = 146
	_profile = _line(header, "", TEAL)
	_profile.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_profile.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_profile.custom_minimum_size.x = 340
	_profile.mouse_filter = Control.MOUSE_FILTER_PASS
	behavior_button = Parts.button(header, "Behavior", func() -> void:
		if _behavior.is_valid(): _behavior.call())
	behavior_button.name = "SummoningBehavior"
	behavior_button.tooltip_text = "Set the default for current and future summons. Use the field bar to order one or all."
	Parts.button(header, "×", close).tooltip_text = "Close Summoning"
	var drag := WindowDrag.attach(panel, header)
	drag.edge_margin = 8
	drag.reserved_right = RESERVED_RIGHT_RAIL + drag.edge_margin
	drag.reserved_bottom = 86
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 8)
	body.add_child(split)
	_filters.setup()
	split.add_child(_filters)
	_filters.changed.connect(func() -> void:
		_scroll.scroll_vertical = 0
		_page.scroll_vertical = 0
		_have_selection = true
		sync())
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.name = "SummoningScroll"
	_scroll.custom_minimum_size.x = 248
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_filters.add_child(_scroll)
	rows_box = VBoxContainer.new()
	rows_box.name = "SummonRows"
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_box.add_theme_constant_override("separation", 2)
	_scroll.add_child(rows_box)
	var area := VBoxContainer.new()
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.add_theme_constant_override("separation", 5)
	split.add_child(area)
	var tabs := HBoxContainer.new()
	area.add_child(tabs)
	for label: String in ["Call", "Mastery", "Paths", "Compare"]:
		var button := Parts.button(tabs, label, _switch.bind(_tabs.size()))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tabs.append(button)
	_page = ScrollContainer.new()
	var page := _page
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	area.add_child(page)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 4)
	page.add_child(_detail)
	var bottom := HBoxContainer.new()
	body.add_child(bottom)
	status_label = _line(bottom, "", Parts.MUTED, 12)
	status_label.name = "SummoningStatus"
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.custom_minimum_size = Vector2(340, 22)
	storage = CheckButton.new()
	storage.text = "From storage"
	storage.tooltip_text = "Take ingredients from storage. Bound stones go into your pack."
	storage.add_theme_font_size_override("font_size", 12)
	storage.toggled.connect(func(_pressed: bool) -> void: sync())
	bottom.add_child(storage)

func _populate() -> void:
	_clear(rows_box)
	_rows.clear()
	for index: int in summon_recipes():
		var recipe := catalog.recipe(index)
		var row := Parts.button(rows_box, "", _choose.bind(index))
		row.name = "SummonRow%d" % index
		row.custom_minimum_size.y = 44
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.icon = Book.portrait(catalog, recipe.output)
		row.add_theme_constant_override("icon_max_width", 36)
		row.add_theme_font_size_override("font_size", 13)
		row.add_theme_constant_override("h_separation", 5)
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_rows[index] = row
		if _chosen < 0: _chosen = index

func _choose(index: int) -> void:
	_have_selection = true
	_chosen = index
	_page.scroll_vertical = 0
	_name_draft = ""
	if _tab == 2: _tab = 0
	sync()

func select_tracked_pact() -> void:
	for index: int in _rows:
		if Book.details(catalog.recipe(index)).get("species") == AppState.tracked_pact:
			_choose(index)
			_scroll.ensure_control_visible.call_deferred(_rows[index])
			return

func _pin() -> void:
	_pinned = _chosen
	_page.scroll_vertical = 0
	sync()

func _switch(tab: int) -> void:
	if tab == 3 and _pinned < 0: _pinned = _chosen
	_tab = tab
	_page.scroll_vertical = 0
	_name_draft = ""
	sync()

func _clear(parent: Node) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _highlight(button: Button, on: bool) -> void:
	var style := Parts.style(TEAL if on else Color("53482e"), Color("203832") if on else Color("201e18"), 4)
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_color_override("font_color", TEAL if on else Parts.IVORY)

func _command(args: String) -> void:
	if send_command.call("#companion " + args) != OK:
		status_label.text = "Could not reach the server."
	elif args.begins_with("stone "):
		_watch_call(args.trim_prefix("stone "))
		sync()

func _watch_call(species: String) -> void:
	_calling = species
	_prior_ids.clear()
	for pet: Dictionary in AppState.companions.get("active", []):
		_prior_ids[int(pet.id)] = true
	_pending = true
	_timer.start(6.0)

func sync() -> void:
	if not is_open() or catalog == null or _chosen < 0: return
	var field: Dictionary = AppState.companions
	_title.text = "Summoning   ·   %d" % int(AppState.stats.get("summoning", 0))
	_profile.text = "%s   %d / %d capacity" % [str(field.get("path", "")).capitalize(),
		int(field.get("used", 0)), int(field.get("capacity", 4))]
	var scaling: Dictionary = AppState.companion_book.get("scaling", {})
	_profile.tooltip_text = ""
	if not scaling.is_empty():
		_profile.text = "Attack %s%%  ·  Defense %s%%    " % [
			String.num(scaling.attack, 3).trim_suffix(".0"),
			String.num(scaling.defense, 3).trim_suffix(".0")] + _profile.text
		_profile.tooltip_text = ("Percent of wild levels before perks and paths.\n"
			+ "Attack rises from 50% to 150% at Summoning 100, then to 200% at 200.\n"
			+ "Defense rises from 25% to 100% over 200 levels.\n"
			+ "Calls and stones use your level when the companion arrives.")
	storage.visible = _tab == 0 and not field.is_empty() and AppState.mix_state.get("near_storage", false)
	if not AppState.mix_state.get("near_storage", false): storage.set_pressed_no_signal(false)
	for i in _tabs.size():
		_tabs[i].disabled = i != 0 and AppState.companion_book.is_empty()
		_highlight(_tabs[i], _tab == i)
	_filters.refresh_families()
	var shown: Array[int] = []
	var learned := 0
	for i: int in _rows:
		var row: Button = _rows[i]
		var def := catalog.recipe(i)
		var entry := Book.details(def)
		var known: bool = entry.get("pact", {}).get("learned", true)
		if known and (not entry.is_empty() or def.output in Book.LEGACY): learned += 1
		row.visible = _filters.matches(catalog, i, entry, _from_storage())
		if not row.visible: continue
		shown.append(i)
		var favored: bool = not entry.is_empty() and entry.species == field.get("favorite", "")
		var rate := "%d%%" % Book.odds(def) if Book.eligibility(def).is_empty() else "—"
		if not known:
			rate = "Trial" if entry.has("trial") else ("Discovered" if entry.pact.seen else "Locked")
		row.text = ("★ " if favored else "") + str(def.output) + "\nLv %d   ·   %s   ·   %s" % [int(def.level), str(entry.get("role", "Companion")), rate]
		var level_tag := "Required level" if entry.get("pact", {}).get("strict", false) else "Recommended level"
		row.tooltip_text = "%s  ·  %s %d\n%s" % [def.output, level_tag, int(def.level),
			entry.get("description", "Select to inspect requirements.")]
	_filters.counter.text = "%d shown    ·    %d / %d learned" % [shown.size(), learned, _rows.size()]
	if not shown.is_empty() and not shown.has(_chosen):
		_chosen = shown[0]
		_name_draft = ""
	for index: int in shown:
		_highlight(_rows[index], index == _chosen)
	var notice: String = str(field.get("notice", ""))
	var guide: Dictionary = AppState.lantern_tutorial
	if notice.is_empty() and guide.get("active", false) and guide.get("control") == "summoning":
		notice = str(guide.get("hint", ""))
	status_label.text = notice if notice else "Call outside combat. Stones require the listed level. Animal Nexus applies to both."
	status_label.modulate = RUST if field.get("failed", false) else Parts.MUTED
	if _tab == 1 and _detail.get_viewport().gui_get_focus_owner() is LineEdit and _detail.is_ancestor_of(_detail.get_viewport().gui_get_focus_owner()):
		return
	_clear(_detail)
	call_button = null
	bind_button = null
	stone_button = null
	favorite_button = null
	var recipe := catalog.recipe(_chosen)
	var entry := Book.details(recipe)
	if _tab == 2:
		_paths()
		return
	if shown.is_empty():
		_line(_detail, "No companions match these filters.", Parts.AMBER, 16)
		Parts.button(_detail, "Show all companions", _filters.reset)
		return
	if _tab == 3 and _pinned >= 0:
		PactPage.compare(_detail, catalog, _chosen, _pinned, _pin)
		return
	var hero := HBoxContainer.new()
	hero.add_theme_constant_override("separation", 8)
	_detail.add_child(hero)
	Parts.icon(hero, Book.portrait(catalog, recipe.output), 58 if _tab == 1 else 72)
	var title := VBoxContainer.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.alignment = BoxContainer.ALIGNMENT_CENTER
	title.add_theme_constant_override("separation", 1)
	hero.add_child(title)
	var heading := str(entry.get("role", "Companion"))
	if entry.has("family"): heading += "   ·   " + str(entry.family)
	_line(title, heading.to_upper(), TEAL, 11)
	_line(title, str(recipe.output), Parts.AMBER, 18)
	if not entry.is_empty():
		var caption := "Next call" if entry.has("native") else "Base"
		_line(title, "%s   %d HP   ·   %d attack   ·   %d defense" % [caption, entry.hp, entry.attack, entry.defense], Parts.IVORY, 12)
		if entry.has("native"):
			_line(title, "Wild   %d HP   ·   %d attack   ·   %d defense" % entry.native, Parts.MUTED, 12)
		favorite_button = Parts.button(hero, "★" if entry.species == field.favorite else "☆", _command.bind("favorite " + str(entry.species)))
		favorite_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		favorite_button.custom_minimum_size.x = 32
		favorite_button.add_theme_font_size_override("font_size", 17)
		favorite_button.tooltip_text = "Remember this favorite when saving an equipment loadout"
	if _tab == 0 and entry.has("trial") and entry.trial.has("choices"):
		PactPage.trial(_detail, entry, recipe, _command, spell_catalog)
		return
	if _tab == 1 and not entry.is_empty():
		PactPage.crest(_detail, entry, _command)
		_mastery(entry)
		return
	_cast(recipe, entry)

func _cast(recipe: Dictionary, entry: Dictionary) -> void:
	if not entry.is_empty():
		var skill := Parts.card(_detail)
		_line(skill, "%s   ·   %ds" % [entry.ability, entry.seconds], TEAL, 14)
		_line(skill, entry.description, Parts.IVORY, 12)
	_line(_detail, "Animal Nexus %d    ·    %d ether    ·    %d capacity    ·    %d XP" % [
		recipe.animalNexus, entry.get("mana", recipe.mana), entry.get("cost", 2), recipe.experience], Parts.AMBER, 12)
	if entry.get("solo", false):
		_line(_detail, "Requires the entire pack, including on the Packmaster path.", RUST, 12)
	var ingredients := PackedStringArray()
	for mat: Dictionary in recipe.ingredients:
		ingredients.append("%d× %s" % [mat.quantity, mat.name])
	_line(_detail, "   ".join(ingredients))
	if not entry.get("pact", {}).get("learned", true):
		if entry.has("trial"):
			PactPage.trial(_detail, entry, recipe, _command, spell_catalog)
		else:
			PactPage.discovery(_detail, entry, recipe, _command)
		return
	var reasons := blocking_reasons(_chosen)
	var pct := Book.odds(recipe)
	var risk := float(entry.get("loss", (100 - pct) * 0.2))
	var odds := "%d%% success    ·    %s%% chance to fail and lose materials" % [pct, str(snappedf(risk, 0.01))]
	if pct == 100: odds = "First call guaranteed"
	_line(_detail, odds, TEAL if pct >= 50 else RUST, 12)
	var actions := HBoxContainer.new()
	_detail.add_child(actions)
	var busy := _pending or bool(AppState.mix_state.get("running", false))
	call_button = Parts.button(actions, "Call companion", _request.bind(_chosen), true)
	call_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	call_button.disabled = busy or not reasons.is_empty()
	call_button.tooltip_text = "\n".join(reasons) if reasons else "Make one call from " + ("storage" if _from_storage() else "your pack")
	var detail := str(reasons[0]) if reasons else ""
	if not entry.is_empty() and int(entry.stone) >= 0:
		var index := Book.resolve(catalog, int(entry.stone))
		if index >= 0:
			var binding := catalog.recipe(index)
			var gem: Dictionary = binding.ingredients.back()
			var needed := blocking_reasons(index)
			bind_button = Parts.button(actions, "Bind stone", _request.bind(index))
			bind_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bind_button.disabled = busy or not needed.is_empty()
			bind_button.tooltip_text = "%s\n%s%% success · %s%% risk of failure with loss\n%s" % [
				binding.output, int(entry.bind_chance), entry.bind_loss, "\n".join(needed)]
			var carried := Book.carried(recipe)
			var stone_needs := Book.eligibility(recipe, true)
			stone_button = Parts.button(actions, "Use stone (%d)" % carried, _command.bind("stone " + str(entry.species)))
			stone_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			stone_button.disabled = busy or not stone_needs.is_empty()
			stone_button.tooltip_text = "\n".join(stone_needs) if stone_needs else "Guaranteed call from your pack. Costs no ether."
			_line(_detail, "Bind with %d× %s extra and 1 food  ·  %d%% success" % [gem.quantity, gem.name, entry.bind_chance], Parts.MUTED, 12)
			if detail.is_empty() and not needed.is_empty(): detail = "Binding · " + needed[0]
	if busy: detail = "Preparing…"
	if detail: _line(_detail, detail, RUST, 12)
	PactPage.crest(_detail, entry, _command)

func _request(index: int) -> void:
	if _pending or not is_open() or not blocking_reasons(index).is_empty(): return
	if AppState.companions.is_empty():
		var selection: Array[Dictionary] = []
		selection.assign(Book.availability(catalog, index, false).selection)
		if selection.is_empty() or not _summon.is_valid(): return
		_summon.call(selection)
	elif send_mix.call(catalog.wire_id(index), _from_storage(), catalog.recipe(index)) != OK:
		status_label.text = "Could not reach the server."
		return
	_watch_call(Book.details(catalog.recipe(index)).get("species", "") if Book.is_call(catalog.recipe(index)) else "")
	sync()
	status_label.text = "Preparing %s…" % catalog.recipe(index).output

func _mastery(entry: Dictionary) -> void:
	var ranks: Array = AppState.companion_book.ranks
	var rank := int(entry.rank)
	var progress := "%s   ·   %d shared %s" % [ranks[rank - 1][1] if rank else "New bond",
		int(entry.fights), "victory" if int(entry.fights) == 1 else "victories"]
	if rank < ranks.size():
		progress += "   ·   %d to %s" % [int(ranks[rank][0]) - int(entry.fights), ranks[rank][1]]
	_line(_detail, progress, TEAL, 14)
	if rank < 4:
		_line(_detail, "Your leading companion earns one point per shared victory.", Parts.IVORY, 12)
	if rank > 0:
		var row := HBoxContainer.new()
		_detail.add_child(row)
		var edit := LineEdit.new()
		edit.placeholder_text = "Companion name"
		edit.max_length = 16
		edit.text = _name_draft if _name_draft else entry.nickname
		edit.text_changed.connect(func(value: String) -> void: _name_draft = value)
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(edit)
		var save_name := func() -> void:
			edit.release_focus()
			_name_draft = ""
			_command("name " + entry.species + " " + edit.text.strip_edges())
		Parts.button(row, "Save name", save_name)
		edit.text_submitted.connect(func(_value: String) -> void: save_name.call())
	if rank >= 4:
		var choices := HBoxContainer.new()
		_detail.add_child(choices)
		for style: String in ["focus", "flow"]:
			var label := "Focus · 20% stronger" if style == "focus" else "Flow · 25% shorter cooldown"
			var button := Parts.button(choices, label, _command.bind("style " + str(entry.species) + " " + style))
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_highlight(button, entry.style == style)
	for i in mini(ranks.size(), RANK_HELP.size()):
		_line(_detail, "%s %d   %s   ·   %s" % ["✓" if i < rank else "○", ranks[i][0], ranks[i][1], RANK_HELP[i]], TEAL if i < rank else Parts.MUTED, 12)

func _paths() -> void:
	var field: Dictionary = AppState.companions
	var book: Dictionary = AppState.companion_book
	var unlocked := int(AppState.stats.get("summoning", 0)) >= int(book.unlock)
	_line(_detail, "Choose your path" if unlocked else "Paths open at Summoning %d" % book.unlock, Parts.AMBER, 16)
	_line(_detail, "Change paths freely outside combat with no companions on the field.", Parts.MUTED, 12)
	for key: String in book.paths:
		var card := Parts.card(_detail)
		var line := HBoxContainer.new()
		card.add_child(line)
		_heading(line, key.capitalize())
		var active: bool = field.path == key
		var select := Parts.button(line, "Active" if active else "Select", _command.bind("path " + key))
		select.disabled = active or not unlocked or field.used > 0
		_highlight(select, active)
		_line(card, book.paths[key], Parts.IVORY, 12)
	if field.path:
		Parts.button(_detail, "Return to general training", _command.bind("path none")).disabled = field.used > 0
