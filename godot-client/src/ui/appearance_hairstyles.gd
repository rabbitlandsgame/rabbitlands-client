extends "res://src/ui/appearance_dye_map.gd"
## One card per distinct fitted style. On older connections offer the
## qualified replacements that the original ten style bytes can carry.
const MODULES := preload("res://src/actors/rl_head/rl_head_hair_modules.gd")
const ATLAS := "res://assets/ui/appearance_hairstyles.png"
const DYES := "res://assets/ui/appearance_dyes.png"
# Hair, skin and shirt palette indices shared with the offline renderer.
const NEUTRAL := Vector3i(2, 2, 6)
const PROBES := Vector3i(6, 5, 10)
const COLUMNS := 8
const LABELS := {
	2: "Shag", 3: "Mira bun", 4: "Afro", 5: "Cornrows", 6: "Waves",
	7: "Curly buns", 8: "Receding", 9: "Layers", 10: "Low bun", 11: "Wavy bob",
	12: "Short coils", 13: "Curly crop", 14: "Swept crop", 15: "Ponytail",
	16: "Neat braid", 17: "Twin braids", 18: "Braid", 19: "Low pony",
	21: "Buzz cut", 22: "Parted", 23: "Mohawk", 24: "Twin buns", 25: "Topknot",
	26: "Round bob", 27: "High fade", 28: "Wavy layers", 29: "Curls",
	30: "Crown", 31: "Long curls",
}
# The atlas reserves a cell for every wire ID on each body. New entries
# never shift an existing portrait, even when the menu order changes.
const ORDER := [0, 21, 27, 12, 13, 14, 8, 22, 2, 23, 11, 26, 6, 9, 28, 29,
	31, 4, 15, 19, 25, 10, 3, 24, 7, 5, 17, 16, 18, 30]

# Percent of the original crest, matching the two linear morph targets
# on either side of the neutral position. Only the 0–100 field is saved.
const MOHAWK := 23
const CREST_HINT := "Change the height of the mohawk from 30% to 320%. The center restores its original height."


static func crest_scale(value: float, width := false) -> String:
	var low := 70.0 if width else 30.0
	var high := 145.0 if width else 320.0
	var scale := lerpf(low, 100.0, value / 50.0) if value < 50.0 else lerpf(100.0, high, (value - 50.0) / 50.0)
	return "%d%%" % roundi(scale)


# One set of colors per gallery or saved slot. Resolve the custom color
# limits and the shirt's contrast against the skin only once per look.
var _sex: String
var _look: Dictionary
var _hair: Dictionary


func _init(actor_type: int, look: Dictionary) -> void:
	_sex = "female" if actor_type == 0 else "male"
	_look = look
	var config := MAP.human_config(_sex)
	_hair = AppearanceColours.hair(look, config)
	var face := MAP.face(look, _sex)
	var shirt := AppearanceColours.garment(look, config, "shirt")
	prepare(DYES, pigment(actor_type, NEUTRAL), face, shirt.colour)


func tint(card := {}, material: ShaderMaterial = null) -> ShaderMaterial:
	var dye := _dye
	if not card.is_empty() and _hair.custom:
		# A custom pigment is calibrated separately for each fitted cut.
		var styled := apply(_look, card)
		var cut := MAP.hair(styled, _sex)
		var shapes := MAP.hair_shapes(styled, cut)
		dye = MAP.custom_table_color("hair", _hair, _sex, cut, int(shapes.detail))
	return paint(dye, material)


static func rect(actor_type: int, id: int) -> Rect2i:
	return cell_rect(actor_type * 32 + id, COLUMNS)


static func choices(actor_type: int, version: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if actor_type not in [0, 1]:
		return result
	var sex := "female" if actor_type == 0 else "male"
	var available := MODULES.choices(sex)
	for id: int in ORDER:
		if id == 0:
			result.append({"id": 0, "label": "Bald", "name": "Bald", "style": 0, "module": 0, "high": false})
			continue
		if not available.has(id):
			continue
		var entry: Dictionary = available[id]
		# The two original studies predate the registry's fallback_style.
		var style := 3 if id == 3 else int(entry.fallback_style)
		var family := MODULES.replacement_id(style, sex)
		if version < 3 and family != id:
			continue
		var high := not MODULES.supports_native_head(id, sex)
		result.append({"id": id, "label": LABELS[id], "name": str(entry.semantic_name).capitalize(),
			"style": style, "module": id if version >= 3 else 0, "high": high})
	return result


static func selected(look: Dictionary, actor_type: int) -> int:
	if AppearanceVariants.hair_style(int(look.get("hair", 0))) == 0:
		return 0
	var sex := "female" if actor_type == 0 else "male"
	return MODULES.find(MAP.hair(look, sex), sex)


static func apply(look: Dictionary, card: Dictionary) -> Dictionary:
	var result := look.duplicate()
	result.hair = AppearanceVariants.pack_hair(card.style,
		AppearanceVariants.hair_color_index(int(look.get("hair", 0))))
	result.hair_module = card.module
	return result


static func texture(actor_type: int, id: int) -> Texture2D:
	return portrait(ATLAS, rect(actor_type, id))


static func pigment(actor_type: int, indices: Vector3i) -> Array[Color]:
	var sex := "female" if actor_type == 0 else "male"
	return [MAP.hair_color(indices.x, sex), MAP.skin_color(indices.y, sex),
		AppearanceVariants.wardrobe_color("luminous", AppearanceVariants.PART_SHIRT, indices.z)]
