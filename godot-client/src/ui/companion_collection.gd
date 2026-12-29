extends VBoxContainer
## Retain the search controls while live inventory and party updates replace
## the details pane. The book still uses its original stable recipe indices.
const Parts := preload("res://src/ui/crafting_window_parts.gd")
const Book := preload("res://src/ui/companion_book.gd")
const ROLES := {
	"Skirmisher":"Assault", "Hunter":"Assault", "Vanguard":"Assault", "Armor breaker":"Assault",
	"Pursuit":"Control", "Trapper":"Control", "Defender":"Guard", "Trickster":"Trickery",
	"Healer":"Support", "Party support":"Support", "Pack leader":"Support"
}

signal changed
var search := LineEdit.new()
var family: OptionButton
var role: OptionButton
var level: OptionButton
var supply: OptionButton
var counter: Label
var _catalog_key := ""

func setup() -> void:
	name = "Collection"
	custom_minimum_size.x = 279
	add_theme_constant_override("separation", 5)
	var top := HBoxContainer.new()
	add_child(top)
	search.name = "FindCompanion"
	search.placeholder_text = "Find a companion or ability"
	search.clear_button_enabled = true
	search.max_length = 64
	search.add_theme_font_size_override("font_size", 13)
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(search)
	search.text_changed.connect(func(_value: String) -> void: changed.emit())
	search.text_submitted.connect(func(_value: String) -> void: search.release_focus())
	Parts.button(top, "Reset", reset).tooltip_text = "Clear search and all filters"
	var group := HBoxContainer.new()
	add_child(group)
	family = _option(group, "Families", ["All families"])
	role = _option(group, "Roles", ["All roles", "Assault", "Control", "Guard", "Ranged", "Support", "Trickery"])
	var limits := HBoxContainer.new()
	add_child(limits)
	level = _option(limits, "Levels", ["All levels", "At my level", "Lv 0–25", "Lv 26–50", "Lv 51–100", "Lv 101–150", "Lv 151–200"])
	supply = _option(limits, "Availability", ["All summons", "Have materials", "Ready to call", "Have a stone", "Learned", "Locked", "Trials", "Boss crests"])
	counter = Parts.label(self, "", 12)
	counter.modulate = Parts.MUTED

func _option(parent: Node, title: String, values: Array) -> OptionButton:
	var menu := OptionButton.new()
	menu.name = title
	menu.tooltip_text = title
	menu.fit_to_longest_item = false
	menu.clip_text = true
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.custom_minimum_size.y = 27
	menu.add_theme_font_size_override("font_size", 12)
	menu.get_popup().add_theme_font_size_override("font_size", 14)
	for value: String in values: menu.add_item(value)
	menu.item_selected.connect(func(_i: int) -> void: changed.emit())
	parent.add_child(menu)
	return menu

func reset(emit := true) -> void:
	search.clear()
	for option: OptionButton in [family, role, level, supply]:
		option.select(0)
	if emit: changed.emit()

func refresh_families() -> void:
	var choices := PackedStringArray()
	for row: Dictionary in AppState.companion_book.get("rows", []):
		var group := str(row.get("family", ""))
		if group and not choices.has(group): choices.append(group)
	choices.sort()
	var key := "|".join(choices)
	if key == _catalog_key: return
	var was := family.text
	_catalog_key = key
	family.clear()
	family.add_item("All families")
	for group: String in choices: family.add_item(group)
	family.select(choices.find(was) + 1)

func matches(catalog: ManufacturingCatalog, index: int, row: Dictionary, storage: bool) -> bool:
	var recipe := catalog.recipe(index)
	var pact: Dictionary = row.get("pact", {})
	var group: String = row.get("family", "")
	var job: String = row.get("role", "")
	if family.selected > 0 and group != family.text: return false
	if role.selected > 0 and ROLES.get(job, job) != role.text: return false
	var lv := int(recipe.level)
	match level.selected:
		1:
			if lv > int(AppState.stats.get("summoning", 0)): return false
		2:
			if lv > 25: return false
		3, 4, 5, 6:
			var low: int = [26, 51, 101, 151][level.selected-3]
			var high: int = [50, 100, 150, 200][level.selected-3]
			if lv < low or lv > high: return false
	if not search.text.strip_edges().is_empty():
		var crest: Dictionary = row.get("crest", {})
		var haystack := " ".join([recipe.output, group, job, row.get("ability", ""),
			row.get("description", ""), pact.get("habitat", ""), row.get("nickname", ""),
			pact.get("rite", ""), pact.get("target", ""), pact.get("offering", ""),
			pact.get("resident", ""), crest.get("resident", ""),
			crest.get("name", ""), crest.get("boss", ""), crest.get("guardian", ""),
			crest.get("habitat", "")]).to_lower()
		for word in search.text.to_lower().split(" ", false):
			if not haystack.contains(word): return false
	match supply.selected:
		1: return Book.availability(catalog, index, storage).ingredients_available
		2: return Book.availability(catalog, index, storage).reasons.is_empty() or Book.eligibility(recipe, true).is_empty()
		3: return Book.carried(recipe) > 0
		4: return not row.is_empty() and pact.get("learned", true)
		5: return not pact.get("learned", true)
		6: return pact.get("method") == "trial"
		7: return row.has("crest")
	return true
