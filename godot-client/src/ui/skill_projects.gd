extends HBoxContainer
## Familiar items from the first jobs, and one or two ways to put them to
## use. Only the catalogue chooses the recipe, its ingredients and its XP.
## A player's choice stays put when a mix changes what's in the pack.

signal selected

# Recipe output, short button label, what you can do with it.
const TRADES := {
	"manufacturing": [
		["Wood Plank", "Plank", "Save three planks for a shield, or wrap one in cloth for a torch."],
		["Torch", "Torch", "A Cloth Roll and a plank make the same light the night watch carries."],
		["Wooden Round Shield", "Shield", "Take a shield into close combat with a one-handed weapon."],
		["Fighting Quarterstaff", "Staff", "Turn a spare lens into a weapon with three planks, Quartz and Crystal."],
	],
	"tailoring": [
		["Thread", "Thread", "Spin Cotton into Thread. Leave some Cotton for weaving."],
		["Cloth Roll", "Cloth", "Weave cloth for clothes, or keep a roll to bind a wound with Sage."],
		["Wool Cap", "Cap", "Try the cap on and use the eye in Inventory to see its protection."],
		["Patched Trousers", "Trousers", "Three rolls and a thread are enough for your own pair of trousers. Inspect them before you change."],
	],
	"engineering": [
		["Mortar and Pestle", "Mortar", "Make your own tool for Alchemy, Crafting and Potion."],
		["Basic Quiver", "Quiver", "Pair a quiver with a bow. Ordinary arrows never run out."],
		["Empty Vial", "Vial", "Keep your vials for healing potions. Drink one when hurt and you get the vial back."],
		["Pickaxe", "Pickaxe", "Equip your pickaxe before mining."],
	],
	"crafting": [
		["Quartz Lens", "Lens", "Save a lens for a Fighting Quarterstaff in Manufacturing. Use the easier method with Quartz and Clay."],
		["Iron Rune", "Rune", "Grind Bog Iron with Clay for a fitting like the one on the signal lamp."],
		["Filigree Wire", "Wire", "Mix a Copper Bar with Verdigris. Keep the wire for ring and medallion blanks."],
	],
	"alchemy": [
		["Life Essence", "Life", "Use Life Essence to cast Heal or to mix a healing potion."],
		["Fire Essence", "Fire", "Keep a few for Fire Bolt or use two with a Bar Mold to smelt an Iron Bar."],
		["Water Essence", "Water", "Recover ether with Restore Ether or save this essence for a potion."],
		["Iron Bar", "Iron", "Use your bars in Engineering to make a Needle, Hatchet or Pickaxe."],
	],
	"potion": [
		["Bandage", "Bandage", "Carry a dressing like the one you made for Ilyon. The Sage method trains Potion."],
		["Potion of Minor Healing", "Healing", "A bottle restores 10 health and leaves an Empty Vial to use again."],
		["Potion of Mana", "Mana", "Refill your ether between spells. You can make the Water Essence yourself in Alchemy."],
		["Poison Antidote", "Antidote", "An antidote stops the poison. You can then tend to the damage with a healing potion."],
	],
}

var _buttons: Array[Button] = []
var _recipes: Array[int] = []
var _key := ""
var _choice := -1


func _init() -> void:
	name = "Projects"
	var group := ButtonGroup.new()
	for i in 4:
		var button := Button.new()
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 36)
		button.toggle_mode = true
		button.button_group = group
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 24)
		button.add_theme_font_size_override("font_size", 14)
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.pressed.connect(_select.bind(i))
		_buttons.append(button)
		add_child(button)


func _select(i: int) -> void:
	if _recipes[i] >= 0:
		_choice = i
		selected.emit()


func _first_ready(book: ManufacturingCatalog, level: int, ready: Callable) -> int:
	# Prefer a project within reach that uses the materials actually on
	# hand. The recommended level is a guide to the odds, never a lock.
	var best := -1
	var best_score := -1000
	for i in _recipes.size():
		var recipe := _recipes[i]
		if recipe < 0 or not ready.call(recipe):
			continue
		var target := int(book.recipe(recipe).level)
		var score := target if target <= level else -target
		if score > best_score:
			best = i
			best_score = score
	return best


func refresh(skill: String, book: ManufacturingCatalog, level: int, preferred: String, finished: bool,
		find: Callable, ready: Callable, icon: Callable) -> int:
	var entries: Array = TRADES.get(skill, [])
	var key := skill + ("/paid" if finished else "/new")
	if key != _key:
		_key = key
		_recipes.clear()
		_choice = -1
		for item: Array in entries:
			_recipes.append(find.call(book, skill, item[0]))
	visible = _recipes.size() - _recipes.count(-1) > 1
	if not visible:
		return -1
	var pick := _choice
	if pick < 0 and finished and ready.is_valid():
		pick = _first_ready(book, level, ready)
	if pick < 0:
		pick = entries.find_custom(func(item: Array) -> bool: return item[0] == preferred)
	if pick < 0 or _recipes[pick] < 0:
		pick = _recipes.find_custom(func(index: int) -> bool: return index >= 0)
	for i in _buttons.size():
		var button := _buttons[i]
		button.visible = i < _recipes.size() and _recipes[i] >= 0
		if not button.visible:
			continue
		var recipe := book.recipe(_recipes[i])
		button.text = entries[i][1]
		button.set_pressed_no_signal(pick == i)
		button.tooltip_text = "%s  ·  %s\n%s" % [recipe.output,
			load("res://src/ui/companion_book.gd").chances(recipe, level), entries[i][2]]
		if icon.is_valid():
			button.icon = icon.call(int(recipe.get("outputImageId", -1)), str(recipe.output))
	return _recipes[pick]


func purpose(skill: String, recipe: int) -> String:
	return TRADES[skill][_recipes.find(recipe)][2]
