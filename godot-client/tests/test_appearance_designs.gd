extends SceneTree
## One test root per process. These checks never access a player's slots.
const BOOK := preload("res://src/ui/appearance_history.gd")
const DESIGNS := preload("res://src/ui/appearance_designs.gd")
const FACES := preload("res://src/ui/appearance_faces.gd")
const BASES := preload("res://src/ui/creation_base_library.gd")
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


func check_faces() -> void:
	var features := {}
	for area: String in DESIGNS.FEATURES:
		if area == "All features":
			continue
		for field: String in DESIGNS.FEATURES[area]:
			check(not features.has(field) and field in DESIGNS.FACE_SHAPE, "Unique face field " + field)
			features[field] = area
	check(features.size() == DESIGNS.FACE_SHAPE.size(), "Every shape control has a feature group")
	var start := {"jaw": 20, "nose": 95, "nose_tip": 0, "brow_style": 3, "liner": 7}
	var goal := {"jaw": 76, "nose": 5, "nose_tip": 100, "brow_style": 13, "brow_thickness": 61, "hair": 34}
	for version: int in range(2, PC.LATEST + 1):
		for area: String in DESIGNS.FEATURES:
			var a := DESIGNS.face(start, version, area)
			var b := DESIGNS.face(goal, version, area)
			check(not a.is_empty() and DESIGNS.blend_face(a, b, 0) == a
				and DESIGNS.blend_face(a, b, 100) == b, "Both blend endpoints " + area)
			for percent: int in 101:
				var result := DESIGNS.blend_face(a, b, percent)
				check(PC.validate(result, version).ok and not result.has("hair")
					and not result.has("liner"), "Only supported shape values " + area)
				if result.has("brow_style"):
					check(result.brow_style == (3 if percent < 50 else 13)
						and result.brow_thickness == (0 if percent < 50 else 61), "Discrete and Auto brow settings")
				if result.has("nose_tip"):
					check(result.nose_tip == percent, "Nose shape interpolates directly")
				if area == "Nose":
					check(result.has("nose") and not result.has("jaw") and not result.has("brow_style"), "Nose only")


func check_face_cards() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var atlas := (load(FACES.ATLAS) as Texture2D).get_image()
	var dyes := (load(FACES.DYES) as Texture2D).get_image()
	check(atlas.get_size() == dyes.get_size(), "Face cards align with their dye maps")
	check(FACES.texture("human_37") == null and FACES.texture("unknown") == null,
		"Unknown faces never borrow another portrait")
	var seen := {}
	for row: Dictionary in BASES.rows(registry, PC.LATEST):
		var body := int(row.look.actor_type)
		if body not in [0, 1]:
			continue
		var rect := FACES.rect(row.id)
		var icon := FACES.texture(row.id) as AtlasTexture
		check(not seen.has(rect) and rect.has_area() and icon != null
			and icon.region == Rect2(rect), "Distinct face cell for " + str(row.id))
		if icon == null:
			continue
		seen[rect] = true
		var center := atlas.get_pixelv(rect.get_center())
		var weights := dyes.get_region(rect)
		weights.resize(1, 1, Image.INTERPOLATE_LANCZOS)
		var mean := weights.get_pixel(0, 0)
		check(center.a > 0.99 and center.v > 0.3 and mean.g > 0.1 and mean.r > 0.01,
			"Head, skin and hair in face card " + str(row.id))
	check(seen.size() == BASES.HUMAN_NAMES.size(), "Every named Human face has a card")
	for body: int in [0, 1]:
		var look := {"skin": 2, "eyes": 2, "hair": AppearanceVariants.pack_hair(2, 2)}
		var colors := FACES.new(body, look).tint()
		for uniform_name: String in ["hair_shift", "skin_shift", "accent_shift"]:
			check((colors.get_shader_parameter(uniform_name) as Vector3).is_zero_approx(), "Neutral " + uniform_name)
		look.merge({"skin_tone": 64, "eye_hue": 118, "eye_sat": 55, "eye_light": 73, "hair_grey": 87})
		var canonical := COLOURS.canonical(look, "female" if body == 0 else "male")
		var updated := FACES.new(body, canonical).tint(colors)
		check(updated == colors, "Reuse the gallery material")
		for uniform_name: String in ["hair_shift", "skin_shift", "accent_shift"]:
			check((colors.get_shader_parameter(uniform_name) as Vector3).length() > 0.01, "Custom " + uniform_name)


func _initialize() -> void:
	check_faces()
	check_face_cards()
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
	var dyes := (load(HAIR.DYES) as Texture2D).get_image()
	check(image.get_size() == dyes.get_size(), "Dye responses and portraits share coordinates")
	for actor_type: int in [0, 1]:
		var sex := "female" if actor_type == 0 else "male"
		check_dyes(actor_type, sex, dyes)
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


func check_dyes(actor_type: int, sex: String, dyes: Image) -> void:
	var neutral := {"hair": AppearanceVariants.pack_hair(2, 2), "skin": 2, "shirt": 6}
	var material := HAIR.new(actor_type, neutral).tint()
	for name: String in ["hair_shift", "skin_shift", "accent_shift"]:
		check((material.get_shader_parameter(name) as Vector3).is_zero_approx(), "Neutral " + name)
	var gray := neutral.merged({"hair_grey": 100})
	var older := HAIR.new(actor_type, gray).tint()
	check(older != material and (older.get_shader_parameter("hair_shift") as Vector3).length() > 0.5,
		"Graying changes only its own thumbnail")
	var custom := {"hair": 203, "hair_hue": 231, "hair_sat": 1, "hair_light": 1,
		"skin": 2, "skin_tone": 68, "skin_undertone": 13, "shirt": 4}
	var base := HAIR.pigment(actor_type, HAIR.NEUTRAL)
	var colors := HAIR.new(actor_type, custom)
	for card: Dictionary in HAIR.choices(actor_type, PC.LATEST):
		var portrait := dyes.get_region(HAIR.rect(actor_type, card.id))
		portrait.resize(1, 1, Image.INTERPOLATE_LANCZOS)
		var response := portrait.get_pixel(0, 0)
		check(response.b > 0.01 and response.g > 0.002 and (card.id == 0 or response.r > 0.005),
			"Measured colors for " + str(card.name))
		var face := HAIR.MAP.face(HAIR.apply(custom, card), sex)
		var tinted := colors.tint(card, material)
		check(tinted == material and (material.get_shader_parameter("hair_shift") as Vector3).is_equal_approx(
			HAIR.rgb(face.hair_color - base[0]) * HAIR.GAIN), "Per-cut pigment for " + str(card.name))
		check((material.get_shader_parameter("skin_shift") as Vector3).is_equal_approx(
			HAIR.rgb(face.skin - base[1]) * HAIR.GAIN), "Custom skin tone for " + str(card.name))


func check_history(input: Dictionary) -> void:
	var folder := "user://test_appearance_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var history := BOOK.new(folder)
	var original := BOOK.snapshot(1, input)
	var modified := input.duplicate()
	modified.merge({"skin_age": 81, "password": "outside the allowlist", "actor_id": 143, "class": 2})
	modified.merge(DESIGNS.dyes("Linen", 4), true)
	var second := BOOK.snapshot(1, modified)
	for section: String in DESIGNS.SECTIONS:
		var mixed := BOOK.preview(original, second, PC.LATEST, section)
		var changes := DESIGNS.from_section(section, second.appearance, PC.LATEST)
		check(mixed.appearance == original.appearance.merged(changes, true), "Try just " + section)
	check(BOOK.preview(original, second, 3, "Body").is_empty() and not BOOK.preview(
		original, second, 3, "Outfit").is_empty(), "Only the copied settings need server support")
	check(BOOK.preview(BOOK.snapshot(0, input), second, 4, "Hair").is_empty()
		and BOOK.preview(original, second, 4, "Other").is_empty(), "Only valid parts on the same body")
	check(original == BOOK.snapshot(1, input) and second == BOOK.snapshot(1, modified), "Mixing preserves both slots")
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
