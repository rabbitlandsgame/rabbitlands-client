extends SceneTree
## Creation options, saved IDs, and real server appearance round trips.
const CreationPolicy := preload("res://src/actors/player_creation_policy.gd")
var failures := 0
var checks := 0

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _init() -> void:
	call_deferred("run")

func check_labels(rows: Array[Dictionary], category: String) -> void:
	var seen := {}
	for row: Dictionary in rows:
		var label: String = row.label.to_lower()
		expect(not seen.has(label), "duplicate %s color name: %s" % [category, label])
		expect(not "natural" in label and not "traditional" in label and label != "accent",
			"ambiguous %s color name: %s" % [category, label])
		seen[label] = true

func run() -> void:
	var skins := AppearanceChoices.options("skin")
	expect(skins.size() == 9 and not skins.any(func(row: Dictionary) -> bool: return row.id == 0), "human creation offers the nine named skin colors")
	var control := OptionButton.new()
	AppearanceChoices.populate(control, skins)
	expect(control.get_selected_id() == 1, "skin has a valid pale beige default")
	control.select(control.get_item_index(6))
	AppearanceChoices.populate(control, skins)
	expect(control.get_selected_id() == 6, "refresh preserves the selected blue")
	control.free()
	# Only clothing palettes vary by garment. Eyes and hair are common to all cultures.
	for category: String in ["eyes", "hair_color"]:
		check_labels(AppearanceChoices.options(category), category)
	for culture: String in ["luminous", "votary", "glasswarden", "orun", "greyhaven", "ssarathi", "stoneborn", "mycelari"]:
		var race_skins := skins if culture == "luminous" else AppearanceChoices.options("skin", culture)
		if culture != "luminous":
			expect(race_skins.size() == 10 and race_skins[0].id == 0 and race_skins[0].label == "Race default", "non-human races offer their authored skin")
		check_labels(race_skins, culture + " skin")
		for part: int in [4, 5, 6]:
			check_labels(AppearanceChoices.options("wardrobe", culture, part), "%s part %d" % [culture, part])
	for value in range(200):
		var style := value % 4 if value < 100 else (value - 100) % 5
		var color := value if value < 20 else ((value - 20) / 4 if value < 100 else (value - 100) / 5)
		expect(AppearanceVariants.hair_style(value) == style and AppearanceVariants.hair_color_index(value) == color, "all historical appearance IDs keep their meaning")
	var fixtures: Array = []
	for style in range(AppearanceVariants.HAIR_STYLE_COUNT):
		for color in range(AppearanceVariants.HAIR_COLOR_COUNT):
			var hair := AppearanceVariants.pack_hair(style, color)
			var index := fixtures.size()
			var actor_type := CreationPolicy.ACTOR_TYPES[index % CreationPolicy.ACTOR_TYPES.size()]
			var look := {"hair": hair, "head": 0, "skin": 6, "eyes": 4, "actor_type": actor_type}
			var packet := EloriaProtocol.create_character("Hair%03d" % index, "secret", look)
			# Appearance starts after the credentials. A portrait trailer follows the class.
			var start := packet.find(0, 3) + 1
			if start == 0 or packet.size() < start + 9:
				expect(false, "missing creation fields for hair ID %d" % hair)
				continue
			var decoded := AppearanceVariants.hair_from_wire(packet[start + 1], packet[start + 6])
			expect(decoded == hair and AppearanceVariants.hair_style(decoded) == style
				and AppearanceVariants.hair_color_index(decoded) == color
				and AppearanceVariants.hair_color(decoded) == AppearanceVariants.hair_color(color),
				"creation preserves hair style %d and color %d" % [style, color])
			fixtures.append({"style": style, "color": color, "packet": packet.hex_encode()})
	var directory := OS.get_environment("ELORIA_ARTIFACT_DIR")
	if not directory.is_empty():
		DirAccess.make_dir_recursive_absolute(directory)
		FileAccess.open(directory.path_join("hair-create.json"), FileAccess.WRITE).store_string(JSON.stringify(fixtures))
		var responses := directory.path_join("hair-server.json")
		if FileAccess.file_exists(responses):
			var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(responses))
			expect(rows.size() == fixtures.size(), "server returns every saved appearance")
			for row: Dictionary in rows:
				var actor := EloriaProtocol.decode_actor(str(row.packet).hex_decode().slice(3), true)
				var look: Dictionary = actor.appearance
				expect(AppearanceVariants.hair_style(look.hair) == row.style and AppearanceVariants.hair_color_index(look.hair) == row.color, "database and actor spawn preserve the selected hair")
				expect(look.skin == 6 and look.eyes == 4 and AppearanceVariants.head_style(look.head) == 0, "round trip preserves other colors and keeps headwear retired")
	print("APPEARANCE_OPTIONS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
