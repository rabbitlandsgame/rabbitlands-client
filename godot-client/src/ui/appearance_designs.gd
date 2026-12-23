extends RefCounted
## Recipes for existing appearance fields. No extra IDs on the wire.
const PC := preload("res://src/actors/portrait_customization.gd")
const COLOURS := preload("res://src/actors/appearance_colours.gd")
const HAIR := preload("res://src/ui/appearance_hairstyles.gd")
const FACE_SHAPE := ["jaw", "cheekbones", "nose", "face_length", "eye_size", "eye_tilt",
	"eye_spacing", "nose_width", "lip_fullness", "brow_depth", "brow_style", "brow_thickness"] + PC.V3_CONTROLS
const FEATURES := {
	"All features": FACE_SHAPE,
	"Face shape": ["jaw", "cheekbones", "face_length", "cheek_fullness", "chin_projection", "chin_width", "ear_size"],
	"Eyes & brows": ["eye_size", "eye_tilt", "eye_spacing", "eyelid", "eye_style", "eye_depth",
		"brow_depth", "brow_height", "brow_style", "brow_thickness"],
	"Nose": ["nose", "nose_width", "nose_length", "nose_bridge", "nose_tip"],
	"Mouth": ["lip_fullness", "mouth_width", "cupid_bow"],
}
const PAINT := ["freckles", "liner", "liner_wing", "lip_tint"]
const SECTIONS := {
	"Body": ["height", "build", "skin", "skin_tone", "skin_undertone", "skin_age"],
	"Face": FACE_SHAPE + PAINT + ["eyes", "eye_hue", "eye_sat", "eye_light"],
	"Hair": ["hair", "hair_module", "hair_detail", "hair_finish", "hair_volume", "hair_length",
		"hair_tie_height", "hair_grey", "hair_hue", "hair_sat", "hair_light", "facial_hair", "stubble"],
	"Outfit": ["shirt", "pants", "boots", "shirt_hue", "shirt_sat", "shirt_light",
		"pants_hue", "pants_sat", "pants_light", "boots_hue", "boots_sat", "boots_light"],
}
# Height and breadth are independent of combat size.
const BUILDS := {"Compact": [18, 61], "Slender": [55, 18], "Balanced": [50, 50],
	"Broad": [52, 87], "Tall": [91, 55]}
# Freckles, eyeliner, wing, lip tint. Zero means Auto. One is the
# explicit minimum for the first three controls.
const FINISHES := {"Natural": [0, 0, 0, 0], "Sunlit": [74, 12, 1, 2],
	"Rose": [18, 38, 26, 5], "Kohl": [1, 95, 67, 4],
	"Berry": [24, 57, 37, 9], "Dusk": [10, 80, 95, 11]}
# Swatch order is the same as the three garment controls below the cards.
const DYES := {
	"Harbor": ["287989", "283650", "61391e"],
	"Briar": ["823044", "382332", "392721"],
	"Pine": ["355a43", "594736", "36251c"],
	"Marigold": ["d59840", "3b4754", "713e28"],
	"Storm": ["42658c", "1f2a41", "24212c"],
	"Ember": ["b65532", "493738", "322124"],
	"Heather": ["806395", "433452", "493438"],
	"Linen": ["dbcca3", "486264", "845132"],
	"Nightfall": ["343240", "201f2c", "29242a"],
	"Sea glass": ["69a59b", "435359", "51392e"],
	"Frost": ["a1b9ce", "526383", "3d4252"],
	"Orchard": ["87914e", "363c32", "5d3a26"],
}
const GARMENTS := ["shirt", "pants", "boots"]

## Saved > Complete looks. Only these local labels are new. Apply the whole
## look atomically, then any slider can change it, even on another device.
## The three numbers in "cut" are the fallback style, dye and fitted module.
const PORTRAITS := {
	"Sorrel": {"body": 0, "cut": [6, 14, 19], "outfit": "Briar", "skin": 2, "eyes": 3,
		"story": "A bright-eyed courier with a narrow chin, full cheeks and copper hair.",
		"finish": "Sunlit", "shape": {"jaw": 16, "chin_width": 32, "chin_projection": 47,
		"face_length": 24, "cheekbones": 76, "cheek_fullness": 74, "eye_size": 76,
		"eye_style": 73, "eye_tilt": 61, "eye_depth": 42, "eyelid": 48, "brow_style": 3,
		"brow_thickness": 70, "nose": 19, "nose_width": 34, "nose_bridge": 42, "nose_tip": 59,
		"lip_fullness": 59, "cupid_bow": 66, "hair_length": 68, "hair_volume": 67,
		"skin_tone": 25, "skin_undertone": 56, "hair_hue": 29, "hair_sat": 77, "hair_light": 35,
		"liner": 79, "liner_wing": 65, "freckles": 87}},
	"Linn": {"body": 0, "cut": [7, 0, 16], "outfit": "Marigold", "skin": 4, "eyes": 2,
		"story": "A hill tracker with a wide smile, dark brows and a long braid.",
		"finish": "Kohl", "shape": {"height": 37, "build": 69, "jaw": 72, "chin_width": 74,
		"face_length": 22, "cheekbones": 53, "cheek_fullness": 75, "eye_tilt": 39, "eye_size": 53,
		"eye_spacing": 65, "brow_thickness": 83, "brow_style": 6, "nose_width": 75,
		"nose": 37, "nose_bridge": 36, "mouth_width": 66, "lip_fullness": 79,
		"skin_age": 24, "freckles": 45, "hair_light": 16,
		"hair_hue": 30, "hair_sat": 41, "skin_tone": 149, "skin_undertone": 84}},
	"Osa": {"body": 0, "cut": [5, 13, 11], "silver": 5, "outfit": "Pine", "skin": 1, "eyes": 7,
		"story": "A silver-haired forester with high cheekbones and deep-set eyes.",
		"finish": "Dusk", "shape": {"height": 74, "jaw": 43, "face_length": 55,
		"chin_projection": 49, "cheekbones": 85, "cheek_fullness": 24, "eye_size": 52,
		"eye_spacing": 40, "eye_depth": 73, "eyelid": 62, "brow_style": 12, "nose_length": 76,
		"nose": 46, "nose_tip": 33, "mouth_width": 47, "lip_fullness": 43, "lip_tint": 4,
		"skin_tone": 11, "skin_undertone": 74, "skin_age": 83, "hair_grey": 73}},
	"Taran": {"body": 1, "cut": [4, 1, 27], "outfit": "Harbor", "skin": 4, "eyes": 1,
		"story": "A town guard with a broad jaw, freckles and a high fade.",
		"finish": "Natural", "shape": {"jaw": 81, "chin_width": 70, "cheek_fullness": 65,
		"face_length": 37, "cheekbones": 66, "nose_width": 79, "nose": 38, "nose_length": 36,
		"eye_spacing": 52, "eye_size": 49, "brow_style": 7, "brow_thickness": 80,
		"lip_fullness": 74, "mouth_width": 70, "freckles": 57, "facial_hair": 1,
		"build": 78}},
	"Silas": {"body": 1, "cut": [7, 15, 16], "outfit": "Ember", "skin": 2, "eyes": 8,
		"story": "A pennant maker with a long braid and a narrow face.",
		"finish": "Natural", "shape": {"height": 73, "build": 34, "jaw": 40, "chin_width": 33,
		"chin_projection": 61, "cheekbones": 82, "cheek_fullness": 30, "face_length": 84,
		"eye_tilt": 71, "eye_size": 44, "brow_depth": 90, "eyelid": 59, "nose_width": 30,
		"nose_length": 57, "nose_bridge": 59, "nose": 54, "lip_fullness": 39,
		"facial_hair": 1, "stubble": 97, "skin_age": 37,
		"skin_tone": 57, "skin_undertone": 72, "hair_hue": 34, "hair_sat": 60, "hair_light": 26}},
	"Halden": {"body": 1, "cut": [1, 0, 8], "silver": 5, "outfit": "Nightfall", "skin": 3, "eyes": 3,
		"story": "A weathered harbor pilot with a strong nose and heavy lids.",
		"finish": "Natural", "shape": {"height": 38, "build": 63, "face_length": 56,
		"jaw": 65, "chin_width": 84, "eye_size": 40, "eye_depth": 68, "eyelid": 28,
		"brow_style": 13, "brow_thickness": 88, "nose": 66, "nose_tip": 29, "nose_width": 66,
		"eye_spacing": 37, "mouth_width": 63, "facial_hair": 5, "skin_age": 88,
		"hair_grey": 86}},
}

static func portrait(label: String, version := PC.LATEST) -> Dictionary:
	var recipe: Dictionary = PORTRAITS.get(label, {})
	if recipe.is_empty() or version < 3:
		return {}
	var cut: Array = recipe.cut
	var result := PC.DEFAULTS.duplicate()
	result.merge({"hair": AppearanceVariants.pack_hair(cut[0], cut[1]), "hair_module": cut[2],
		"eyes": recipe.eyes, "skin": recipe.skin}, true)
	result.merge(finish(recipe.finish), true)
	result.merge(dyes(recipe.outfit, version), true)
	result.merge(recipe.shape, true)
	if version < 4:
		for field: String in PC.V4_FIELDS:
			result.erase(field)
		# PC/3 has a silver dye but no gray strand control. Keep the
		# silhouette and color family available on the current server.
		if recipe.has("silver"):
			result.hair = AppearanceVariants.pack_hair(cut[0], recipe.silver)
	if result.skin_tone > 0:
		result.skin = COLOURS.nearest_skin_index(result.skin_tone)
	if result.hair_hue > 0:
		var sex := "female" if recipe.body == 0 else "male"
		var tint := COLOURS.triple_colour(COLOURS.triple(result, "hair"))
		result.hair = AppearanceVariants.pack_hair(cut[0], COLOURS.nearest_hair_index(tint, sex))
	return result

# With a smaller rack several desaturated colours have the same nearest
# swatch. Choose a distinct combination for each older palette-only look.
const PALETTE_DYES := {
	"Harbor": [0, 0, 0], "Briar": [4, 2, 11], "Pine": [5, 0, 0],
	"Marigold": [7, 0, 9], "Storm": [6, 2, 11], "Ember": [9, 2, 0],
	"Heather": [8, 6, 11], "Linen": [10, 1, 0], "Nightfall": [11, 2, 11],
	"Sea glass": [1, 0, 1], "Frost": [10, 6, 11], "Orchard": [5, 5, 2],
}


static func build(label: String) -> Dictionary:
	var pair: Array = BUILDS[label]
	return {"height": pair[0], "build": pair[1]}


static func finish(label: String) -> Dictionary:
	var result := {}
	for i: int in PAINT.size():
		result[PAINT[i]] = FINISHES[label][i]
	return result


## Select an independently editable face without changing eye colour,
## cosmetics, age, skin tone, proportions or grooming.
static func face(source: Dictionary, version: int, area := "All features") -> Dictionary:
	var result := {}
	for field: String in FEATURES[area]:
		if PC.field_version(field) <= version:
			result[field] = int(source.get(field, PC.DEFAULTS[field]))
	return result


## Both endpoints are filtered by face(). Always interpolate from the
## original two looks so repeated adjustments never accumulate rounding.
static func blend_face(previous: Dictionary, chosen: Dictionary, percent: int) -> Dictionary:
	var result := {}
	for field: String in chosen:
		var a := int(previous[field])
		var b := int(chosen[field])
		# A brow style is a choice, and thickness zero means Auto.
		if field == "brow_style" or (field == "brow_thickness" and mini(a, b) == 0):
			result[field] = a if percent < 50 else b
		else:
			result[field] = roundi(lerpf(a, b, percent / 100.0))
	return result


static func dyes(label: String, version: int) -> Dictionary:
	var result := {}
	for i: int in GARMENTS.size():
		var part: String = GARMENTS[i]
		var wire := COLOURS.quantise(Color(DYES[label][i]))
		result[part] = COLOURS.nearest_dye_index(COLOURS.triple_colour(wire), part) \
			if version >= 3 else PALETTE_DYES[label][i]
		for component: int in 3:
			result[PC.COLOUR_TRIPLES[part][component]] = wire[component] if version >= 3 else 0
	return result


static func matches(look: Dictionary, recipe: Dictionary) -> bool:
	for field: String in recipe:
		if int(look.get(field, PC.DEFAULTS.get(field, 0))) != int(recipe[field]):
			return false
	return true


static func swatch(look: Dictionary, part: String) -> Color:
	var wire := COLOURS.triple(look, part)
	if wire != Vector3i.ZERO:
		return COLOURS.triple_colour(wire)
	return AppearanceVariants.wardrobe_color("luminous", COLOURS.PARTS[part], int(look.get(part, 0)))


static func from_section(section: String, source: Dictionary, version: int) -> Dictionary:
	var result := {}
	for field: String in SECTIONS[section]:
		if PC.field_version(field) <= version and source.has(field):
			result[field] = source[field]
	return result


static func shuffle(section: String, look: Dictionary, actor_type: int, version: int,
		rng: RandomNumberGenerator) -> Dictionary:
	var result := {}
	match section:
		"Body":
			result = {"skin": rng.randi_range(1, 5), "height": rng.randi_range(7, 93),
				"build": rng.randi_range(5, 95), "skin_age": rng.randi_range(0, 100)}
			if version >= 3:
				var tone := rng.randi_range(1, 201)
				result.merge({"skin": COLOURS.nearest_skin_index(tone), "skin_tone": tone,
					"skin_undertone": rng.randi_range(76, 126)}, true)
		"Face":
			for field: String in FACE_SHAPE:
				if field == "brow_style":
					result[field] = rng.randi_range(0, PC.maximum(field))
				else:
					result[field] = rng.randi_range(12, 88)
			result.eyes = rng.randi_range(0, 11)
			result.merge({"eye_hue": 0, "eye_sat": 0, "eye_light": 0})
			result.merge(finish(FINISHES.keys()[rng.randi_range(0, FINISHES.size() - 1)]))
		"Hair":
			var cards := HAIR.choices(actor_type, version)
			var card: Dictionary = cards[rng.randi_range(0, cards.size() - 1)]
			result = {"hair": AppearanceVariants.pack_hair(card.style, rng.randi_range(0, 19)),
				"hair_module": card.module, "hair_length": rng.randi_range(15, 85),
				"hair_volume": rng.randi_range(15, 85), "hair_detail": rng.randi_range(0, 2),
				"hair_hue": 0, "hair_sat": 0, "hair_light": 0, "hair_finish": 0,
				"hair_tie_height": 50, "facial_hair": rng.randi_range(0, 5) if actor_type == 1 else 0}
		"Outfit":
			var keys := DYES.keys()
			var index := rng.randi_range(0, keys.size() - 1)
			result = dyes(keys[index], version)
			if matches(look, result):
				result = dyes(keys[(index + 1) % keys.size()], version)
	return from_section(section, result, version)
