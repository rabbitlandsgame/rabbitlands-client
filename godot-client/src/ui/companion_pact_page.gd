extends RefCounted
## The book presents choices and sends a turn number. The server owns clues,
## encounter progress, inventory spending and permanent rewards.
const Parts := preload("res://src/ui/crafting_window_parts.gd")
const Book := preload("res://src/ui/companion_book.gd")
const Scene := preload("res://src/ui/companion_trial_scene.gd")
const TEAL := Color("8bdac7")
const PEACH := Color("ffc096")
const LOCKED := {
	"hunt": "Help defeat a wild %s.",
	"partner": "Defeat a wild %s with help from your own companion.",
	"spores": "Survive a fight and help defeat a wild %s.",
	"bind": "Help defeat a wild %s to recover its remains.",
	"restore": "Help defeat a wild %s to recover its pattern.",
	"offer": "Approach a wild %s within six tiles. Leave it alive."
}

static func line(parent: Node, text: String, color := Parts.IVORY, size := 13) -> Label:
	var label := Parts.label(parent, text, size)
	label.modulate = color
	if size > 13: label.add_theme_font_size_override("font_size", size)
	return label

static func _busy() -> bool:
	return bool(AppState.combat_state.get("active", false)) or bool(AppState.mix_state.get("running", false))

static func discovery(parent: Node, row: Dictionary, recipe: Dictionary, send: Callable) -> void:
	var pact: Dictionary = row.pact
	var card := Parts.card(parent)
	var header := HBoxContainer.new()
	card.add_child(header)
	line(header, pact.rite, Parts.AMBER, 16)
	var tracking: bool = row.species == AppState.tracked_pact
	var follow := Parts.button(header, "Stop tracking" if tracking else "Track pact",
		AppState.track_pact.bind("" if tracking else str(row.species)))
	follow.name = "TrackPact"
	follow.tooltip_text = "Show this goal beside companion orders and defer automatic story scenes while tracking."
	var step := str(LOCKED.get(pact.method, "Find a wild %s.")) % pact.get("target", recipe.output)
	if pact.seen:
		line(card, "Discovery complete", TEAL)
	else:
		line(card, step)
		var hint := "Look in %s." % pact.habitat
		if pact.get("sole", false):
			hint = "Look for %s in %s." % [pact.resident, pact.habitat]
		elif pact.has("resident"):
			hint += " %s counts too." % pact.resident
		line(card, hint, TEAL)
		if pact.has("target"):
			line(card, "A wild %s also counts." % recipe.output, Parts.MUTED, 12)
	var offering := str(pact.offering)
	var carried := 0
	for slot: Variant in AppState.inventory_names:
		if AppState.inventory_names[slot] == offering:
			carried += int(AppState.inventory.get(slot, {}).get("quantity", 0))
	var approaching: bool = pact.method == "offer"
	var steps: Array = pact.get("steps", [offering])
	var stage := int(pact.get("step", 0))
	var command := "pact " + str(row.species)
	if steps.size() > 1:
		command += " %d" % stage
		line(card, "Offering %d of %d    ·    %s" % [stage + 1, steps.size(), "  →  ".join(steps)], Parts.AMBER)
		line(card, "Each offering is saved. You carry %d× %s." % [carried, offering], Parts.IVORY, 12)
	else:
		line(card, "Seal this pact once with 1× %s from your pack. You have %d." % [offering, carried], Parts.IVORY, 12)
	var ready: bool = (approaching or pact.seen) and carried > 0
	var caption := "Offer 1× %s" % offering
	if stage + 1 == steps.size(): caption += " and learn"
	var button := Parts.button(card, caption, send.bind(command), true)
	button.name = "SealPact"
	button.disabled = not ready or _busy()
	button.tooltip_text = "Use one " + offering + " from your pack." if ready else step + " Bring one " + offering + "."
	if _busy(): line(card, "Finish combat or mixing first.", PEACH, 12)

static func trial(parent: Node, row: Dictionary, recipe: Dictionary, send: Callable, spells: SpellCatalog) -> void:
	var t: Dictionary = row.trial
	var card := Parts.card(parent)
	var prefix := "trial %s %d " % [row.species, int(t.turn)]
	var available := int(AppState.stats.get("summoning", 0)) >= int(recipe.level) and int(AppState.stats.get("animal_nexus", 0)) >= int(recipe.animalNexus)
	var header := HBoxContainer.new()
	card.add_child(header)
	line(header, row.pact.rite, Parts.AMBER, 15)
	if t.has("choices"):
		var task: String = {"manticore":"hits", "cerberus":"collars", "vampire":"steps"}.get(row.species, "pages")
		var progress := line(header, "%d / %d %s    ·    %d %s" % [
			t.done, t.goal, task, t.hearts, "heart" if t.hearts == 1 else "hearts"], TEAL, 13)
		progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if t.feedback: line(card, t.feedback, Parts.MUTED, 12)
		line(card, t.clue, Parts.IVORY, 14)
		var lanes := HBoxContainer.new()
		card.add_child(lanes)
		for i in 3:
			var tile := Parts.card(lanes)
			var art := Scene.new()
			art.setup(row.species, t, i, spells)
			tile.add_child(art)
			var text: String = t.tiles[i]
			var label := line(tile, text, PEACH if text in ["Quills", "Fangs", "Torn", "1 / 2"] else TEAL)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.visible = row.species != "living_spellbook"
			var move := Parts.button(tile, t.choices[i], send.bind(prefix + str(i)), true)
			move.name = "TrialMove%d" % i
			move.disabled = not available or _busy()
			move.tooltip_text = str(t.choices[i])
			move.clip_text = true
	else:
		line(card, t.intro)
		line(card, "Three hearts. Progress saves after every turn. Retries cost nothing.", Parts.MUTED, 12)
		var start := Parts.button(card, "Begin trial", send.bind(prefix + "start"), true)
		start.name = "StartTrial"
		start.disabled = not available or _busy()
	if not available:
		line(card, "Requires Summoning %d and Animal Nexus %d." % [recipe.level, recipe.animalNexus], PEACH, 12)
	elif _busy():
		line(card, "Finish combat or mixing first.", PEACH, 12)
	else:
		line(card, "Victory unlocks the pact. You can close the book and resume at any time.", TEAL, 12)

static func crest(parent: Node, row: Dictionary, send: Callable) -> void:
	if not row.has("crest"): return
	var skin: Dictionary = row.crest
	var card := Parts.card(parent)
	line(card, str(skin.name), Parts.AMBER, 14)
	if skin.earned:
		line(card, "Crest earned. Changes appearance only.", TEAL, 12)
		var toggle := Parts.button(card, "Wear original colors" if skin.worn else "Wear boss crest",
			send.bind("crest " + str(row.species)))
		toggle.name = "ToggleCrest"
		toggle.disabled = _busy()
	else:
		if skin.has("guardian"):
			var guardian := str(skin.guardian)
			if skin.get("sole", false):
				guardian = "%s (%s)" % [skin.resident, guardian]
			elif skin.has("resident"):
				guardian += " (including %s)" % skin.resident
			line(card, "Defeat %s in %s with help from your %s." % [
				guardian, skin.habitat, row.name], TEAL, 12)
			line(card, "Or help defeat %s to earn this appearance." % skin.boss, Parts.MUTED, 12)
		else:
			line(card, "Help defeat %s to earn this appearance." % skin.boss, Parts.MUTED, 12)

static func compare(parent: Node, catalog: ManufacturingCatalog, chosen: int, reference: int, pin: Callable) -> void:
	var header := HBoxContainer.new()
	parent.add_child(header)
	line(header, "Choose another companion to compare with %s." % catalog.recipe(reference).output, Parts.MUTED, 12)
	if reference != chosen:
		var keep := Parts.button(header, "Pin %s" % catalog.recipe(chosen).output, pin, true)
		keep.name = "PinCompanion"
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 6)
	parent.add_child(pair)
	for side: int in 2:
		var index := reference if side == 0 else chosen
		if side == 1 and chosen == reference:
			var empty := Parts.card(pair)
			empty.alignment = BoxContainer.ALIGNMENT_CENTER
			var hint := line(empty, "Choose a second companion", Parts.AMBER, 16)
			hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			line(empty, "The pinned companion stays here while you search the list and change filters.", Parts.MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			continue
		var recipe := catalog.recipe(index)
		var row := Book.details(recipe)
		var card := Parts.card(pair)
		card.add_theme_constant_override("separation", 2)
		var identity := HBoxContainer.new()
		card.add_child(identity)
		Parts.icon(identity, Book.portrait(catalog, recipe.output), 48)
		var title := VBoxContainer.new()
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.alignment = BoxContainer.ALIGNMENT_CENTER
		title.add_theme_constant_override("separation", 1)
		identity.add_child(title)
		line(title, "PINNED" if side == 0 else "SELECTED", TEAL, 11)
		line(title, recipe.output, Parts.AMBER, 15)
		line(card, "Summoning %d   ·   Nexus %d" % [recipe.level, recipe.animalNexus])
		if row.is_empty():
			line(card, "Awaiting server details", Parts.MUTED)
			continue
		var dmg: Array = row.get("damage", [])
		var damage := "%d–%d" % dmg if dmg.size() == 2 else "—"
		line(card, "%s   ·   %s" % [row.role, "Learned" if row.get("pact", {}).get("learned", true) else "Locked"], TEAL)
		var levels := [row.hp, row.attack, row.defense]
		if row.has("native"):
			line(card, "Wild   →   Next call", Parts.MUTED, 11).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			for i in levels.size():
				levels[i] = "%d   →   %d" % [row.native[i], levels[i]]
		for stat: Array in [["Health", levels[0]], ["Attack", levels[1]], ["Defense", levels[2]],
			["Damage", damage], ["Reach", row.get("reach", 1)], ["Ether", row.mana],
			["Capacity", "Full pack" if row.get("solo", false) else row.cost]]:
			var metric := HBoxContainer.new()
			card.add_child(metric)
			line(metric, str(stat[0]), Parts.MUTED, 12)
			var value := line(metric, str(int(stat[1])) if stat[1] is float else str(stat[1]), Parts.IVORY)
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line(card, "%s   ·   %ds" % [row.ability, row.seconds], Parts.AMBER, 13)
		line(card, row.description, Parts.IVORY, 12)
