extends RefCounted
## Named NPCs share a single fitting across public, tutorial and replay spawns.
## The registry is local art direction. No portrait fields go on the wire.
const PATH := "res://data/actors/npc_portraits.json"
static var _by_type := {}
static var _origins := {}


static func find(dto: Dictionary) -> Dictionary:
	if int(dto.get("kind", -1)) != 2:
		return {}
	if _by_type.is_empty():
		var book: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		for key: String in book.npcs:
			var row: Dictionary = book.npcs[key]
			# This record is only used to look up the existing wardrobe and
			# family. Never replace a banner, including an unrevealed name.
			row.reference = {"kind": 2, "actor_type": int(row.actorType), "name": key}
			for field: String in row.dyes:
				row.dyes[field] = Color.from_string(row.dyes[field], Color.WHITE)
			for field: String in row.shape:
				row.shape[field] = int(row.shape[field])
			for field: String in row.get("style", {}):
				row.style[field] = int(row.style[field])
			for field: String in row.get("defaults", {}):
				row.defaults[field] = int(row.defaults[field])
			_register(key, int(row.actorType), row)
			for alias: Dictionary in row.get("aliases", []):
				_register(str(alias.get("name", key)), int(alias.actorType), row)
	var names: Dictionary = _by_type.get(int(dto.get("actor_type", -1)), {})
	return names.get(str(dto.get("name", "")).strip_edges().to_lower(), {})


static func _register(key: String, type: int, row: Dictionary) -> void:
	if not _by_type.has(type):
		_by_type[type] = {}
	_by_type[type][key] = row
	# The server encodes one byte per character in its Latin-1 name field.
	_by_type[type][key.left(29).strip_edges()] = row


static func present(dto: Dictionary, row: Dictionary, person: Dictionary, family: Dictionary) -> Dictionary:
	var appearance: Dictionary = (dto.get("appearance", {}) as Dictionary).duplicate()
	appearance.merge(row.get("defaults", {}), false)
	appearance.merge(person.get("appearance", {}), true)
	var result := dto.duplicate()
	if str(row.model).begins_with("luminous_"):
		var base := NpcCharacterLooks.face_appearance(family, appearance)
		if not base.is_empty():
			# Keep the unrepresentable part of the artist's sculpt. Both
			# renderers get the same edits relative to this family.
			var id := str(base.npc_face)
			if not _origins.has(id):
				_origins[id] = RLHeadPortraitMap.controls(base, str(row.model).trim_prefix("luminous_"))
			appearance.npc_face_origin = _origins[id]
			appearance.merge(base, true)
		appearance.merge(row.shape, true)
		if row.get("style", {}).has("hair_module"):
			var cut := RLHeadHairModules.resolve(int(row.style.hair_module), str(row.model).trim_prefix("luminous_"))
			if not cut.is_empty():
				appearance.hair = AppearanceVariants.pack_hair(cut.fallback_style,
					AppearanceVariants.hair_color_index(int(appearance.get("hair", 0))))
	else:
		# Native heads have a separate, ancestry-fitted rest-space deformation.
		result.npc_shape = row.shape
	appearance.merge(row.get("style", {}), true)
	result.appearance = appearance
	result.npc_dyes = row.dyes
	result.npc_attire = row.get("equipmentVisuals", {})
	return result


static func dress(visuals: Dictionary, row: Dictionary, equipped: Dictionary,
		registry: Dictionary) -> void:
	# The enhanced NPC format without a wardrobe trailer repeats the three
	# palette bytes as worn IDs. A dye is not a cuirass. Preserve registered
	# pieces (including legacy IDs) and story changes such as Hemmen's cap.
	var models: Dictionary = registry.get("models", {})
	var aliases: Dictionary = registry.get("aliases", {})
	for field: String in row.get("equipmentVisuals", {}):
		visuals[int(field)] = int(row.equipmentVisuals[field])
	for part: Variant in equipped:
		var slot := int(part)
		var value := int(equipped[part])
		var key := "%d:%d" % [slot, value]
		if models.has(key) or aliases.has(key):
			visuals[slot] = value
		elif slot in [4, 5, 6] and value >= 0 and value < 12 and int(visuals.get(slot, -1)) == value:
			visuals.erase(slot)
