extends SceneTree
## One test root per process. These checks never access a player's slots.
const BOOK := preload("res://src/ui/appearance_history.gd")
const DESIGNS := preload("res://src/ui/appearance_designs.gd")
const HAIR := preload("res://src/ui/appearance_hairstyles.gd")
const PC := preload("res://src/actors/portrait_customization.gd")
const COLOURS := preload("res://src/actors/appearance_colours.gd")
var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	var seed_look := {"hair": 105, "eyes": 2, "skin": 2, "shirt": 0, "pants": 11, "boots": 1}
	var fields := {}
	for section: Array in DESIGNS.SECTIONS.values():
		for field: String in section:
			check(not fields.has(field), field + " has a single owning section")
			fields[field] = true
	for field: String in PC.FIELDS + BOOK.PALETTE.keys():
		check(fields.has(field), field + " belongs to an editable section")
	var rng := RandomNumberGenerator.new()
	rng.seed = 17746
	var image := (load(HAIR.ATLAS) as Texture2D).get_image()
	for actor_type: int in [0, 1]:
		var sex := "female" if actor_type == 0 else "male"
		for version: int in range(PC.LATEST + 1):
			var seen := {}
			for card: Dictionary in HAIR.choices(actor_type, version):
				var picked := HAIR.apply(seed_look, card)
				var message := "%s, %s PC/%d" % [sex, card.name, version]
				check(PC.validate(picked, version).ok and HAIR.selected(picked, actor_type) == card.id, message)
				check(AppearanceVariants.hair_color_index(picked.hair) == 1, message + " keeps the dye")
				check(not seen.has(card.id), message + " is unique")
				seen[card.id] = true
				var area := HAIR.rect(actor_type, card.id)
				check(image.get_pixelv(area.get_center()).a > 0.99 and HAIR.texture(actor_type, card.id) != null,
					message + " has a real static portrait")
			check(seen.size() == (10 if version < 3 else 1 + HAIR.MODULES.choices(sex).size()),
				"Every supported cut is represented")
			for section: String in DESIGNS.SECTIONS:
				for trial: int in 12:
					var delta := DESIGNS.shuffle(section, seed_look, actor_type, version, rng)
					check(PC.validate(delta, version).ok, "shuffle respects negotiated version")
					check(DESIGNS.from_section(section, delta, version) == delta, "shuffle changes just " + section)
					if version > 0:
						check(PC.decode(PC.encode(delta, version), 0) == PC.normalized(delta), "shuffle round trip")
			var palettes := {}
			for label: String in DESIGNS.DYES:
				var recipe := DESIGNS.dyes(label, version)
				var canonical := COLOURS.canonical(recipe, sex)
				check(DESIGNS.matches(canonical, recipe), "Canonical dyes for " + label)
				check(PC.validate(recipe, version).ok, "Palette valid at version " + str(version))
				palettes[JSON.stringify(recipe)] = true
				for part: String in DESIGNS.GARMENTS:
					check(int(recipe[part]) in COLOURS.listed_dyes(part), label + " has a listed " + part)
			check(palettes.size() == DESIGNS.DYES.size(), "Distinct palettes at version " + str(version))
	check_history(seed_look)
	print("Appearance designs: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func check_history(input: Dictionary) -> void:
	var folder := "user://test_appearance_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var history := BOOK.new(folder)
	var original := BOOK.snapshot(1, input)
	var modified := input.duplicate()
	modified.merge({"skin_age": 81, "password": "outside the allowlist", "actor_id": 143, "class": 2})
	modified.merge(DESIGNS.dyes("Linen", 4), true)
	var second := BOOK.snapshot(1, modified)
	check(second.appearance.size() == PC.FIELDS.size() + BOOK.PALETTE.size(), "Appearance values only")
	history.begin(original)
	history.remember(second)
	history.remember(second)
	check(history.step(-1) == original and not history.can_step(-1), "duplicate refresh is one undo")
	check(history.step(1) == second and not history.can_step(1), "redo returns exact data")
	history.step(-1)
	history.remember(BOOK.snapshot(0, input))
	check(not history.can_step(1), "branching discards redo")
	for i: int in 66:
		var look := input.duplicate()
		look.jaw = i
		history.remember(BOOK.snapshot(1, look))
	check(history.original == original and history._edits.size() == BOOK.MAX_EDITS, "bounded history with reset")
	check(history.save(3, original) == OK and history.save(3, second) == OK, "write and replace a slot")
	var reopened := BOOK.new(folder)
	check(reopened.recall(1, 3) == second and reopened.recall(0, 3).is_empty(), "reopened look preserves every field and body")
	check(reopened.recall(1, 3).appearance.skin_age == 81 and not BOOK.available(second, 3),
		"age does not silently disappear at PC/3")
	check(not FileAccess.get_file_as_string(reopened._path(1, 3)).contains("outside"), "private fields never persisted")
	check(reopened.entry(1, 3).title == "", "untitled slots stay readable")
	check(reopened.rename_slot(1, 3, "  Night\tfall   ") == OK and reopened.entry(1, 3).title == "Nightfall",
		"slot titles ignore surrounding spaces and control characters")
	check(reopened.recall(1, 3) == second and reopened.rename_slot(0, 3, "Empty") != OK,
		"slot titles are separate from appearance and require an existing slot")
	check(history.save(3, original) == OK and reopened.entry(1, 3).title == "Nightfall" and
		reopened.recall(1, 3) == original, "replacement keeps the name and changes the appearance")
	check(history.rename_slot(1, 3, "x".repeat(99)) == OK and history.entry(1, 3).title.length() == BOOK.TITLE_LIMIT,
		"names have a bounded size")
	check(history.rename_slot(1, 3, " ") == OK and history.entry(1, 3).title == "", "names can be cleared")
	check(history.save(-1, second) != OK and history.save(BOOK.SLOTS, second) != OK, "only named slots")
	var file := FileAccess.open(reopened._path(1, 3), FileAccess.WRITE)
	file.store_string('{"schema":1,"actor_type":1,"appearance":{"skin":-7}}')
	file.close()
	check(reopened.recall(1, 3).is_empty(), "malformed data is rejected")
	check(reopened.forget(1, 3) == OK and reopened.recall(1, 3).is_empty(), "clear only the chosen slot")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
