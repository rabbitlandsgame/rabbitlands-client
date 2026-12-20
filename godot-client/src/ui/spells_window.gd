extends Control
## Compact action library. The server remains authoritative for costs and use.
const PreviewPane := preload("res://src/ui/action_preview_pane.gd")
const UI := preload("res://src/ui/action_book_ui.gd")
const TextColors := preload("res://src/ui/text_colors.gd")
const TechniquesPanel := preload("res://src/ui/techniques_panel.gd")
const TacticsPanel := preload("res://src/ui/combat_tactics_panel.gd")
const TacticsStyle := preload("res://src/ui/combat_tactics_style.gd")
const PANEL_SIZE := Vector2(716, 636)
const TACTICS_SIZE := Vector2(908, 568)
const RESERVED_RIGHT_RAIL := 96.0
const GROUP_ORDER: Array[String] = SpellCatalog.GROUP_ORDER

## EL dims what you cannot cast rather than hiding it, so it can still be
## clicked and read.
const BLOCKED_ALPHA := 0.45
const ICON_SIZE := Vector2(36.0, 36.0)
const TARGET_COLUMNS: Array[String] = ["self", "target", "allies", "burst"]
const EFFECT_COLUMN_WIDTH := 148.0
const TARGET_COLUMN_WIDTH := 44.0
const SpellButton := preload("res://src/ui/prepared_spell_button.gd")
const EffectPreview := preload("res://src/ui/spell_effect_preview.gd")
const EFFECT_LABELS := {
	"harm": "Magic Damage", "heat_bolt": "Fire Damage", "cold_bolt": "Frost Damage",
	"radiation_bolt": "Radiation Damage", "mana_drain": "Ether Drain",
	"mana_restore": "Restore Ether",
	"invisibility": "Conceal", "magic_protection": "Magic Ward",
	"heat_protection": "Heat Ward", "cold_protection": "Cold Ward",
	"radiation_protection": "Radiation Ward", "element_ward": "Elemental Ward",
	"expose_magic": "Weaken Magic", "expose_heat": "Weaken Heat",
	"expose_cold": "Weaken Cold", "expose_radiation": "Weaken Radiation",
}


var catalog: SpellCatalog
var selected_spell_id := -1
var panel: PanelContainer
var name_label: Label
var description_label: Label
var numbers_label: Label
var potency_label: Label
var casts_label: Label
var knowledge_label: Label
var reagents_label: Label
var reagents_rows: VBoxContainer
var _reagent_scroll: ScrollContainer
var requirements_rows: VBoxContainer
var cast_button: Button
var status_label: Label
var effect_preview
var preview_pane: PreviewPane
var _hint: Label
var selected_icon: TextureRect
var favorite_button: Button
var search: LineEdit
var scope_filter: OptionButton
var browser_picker: OptionButton
var power_picker: SpinBox
var slot_picker: OptionButton
var loadout
var requested_power := 1
var current_tab := "magic"
var techniques_panel: VBoxContainer
var tactics_panel: VBoxContainer
var _cast: Callable
var _rows: Dictionary = {}
var _groups: Dictionary = {}
var _buttons: Dictionary = {}
var _reasons: Dictionary = {}
var _tab_buttons: Dictionary = {}
var _tabs: HBoxContainer
var _filter_buttons: Dictionary = {}
var _favorites: Array = []
var _filter := "learned"
var _lesson_filters: Dictionary = {}
var _profile := ""
var _empty_label: Label
var _quote_request := ""
var _last_quote: Dictionary = {}
var _power_notice := ""
var _assign_button: Button
var _preparation_label: Label
var _prepare_controls: HBoxContainer
var _content_scroll: ScrollContainer
var _info_scroll: ScrollContainer
var _grid_headings: MarginContainer
var _grid_groups: VBoxContainer
var _magic_page: VBoxContainer
var _body: HBoxContainer
var _browser: VBoxContainer
var _inspector: PanelContainer
var _dragger: WindowDrag
var _item_atlas := ItemAtlas.new()
var _compact := false
var _short := false
var _hero: HBoxContainer
var _details_column: VBoxContainer
var _power_row: HBoxContainer
## State changed since the grid was last painted. Packets only mark this; the
## open Magic tab repaints once per frame and a closed book when it opens.
var _sync_pending := false
var _sync_queued := false

func _ready() -> void:
	name = "SpellsLayer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_item_atlas.configure(JSON.parse_string(FileAccess.get_file_as_string("res://data/items/atlases.json")))
	_build()
	panel.visibility_changed.connect(_restore_lesson_filters)
	panel.visibility_changed.connect(func():
		if not panel.visible:
			preview_pane.collapse()
			techniques_panel.preview_pane.collapse())
	AppState.magic_state_received.connect(_quote_state)
	AppState.state_changed.connect(_on_state_changed)
	get_viewport().size_changed.connect(_fit_panel)

func configure(value: SpellCatalog, cast: Callable) -> void:
	catalog = value
	_cast = cast
	_populate()
	sync()

func set_loadout(value) -> void:
	loadout = value
	techniques_panel.set_loadout(value)
	loadout.changed.connect(_on_loadout_changed)
	_restore_preferences()
	_refresh_preparation()

func _on_loadout_changed() -> void:
	if _profile != loadout.profile:
		_lesson_filters.clear()
		_restore_preferences()
		search.clear()
		_last_quote.clear()
		selected_spell_id = -1
		_filter_spells()
	_refresh_preparation()

func _restore_preferences() -> void:
	if loadout == null: return
	_profile = loadout.profile
	var preferences: Dictionary = loadout.book_preferences.get("magic", {})
	_favorites = preferences.get("favorites", []).duplicate()
	set_filter(str(preferences.get("filter", "learned")), false)

func _save_preferences() -> void:
	if loadout == null: return
	loadout.book_preferences["magic"] = {"filter": _lesson_filters.get("filter", _filter), "favorites": _favorites.duplicate()}
	loadout.save_book_preferences()

func reserve_bottom_hud(control: Control) -> void:
	_dragger.bottom_hud = control
	control.item_rect_changed.connect(_fit_panel)
	_fit_panel()

func is_open() -> bool:
	return panel.visible

func toggle() -> void:
	panel.visible = not panel.visible
	if panel.visible:
		panel.move_to_front()
		sync()
		_fit_panel()

func close() -> void:
	panel.hide()

func toggle_techniques() -> void:
	if panel.visible and current_tab == "techniques": close()
	else: open_tab("techniques")

func open_tab(tab: String) -> void:
	set_tab(tab)
	if not panel.visible: toggle()
	else: panel.move_to_front()

## Show the inspector only. The player still chooses the power, target and cast.
func show_training_spell(spell_name: String) -> void:
	open_tab("magic")
	if spell_name.is_empty() or catalog == null:
		return
	for id: int in catalog.spell_ids():
		if catalog.spell(id).name != spell_name:
			continue
		if not _matches(id):
			_lesson_filters = {"search": search.text, "scope": scope_filter.selected, "filter": _filter}
			search.clear()
			scope_filter.select(0)
			set_filter("all", false)
		_on_spell_pressed(id)
		_content_scroll.ensure_control_visible.call_deferred(_buttons[id])
		return

func _restore_lesson_filters() -> void:
	if panel.visible or _lesson_filters.is_empty():
		return
	# Leave a new search or filter the player deliberately chose alone.
	if search.text.is_empty() and scope_filter.selected == 0:
		search.text = _lesson_filters.search
		scope_filter.select(_lesson_filters.scope)
		set_filter(_lesson_filters.filter, false)
	_lesson_filters.clear()

func set_tab(tab: String) -> void:
	current_tab = tab if tab in ["magic", "techniques", "tactics"] else "magic"
	if current_tab != "magic": preview_pane.collapse()
	if current_tab != "techniques": techniques_panel.preview_pane.collapse()
	_magic_page.visible = current_tab == "magic"
	techniques_panel.visible = current_tab == "techniques"
	tactics_panel.visible = current_tab == "tactics"
	_style_tactics_chrome(current_tab == "tactics")
	for key in _tab_buttons:
		(_tab_buttons[key] as Button).set_pressed_no_signal(key == current_tab)
	if current_tab == "techniques": techniques_panel.sync()
	elif current_tab == "tactics": tactics_panel.refresh()
	else: sync()
	_fit_panel.call_deferred()

func _style_tactics_chrome(active: bool) -> void:
	var title := panel.get_node("SpellsBody/SpellsHeader/SpellsTitle") as Label
	var header := title.get_parent()
	var column := panel.get_node("SpellsBody")
	var compact_header := active or _short
	var destination: Node = header if compact_header else column
	if _tabs.get_parent() != destination:
		_tabs.reparent(destination)
		destination.move_child(_tabs, 1)
	_tabs.size_flags_horizontal = Control.SIZE_SHRINK_END if compact_header else Control.SIZE_FILL
	title.text = "Tactics" if active else "Spells & Techniques"
	title.add_theme_font_size_override("font_size", 23 if active else 18)
	if active:
		title.add_theme_color_override("font_color", TacticsStyle.INK)
		title.add_theme_font_override("font", TacticsStyle.heading_font())
	else:
		TextColors.bind(title, "book_text")
		title.remove_theme_font_override("font")
	panel.add_theme_stylebox_override("panel", TacticsStyle.box(TacticsStyle.SURFACE, TacticsStyle.BRASS, 10) if active else UI.box(UI.SURFACE, Color("987542"), 10))
	# Keep navigation to Magic and Techniques, but let the Tactics page own its
	# palette. All overrides are restored when another page is selected.
	for button: Button in _tab_buttons.values():
		button.add_theme_font_size_override("font_size", 12 if active else 13)
		button.custom_minimum_size.y = 24 if active else 28
		if active:
			button.add_theme_color_override("font_color", TacticsStyle.MUTED)
			button.add_theme_color_override("font_pressed_color", TacticsStyle.INK)
			button.add_theme_stylebox_override("normal", TacticsStyle.box(Color("1c1b15"), TacticsStyle.EDGE, 4))
			button.add_theme_stylebox_override("pressed", TacticsStyle.box(TacticsStyle.MOSS, TacticsStyle.BRASS, 4))
		else:
			TextColors.bind(button, "book_text")
			TextColors.bind(button, "ui_pressed", "font_pressed_color")
			button.add_theme_stylebox_override("normal", UI.box(Color("17120d"), Color("80623b")))
			button.add_theme_stylebox_override("pressed", UI.box(Color("45331f"), UI.GOLD))

func edit_prepared_slot(index: int) -> void:
	if loadout == null or index < 0 or index >= loadout.slots.size(): return
	var entry: Dictionary = loadout.slots[index]
	if not str(entry.get("technique", "")).is_empty():
		open_tab("techniques")
		techniques_panel.edit_slot(index, str(entry.technique))
		return
	open_tab("magic")
	slot_picker.select(index)
	search.clear()
	scope_filter.select(0)
	set_filter("all")
	_filter_spells()
	if int(entry.id) >= 0:
		_on_spell_pressed(int(entry.id))
		requested_power = int(entry.power)
		power_picker.set_value_no_signal(requested_power)
		_quote_request = ""
		_last_quote.clear()
		_refresh_details()

func group_of(spell_id: int) -> String:
	return catalog.group_of(spell_id) if catalog != null else "Utility"

## Library placement never changes the spell's real scope or targeting.
func column_for(spell_id: int) -> String:
	var scope := str(catalog.spell(spell_id).get("scope", "self"))
	return scope if scope in TARGET_COLUMNS else "self"

func _on_state_changed(path: StringName) -> void:
	if path in [&"spells", &"stats", &"inventory", &"knowledge", &"spell_power"]:
		_quote_request = ""
		_last_quote.clear()
		_power_notice = ""
		# Combat and harvesting send several of these a second. A closed book
		# (or the Techniques tab) catches up when the grid is shown again.
		_sync_pending = true
		_queue_sync()

func _grid_shown() -> bool:
	return panel != null and panel.visible and current_tab == "magic"

func _queue_sync() -> void:
	if _sync_pending and _grid_shown() and not _sync_queued:
		_sync_queued = true
		_flush_sync.call_deferred()

func _flush_sync() -> void:
	_sync_queued = false
	if _sync_pending and _grid_shown(): sync()

func sync() -> void:
	if catalog == null: return
	_refresh_availability()
	if _grid_shown():
		_filter_spells()
		_refresh_details()

func _refresh_availability() -> void:
	_sync_pending = false
	_reasons.clear()
	var totals := SpellCatalog.reagent_totals(AppState.inventory)
	for id: int in catalog.spell_ids():
		var reasons := catalog.unavailable_reasons(id, AppState.known_knowledge, AppState.stats, AppState.inventory, totals)
		_reasons[id] = reasons
		var button: Button = _buttons.get(id)
		if button != null:
			UI.icon_availability(button, reasons.is_empty())
			button.tooltip_text = "%s\n%s" % [catalog.spell(id).name, str(catalog.spell(id).get("scope", "self")).capitalize()]
			if not reasons.is_empty(): button.tooltip_text += "\n" + "\n".join(reasons)

func set_filter(value: String, save := true) -> void:
	if save:
		preview_pane.collapse()
		_lesson_filters.clear()
	_filter = value if value in _filter_buttons else "all"
	for key in _filter_buttons:
		(_filter_buttons[key] as Button).set_pressed_no_signal(key == _filter)
	if save: _save_preferences()
	_filter_spells()

func _toggle_favorite() -> void:
	if selected_spell_id < 0: return
	if selected_spell_id in _favorites: _favorites.erase(selected_spell_id)
	else: _favorites.append(selected_spell_id)
	_save_preferences()
	_filter_spells()
	_refresh_details()

func _matches(id: int) -> bool:
	var spell := catalog.spell(id)
	var scope := str(spell.get("scope", "self"))
	var scopes := ["", "self", "target", "allies", "burst", "utility"]
	var wanted: String = scopes[clampi(scope_filter.selected, 0, 5)]
	if not wanted.is_empty():
		if wanted == "utility" and scope in TARGET_COLUMNS: return false
		if wanted != "utility" and scope != wanted: return false
	var query := search.text.strip_edges().to_lower()
	var effect := catalog.effect_for(id)
	var haystack := "%s %s %s %s" % [spell.name, effect, spell.get("damage_type", ""), EFFECT_LABELS.get(effect, effect.capitalize())]
	if not query.is_empty() and not query in haystack.to_lower(): return false
	if _filter == "ready" and not (_reasons.get(id, []) as Array).is_empty(): return false
	if _filter == "learned" and not catalog.knows(id, AppState.known_knowledge): return false
	if _filter == "favorites" and id not in _favorites: return false
	return true

func _filter_spells() -> void:
	if catalog == null: return
	# The Ready filter reads availability, which packets for a closed book only mark.
	if _sync_pending and _filter == "ready": _refresh_availability()
	for id: int in _buttons:
		(_buttons[id] as Button).visible = _matches(id)
	var any_matches := false
	for row: HBoxContainer in _rows.values():
		var row_visible := false
		for target: String in TARGET_COLUMNS:
			var cell := row.get_node("%sCell" % target.capitalize()) as VBoxContainer
			var occupied := false
			for child in cell.get_children():
				if child is Button: occupied = occupied or child.visible
			(cell.get_node("Empty") as Label).visible = not occupied
			row_visible = row_visible or occupied
		row.visible = row_visible
		any_matches = any_matches or row_visible
	for section: VBoxContainer in _groups.values():
		var occupied := false
		for child in section.get_children():
			if child is HBoxContainer: occupied = occupied or child.visible
		section.visible = occupied
	_empty_label.visible = not any_matches
	# Preserve the family when a scope/search changes its visible variant.
	if selected_spell_id >= 0 and not (_buttons[selected_spell_id] as Button).visible:
		var family := catalog.effect_for(selected_spell_id)
		selected_spell_id = -1
		for id: int in _buttons:
			if (_buttons[id] as Button).visible and catalog.effect_for(id) == family:
				_on_spell_pressed(id)
				break
	if selected_spell_id < 0:
		for id: int in _buttons:
			if (_buttons[id] as Button).visible:
				_on_spell_pressed(id)
				break
	for id: int in _buttons:
		(_buttons[id] as Button).set_pressed_no_signal(id == selected_spell_id)
	if selected_spell_id < 0: _refresh_details()
	_refresh_preparation()

func _on_family_pressed(effect: String) -> void:
	for id: int in _buttons:
		if catalog.effect_for(id) == effect and (_buttons[id] as Button).visible:
			_on_spell_pressed(selected_spell_id if selected_spell_id >= 0 and catalog.effect_for(selected_spell_id) == effect and (_buttons[selected_spell_id] as Button).visible else id)
			return

func _on_spell_pressed(id: int) -> void:
	var replay := selected_spell_id == id
	if not _buttons.has(id): return
	selected_spell_id = id
	_quote_request = ""
	_last_quote.clear()
	_power_notice = ""
	if loadout != null: requested_power = loadout.power_for(id)
	power_picker.set_value_no_signal(requested_power)
	for key in _buttons: (_buttons[key] as Button).set_pressed_no_signal(key == id)
	_info_scroll.scroll_vertical = 0
	_reagent_scroll.scroll_vertical = 0
	_refresh_details()
	if replay: effect_preview.replay()
	_refresh_preparation()

func _set_status(text: String, ready: bool) -> void:
	status_label.text = ("✓ " if ready else "× ") + text
	TextColors.bind(status_label, "spell_ready" if ready else "spell_blocked")
	cast_button.disabled = not ready

func _refresh_details() -> void:
	potency_label.tooltip_text = ""
	# The inspector reads availability, which packets for a closed book only mark.
	if _sync_pending and catalog != null: _refresh_availability()
	UI.clear(reagents_rows)
	UI.clear(requirements_rows)
	if selected_spell_id < 0 or catalog == null:
		name_label.text = "Select a spell"
		description_label.text = "Select an icon to inspect its target, cost and requirements."
		numbers_label.text = ""
		potency_label.text = ""
		casts_label.text = ""
		casts_label.hide()
		knowledge_label.text = ""
		reagents_label.text = ""
		selected_icon.texture = null
		preview_pane.set_available(false)
		favorite_button.disabled = true
		status_label.text = ""
		cast_button.disabled = true
		effect_preview.set_spell({}, requested_power)
		return
	var definition := catalog.spell(selected_spell_id)
	name_label.text = str(definition.name)
	TextColors.bind(name_label, "spell_text")
	selected_icon.texture = catalog.icon_for(selected_spell_id)
	description_label.text = str(definition.get("description", ""))
	description_label.tooltip_text = description_label.text
	preview_pane.set_available(int(definition.get("visual", -1)) >= 0)
	favorite_button.disabled = false
	favorite_button.set_pressed_no_signal(selected_spell_id in _favorites)
	favorite_button.text = "★" if selected_spell_id in _favorites else "☆"
	favorite_button.tooltip_text = "Remove favorite" if selected_spell_id in _favorites else "Add favorite"
	requested_power = catalog.normalized_power(selected_spell_id, requested_power)
	effect_preview.set_spell(definition, requested_power)
	power_picker.max_value = catalog.max_power(selected_spell_id)
	power_picker.set_value_no_signal(requested_power)
	power_picker.visible = catalog.max_power(selected_spell_id) > 1
	_power_row.get_child(0).visible = power_picker.visible
	power_picker.tooltip_text = "The server checks the selected tier's Magic and Nexus requirements."
	numbers_label.text = "%s · Base ether %d" % [str(definition.get("scope", "self")).capitalize(), int(definition.get("mana", 0))]
	var magic := int(AppState.stats.get("magic", 0))
	var level := int(definition.get("level", 0))
	var recommended := int(definition.get("recommended_level", level))
	potency_label.text = "Unlock %d · Recommended %d" % [level, recommended]
	casts_label.text = ""
	casts_label.hide()
	UI.requirement(requirements_rows, "Magic %d" % level, "Current %d" % magic, magic >= level)
	var tome := catalog.knowledge_for(selected_spell_id)
	var known := catalog.knows(selected_spell_id, AppState.known_knowledge)
	knowledge_label.text = tome if not tome.is_empty() else "Every mage knows this"
	TextColors.bind(knowledge_label, "spell_ready" if known else "spell_blocked")
	knowledge_label.tooltip_text = "Known" if known else "Read this tome to learn the spell."
	# Passed level/knowledge checks stay available in the tooltip; the chosen
	# design prioritizes consumables over repeating satisfied prerequisites.
	requirements_rows.visible = magic < level and not _short
	knowledge_label.visible = not known and not _short
	name_label.tooltip_text = "Unlock Magic %d · Recommended %d (current %d)\n%s" % [level, recommended, magic, knowledge_label.text]
	reagents_label.text = "Reagents required"
	for reagent: Dictionary in definition.get("reagents", []):
		var quantity := int(reagent.get("quantity", 0))
		if quantity <= 0: continue # Power-dependent anchors come from the quote.
		_add_reagent(reagent, quantity, catalog.reagent_quantity(reagent, AppState.inventory))
	if reagents_rows.get_child_count() == 0: UI.requirement(reagents_rows, "None", "", true)
	var reasons: Array = _reasons.get(selected_spell_id, [])
	_set_status("Ready" if reasons.is_empty() else str(reasons[0]), reasons.is_empty())
	cast_button.text = "Cast" if _short else "Cast " + str(definition.name)
	cast_button.tooltip_text = "Cast " + str(definition.name)
	if AppState.authenticated:
		var token := "%d:%d" % [selected_spell_id, requested_power]
		if token != _quote_request:
			_quote_request = token
			status_label.text = "Checking cost and requirements…"
			TextColors.bind(status_label, "spell_muted")
			cast_button.disabled = true
			_refresh_preparation()
			Network.magic_request({"op": "preview", "id": selected_spell_id, "power": requested_power})
		elif not _last_quote.is_empty():
			_quote_state(_last_quote)

func _add_reagent(reagent: Dictionary, required: int, have: int) -> void:
	var title := str(reagent.get("name", SpellCatalog.reagent_name(reagent)))
	var image := int(reagent.get("image_id", -1))
	if image < 0 and selected_spell_id >= 0:
		for candidate: Dictionary in catalog.spell(selected_spell_id).get("reagents", []):
			if str(candidate.get("name", "")) == title:
				image = int(candidate.get("image_id", -1))
	var row := UI.requirement(reagents_rows, "%s ×%d" % [title, required], "Have %s" % preload("res://src/ui/reagent_pouch.gd").grouped(have), have >= required, _item_atlas.icon_for(image))
	row.set_meta("reagent", {"name": title, "required": required, "have": have})

func _quote_state(data: Dictionary) -> void:
	if data.get("kind") != "preview" or int(data.get("id", -1)) != selected_spell_id or int(data.get("requested", 0)) != requested_power: return
	_last_quote = data.duplicate(true)
	var effective := int(data.get("power", 1))
	if int(data.get("limit", 0)) >= 1 and effective != requested_power:
		_power_notice = str(data.get("power_reason", "The requested tier exceeds your current Magic or Magic Nexus.")) + " Using Power %d." % effective
		requested_power = effective
		power_picker.set_value_no_signal(effective)
		# Costs already describe this effective tier. Normalize the cache token
		# as well, so a late reply for the old request cannot restore it.
		_last_quote["requested"] = effective
		_quote_request = "%d:%d" % [selected_spell_id, effective]
		if loadout != null: loadout.remember_power(selected_spell_id, effective)
	effect_preview.set_spell(catalog.spell(selected_spell_id), int(data.get("power", 1)))
	numbers_label.text = "%s · Power %d / %d · Ether %d" % [str(catalog.spell(selected_spell_id).get("scope", "self")).capitalize(), int(data.get("power", 1)), int(data.get("limit", 1)), int(data.get("mana", 0))]
	if catalog.max_power(selected_spell_id) == 1:
		numbers_label.text = "Choose destination · Ether %d" % int(data.get("mana", 0))
	potency_label.tooltip_text = ""
	var quality: Dictionary = data.get("potency", {})
	casts_label.visible = data.has("casts_remaining")
	if data.has("casts_remaining"):
		casts_label.text = "Casts now: %s · Supplies: %s" % [preload("res://src/ui/reagent_pouch.gd").grouped(int(data.casts_remaining)) if data.casts_remaining != null else "Unlimited", preload("res://src/ui/reagent_pouch.gd").grouped(int(data.get("reagent_casts"))) if data.get("reagent_casts") != null else "Unlimited"]
		casts_label.tooltip_text = "Casts now includes current ether and the selected power's reagent costs. Supplies includes usable anchors after focus charges run out. Ether recovery is not predicted."
	if not quality.is_empty():
		var label := "Duration" if str(data.get("potency_applies_to", "amount")) == "duration" else "Potency"
		potency_label.text = "Unlock %d · Recommended %d\n%s %.0f%% average (%.0f–%.0f%%)" % [int(data.get("unlock_level", 0)), int(data.get("recommended_level", 0)), label, float(quality.get("mean", 100)), float(quality.get("minimum", 100)), float(quality.get("maximum", 100))]
		potency_label.tooltip_text = "Eligible spells do not fizzle. Average potency reaches 100% at the recommended level and 200% at twice that level. Utility outcomes stay fixed. Selected power controls ether and material costs."
		var estimate: Dictionary = data.get("damage_estimate", {})
		if estimate.has("one"):
			potency_label.tooltip_text += "\nAt average potency before defenses, one foe takes about %d damage." % int(estimate.one)
			if estimate.has("five"):
				potency_label.tooltip_text += " Against five foes, each takes about %d." % int(estimate.five)
	if catalog.max_power(selected_spell_id) == 1:
		potency_label.text = "Unlock %d · One casting level" % int(data.get("unlock_level", 0))
		potency_label.tooltip_text = "Recall always uses the same casting level and lets you choose a destination."
	UI.clear(reagents_rows)
	for reagent: Dictionary in data.get("reagents", []):
		if int(reagent.get("quantity", 0)) > 0:
			_add_reagent(reagent, int(reagent.quantity), int(reagent.get("have", 0)))
	if reagents_rows.get_child_count() == 0: UI.requirement(reagents_rows, "None", "", true)
	if not str(data.get("focus", "")).is_empty():
		UI.requirement(reagents_rows, str(data.focus), "Focus", true)
	var ready := bool(data.get("ready", false))
	var status := "Ready" if ready else str(data.get("reason", "Unavailable"))
	_set_status((_power_notice + "\n" if not _power_notice.is_empty() else "") + status, ready)
	_refresh_preparation()

func _on_cast_pressed() -> void:
	if cast_button.disabled or selected_spell_id < 0 or not _cast.is_valid(): return
	if loadout != null: loadout.remember_power(selected_spell_id, requested_power)
	_cast.call(selected_spell_id)
	if loadout != null: close()

func _refresh_preparation() -> void:
	if _assign_button == null: return
	_assign_button.disabled = selected_spell_id < 0 or loadout == null
	if AppState.authenticated and _last_quote.is_empty():
		_assign_button.disabled = true
		_assign_button.tooltip_text = "Checking the selected power with the server…"
	elif not _last_quote.is_empty() and int(_last_quote.get("limit", 0)) < 1:
		_assign_button.disabled = true
		_assign_button.tooltip_text = str(_last_quote.get("reason", "Requires more Magic or Magic Nexus."))
	else:
		_assign_button.tooltip_text = "Assign the displayed power to this slot." if selected_spell_id >= 0 else "Select a spell first."
	_prepare_controls.visible = loadout != null
	if selected_spell_id < 0 or catalog == null:
		_preparation_label.text = ""
		return
	_preparation_label.text = "Slot %d · %s · Power %d" % [slot_picker.selected + 1, catalog.spell(selected_spell_id).name, requested_power]
	if catalog.max_power(selected_spell_id) == 1:
		_preparation_label.text = "Slot %d · %s" % [slot_picker.selected + 1, catalog.spell(selected_spell_id).name]
	_preparation_label.tooltip_text = _preparation_label.text

func _make_effect_row(effect: String, heading := false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "TargetHeadings" if heading else effect.to_pascal_case() + "EffectRow"
	row.add_theme_constant_override("separation", 0)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := UI.label("Effect" if heading else str(EFFECT_LABELS.get(effect, effect.capitalize())), 13)
	title.name = "EffectLabel"
	title.custom_minimum_size.x = EFFECT_COLUMN_WIDTH
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.tooltip_text = title.text
	row.add_child(title)
	for target: String in TARGET_COLUMNS:
		var cell := VBoxContainer.new()
		cell.name = target.capitalize() + "Cell"
		cell.custom_minimum_size.x = TARGET_COLUMN_WIDTH
		cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(cell)
		var placeholder := UI.label(target.capitalize() if heading else "—", 12)
		placeholder.name = "Empty"
		placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if not heading: placeholder.modulate.a = BLOCKED_ALPHA
		cell.add_child(placeholder)
	return row

func _populate() -> void:
	UI.clear(_grid_groups)
	_groups.clear()
	_rows.clear()
	_buttons.clear()
	for group: String in GROUP_ORDER:
		var section := VBoxContainer.new()
		section.name = group + "Spells"
		section.add_theme_constant_override("separation", 2)
		var title := UI.label(group, 13)
		TextColors.bind(title, "book_heading")
		section.add_child(title)
		_grid_groups.add_child(section)
		_groups[group] = section
	if catalog == null: return
	for id: int in catalog.spell_ids():
		var definition := catalog.spell(id)
		var effect := catalog.effect_for(id)
		if effect.is_empty(): effect = str(definition.name)
		if not _rows.has(effect):
			var row := _make_effect_row(effect)
			(_groups[group_of(id)] as VBoxContainer).add_child(row)
			_rows[effect] = row
		var cell := (_rows[effect] as HBoxContainer).get_node(column_for(id).capitalize() + "Cell")
		var button := SpellButton.new()
		button.name = "SpellButton%d" % id
		button.spell_id = id
		button.toggle_mode = true
		button.icon = catalog.icon_for(id)
		UI.icon_button(button)
		button.power_provider = func() -> int: return requested_power if selected_spell_id == id else loadout.power_for(id) if loadout != null else 1
		button.single_level = catalog.max_power(id) == 1
		button.pressed.connect(_on_spell_pressed.bind(id))
		cell.add_child(button)
		_buttons[id] = button
	_filter_spells()

func _build() -> void:
	panel = PanelContainer.new()
	panel.name = "SpellsWindow"
	panel.position = Vector2(30, 30)
	panel.add_theme_stylebox_override("panel", UI.box(UI.SURFACE, Color("987542"), 10))
	panel.hide()
	add_child(panel)
	panel.visibility_changed.connect(_queue_sync)
	# Wrapped requirements can briefly raise the minimum during a tab switch;
	# refit after the containers have their final width, not just on resize.
	panel.minimum_size_changed.connect(func(): _fit_panel.call_deferred())
	panel.resized.connect(func(): _fit_panel.call_deferred())
	var column := VBoxContainer.new()
	column.name = "SpellsBody"
	column.add_theme_constant_override("separation", 7)
	panel.add_child(column)
	var header := HBoxContainer.new()
	header.name = "SpellsHeader"
	column.add_child(header)
	var title := UI.label("Spells & Techniques", 18)
	title.name = "SpellsTitle"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := UI.button("×")
	close_button.name = "SpellsClose"
	close_button.pressed.connect(close)
	header.add_child(close_button)
	_dragger = WindowDrag.attach(panel, header)
	var tabs := HBoxContainer.new()
	_tabs = tabs
	column.add_child(tabs)
	for key: String in ["magic", "techniques", "tactics"]:
		var button := UI.button(key.capitalize())
		button.name = key.capitalize() + "Tab"
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(set_tab.bind(key))
		tabs.add_child(button)
		_tab_buttons[key] = button
	_magic_page = VBoxContainer.new()
	_magic_page.name = "MagicPage"
	_magic_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_magic_page)
	var toolbar := HBoxContainer.new()
	_magic_page.add_child(toolbar)
	search = LineEdit.new()
	search.name = "SpellSearch"
	search.placeholder_text = "Search spells, effects or damage types…"
	search.add_theme_font_size_override("font_size", 13)
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_text: String): _filter_spells())
	toolbar.add_child(search)
	var filters := HBoxContainer.new()
	toolbar.add_child(filters)
	_filter_buttons = UI.filters(filters, set_filter)
	set_filter(_filter, false)
	# Kept as a programmatic scope filter for the practice tools; the grid
	# itself chooses variants directly and needs no extra target dropdown.
	scope_filter = OptionButton.new()
	for text: String in ["All targets", "Self", "Target", "Allies", "Burst", "Utility"]: scope_filter.add_item(text)
	scope_filter.hide()
	scope_filter.item_selected.connect(func(_index: int): _filter_spells())
	_magic_page.add_child(scope_filter)
	browser_picker = OptionButton.new()
	browser_picker.add_item("Compare grid")
	browser_picker.hide()
	_magic_page.add_child(browser_picker)
	_body = HBoxContainer.new()
	_body.name = "MagicPanes"
	_body.add_theme_constant_override("separation", 10)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_magic_page.add_child(_body)
	_browser = VBoxContainer.new()
	_browser.name = "SpellBrowser"
	_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(_browser)
	_grid_headings = MarginContainer.new()
	_grid_headings.name = "SpellTargetHeadings"
	_grid_headings.add_child(_make_effect_row("", true))
	_browser.add_child(_grid_headings)
	_content_scroll = UI.scroll("SpellContentScroll")
	_content_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_browser.add_child(_content_scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_scroll.add_child(rows)
	_grid_groups = VBoxContainer.new()
	_grid_groups.name = "SpellGroups"
	_grid_groups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_child(_grid_groups)
	_empty_label = UI.label("No spells match. Clear search or choose All.", 13, true)
	_empty_label.name = "NoMatchingSpells"
	rows.add_child(_empty_label)
	_grid_headings.add_theme_constant_override("margin_right", int(_content_scroll.get_v_scroll_bar().get_combined_minimum_size().x))
	_build_details()
	var hint := UI.label("Select to inspect · Drag to a quick slot", 12, true)
	TextColors.bind(hint, "book_muted")
	_hint = hint
	_magic_page.add_child(hint)
	techniques_panel = TechniquesPanel.new()
	techniques_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(techniques_panel)
	effect_preview.rigs = techniques_panel.preview.rigs
	techniques_panel.close_requested.connect(close)
	tactics_panel = TacticsPanel.new()
	column.add_child(tactics_panel)
	set_tab("magic")
	_fit_panel()

func _build_details() -> void:
	_inspector = PanelContainer.new()
	_inspector.name = "SpellDetails"
	_inspector.add_theme_stylebox_override("panel", UI.box(Color("130f0a"), Color("80623b"), 8))
	_body.add_child(_inspector)
	var column := VBoxContainer.new()
	_details_column = column
	column.add_theme_constant_override("separation", 6)
	_inspector.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	name_label = UI.label("Select a spell", 18, true)
	name_label.name = "SpellName"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_label)
	favorite_button = UI.button("☆")
	favorite_button.toggle_mode = true
	favorite_button.pressed.connect(_toggle_favorite)
	header.add_child(favorite_button)
	_info_scroll = UI.scroll("SpellInfoScroll")
	column.add_child(_info_scroll)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	_info_scroll.add_child(info)
	_hero = HBoxContainer.new()
	info.add_child(_hero)
	selected_icon = TextureRect.new()
	selected_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	selected_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	selected_icon.custom_minimum_size = Vector2(56, 56)
	_hero.add_child(selected_icon)
	effect_preview = EffectPreview.new()
	effect_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero.add_child(effect_preview)
	effect_preview.custom_minimum_size = Vector2(120, 72)
	effect_preview.get("_caption").hide()
	preview_pane = PreviewPane.new()
	preview_pane.setup(_browser, effect_preview, header, search)
	effect_preview.selection_changed.connect(preview_pane.resume)
	description_label = UI.label("", 13, true)
	description_label.max_lines_visible = 3
	description_label.name = "SpellDescription"
	TextColors.bind(description_label, "spell_text")
	info.add_child(description_label)
	numbers_label = UI.label("", 13, true)
	numbers_label.name = "SpellNumbers"
	TextColors.bind(numbers_label, "spell_cost")
	info.add_child(numbers_label)
	potency_label = UI.label("", 13, true)
	potency_label.name = "SpellPotency"
	potency_label.mouse_filter = Control.MOUSE_FILTER_PASS
	TextColors.bind(potency_label, "spell_text")
	info.add_child(potency_label)
	casts_label = UI.label("", 13, true)
	casts_label.name = "SpellRemainingCasts"
	casts_label.hide()
	TextColors.bind(casts_label, "spell_cost")
	info.add_child(casts_label)
	requirements_rows = VBoxContainer.new()
	info.add_child(requirements_rows)
	knowledge_label = UI.label("", 12, true)
	knowledge_label.name = "SpellKnowledge"
	info.add_child(knowledge_label)
	reagents_label = UI.label("Reagents required", 13)
	reagents_label.name = "SpellReagents"
	# Costs stay next to the power selector. Long descriptions and
	# multi-line failure messages should never hide the last ingredient.
	column.add_child(reagents_label)
	_reagent_scroll = UI.scroll("ReagentScroll")
	_reagent_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	column.add_child(_reagent_scroll)
	reagents_rows = VBoxContainer.new()
	reagents_rows.name = "ReagentRows"
	reagents_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reagent_scroll.add_child(reagents_rows)
	reagents_rows.minimum_size_changed.connect(_fit_reagents)
	status_label = UI.label("", 13, true)
	status_label.name = "SpellStatus"
	column.add_child(status_label)
	var power_row := HBoxContainer.new()
	_power_row = power_row
	column.add_child(power_row)
	power_row.add_child(UI.label("Power", 13))
	power_picker = SpinBox.new()
	power_picker.min_value = 1
	power_picker.max_value = 10
	power_picker.custom_minimum_size.x = 100
	power_picker.add_theme_font_size_override("font_size", 13)
	power_picker.value_changed.connect(func(value: float):
		requested_power = int(value)
		if loadout != null and selected_spell_id >= 0: loadout.remember_power(selected_spell_id, requested_power)
		_quote_request = ""
		_last_quote.clear()
		_power_notice = ""
		_refresh_details()
		_refresh_preparation())
	power_row.add_child(power_picker)
	cast_button = UI.button("Cast")
	cast_button.name = "CastButton"
	cast_button.clip_text = true
	cast_button.pressed.connect(_on_cast_pressed)
	column.add_child(cast_button)
	_prepare_controls = HBoxContainer.new()
	_prepare_controls.name = "PrepareSpell"
	column.add_child(_prepare_controls)
	slot_picker = UI.slot_picker()
	slot_picker.item_selected.connect(func(_index: int): _refresh_preparation())
	_prepare_controls.add_child(slot_picker)
	_assign_button = UI.button("Assign")
	_assign_button.name = "AssignSpell"
	_assign_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_assign_button.pressed.connect(func():
		if not _assign_button.disabled and selected_spell_id >= 0 and loadout != null:
			loadout.assign_slot(slot_picker.selected, selected_spell_id, requested_power)
			_preparation_label.text = "Assigned to slot %d" % (slot_picker.selected + 1))
	_prepare_controls.add_child(_assign_button)
	_preparation_label = UI.label("", 11)
	_preparation_label.name = "PreparationSummary"
	_preparation_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(_preparation_label)

func _fit_reagents() -> void:
	# Let unusually long lists scroll without displacing Cast and Assign.
	_reagent_scroll.custom_minimum_size.y = minf(reagents_rows.get_combined_minimum_size().y,
		76.0 if _short else 112.0)

func _fit_panel() -> void:
	if panel == null or _dragger == null: return
	var bounds := get_viewport_rect().size
	var bottom := bounds.y - WindowDrag.RESERVED_BOTTOM_BAR
	if is_instance_valid(_dragger.bottom_hud): bottom = minf(bottom, _dragger.bottom_hud.global_position.y)
	var available := Vector2(bounds.x - RESERVED_RIGHT_RAIL - 12, bottom - 12).max(Vector2.ONE)
	_compact = available.x < 700
	var short := available.y < 500
	if short != _short:
		_short = short
		_style_tactics_chrome(current_tab == "tactics")
		cast_button.reparent(_power_row if short else _details_column)
		if not short:
			_details_column.move_child(cast_button, _power_row.get_index() + 1)
			# Restore any skill or knowledge rows hidden by the short layout.
			if panel.visible and current_tab == "magic" and selected_spell_id >= 0:
				_refresh_details()
		cast_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.visible = not short
	reagents_label.visible = not short
	_fit_reagents()
	_hero.visible = not short
	description_label.visible = not short
	_preparation_label.visible = not short
	if short:
		requirements_rows.hide()
		knowledge_label.hide()
		cast_button.text = "Cast"
	_inspector.custom_minimum_size.x = 244 if _compact else 288
	for row: HBoxContainer in _rows.values():
		(row.get_node("EffectLabel") as Label).custom_minimum_size.x = 110 if _compact else EFFECT_COLUMN_WIDTH
	var headings := _grid_headings.get_child(0) as HBoxContainer
	(headings.get_node("EffectLabel") as Label).custom_minimum_size.x = 110 if _compact else EFFECT_COLUMN_WIDTH
	techniques_panel.set_compact(_compact)
	techniques_panel.set_short(short)
	tactics_panel.set_short(short)
	panel.custom_minimum_size = (TACTICS_SIZE if current_tab == "tactics" else PANEL_SIZE).min(available)
	panel.size = panel.custom_minimum_size
	_dragger.clamp_into_view()
