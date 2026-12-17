extends RefCounted
## One card per distinct fitted style. On older connections offer the
## qualified replacements that the original ten style bytes can carry.
const MODULES := preload("res://src/actors/rl_head/rl_head_hair_modules.gd")
const MAP := preload("res://src/actors/rl_head/rl_head_portrait_map.gd")
const ATLAS := "res://assets/ui/appearance_hairstyles.png"
const CELL := 192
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


static func rect(actor_type: int, id: int) -> Rect2i:
	var index := actor_type * 32 + id
	return Rect2i((index % COLUMNS) * CELL, floori(float(index) / COLUMNS) * CELL, CELL, CELL)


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
	if not ResourceLoader.exists(ATLAS, "Texture2D"):
		return null
	var icon := AtlasTexture.new()
	icon.atlas = load(ATLAS)
	icon.region = Rect2(rect(actor_type, id))
	icon.filter_clip = true
	return icon
