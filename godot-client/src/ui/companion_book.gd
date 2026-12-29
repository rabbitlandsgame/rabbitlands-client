extends RefCounted
## Look up a negotiated recipe by its published ID, never its position in this
## client's packed array. A private practice world can hide part of the book.
const SHEET := "res://assets/ui/companion_portraits.png"
const LEGACY := ["Otter", "Crystalback Tortoise", "Crown Stag"]
static var _portraits: Dictionary = {}

static func portrait(catalog: ManufacturingCatalog, companion: String) -> Texture2D:
	if _portraits.is_empty() and ResourceLoader.exists(SHEET):
		var names := PackedStringArray()
		for i in catalog.count():
			if is_call(catalog.recipe(i)): names.append(catalog.recipe(i).output)
		names.sort()
		var sheet: Texture2D = load(SHEET)
		var side := floori(sheet.get_width() / 5.0)
		for i in names.size():
			var tex := AtlasTexture.new()
			tex.atlas = sheet
			tex.region = Rect2((i % 5) * side, floori(i / 5.0) * side, side, side)
			tex.filter_clip = true
			_portraits[names[i]] = tex
	return _portraits.get(companion, SubjectIcons.icon_for("summoning"))

static func is_call(recipe: Dictionary) -> bool:
	return recipe.get("skill") == "summoning" and int(recipe.get("outputImageId", -1)) < 0

static func details(recipe: Dictionary) -> Dictionary:
	if recipe.get("skill") != "summoning" or not recipe.has("id"): return {}
	for entry: Dictionary in AppState.companion_book.get("rows", []):
		if int(recipe.id) in [int(entry.recipe), int(entry.stone)]:
			return entry
	return {}

static func resolve(catalog: ManufacturingCatalog, wire_id: int) -> int:
	for index in catalog.count():
		if catalog.wire_id(index) == wire_id: return index
	return -1

static func odds(recipe: Dictionary) -> int:
	var entry := details(recipe)
	if not entry.is_empty():
		return int(entry.chance if is_call(recipe) else entry.bind_chance)
	return ManufacturingCatalog.success_percent(recipe, AppState.stats.get("summoning", 0))

static func ether(recipe: Dictionary) -> int:
	return int(details(recipe).get("mana", recipe.get("mana", 0)))

static func chances(recipe: Dictionary, level: int, compact := false) -> String:
	if not details(recipe).get("pact", {}).get("learned", true):
		return "Pact required"
	if details(recipe).get("pact", {}).get("strict", false) and level < int(recipe.level):
		return "Requires Summoning %d" % int(recipe.level)
	if recipe.get("skill") == "summoning" and odds(recipe) == 100:
		return "First call guaranteed"
	return ManufacturingCatalog.chances(recipe, level, compact)

static func eligibility(recipe: Dictionary, use_stone := false) -> Array[String]:
	var result: Array[String] = []
	var entry := details(recipe)
	if AppState.stats.is_empty():
		result.append("Waiting for server statistics")
		return result
	if bool(AppState.combat_state.get("active", false)):
		result.append("Leave combat before summoning")
	if entry.is_empty() and recipe.output not in LEGACY:
		result.append("This recipe is unavailable on this server")
	var pact: Dictionary = entry.get("pact", {})
	if not pact.get("learned", true):
		result.append("Complete the trial in Summoning" if pact.get("method") == "trial" else "Earn the pact in Summoning")
	if is_call(recipe) and not entry.is_empty():
		var field: Dictionary = AppState.companions
		if field.get("path") == "beastmaster" and int(field.used) > 0:
			result.append("Dismiss your current companion first")
		elif int(field.used) + int(entry.cost) > int(field.capacity):
			result.append("Need %d free capacity" % int(entry.cost))
	var nx := int(recipe.get("animalNexus", 0))
	if int(AppState.stats.get("animal_nexus", 0)) < nx:
		result.append("Needs Animal Nexus %d" % nx)
	if use_stone and int(AppState.stats.get("summoning", 0)) < int(recipe.level):
		result.append("Reach Summoning %d to use this stone" % int(recipe.level))
	elif pact.get("strict", false) and int(AppState.stats.get("summoning", 0)) < int(recipe.level):
		result.append("Requires Summoning %d" % int(recipe.level))
	elif odds(recipe) == 0 and pact.get("learned", true):
		result.append("Needs Summoning %d to attempt" % (int(recipe.level) - 16))
	if use_stone and carried(recipe) < 1:
		result.append("Carry a bound stone first")
	return result

static func carried(recipe: Dictionary) -> int:
	var entry := details(recipe)
	if entry.is_empty(): return 0
	# Inventory updates may precede the next snapshot of the book.
	if AppState.inventory_names.is_empty(): return int(entry.stones)
	for slot: Variant in AppState.inventory_names:
		if AppState.inventory_names[slot] == entry.get("stone_name", ""):
			return int(AppState.inventory.get(slot, {}).get("quantity", 0))
	return 0

static func availability(catalog: ManufacturingCatalog, index: int, storage: bool) -> Dictionary:
	var recipe := catalog.recipe(index)
	var entry := details(recipe)
	var stats: Dictionary = AppState.stats.duplicate()
	if not stats.is_empty() and not entry.is_empty():
		# The server already applied Conjurer and Bonded to the ether price.
		stats.ether = int(stats.get("ether", 0)) + int(recipe.mana) - int(entry.mana)
	var state := catalog.availability(index, AppState.inventory, AppState.known_knowledge, stats, AppState.inventory_names)
	var reasons := eligibility(recipe)
	if storage:
		var stocked: bool = (AppState.mix_state.get("storage_recipes", []) as Array).has(catalog.wire_id(index))
		state.ingredients_available = stocked
		if not AppState.mix_state.get("near_storage", false): reasons.append("Move closer to storage")
		elif not AppState.mix_state.get("storage_known", false): reasons.append("Checking stored materials")
		elif not stocked: reasons.append("Missing ingredients in storage")
	for reason: String in state.reasons:
		if storage and (reason.begins_with("Missing ") or reason.contains("automatic selection")): continue
		if reason.begins_with("Need ") and reason.ends_with("ethereal points") and not entry.is_empty():
			reason = "Need %d ether" % int(entry.mana)
		if not reasons.has(reason): reasons.append(reason)
	state.reasons = reasons
	return state
